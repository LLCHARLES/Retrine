#import "TrackMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

@interface SGTrackMetadataLoad : NSObject
@property (nonatomic, copy) NSArray<NSString *> *missing;
@property (nonatomic) BOOL includesAlbum;
@property (nonatomic, copy) SGMetadataReceiver receive;
@property (nonatomic, copy) dispatch_block_t cancel;
@end

@implementation SGTrackMetadataLoad
- (void)loadFrom:(NSUInteger)start {
    static const NSUInteger tracksPerRequest = 100;
    NSRange range = NSMakeRange(start, MIN(tracksPerRequest, self.missing.count - start));
    NSArray *batch = [self.missing subarrayWithRange:range];
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyTrackV4)]);
    BOOL includesAlbum = self.includesAlbum;
    __weak typeof(self) weak = self;
    self.cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary *loaded = [NSMutableDictionary dictionary];
        BOOL success = !error && status == 200;
        __block BOOL incomplete = NO;
        NSString *failure = nil;
        if (success) failure = SGSpotifyVisitEntityPage(data, [NSSet setWithArray:batch], SGSpotifyTrackV4, @"Track", YES, ^BOOL(NSString *uri, NSArray *track) {
            enum { name = 2, album = 3, artist = 4 };
            NSString *title = SGPBText(SGPBFirst(track, name));
            if (!title.length) return NO;
            NSMutableArray *artists = [NSMutableArray array];
            for (SGPBField *field in SGTrackFields(track, artist, 2)) {
                NSString *credit = SGPBText(SGPBFirst(SGPBParse(field.payload), name));
                if (credit.length) [artists addObject:credit];
            }
            NSString *credits = [artists componentsJoinedByString:@", "];
            if (!includesAlbum && !credits.length) incomplete = YES;
            loaded[uri] = includesAlbum ? @[title, credits, SGPBText(SGPBFirst(SGTrackMessage(track, album), name)) ?: @""]
                                        : @[title, credits];
            return NO;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGTrackMetadataLoad *live = weak;
            if (!live.receive) return;
            BOOL finished = NSMaxRange(range) == live.missing.count || (includesAlbum && !success);
            SGMetadataBatch result = !success || failure ? SGMetadataFailed :
                incomplete || loaded.count < batch.count ? SGMetadataPartial : SGMetadataComplete;
            live.receive(loaded, result, finished);
            if (!finished && live.receive) [live loadFrom:NSMaxRange(range)];
        });
    });
}
@end

dispatch_block_t SGLoadTrackMetadata(NSArray<NSString *> *missing, BOOL includesAlbum, SGMetadataReceiver receive) {
    SGTrackMetadataLoad *load = [SGTrackMetadataLoad new];
    load.missing = missing;
    load.includesAlbum = includesAlbum;
    load.receive = receive;
    [load loadFrom:0];
    return ^{
        load.receive = nil;
        if (load.cancel) load.cancel();
    };
}
