#import "../harness-fail.h"
#import "Core/SGAccentWash.h"
#import "Core/SGPageWash.h"
#import "Core/SGVisualMode.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Theme/AppLook.h"

BOOL SGRedesignedUI(void) { return !getenv("NATIVE"); }
BOOL SGNativeUI(void) { return !SGRedesignedUI(); }
NSBundle *SGResourceBundle(void) { return [NSBundle bundleWithPath:@(getenv("MODES_BUNDLE"))]; }
UIColor *SGColorRGB(NSInteger rgb) {
    return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

@interface LaunchDefaults : NSUserDefaults
@property(nonatomic, strong) NSMutableDictionary *values;
@end
@implementation LaunchDefaults
- (id)objectForKey:(NSString *)key { return self.values[key]; }
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { self.values[key] = @(value); }
- (void)setBool:(BOOL)value forKey:(NSString *)key { self.values[key] = @(value); }
@end
@implementation NSUserDefaults (VisualModeFixture)
+ (NSUserDefaults *)visualModeDefaults {
    static LaunchDefaults *store;
    if (!store) {
        store = [LaunchDefaults new];
        store.values = [NSMutableDictionary new];
        const char *mode = getenv("MODE_INDEX");
        if (mode) store.values[SGKeyVisualMode] = @(atoi(mode));
    }
    return store;
}
@end
#define standardUserDefaults visualModeDefaults
#import "Core/SGPrefs.m"
#import "Core/SGVisualMode.m"
#undef standardUserDefaults

@interface Conditions : NSObject
@property BOOL lowPowerModeEnabled;
@property NSProcessInfoThermalState thermalState;
@end
@implementation Conditions
+ (instancetype)processInfo {
    static Conditions *current;
    if (!current) current = [Conditions new];
    return current;
}
@end
#define NSProcessInfo Conditions
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#undef NSProcessInfo
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "power.inc"
BOOL SGRReduceTransparency(void) { return NO; }
static BOOL lines, reduced, still;
BOOL SGRPlayerLyricsOpen(void) { return lines; }
BOOL SGRPlayerStillOn(void) { return still; }
BOOL SGRPlayerTwoColumns(void) { return NO; }
SGRArtworkField *SGRLandscapeLyricsField(void) { return nil; }
BOOL SGRReduceMotion(void) { return reduced; }
#define standardUserDefaults visualModeDefaults
#import "player.inc"
#undef standardUserDefaults

static void checkLyrics(void) {
    LaunchDefaults *store = (id)NSUserDefaults.visualModeDefaults;
    NSDictionary *saved = store.values.copy;
    NSString *key = SGCurrentVisualMode() ? SGKeyModePlayerBackground : SGRKeyPlayerBackground;
    lines = YES;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundPlayer);
    for (id bad in @[@(-1), @4, @"1", @YES, @1.5, @[]]) {
        store.values[SGRKeyLyricsBackground] = bad;
        HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundPlayer);
    }
    NSInteger last = SGCurrentVisualMode() ? SGRPlayerBackgroundScene : SGRPlayerBackgroundPhoto;
    for (NSInteger player = 0; player <= last; player++) {
        SGSetInt(key, player);
        for (NSInteger choice = 0; choice <= 3; choice++) {
            SGSetInt(SGRKeyLyricsBackground, choice);
            lines = YES;
            HARNESS_CHECK(lyricsChoice() == choice && SGRPlayerBackground() == player);
            lines = NO;
            HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundPlayer && SGRPlayerRenderedBackground() == player);
        }
    }
    lines = YES;
    SGSetInt(SGRKeyLyricsBackground, 1);
    reduced = YES;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundStill);
    reduced = NO;
    Conditions.processInfo.thermalState = NSProcessInfoThermalStateFair;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundAnimated);
    Conditions.processInfo.thermalState = NSProcessInfoThermalStateSerious;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundStill);
    Conditions.processInfo.thermalState = NSProcessInfoThermalStateNominal;
    SGSetEnabled(SGKeyOptimizeLowPower, NO);
    Conditions.processInfo.lowPowerModeEnabled = YES;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundStill);
    Conditions.processInfo.lowPowerModeEnabled = NO;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundAnimated);
    SGSetInt(key, SGRPlayerBackgroundAnimated);
    SGSetInt(SGRKeyLyricsBackground, SGRLyricsBackgroundPlayer);
    still = YES;
    Conditions.processInfo.thermalState = NSProcessInfoThermalStateCritical;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundStill);
    Conditions.processInfo.thermalState = NSProcessInfoThermalStateNominal;
    HARNESS_CHECK(lyricsChoice() == SGRLyricsBackgroundPlayer);
    still = NO;
    lines = NO;
    store.values = saved.mutableCopy;
    SGPrefsChanged();
}

