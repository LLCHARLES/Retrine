#import "SGLaunchAnimation.h"
#import "SGLaunchAnimationSettings.h"
#import "Core/SGCore.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "../harness-wait.h"
#import "../reduce-motion-fixture.h"

#pragma mark - Minimal Settings / Core / Player Stubs

@implementation SGPage @end
@implementation SGModRow @end
@implementation SGModSection @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title;
        _sections = sections;
    }
    return self;
}
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections { _sections = sections; }
- (void)refreshVisibility {}
- (void)tick {}
- (void)leadWithPreview:(UIView *)preview below:(NSArray<UIView *> *)below {}
- (BOOL)previewStays { return NO; }
- (void)ringInPreview:(UIView *(^)(void))part {}
- (CGFloat)layOutHeaderForWidth:(CGFloat)width { return 0; }
- (void)revealRowTitled:(NSString *)title {}
- (void)revealRowTitled:(NSString *)title identifier:(NSString *)identifier {}
@end

NSString *SGL(NSString *key, NSString *english) { return english; }
UIColor *SGAccentMark(void) { return UIColor.systemGreenColor; }
SGModRow *SGPageRow(NSString *name, UIViewController *(^makePage)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = name;
    row.page = makePage;
    return row;
}
SGModRow *SGActionRow(NSString *name, NSString *subtitle, dispatch_block_t action) {
    SGModRow *row = [SGModRow new];
    row.title = name;
    row.subtitle = subtitle;
    row.action = action;
    return row;
}
SGModRow *SGBlockSwitchRow(NSString *title, NSString *subtitle, BOOL (^get)(void), void (^set)(BOOL on)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.readSwitch = get;
    row.storeSwitch = set;
    return row;
}
SGModSection *SGSection(NSString *name, NSArray *rows) {
    SGModSection *section = [SGModSection new];
    section.title = name;
    section.rows = rows;
    return section;
}
SGModSection *SGNotedSection(NSString *name, NSArray *rows, NSString *footer) {
    SGModSection *section = SGSection(name, rows);
    section.footer = footer;
    return section;
}
SGModRow *SGAppliesAtOnce(SGModRow *row) { row.appliesAtOnce = YES; return row; }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { row.searchIdentifier = identifier; return row; }
SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) { row.searchKeywords = keywords; return row; }
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { row.symbol = symbol; return row; }
SGModRow *SGWithPartSymbol(SGModRow *row, NSString *symbol) { row.showsSymbol = YES; return SGWithSymbol(row, symbol); }

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGNativeUI(void) { return NO; }
UIVisualEffect *SGGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]; }

NSNotificationName const SGPlayingArtworkDidChange = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
NSNotificationName const SGCurrentArtworkDidChange = @"SGCurrentArtworkDidChange";
static UIImage *stubArtwork;
static NSString *stubTrackURI;
static NSString *stubIdentity;
UIImage *SGCurrentArtwork(void) { return stubArtwork; }
UIImage *SGDisplayedArtwork(NSString **trackURI, NSString **identity) {
    if (trackURI) *trackURI = stubTrackURI;
    if (identity) *identity = stubIdentity;
    return stubArtwork;
}

#pragma mark - Helpers

static UIImage *makeSolidImage(CGSize size, UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, size.width, size.height)];
    }];
}

static void resetPrefs(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:SGKeyLaunchAnimationStyle];
    [defaults removeObjectForKey:SGKeyLaunchAnimationWaitForHome];
    [defaults removeObjectForKey:SGKeyStock];
    SGPrefsChanged();
}

#pragma mark - Unit Checks

static void checkPreferencesAndShuffle(void) {
    HARNESS_CHECK([SGKeyLaunchAnimationStyle hasPrefix:@"spotifyglass."]);
    resetPrefs();
    HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleNone);
    HARNESS_CHECK(!SGLaunchAnimationWaitForHome());
    SGSetLaunchAnimationWaitForHome(YES);
    HARNESS_CHECK(SGLaunchAnimationWaitForHome());
    resetPrefs();
    SGSetEnabled(SGKeyStock, YES);
    HARNESS_CHECK(!SGLaunchAnimationWaitForHome());
    SGSetLaunchAnimationWaitForHome(YES);
    HARNESS_CHECK(SGLaunchAnimationWaitForHome());
    SGSetLaunchAnimationWaitForHome(NO);
    HARNESS_CHECK(!SGLaunchAnimationWaitForHome());
    resetPrefs();

    // Round-trip every one of the 8 styles.
    for (NSInteger raw = 0; raw < SGLaunchAnimationStyleCount; raw++) {
        SGSetLaunchAnimationStyle((SGLaunchAnimationStyle)raw);
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == (SGLaunchAnimationStyle)raw);
        HARNESS_CHECK(SGLaunchAnimationStyleName((SGLaunchAnimationStyle)raw).length > 0);
        HARNESS_CHECK(SGLaunchAnimationStyleDetail((SGLaunchAnimationStyle)raw).length > 0);
        HARNESS_CHECK(SGLaunchAnimationStyleSymbol((SGLaunchAnimationStyle)raw).length > 0);
    }

    // Invalid stored values clamp safely to None.
    for (NSNumber *bad in @[@(-99), @(-1), @(SGLaunchAnimationStyleCount), @42]) {
        SGSetInt(SGKeyLaunchAnimationStyle, bad.integerValue);
        HARNESS_CHECK(SGLaunchAnimationSanitizeStyle(bad.integerValue) == SGLaunchAnimationStyleNone);
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleNone);
    }

    // Launch policy checks.
    HARNESS_CHECK(!SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyleNone, NO));
    HARNESS_CHECK(!SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyleGlass, YES));
    for (NSNumber *entry in SGLaunchAnimationAllStyles()) {
        SGLaunchAnimationStyle s = (SGLaunchAnimationStyle)entry.integerValue;
        HARNESS_CHECK(SGLaunchAnimationShouldPlayForLaunch(s, NO) == (s != SGLaunchAnimationStyleNone));
    }

    // Deterministic Shuffle coverage of all 6 animated styles (never Shuffle or None).
    NSMutableSet<NSNumber *> *covered = [NSMutableSet set];
    for (uint32_t idx = 0; idx < 6; idx++) {
        SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleShuffle, ^uint32_t(uint32_t bound) {
            HARNESS_CHECK(bound == 6);
            return idx;
        });
        HARNESS_CHECK(resolved != SGLaunchAnimationStyleShuffle && resolved != SGLaunchAnimationStyleNone);
        [covered addObject:@(resolved)];
    }
    HARNESS_CHECK(covered.count == 6);

    // Random Shuffle never selects Shuffle or None.
    for (NSInteger i = 0; i < 200; i++) {
        SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleShuffle, nil);
        HARNESS_CHECK(resolved != SGLaunchAnimationStyleShuffle && resolved != SGLaunchAnimationStyleNone);
        HARNESS_CHECK(resolved >= SGLaunchAnimationStyleGlass && resolved <= SGLaunchAnimationStyleDrops);
    }

    // Non-shuffle styles resolve to themselves.
    HARNESS_CHECK(SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleVinyl, nil) == SGLaunchAnimationStyleVinyl);
    HARNESS_CHECK(SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleNone, nil) == SGLaunchAnimationStyleNone);
}

