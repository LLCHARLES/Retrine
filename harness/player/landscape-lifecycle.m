#import "landscape-lifecycle.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerChorus.h"
#import "Redesigned/Player/PlayerLandscape.h"
#import "Redesigned/Player/PlayerLyricLine.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Shared/LyricsPiP/LyricsPiPOverlay.h"
#import "Settings/SGPage.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/AudioQuality.h"
#import "Shared/Player/PlayerVoice.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "title-notification-stubs.h"
#import <objc/runtime.h>

extern double landscapeSeek;
extern SEL landscapeCommand;
extern NSURL *SGTitleHarnessClip;
extern UIColor *SGTitleHarnessLit;
@interface LandscapeTouch : UITouch
@property(nonatomic) CGPoint at;
@end
@implementation LandscapeTouch
- (CGPoint)locationInView:(UIView *)view { return self.at; }
@end

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver>
- (void)rest;
- (void)wake;
- (void)showButtons:(BOOL)shown;
- (void)setMixerOpen:(BOOL)open;
@end

static NSInteger subscriptions = 1; // An independent UIKit client stays subscribed.
static UIInterfaceOrientation sceneOrientation = UIInterfaceOrientationPortrait;
static NSMapTable<NSNumber *, UIView *> *shaderViews;
void SGRShaderLandscape(UIView *field, NSDictionary<NSNumber *, UIView *> *views, BOOL bare) {
    shaderViews = [NSMapTable strongToWeakObjectsMapTable];
    for (NSNumber *slot in views) [shaderViews setObject:views[slot] forKey:slot];
}
@implementation LandscapeDevice
+ (instancetype)currentDevice {
    static LandscapeDevice *device;
    if (!device) device = [self new];
    return device;
}
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    return SGRAppTurns() || (getenv("LANDSCAPE_DEVICE") && !strcmp(getenv("LANDSCAPE_DEVICE"), "phone")) ? UIUserInterfaceIdiomPhone : UIUserInterfaceIdiomPad;
}
- (void)beginGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && ++subscriptions == 2); }
- (void)endGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && --subscriptions == 1); }
@end

@interface LandscapeDismissal : NSObject
@property(nonatomic) BOOL isCancelled;
@property(nonatomic, copy) void (^completion)(id<UIViewControllerTransitionCoordinatorContext>);
@end
@implementation LandscapeDismissal
- (BOOL)isInteractive { return YES; }
- (BOOL)animateAlongsideTransition:(id)animation completion:(void (^)(id<UIViewControllerTransitionCoordinatorContext>))completion {
    self.completion = completion;
    return YES;
}
@end

@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController
@property(nonatomic) LandscapeDismissal *dismissal;
@end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return (id)self.dismissal; }
@end

static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}
static void settings(BOOL lyrics, BOOL player) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLyricsLandscape:@(lyrics), SGRKeyPlayerLandscape:@(player)}
                                                  forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}
static UIWindow *landscape(UIWindowScene *scene) {
    for (UIWindow *window in scene.windows)
        if (window.userInteractionEnabled && !window.hidden &&
            [window.rootViewController isKindOfClass:NSClassFromString(@"SGRLandscapeLyricsController")]) return window;
    return nil;
}

__weak UIWindow *queueWindow;
static UIControl *nativeSave;
__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface PlayerSheet : UIViewController @end
@implementation PlayerSheet @end
__attribute__((objc_runtime_name("PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController")))
@interface PlaylistPicker : UIViewController @end
@implementation PlaylistPicker @end
@interface QueuePage : UIViewController @end
@implementation QueuePage
- (NSURL *)URI { return [NSURL URLWithString:@"spotify:now-playing:queue"]; }
@end

static PlayerSheet *presentSheet(UIWindow *window, UIViewController *content, BOOL deferred) {
    PlayerSheet *sheet = [PlayerSheet new];
    // Catalyst bridges page sheets to a separate Mac window; model the phone's in-window presentation.
    sheet.modalPresentationStyle = UIModalPresentationOverFullScreen;
    dispatch_block_t load = ^{
        [sheet addChildViewController:content];
        [content didMoveToParentViewController:sheet];
    };
    if (!deferred) load();
    [window.rootViewController presentViewController:sheet animated:NO completion:deferred ? load : NULL];
    return sheet;
}

static void checkSheet(UIWindow *shown, Class content, dispatch_block_t next) {
    UIViewController *screen = shown.rootViewController;
    HarnessWhen(@"landscape sheet content", ^BOOL {
        UIViewController *sheet = screen.presentedViewController;
        return sheet.childViewControllers.count && !sheet.isBeingPresented;
    }, ^{
        UIViewController *sheet = screen.presentedViewController;
        HARNESS_CHECK([sheet.childViewControllers.firstObject isKindOfClass:content]);
        HARNESS_CHECK(shown.isKeyWindow);
        HARNESS_CHECK(sheet.view.window == shown);
        HARNESS_CHECK(screen.supportedInterfaceOrientations == UIInterfaceOrientationMaskLandscape);
        [sheet dismissViewControllerAnimated:NO completion:^{
            HARNESS_CHECK(!screen.presentedViewController);
            HARNESS_CHECK(shown.isKeyWindow);
            HARNESS_CHECK(landscape(shown.windowScene) == shown);
            next();
        }];
    });
}

static BOOL pickerOnSave;

