#import <objc/runtime.h>
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Home/HomeMyMixWave.h"
#import "Shared/Player/SGPlace.h"
#import "visibility.inc"

static BOOL reduced, lowPower;
static NSProcessInfoThermalState thermal;
@interface MixPower : NSObject
+ (instancetype)processInfo;
@end
@implementation MixPower
+ (instancetype)processInfo { return [self new]; }
- (BOOL)lowPowerModeEnabled { return lowPower; }
- (NSProcessInfoThermalState)thermalState { return thermal; }
@end

#define UIAccessibilityIsReduceMotionEnabled() reduced
#define NSProcessInfo MixPower
#import "Redesigned/Home/HomeMyMixHero.m"
#undef NSProcessInfo
#undef UIAccessibilityIsReduceMotionEnabled

static void check(BOOL pass, const char *message) {
    if (pass) return;
    fprintf(stderr, "FAIL Home My Mix: %s\n", message);
    exit(1);
}

static __weak id<SGPlayerStateObserver> listener;
static NSInteger readers;
static NSString *context;
static BOOL paused;
@interface MixPlayer : NSObject
@end
@implementation MixPlayer
- (BOOL)isPlaying { return YES; }
- (BOOL)isPaused { return paused; }
- (id)track { return self; }
- (id)pause:(id)options { paused = YES; return nil; }
- (id)resume:(id)options { paused = NO; return nil; }
@end
static MixPlayer *player;
id SGPlayer(void) { return player; }
SPTPlayerState *SGPlayerState(void) { return (id)player; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { listener = observer; }
BOOL SGPlayContext(NSString *address) { context = address; return YES; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
void SGRNeedSpectrumReader(BOOL need) { readers += need ? 1 : -1; }
uint64_t SGRSpectrumReadWaveform(float *samples) { return 0; }

static void running(BOOL expected, const char *message) {
    CADisplayLink *link = [(id)listener valueForKey:@"link"];
    check(expected ? link && !link.paused && readers == 1 : !link && readers == 0, message);
}

static void post(NSString *name, BOOL expected) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
    running(expected, name.UTF8String);
}

static void exercise(UIWindow *window) {
    UIScrollView *feed = [[UIScrollView alloc] initWithFrame:window.bounds];
    feed.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    feed.contentSize = CGSizeMake(390, 2000);
    [window.rootViewController.view addSubview:feed];
    SGRHomeMyMixHeroView *hero = [SGRHomeMyMixHeroView liveHero];
    [feed addSubview:hero];
    UILabel *title = nil;
    UIButton *button = nil;
    UIView *wave = nil;
    for (UIView *v in hero.subviews) {
        if ([v isKindOfClass:UILabel.class]) title = (id)v;
        if ([v isKindOfClass:UIButton.class]) button = (id)v;
        if ([v isKindOfClass:SGRMixRibbonView.class]) wave = v;
    }
    check([title.text isEqual:@"My Mix"] && button && wave, "hero content");
    for (NSNumber *width in @[@390, @280]) {
        BOOL rtl = width.integerValue == 280;
        if (rtl) title.text = @"مزيج الموسيقى المفضل الخاص بي";
        hero.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        hero.frame = CGRectMake(0, 0, width.doubleValue, hero.bounds.size.height);
        [hero layoutIfNeeded];
        for (UIView *v in @[title, button, wave])
            check(!CGRectIsEmpty(v.frame) && CGRectContainsRect(hero.bounds, v.frame), "content fits");
        check(CGRectGetMaxY(title.frame) < CGRectGetMinY(button.frame) &&
              CGRectGetMidY(button.frame) == CGRectGetMidY(wave.frame), "title above playback row");
        check(CGRectGetWidth(button.frame) == CGRectGetHeight(button.frame) &&
              button.layer.cornerRadius * 2 == CGRectGetWidth(button.frame), "circular button");
        check(CGRectGetWidth(wave.frame) > CGRectGetHeight(wave.frame) &&
              (rtl ? CGRectGetMaxX(wave.frame) < CGRectGetMinX(button.frame) :
                     CGRectGetMaxX(button.frame) < CGRectGetMinX(wave.frame)), "ribbon follows button");
    }
    running(NO, "idle");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([context isEqual:@"spotify:collection:tracks"], "start playback");
    player = [MixPlayer new];
    [listener playerStateDidChange:SGPlayerState()];
    running(YES, "playing");
    check([button.accessibilityLabel isEqual:@"Pause"], "pause label");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(paused, "pause callback");
    [listener playerStateDidChange:SGPlayerState()];
    running(NO, "paused");
    check([button.accessibilityLabel isEqual:@"Play"], "play label");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(!paused, "resume callback");
    [listener playerStateDidChange:SGPlayerState()];
    running(YES, "resumed");
    reduced = YES;
    post(UIAccessibilityReduceMotionStatusDidChangeNotification, NO);
    reduced = NO;
    post(UIAccessibilityReduceMotionStatusDidChangeNotification, YES);
    lowPower = YES;
    post(NSProcessInfoPowerStateDidChangeNotification, NO);
    lowPower = NO;
    post(NSProcessInfoPowerStateDidChangeNotification, YES);
    thermal = NSProcessInfoThermalStateSerious;
    post(NSProcessInfoThermalStateDidChangeNotification, NO);
    thermal = NSProcessInfoThermalStateFair;
    post(SGOptimizedModeDidChange, YES);
    post(UIApplicationWillResignActiveNotification, NO);
    post(UIApplicationDidBecomeActiveNotification, YES);
    feed.contentOffset = CGPointMake(0, 400);
    running(NO, "offscreen");
    feed.contentOffset = CGPointZero;
    running(YES, "back in view");
    feed.hidden = YES;
    running(NO, "hidden ancestor");
    feed.hidden = NO;
    running(YES, "revealed ancestor");
    [hero removeFromSuperview];
    running(NO, "detached");
    puts("PASS Home My Mix layout, playback and display-link suspension");
    exit(0);
}

@interface MixApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation MixApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.traitOverrides.displayScale = 2;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
        queue:nil usingBlock:^(NSNotification *note) { dispatch_async(dispatch_get_main_queue(), ^{ exercise(self.window); }); }];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(MixApp.class)); }
}