static void checkArtworkNotifications(void) {
    NSURL *url = SGLaunchArtworkCacheURL();
    for (NSNumber *entry in SGLaunchAnimationAllStyles()) {
        SGLaunchAnimationStyle style = entry.integerValue;
        SGLaunchArtworkClearCache();
        SGSetLaunchAnimationStyle(style);
        stubArtwork = makeSolidImage(CGSizeMake(120, 80), UIColor.systemPurpleColor);
        stubTrackURI = @"spotify:track:gamma";
        [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
        BOOL enabled = style == SGLaunchAnimationStyleLastPlayed || style == SGLaunchAnimationStyleVinyl ||
                       style == SGLaunchAnimationStyleShuffle;
        HARNESS_CHECK(SGLaunchArtworkLoadCachedImage().size.width == (enabled ? 120 : 0));
        stubArtwork = makeSolidImage(CGSizeMake(90, 80), UIColor.systemPinkColor);
        stubIdentity = @"track:gamma#3";
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayingArtworkDidChange object:nil];
        HARNESS_CHECK(SGLaunchArtworkLoadCachedImage().size.width == (enabled ? 90 : 0));
        HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:url.path] == enabled);
        stubArtwork = nil;
        stubTrackURI = nil;
        stubIdentity = nil;
    }
    SGSetLaunchAnimationStyle(SGLaunchAnimationStyleNone);
    SGLaunchArtworkClearCache();
    stubArtwork = makeSolidImage(CGSizeMake(64, 64), UIColor.systemOrangeColor);
    SGSetLaunchAnimationStyle(SGLaunchAnimationStyleVinyl);
    HARNESS_CHECK(SGLaunchArtworkLoadCachedImage().size.width == 64);
    stubArtwork = nil;
    SGSetLaunchAnimationStyle(SGLaunchAnimationStyleNone);
    SGLaunchArtworkClearCache();
    HARNESS_CHECK(!SGLaunchArtworkMemoryImage());
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:url.path]);
}

@interface HeldArtwork : UIImage
@property (nonatomic, copy) dispatch_block_t whileDrawing;
@end

@implementation HeldArtwork
- (void)drawInRect:(CGRect)rect {
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        self.whileDrawing();
        dispatch_semaphore_signal(resume);
    });
    if (dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC))) {
        HARNESS_FAIL(@"Launch presentation blocked on artwork persistence");
    }
    [super drawInRect:rect];
}
@end

static BOOL showsImage(UIView *view, UIImage *image) {
    if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image == image) return YES;
    for (UIView *child in view.subviews) if (showsImage(child, image)) return YES;
    return NO;
}

static void checkBusyPresentation(UIWindow *window, UIImage *expected, dispatch_block_t done) {
    UIImage *source = makeSolidImage(CGSizeMake(20, 20), UIColor.systemGreenColor);
    HeldArtwork *held = [[HeldArtwork alloc] initWithCGImage:source.CGImage];
    __block BOOL presented = NO;
    held.whileDrawing = ^{
        for (NSNumber *entry in @[@(SGLaunchAnimationStyleLastPlayed), @(SGLaunchAnimationStyleVinyl)]) {
            UIView *overlay = SGLaunchAnimationPresentOnWindow(window, entry.integerValue, NO, nil, nil);
            HARNESS_CHECK(overlay.superview == window);
            if (expected) HARNESS_CHECK(showsImage(overlay, expected));
            SGLaunchAnimationDismissActive();
        }
        presented = YES;
    };
    SGLaunchArtworkPersistImage(held, nil, ^{
        HARNESS_CHECK(presented);
        done();
    });
}