static void installSave(UIWindow *window) {
    pickerOnSave = NO;
    nativeSave = [UIControl new];
    nativeSave.accessibilityIdentifier = @"Components.UI.AddToButton";
    [nativeSave addAction:[UIAction actionWithHandler:^(UIAction *action) {
        BOOL picker = nativeSave.selected || pickerOnSave;
        nativeSave.selected = YES;
        if (picker) presentSheet(window, [PlaylistPicker new], YES);
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    [window addSubview:nativeSave];
}

static void checkNativeButtons(UIWindow *window, dispatch_block_t next) {
    UIWindow *shown = landscape(window.windowScene);
    UIControl *queue = [UIControl new];
    queue.accessibilityIdentifier = @"QueueButtonNowPlaying";
    [queue addAction:[UIAction actionWithHandler:^(UIAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ presentSheet(window, [QueuePage new], YES); });
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    [window addSubview:queue];
    installSave(window);
    SGRGlyphButton *add = [shown.rootViewController valueForKey:@"_add"];
    pickerOnSave = YES;
    add.onTap();
    HARNESS_CHECK(nativeSave.selected);
    checkSheet(shown, PlaylistPicker.class, ^{
        pickerOnSave = NO;
        add.onTap();
        checkSheet(shown, PlaylistPicker.class, ^{
            SGRGlyphButton *footer = [shown.rootViewController valueForKey:@"_queue"];
            footer.onTap();
            checkSheet(shown, QueuePage.class, ^{
                [queue removeFromSuperview];
                [nativeSave removeFromSuperview];
                nativeSave = nil;
                next();
            });
        });
    });
}

void SGRPlayerShowQueue(UIView *from, BOOL fromBar) {
    HARNESS_CHECK(!fromBar);
    queueWindow = from.window;
}
UIControl *SGRPlayerSaveControl(void) { return nativeSave; }
NSString *SGRFireControl(UIControl *control) {
    HARNESS_CHECK(control == nativeSave);
    if (control.selected) presentSheet(control.window, [PlaylistPicker new], NO);
    else [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    return @"primary action";
}

static void buttons(NSInteger first, NSInteger second) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@NO, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeButton1:@(first), SGRKeyLandscapeButton2:@(second),
        SGRKeySavedMark:@(SGRSavedMarkPlainCheck)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

@interface RepeatRestrictions : NSObject
@property(nonatomic) BOOL disallowTogglingRepeatContext, disallowTogglingRepeatTrack;
@end
@implementation RepeatRestrictions
@end

static void checkRepeat(SGRLandscapeLyricsController *screen, UIButton *repeat, BOOL blockContext, BOOL blockTrack, NSArray *modes) {
    RepeatRestrictions *rules = [RepeatRestrictions new];
    rules.disallowTogglingRepeatContext = blockContext;
    rules.disallowTogglingRepeatTrack = blockTrack;
    [SGPlayerState() setValue:rules forKey:@"restrictions"];
    [screen playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(repeat.enabled == (modes.count > 0));
    for (NSNumber *mode in modes) {
        [repeat sendActionsForControlEvents:UIControlEventTouchUpInside];
        [screen playerStateDidReport:SGPlayerState()];
        SPTPlayerOptions *options = SGPlayerState().options;
        HARNESS_CHECK(options.repeatingTrack == (mode.integerValue == 2));
        HARNESS_CHECK(options.repeatingContext == (mode.integerValue == 1 || (mode.integerValue == 2 && !blockContext)));
        HARNESS_CHECK([repeat.tintColor isEqual:mode.integerValue ? UIColor.magentaColor : UIColor.whiteColor]);
    }
}

static void checkUnrelatedSheet(UIWindow *window, dispatch_block_t next) {
    UIWindowScene *scene = window.windowScene;
    UIWindow *shown = landscape(scene);
    installSave(window);
    SGRGlyphButton *add = [shown.rootViewController valueForKey:@"_add"];
    add.onTap();
    HARNESS_CHECK(nativeSave.selected && shown.isKeyWindow && !shown.rootViewController.presentedViewController);
    SGRGlyphButton *devices = [shown.rootViewController valueForKey:@"_route"];
    devices.onTap();
    PlayerSheet *other = presentSheet(window, [UIViewController new], YES);
    HarnessWhen(@"unrequested sheet returns to Spotify's window", ^BOOL {
        return other.childViewControllers.count && window.isKeyWindow;
    }, ^{
        HARNESS_CHECK(!landscape(scene));
        HARNESS_CHECK(other.view.window == window);
        [other dismissViewControllerAnimated:NO completion:^{
            [nativeSave removeFromSuperview];
            nativeSave = nil;
            settings(NO, NO);
            puts("PASS manual entry, escape, queue, landscape picker and unrelated sheet handoff");
            next();
        }];
    });
}

static void checkManual(UIWindow *window, dispatch_block_t next) {
    UIWindowScene *scene = window.windowScene;
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    SGRPlayerRotateLyrics();
    UIWindow *shown = landscape(scene);
    HARNESS_CHECK(shown && subscriptions == 2);
    HARNESS_CHECK([shown conformsToProtocol:@protocol(SGLyricsPiPOverlay)] && [(id<SGLyricsPiPOverlay>)shown lyricsPiPWindow] == window);
    post(UIDeviceOrientationDidChangeNotification);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(landscape(scene) == shown);
    device.orientation = UIDeviceOrientationLandscapeRight;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(landscape(scene) == shown);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
    SGRPlayerRotateLyrics();
    HARNESS_CHECK([landscape(scene).rootViewController accessibilityPerformEscape] && subscriptions == 1);
    HARNESS_CHECK(!landscape(scene));
    SGRPlayerRotateLyrics();
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    HARNESS_CHECK([[screen valueForKey:@"_actions"] count] == 0);
    UIView *controls = [screen valueForKey:@"_controls"];
    NSArray *transport = @[[screen valueForKey:@"_previous"], [screen valueForKey:@"_play"], [screen valueForKey:@"_next"]];
    HARNESS_CHECK(!controls.alpha);
    for (UIView *button in transport) HARNESS_CHECK(![button isDescendantOfView:controls]);
    buttons(SGRLandscapeQueue, SGRLandscapeRepeat);
    [screen.view layoutIfNeeded];
    NSArray<UIButton *> *extras = [screen valueForKey:@"_actions"];
    HARNESS_CHECK(extras.count == 2 && extras.firstObject.tag == SGRLandscapeQueue && extras.lastObject.tag == SGRLandscapeRepeat);
    HARNESS_CHECK([shaderViews objectForKey:@11] == transport[0] && [shaderViews objectForKey:@10] == transport[1] &&
                  [shaderViews objectForKey:@12] == transport[2]);
    HARNESS_CHECK([shaderViews objectForKey:@17] == extras.firstObject && [shaderViews objectForKey:@14] == extras.lastObject);
    buttons(1, 1);
    HARNESS_CHECK([[screen valueForKey:@"_actions"] count] == 1);
    UIButton *queue = [[screen valueForKey:@"_actions"] firstObject];
    [queue sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(queueWindow && queueWindow == landscape(scene));
    [screen rest];
    buttons(3, 4);
    NSArray<UIButton *> *actions = [screen valueForKey:@"_actions"];
    HARNESS_CHECK(actions.count == 2 && !actions.firstObject.alpha && [[screen valueForKey:@"_wake"] isEnabled]);
    [screen wake];
    HARNESS_CHECK(actions.firstObject.alpha && ![[screen valueForKey:@"_wake"] isEnabled]);
    UIButton *shuffle = actions.firstObject, *repeat = actions.lastObject;
    NSTimer *timer = [screen valueForKey:@"_rest"];
    [shuffle sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkRepeat(screen, repeat, NO, NO, @[@1, @2, @0]);
    checkRepeat(screen, repeat, NO, YES, @[@1, @0]);
    checkRepeat(screen, repeat, YES, NO, @[@2, @0]);
    checkRepeat(screen, repeat, YES, YES, @[]);
    puts("PASS repeat 0-1-2-0, 0-1-0, 0-2-0 and disabled");
    HARNESS_CHECK(!timer.valid && [[screen valueForKey:@"_rest"] isValid] && SGPlayerState().options.shufflingContext &&
                  [shuffle.tintColor isEqual:UIColor.magentaColor]);
    SGTitleHarnessLit = UIColor.cyanColor;
    post(SGRNowPlayingArtworkDidChangeNotification);
    HARNESS_CHECK([shuffle.tintColor isEqual:UIColor.cyanColor]);
    SGTitleHarnessLit = nil;
    post(SGRNowPlayingArtworkDidChangeNotification);
    puts("PASS chosen shuffle and repeat wear the player's lit color and follow it");
    installSave(window);
    SGRGlyphButton *add = [screen valueForKey:@"_add"];
    nativeSave.selected = YES;
    [screen playerStateDidChange:SGPlayerState()];
    [screen.view layoutIfNeeded];
    HARNESS_CHECK([shaderViews objectForKey:@15] == add && !add.hidden && add.selected);
    [screen rest];
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(add.enabled && add.alpha == 0);
    nativeSave.enabled = NO;
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!add.enabled && add.alpha == 0);
    [screen wake];
    HARNESS_CHECK(!add.enabled && fabs(add.alpha - .35) < .001);
    [screen rest];
    nativeSave.enabled = YES;
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(add.enabled && add.alpha == 0);
    [screen wake];
    HARNESS_CHECK(add.enabled && add.alpha == 1);
    nativeSave.selected = NO;
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!add.selected);
    buttons(0, 2);
    UIButton *save = [[screen valueForKey:@"_actions"] firstObject];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *original = [defaults volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *choices = original.mutableCopy;
    void (^checkMark)(SGRSavedMark, SGRPlayerAddStyle, BOOL, BOOL, NSString *) =
    ^(SGRSavedMark mark, SGRPlayerAddStyle style, BOOL saved, BOOL enabled, NSString *symbol) {
        choices[SGRKeySavedMark] = @(mark);
        choices[SGRKeyPlayerAddStyle] = @(style);
        [defaults setVolatileDomain:choices forName:NSArgumentDomain];
        nativeSave.selected = saved;
        nativeSave.enabled = enabled;
        [screen playerStateDidChange:SGPlayerState()];
        HARNESS_CHECK([add.glyph.symbol isEqual:symbol] && [save.currentImage.description containsString:symbol]);
        HARNESS_CHECK(add.enabled == enabled && save.enabled == enabled && add.selected == saved);
        if (saved && enabled) HARNESS_CHECK([add.glyph.tintColor isEqual:UIColor.magentaColor] && [save.tintColor isEqual:UIColor.magentaColor]);
    };
    checkMark(SGRSavedMarkHeart, SGRPlayerAddStyleOff, YES, YES, @"heart.fill");
    checkMark(SGRSavedMarkHeart, SGRPlayerAddStyleOff, NO, YES, @"plus.circle");
    checkMark(SGRSavedMarkDot, SGRPlayerAddStyleOff, YES, YES, @"circle.fill");
    HARNESS_CHECK([add.glyph.preferredSymbolConfiguration isEqual:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightMedium]]);
    checkMark(SGRSavedMarkStar, SGRPlayerAddStyleOff, NO, YES, @"star");
    checkMark(SGRSavedMarkHeart, SGRPlayerAddStyleStar, YES, YES, @"star.fill");
    checkMark(SGRSavedMarkHeart, SGRPlayerAddStyleSpotify, YES, YES, @"checkmark.circle.fill");
    checkMark(SGRSavedMarkDot, SGRPlayerAddStyleHeart, NO, YES, @"heart");
    checkMark(SGRSavedMarkDot, SGRPlayerAddStyleHeart, YES, NO, @"checkmark.circle.fill");
    checkMark(SGRSavedMarkDot, SGRPlayerAddStyleHeart, YES, YES, @"heart.fill");
    checkMark(SGRSavedMarkSpotify, SGRPlayerAddStyleOff, YES, YES, @"checkmark.circle.fill");
    checkMark(SGRSavedMarkPlainCheck, SGRPlayerAddStyleOff, NO, YES, @"plus");
    [defaults setVolatileDomain:original forName:NSArgumentDomain];
    UIImage *plus = save.currentImage;
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(nativeSave.selected && save.currentImage != plus && landscape(scene));
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!add.hidden && [add.glyph.symbol isEqual:@"checkmark"]);
    nativeSave.selected = NO;
    SGTitleHarnessState(@"spotify:track:C", @"Next", @"Artist", NO);
    HARNESS_CHECK([add.glyph.symbol isEqual:@"plus"]);
    HARNESS_CHECK([save.tintColor isEqual:UIColor.whiteColor]);
    pickerOnSave = YES;
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(nativeSave.selected);
    checkSheet(screen.view.window, PlaylistPicker.class, ^{
        [screen playerStateDidReport:SGPlayerState()];
        [save sendActionsForControlEvents:UIControlEventTouchUpInside];
        checkSheet(screen.view.window, PlaylistPicker.class, ^{
            HARNESS_CHECK(subscriptions == 2 && [screen accessibilityPerformEscape] && subscriptions == 1);
            [nativeSave removeFromSuperview];
            nativeSave = nil;
            SGRPlayerRotateLyrics();
            NSArray<UIButton *> *reopened = [landscape(scene).rootViewController valueForKey:@"_actions"];
            HARNESS_CHECK(reopened.count == 1 && !reopened.firstObject.enabled);
            checkUnrelatedSheet(window, next);
        });
    });
}

static void options(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeClock:@(enabled), SGRKeyLandscapeProgress:@(enabled), SGRKeyLandscapeTapOnly:@(enabled),
        SGRKeyLandscapeLyricsFirst:@(enabled), SGRKeyLandscapeAwake:@(enabled)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

static void background(SGRPlayerBackgroundKind kind) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyPlayerBackground:@(kind)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

static void checkBackground(SGRLandscapeLyricsController *screen) {
    SGRArtworkField *field = [screen valueForKey:@"_field"];
    background(SGRPlayerBackgroundFluid);
    HARNESS_CHECK(field.fluid && !field.flows && !field.motionHeld);
    background(SGRPlayerBackgroundStill);
    HARNESS_CHECK(!field.fluid && !field.flows);
    background(SGRPlayerBackgroundColours);
    HARNESS_CHECK(field.flows && !field.fluid);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", YES);
    HARNESS_CHECK(field.motionHeld);
    background(SGRPlayerBackgroundBlack);
    UIView *black = field.subviews.lastObject;
    HARNESS_CHECK(black.tag == SGRPlayerBackgroundBlack && field.backdropCovered);
    background(SGRPlayerBackgroundPhoto);
    UIView *photo = field.subviews.lastObject;
    HARNESS_CHECK(!black.superview && photo.tag == SGRPlayerBackgroundPhoto);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    post(NSUserDefaultsDidChangeNotification);
    HARNESS_CHECK(photo.superview == field && field.motionHeld && field.backdropCovered);
    background(SGRPlayerBackgroundAnimated);
    HARNESS_CHECK(!photo.superview && !field.backdropCovered && !field.motionHeld && field.fluid);
    SGRLandscapeCover *cover = [screen valueForKey:@"cover"];
    SGTitleHarnessClip = [NSURL fileURLWithPath:@"/landscape-fixture.mp4"];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    id firstPlayer = [cover valueForKey:@"player"], firstLooper = [cover valueForKey:@"looper"];
    HARNESS_CHECK(firstPlayer && firstLooper && [cover valueForKey:@"clip"] && field.motionHeld);
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyPlayerBackground:@(SGRPlayerBackgroundAnimated), SGRKeyLandscapeArtworkStyle:@(SGRLandscapeArtworkNone)}
        forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
    [screen.view layoutIfNeeded];
    post(SGRPlayerMotionDidChangeNotification);
    post(SGRNowPlayingArtworkDidChangeNotification);
    HARNESS_CHECK(cover.hidden && cover.suppressesClip && ![cover valueForKey:@"player"] && ![cover valueForKey:@"looper"] &&
                  ![cover valueForKey:@"clip"] && !field.motionHeld);
    background(SGRPlayerBackgroundAnimated);
    [screen.view layoutIfNeeded];
    post(SGRNowPlayingArtworkDidChangeNotification);
    id restoredPlayer = [cover valueForKey:@"player"], restoredLooper = [cover valueForKey:@"looper"];
    HARNESS_CHECK(!cover.hidden && !cover.suppressesClip && !CGRectIsEmpty(cover.bounds) && field.motionHeld &&
                  restoredPlayer && restoredPlayer != firstPlayer && restoredLooper && restoredLooper != firstLooper &&
                  [cover valueForKey:@"clip"]);
    SGTitleHarnessClip = nil;
    SGTitleHarnessState(@"spotify:track:no-clip", @"Song", @"Artist", NO);
    HARNESS_CHECK(field.flows && !field.fluid);
    background(SGRPlayerBackgroundVisualiser);
    HARNESS_CHECK(field.fluid && !field.flows);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    puts("PASS landscape artwork modes, pause, local backdrops and no-clip field");
}

static void checkTransport(SGRLandscapeLyricsController *screen, CGSize size, CGFloat trailingInset) {
    UIView *view = screen.view;
    screen.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 0, trailingInset);
    view.bounds = (CGRect){CGPointZero, size};
    [view setNeedsLayout];
    [view layoutIfNeeded];
    CGRect row = CGRectNull;
    NSDictionary *buttons = @{@10:@"_play", @11:@"_previous", @12:@"_next", @13:@"_shuffle", @14:@"_repeat"};
    for (NSNumber *slot in buttons) {
        UIView *button = [screen valueForKey:buttons[slot]];
        HARNESS_CHECK(button && [shaderViews objectForKey:slot] == button);
        row = CGRectUnion(row, [button convertRect:button.bounds toView:view]);
    }
    UIView *transport = [shaderViews objectForKey:@20];
    HARNESS_CHECK(transport && !CGRectIsEmpty(row) && CGRectEqualToRect([transport convertRect:transport.bounds toView:view], row));
    HARNESS_CHECK([transport isDescendantOfView:[screen valueForKey:@"_controls"]]);
    CGPoint empty = CGPointMake(CGRectGetMidX(row), 1);
    HARNESS_CHECK(CGRectContainsPoint(view.bounds, empty));
    for (UIView *element in shaderViews.objectEnumerator)
        HARNESS_CHECK(!CGRectContainsPoint([element convertRect:element.bounds toView:view], empty));
}

static void checkLyricsRow(SGRLandscapeLyricsController *screen) {
    UIView *view = screen.view;
    [view layoutIfNeeded];
    UIView *transport = [shaderViews objectForKey:@20];
    HARNESS_CHECK(transport.alpha == 1 && !transport.hidden);
    CGRect row = CGRectNull;
    NSDictionary *buttons = @{@11:@"_previous", @10:@"_play", @12:@"_next"};
    for (NSNumber *slot in buttons) {
        UIControl *button = [screen valueForKey:buttons[slot]];
        HARNESS_CHECK(button == [shaderViews objectForKey:slot] && button.alpha == 1 && !button.hidden && button.enabled);
        CGRect frame = [button convertRect:button.bounds toView:view];
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        HARNESS_CHECK([view hitTest:center withEvent:nil] == button && button.accessibilityLabel.length);
        row = CGRectUnion(row, frame);
    }
    HARNESS_CHECK(CGRectContainsRect(UIEdgeInsetsInsetRect(view.bounds, view.safeAreaInsets), row));
    HARNESS_CHECK(CGRectEqualToRect([transport convertRect:transport.bounds toView:view], row));
    for (NSString *key in @[@"_stage", @"_mixerHost", @"_scrubber", @"_chorus", @"_close", @"_clock", @"_head",
                            @"_lyricsButton", @"_mixerButton", @"_route", @"_routeName", @"_queue"]) {
        UIView *other = [screen valueForKey:key];
        if (other.alpha && !other.hidden) HARNESS_CHECK(!CGRectIntersectsRect(row, other.frame));
    }
    SGRLandscapeCover *cover = [screen valueForKey:@"_cover"];
    if (cover.framed) HARNESS_CHECK(!CGRectIntersectsRect(row, cover.frame));
    for (UIView *action in [screen valueForKey:@"_actions"]) HARNESS_CHECK(!CGRectIntersectsRect(row, action.frame));
}

void checkLandscapeMixer(UIViewController *screen) {
    UIView *view = screen.view, *stage = [screen valueForKey:@"_stage"], *controls = [screen valueForKey:@"_controls"];
    UIControl *button = [screen valueForKey:@"_mixerButton"];
    CGFloat lines = stage.alpha, player = controls.alpha;
    [UIView performWithoutAnimation:^{ [button sendActionsForControlEvents:UIControlEventTouchUpInside]; }];
    [view layoutIfNeeded];
    UIView *host = [screen valueForKey:@"_mixerHost"];
    CGRect frame = host.frame;
    HARNESS_CHECK(host.superview == view && host.alpha == 1 && !stage.alpha && !controls.alpha);
    if (lines && !player && !CGRectIsEmpty([[screen valueForKey:@"_cover"] frame])) {
        checkLyricsRow((SGRLandscapeLyricsController *)screen);
        HARNESS_CHECK(CGRectEqualToRect(frame, CGRectInset(stage.frame, SGRPlayerSideMargin, 0)));
    }
    HARNESS_CHECK(frame.size.height >= 120 && CGRectContainsRect(UIEdgeInsetsInsetRect(view.bounds, view.safeAreaInsets), frame));
    HARNESS_CHECK([view hitTest:button.center withEvent:nil] == button);
    HARNESS_CHECK([[screen valueForKey:@"_head"] alpha] == 1 && [[screen valueForKey:@"_more"] alpha] == 1);
    for (NSString *key in @[@"_head", @"_title", @"_artist", @"_add", @"_refuse", @"_more", @"_close", @"_clock",
                            @"_scrubber", @"_chorus", @"_transport", @"_lyricsButton", @"_mixerButton", @"_route", @"_routeName", @"_queue"]) {
        UIView *part = [screen valueForKey:key];
        if (part.hidden || !part.alpha || [part isDescendantOfView:controls]) continue;
        CGRect box = [part convertRect:part.bounds toView:view];
        if ([part isKindOfClass:SGRChorusButton.class]) {
            UIEdgeInsets reach = ((SGRChorusButton *)part).reach;
            box = UIEdgeInsetsInsetRect(box, UIEdgeInsetsMake(-reach.top, -reach.left, -reach.bottom, -reach.right));
        }
        if (CGRectIntersectsRect(frame, box))
            HARNESS_FAIL(@"mixer %@ overlaps %@ %@", NSStringFromCGRect(frame), key, NSStringFromCGRect(box));
    }
    for (UIView *action in [screen valueForKey:@"_actions"]) HARNESS_CHECK(!CGRectIntersectsRect(frame, action.frame));
    CGPoint bottom = CGPointMake(CGRectGetMidX(frame), CGRectGetMaxY(frame) - 4);
    HARNESS_CHECK([[view hitTest:bottom withEvent:nil] isDescendantOfView:host]);
    [UIView performWithoutAnimation:^{ [button sendActionsForControlEvents:UIControlEventTouchUpInside]; }];
    HARNESS_CHECK(!host.alpha && stage.alpha == lines && controls.alpha == player);
}

static UIView *checkQuality(SGRLandscapeLyricsController *screen, NSString *text) {
    UIView *view = screen.view;
    [view layoutIfNeeded];
    SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
    UIView *badge = SGAudioQualityShownBadge(view);
    HARNESS_CHECK(badge && [[badge valueForKey:@"text"] isEqual:text] && badge.superview == bar.superview);
    HARNESS_CHECK(badge.isAccessibilityElement && bar.isAccessibilityElement);
    CGRect chip = [badge convertRect:badge.bounds toView:bar];
    HARNESS_CHECK(CGRectGetMinX(chip) >= bar.played.intrinsicContentSize.width + 8);
    HARNESS_CHECK(CGRectGetMaxX(chip) <= bar.bounds.size.width - bar.left.intrinsicContentSize.width - 8);
    HARNESS_CHECK([view hitTest:[badge.superview convertPoint:badge.center toView:view] withEvent:nil] == badge);
    HARNESS_CHECK(![badge pointInside:CGPointMake(CGRectGetMidX(badge.bounds), CGRectGetMaxY(badge.bounds) + 1) withEvent:nil]);
    for (NSString *key in @[@"_transport", @"_stage", @"_mixerHost", @"_footShade", @"_lyricsButton", @"_queue", @"_route", @"_mixerButton"]) {
        UIView *other = [screen valueForKey:key];
        if (other.window && other.alpha && !other.hidden) {
            CGRect box = [other convertRect:other.bounds toView:bar];
            if (CGRectIntersectsRect(chip, box))
                HARNESS_FAIL(@"quality badge %@ overlaps %@ %@", NSStringFromCGRect(chip), key, NSStringFromCGRect(box));
        }
    }
    return badge;
}

static void checkChorusTarget(SGRLandscapeLyricsController *screen) {
    SGTitleHarnessState(@"spotify:track:chorus", @"Chorus", @"Artist", NO);
    SGRChorusRead();
    SGRChorusButton *chorus = [screen valueForKey:@"_chorus"];
    SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
    HARNESS_CHECK(SGRChorusAhead() && !chorus.hidden);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyPlayerAudioQuality];
    SGAudioQualitySettingChanged();
    SGTitleHarnessQuality(5);
    UIView *badge = checkQuality(screen, @"Lossless");
    HARNESS_CHECK(!chorus.hidden && CGRectGetMaxX(badge.frame) + 8 <= CGRectGetMinX(chorus.frame));
    HARNESS_CHECK(fabs(CGRectGetMidX(CGRectUnion(badge.frame, chorus.frame)) - bar.center.x) < 0.5);
    [screen rest];
    HARNESS_CHECK(!SGAudioQualityShownBadge(screen.view));
    [screen wake];
    checkQuality(screen, @"Lossless");
    [screen setMixerOpen:YES];
    [screen.view layoutIfNeeded];
    if (!bar.alpha) HARNESS_CHECK(!SGAudioQualityShownBadge(screen.view));
    else checkQuality(screen, @"Lossless");
    [screen setMixerOpen:NO];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlayerAudioQuality];
    SGAudioQualitySettingChanged();
    HARNESS_CHECK(!SGAudioQualityShownBadge(screen.view));
    UIFont *original = bar.played.font;
    for (UIContentSizeCategory category in @[UIContentSizeCategoryLarge, UIContentSizeCategoryExtraExtraLarge]) {
        UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category];
        bar.played.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote compatibleWithTraitCollection:traits];
        [bar setNeedsLayout];
        [screen.view setNeedsLayout];
        checkLyricsRow(screen);
        UIEdgeInsets reach = chorus.reach;
        CGRect target = UIEdgeInsetsInsetRect(chorus.frame, UIEdgeInsetsMake(-reach.top, -reach.left, -reach.bottom, -reach.right));
        UIView *row = [shaderViews objectForKey:@20];
        HARNESS_CHECK(!CGRectIntersectsRect(target, row.frame));
        CGPoint lowerEdge = CGPointMake(CGRectGetMidX(target), CGRectGetMaxY(target) - 0.5);
        HARNESS_CHECK([screen.view hitTest:lowerEdge withEvent:nil] == chorus);
        UIView *stage = [screen valueForKey:@"_stage"];
        HARNESS_CHECK(!CGRectIntersectsRect(stage.frame, CGRectUnion(target, bar.frame)));
        checkLandscapeMixer(screen);
        HARNESS_CHECK(bar.alpha == 1 && chorus.alpha == 1 && [screen.view hitTest:lowerEdge withEvent:nil] == chorus);
    }
    bar.played.font = original;
    [bar setNeedsLayout];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    SGRChorusRead();
}

