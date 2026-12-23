#import "SGTrackReleases.h"
#import "Core/SGLog.h"
#import "SGSpotifyDiscography.h"
#import "Shared/Haptics/SGHapticTrack.h"
#import "Shared/LikedSongs/ArtistList.h"

@implementation SGTrackRelease
- (instancetype)initWithAlbum:(NSArray *)album current:(BOOL)current {
    if (!(self = [super init])) return nil;
    _uri = SGSpotifyEntityURI(album, @"album");
    _title = SGPBText(SGPBFirst(album, 2));
    _type = SGPBFirst(album, 4).varint;
    _year = SGSpotifyAlbumYear(album);
    _cover = SGSpotifyAlbumCover(album);
    _current = current;
    return _uri && _title.length ? self : nil;
}
@end

enum { TrackAlbum = 3, TrackArtist = 4, TrackAlternative = 13, TrackCanonicalURI = 36, AlbumDiscs = 11, DiscTracks = 3 };
static const NSUInteger tracksPerRequest = 100;

static NSString *name(NSArray *fields) {
    return SGLikedNormalized(SGPBText(SGPBFirst(fields, 2)));
}

static BOOL matches(NSArray *track, NSArray *source, NSString *isrc) {
    NSString *code = SGHapticISRCInTrack(track);
    if (isrc && code) return [code isEqual:isrc];
    if (!name(source).length || ![name(track) isEqual:name(source)]) return NO;
    NSArray *artist = SGTrackMessage(source, TrackArtist), *other = SGTrackMessage(track, TrackArtist);
    NSString *left = SGSpotifyEntityURI(artist, @"artist"), *right = SGSpotifyEntityURI(other, @"artist");
    if (left && right) return [left isEqual:right];
    return name(artist).length && [name(artist) isEqual:name(other)];
}

static NSArray *recordingLinks(NSArray *source, NSString *trackURI, BOOL *truncated) {
    NSMutableOrderedSet *links = [NSMutableOrderedSet orderedSet];
    NSString *canonical = SGPBText(SGPBFirst(source, TrackCanonicalURI));
    if (SGSpotifyValidURI(canonical, @"track") && ![canonical isEqual:trackURI]) [links addObject:canonical];
    for (SGPBField *field in SGTrackFields(source, TrackAlternative, 2)) {
        NSString *uri = SGSpotifyEntityURI(SGPBParse(field.payload), @"track");
        if (!uri || [uri isEqual:trackURI] || [links containsObject:uri]) continue;
        if (links.count == tracksPerRequest) { *truncated = YES; break; }
        [links addObject:uri];
    }
    return links.array;
}

// A run of regional editions of a single album must not crowd earlier albums off the shelf.
static NSArray *albumURIs(NSArray *artist, BOOL *truncated) {
    enum { Albums = 5, Singles, Compilations, AppearsOn };
    static const NSUInteger otherShelfLimit = 12;
    NSMutableOrderedSet *uris = [NSMutableOrderedSet orderedSet];
    for (NSUInteger section = Albums; section <= AppearsOn; section++) {
        NSUInteger limit = section == Albums ? 2 * SGSpotifyAlbumBatchSize : otherShelfLimit;
        NSMutableOrderedSet *primary = [NSMutableOrderedSet orderedSet], *alternates = [NSMutableOrderedSet orderedSet];
        for (SGPBField *group in SGTrackFields(artist, section, 2)) {
            BOOL first = YES;
            for (SGPBField *edition in SGTrackFields(SGPBParse(group.payload), 1, 2)) {
                NSString *uri = SGSpotifyEntityURI(SGPBParse(edition.payload), @"album");
                if (!uri) continue;
                if (![uris containsObject:uri]) [(first ? primary : alternates) addObject:uri];
                first = NO;
                if (primary.count > limit) break;
            }
            if (primary.count > limit) break;
        }
        [primary unionOrderedSet:alternates];
        if (primary.count > limit) *truncated = YES;
        [uris addObjectsFromArray:[primary.array subarrayWithRange:NSMakeRange(0, MIN(limit, primary.count))]];
    }
    return uris.array;
}

@interface SGReleaseBatch : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGTrackRelease *> *found;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableArray<SGTrackRelease *> *> *candidates;
@end

@implementation SGReleaseBatch
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _found = [NSMutableDictionary dictionary];
    _candidates = [NSMutableDictionary dictionary];
    return self;
}

