#import "AlbumRadio.h"
#import "Core/SGPrefs.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Shared/VitrineDJ/SGDJSets.h"
#import <objc/runtime.h>

@interface SGRAlbumCandidates : NSObject
@property (nonatomic, strong) SGSpotifyRelease *open;
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *radio;
@end
@implementation SGRAlbumCandidates @end

static char cacheKey;

@implementation SGRAlbumRadio {
    dispatch_block_t _cancel;
    NSUInteger _generation;
    SGAccountScope *_account;
    NSArray *_tracks;
    NSArray *_deferred;
    NSString *_uri;
    NSArray *_order;
    NSMutableArray *_batches;
    NSMutableDictionary *_albums;
    void (^_finished)(NSArray *);
}
- (void)dealloc {
    if (_cancel) _cancel();
}
- (void)deliver:(NSArray *)items {
    __attribute__((objc_precise_lifetime)) void (^finished)(NSArray *) = _finished;
    _finished = nil;
    finished(items);
}
- (void)setPaused:(BOOL)paused {
    if (_paused == paused) return;
    _paused = paused;
    if (!paused && _deferred) {
        NSArray *items = _deferred;
        _deferred = nil;
        [self deliver:items];
    } else if (!paused) [self nextBatch];
    else if (_cancel) {
        _generation++;
        _cancel();
        _cancel = nil;
    }
}
- (void)rank:(SGRAlbumCandidates *)candidates {
    SGPlayLog *log = SGEnabled(SGKeyListeningStats) ? SGListeningLog() : nil;
    __weak SGRAlbumRadio *weakSelf = self;
    void (^ready)(void) = ^{
        if (!weakSelf) return;
        NSArray *plays = log.loadError ? nil : log.plays;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSArray *ranked = SGRRankAlbums(candidates.open, candidates.radio, plays);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGRAlbumRadio *owner = weakSelf;
                if (!owner || owner->_account != SGAccountScope.current) return;
                NSCache *cache = objc_getAssociatedObject(owner->_account, &cacheKey);
                if (ranked.count) [cache setObject:candidates forKey:owner->_uri];
                if (owner.paused) owner->_deferred = ranked;
                else [owner deliver:ranked];
            });
        });
    };
    if (log) [log loadWithCompletion:ready];
    else ready();
}
- (void)nextBatch {
    if (_paused || (!_tracks && !_batches) || _account != SGAccountScope.current) return;
    BOOL tracks = _tracks != nil;
    NSArray *batch = _tracks ?: _batches.firstObject;
    if (!batch) {
        _batches = nil;
        NSMutableArray *radio = [NSMutableArray array];
        for (NSString *uri in _order) if (_albums[uri]) [radio addObject:_albums[uri]];
        SGRAlbumCandidates *candidates = [SGRAlbumCandidates new];
        candidates.open = _albums[_uri];
        candidates.radio = radio;
        [self rank:candidates];
        return;
    }
    NSUInteger generation = _generation;
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(tracks ? SGSpotifyTrackV4 : SGSpotifyAlbumV4)]);
    __weak SGRAlbumRadio *weakSelf = self;
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *albums = nil;
        NSDictionary *items = nil;
        if (status == 200 && !error) {
            if (tracks) albums = SGRRadioAlbums(data, batch);
            else items = SGSpotifyReleaseAlbums(data, [NSSet setWithArray:batch], YES);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRAlbumRadio *owner = weakSelf;
            if (!owner || owner->_generation != generation) return;
            owner->_cancel = nil;
            if (tracks) {
                owner->_tracks = nil;
                if (!albums.count) { [owner deliver:nil]; return; }
                NSMutableOrderedSet *uris = [NSMutableOrderedSet orderedSetWithObject:owner->_uri];
                [uris addObjectsFromArray:albums];
                owner->_order = albums;
                owner->_albums = [NSMutableDictionary dictionary];
                owner->_batches = SGSpotifyReleaseBatches(uris.array, SGSpotifyAlbumBatchSize);
            } else {
                if (!items) { [owner deliver:nil]; return; }
                [owner->_batches removeObjectAtIndex:0];
                [owner->_albums addEntriesFromDictionary:items];
            }
            [owner nextBatch];
        });
    });
}
- (void)load:(NSString *)uri finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished {
    _uri = uri;
    _finished = [finished copy];
    _account = SGAccountScope.current;
    if (!_account) { [self deliver:nil]; return; }
    NSCache *cache = objc_getAssociatedObject(_account, &cacheKey);
    if (!cache) {
        cache = [NSCache new];
        cache.countLimit = 16;
        objc_setAssociatedObject(_account, &cacheKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRAlbumCandidates *saved = [cache objectForKey:uri];
    if (saved) { [self rank:saved]; return; }
    __weak SGRAlbumRadio *weakSelf = self;
    SGSpotifyJSON([@"context-resolve/v1/" stringByAppendingString:SGDJStation(uri)], ^(id json, NSInteger status) {
        SGRAlbumRadio *owner = weakSelf;
        if (!owner) return;
        NSArray *songs = SGDJTracksIn(json);
        NSArray *tracks = [songs subarrayWithRange:NSMakeRange(0, MIN(songs.count, SGReleaseAlbumLookupLimit))];
        if (!tracks.count) { [owner deliver:nil]; return; }
        owner->_tracks = tracks;
        [owner nextBatch];
    });
}
@end
