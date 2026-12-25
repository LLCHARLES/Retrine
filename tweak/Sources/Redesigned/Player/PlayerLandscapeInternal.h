// The landscape screen's controller, shared between PlayerLandscape.x (the screen, its turning,
// and the layouts upstream ships) and PlayerLandscapeApple.m (our Apple Music layout, a category
// on the same controller). Keeping the Apple Music layout in its own file keeps upstream syncs
// of PlayerLandscape.x to the small hooks that call into it.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import "PlayerCoverCD.h"

typedef NS_ENUM(NSUInteger, LandscapeScrub) {
    LandscapeScrubIdle, LandscapeScrubDragging, LandscapeScrubInterrupted
};

// The rest's shield in the Apple Music layout: over everything but the lines, whose drag scrolls
// whatever the controls are doing.
@interface SGRAppleShieldView : UIView
@property (nonatomic, weak) UIView *passing;
@end

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver, UIGestureRecognizerDelegate>
{
    SGRArtworkField *_field;
    UIView *_backdrop;
    SGRPlayerBackgroundKind _background;
    CGSize _laidOutSize;
    UIImageView *_cover;
    UIImageView *_mirror;          // full-height cover: its edge mirrored toward the lines, fading out
    UIVisualEffectView *_mirrorBlur;
    UIView *_scrim;
    UILabel *_clock, *_elapsed, *_remaining;
    UISlider *_progress;
    NSTimer *_clockTimer, *_progressTimer;
    LandscapeScrub _scrub;
    BOOL _visible, _closing, _cinema, _right, _lyricsFirst, _tapOnly, _awake, _fullCover;
    SGRPlayerCoverCDView *_cd;
    SGMarqueeLabel *_title, *_artist;
    UIStackView *_controls;
    UIButton *_play, *_close;
    NSArray<UIButton *> *_actions;
    UIView *_stage;   // the lines' own view: the karaoke view dims every sibling it has
    SGRKaraokeView *_lyrics;
    NSTimer *_rest;
    UITapGestureRecognizer *_hide;   // only while the controls are up
    UIView *_shield;                 // only while they are not: the touch that brings them back
    BOOL _bare;                      // the track playing has no lines: the cover takes the screen
    // The Apple Music layout's own pieces, hidden while the switch is off or Cinema is on.
    UIView *_fieldDim, *_clipView, *_clipTint;
    CAReplicatorLayer *_clipCopy, *_clipLead;
    AVPlayerLayer *_clipLayer;
    CAGradientLayer *_clipDim, *_clipTintMask, *_clipBlurMask;
    UIVisualEffectView *_clipBlur;
    NSString *_blurKey;
    AVQueuePlayer *_clipPlayer;
    AVPlayerLooper *_clipLooper;
    NSURL *_clipFile;
    CGFloat _clipAspect;
    BOOL _clipped, _lyricsMode, _queueMode, _resting, _pausedShown, _titleSkipping, _titlePast;
    NSString *_titleSkipFrom;
    UIView *_titleBlock;
    CAGradientLayer *_titleFade;
    SGMarqueeLabel *_besideTitle, *_besideArtist;
    SGRGlyphButton *_star, *_shuffleBtn, *_repeatBtn, *_lyricsBtn, *_queueBtn;
    SGRGlyphButton *_prevBtn, *_playBtn, *_nextBtn;
    UIButton *_more;
    UIView *_volume;
    SGRGlyphButton *_route;
    UIColor *_barFill, *_barTrack;
    UILabel *_routeName;
    UIViewController *_queueVC;
    NSTimer *_tickTimer;
    BOOL _inactive, _sceneBackgrounded;
    NSString *_track;
}
// PlayerLandscape.x's own, called from the Apple Music layout.
- (void)landscapeSettingsChanged;
- (void)updateBare:(BOOL)mayGoBare;
- (void)rest;
- (void)wake;
- (void)restartRest;
- (void)setControlsShown:(BOOL)shown;
- (void)turnBack;
- (void)togglePlay;
- (void)previous;
- (void)next;
- (void)playerStateDidReport:(SPTPlayerState *)state;
- (id<SPTPlayer>)player;
@end

@interface SGRLandscapeLyricsController (AppleMusicLayout)
- (BOOL)appleOn;
- (void)setupAppleViews;
- (void)layoutApple;
- (void)applyAppleMode;
- (void)updateClip;
- (void)syncClipPlaying;
- (void)syncStar;
- (void)syncRouteName;
- (void)paintAppleProgress;
- (void)appleProgressDrag:(BOOL)held;
- (void)showPaused:(BOOL)paused;
- (void)appleTick;
- (void)endTitleSkip;
- (void)titleSwiped:(UIPanGestureRecognizer *)swipe;
@end
