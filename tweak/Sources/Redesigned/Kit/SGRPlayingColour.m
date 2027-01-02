#import "SGRPlayingColour.h"
#import "SGRBridges.h"
#import "SGRTokens.h"
#import "Shared/Player/SGPlayingArtwork.h"

static UIColor *colour;
static NSInteger artworkRGB = -1;
static NSString *picture;
static __weak UIImage *sampledImage;
static NSUInteger generation;
static NSTimer *handoff;

static void publish(UIColor *next, NSInteger rgb) {
    if (artworkRGB == rgb && (colour == next || [colour isEqual:next])) return;
    colour = next;
    artworkRGB = rgb;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayingColourDidChangeNotification object:nil];
}

static void refresh(void) {
    NSString *identity = nil, *owner = nil;
    UIImage *displayed = SGRNowPlayingArtwork(&owner, &identity);
    NSString *track = SGURIString(SGPlayerState().track.URI);
    BOOL matches = [owner isEqual:track];
    UIImage *image = matches ? SGCurrentArtwork() : nil;
    if (image && sampledImage == image && (picture == identity || [picture isEqual:identity])) return;
    sampledImage = image;
    picture = image ? identity : nil;
    NSUInteger expected = ++generation;
    if (!matches && track.length && owner && displayed && artworkRGB >= 0) {
        // A failed fetch can leave the last frame displayed indefinitely. Bound the whole
        // handoff, not each player report, while allowing for a 100–300 ms cover delivery.
        if (!handoff) {
            const NSTimeInterval coverGrace = 1;
            handoff = [NSTimer timerWithTimeInterval:coverGrace repeats:NO block:^(NSTimer *timer) {
                handoff = nil;
                publish(nil, -1);
            }];
            [NSRunLoop.mainRunLoop addTimer:handoff forMode:NSRunLoopCommonModes];
        }
        publish(nil, artworkRGB);
        return;
    }
    [handoff invalidate];
    handoff = nil;
    if (!image) {
        publish(nil, -1);
        return;
    }
    [SGRPalette tintForImage:image surface:SGRElevated(UIColor.blackColor) strong:YES colors:^(UIColor *tint, NSInteger rgb) {
        if (expected == generation) publish(tint, rgb);
    }];
}

@interface SGRPlayingColourFollower : NSObject <SGPlayerStateObserver>
@end
@implementation SGRPlayingColourFollower
- (void)playerStateDidChange:(SPTPlayerState *)state { refresh(); }
@end

@implementation SGRPalette (PlayingColour)
+ (NSInteger)playingArtworkRGB {
    [self playingColour];
    return artworkRGB;
}
+ (UIColor *)playingColour {
    static SGRPlayingColourFollower *follower;
    if (!follower) {
        follower = [SGRPlayingColourFollower new];
        SGAddPlayerStateObserver(follower);
        for (NSString *name in @[SGRNowPlayingArtworkDidChangeNotification, SGCurrentArtworkDidChange])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                refresh();
            }];
        refresh();
    }
    return colour;
}
@end