static void checkArtworkCache(UIWindow *window, dispatch_block_t done) {
    SGLaunchArtworkClearCache();
    HARNESS_CHECK(SGLaunchArtworkLoadCachedImage() == nil);
    NSURL *url = SGLaunchArtworkCacheURL();
    HARNESS_CHECK([url.lastPathComponent isEqualToString:@"RetrineLaunchArtwork.jpg"]);
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:url.path]);

    UIImage *large = makeSolidImage(CGSizeMake(600, 400), UIColor.systemTealColor);
    SGLaunchArtworkPersistImage(large, @"track:alpha#1", ^{
        HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:url.path]);
        UIImage *loaded = SGLaunchArtworkLoadCachedImage();
        HARNESS_CHECK(loaded != nil);
        HARNESS_CHECK(loaded.size.width <= 256.0 && loaded.size.height <= 256.0);
        HARNESS_CHECK((NSInteger)loaded.size.width == 256 && (NSInteger)loaded.size.height == 171);

        NSDictionary *attrsBefore = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
        NSNumber *inodeBefore = attrsBefore[NSFileSystemFileNumber];

        // Duplicate write with same identity must skip writing.
        SGLaunchArtworkPersistImage(large, @"track:alpha#1", ^{
            NSDictionary *attrsSame = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
            HARNESS_CHECK([attrsSame[NSFileSystemFileNumber] isEqual:inodeBefore]);

            // New artwork with a new identity overwrites atomically.
            UIImage *square = makeSolidImage(CGSizeMake(512, 512), UIColor.systemOrangeColor);
            SGLaunchArtworkPersistImage(square, @"track:beta#2", ^{
                UIImage *updated = SGLaunchArtworkLoadCachedImage();
                HARNESS_CHECK(updated != nil && (NSInteger)updated.size.width == 256 && (NSInteger)updated.size.height == 256);

                checkArtworkNotifications();
                checkBusyPresentation(window, nil, ^{
                    SGLaunchArtworkClearCache();
                    HARNESS_CHECK([UIImageJPEGRepresentation(large, 0.9) writeToURL:url atomically:YES]);
                    SGSetLaunchAnimationStyle(SGLaunchAnimationStyleLastPlayed);
                    HarnessWhen(@"preloaded artwork", ^BOOL {
                        return SGLaunchArtworkMemoryImage() != nil;
                    }, ^{
                        checkBusyPresentation(window, SGLaunchArtworkMemoryImage(), done);
                    });
                });
            });
        });
    });
}

static void checkSettingsUI(UIWindow *window, dispatch_block_t done) {
    resetPrefs();
    SGModRow *entry = [NSClassFromString(@"SGLaunchAnimationSettings") settingsRow];
    HARNESS_CHECK(entry != nil);
    HARNESS_CHECK([entry.title isEqualToString:@"Launch animation"]);
    HARNESS_CHECK([entry.symbol isEqualToString:@"wand.and.stars"]);
    HARNESS_CHECK(entry.appliesAtOnce);
    HARNESS_CHECK([entry.searchIdentifier isEqualToString:SGKeyLaunchAnimationStyle]);
    HARNESS_CHECK([entry.searchKeywords containsString:@"vinyl"] && [entry.searchKeywords containsString:@"glass"]);
    HARNESS_CHECK([entry.value() isEqualToString:@"None"]);

    SGModPage *page = (SGModPage *)entry.page();
    HARNESS_CHECK([page isKindOfClass:SGModPage.class]);
    [page loadViewIfNeeded];
    UIBarButtonItem *navPreview = page.navigationItem.rightBarButtonItem;
    HARNESS_CHECK(navPreview != nil && [navPreview.title isEqualToString:@"Preview"]);

    HARNESS_CHECK(page.sections.count == 2);
    SGModRow *wait = page.sections[1].rows.firstObject;
    HARNESS_CHECK([wait.searchIdentifier isEqual:SGKeyLaunchAnimationWaitForHome]);
    HARNESS_CHECK(wait.visible && !wait.visible() && wait.readSwitch && !wait.readSwitch() && wait.storeSwitch);
    NSArray<SGModRow *> *styleRows = page.sections[0].rows;
    HARNESS_CHECK(styleRows.count == (NSUInteger)SGLaunchAnimationStyleCount);
    NSArray<NSNumber *> *expectedOrder = SGLaunchAnimationAllStyles();

    for (NSUInteger i = 0; i < styleRows.count; i++) {
        SGModRow *row = styleRows[i];
        SGLaunchAnimationStyle style = (SGLaunchAnimationStyle)expectedOrder[i].integerValue;
        HARNESS_CHECK(row.appliesAtOnce && row.showsSymbol && row.symbol.length > 0);
        HARNESS_CHECK(row.title.length > 0 && row.subtitle.length > 0 && row.action != nil && row.checked != nil);

        row.action();
        HARNESS_CHECK(wait.visible() == (style != SGLaunchAnimationStyleNone));
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == style);
        HARNESS_CHECK([entry.value() isEqualToString:SGLaunchAnimationStyleName(style)]);

        NSUInteger checkedCount = 0;
        for (NSUInteger j = 0; j < styleRows.count; j++) {
            if (styleRows[j].checked()) {
                checkedCount++;
                HARNESS_CHECK(j == i);
            }
        }
        HARNESS_CHECK(checkedCount == 1);
    }

    // Select Glass and trigger the Preview row + verify live overlay presentation & cleanup.
    styleRows[0].action();
    HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleGlass);
    NSUInteger subviewsBefore = window.subviews.count;
    wait.storeSwitch(YES);
    HARNESS_CHECK(wait.readSwitch() && SGLaunchAnimationWaitForHome());
    SGModRow *previewRow = page.sections[1].rows.lastObject;
    HARNESS_CHECK(previewRow && previewRow.action && previewRow.appliesAtOnce);
    previewRow.action();
    HARNESS_CHECK(window.subviews.count == subviewsBefore + 1);
    UIView *previewOverlay = window.subviews.lastObject;
    HARNESS_CHECK(!previewOverlay.userInteractionEnabled && previewOverlay.accessibilityElementsHidden);

    HarnessWhen(@"settings preview overlay cleaned up", ^BOOL {
        return previewOverlay.superview == nil;
    }, done);
}