static NSArray<NSNumber *> *sungLines(SGRLandscapeLyricsController *screen);
static void checkSungLines(SGRLandscapeLyricsController *screen, NSString *name, NSArray<NSNumber *> *before);

static void checkLyricsTransport(SGRLandscapeLyricsController *screen) {
    struct {
        SGRLandscapeArtworkStyle style;
        BOOL cinema, right;
        CGFloat width, height, inset;
    } cases[] = {
        {SGRLandscapeArtworkFill, NO, NO, 667, 375, 0},
        {SGRLandscapeArtworkFill, NO, YES, 844, 390, 47},
        {SGRLandscapeArtworkCentred, NO, NO, 932, 430, 64},
        {SGRLandscapeArtworkCentred, NO, YES, 667, 375, 0},
        {SGRLandscapeArtworkNone, NO, NO, 667, 375, 0},
        {SGRLandscapeArtworkNone, NO, NO, 844, 390, 47},
        {SGRLandscapeArtworkNone, NO, NO, 926, 428, 47},
        {SGRLandscapeArtworkFill, YES, NO, 932, 430, 64},
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{
            SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO, SGRKeyLandscapeProgress:@YES, SGRKeyLandscapeClock:@YES,
            SGRKeyPlayerChorusButton:@(cases[i].style == SGRLandscapeArtworkNone),
            SGRKeyLandscapeButton1:@(SGRLandscapeSave), SGRKeyLandscapeButton2:@(SGRLandscapeQueue),
            SGRKeyLandscapeArtworkStyle:@(cases[i].style), SGRKeyLandscapeCinema:@(cases[i].cinema), SGRKeyLandscapeRight:@(cases[i].right)
        } forName:NSArgumentDomain];
        post(NSUserDefaultsDidChangeNotification);
        CGFloat inset = cases[i].inset;
        screen.additionalSafeAreaInsets = UIEdgeInsetsMake(0, inset, inset ? 21 : 0, inset);
        screen.view.bounds = CGRectMake(0, 0, cases[i].width, cases[i].height);
        [screen.view setNeedsLayout];
        HARNESS_CHECK([[screen valueForKey:@"_actions"] count] == 2 && ![[screen valueForKey:@"_scrubber"] isHidden]);
        checkLyricsRow(screen);
        if (cases[i].style == SGRLandscapeArtworkFill && !cases[i].cinema) {
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyPlayerAudioQuality];
            SGAudioQualitySettingChanged();
            SGTitleHarnessQuality(5);
            UIView *badge = checkQuality(screen, @"Lossless");
            UIColor *ink = [badge valueForKey:@"inkColor"], *fill = [badge valueForKey:@"fillColor"];
            CGFloat white, alpha;
            HARNESS_CHECK(!badge.layer.compositingFilter && [ink isEqual:UIColor.whiteColor]);
            HARNESS_CHECK([fill getWhite:&white alpha:&alpha]);
            CGFloat overWhite = white * alpha + (1 - alpha);
            CGFloat luminance = pow((overWhite + 0.055) / 1.055, 2.4);
            HARNESS_CHECK(1.05 / (luminance + 0.05) >= 4.5);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlayerAudioQuality];
            SGAudioQualitySettingChanged();
        }
        if (cases[i].style == SGRLandscapeArtworkNone) {
            checkChorusTarget(screen);
            [screen.view layoutIfNeeded];
            UIView *stage = [screen valueForKey:@"_stage"];
            HARNESS_CHECK(CGRectGetMinY(stage.frame) >= CGRectGetMaxY([[screen valueForKey:@"_head"] frame]));
            NSArray *sung = sungLines(screen);
            [screen rest];
            [screen.view layoutIfNeeded];
            HARNESS_CHECK([[screen valueForKey:@"alone"] boolValue]);
            HARNESS_CHECK(!CGRectIntersectsRect(stage.frame, [[screen valueForKey:@"_clock"] frame]));
            checkSungLines(screen, @"No artwork resting", sung);
            [screen wake];
            [screen.view layoutIfNeeded];
            checkSungLines(screen, @"No artwork awake", sung);
        }
    }
    [screen setMixerOpen:YES];
    checkLyricsRow(screen);
    [screen setMixerOpen:NO];
    checkLyricsRow(screen);
    [screen rest];
    HARNESS_CHECK([[screen valueForKey:@"alone"] boolValue] && ![[shaderViews objectForKey:@20] alpha]);
    [screen wake];
    checkLyricsRow(screen);
    for (NSString *key in @[@"_previous", @"_play", @"_next"]) {
        NSTimer *timer = [screen valueForKey:@"_rest"];
        UIControl *button = [screen valueForKey:key];
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(timer && !timer.valid && [[screen valueForKey:@"_rest"] isValid]);
        if ([key isEqual:@"_previous"]) HARNESS_CHECK(landscapeCommand == @selector(skipToPreviousTrackWithOptions:));
        else if ([key isEqual:@"_play"]) HARNESS_CHECK(landscapeCommand == @selector(pause:));
        else HARNESS_CHECK(landscapeCommand == @selector(skipToNextTrackWithOptions:));
    }
}