static void checkModes(void) {
    HARNESS_CHECK(!SGModeWallpaperName(SGModeNormal) && !SGModeWallpaperName(SGModeCount));
    for (NSInteger mode = SGModeAeroDay; mode < SGModeCount; ++mode) {
        NSString *path = SGModeWallpaperName((SGVisualMode)mode);
        HARNESS_CHECK(path.length > 0);
        HARNESS_CHECK([UIImage imageWithContentsOfFile:[SGResourceBundle().bundlePath stringByAppendingPathComponent:path]]);
    }
    UIView *cover = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    cover.layer.cornerRadius = 7;
    SGRModeFinishCover(cover);
    if (SGRedesignedUI() && getenv("MODE_INDEX")) {
        HARNESS_CHECK(SGCurrentVisualMode() == SGModeBubbles && cover.layer.cornerRadius == SGRModeCoverRadius(100));
        HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundScene);
        cover.bounds = CGRectZero;
        SGRModeFinishCover(cover);
        cover.bounds = CGRectMake(0, 0, 64, 64);
        HARNESS_CHECK(CGRectEqualToRect(cover.layer.sublayers.firstObject.frame, cover.bounds));
        SGRModeRemoveReflection(cover);
        HARNESS_CHECK(cover.layer.cornerRadius == 7 && !cover.clipsToBounds);
    } else {
        HARNESS_CHECK(SGCurrentVisualMode() == SGModeNormal && !SGModeWallpaper());
        HARNESS_CHECK(cover.layer.cornerRadius == 7 && !cover.layer.sublayers.count && !cover.clipsToBounds);
        HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundColours);
    }
}

static double linear(double c) { return c > .04045 ? pow((c + .055) / 1.055, 2.4) : c / 12.92; }
static double brightness(double r, double g, double b) { return .2126 * linear(r) + .7152 * linear(g) + .0722 * linear(b) + .05; }

// The lowest contrast of `ink` with any pixel of `area`, the surface laid over white and over black content. The bitmap
// is one pixel a point on every machine.
static double contrast(UIColor *ink, CALayer *surface, CGFloat opacity, CGRect area) {
    size_t w = surface.bounds.size.width, h = surface.bounds.size.height;
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(ctx, 0, h);
    CGContextScaleCTM(ctx, 1, -1);
    [surface renderInContext:ctx];
    CGContextRelease(ctx);
    CGFloat r, g, b;
    HARNESS_CHECK([ink getRed:&r green:&g blue:&b alpha:NULL]);
    double text = brightness(r, g, b), worst = INFINITY;
    const uint8_t *bytes = pixels.bytes;
    for (size_t y = CGRectGetMinY(area); y < CGRectGetMaxY(area); y++) for (size_t x = CGRectGetMinX(area); x < CGRectGetMaxX(area); x++) {
        const uint8_t *p = bytes + (y * w + x) * 4;
        HARNESS_CHECK(p[3] == 255);
        for (int behind = 0; behind < 2; behind++) {
            double c[3];
            for (int i = 0; i < 3; i++) c[i] = p[i] / 255.0 * opacity + behind * (1 - opacity);
            double ground = brightness(c[0], c[1], c[2]);
            worst = MIN(worst, MAX(ground, text) / MIN(ground, text));
        }
    }
    return worst;
}