static void checkAllStylesPresentation(UIWindow *window, NSArray<NSNumber *> *styles, NSUInteger index, dispatch_block_t done) {
    if (index >= styles.count) {
        done();
        return;
    }
    SGLaunchAnimationStyle style = (SGLaunchAnimationStyle)styles[index].integerValue;
    // Test Last played & Vinyl with absent cache on first pass to confirm graceful fallback.
    if (style == SGLaunchAnimationStyleLastPlayed) SGLaunchArtworkClearCache();

    __block BOOL completed = NO;
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, style, YES, nil, ^{
        completed = YES;
    });
    HARNESS_CHECK(overlay != nil);
    HARNESS_CHECK(overlay.superview == window);
    HARNESS_CHECK(!overlay.userInteractionEnabled);
    HARNESS_CHECK(overlay.accessibilityElementsHidden);

    HarnessWhen([NSString stringWithFormat:@"style %ld cleaned up", (long)style], ^BOOL {
        return completed && overlay.superview == nil;
    }, ^{
        checkAllStylesPresentation(window, styles, index + 1, done);
    });
}

__attribute__((objc_runtime_name("ContainerUI_RootUIInternalImpl.LaunchViewController")))
@interface LaunchFixture : UIViewController
@property (nonatomic, strong) UIImageView *logo;
@end

@implementation LaunchFixture
- (void)viewDidLoad {
    [super viewDidLoad];
    self.logo = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"circle.fill"]];
    [self.view addSubview:self.logo];
}
@end

static void checkReduceMotionAndReplacement(UIWindow *window, dispatch_block_t done) {
    LaunchFixture *launch = (id)window.rootViewController.childViewControllers.firstObject;
    launch.logo.hidden = NO;
    SGSetLaunchAnimationWaitForHome(YES);
    // 1. Reduce Motion skips cold-launch overlay completely.
    harnessMotion = reduceMotion;
    __block BOOL skippedCallback = NO;
    UIView *skipped = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleVinyl, NO, nil, ^{
        skippedCallback = YES;
    });
    HARNESS_CHECK(skipped == nil && skippedCallback && !launch.logo.hidden);

    // 2. Reduce Motion allows calm Preview overlay and cleans up.
    __block BOOL previewDone = NO;
    UIView *calm = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleVinyl, YES, nil, ^{
        previewDone = YES;
    });
    HARNESS_CHECK(calm != nil && calm.superview == window && !calm.userInteractionEnabled);
    HARNESS_CHECK(!launch.logo.hidden);

    HarnessWhen(@"reduce motion preview cleaned up", ^BOOL {
        return previewDone && calm.superview == nil;
    }, ^{
        harnessMotion = allowMotion;

        // 3. None skips cold-launch overlay completely even when Reduce Motion is off.
        __block BOOL noneSkipped = NO;
        UIView *noneLaunch = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleNone, NO, nil, ^{
            noneSkipped = YES;
        });
        HARNESS_CHECK(noneLaunch == nil && noneSkipped && !launch.logo.hidden);
        resetPrefs();
        SGSetEnabled(SGKeyStock, YES);
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleNone);
        HARNESS_CHECK(!SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationCurrentStyle(), NO, nil, nil));
        HARNESS_CHECK(!launch.logo.hidden);
        resetPrefs();

        // 4. Rapid second Preview replaces the first cleanly without stacking.
        __block BOOL firstFinished = NO;
        __block BOOL secondFinished = NO;
        UIView *first = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleWaves, YES, nil, ^{
            firstFinished = YES;
        });
        HARNESS_CHECK(first != nil && first.superview == window);
        UIView *second = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleDrops, YES, nil, ^{
            secondFinished = YES;
        });
        HARNESS_CHECK(firstFinished && first.superview == nil);
        HARNESS_CHECK(second != nil && second.superview == window);

        HarnessWhen(@"replacement overlay cleaned up", ^BOOL {
            return secondFinished && second.superview == nil;
        }, done);
    });
}