@interface SGRKaraokeView (Harness)
- (CGFloat)restingAnchor;
@end

// Where the sung line rests on the screen with each Active line position.
static NSArray<NSNumber *> *sungLines(SGRLandscapeLyricsController *screen) {
    SGRKaraokeView *lyrics = [screen valueForKey:@"_lyrics"];
    HARNESS_CHECK(lyrics.landscapePlayerColumn && lyrics.sizePlace == SGRLyricsPlaceFullScreen);
    [lyrics setValue:[UIFont systemFontOfSize:30] forKey:@"_font"];
    NSMutableArray<NSNumber *> *places = [NSMutableArray array];
    for (NSInteger position = SGRLyricsAnchorDefault; position <= SGRLyricsAnchorCenter; position++) {
        [lyrics setValue:@(position) forKey:@"_anchor"];
        [places addObject:@([lyrics convertPoint:CGPointMake(0, lyrics.restingAnchor) toView:screen.view].y)];
    }
    return places;
}

static void checkSungLines(SGRLandscapeLyricsController *screen, NSString *name, NSArray<NSNumber *> *before) {
    NSArray<NSNumber *> *now = sungLines(screen);
    for (NSUInteger i = 0; i < before.count; i++)
        if (fabs(now[i].doubleValue - before[i].doubleValue) >= 0.5)
            HARNESS_FAIL(@"%@: the sung line at position %lu went from %@ to %@", name, (unsigned long)i, before[i], now[i]);
}

