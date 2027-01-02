// The landscape player's own parts (PlayerLandscape.x). Threading: main thread only.
#import <UIKit/UIKit.h>

// Presentation owns artwork before the landscape window becomes opaque.
BOOL SGRPlayerLandscapeOwns(UIWindow *window);
BOOL SGRLandscapeCoverUsesClip(void);

// The picture of the playing track along the screen's leading edge, from the top to the bottom, fading into
// what is behind it at its trailing end (PlayerLandscapeCover.m): the animated artwork's clip while the player has
// one, else the cover.
@interface SGRLandscapeCover : UIView
@property (nonatomic) BOOL framed;
// Own layer: hasClip gates the upstream inset option to the still cover only.
@property (nonatomic, readonly) BOOL hasClip;
@property (nonatomic, copy) void (^clipChanged)(void);
@property (nonatomic) BOOL suppressesClip;
// Own layer: lay the clip out m1's mirrored way (left side only); otherwise it fills the frame.
@property (nonatomic) BOOL mirrorClip;
- (void)fadeFromRight:(BOOL)right enabled:(BOOL)enabled;
@end

// A progress bar with the time played and the time left under it (PlayerScrubber.m). A finger anywhere on it moves
// it by as much as the finger moves, from where it was, as the volume row does.
@interface SGRPlayerScrubber : UIControl
@property (nonatomic, readonly) UILabel *played, *left;
@property (nonatomic, weak) UIView *timeRowHost;
// Both in seconds. While a finger is on the bar, and until the player has caught up with where it let go, the
// position given is left aside.
- (void)showPosition:(double)position duration:(double)duration;
@property (nonatomic, copy) void (^seeked)(double seconds);
- (void)forgetSeek;
@end

// "3:07", "1:02:03".
NSString *SGRPlayerTimeText(double seconds);