static void checkInk(NSString *what, double least, UIColor *ink, CALayer *surface, CGFloat opacity, CGRect area) {
    double ratio = contrast(ink, surface, opacity, area);
    if (ratio < least) HARNESS_FAIL(@"%@: %.2f:1, wanted %.1f:1", what, ratio, least);
}

// Where the 56 pt card and the 48 pt minimized one write; play stands just before skip.
static const CGRect kTitle = {{56, 11}, {190, 18}}, kArtists = {{56, 29}, {190, 16}}, kPlay = {{256, 17}, {24, 22}}, kSkip = {{300, 20}, {40, 16}};
static const CGRect kInlineTitle = {{48, 14}, {120, 20}}, kInlinePlay = {{160, 13}, {24, 22}}, kInlineSkip = {{190, 16}, {40, 16}};

static CALayer *plate(SGVisualMode mode, CGSize size) {
    CALayer *layer = SGRModePlateFor(mode, SGRModeBar);
    layer.frame = (CGRect){CGPointZero, size};
    layer.cornerRadius = SGRModeSurfaceRadiusFor(mode, SGRModeBar, size.height);
    return layer;
}

static void checkMiniPlayerInk(void) {
    const CGSize card = {360, 56}, row = {240, 48};
    for (SGVisualMode mode = SGModeAeroDay; mode < SGModeCount; mode++) {
        NSString *name = SGModePhotoKey(mode);
        CGFloat film = SGModeCinema(mode) ? SGRCinemaBarOpacity() : 1;
        CALayer *full = plate(mode, card), *minimized = plate(mode, row);
        // Spotify draws its play glyph white, and it stays white where the bar has no ink for it.
        UIColor *play = SGRModeBarPlayInk(mode) ?: UIColor.whiteColor;
        checkInk([name stringByAppendingString:@" title"], 4.5, SGRModeBarInk(mode, NO), full, film, kTitle);
        checkInk([name stringByAppendingString:@" artists"], 4.5, SGRModeBarInk(mode, YES), full, film, kArtists);
        checkInk([name stringByAppendingString:@" minimized title"], 4.5, SGRModeBarInk(mode, NO), minimized, film, kInlineTitle);
        checkInk([name stringByAppendingString:@" skip"], 3, SGRModeBarSkipInk(mode), full, film, kSkip);
        checkInk([name stringByAppendingString:@" minimized skip"], 3, SGRModeBarSkipInk(mode), minimized, film, kInlineSkip);
        checkInk([name stringByAppendingString:@" play"], 3, play, full, film, kPlay);
        checkInk([name stringByAppendingString:@" minimized play"], 3, play, minimized, film, kInlinePlay);
    }
    // An app look's plate stands on the card in every mode.
    for (SGRLookKind kind = SGRLookGlossyDay; kind <= SGRLookBubbles; kind++) {
        SGRLook *look = SGRLookOfKind(kind);
        CGFloat radius = look.square ? 2 : 28;
        CALayer *surface = [CALayer layer];
        surface.frame = (CGRect){CGPointZero, card};
        surface.contents = (__bridge id)look.plate(card, radius).CGImage;
        NSString *name = [NSString stringWithFormat:@"look %ld", (long)kind];
        checkInk([name stringByAppendingString:@" title"], 4.5, look.barInk, surface, 1, kTitle);
        checkInk([name stringByAppendingString:@" artists"], 4.5, look.barDim, surface, 1, kArtists);
        checkInk([name stringByAppendingString:@" skip"], 3, look.barInk, surface, 1, kSkip);
    }
}