static void checkLyricsLayout(SGRLandscapeLyricsController *screen, NSString *name, CGFloat before, BOOL cinema, BOOL fill) {
    UIView *view = screen.view, *stage = [screen valueForKey:@"_stage"];
    // What a DJ's song adds to the title's row.
    for (NSString *key in @[@"_add", @"_refuse"]) [[screen valueForKey:key] setHidden:NO];
    [view setNeedsLayout];
    checkLyricsRow(screen);
    // An iPhone on its side has no inset on top; the Mac window's title bar may leave one.
    UIEdgeInsets insets = view.safeAreaInsets;
    CGFloat titleBar = insets.top;
    insets.top = 0;
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, insets);
    CGFloat tall = CGRectGetHeight(stage.frame) + (cinema ? 0 : titleBar);
    if (tall < before * (cinema ? 1.5 : 1.3) || !CGRectContainsRect(safe, CGRectInset(stage.frame, SGRPlayerSideMargin, 0)))
        HARNESS_FAIL(@"%@: lines %@ in %@, %g pt tall before", name, NSStringFromCGRect(stage.frame), NSStringFromCGRect(safe), before);

    NSMutableDictionary<NSString *, UIView *> *parts = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"_close", @"_clock", @"_head", @"_add", @"_refuse", @"_more", @"_previous", @"_play", @"_next",
                            @"_scrubber", @"_lyricsButton", @"_mixerButton", @"_route", @"_queue", @"_stage"]) {
        UIView *part = [screen valueForKey:key];
        if (part && !part.hidden) parts[key] = part;
    }
    for (UIButton *action in [screen valueForKey:@"_actions"]) parts[[NSString stringWithFormat:@"action %ld", (long)action.tag]] = action;
    SGRLandscapeCover *cover = [screen valueForKey:@"_cover"];
    if (cover.framed) {
        parts[@"_cover"] = cover;
        HARNESS_CHECK(cover.bounds.size.width == cover.bounds.size.height && cover.bounds.size.width + titleBar >= 140);
    }
    NSArray<NSString *> *keys = parts.allKeys;
    CGRect route = [[screen valueForKey:@"_routeName"] frame];
    for (NSUInteger i = 0; i < keys.count; i++) {
        UIView *part = parts[keys[i]];
        CGRect frame = [part convertRect:part.bounds toView:view];
        if ([part isKindOfClass:UIControl.class]) {
            CGRect glyph = CGRectInset(frame, 12, 12);
            if (part.alpha != 1 || frame.size.width < 44 || frame.size.height < 44 || !CGRectContainsRect(safe, glyph) ||
                (part != parts[@"_scrubber"] && CGRectIntersectsRect(route, glyph)))
                HARNESS_FAIL(@"%@: %@ at %@, the route's name at %@", name, keys[i], NSStringFromCGRect(frame), NSStringFromCGRect(route));
        }
        for (NSUInteger j = i + 1; j < keys.count; j++) {
            UIView *other = parts[keys[j]];
            CGRect second = [other convertRect:other.bounds toView:view];
            if (CGRectIntersectsRect(frame, second))
                HARNESS_FAIL(@"%@: %@ %@ over %@ %@", name, keys[i], NSStringFromCGRect(frame), keys[j], NSStringFromCGRect(second));
        }
    }
    HARNESS_CHECK(CGRectGetWidth([parts[@"_head"] frame]) >= 120 && CGRectContainsRect(safe, route) && CGRectGetWidth(route) >= 70);
    HARNESS_CHECK(!CGRectIntersectsRect(route, parts[@"_lyricsButton"].frame) && !CGRectIntersectsRect(route, stage.frame));
    SGRChorusButton *chorus = [screen valueForKey:@"_chorus"];
    HARNESS_CHECK(chorus.hidden == !parts[@"_scrubber"]);
    if (!chorus.hidden) {
        UIEdgeInsets reach = chorus.reach;
        CGRect target = UIEdgeInsetsInsetRect(chorus.frame, UIEdgeInsetsMake(-reach.top, -reach.left, -reach.bottom, -reach.right));
        for (NSString *key in keys)
            if (![key isEqual:@"_scrubber"]) HARNESS_CHECK(!CGRectIntersectsRect(target, [parts[key] convertRect:parts[key].bounds toView:view]));
    }
    // On a bare picture the row stands on a shade; Cinema has its scrim and a framed cover stands over the row.
    UIView *shade = [screen valueForKey:@"_footShade"];
    HARNESS_CHECK((shade.layer.backgroundColor != NULL) == fill);
    if (fill) HARNESS_CHECK(CGRectContainsRect(shade.frame, CGRectUnion(route, parts[@"_queue"].frame)));

    NSArray<NSNumber *> *sung = sungLines(screen);
    CGRect lines = stage.frame;
    HARNESS_CHECK(fabs(sung[SGRLyricsAnchorCenter].doubleValue + [UIFont systemFontOfSize:30].lineHeight / 2 - CGRectGetMidY(lines)) < 0.5);
    HARNESS_CHECK(sung[SGRLyricsAnchorTop].doubleValue > CGRectGetMinY(lines));
    [screen rest];
    [view layoutIfNeeded];
    HARNESS_CHECK([[screen valueForKey:@"alone"] boolValue] && !shade.alpha);
    checkSungLines(screen, [name stringByAppendingString:@", resting"], sung);
    HARNESS_CHECK(cinema ? CGRectEqualToRect(stage.frame, lines) : CGRectGetMaxY(stage.frame) == CGRectGetMaxY(lines));
    [screen wake];
    [view layoutIfNeeded];
    HARNESS_CHECK(shade.alpha == 1 && CGRectEqualToRect(stage.frame, lines));
    checkSungLines(screen, [name stringByAppendingString:@", awake again"], sung);
}

// Open lyrics have their column to themselves, on every phone and with every choice of buttons.
static void checkLyricsLayouts(SGRLandscapeLyricsController *screen) {
    // The lines' height with the footer and the title still in their column.
    const struct { CGFloat width, height, side, bottom, before; } phones[] = {
        {667, 375, 0, 0, 209}, {812, 375, 44, 21, 209}, {844, 390, 47, 21, 218}, {926, 428, 47, 21, 242},
    };
    const struct { NSString *name; SGRLandscapeArtworkStyle style; BOOL cinema, right; } layouts[] = {
        {@"cinema", SGRLandscapeArtworkFill, YES, NO},
        {@"fill", SGRLandscapeArtworkFill, NO, NO}, {@"fill right", SGRLandscapeArtworkFill, NO, YES},
        {@"card", SGRLandscapeArtworkCentred, NO, NO}, {@"card right", SGRLandscapeArtworkCentred, NO, YES},
    };
    UIView *view = screen.view, *mixer = [screen valueForKey:@"_mixerButton"];
    HARNESS_CHECK(mixer);
    NSUInteger checked = 0;
    for (size_t p = 0; p < sizeof phones / sizeof *phones; p++) for (size_t l = 0; l < sizeof layouts / sizeof *layouts; l++) {
        screen.additionalSafeAreaInsets = UIEdgeInsetsMake(0, phones[p].side, phones[p].bottom, phones[p].side);
        view.bounds = CGRectMake(0, 0, phones[p].width, phones[p].height);
        for (int choice = 0; choice < 12; choice++) {
            NSInteger chosen = choice / 4;
            BOOL progress = choice & 1, sing = choice & 2, clock = chosen != 1;
            [NSUserDefaults.standardUserDefaults setVolatileDomain:@{
                SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO, SGRKeyPlayerChorusButton:@YES,
                SGRKeyLandscapeProgress:@(progress), SGRKeyLandscapeClock:@(clock),
                SGRKeyLandscapeButton1:@(chosen > 0 ? SGRLandscapeRepeat : SGRLandscapeNone),
                SGRKeyLandscapeButton2:@(chosen > 1 ? SGRLandscapeShuffle : SGRLandscapeNone),
                SGRKeyLandscapeArtworkStyle:@(layouts[l].style), SGRKeyLandscapeCinema:@(layouts[l].cinema),
                SGRKeyLandscapeRight:@(layouts[l].right)
            } forName:NSArgumentDomain];
            post(NSUserDefaultsDidChangeNotification);
            if (!checked) {
                post(SGRKeyPlayerHideLyricsRotate);
                SGTitleHarnessState(@"spotify:track:chorus", @"A title far too long for the room beside its buttons", @"Artist", NO);
                SGRChorusRead();
            }
            [screen setValue:sing ? mixer : nil forKey:@"_mixerButton"];
            mixer.hidden = !sing;
            NSString *name = [NSString stringWithFormat:@"%@ %gx%g progress %d clock %d sing %d buttons %ld", layouts[l].name,
                              phones[p].width, phones[p].height, progress, clock, sing, (long)chosen];
            checkLyricsLayout(screen, name, phones[p].before, layouts[l].cinema, layouts[l].style == SGRLandscapeArtworkFill && !layouts[l].cinema);
            if (sing && chosen == 2) checkLandscapeMixer(screen);
            checked++;
        }
    }
    [screen setValue:mixer forKey:@"_mixerButton"];
    mixer.hidden = NO;
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    SGRChorusRead();
    printf("PASS %lu landscape lyrics layouts: height, no overlap, still sung line, mixer\n", (unsigned long)checked);
}

static void hideRotationButton(BOOL hidden) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *settings = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy];
    settings[SGRKeyPlayerHideLyricsRotate] = hidden ? @YES : nil;
    [defaults setVolatileDomain:settings forName:NSArgumentDomain];
    post(SGRKeyPlayerHideLyricsRotate);
}