static void checkColdTimeline(UIWindow *window, SGLaunchAnimationStyle style, dispatch_block_t done) {
    if (style > SGLaunchAnimationStyleDrops) {
        done();
        return;
    }
    __block NSUInteger completions = 0;
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, style, NO, nil, ^{
        HARNESS_CHECK(++completions == 1);
    });
    HARNESS_CHECK(overlay.superview == window && !overlay.userInteractionEnabled);
    // Commit in a different clock domain from setup, then hold the first
    // frame. A wall-clock beginTime would skip or postpone the motion.
    CALayer *clock = overlay.layer;
    const CFTimeInterval epoch = 100;
    clock.speed = 0;
    clock.timeOffset = epoch;
    [CATransaction flush];

    dispatch_block_t sample = ^{
        HARNESS_CHECK(overlay.superview == window && !completions);
        HARNESS_CHECK(clock.presentationLayer.opacity > 0.99);
        HARNESS_CHECK(overlay.subviews.count >= 2);
        CALayer *cover = overlay.subviews.lastObject.layer;
        clock.timeOffset = epoch + 0.15;
        [CATransaction flush];
        CALayer *handoff = cover.presentationLayer;
        HARNESS_CHECK(handoff && !handoff.hidden && handoff.opacity > 0.99);
        HARNESS_CHECK(CGRectContainsRect(handoff.frame, overlay.bounds) && handoff.backgroundColor);
        CGFloat red, green, blue, alpha;
        UIColor *color = [UIColor colorWithCGColor:handoff.backgroundColor];
        HARNESS_CHECK([color getRed:&red green:&green blue:&blue alpha:&alpha]);
        HARNESS_CHECK(alpha > 0.99 && red < 0.1 && green < 0.1 && blue < 0.1);
        UIView *stage = overlay.subviews[overlay.subviews.count - 2];
        BOOL nested = style == SGLaunchAnimationStyleWaves || style == SGLaunchAnimationStyleDrops;
        CALayer *subject = nested ? stage.subviews.firstObject.layer : stage.layer;
        HARNESS_CHECK(subject != nil);
        clock.timeOffset = epoch + 0.30 + 0.10;
        [CATransaction flush];
        CALayer *revealed = cover.presentationLayer;
        HARNESS_CHECK(!revealed || revealed.hidden || !revealed.backgroundColor ||
                      revealed.opacity * CGColorGetAlpha(revealed.backgroundColor) < 0.01);
        CATransform3D early = subject.presentationLayer.transform;
        if (nested) {
            CALayer *ring = stage.layer.sublayers.firstObject;
            HARNESS_CHECK(ring.presentationLayer.opacity > 0.4);
            HARNESS_CHECK(stage.layer.sublayers.count > 1);
            if (style == SGLaunchAnimationStyleDrops)
                HARNESS_CHECK(stage.layer.sublayers[1].presentationLayer.opacity < 0.01);
        }
        // Advance past the handoff and both phase boundaries in one main
        // thread turn. No UIKit completion can schedule the exit for us.
        static const double midFade[] = {0, 0.54, 0.48, 0.58, 0.59, 0.59, 0.63};
        static const double midScale[] = {0, 1.17, 1.15, 1.10, 1.06, 0.825, 1.09};
        clock.timeOffset = epoch + 0.30 + midFade[style];
        [CATransaction flush];
        CALayer *visible = subject.presentationLayer;
        CGFloat scale = hypot(visible.transform.m11, visible.transform.m12);
        CGFloat opacity = clock.presentationLayer.opacity;
        if (fabs(opacity - 0.5) > 0.01 || fabs(scale - midScale[style]) > 0.01)
            HARNESS_FAIL(@"%@ mid-fade: opacity %.3f scale %.3f", SGLaunchAnimationStyleName(style), opacity, scale);
        if (style == SGLaunchAnimationStyleVinyl) {
            HARNESS_CHECK(fabs(visible.position.y - CGRectGetMidY(overlay.bounds) + 14) < 0.1);
            CGFloat initialAngle = atan2(early.m12, early.m11);
            CGFloat laterAngle = atan2(visible.transform.m12, visible.transform.m11);
            HARNESS_CHECK(initialAngle > 1.3 && initialAngle < 1.7);
            HARNESS_CHECK(laterAngle > 0.4 && laterAngle < 0.9);
        }
        if (style == SGLaunchAnimationStyleDrops) {
            HARNESS_CHECK(stage.subviews.count > 1);
            CGPoint drop = stage.subviews[1].layer.presentationLayer.position;
            HARNESS_CHECK(fabs(hypot(drop.x - 120, drop.y - 120) - 100) < 0.1);
        }
        clock.beginTime = [clock.superlayer convertTime:CACurrentMediaTime() fromLayer:nil];
        clock.speed = 1;
        HarnessWhen(@"cold timeline completed", ^BOOL {
            return completions == 1 && !overlay.superview;
        }, ^{
            checkColdTimeline(window, style + 1, done);
        });
    };
    if (style == SGLaunchAnimationStyleGlass) {
        // Let the app clock pass the entire splash plus the former watchdog
        // margin while the overlay's visible timeline has not yet advanced.
        CFTimeInterval watchdogDeadline = CACurrentMediaTime() + 0.30 + 0.75 + 0.35;
        HarnessWhen(@"app clock beyond watchdog", ^BOOL {
            return CACurrentMediaTime() > watchdogDeadline;
        }, ^{
            HARNESS_CHECK([clock convertTime:CACurrentMediaTime() fromLayer:nil] == epoch);
            sample();
        });
    } else {
        sample();
    }
}

__attribute__((objc_runtime_name("Home_CarouselKit.TouchCancellingCollectionView")))
@interface NativeShelf : UIView @end
@implementation NativeShelf @end

static void checkLoopAndSkip(UIWindow *window, SGLaunchAnimationStyle style, dispatch_block_t done) {
    if (style > SGLaunchAnimationStyleShuffle) {
        done();
        return;
    }
    __block NSUInteger completions = 0;
    UIControl *overlay = (id)SGLaunchAnimationPresentOnWindow(window, style, NO, nil, ^{
        HARNESS_CHECK(++completions == 1);
    });
    HARNESS_CHECK(overlay.userInteractionEnabled);
    HARNESS_CHECK([overlay hitTest:CGPointMake(10, 10) withEvent:nil] == overlay);
    CALayer *clock = overlay.layer;
    clock.speed = 0;
    clock.timeOffset = 100;
    [CATransaction flush];
    if (style != SGLaunchAnimationStyleShuffle) {
        UIView *hero = overlay.subviews[overlay.subviews.count - 2];
        CALayer *subject = style >= SGLaunchAnimationStyleWaves ? hero.subviews.firstObject.layer : hero.layer;
        clock.timeOffset = 102;
        [CATransaction flush];
        CATransform3D first = subject.presentationLayer.transform;
        clock.timeOffset = 102.20;
        [CATransaction flush];
        CATransform3D next = subject.presentationLayer.transform;
        HARNESS_CHECK(clock.presentationLayer.opacity > 0.99 && !CATransform3DEqualToTransform(first, next));
        if (style == SGLaunchAnimationStyleVinyl)
            HARNESS_CHECK(fabs(atan2(next.m12, next.m11) - atan2(first.m12, first.m11)) > 1);
    }
    clock.beginTime = [clock.superlayer convertTime:CACurrentMediaTime() fromLayer:nil];
    clock.speed = 1;
    [overlay sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!overlay.userInteractionEnabled && overlay.superview && !completions);
    SGLaunchAnimationDismissActive();
    HarnessWhen(@"tap exit", ^BOOL { return !overlay.superview && completions == 1; }, ^{
        checkLoopAndSkip(window, style + 1, done);
    });
}

