#import "PlayerState.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/ImageFraming/SGImageFraming.h"

typedef NS_ENUM(NSInteger, SGArtworkQuality) {
    SGArtworkQualityLow, SGArtworkQualityHigh, SGArtworkQualityExact,
};

// Main thread. The last displayed picture can outlive its track; a browsing page must not use it.
extern NSNotificationName const SGPlayingArtworkDidChange;
extern NSNotificationName const SGCurrentArtworkDidChange;
UIImage *SGCurrentArtwork(void);
UIImage *SGDisplayedArtwork(NSString **trackURI, NSString **identity);
NSString *SGPlayingArtworkSource(SPTPlayerTrack *track, NSURL **url);
static inline UIImage *SGPlayingArtworkStill(UIImage *original, NSString *album, BOOL storedCover) {
    if (!original || !SGImageFramingHas(SGImageFramingAlbum, album)) return original;
    if (storedCover && [SGAlbumCoverPeekRecord(album)[@"kind"] isEqual:@"photo"]) return original;
    CGFloat side = original.size.width * original.scale;
    return SGImageFramingRender(original, SGImageFramingGet(SGImageFramingAlbum, album), CGSizeMake(side, side));
}
void SGEnablePlayingArtwork(BOOL enabled);
void SGInstallPlayingArtworkHosts(BOOL (^active)(void), void (^bind)(NSString *, NSString *, NSSet *),
                                  void (^resume)(BOOL));
void SGSuspendPlayingArtwork(BOOL background);
void SGResumePlayingArtwork(void);
void SGRefreshPlayingArtwork(void);
BOOL SGPlayingArtworkActive(void);
void SGOfferPlayingArtwork(UIImage *image, NSString *trackURI, SGArtworkQuality quality);
void SGOfferVerifiedArtwork(UIImage *image, NSString *trackURI, NSURL *sourceURL, SGArtworkQuality quality);