static void checkLyricHit(UIWindowScene *scene) {
    // The geometry stub never delivers UIKit's rotation transition. Open on an already turned scene.
    UIInterfaceOrientation previous = sceneOrientation;
    sceneOrientation = UIInterfaceOrientationLandscapeLeft;
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeProgress:@YES, SGRKeyPlayerLyricLine:@YES, SGRKeyPlayerHideLyricsRotate:@YES} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
    SGRPlayerShowLandscape(YES);
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    UIView *view = screen.view;
    HARNESS_CHECK(view.window.alpha == 1);
    view.traitOverrides.displayScale = 2;
    view.bounds = CGRectMake(0, 0, 844, 390);
    [screen viewDidAppear:NO];
    UIView *close = [screen valueForKey:@"_close"], *more = [screen valueForKey:@"_more"];
    HARNESS_CHECK(close.hidden);
    hideRotationButton(NO);
    HARNESS_CHECK(!close.hidden && close.alpha == 1);
    hideRotationButton(YES);
    HARNESS_CHECK(close.hidden);
    [screen showButtons:NO];
    HARNESS_CHECK(close.hidden && !more.alpha);
    [screen showButtons:YES];
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(close.hidden && more.alpha == 1 && [shaderViews objectForKey:@4] == close);
    HARNESS_CHECK([view hitTest:close.center withEvent:nil] != close);
    UIView *line = [screen valueForKey:@"_line"];
    SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
    SGRGlyphButton *button = [screen valueForKey:@"_lyricsButton"];
    SGMarqueeLabel *title = [screen valueForKey:@"_title"], *artist = [screen valueForKey:@"_artist"];
    view.bounds = CGRectMake(0, 0, 390, 844);
    [view layoutIfNeeded];
    HARNESS_CHECK(title.held && artist.held && title.scrollingPaused && artist.scrollingPaused);
    view.bounds = CGRectMake(0, 0, 844, 390);
    [view layoutIfNeeded];
    HARNESS_CHECK(!title.held && !artist.held && !title.scrollingPaused && !artist.scrollingPaused);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyPlayerAudioQuality];
    SGAudioQualitySettingChanged();
    SGTitleHarnessQuality(6);
    checkQuality(screen, @"Lossless 24-bit");
    Method category = class_getInstanceMethod(UIApplication.class, @selector(preferredContentSizeCategory));
    IMP xxl = imp_implementationWithBlock(^UIContentSizeCategory(id app) { return UIContentSizeCategoryExtraExtraLarge; });
    IMP original = method_setImplementation(category, xxl);
    screen.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryExtraExtraLarge;
    view.bounds = CGRectMake(0, 0, 667, 375);
    [view layoutIfNeeded];
    HARNESS_CHECK([screen valueForKey:@"_volume"] && [line.accessibilityLabel isEqual:@"Verse"] && !line.hidden);
    HARNESS_CHECK(CGRectGetMaxY(line.frame) < CGRectGetMinY(bar.frame));
    CGPoint compactRail = [bar convertPoint:CGPointMake(16, 14) toView:view];
    HARNESS_CHECK([view hitTest:compactRail withEvent:nil] == bar);
    method_setImplementation(category, original);
    imp_removeBlock(xxl);
    [screen.traitOverrides removeTrait:[UITraitPreferredContentSizeCategory class]];
    view.bounds = CGRectMake(0, 0, 844, 390);
    SGTitleHarnessQuality(3);
    checkQuality(screen, @"High Quality");
    SGPlayerSetVoice(YES);
    [view layoutIfNeeded];
    HARNESS_CHECK(!SGAudioQualityShownBadge(view));
    SGPlayerSetVoice(NO);
    checkQuality(screen, @"High Quality");
    bar.hidden = YES;
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(!SGAudioQualityShownBadge(view));
    bar.hidden = NO;
    [view setNeedsLayout];
    checkQuality(screen, @"High Quality");
    NSTimer *progress = [screen valueForKey:@"_progress"];
    HARNESS_CHECK(progress.valid && [line.accessibilityLabel isEqual:@"Verse"]);
    [screen setMixerOpen:YES];
    HARNESS_CHECK(!progress.valid && !line.accessibilityLabel);
    HARNESS_CHECK(!SGAudioQualityShownBadge(view));
    [screen setMixerOpen:NO];
    checkQuality(screen, @"High Quality");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlayerAudioQuality];
    SGAudioQualitySettingChanged();
    HARNESS_CHECK([[screen valueForKey:@"_progress"] isValid]);
    checkLandscapeMixer(screen);
    for (int pass = 0; pass < 2; pass++) {
        [view layoutIfNeeded];
        HARNESS_CHECK([line.accessibilityLabel isEqual:@"Verse"] && !bar.hidden);
        CGPoint top = [line convertPoint:CGPointMake(16, 1) toView:view];
        CGPoint bottom = [line convertPoint:CGPointMake(16, CGRectGetHeight(line.bounds) - 1) toView:view];
        HARNESS_CHECK([view hitTest:top withEvent:nil] == line);
        UIView *hit = [view hitTest:bottom withEvent:nil];
        HARNESS_CHECK(hit == line);
        CGPoint rail = [bar convertPoint:CGPointMake(16, 14) toView:view];
        HARNESS_CHECK([view hitTest:rail withEvent:nil] == bar);
        HARNESS_CHECK([hit accessibilityActivate] && SGRPlayerLyricsOpen() && landscapeSeek == -1);
        UIView *clock = [screen valueForKey:@"_clock"];
        HARNESS_CHECK(CGRectGetMinY(close.frame) > view.safeAreaInsets.top &&
                      close.center.y == more.center.y && clock.center.y == close.center.y);
        HARNESS_CHECK(CGRectGetMinX(close.frame) >= view.safeAreaInsets.left &&
                      CGRectGetMaxX(close.frame) <= CGRectGetMinX(clock.frame) &&
                      CGRectGetMaxY(clock.frame) < CGRectGetMinY(bar.frame));
        checkLyricsRow(screen);
        if (pass == 1) {
            checkLyricsTransport(screen);
            checkLyricsLayouts(screen);
        }
        button.onTap();
        HARNESS_CHECK(!SGRPlayerLyricsOpen());
        HARNESS_CHECK([[shaderViews objectForKey:@20] isDescendantOfView:[screen valueForKey:@"_controls"]]);
    }
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    UIDeviceOrientation tilt = device.orientation;
    device.orientation = UIDeviceOrientationPortrait;
    sceneOrientation = previous;
    SGRPlayerShowLandscape(NO);
    device.orientation = tilt;
    hideRotationButton(NO);
    puts("PASS landscape lyric and scrubber hits before and after closing lyrics");
}

static void checkDetails(UIWindowScene *scene) {
    UIApplication *app = UIApplication.sharedApplication;
    SGRPlayerShowLandscape(NO);
    SGTitleHarnessLyricsClosed = YES;
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    SGRPlayerShowLandscape(YES);
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    UIView *stage = [screen valueForKey:@"_stage"];
    UILabel *clock = [screen valueForKey:@"_clock"];
    SGRPlayerScrubber *progress = [screen valueForKey:@"_scrubber"];
    HARNESS_CHECK(screen && !stage.alpha && clock.hidden && progress.hidden);
    UIView *close = [screen valueForKey:@"_close"];
    HARNESS_CHECK(close && !close.hidden && close.alpha == 1);
    checkTransport(screen, CGSizeMake(667, 375), 0);
    checkTransport(screen, CGSizeMake(932, 430), 64);
    checkBackground(screen);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(NO);
    [UIView performWithoutAnimation:^{ checkLyricHit(scene); }];
    options(YES);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(YES);
    screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    [screen viewDidAppear:NO];
    stage = [screen valueForKey:@"_stage"];
    clock = [screen valueForKey:@"_clock"];
    progress = [screen valueForKey:@"_scrubber"];
    HARNESS_CHECK(stage.superview && !SGRPlayerLyricsOpen() && app.idleTimerDisabled);
    [screen.view layoutIfNeeded];
    UIView *group = [screen valueForKey:@"_controls"];
    HARNESS_CHECK(!group.alpha && ![[shaderViews objectForKey:@20] isDescendantOfView:group]);
    SGTitleHarnessLoading = YES;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(!stage.alpha);
    SGTitleHarnessLoading = NO;
    SGTitleHarnessMissingLines = YES;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(!stage.alpha);
    SGTitleHarnessMissingLines = NO;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(stage.alpha && stage.superview && !SGRPlayerLyricsOpen());
    NSTimer *wall = [screen valueForKey:@"_clockTimer"], *tick = [screen valueForKey:@"_progress"];
    UILabel *elapsed = [progress valueForKey:@"_played"], *remaining = [progress valueForKey:@"_left"];
    HARNESS_CHECK(!clock.hidden && clock.text.length && wall.valid && tick.valid && !progress.hidden && [elapsed.text isEqual:@"0:30"]);
    [screen setMixerOpen:YES];
    HARNESS_CHECK(tick.valid && !stage.alpha);
    SGTitleHarnessMissingLines = YES;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(!tick.valid);
    SGTitleHarnessMissingLines = NO;
    SGRPlayerLandscapeLinesChanged();
    tick = [screen valueForKey:@"_progress"];
    HARNESS_CHECK(tick.valid && !stage.alpha && [[screen valueForKeyPath:@"lyrics.renderingSuspended"] boolValue]);
    [screen setMixerOpen:NO];
    HARNESS_CHECK(stage.alpha && ![[screen valueForKeyPath:@"lyrics.renderingSuspended"] boolValue]);
    clock.text = nil;
    [wall fire];
    HARNESS_CHECK(clock.text.length);
    [SGPlayerState() setValue:@64 forKey:@"position"];
    [tick fire];
    HARNESS_CHECK([elapsed.text isEqual:@"1:04"] && [remaining.text isEqual:@"-1:56"]);
    progress.bounds = CGRectMake(0, 0, 180, 52);
    LandscapeTouch *touch = [LandscapeTouch new];
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(26, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    [screen playerStateDidReport:SGPlayerState()];
    [tick fire];
    HARNESS_CHECK(landscapeSeek == -1 && [elapsed.text isEqual:@"1:30"]);
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == 90 && ![screen valueForKey:@"_rest"]);
    landscapeSeek = -1;
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(56, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    SGTitleHarnessState(@"spotify:track:B", @"Next", @"Artist", NO);
    touch.at = CGPointMake(71, 10);
    HARNESS_CHECK(![progress continueTrackingWithTouch:touch withEvent:nil]);
    [tick fire];
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == -1 && [elapsed.text isEqual:@"0:30"]);
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(86, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    HARNESS_CHECK(landscapeSeek == -1);
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == 45);
    HARNESS_CHECK(progress.enabled);
    [progress accessibilityIncrement];
    HARNESS_CHECK(landscapeSeek == 60 && [elapsed.text isEqual:@"1:00"]);
    puts("PASS interrupted scrub, fresh drag and accessibility adjustment");
    UITapGestureRecognizer *wake = [screen valueForKey:@"_wake"];
    UIView *controls = [screen valueForKey:@"_close"];
    [screen rest];
    HARNESS_CHECK(wake.enabled && !controls.alpha && !tick.valid);
    [screen wake];
    HARNESS_CHECK(!wake.enabled && controls.alpha && ![screen valueForKey:@"_rest"]);
    tick = [screen valueForKey:@"_progress"];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", YES);
    HARNESS_CHECK(!app.idleTimerDisabled && !tick.valid && [elapsed.text isEqual:@"0:30"]);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification]) {
        BOOL sceneEvent = [name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification];
        wall = [screen valueForKey:@"_clockTimer"];
        tick = [screen valueForKey:@"_progress"];
        [NSNotificationCenter.defaultCenter postNotificationName:name object:sceneEvent ? scene : nil];
        HARNESS_CHECK(!app.idleTimerDisabled && !wall.valid && !tick.valid);
        [NSNotificationCenter.defaultCenter postNotificationName:sceneEvent ? UISceneDidActivateNotification : UIApplicationDidBecomeActiveNotification
                                                          object:sceneEvent ? scene : nil];
        HARNESS_CHECK(app.idleTimerDisabled);
    }
    SGTitleHarnessLyricsClosed = NO;
    options(NO);
    HARNESS_CHECK(!app.idleTimerDisabled && clock.hidden && progress.hidden && ![screen valueForKey:@"_clockTimer"]);
    NSTimer *rest = [screen valueForKey:@"_rest"];
    HARNESS_CHECK(rest.valid);
    [rest fire];
    HARNESS_CHECK(wake.enabled && !controls.alpha);
    app.idleTimerDisabled = YES;
    options(YES);
    options(NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    app.idleTimerDisabled = NO;
    NSObject *other = [NSObject new];
    SGRLyricsHoldAwake(other, YES);
    options(YES);
    options(NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    SGRLyricsHoldAwake(other, NO);
    HARNESS_CHECK(!app.idleTimerDisabled);
    options(YES);
    wall = [screen valueForKey:@"_clockTimer"];
    tick = [screen valueForKey:@"_progress"];
    HARNESS_CHECK(app.idleTimerDisabled && wall.valid && tick.valid);
    SGRKaraokeView *lyrics = [screen valueForKey:@"_lyrics"];
    SGRPlayerShowLandscape(NO);
    HARNESS_CHECK(!app.idleTimerDisabled && !wall.valid && !tick.valid && !progress.enabled);
    HARNESS_CHECK(lyrics.window && !lyrics.renderingSuspended);
    SGRPlayerShowLandscape(YES);
    [landscape(scene).rootViewController viewDidAppear:NO];
    HARNESS_CHECK(app.idleTimerDisabled);
    puts("PASS landscape lyrics-first, clock, progress, seek, hide and shared idle timer");
}

typedef _TtC19NowPlaying_ViewImpl24NowPlayingViewController TestPlayer;
extern BOOL landscapeTransitioning;

static LandscapeDismissal *startDismissal(TestPlayer *player) {
    player.dismissal = [LandscapeDismissal new];
    [player viewWillDisappear:YES];
    HARNESS_CHECK(player.dismissal.completion);
    return player.dismissal;
}

static void finishDismissal(TestPlayer *player, BOOL cancelled) {
    LandscapeDismissal *transition = player.dismissal;
    transition.isCancelled = cancelled;
    transition.completion((id)transition);
    player.dismissal = nil;
}

static void checkReplacement(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    [player viewDidLayoutSubviews];
    startDismissal(player);
    TestPlayer *replacement = [TestPlayer new];
    [window addSubview:replacement.view];
    [replacement viewDidLayoutSubviews];
    finishDismissal(player, YES);
    dispatch_async(dispatch_get_main_queue(), ^{
        [replacement viewWillDisappear:NO];
        [replacement.view removeFromSuperview];
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(!landscape(scene));
        __weak TestPlayer *weakPlayer;
        LandscapeDismissal *transition;
        @autoreleasepool {
            TestPlayer *temporary = [TestPlayer new];
            weakPlayer = temporary;
            [window addSubview:temporary.view];
            [temporary viewDidLayoutSubviews];
            transition = startDismissal(temporary);
            [temporary.view removeFromSuperview];
        }
        HarnessWhen(@"dismissed player deallocation", ^BOOL { return !weakPlayer; }, ^{
            transition.isCancelled = YES;
            transition.completion((id)transition);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                puts("PASS completed dismissal, player replacement and weak cancellation");
                puts("PASS iPhone balanced orientation and foreground reconciliation");
                exit(0);
            });
        });
    });
}