static void checkWaitLimits(UIWindow *window, dispatch_block_t done) {
    __block NSUInteger completions = 0;
    UIView *background = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleGlass, NO, nil, ^{
        HARNESS_CHECK(++completions == 1);
    });
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    HARNESS_CHECK(!background.superview && !background.userInteractionEnabled && completions == 1);
    UIView *manual = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleVinyl, NO, nil, ^{
        HARNESS_CHECK(++completions == 2);
    });
    SGLaunchAnimationDismissActive();
    HARNESS_CHECK(!manual.userInteractionEnabled);
    HarnessWhen(@"manual dismissal", ^BOOL { return !manual.superview && completions == 2; }, ^{
        NSTimeInterval limit = 0.45;
        CFTimeInterval start = CACurrentMediaTime();
        UIView *timed = SGLaunchAnimationPresentWithWaitLimit(window, SGLaunchAnimationStyleDrops, NO, nil, limit, ^{
            HARNESS_CHECK(++completions == 3);
        });
        HARNESS_CHECK(timed.userInteractionEnabled);
        HarnessWhen(@"timeout without Home", ^BOOL { return !timed.superview && completions == 3; }, ^{
            CFTimeInterval elapsed = CACurrentMediaTime() - start;
            HARNESS_CHECK(elapsed >= limit && elapsed < 3 && !timed.userInteractionEnabled);
            done();
        });
    });
}

static void checkHomeWait(UIWindow *window, LaunchFixture *launch, BOOL redesigned, dispatch_block_t done) {
    UIView *root = window.rootViewController.view;
    UIView *shelf = redesigned ? [UIView new] : [NativeShelf new];
    shelf.frame = root.bounds;
    [root insertSubview:shelf atIndex:0];
    UIImage *cover = makeSolidImage(CGSizeMake(160, 160), UIColor.systemOrangeColor);
    NSMutableArray<UIImageView *> *covers = [NSMutableArray array];
    for (NSUInteger i = 0; i < 5; i++) {
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, i * 56, 48, 48)];
        if (redesigned) card.accessibilityIdentifier = @"Shortcut.Card.Home";
        [shelf addSubview:card];
        UIView *holder = [[UIView alloc] initWithFrame:card.bounds];
        holder.accessibilityIdentifier = @"Encore.ImageView";
        [card addSubview:holder];
        UIImageView *art = [[UIImageView alloc] initWithFrame:holder.bounds];
        [holder addSubview:art];
        [covers addObject:art];
        if (redesigned) art.image = cover;
    }
    __block NSUInteger completions = 0;
    CFTimeInterval start = CACurrentMediaTime();
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, NO, nil, ^{
        HARNESS_CHECK(++completions == 1);
    });
    HARNESS_CHECK(overlay.userInteractionEnabled);
    dispatch_block_t awaitExit = ^{
        HarnessWhen(@"Home covers ready", ^BOOL { return !overlay.superview && completions == 1; }, ^{
            HARNESS_CHECK(!overlay.userInteractionEnabled);
            CFTimeInterval elapsed = CACurrentMediaTime() - start;
            if (!(elapsed < 6))
                HARNESS_FAIL(@"%@ Home dismissal took %.3fs, expected < 6s", redesigned ? @"Redesigned" : @"Native", elapsed);
            [shelf removeFromSuperview];
            done();
        });
    };
    if (redesigned) {
        awaitExit();
        return;
    }
    for (UIImageView *art in covers) art.image = cover;
    HarnessWhen(@"launch controller still covering Home past one pass", ^BOOL {
        return CACurrentMediaTime() - start > 1.2;
    }, ^{
        HARNESS_CHECK(overlay.userInteractionEnabled && !completions);
        launch.view.hidden = YES;
        for (UIImageView *art in covers) art.image = nil;
        covers[0].image = [UIImage systemImageNamed:@"music.note"];
        covers[1].image = makeSolidImage(CGSizeMake(8, 8), UIColor.grayColor);
        covers[2].accessibilityIdentifier = @"cover.placeholder";
        covers[2].image = cover;
        CFTimeInterval skeleton = CACurrentMediaTime();
        HarnessWhen(@"skeleton past one pass", ^BOOL { return CACurrentMediaTime() - skeleton > 1.2; }, ^{
            HARNESS_CHECK(overlay.userInteractionEnabled && !completions);
            covers[0].image = cover;
            covers[1].image = cover;
            covers[2].accessibilityIdentifier = nil;
            covers[2].image = nil;
            covers[3].image = cover;
            covers[4].image = cover;
            CFTimeInterval partial = CACurrentMediaTime();
            HarnessWhen(@"four of five covers loaded", ^BOOL { return CACurrentMediaTime() - partial > 1.2; }, ^{
                HARNESS_CHECK(overlay.userInteractionEnabled && !completions);
                covers[2].image = cover;
                awaitExit();
            });
        });
    });
}

static void checkStackedWait(UIWindow *window, dispatch_block_t done) {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 140, 180)];
    card.accessibilityIdentifier = @"Components.UI.HomeCard";
    [window.rootViewController.view addSubview:card];
    UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(0, 8, 140, 140)];
    cover.image = makeSolidImage(cover.bounds.size, UIColor.grayColor);
    cover.accessibilityIdentifier = @"SGR.StackedCover.Placeholder";
    [card addSubview:cover];
    UIView *holder = [[UIView alloc] initWithFrame:cover.frame];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    holder.alpha = 0;
    [card addSubview:holder];
    CFTimeInterval start = CACurrentMediaTime();
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleGlass, NO, nil, nil);
    HarnessWhen(@"stacked placeholder past one pass", ^BOOL { return CACurrentMediaTime() - start > 1.2; }, ^{
        HARNESS_CHECK(overlay.superview == window && overlay.userInteractionEnabled);
        cover.image = makeSolidImage(cover.bounds.size, UIColor.orangeColor);
        cover.accessibilityIdentifier = nil;
        HarnessWhen(@"stacked artwork loaded", ^BOOL { return !overlay.superview; }, ^{
            HARNESS_CHECK(CACurrentMediaTime() - start < 4);
            [card removeFromSuperview];
            done();
        });
    });
}

