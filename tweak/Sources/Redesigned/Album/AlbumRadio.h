#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"

NSArray<NSString *> *SGRRadioAlbums(NSData *data, NSArray<NSString *> *tracks);
NSArray<SGSpotifyRelease *> *SGRRankAlbums(SGSpotifyRelease *open, NSArray<SGSpotifyRelease *> *radio,
                                          NSArray<SGPlay *> *plays);

@interface SGRAlbumRadio : NSObject
@property (nonatomic) BOOL paused;
- (void)load:(NSString *)uri finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished;
@end