static void checkPadDismissal(UIWindowScene *scene, TestPlayer *player) {
    startDismissal(player);
    SGTitleHarnessLyricsClosed = NO;
    // The player transition finishes before UIKit resolves the interactive dismissal, with no later layout.
    post(SGPlayerTransitionEndedNotification);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!landscape(scene));
        finishDismissal(player, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(landscape(scene) && subscriptions == 1);
            startDismissal(player);
            SGRPlayerShowLandscape(NO);
            post(UIApplicationWillResignActiveNotification);
            finishDismissal(player, YES);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                post(UIApplicationDidBecomeActiveNotification);
                HARNESS_CHECK(landscape(scene) && subscriptions == 1);
                startDismissal(player);
                SGRPlayerShowLandscape(NO);
                finishDismissal(player, NO);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRPlayerLandscapeLinesChanged();
                    HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
                    puts("PASS iPad split lyrics without acquiring rotation");
                    exit(0);
                });
            });
        });
    });
}

static void checkDismissal(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    settings(NO, YES);
    startDismissal(player);
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    finishDismissal(player, YES);
    HARNESS_CHECK(!landscape(scene));
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene));
        SGRPlayerShowLandscape(NO);
        landscapeTransitioning = YES;
        startDismissal(player);
        finishDismissal(player, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!landscape(scene));
            landscapeTransitioning = NO;
            post(SGPlayerTransitionEndedNotification);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(landscape(scene));
                puts("PASS sideways cancellation without layout waits for both transition gates");
                device.orientation = UIDeviceOrientationPortrait;
                post(UIDeviceOrientationDidChangeNotification);
                startDismissal(player);
                finishDismissal(player, NO);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRPlayerShowLandscape(YES);
                    HARNESS_CHECK(!landscape(scene));
                    checkReplacement(window, player);
                });
            });
        });
    });
}

typedef void (^GeometryError)(NSError *);
static GeometryError refuseLandscape, refusePortrait;

static void checkGeometry(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    NSError *error = [NSError errorWithDomain:@"harness.geometry" code:1 userInfo:nil];
    SGRPlayerShowLandscape(YES);
    UIWindow *old = landscape(scene);
    HARNESS_CHECK(old && old.alpha == 0 && refuseLandscape);
    GeometryError stale = refuseLandscape;
    SGRPlayerShowLandscape(NO);
    SGRPlayerShowLandscape(YES);
    UIWindow *current = landscape(scene);
    HARNESS_CHECK(current && old != current && refusePortrait);
    stale(error);
    refusePortrait(error);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene) == current && current.alpha == 0);
        refuseLandscape(error);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!landscape(scene) && current.alpha == 0);
            SGRPlayerShowLandscape(YES);
            UIView *view = landscape(scene).rootViewController.view;
            view.bounds = CGRectMake(0, 0, 390, 844);
            [view layoutIfNeeded];
            sceneOrientation = UIInterfaceOrientationLandscapeLeft;
            refuseLandscape(error);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                SGRPlayerShowLandscape(YES);
                UIWindow *valid = landscape(scene);
                UIView *content = valid.rootViewController.view;
                content.bounds = CGRectMake(0, 0, 844, 390);
                [content setNeedsLayout];
                [content layoutIfNeeded];
                HARNESS_CHECK(valid.alpha == 1);
                refuseLandscape(error);
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(landscape(scene) == valid && valid.alpha == 1);
                    puts("PASS stale, portrait-return, refused, unlaid and already-landscape geometry");
                    sceneOrientation = UIInterfaceOrientationPortrait;
                    SGRPlayerShowLandscape(NO);
                    checkDismissal(window, player);
                });
            });
        });
    });
}