@interface BrowsePageViewController : UIViewController @end
@implementation BrowsePageViewController @end
@interface YourLibraryView : UIView @end
@implementation YourLibraryView @end

static void checkStartPage(UIWindow *window, BOOL search, dispatch_block_t done) {
    UIViewController *original = window.rootViewController;
    UIViewController *page = search ? [BrowsePageViewController new] : [UIViewController new];
    if (!search) page.view = [[YourLibraryView alloc] initWithFrame:window.bounds];
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [window layoutIfNeeded];
    CFTimeInterval start = CACurrentMediaTime();
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleWaves, NO, nil, nil);
    HARNESS_CHECK(overlay.userInteractionEnabled);
    HarnessWhen(search ? @"Search start page" : @"Library start page", ^BOOL { return !overlay.superview; }, ^{
        HARNESS_CHECK(page.view.window == window && CACurrentMediaTime() - start < 3);
        window.rootViewController = original;
        done();
    });
}

static void checkWaiting(UIWindow *window, LaunchFixture *launch, dispatch_block_t done) {
    SGSetLaunchAnimationWaitForHome(YES);
    checkHomeWait(window, launch, NO, ^{
        checkHomeWait(window, launch, YES, ^{
            checkStackedWait(window, ^{
                checkStartPage(window, YES, ^{
                    checkStartPage(window, NO, ^{
                        checkWaitLimits(window, ^{
                            checkLoopAndSkip(window, SGLaunchAnimationStyleGlass, done);
                        });
                    });
                });
            });
        });
    });
}

static void checkColdCover(UIWindow *window, UIImageView *art, BOOL wait, BOOL timeout, dispatch_block_t done) {
    SGSetLaunchAnimationWaitForHome(wait);
    [art removeFromSuperview];
    NativeShelf *home = [[NativeShelf alloc] initWithFrame:window.bounds];
    UIImageView *tile = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 96, 96)];
    [home addSubview:tile];
    [window.rootViewController.view addSubview:home];
    CFTimeInterval start = CACurrentMediaTime();
    __block NSUInteger completions = 0;
    NSTimeInterval limit = timeout ? 1.2 : SGLaunchAnimationWaitLimit;
    UIControl *overlay = (id)SGLaunchAnimationPresentWithWaitLimit(window, SGLaunchAnimationStyleLastPlayed, NO, art.image, limit, ^{
        HARNESS_CHECK(!art.hidden && ++completions == 1);
    });
    HARNESS_CHECK(overlay.userInteractionEnabled == wait);
    dispatch_async(dispatch_get_main_queue(), ^{
        [window.rootViewController.view addSubview:art];
        if (wait && !timeout) {
            HarnessWhen(@"cover waiting for Home beyond initial rise", ^BOOL {
                return CACurrentMediaTime() - start > 1.2;
            }, ^{
                HARNESS_CHECK(!art.hidden && overlay.userInteractionEnabled && !completions);
                tile.image = art.image;
            });
        }
    });
    HarnessWhen(@"late miniplayer received cover", ^BOOL { return art.hidden; }, ^{
        HARNESS_CHECK(overlay.superview && !completions);
        if (timeout) {
            HARNESS_CHECK(!tile.image && CACurrentMediaTime() - start >= limit);
            CGRect target = [art convertRect:art.bounds toView:overlay];
            HARNESS_CHECK(CGRectEqualToRect(overlay.subviews[1].frame, target));
        } else if (wait) {
            [overlay sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(!art.hidden && !overlay.superview && completions == 1);
        }
        HarnessWhen(@"cold artwork restored", ^BOOL { return completions == 1 && !overlay.superview; }, ^{
            [home removeFromSuperview];
            done();
        });
    });
}