- (void)readAlbum:(NSArray *)album source:(NSArray *)source trackURI:(NSString *)uri current:(NSString *)current confirmed:(BOOL)confirmed {
    SGTrackRelease *item = [[SGTrackRelease alloc] initWithAlbum:album current:[SGSpotifyEntityURI(album, @"album") isEqual:current]];
    if (!item) return;
    if (confirmed) { _found[item.uri] = item; return; }
    NSString *isrc = SGHapticISRCInTrack(source);
    NSMutableOrderedSet *pending = [NSMutableOrderedSet orderedSet];
    for (SGPBField *disc in SGTrackFields(album, AlbumDiscs, 2)) {
        for (SGPBField *entry in SGTrackFields(SGPBParse(disc.payload), DiscTracks, 2)) {
            NSArray *track = SGPBParse(entry.payload);
            NSString *other = SGSpotifyEntityURI(track, @"track");
            if ([uri isEqual:other]) {
                _found[item.uri] = item;
                return;
            }
            // AlbumV4 can omit ISRCs even when the full tracks have them. Different
            // editions can also have different titles for the same recording.
            if (other && isrc && !SGHapticISRCInTrack(track)) {
                [pending addObject:other];
                continue;
            }
            if (matches(track, source, isrc)) {
                _found[item.uri] = item;
                return;
            }
            if (other && !isrc && (!name(track).length || !SGTrackMessage(track, TrackArtist))) [pending addObject:other];
        }
    }
    for (NSString *other in pending) {
        if (!_candidates[other]) _candidates[other] = [NSMutableArray array];
        [_candidates[other] addObject:item];
    }
}
@end

@implementation SGTrackReleases {
    NSString *_track, *_current, *_isrc;
    NSArray *_source, *_order;
    NSMutableOrderedSet<NSString *> *_recordingAlbums;
    NSUInteger _linkCount, _checked;
    BOOL _truncated;
    NSMutableDictionary<NSString *, SGTrackRelease *> *_results;
    dispatch_block_t _cancel;
    SGTrackReleasesCompletion _completion;
}

- (void)dealloc {
    if (_cancel) _cancel();
}

- (instancetype)initWithTrack:(NSString *)uri completion:(SGTrackReleasesCompletion)completion {
    if (!(self = [super init])) return nil;
    _track = [uri copy];
    _completion = [completion copy];
    _results = [NSMutableDictionary dictionary];
    _recordingAlbums = [NSMutableOrderedSet orderedSet];
    __weak typeof(self) weak = self;
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, SGHapticTrackRequest(uri), ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *track = !error && status == 200 ? SGSpotifyTrackInReply(data, uri) : nil;
        NSString *gid = SGSpotifyEntityURI(track, @"track");
        dispatch_async(dispatch_get_main_queue(), ^{ [weak search:gid && ![gid isEqual:uri] ? nil : track]; });
    });
    return self;
}

- (void)recordAlbum:(NSArray *)album {
    NSString *uri = SGSpotifyEntityURI(album, @"album");
    if (!uri || [_recordingAlbums containsObject:uri]) return;
    [_recordingAlbums addObject:uri];
    SGTrackRelease *item = [[SGTrackRelease alloc] initWithAlbum:album current:[uri isEqual:_current]];
    if (item) _results[uri] = item;
}

- (void)search:(NSArray *)source {
    if (!source.count) { [self finish:YES]; return; }
    _source = source;
    _isrc = SGHapticISRCInTrack(source);
    NSArray *album = SGTrackMessage(source, TrackAlbum);
    _current = SGSpotifyEntityURI(album, @"album");
    [self recordAlbum:album];
    NSArray *links = recordingLinks(source, _track, &_truncated);
    _linkCount = links.count;
    if (!links.count) { [self searchArtist]; return; }
    __weak typeof(self) weak = self;
    [self resolve:links completion:^(NSDictionary *verified, BOOL failed) {
        SGTrackReleases *live = weak;
        if (!live) return;
        for (NSString *link in links)
            if (verified[link]) [live recordAlbum:SGTrackMessage(verified[link], TrackAlbum)];
        if (failed) [live finish:YES];
        else [live searchArtist];
    }];
}

- (void)searchArtist {
    NSString *artist = SGSpotifyEntityURI(SGTrackMessage(_source, TrackArtist), @"artist");
    if (!artist) {
        [self finish:YES];
        return;
    }
    __weak typeof(self) weak = self;
    NSData *body = SGSpotifyExtensionRequest(@[artist], @[@(SGSpotifyArtistV4)]);
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        __block NSArray *albums;
        __block BOOL truncated = NO;
        if (!error && status == 200) SGSpotifyVisitEntities(data, [NSSet setWithObject:artist], SGSpotifyArtistV4, @"Artist",
            ^BOOL(NSString *uri, NSArray *fields) {
                if ([SGSpotifyEntityURI(fields, @"artist") isEqual:uri]) albums = albumURIs(fields, &truncated);
                return YES;
            });
        dispatch_async(dispatch_get_main_queue(), ^{ [weak load:albums truncated:truncated]; });
    });
}

