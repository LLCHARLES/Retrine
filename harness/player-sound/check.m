#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Player/PlayerSound.h"
#import "Redesigned/Player/PlayerChorus.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SpeedPitchSongs.h"
#import "AudioEffects.h"
#import "AudioEffectsPresets.h"
#import "SGDSPCurveView.h"
#import "Reverb.inc"

@interface SoundReport : NSObject
@end
@implementation SoundReport
- (id)track { return self; }
- (NSString *)trackTitle { return @"Test song"; }
- (NSString *)URI { return @"spotify:track:abcdefghijklmnopqrstuv"; }
- (double)duration { return 100; }
- (BOOL)isPaused { return YES; }
@end

static SoundReport *report;
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"speed";
static double rate = 1;
static float pitch;
static BOOL follows;
static NSInteger sought;
SPTPlayerState *SGPlayerState(void) { return (id)report; }
NSString *SGURIString(id uri) { return uri; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
double SGPlayerSpeed(void) { return rate; }
float SGPlayerPitch(void) { return pitch; }
BOOL SGPlayerSpeedAllowed(void) { return YES; }
BOOL SGPlayerPitchAvailable(void) { return YES; }
BOOL SGPlayerPitchFollowsSpeed(void) { return follows; }
BOOL SGSetPlayerPitchFollowsSpeed(BOOL on) { follows = on; SGSpeedPitchSongValuesChanged(@"follows"); return YES; }
BOOL SGTrySetPlayerSpeed(double value) { rate = value; return YES; }
BOOL SGTrySetPlayerPitch(float value) { pitch = value; return YES; }
BOOL SGAcceptManualPlayerPitch(float value) { return SGTrySetPlayerPitch(value); }
id<SGPageTheme> SGPageColors;
UIFont *SGTitleFont(void) { return [UIFont systemFontOfSize:13]; }
UIColor *SGGrey(void) { return UIColor.lightGrayColor; }
UIColor *SGAccentMark(void) { return UIColor.whiteColor; }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGEnabled(NSString *key) { return YES; }
BOOL SGHidden(NSString *key) { return [NSUserDefaults.standardUserDefaults boolForKey:key]; }
void SGSetEnabled(NSString *key, BOOL on) { [NSUserDefaults.standardUserDefaults setBool:on forKey:key]; }
BOOL SGRedesignedUI(void) { return YES; }
void SGPresentDark(UIViewController *panel) { panel.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }
BOOL SGRFilterHitTest(UIView *view, UIView *(^filter)(UIView *, CGPoint)) { return YES; }
BOOL SGShownUnder(UIView *view, UIView *root) { return [view isDescendantOfView:root] && !view.hidden; }
void SGRSeekTapForget(void) {}
void SGPlayFeedback(SGFeedback feedback) {}
NSNotificationName const SGKaraokeLinesKeptNotification = @"lines";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"delay";
NSString *SGKaraokePlayingTrack(void) { return @"abcdefghijklmnopqrstuv"; }
NSArray *SGKaraokeLinesForTrack(NSString *key) {
    return SGKaraokeEstimatedLines(@[@0, @25000, @50000], @[@"[Verse]", @"[Chorus]", @"[Bridge]"]);
}
NSInteger SGLyricsDelayMs(void) { return 0; }
NSInteger SGLyricsTrackOffsetMs(NSString *key) { return 0; }
NSInteger SGLyricsRouteOffsetMs(void) { return 0; }
NSInteger SGKaraokePositionMs(void) { return 0; }
void SGKaraokeSeek(NSInteger ms) { sought = ms; }

static id find(UIView *root, Class cls, NSString *name) {
    if (root.hidden) return nil;
    if ([root isKindOfClass:cls]) {
        if (!name || [root.accessibilityLabel isEqual:name]) return root;
        if ([root isKindOfClass:UIButton.class] && [((UIButton *)root).currentTitle isEqual:name]) return root;
    }
    for (UIView *view in root.subviews) {
        UIView *match = find(view, cls, name);
        if (match) return match;
    }
    return nil;
}

static void tap(UIView *root, NSString *name) {
    UIButton *button = find(root, UIButton.class, name);
    HARNESS_CHECK(button && button.enabled);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    [root layoutIfNeeded];
}

static void flip(UIView *root, NSString *name) {
    UISwitch *toggle = find(root, UISwitch.class, name);
    HARNESS_CHECK(toggle && toggle.enabled);
    toggle.on = !toggle.on;
    [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    [root layoutIfNeeded];
}

static void exercise(UIView *root) {
    [root layoutIfNeeded];
    flip(root, @"Just for this song");
    HARNESS_CHECK(SGPlayerSongSoundKept());
    UIButton *night = find(root, UIButton.class, @"Nightcore");
    HARNESS_CHECK(night != nil);
    UIScrollView *strip = (id)night.superview;
    HARNESS_CHECK([strip isKindOfClass:UIScrollView.class] && strip.contentSize.width > strip.bounds.size.width);
    [strip scrollRectToVisible:night.frame animated:NO];
    tap(root, @"Nightcore");
    HARNESS_CHECK(rate == 1.25 && night.selected && CGRectContainsRect(strip.bounds, night.frame));
    tap(root, @"Equalizer");
    flip(root, @"Equalizer");
    SGDSPCurveView *curve = find(root, SGDSPCurveView.class, nil);
    HARNESS_CHECK(curve && curve.userInteractionEnabled && SGDSPSwitch(SGKeyDSPEqualizer) &&
                  !CGRectIsEmpty(curve.bounds) && curve.accessibilityElements.count == 17);
    tap(root, @"Speed and effects");
    [NSNotificationCenter.defaultCenter postNotificationName:SGSpeedPitchDidRestore object:nil];
    [strip setNeedsLayout];
    [root layoutIfNeeded];
    HARNESS_CHECK(night.selected && strip.contentOffset.x > 0 && CGRectContainsRect(strip.bounds, night.frame));
    tap(root, @"Slowed + reverb");
    HARNESS_CHECK(SGPlayerReverb() == 40 && fabs(rate - 0.85) < 0.00001);
    flip(root, @"Just for this song");
    HARNESS_CHECK(!SGPlayerSongKept() && !SGRPlayerSoundActive());
    tap(root, @"Equalizer");
    SGDSPSetSwitch(SGKeyDSP, YES);
    SGAutoEqOutputChanged(@"headphones", @"Headphones");
    SGDSPSaveUserPresetValues(@"Travel", @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: @"2;-4;6"});
    SGAutoEqSetOutputPreset(@"Travel");
    SGAutoEqOutputChanged(@"speaker", @"Speaker");
    UISwitch *eq = find(root, UISwitch.class, @"Equalizer");
    HARNESS_CHECK(eq && !eq.on && !curve.userInteractionEnabled);
    SGAutoEqOutputChanged(@"headphones", @"Headphones");
    HARNESS_CHECK(eq.on && curve.userInteractionEnabled);
    [curve.accessibilityElements[2] accessibilityIncrement];
    NSArray<NSNumber *> *bands = SGDSPGains(SGKeyDSPEqualizerGains);
    HARNESS_CHECK(bands[0].doubleValue == 2.5 && bands[1].doubleValue == -4 && bands[2].doubleValue == 6);
    SGRChorusRead();
    SGRChorusMarks *marks = [SGRChorusMarks layer];
    marks.contentsScale = 2;
    [root.layer addSublayer:marks];
    [marks placeOn:CGRectMake(0, 0, 300, 6)];
    [marks layoutIfNeeded];
    HARNESS_CHECK(marks.sublayers.count == 3 && marks.sublayers.lastObject.position.x == 150);
    SGRChorusButton *jump = [SGRChorusButton new];
    [root addSubview:jump];
    [jump placeAt:CGPointMake(160, 80) like:[UILabel new]];
    HARNESS_CHECK(!jump.hidden && !CGRectIsEmpty(jump.frame));
    [jump sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(sought == 25000);
    puts("PASS player sound sheet, style scroll, song toggle, equalizer and section jumps");
    exit(0);
}

@interface SoundApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation SoundApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    self.window.rootViewController = [UIViewController new];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        report = [SoundReport new];
        SGSpeedPitchSongsStart();
        UIViewController *host = self.window.rootViewController;
        SGRShowPlayerSound(host.view);
        UIViewController *sheet = host.presentedViewController;
        HARNESS_CHECK(sheet);
        sheet.traitOverrides.displayScale = 2;
        if (!sheet.transitionCoordinator) exercise(sheet.view);
        [sheet.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> transition) {
            HARNESS_CHECK(!transition.isCancelled);
            exercise(sheet.view);
        }];
    }];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(SoundApp.class)); }
}