static void checkCoverFlight(UIWindow *window, dispatch_block_t done) {
    UIImageView *art = [[UIImageView alloc] initWithImage:makeSolidImage(CGSizeMake(120, 120), UIColor.systemBlueColor)];
    art.frame = CGRectMake(24, CGRectGetHeight(window.bounds) - 104, 42, 42);
    art.layer.cornerRadius = 9;
    [window.rootViewController.view addSubview:art];
    CGRect destination = [art convertRect:art.bounds toView:window];
    SGLaunchArtworkTargetProvider target = ^CGRect(UIWindow *host, CGFloat *radius, UIView **view) {
        if (art.window != host) return CGRectNull;
        *radius = art.layer.cornerRadius;
        *view = art;
        return [art convertRect:art.bounds toView:host];
    };
    for (NSValue *value in @[[NSValue valueWithCGRect:CGRectNull], [NSValue valueWithCGRect:CGRectZero]]) {
        SGLaunchSetArtworkTargetProvider(^CGRect(UIWindow *host, CGFloat *radius, UIView **view) {
            *view = art;
            return value.CGRectValue;
        });
        UIView *fallback = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, YES, art.image, nil);
        CALayer *clock = fallback.layer;
        clock.speed = 0;
        clock.timeOffset = 100;
        [CATransaction flush];
        clock.timeOffset = 100.58;
        [CATransaction flush];
        HARNESS_CHECK(!art.hidden && fabs(clock.presentationLayer.opacity - 0.5) < 0.01);
        HARNESS_CHECK(CGPointEqualToPoint(fallback.subviews.lastObject.layer.presentationLayer.position,
                                          CGPointMake(CGRectGetMidX(fallback.bounds), CGRectGetMidY(fallback.bounds))));
        SGLaunchAnimationDismissActive();
    }
    SGLaunchSetArtworkTargetProvider(target);
    harnessMotion = reduceMotion;
    HARNESS_CHECK(!SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, NO, art.image, nil));
    UIView *calm = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, YES, art.image, nil);
    HARNESS_CHECK(calm.superview && !art.hidden && calm.layer.animationKeys.count);
    HARNESS_CHECK(!calm.subviews.lastObject.layer.animationKeys.count);
    SGLaunchAnimationDismissActive();
    harnessMotion = allowMotion;

    for (NSNumber *background in @[@NO, @YES]) {
        __block NSUInteger calls = 0;
        UIView *flight = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, YES, art.image, ^{
            HARNESS_CHECK(!art.hidden && ++calls == 1);
        });
        HARNESS_CHECK(art.hidden);
        if (background.boolValue)
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        else SGLaunchAnimationDismissActive();
        HARNESS_CHECK(!art.hidden && !flight.superview && calls == 1);
    }

    __block NSUInteger completions = 0;
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleLastPlayed, YES, art.image, ^{
        HARNESS_CHECK(!art.hidden && ++completions == 1);
    });
    CALayer *clock = overlay.layer;
    CALayer *hero = overlay.subviews.lastObject.layer;
    CALayer *card = overlay.subviews.lastObject.subviews.firstObject.layer;
    CALayer *backdrop = overlay.subviews.firstObject.layer;
    clock.speed = 0;
    clock.timeOffset = 100;
    [CATransaction flush];
    HARNESS_CHECK(art.hidden && hero.presentationLayer.bounds.size.width == 156);
    clock.timeOffset = 100.22;
    [CATransaction flush];
    HARNESS_CHECK(hero.presentationLayer.bounds.size.width > 42 && hero.presentationLayer.bounds.size.width < 156);
    HARNESS_CHECK(backdrop.presentationLayer.opacity > 0 && backdrop.presentationLayer.opacity < 1);
    clock.timeOffset = 100.435;
    [CATransaction flush];
    CGRect landed = hero.presentationLayer.frame;
    HARNESS_CHECK(fabs(landed.origin.x - destination.origin.x) < 1 && fabs(landed.origin.y - destination.origin.y) < 1);
    HARNESS_CHECK(fabs(card.presentationLayer.bounds.size.width - 42) < 1 &&
                  fabs(card.presentationLayer.bounds.size.height - 42) < 1);
    HARNESS_CHECK(fabs(card.presentationLayer.cornerRadius - 9) < 0.1);
    HARNESS_CHECK(art.hidden && backdrop.presentationLayer.opacity < 0.01 && clock.presentationLayer.opacity > 0.99);
    clock.beginTime = [clock.superlayer convertTime:CACurrentMediaTime() fromLayer:nil];
    clock.speed = 1;
    HarnessWhen(@"preview cover handed off", ^BOOL { return completions == 1 && !overlay.superview; }, ^{
        checkColdCover(window, art, NO, NO, ^{
            checkColdCover(window, art, YES, NO, ^{
                checkColdCover(window, art, YES, YES, ^{
                    SGLaunchSetArtworkTargetProvider(nil);
                    [art removeFromSuperview];
                    done();
                });
            });
        });
    });
}

static void runChecks(UIWindow *window, LaunchFixture *late) {
    // Cold-launch observer was armed with Glass before UIApplicationMain.
    // Wait until cold-launch overlay finishes and cleans up, then verify no replay on reactivation.
    LaunchFixture *launch = (id)window.rootViewController.childViewControllers.firstObject;
    HARNESS_CHECK(launch.logo.hidden);
    HarnessWhen(@"cold-launch overlay finished", ^BOOL {
        return window.subviews.count == 1;
    }, ^{
        NSUInteger baseCount = window.subviews.count;
        HARNESS_CHECK(late.logo.hidden && !late.view.hidden && late.view.window == window);
        [late willMoveToParentViewController:nil];
        [late.view removeFromSuperview];
        [late removeFromParentViewController];
        HARNESS_CHECK(launch.logo.hidden && !launch.view.hidden && launch.view.window == window);
        HARNESS_CHECK(!SGLaunchAnimationTriggerColdLaunchIfNeeded(window));
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:window.windowScene];
        HARNESS_CHECK(window.subviews.count == baseCount);

        checkPreferencesAndShuffle();
        checkArtworkCache(window, ^{
            checkReduceMotionAndReplacement(window, ^{
                checkAllStylesPresentation(window, SGLaunchAnimationAllStyles(), 0, ^{
                    checkColdTimeline(window, SGLaunchAnimationStyleGlass, ^{
                        checkWaiting(window, launch, ^{
                            checkCoverFlight(window, ^{
                                checkSettingsUI(window, ^{
                                    resetPrefs();
                                    SGLaunchArtworkClearCache();
                                    puts("launch-animation: prefs, shuffle, cache, 8 styles, reduce-motion and settings passed");
                                    exit(0);
                                });
                            });
                        });
                    });
                });
            });
        });
    });
}

#pragma mark - Catalyst Scene

@interface LaunchAnimationScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation LaunchAnimationScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 1;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    LaunchFixture *launch = [LaunchFixture new];
    [root addChildViewController:launch];
    [root.view addSubview:launch.view];
    [launch didMoveToParentViewController:root];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    HarnessWhen(@"cold-launch overlay attached", ^BOOL {
        return launch.logo.hidden && self.window.subviews.count > 1;
    }, ^{
        LaunchFixture *late = [LaunchFixture new];
        [root addChildViewController:late];
        [root.view addSubview:late.view];
        [late didMoveToParentViewController:root];
        HarnessWhen(@"late splash suppressed during playback", ^BOOL {
            return late.logo.hidden;
        }, ^{
            HARNESS_CHECK(self.window.subviews.count > 1 && !late.view.hidden && late.view.window == self.window);
            HarnessWhen(@"active scene", ^BOOL {
                return UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                       scene.activationState == UISceneActivationStateForegroundActive;
            }, ^{
                runChecks(self.window, late);
            });
        });
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        harnessMotion = allowMotion;
        resetPrefs();
        SGSetEnabled(SGKeyStock, YES);
        SGSetLaunchAnimationStyle(SGLaunchAnimationStyleGlass);
        HARNESS_CHECK(SGHidden(SGKeyStock));
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