- (void)load:(NSArray *)albums truncated:(BOOL)truncated {
    if (!albums) { [self finish:YES]; return; }
    _truncated |= truncated;
    NSMutableArray *order = [NSMutableArray array];
    for (NSString *uri in _recordingAlbums) {
        SGTrackRelease *item = _results[uri];
        if (!item.type || !item.year || !item.cover) [order addObject:uri];
    }
    for (NSString *uri in albums) if (![_recordingAlbums containsObject:uri]) [order addObject:uri];
    _order = order.copy;
    [self albumsFrom:0];
}

- (void)albumsFrom:(NSUInteger)start {
    if (start >= _order.count) { [self finish:NO]; return; }
    NSRange range = NSMakeRange(start, MIN(SGSpotifyAlbumBatchSize, _order.count - start));
    NSArray *batch = [_order subarrayWithRange:range];
    NSString *uri = _track, *current = _current;
    NSArray *source = _source;
    NSSet *confirmed = _recordingAlbums.set.copy;
    __weak typeof(self) weak = self;
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyAlbumV4)]);
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        if (error || status != 200) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weak finish:YES]; });
            return;
        }
        SGReleaseBatch *result = [SGReleaseBatch new];
        __block NSUInteger checked = 0;
        NSString *failure = SGSpotifyVisitEntityPage(data, [NSSet setWithArray:batch], SGSpotifyAlbumV4, @"Album", YES,
            ^BOOL(NSString *key, NSArray *fields) {
                if (![SGSpotifyEntityURI(fields, @"album") isEqual:key]) return NO;
                BOOL known = [confirmed containsObject:key];
                if (!known) checked++;
                [result readAlbum:fields source:source trackURI:uri current:current confirmed:known];
                return NO;
            });
        NSArray *tracks = [result.candidates.allKeys sortedArrayUsingSelector:@selector(compare:)];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGTrackReleases *live = weak;
            if (!live) return;
            live->_checked += checked;
            [live->_results addEntriesFromDictionary:result.found];
            if (failure) [live finish:YES];
            else [live verify:result tracks:tracks from:0 next:NSMaxRange(range)];
        });
    });
}

- (void)verify:(SGReleaseBatch *)result tracks:(NSArray *)tracks from:(NSUInteger)start next:(NSUInteger)next {
    if (start >= tracks.count) { [self albumsFrom:next]; return; }
    NSRange range = NSMakeRange(start, MIN(tracksPerRequest, tracks.count - start));
    NSArray *page = [tracks subarrayWithRange:range];
    __weak typeof(self) weak = self;
    [self resolve:page completion:^(NSDictionary *verified, BOOL failed) {
        SGTrackReleases *live = weak;
        if (!live) return;
        for (NSString *uri in verified)
            for (SGTrackRelease *item in result.candidates[uri]) live->_results[item.uri] = item;
        if (failed) [live finish:YES];
        else [live verify:result tracks:tracks from:NSMaxRange(range) next:next];
    }];
}

- (void)resolve:(NSArray *)page completion:(void (^)(NSDictionary *verified, BOOL failed))completion {
    NSArray *source = _source;
    NSString *isrc = _isrc;
    NSData *body = SGSpotifyExtensionRequest(page, @[@(SGSpotifyTrackV4)]);
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        if (error || status != 200) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, YES); });
            return;
        }
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        NSString *failure = SGSpotifyVisitEntityPage(data, [NSSet setWithArray:page], SGSpotifyTrackV4, @"Track", YES,
            ^BOOL(NSString *uri, NSArray *track) {
                NSString *gid = SGSpotifyEntityURI(track, @"track");
                if (gid && ![gid isEqual:uri]) return NO;
                if (matches(track, source, isrc)) found[uri] = track;
                return NO;
            });
        dispatch_async(dispatch_get_main_queue(), ^{ completion(found, failure != nil); });
    });
}

- (void)finish:(BOOL)failed {
    _cancel = nil;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *uri in _recordingAlbums) if (_results[uri]) [rows addObject:_results[uri]];
    for (NSString *uri in _order) if (_results[uri] && ![_recordingAlbums containsObject:uri]) [rows addObject:_results[uri]];
    SGLog(@"track releases: track=%@ isrc=%@ links=%lu checked=%lu matches=%lu truncated=%d failed=%d",
          _track, _isrc ? @"Y" : @"N", (unsigned long)_linkCount, (unsigned long)(_recordingAlbums.count + _checked),
          (unsigned long)rows.count, _truncated, failed);
    _completion(rows, failed, _truncated);
}
@end