static void checkWash(void) {
    SGSetInt(SGRedesignedUI() ? SGRKeyAccent : SGKeyAccent, 0x336699);
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 640)
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    SGApplyPageWash(list, nil);
    HARNESS_CHECK(!list.backgroundView && !SGAccentWash(0.14));
    SGSetAccentWashEnabled(0x336699, YES);
    HARNESS_CHECK(!SGAccentWashForRGB(0x123456, 0.1));
    CAGradientLayer *layer = (id)list.backgroundView.layer;
    HARNESS_CHECK(layer.colors.count && !list.backgroundView.userInteractionEnabled);
    CGFloat r, g, b, a;
    UIColor *top = [UIColor colorWithCGColor:(__bridge CGColorRef)layer.colors.firstObject];
    HARNESS_CHECK([top getRed:&r green:&g blue:&b alpha:&a]);
    HARNESS_CHECK(fabs(r - 0.2) < 0.001 && fabs(g - 0.4) < 0.001 && fabs(b - 0.6) < 0.001);
    HARNESS_CHECK(a > 0 && a <= 0.141 && !CGColorGetAlpha((__bridge CGColorRef)layer.colors.lastObject));
    SGSetAccentWashEnabled(0x336699, NO);
    HARNESS_CHECK(!list.backgroundView);
    UIView *original = [UIView new];
    list.backgroundView = original;
    SGSetAccentWashEnabled(0x336699, YES);
    HARNESS_CHECK(list.backgroundView == original);
    SGSetAccentWashEnabled(0x336699, NO);
}

static void checkPowerAndBlur(void) {
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 640)], *background = [UIView new];
    [host addSubview:background];
    SGRPlayerPlaceControlsBlur(background, 360, 610);
    HARNESS_CHECK(host.subviews.count == 1);
    SGSetEnabled(SGRKeyPlayerControlsBlur, YES);
    SGRPlayerPlaceControlsBlur(background, 360, 610);
    UIView *blur = host.subviews.lastObject;
    HARNESS_CHECK(host.subviews.count == 2 && [blur.accessibilityIdentifier isEqual:@"retrine.player.controlsBlur"]);
    HARNESS_CHECK(!blur.userInteractionEnabled && blur.accessibilityElementsHidden);
    HARNESS_CHECK(blur.layer.filters.count && !blur.backgroundColor && !blur.subviews.count);
    HARNESS_CHECK(CGRectGetMinY(blur.frame) < 360 && CGRectGetMaxY(blur.frame) == 610 && blur.frame.size.width == 320);
    SGRPlayerPlaceControlsBlur(background, 300, 500);
    HARNESS_CHECK(host.subviews.lastObject == blur && CGRectGetMinY(blur.frame) < 300 && CGRectGetMaxY(blur.frame) == 500);
    __block NSMutableArray *changes = [NSMutableArray array];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SGOptimizedModeDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        [changes addObject:@(SGOptimizedModeActive())];
        SGRPlayerPlaceControlsBlur(background, 360, 610);
    }];
    Conditions *process = Conditions.processInfo;
    process.lowPowerModeEnabled = YES;
    refreshOptimizedMode();
    HARNESS_CHECK(!blur.superview && SGHidden(SGRKeyPlayerControlsBlur));
    HARNESS_CHECK(SGRPlayerRenderedBackground() == SGRPlayerBackgroundStill && SGRPlayerBackground() == SGRPlayerBackgroundColours);
    process.thermalState = NSProcessInfoThermalStateFair;
    process.lowPowerModeEnabled = NO;
    refreshOptimizedMode();
    HARNESS_CHECK(!SGOptimizedModeActive() && host.subviews.count == 2);
    process.thermalState = NSProcessInfoThermalStateNominal;
    refreshOptimizedMode();
    HARNESS_CHECK(host.subviews.count == 2);
    process.thermalState = NSProcessInfoThermalStateSerious;
    refreshOptimizedMode();
    SGSetEnabled(SGKeyOptimizeLowPower, NO);
    refreshOptimizedMode();
    HARNESS_CHECK(([changes isEqual:@[@YES, @NO, @YES, @NO]]));
    HARNESS_CHECK(SGRPlayerRenderedBackground() == SGRPlayerBackgroundColours);
    [center removeObserver:observer];
    SGSetEnabled(SGRKeyPlayerControlsBlur, NO);
    SGRPlayerPlaceControlsBlur(background, 360, 610);
    HARNESS_CHECK(host.subviews.count == 1);
}

int main(void) {
    @autoreleasepool {
        checkModes();
        checkMiniPlayerInk();
        if (SGRedesignedUI()) checkLyrics();
        checkWash();
        if (!getenv("MODE_INDEX")) checkPowerAndBlur();
        puts("Visual modes, wash and player checks passed");
    }
    return 0;
}