@implementation SGPage @end
@interface ClientChromeViewController : UIViewController @end
@implementation ClientChromeViewController @end
__attribute__((objc_runtime_name("ContainerUI_RootUIInternalImpl.RootViewController")))
@interface LandscapeRoot : UIViewController
@property(nonatomic, strong) UIViewController *overlay;
@end
@implementation LandscapeRoot
- (UIViewController *)presentedViewController { return self.overlay; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end
@interface LandscapeOnlyViewer : UIViewController @end
@implementation LandscapeOnlyViewer
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
@end

static BOOL playerOpen = YES, videoFullscreen;
BOOL SGPlayerIsOpen(void) { return playerOpen; }
@implementation SGCustomVideo
+ (instancetype)shared {
    static SGCustomVideo *video;
    if (!video) video = [self new];
    return video;
}
- (BOOL)fullscreen { return videoFullscreen; }
@end

static UIInterfaceOrientationMask answer(UIWindow *window) {
    UIApplication *app = UIApplication.sharedApplication;
    return [app.delegate application:app supportedInterfaceOrientationsForWindow:window];
}

static void checkTogether(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    playerOpen = NO;
    UIWindow *previous = [[UIWindow alloc] initWithWindowScene:scene];
    LandscapeRoot *previousRoot = [LandscapeRoot new];
    previous.rootViewController = previousRoot;
    [previousRoot loadViewIfNeeded];
    previousRoot.overlay = [LandscapeOnlyViewer new];
    LandscapeRoot *root = [LandscapeRoot new];
    window.rootViewController = root;
    [root loadViewIfNeeded];
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    [root addChildViewController:[ClientChromeViewController new]];
    root.overlay = [UIViewController new];
    root.overlay.modalPresentationStyle = UIModalPresentationFullScreen;
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    root.overlay = [LandscapeOnlyViewer new];
    root.overlay.modalPresentationStyle = UIModalPresentationFullScreen;
    UIView *container = root.view.superview;
    [root.view removeFromSuperview];
    HARNESS_CHECK(!root.viewIfLoaded.window && window.rootViewController == root);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskLandscape);
    UIWindow *banner = [[UIWindow alloc] initWithWindowScene:scene];
    banner.rootViewController = [UIViewController new];
    HARNESS_CHECK(answer(banner) == UIInterfaceOrientationMaskPortrait);
    root.overlay = [UIAlertController alertControllerWithTitle:@"Alert" message:nil preferredStyle:UIAlertControllerStyleAlert];
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(banner) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(previous) == UIInterfaceOrientationMaskLandscape);
    root.overlay = nil;
    [container addSubview:root.view];
    HARNESS_CHECK(root.view.window == window);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    puts("PASS delegate preserves detached fullscreen masks across windows, banner behavior and rotation on return");
    [root.view addSubview:player.view];
    [player viewDidLayoutSubviews];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:root.view.bounds];
    list.contentSize = CGSizeMake(list.bounds.size.width, list.bounds.size.height + 900);
    [root.view insertSubview:list atIndex:0];
    list.contentOffset = CGPointMake(0, 345);
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    settings(YES, YES);
    videoFullscreen = YES;
    playerOpen = YES;
    post(SGPlayerTransitionNotification);
    SGRPlayerRotateLyrics();
    HARNESS_CHECK(!landscape(scene) && root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
    videoFullscreen = NO;
    post(SGCustomVideoClosedNotification);
    UIWindow *shown = landscape(scene);
    HARNESS_CHECK(shown && answer(shown) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(shown.rootViewController.supportedInterfaceOrientations == UIInterfaceOrientationMaskLandscape);
    checkNativeButtons(window, ^{
        [[shown.rootViewController valueForKey:@"close"] sendActionsForControlEvents:UIControlEventTouchUpInside];
        post(UIDeviceOrientationDidChangeNotification);
        HARNESS_CHECK(!landscape(scene) && root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
        SGRPlayerRotateLyrics();
        HARNESS_CHECK(landscape(scene));
        [root viewWillTransitionToSize:CGSizeMake(390, 844) withTransitionCoordinator:nil];
        list.contentOffset = CGPointZero;
        playerOpen = NO;
        post(SGPlayerTransitionNotification);
        post(SGPlayerTransitionEndedNotification);
        HarnessWhen(@"sideways close restores the page", ^BOOL {
            return !landscape(scene) && window.isKeyWindow && list.contentOffset.y == 345;
        }, ^{
            HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
            puts("PASS app and player share orientation and restore the page");
            exit(0);
        });
    });
}

static void checkPhone(UIWindow *window, TestPlayer *player);

void checkLandscapeLifecycle(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = ((id<UIWindowSceneDelegate>)scene.delegate).window;
    TestPlayer *player = [TestPlayer new];
    method_setImplementation(class_getInstanceMethod(scene.class, @selector(interfaceOrientation)),
        imp_implementationWithBlock(^UIInterfaceOrientation(id s) { return sceneOrientation; }));
    method_setImplementation(class_getInstanceMethod(scene.class, @selector(requestGeometryUpdateWithPreferences:errorHandler:)),
        imp_implementationWithBlock(^(id s, UIWindowSceneGeometryPreferencesIOS *prefs, GeometryError handler) {
            if (prefs.interfaceOrientations == UIInterfaceOrientationMaskLandscape) refuseLandscape = handler;
            else refusePortrait = handler;
        }));
    window.rootViewController = player;
    [window makeKeyAndVisible];
    [player viewDidLayoutSubviews];
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    if (SGRAppTurns()) {
        checkTogether(window, player);
        return;
    }
    if (device.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGTitleHarnessLyricsClosed = YES;
        settings(YES, NO);
        hideRotationButton(YES);
        SGRPlayerRotateLyrics();
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
        window.bounds = CGRectMake(0, 0, 744, 1133);
        player.view.frame = window.bounds;
        SGRPlayerToggleLyrics();
        HARNESS_CHECK(SGRPlayerLyricsOpen() && !landscape(scene));
        window.bounds = CGRectMake(0, 0, 390, 744);
        player.view.frame = window.bounds;
        [player viewDidLayoutSubviews];
        HARNESS_CHECK(!landscape(scene));
        SGRPlayerToggleLyrics();

        window.bounds = CGRectMake(0, 0, 1133, 744);
        CGRect panel = CGRectMake(781, 24, 352, 720);
        player.view.frame = panel;
        SGRPlayerToggleLyrics();
        [player viewDidLayoutSubviews];
        HARNESS_CHECK(SGRPlayerLyricsOpen() && !landscape(scene) && window.isKeyWindow);
        SGTitleHarnessTwoColumns = YES;
        player.view.frame = window.bounds;
        [player viewDidLayoutSubviews];
        HARNESS_CHECK(!landscape(scene));
        SGTitleHarnessTwoColumns = NO;
        [player viewDidLayoutSubviews];
        UIWindow *wide = landscape(scene);
        HARNESS_CHECK(wide && subscriptions == 1 && !refuseLandscape);
        SGRLandscapeLyricsController *screen = (id)wide.rootViewController;
        HARNESS_CHECK(!screen.prefersStatusBarHidden);
        screen.additionalSafeAreaInsets = UIEdgeInsetsMake(24, 0, 0, 0);
        screen.view.traitOverrides.displayScale = 2;
        screen.view.bounds = window.bounds;
        [screen.view setNeedsLayout];
        [screen.view layoutIfNeeded];
        UIView *stage = [screen valueForKey:@"_stage"];
        UIView *controls = [screen valueForKey:@"_controls"];
        SGRLandscapeCover *cover = [screen valueForKey:@"_cover"];
        SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
        HARNESS_CHECK(stage.window && stage.alpha && controls.alpha && !bar.hidden && cover.framed);
        UIButton *close = [screen valueForKey:@"_close"];
        HARNESS_CHECK(close && !close.hidden && close.alpha == 1);
        CGFloat top = screen.view.safeAreaInsets.top;
        HARNESS_CHECK(top >= 24 && CGRectGetMinY(close.frame) >= top && CGRectGetMinY(stage.frame) >= top);
        checkLandscapeMixer(screen);
        hideRotationButton(NO);
        HARNESS_CHECK(CGRectGetMaxX(cover.frame) < CGRectGetMinX(stage.frame));
        HARNESS_CHECK(CGRectGetMaxY(cover.frame) <= CGRectGetMinY(bar.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(close.frame, cover.frame));
        screen.view.bounds = CGRectMake(0, 0, 800, 708);
        [screen.view setNeedsLayout];
        [screen.view layoutIfNeeded];
        HARNESS_CHECK(cover.framed && !CGRectIsEmpty(cover.frame) && !close.hidden);
        HARNESS_CHECK(screen.view.safeAreaInsets.top >= 24 && CGRectGetMinY(close.frame) >= screen.view.safeAreaInsets.top);
        HARNESS_CHECK(!CGRectIntersectsRect(close.frame, cover.frame));
        HARNESS_CHECK(CGRectGetMaxX(cover.frame) < CGRectGetMinX(stage.frame));
        HARNESS_CHECK(CGRectGetMaxY(cover.frame) <= CGRectGetMinY(bar.frame));
        [screen rest];
        HARNESS_CHECK(controls.alpha && ![screen valueForKey:@"_rest"]);
        [close sendActionsForControlEvents:UIControlEventTouchUpInside];
        [player viewDidLayoutSubviews];
        HARNESS_CHECK(!landscape(scene) && SGRPlayerLyricsOpen() && !screen.prefersStatusBarHidden);
        SGRPlayerToggleLyrics();
        SGRPlayerToggleLyrics();
        HARNESS_CHECK(landscape(scene));
        player.view.frame = panel;
        [player viewDidLayoutSubviews];
        HARNESS_CHECK(!landscape(scene) && SGRPlayerLyricsOpen());
        player.view.frame = window.bounds;
        [player viewDidLayoutSubviews];
        SGRGlyphButton *button = [landscape(scene).rootViewController valueForKey:@"_lyricsButton"];
        HARNESS_CHECK(button.onTap);
        button.onTap();
        HARNESS_CHECK(!SGRPlayerLyricsOpen() && !landscape(scene) && subscriptions == 1);
        checkPadDismissal(scene, player);
        return;
    }
    settings(YES, NO);
    HARNESS_CHECK(subscriptions == 2 && landscape(scene));
    HARNESS_CHECK(landscape(scene).rootViewController.prefersStatusBarHidden);
    HARNESS_CHECK(answer(landscape(scene)) == UIInterfaceOrientationMaskLandscape);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    puts("PASS player-only orientation leaves the app upright");
    checkNativeButtons(window, ^{ checkPhone(window, player); });
}

static void checkPhone(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    settings(YES, YES);
    settings(NO, YES);
    checkDetails(scene);
    post(UIApplicationDidBecomeActiveNotification);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 2);
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    post(UIApplicationDidEnterBackgroundNotification);
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene) && !UIApplication.sharedApplication.idleTimerDisabled);
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeRight;
    settings(NO, NO);
    settings(NO, YES);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    Method state = class_getInstanceMethod(scene.class, @selector(activationState));
    IMP actual = method_setImplementation(state, imp_implementationWithBlock(^UISceneActivationState(id s) {
        return UISceneActivationStateForegroundInactive;
    }));
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene));
    method_setImplementation(state, actual);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    UIWindow *shown = landscape(scene);
    options(YES);
    [shown.rootViewController viewDidAppear:NO];
    HARNESS_CHECK(UIApplication.sharedApplication.idleTimerDisabled);
    HARNESS_CHECK(shown && [shown.rootViewController accessibilityPerformEscape]);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene) && !UIApplication.sharedApplication.idleTimerDisabled);
    [player viewWillDisappear:NO];
    window.rootViewController = nil;
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    window.rootViewController = player;
    [player viewDidLayoutSubviews];
    post(SGPlayerTransitionEndedNotification);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene));
        settings(NO, NO);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIDeviceOrientationDidChangeNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationLandscapeRight;
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        post(UIApplicationWillResignActiveNotification);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIApplicationDidBecomeActiveNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        checkManual(window, ^{ checkGeometry(window, player); });
    });
}
