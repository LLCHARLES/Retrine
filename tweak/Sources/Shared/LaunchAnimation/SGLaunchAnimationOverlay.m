#import "SGLaunchAnimation.h"
#import "Core/SGCore.h"
#import "Core/SGAccentWash.h"
#import "Core/SGTopController.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const SGLaunchAnimationStyle kSGAnimatedStyles[] = {
    SGLaunchAnimationStyleGlass,
    SGLaunchAnimationStyleSpotifyDefault,
    SGLaunchAnimationStyleLastPlayed,
    SGLaunchAnimationStyleVinyl,
    SGLaunchAnimationStyleWaves,
    SGLaunchAnimationStyleDrops,
};
static const uint32_t kSGAnimatedStyleCount = (uint32_t)(sizeof(kSGAnimatedStyles) / sizeof(kSGAnimatedStyles[0]));

static const CGFloat kSGDropAngles[6] = { 0.0, 0.35, 1.55, 2.72, 3.88, 5.15 };
static const CGFloat kSGDropDistances[6] = { 0.0, 88.0, 76.0, 96.0, 82.0, 92.0 };

static const NSTimeInterval kSGReduceMotionPreviewDuration = 0.46;
// SpringBoard dissolves the system launch screen over the first ~0.3 s of app frames.
static const NSTimeInterval kSGLaunchScreenDissolve = 0.3;

#pragma mark - Preferences & Metadata

SGLaunchAnimationStyle SGLaunchAnimationSanitizeStyle(NSInteger rawValue) {
    if (rawValue >= SGLaunchAnimationStyleNone && rawValue < SGLaunchAnimationStyleCount) {
        return (SGLaunchAnimationStyle)rawValue;
    }
    return SGLaunchAnimationStyleNone;
}

SGLaunchAnimationStyle SGLaunchAnimationCurrentStyle(void) {
    return SGLaunchAnimationSanitizeStyle(SGInt(SGKeyLaunchAnimationStyle, SGLaunchAnimationStyleNone));
}

void SGSetLaunchAnimationStyle(SGLaunchAnimationStyle style) {
    style = SGLaunchAnimationSanitizeStyle(style);
    SGSetInt(SGKeyLaunchAnimationStyle, style);
    SGLaunchArtworkPrepareForStyle(style);
}

BOOL SGLaunchAnimationWaitForHome(void) {
    return SGHidden(SGKeyLaunchAnimationWaitForHome);
}

void SGSetLaunchAnimationWaitForHome(BOOL enabled) {
    SGSetEnabled(SGKeyLaunchAnimationWaitForHome, enabled);
}

SGLaunchAnimationStyle SGLaunchAnimationResolveStyle(SGLaunchAnimationStyle style,
                                                     uint32_t (^randomIndex)(uint32_t upperBound)) {
    SGLaunchAnimationStyle sanitized = SGLaunchAnimationSanitizeStyle(style);
    if (sanitized != SGLaunchAnimationStyleShuffle) return sanitized;
    uint32_t pick = randomIndex ? (randomIndex(kSGAnimatedStyleCount) % kSGAnimatedStyleCount)
                                : arc4random_uniform(kSGAnimatedStyleCount);
    return kSGAnimatedStyles[pick];
}

NSArray<NSNumber *> *SGLaunchAnimationAllStyles(void) {
    return @[
        @(SGLaunchAnimationStyleGlass),
        @(SGLaunchAnimationStyleSpotifyDefault),
        @(SGLaunchAnimationStyleLastPlayed),
        @(SGLaunchAnimationStyleVinyl),
        @(SGLaunchAnimationStyleWaves),
        @(SGLaunchAnimationStyleDrops),
        @(SGLaunchAnimationStyleShuffle),
        @(SGLaunchAnimationStyleNone),
    ];
}

NSString *SGLaunchAnimationStyleName(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return SGL(@"settings.launch_animation.style.glass", @"Glass");
        case SGLaunchAnimationStyleSpotifyDefault:
            return SGL(@"settings.launch_animation.style.spotify_default", @"Spotify default");
        case SGLaunchAnimationStyleLastPlayed:
            return SGL(@"settings.launch_animation.style.last_played", @"Last played");
        case SGLaunchAnimationStyleVinyl:
            return SGL(@"settings.launch_animation.style.vinyl", @"Vinyl");
        case SGLaunchAnimationStyleWaves:
            return SGL(@"settings.launch_animation.style.waves", @"Waves");
        case SGLaunchAnimationStyleDrops:
            return SGL(@"settings.launch_animation.style.drops", @"Drops");
        case SGLaunchAnimationStyleShuffle:
            return SGL(@"settings.launch_animation.style.shuffle", @"Shuffle");
        case SGLaunchAnimationStyleNone:
        default:
            return SGL(@"settings.launch_animation.style.none", @"None");
    }
}

NSString *SGLaunchAnimationStyleDetail(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return SGL(@"settings.launch_animation.detail.glass", @"Frosted liquid-glass lens with a specular bloom");
        case SGLaunchAnimationStyleSpotifyDefault:
            return SGL(@"settings.launch_animation.detail.spotify_default", @"Classic Spotify green emblem pulse and fade");
        case SGLaunchAnimationStyleLastPlayed:
            return SGL(@"settings.launch_animation.detail.last_played", @"Blurred last-played album artwork dissolve");
        case SGLaunchAnimationStyleVinyl:
            return SGL(@"settings.launch_animation.detail.vinyl", @"Spinning vinyl record with your last-played cover");
        case SGLaunchAnimationStyleWaves:
            return SGL(@"settings.launch_animation.detail.waves", @"Concentric translucent accent waves");
        case SGLaunchAnimationStyleDrops:
            return SGL(@"settings.launch_animation.detail.drops", @"Liquid droplets and ripples radiating outward");
        case SGLaunchAnimationStyleShuffle:
            return SGL(@"settings.launch_animation.detail.shuffle", @"Picks a different animated style on each launch");
        case SGLaunchAnimationStyleNone:
        default:
            return SGL(@"settings.launch_animation.detail.none", @"Skip the launch animation for instant entry");
    }
}

NSString *SGLaunchAnimationStyleSymbol(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return @"sparkles";
        case SGLaunchAnimationStyleSpotifyDefault:
            return @"dot.radiowaves.left.and.right";
        case SGLaunchAnimationStyleLastPlayed:
            return @"music.note.square.stack";
        case SGLaunchAnimationStyleVinyl:
            return @"opticaldisc";
        case SGLaunchAnimationStyleWaves:
            return @"water.waves";
        case SGLaunchAnimationStyleDrops:
            return @"drop.fill";
        case SGLaunchAnimationStyleShuffle:
            return @"shuffle";
        case SGLaunchAnimationStyleNone:
        default:
            return @"nosign";
    }
}

BOOL SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyle style, BOOL reduceMotion) {
    if (reduceMotion) return NO;
    return SGLaunchAnimationSanitizeStyle(style) != SGLaunchAnimationStyleNone;
}

#pragma mark - Color & Fallback Drawing Helpers

static UIColor *srgbColor(NSInteger rgb, CGFloat alpha) {
    CGColorRef cg = CGColorCreateSRGB(((rgb >> 16) & 0xFF) / 255.0,
                                      ((rgb >> 8) & 0xFF) / 255.0,
                                      (rgb & 0xFF) / 255.0,
                                      alpha);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

static UIColor *activeAccentColor(CGFloat alpha) {
    return srgbColor(SGAccentWashRGB(SGRedesignedUI()), alpha);
}

static UIImage *fallbackArtworkImage(UIColor *accent) {
    const CGFloat side = 240.0;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGFloat h = 0, s = 0, b = 0, a = 0;
        [accent getHue:&h saturation:&s brightness:&b alpha:&a];
        UIColor *top = [UIColor colorWithHue:h saturation:MIN(1.0, s * 0.65) brightness:MAX(0.28, b * 0.55) alpha:1.0];
        UIColor *bottom = [UIColor colorWithHue:fmod(h + 0.08, 1.0) saturation:MIN(1.0, s * 0.55) brightness:0.10 alpha:1.0];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)top.CGColor, (id)bottom.CGColor], NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(side, side), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.34 weight:UIImageSymbolWeightMedium];
        UIImage *note = [[UIImage systemImageNamed:@"music.note" withConfiguration:cfg]
            imageWithTintColor:[UIColor colorWithWhite:1.0 alpha:0.62]
                 renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (note) {
            [note drawAtPoint:CGPointMake((side - note.size.width) * 0.5, (side - note.size.height) * 0.5)];
        }
    }];
}

static UIView *centeredContainer(UIView *host, CGSize size) {
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    view.center = CGPointMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds));
    view.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    return view;
}

#pragma mark - Launch destination

typedef struct {
    NSUInteger slots, loaded;
    BOOL launch, home, library;
} SGLaunchContent;

static const CGFloat kShortcutSidePoints = 40;
static const CGFloat kShelfSidePoints = 80;
static const NSTimeInterval kExitDuration = 0.20;
static const NSTimeInterval kCoverRise = 0.36;
static const NSTimeInterval kCoverExit = 0.44;

static SGLaunchArtworkTargetProvider sg_artworkTarget;

void SGLaunchSetArtworkTargetProvider(SGLaunchArtworkTargetProvider provider) {
    sg_artworkTarget = [provider copy];
}

static BOOL homeContainer(NSString *name) {
    return [name containsString:@"Home_EvoPageImpl"] || [name containsString:@"Home_CarouselKit"] ||
           [name containsString:@"Home_AnchorsAndShortcutsKit"];
}

static BOOL loadedCover(UIImageView *view) {
    UIImage *image = view.image;
    CGImageRef bitmap = image.CGImage;
    // Shortcuts are 48pt square; shelf images are larger. Exclude template glyphs and tiny swatches.
    return bitmap && !image.isSymbolImage && image.renderingMode != UIImageRenderingModeAlwaysTemplate &&
           MIN(CGImageGetWidth(bitmap), CGImageGetHeight(bitmap)) >= kShortcutSidePoints;
}

static void inspectContent(UIView *view, CGRect clip, BOOL inHome, BOOL *cardLoaded, SGLaunchContent *content) {
    if (content->launch || view.hidden || view.alpha <= 0.01) return;
    CGRect visible = CGRectIntersection(clip, [view convertRect:view.bounds toView:view.window]);
    if (CGRectIsEmpty(visible) && view.clipsToBounds) return;
    NSString *identifier = view.accessibilityIdentifier;
    NSString *name = NSStringFromClass(view.class);
    BOOL card = [identifier isEqual:@"Components.UI.HomeCard"] || [identifier isEqual:@"Shortcut.Card.Home"];
    BOOL loaded = NO;
    if (!CGRectIsEmpty(visible)) {
        NSString *owner = [view.nextResponder isKindOfClass:UIViewController.class]
            ? NSStringFromClass(view.nextResponder.class) : @"";
        if ([owner hasSuffix:@"LaunchViewController"]) {
            content->launch = YES;
            return;
        }
        inHome |= card || homeContainer(name) || homeContainer(owner);
        if ([name hasSuffix:@"YourLibraryView"]) content->library = YES;
        content->home |= inHome;
        if (card) cardLoaded = &loaded;
        if (inHome && ([name containsString:@"Placeholder"] || [identifier.lowercaseString containsString:@"placeholder"] ||
                       [name containsString:@"Skeleton"] || [identifier.lowercaseString containsString:@"skeleton"])) {
            if (!cardLoaded || card) content->slots++;
            return;
        }
        if (inHome && [view isKindOfClass:UIImageView.class]) {
            CGSize size = view.bounds.size;
            BOOL encore = [view.superview.accessibilityIdentifier isEqual:@"Encore.ImageView"];
            CGFloat minimum = (cardLoaded || encore) ? kShortcutSidePoints : kShelfSidePoints;
            if (MIN(size.width, size.height) >= minimum && MAX(size.width, size.height) <= MIN(size.width, size.height) * 1.5) {
                BOOL ready = loadedCover((UIImageView *)view);
                if (cardLoaded) *cardLoaded |= ready;
                else {
                    content->slots++;
                    content->loaded += ready;
                }
            }
        }
    } else {
        card = NO;
    }
    for (UIView *child in view.subviews) {
        inspectContent(child, view.clipsToBounds ? visible : clip, inHome, cardLoaded, content);
    }
    if (card) {
        content->slots++;
        content->loaded += loaded;
    }
}

static BOOL launchDestinationReady(UIWindow *window, UIView *overlay) {
    NSMutableArray<NSString *> *path = [NSMutableArray array];
    NSMutableArray *presented = [NSMutableArray array];
    UIViewController *top = SGTopControllerInWindow(window, path, presented);
    if (!SGViewShown(top.viewIfLoaded)) return NO;
    SGLaunchContent content = {0};
    for (UIView *child in window.subviews) {
        if (child != overlay) inspectContent(child, window.bounds, NO, NULL, &content);
    }
    if (content.launch) return NO;
    BOOL destination = top.navigationController.viewControllers.count > 1;
    for (NSString *name in path) {
        if ([name hasSuffix:@"LaunchViewController"]) return NO;
        if (homeContainer(name)) content.home = YES;
        if ([name localizedCaseInsensitiveContainsString:@"login"] ||
            [name localizedCaseInsensitiveContainsString:@"onboarding"] ||
            [name containsString:@"Playlist"] || [name containsString:@"Album"] ||
            [name containsString:@"Artist"] || [name containsString:@"Search"] ||
            [name hasSuffix:@"BrowsePageViewController"] || [name containsString:@"Library"]) destination = YES;
    }
    if (presented.count) return YES;
    if (!content.home) return destination || content.library;
    return content.loaded && content.loaded == content.slots;
}

#pragma mark - Overlay View

@interface SGLaunchAnimationOverlayView : UIControl
@property (nonatomic, readonly) SGLaunchAnimationStyle resolvedStyle;
@property (nonatomic, copy) dispatch_block_t onFinish;
@property (nonatomic) BOOL finished;
- (instancetype)initWithFrame:(CGRect)frame
                        style:(SGLaunchAnimationStyle)resolvedStyle
              artworkOverride:(UIImage *)artworkOverride
                 reduceMotion:(BOOL)reduceMotion;
- (void)startAnimationWithHandoff:(BOOL)coldLaunch limit:(NSTimeInterval)limit;
- (void)dismiss;
- (void)finishAndCleanup;
@end

static __weak SGLaunchAnimationOverlayView *sg_activeOverlay;

@implementation SGLaunchAnimationOverlayView {
    CFRunLoopObserverRef _launchObserver;
    NSTimer *_poll;
    NSTimer *_timeout;
    BOOL _readyLastSample;
    BOOL _waiting;
    BOOL _exiting;
    UIView *_handoff;
    __weak UIView *_hiddenArtwork;
    BOOL _reduceMotion;
    BOOL _reduceTransparency;
    UIImage *_artwork;
    UIColor *_accent;
    UIView *_backdropView;
    UIView *_heroView;
    UIView *_secondaryView;
    CAGradientLayer *_sheenLayer;
    NSArray<CAShapeLayer *> *_waveLayers;
    NSArray<UIView *> *_dropletViews;
}

- (instancetype)initWithFrame:(CGRect)frame
                        style:(SGLaunchAnimationStyle)resolvedStyle
              artworkOverride:(UIImage *)artworkOverride
                 reduceMotion:(BOOL)reduceMotion {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _resolvedStyle = resolvedStyle;
    _reduceMotion = reduceMotion;
    _reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    _artwork = artworkOverride;
    _accent = activeAccentColor(1.0);
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = UIColor.clearColor;
    [self buildStyleHierarchy];
    return self;
}

- (void)dealloc {
    [self stopWaiting];
    [self stopWatchingLaunch];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if ((_waiting || _resolvedStyle == SGLaunchAnimationStyleLastPlayed) && !self.window && !self.finished)
        [self finishAndCleanup];
}

- (void)buildStyleHierarchy {
    switch (_resolvedStyle) {
        case SGLaunchAnimationStyleGlass:
            [self buildGlassStyle];
            break;
        case SGLaunchAnimationStyleSpotifyDefault:
            [self buildSpotifyDefaultStyle];
            break;
        case SGLaunchAnimationStyleLastPlayed:
            [self buildLastPlayedStyle];
            break;
        case SGLaunchAnimationStyleVinyl:
            [self buildVinylStyle];
            break;
        case SGLaunchAnimationStyleWaves:
            [self buildWavesStyle];
            break;
        case SGLaunchAnimationStyleDrops:
            [self buildDropsStyle];
            break;
        case SGLaunchAnimationStyleNone:
        default:
            [self buildNonePreviewStyle];
            break;
    }
}

#pragma mark - Style 1: Glass

- (void)buildGlassStyle {
    if (_reduceTransparency) {
        _backdropView = [[UIView alloc] initWithFrame:self.bounds];
        _backdropView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    } else {
        _backdropView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        _backdropView.frame = self.bounds;
    }
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *bloom = centeredContainer(self, CGSizeMake(210, 210));
    bloom.layer.cornerRadius = 105;
    bloom.backgroundColor = [_accent colorWithAlphaComponent:0.22];
    bloom.alpha = 0.65;
    [self addSubview:bloom];
    _secondaryView = bloom;

    UIView *lens = centeredContainer(self, CGSizeMake(112, 112));
    lens.layer.cornerRadius = 32;
    lens.clipsToBounds = YES;
    lens.layer.borderWidth = 1.0;
    lens.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.34].CGColor;
    if (_reduceTransparency) {
        lens.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.94];
    } else {
        UIVisualEffect *effect = SGGlassEffect() ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.frame = lens.bounds;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [lens addSubview:glass];
        lens.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    }

    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.frame = CGRectMake(-112, -24, 160, 160);
    sheen.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    sheen.startPoint = CGPointMake(0.0, 0.2);
    sheen.endPoint = CGPointMake(1.0, 0.8);
    [lens.layer addSublayer:sheen];
    _sheenLayer = sheen;

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightMedium];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"waveform" withConfiguration:cfg]];
    glyph.tintColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    glyph.contentMode = UIViewContentModeCenter;
    glyph.frame = lens.bounds;
    [lens addSubview:glyph];

    [self addSubview:lens];
    _heroView = lens;
}

#pragma mark - Style 2: Spotify Default

- (void)buildSpotifyDefaultStyle {
    UIColor *charcoal = srgbColor(0x121212, 1.0);
    UIColor *spotifyGreen = srgbColor(SGSpotifyGreen, 1.0);

    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = charcoal;
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *halo = centeredContainer(self, CGSizeMake(96, 96));
    halo.layer.cornerRadius = 48;
    halo.layer.borderWidth = 2.5;
    halo.layer.borderColor = [spotifyGreen colorWithAlphaComponent:0.55].CGColor;
    [self addSubview:halo];
    _secondaryView = halo;

    UIView *disc = centeredContainer(self, CGSizeMake(96, 96));
    disc.layer.cornerRadius = 48;
    disc.backgroundColor = spotifyGreen;

    CAShapeLayer *waves = [CAShapeLayer layer];
    waves.frame = disc.bounds;
    waves.fillColor = UIColor.clearColor.CGColor;
    waves.strokeColor = charcoal.CGColor;
    waves.lineCap = kCALineCapRound;
    waves.lineWidth = 6.2;

    UIBezierPath *arc1 = [UIBezierPath bezierPath];
    [arc1 moveToPoint:CGPointMake(22, 36)];
    [arc1 addQuadCurveToPoint:CGPointMake(76, 40) controlPoint:CGPointMake(50, 27)];

    UIBezierPath *arc2 = [UIBezierPath bezierPath];
    [arc2 moveToPoint:CGPointMake(26, 51)];
    [arc2 addQuadCurveToPoint:CGPointMake(71, 54) controlPoint:CGPointMake(49, 44)];

    UIBezierPath *arc3 = [UIBezierPath bezierPath];
    [arc3 moveToPoint:CGPointMake(31, 65)];
    [arc3 addQuadCurveToPoint:CGPointMake(65, 67) controlPoint:CGPointMake(48, 60)];

    [arc1 appendPath:arc2];
    [arc1 appendPath:arc3];
    waves.path = arc1.CGPath;
    [disc.layer addSublayer:waves];

    [self addSubview:disc];
    _heroView = disc;
}

#pragma mark - Style 3: Last Played

- (void)buildLastPlayedStyle {
    UIImage *cover = _artwork ?: SGLaunchArtworkMemoryImage() ?: fallbackArtworkImage(_accent);

    UIView *ambient = [[UIView alloc] initWithFrame:self.bounds];
    ambient.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    ambient.backgroundColor = srgbColor(0x0E0E10, 1.0);

    UIImageView *bgArt = [[UIImageView alloc] initWithFrame:ambient.bounds];
    bgArt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bgArt.contentMode = UIViewContentModeScaleAspectFill;
    bgArt.image = cover;
    bgArt.alpha = _reduceTransparency ? 0.25 : 0.72;
    [ambient addSubview:bgArt];

    if (!_reduceTransparency) {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        blur.frame = ambient.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [ambient addSubview:blur];
    }
    UIView *scrim = [[UIView alloc] initWithFrame:ambient.bounds];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:_reduceTransparency ? 0.55 : 0.34];
    [ambient addSubview:scrim];
    [self addSubview:ambient];
    _backdropView = ambient;

    UIView *cardWrapper = centeredContainer(self, CGSizeMake(156, 156));
    cardWrapper.layer.shadowColor = UIColor.blackColor.CGColor;
    cardWrapper.layer.shadowOpacity = 0.45;
    cardWrapper.layer.shadowRadius = 22;
    cardWrapper.layer.shadowOffset = CGSizeMake(0, 10);

    UIImageView *card = [[UIImageView alloc] initWithFrame:cardWrapper.bounds];
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    card.contentMode = UIViewContentModeScaleAspectFill;
    card.image = cover;
    card.clipsToBounds = YES;
    card.layer.cornerRadius = 24;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
    [cardWrapper addSubview:card];

    [self addSubview:cardWrapper];
    _heroView = cardWrapper;
}

#pragma mark - Style 4: Vinyl

- (void)buildVinylStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0D0D0F, 1.0);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *glow = centeredContainer(self, CGSizeMake(248, 248));
    glow.layer.cornerRadius = 124;
    glow.backgroundColor = [_accent colorWithAlphaComponent:0.14];
    [self addSubview:glow];
    _secondaryView = glow;

    const CGFloat diameter = 208.0;
    UIView *record = centeredContainer(self, CGSizeMake(diameter, diameter));
    record.layer.cornerRadius = diameter * 0.5;
    record.clipsToBounds = YES;
    record.backgroundColor = srgbColor(0x111114, 1.0);
    record.layer.borderWidth = 1.0;
    record.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;

    // Procedural concentric micro-grooves.
    CGPoint center = CGPointMake(diameter * 0.5, diameter * 0.5);
    for (CGFloat radius = 46.0; radius <= 98.0; radius += 5.0) {
        CAShapeLayer *groove = [CAShapeLayer layer];
        groove.frame = record.bounds;
        groove.fillColor = UIColor.clearColor.CGColor;
        groove.strokeColor = [UIColor colorWithWhite:1.0 alpha:((NSInteger)radius % 10 == 0) ? 0.10 : 0.055].CGColor;
        groove.lineWidth = 0.75;
        groove.path = [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:0 endAngle:(CGFloat)(M_PI * 2.0) clockwise:YES].CGPath;
        [record.layer addSublayer:groove];
    }

    // Diagonal metallic specular reflection across the grooves.
    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.frame = record.bounds;
    sheen.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.15].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.11].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    sheen.locations = @[@0.0, @0.24, @0.5, @0.76, @1.0];
    sheen.startPoint = CGPointMake(0.0, 0.0);
    sheen.endPoint = CGPointMake(1.0, 1.0);
    [record.layer addSublayer:sheen];

    // Center label with cached artwork or Retrine accent emblem.
    const CGFloat labelSize = 80.0;
    UIImage *cover = _artwork ?: SGLaunchArtworkMemoryImage();
    UIView *label = [[UIView alloc] initWithFrame:CGRectMake((diameter - labelSize) * 0.5, (diameter - labelSize) * 0.5, labelSize, labelSize)];
    label.layer.cornerRadius = labelSize * 0.5;
    label.clipsToBounds = YES;
    label.layer.borderWidth = 1.0;
    label.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    if (cover) {
        UIImageView *art = [[UIImageView alloc] initWithFrame:label.bounds];
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.image = cover;
        [label addSubview:art];
    } else {
        label.backgroundColor = [_accent colorWithAlphaComponent:0.85];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
        UIImageView *note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note" withConfiguration:cfg]];
        note.tintColor = [UIColor colorWithWhite:0.08 alpha:0.82];
        note.contentMode = UIViewContentModeCenter;
        note.frame = label.bounds;
        [label addSubview:note];
    }
    [record addSubview:label];

    UIView *spindle = [[UIView alloc] initWithFrame:CGRectMake((diameter - 10) * 0.5, (diameter - 10) * 0.5, 10, 10)];
    spindle.layer.cornerRadius = 5;
    spindle.backgroundColor = srgbColor(0x0D0D0F, 1.0);
    spindle.layer.borderWidth = 1.0;
    spindle.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [record addSubview:spindle];

    [self addSubview:record];
    _heroView = record;
}

#pragma mark - Style 5: Waves

- (void)buildWavesStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0B0C0F, _reduceTransparency ? 1.0 : 0.94);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *stage = centeredContainer(self, CGSizeMake(120, 120));
    NSMutableArray<CAShapeLayer *> *rings = [NSMutableArray arrayWithCapacity:4];
    const CGFloat widths[4] = { 3.0, 2.4, 2.0, 1.6 };
    const CGFloat alphas[4] = { 0.85, 0.68, 0.52, 0.38 };
    for (NSInteger i = 0; i < 4; i++) {
        CAShapeLayer *ring = [CAShapeLayer layer];
        ring.bounds = CGRectMake(0, 0, 96, 96);
        ring.position = CGPointMake(60, 60);
        ring.fillColor = UIColor.clearColor.CGColor;
        ring.strokeColor = [_accent colorWithAlphaComponent:alphas[i]].CGColor;
        ring.lineWidth = widths[i];
        ring.path = [UIBezierPath bezierPathWithOvalInRect:ring.bounds].CGPath;
        if (_reduceMotion) {
            CGFloat scale = 0.55 + i * 0.42;
            ring.transform = CATransform3DMakeScale(scale, scale, 1.0);
        } else {
            ring.opacity = 0.0;
        }
        [stage.layer addSublayer:ring];
        [rings addObject:ring];
    }
    _waveLayers = rings;

    UIView *core = [[UIView alloc] initWithFrame:CGRectMake(50, 50, 20, 20)];
    core.layer.cornerRadius = 10;
    core.backgroundColor = _accent;
    [stage addSubview:core];
    _secondaryView = core;

    [self addSubview:stage];
    _heroView = stage;
}

#pragma mark - Style 6: Drops

- (void)buildDropsStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0A0D12, _reduceTransparency ? 1.0 : 0.94);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *stage = centeredContainer(self, CGSizeMake(240, 240));
    NSMutableArray<CAShapeLayer *> *ripples = [NSMutableArray arrayWithCapacity:2];
    for (NSInteger i = 0; i < 2; i++) {
        CAShapeLayer *ripple = [CAShapeLayer layer];
        ripple.bounds = CGRectMake(0, 0, 96, 96);
        ripple.position = CGPointMake(120, 120);
        ripple.fillColor = UIColor.clearColor.CGColor;
        ripple.strokeColor = [_accent colorWithAlphaComponent:0.55 - i * 0.18].CGColor;
        ripple.lineWidth = 2.0;
        ripple.path = [UIBezierPath bezierPathWithOvalInRect:ripple.bounds].CGPath;
        if (_reduceMotion) {
            CGFloat s = 1.0 + i * 0.55;
            ripple.transform = CATransform3DMakeScale(s, s, 1.0);
        } else {
            ripple.opacity = 0.0;
        }
        [stage.layer addSublayer:ripple];
        [ripples addObject:ripple];
    }
    _waveLayers = ripples;

    static const CGFloat sizes[6] = { 46, 30, 26, 32, 24, 28 };
    static const CGFloat staticRadii[6] = { 0.0, 52.0, 48.0, 56.0, 46.0, 50.0 };
    NSMutableArray<UIView *> *drops = [NSMutableArray arrayWithCapacity:6];
    for (NSInteger i = 0; i < 6; i++) {
        CGFloat d = sizes[i];
        UIView *drop = [[UIView alloc] initWithFrame:CGRectMake(0, 0, d, d)];
        CGFloat r = _reduceMotion ? staticRadii[i] : 0.0;
        drop.center = CGPointMake(120 + cos(kSGDropAngles[i]) * r, 120 + sin(kSGDropAngles[i]) * r);
        drop.layer.cornerRadius = d * 0.5;
        drop.backgroundColor = [_accent colorWithAlphaComponent:(i == 0) ? 0.52 : 0.38];
        drop.layer.borderWidth = 1.0;
        drop.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.42].CGColor;

        UIView *glint = [[UIView alloc] initWithFrame:CGRectMake(d * 0.24, d * 0.20, d * 0.22, d * 0.22)];
        glint.layer.cornerRadius = d * 0.11;
        glint.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.65];
        [drop addSubview:glint];

        [stage addSubview:drop];
        [drops addObject:drop];
    }
    _dropletViews = drops;
    [self addSubview:stage];
    _heroView = stage;
}

#pragma mark - Style 0: None (Preview Indicator Only)

- (void)buildNonePreviewStyle {
    UIView *pill = centeredContainer(self, CGSizeMake(228, 46));
    pill.layer.cornerRadius = 23;
    pill.clipsToBounds = YES;
    pill.layer.borderWidth = 0.75;
    pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    if (_reduceTransparency) {
        pill.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.95];
    } else {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        blur.frame = pill.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [pill addSubview:blur];
    }

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(pill.bounds, 16, 0)];
    label.text = SGL(@"settings.launch_animation.preview_none", @"No launch animation");
    label.textColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    [pill addSubview:label];

    [self addSubview:pill];
    _heroView = pill;
}

#pragma mark - Animation Playback

typedef struct {
    CFTimeInterval handoff, rise, fadeStart, duration;
    BOOL looping;
} SGLaunchTiming;

// Only children have offsets. Core Animation starts every outer group at commit,
// even if launch work held the main thread after the animations were installed.
static void play(CALayer *layer, SGLaunchTiming t, NSArray<CAAnimation *> *tracks) {
    for (CAAnimation *track in tracks) {
        track.beginTime += t.handoff;
        track.fillMode = kCAFillModeBoth;
        if (t.looping) {
            track.repeatCount = HUGE_VALF;
            if ([track isKindOfClass:CABasicAnimation.class] &&
                ![((CABasicAnimation *)track).keyPath isEqual:@"transform.rotation.z"]) {
                track.autoreverses = YES;
                track.duration = t.duration;
                track.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            }
        }
    }
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.duration = t.looping ? DBL_MAX : t.handoff + t.duration;
    group.animations = tracks;
    [layer addAnimation:group forKey:@"sg.launch"];
}

static CABasicAnimation *transition(NSString *path, id from, id to, CFTimeInterval start,
                                    CFTimeInterval duration, CAMediaTimingFunctionName curve) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:path];
    animation.fromValue = from;
    animation.toValue = to;
    animation.beginTime = start;
    animation.duration = duration;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:curve];
    return animation;
}

static CAKeyframeAnimation *motion(SGLaunchTiming t, NSString *path, id from, id peak, id end) {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:path];
    animation.duration = t.duration;
    if (t.looping) {
        animation.values = @[from, peak];
        animation.autoreverses = YES;
        animation.timingFunctions = @[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
        return animation;
    }
    animation.values = @[from, peak, peak, end];
    animation.keyTimes = @[@0, @(t.rise / t.duration), @(t.fadeStart / t.duration), @1];
    animation.timingFunctions = @[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],
                                  [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
                                  [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
    return animation;
}

- (void)animateRings:(SGLaunchTiming)t drops:(BOOL)drops {
    [_waveLayers enumerateObjectsUsingBlock:^(CAShapeLayer *ring, NSUInteger idx, BOOL *stop) {
        CFTimeInterval duration = drops ? 0.62 : 0.56;
        CABasicAnimation *scale = transition(@"transform.scale", drops ? @0.42 : @0.35, drops ? @2.55 : @3.1,
                                              0, duration, kCAMediaTimingFunctionLinear);
        CAKeyframeAnimation *opacity = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        opacity.duration = duration;
        opacity.values = @[@0, drops ? @0.65 : @0.80, @0];
        opacity.keyTimes = @[@0, drops ? @0.25 : @0.22, @1];
        CAAnimationGroup *pulse = [CAAnimationGroup animation];
        pulse.animations = @[scale, opacity];
        pulse.beginTime = idx * (drops ? 0.14 : 0.09);
        pulse.duration = duration;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        play(ring, t, @[pulse]);
    }];
}

- (void)stopWaiting {
    [_poll invalidate];
    _poll = nil;
    [_timeout invalidate];
    _timeout = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
}

- (void)backgrounded:(NSNotification *)note {
    [self finishAndCleanup];
}

- (void)dismiss {
    if (!_waiting) {
        [self finishAndCleanup];
        return;
    }
    if (_exiting || self.finished) return;
    _exiting = YES;
    self.userInteractionEnabled = NO;
    [_poll invalidate];
    [_timeout invalidate];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{ [self finishAndCleanup]; }];
    self.layer.opacity = 0;
    [self.layer addAnimation:transition(@"opacity", @1, @0, 0, kExitDuration, kCAMediaTimingFunctionEaseInEaseOut)
                      forKey:@"sg.exit"];
    [CATransaction commit];
}

- (BOOL)flyToArtwork {
    UIWindow *window = self.window;
    if (!window || !sg_artworkTarget || self.finished || _exiting) return NO;
    UIView *artwork = nil;
    CGFloat radius = 0;
    CGRect frame = sg_artworkTarget(window, &radius, &artwork);
    if (CGRectIsNull(frame) || CGRectIsEmpty(frame) || !CGRectContainsRect(window.bounds, frame) ||
        !isfinite(radius) || radius < 0 ||
        (artwork && (artwork.window != window || !SGViewShown(artwork)))) return NO;

    _exiting = YES;
    _waiting = NO;
    [_poll invalidate];
    [_timeout invalidate];
    _hiddenArtwork = artwork;
    artwork.hidden = YES;
    self.backgroundColor = UIColor.clearColor;
    CALayer *hero = _heroView.layer;
    CALayer *card = _heroView.subviews.firstObject.layer;
    CGRect start = hero.presentationLayer ? hero.presentationLayer.frame : _heroView.frame;
    [hero removeAnimationForKey:@"sg.launch"];
    _heroView.frame = start;
    [card addAnimation:transition(@"cornerRadius", @(card.cornerRadius), @(radius), 0, kCoverExit,
                                  kCAMediaTimingFunctionEaseInEaseOut) forKey:@"sg.radius"];
    card.cornerRadius = radius;
    [hero addAnimation:transition(@"shadowOpacity", @(hero.shadowOpacity), @0, 0, kCoverExit,
                                  kCAMediaTimingFunctionEaseInEaseOut) forKey:@"sg.shadow"];
    hero.shadowOpacity = 0;
    [UIView animateWithDuration:kCoverExit animations:^{
        self->_heroView.frame = [self convertRect:frame fromView:window];
        self->_backdropView.alpha = 0;
    } completion:^(BOOL finished) { [self finishAndCleanup]; }];
    return YES;
}

- (void)waitForHome:(NSTimeInterval)limit {
    self.userInteractionEnabled = YES;
    self.backgroundColor = UIColor.blackColor;
    for (UIView *child in self.subviews) child.userInteractionEnabled = NO;
    BOOL seekArtwork = _resolvedStyle == SGLaunchAnimationStyleLastPlayed && sg_artworkTarget;
    [self addTarget:self action:seekArtwork ? @selector(finishAndCleanup) : @selector(dismiss)
       forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    dispatch_block_t finishWait = ^{
        typeof(self) overlay = weakSelf;
        if (!seekArtwork || ![overlay flyToArtwork]) [overlay dismiss];
    };
    _timeout = [NSTimer timerWithTimeInterval:fmin(limit, SGLaunchAnimationWaitLimit) repeats:NO block:^(NSTimer *timer) {
        finishWait();
    }];
    _poll = [NSTimer timerWithTimeInterval:0.12 repeats:YES block:^(NSTimer *timer) {
        typeof(self) overlay = weakSelf;
        if (!overlay) return;
        if (overlay.window.subviews.lastObject != overlay) [overlay.window bringSubviewToFront:overlay];
        BOOL ready = launchDestinationReady(overlay.window, overlay);
        // Don't expose a partially mounted shelf on its first layout turn.
        if (ready && overlay->_readyLastSample) finishWait();
        overlay->_readyLastSample = ready;
    }];
    // Core Animation can retain a finished handoff animation until another layer update.
    _poll.fireDate = [NSDate dateWithTimeIntervalSinceNow:kSGLaunchScreenDissolve + (seekArtwork ? kCoverRise : 0)];
    [NSRunLoop.mainRunLoop addTimer:_timeout forMode:NSRunLoopCommonModes];
    [NSRunLoop.mainRunLoop addTimer:_poll forMode:NSRunLoopCommonModes];
}

- (void)startAnimationWithHandoff:(BOOL)coldLaunch limit:(NSTimeInterval)limit {
    CFTimeInterval delay = coldLaunch ? kSGLaunchScreenDissolve : 0;
    _waiting = coldLaunch && SGLaunchAnimationWaitForHome();
    BOOL seekArtwork = !_reduceMotion && _resolvedStyle == SGLaunchAnimationStyleLastPlayed && sg_artworkTarget;
    if (_waiting || seekArtwork) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(backgrounded:)
            name:UIApplicationDidEnterBackgroundNotification object:nil];
    }
    if (seekArtwork && !coldLaunch && [self flyToArtwork]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_waiting && !(seekArtwork && coldLaunch)) {
        [CATransaction setCompletionBlock:^{ [self finishAndCleanup]; }];
        self.layer.opacity = 0;
    }
    if (_reduceMotion || _resolvedStyle == SGLaunchAnimationStyleNone) {
        CFTimeInterval duration = kSGReduceMotionPreviewDuration;
        SGLaunchTiming calm = {0, duration * 0.35, duration * 0.55, duration};
        CAKeyframeAnimation *fade = motion(calm, @"opacity", @0, @1, @0);
        fade.timingFunctions = @[fade.timingFunctions.firstObject, fade.timingFunctions[1],
                                 [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn]];
        [self.layer addAnimation:fade forKey:@"sg.launch"];
        [CATransaction commit];
        return;
    }

    if (coldLaunch) {
        [self watchLaunch];
        UIView *cover = [[UIView alloc] initWithFrame:self.bounds];
        _handoff = cover;
        cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:cover];
        [cover.layer addAnimation:transition(@"backgroundColor", (id)srgbColor(0x121212, 1).CGColor,
                                            (id)UIColor.blackColor.CGColor, 0, delay, kCAMediaTimingFunctionEaseInEaseOut)
                          forKey:@"sg.handoff"];
        if (_waiting) {
            [cover.layer addAnimation:transition(@"opacity", @1, @0, 0, delay, kCAMediaTimingFunctionEaseIn)
                              forKey:@"sg.reveal"];
        }
    }

    SGLaunchTiming t;
    NSString *scale = @"transform.scale";
    switch (_resolvedStyle) {
        case SGLaunchAnimationStyleGlass:
            t = (SGLaunchTiming){delay, 0.30, 0.33, 0.75, _waiting};
            play(_heroView.layer, t, @[motion(t, scale, @0.84, @1.04, @1.30)]);
            play(_secondaryView.layer, t, @[motion(t, scale, @0.75, @1.18, @1.65),
                transition(@"opacity", @(_secondaryView.alpha), @0.85, 0, t.rise, kCAMediaTimingFunctionEaseOut)]);
            play(_sheenLayer, t, @[transition(@"position.x", @(-50), @190, 0, 0.56, kCAMediaTimingFunctionEaseInEaseOut)]);
            break;
        case SGLaunchAnimationStyleSpotifyDefault:
            t = (SGLaunchTiming){delay, 0.26, 0.30, 0.66, _waiting};
            play(_heroView.layer, t, @[motion(t, scale, @0.86, @1.06, @1.24)]);
            play(_secondaryView.layer, t, @[transition(scale, @1, @1.68, 0, t.rise, kCAMediaTimingFunctionEaseOut),
                transition(@"opacity", @1, @0, 0, t.rise, kCAMediaTimingFunctionEaseOut)]);
            break;
        case SGLaunchAnimationStyleLastPlayed:
            if (seekArtwork && coldLaunch && !_waiting) {
                // Let the bar mount during the existing rise, without waiting for Home.
                [CATransaction setCompletionBlock:^{
                    if (self.finished || [self flyToArtwork]) return;
                    [UIView animateWithDuration:kCoverExit animations:^{
                        self.alpha = 0;
                        self->_heroView.transform = CGAffineTransformMakeScale(1.18, 1.18);
                    } completion:^(BOOL finished) { [self finishAndCleanup]; }];
                }];
                t = (SGLaunchTiming){delay, kCoverRise, kCoverRise, kCoverRise};
                play(_heroView.layer, t, @[transition(scale, @0.90, @1, 0, kCoverRise, kCAMediaTimingFunctionEaseOut)]);
                [CATransaction commit];
                return;
            }
            t = (SGLaunchTiming){delay, 0.32, kCoverRise, kCoverRise + kCoverExit, _waiting};
            play(_heroView.layer, t, @[motion(t, scale, @0.90, @1.02, @1.18)]);
            break;
        case SGLaunchAnimationStyleVinyl: {
            t = (SGLaunchTiming){delay, 0.34, 0.36, 0.82, _waiting};
            CGFloat y = _heroView.center.y;
            NSMutableArray *tracks = [NSMutableArray arrayWithObjects:motion(t, scale, @0.92, @1.02, @1.10),
                transition(@"transform.rotation.z", @0, @(_waiting ? M_PI * 2 : M_PI * 2.5), 0, t.duration,
                           _waiting ? kCAMediaTimingFunctionLinear : kCAMediaTimingFunctionEaseOut), nil];
            if (!_waiting) [tracks addObject:transition(@"position.y", @(y), @(y - 28), t.fadeStart,
                t.duration - t.fadeStart, kCAMediaTimingFunctionEaseInEaseOut)];
            play(_heroView.layer, t, tracks);
            play(_secondaryView.layer, t, @[transition(scale, @1, @1.12, 0, t.rise, kCAMediaTimingFunctionEaseOut)]);
            break;
        }
        case SGLaunchAnimationStyleWaves:
            t = (SGLaunchTiming){delay, 0.34, 0.36, 0.82, _waiting};
            [self animateRings:t drops:NO];
            play(_secondaryView.layer, t, @[motion(t, scale, @1, @1.45, @0.2)]);
            break;
        case SGLaunchAnimationStyleDrops: {
            t = (SGLaunchTiming){delay, 0.42, 0.44, 0.82, _waiting};
            [self animateRings:t drops:YES];
            [_dropletViews enumerateObjectsUsingBlock:^(UIView *drop, NSUInteger idx, BOOL *stop) {
                if (!idx) {
                    play(drop.layer, t, @[motion(t, scale, @1, @0.76, @1.42)]);
                    return;
                }
                NSValue *(^point)(CGFloat) = ^NSValue *(CGFloat distance) {
                    return [NSValue valueWithCGPoint:CGPointMake(drop.center.x + cos(kSGDropAngles[idx]) * distance,
                                                                drop.center.y + sin(kSGDropAngles[idx]) * distance)];
                };
                CGFloat distance = kSGDropDistances[idx];
                play(drop.layer, t, @[motion(t, scale, @1, @1.18, @1.45),
                                      motion(t, @"position", point(0), point(distance), point(distance + 24))]);
            }];
            break;
        }
        default:
            [CATransaction commit];
            return;
    }
    if (_waiting) [self waitForHome:limit];
    else play(self.layer, t, @[transition(@"opacity", @1, @0, t.fadeStart, t.duration - t.fadeStart,
                                    kCAMediaTimingFunctionEaseInEaseOut)]);
    [CATransaction commit];
}

- (void)hideLaunchLogo {
    Class launch = NSClassFromString(@"ContainerUI_RootUIInternalImpl.LaunchViewController");
    for (UIViewController *child in self.window.rootViewController.childViewControllers) {
        if (![child isKindOfClass:launch]) continue;
        for (UIView *view in child.viewIfLoaded.subviews) {
            if ([view isKindOfClass:UIImageView.class] && !view.hidden) view.hidden = YES;
        }
    }
}

- (void)watchLaunch {
    // Spotify can attach the root, child or bitmap on separate turns. Check before
    // Core Animation commits each turn, including while the overlay fades out.
    __weak typeof(self) weakSelf = self;
    _launchObserver = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit,
        true, 0, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
            [weakSelf hideLaunchLogo];
        });
    CFRunLoopAddObserver(CFRunLoopGetMain(), _launchObserver, kCFRunLoopCommonModes);
    [self hideLaunchLogo];
}

- (void)stopWatchingLaunch {
    if (!_launchObserver) return;
    CFRunLoopObserverInvalidate(_launchObserver);
    CFRelease(_launchObserver);
    _launchObserver = NULL;
}

- (void)finishAndCleanup {
    if (self.finished) return;
    self.finished = YES;
    _hiddenArtwork.hidden = NO;
    _hiddenArtwork = nil;
    self.userInteractionEnabled = NO;
    [self stopWaiting];
    [_handoff.layer removeAllAnimations];
    if (_launchObserver) {
        [self stopWatchingLaunch];
        [self hideLaunchLogo];
    }
    [self.layer removeAllAnimations];
    for (CALayer *layer in _waveLayers) [layer removeAllAnimations];
    [_sheenLayer removeAllAnimations];
    [_heroView.layer removeAllAnimations];
    [_backdropView.layer removeAllAnimations];
    if (_resolvedStyle == SGLaunchAnimationStyleLastPlayed) [_heroView.subviews.firstObject.layer removeAllAnimations];
    [_secondaryView.layer removeAllAnimations];
    for (UIView *drop in _dropletViews) [drop.layer removeAllAnimations];
    if (sg_activeOverlay == self) sg_activeOverlay = nil;
    [self removeFromSuperview];
    dispatch_block_t callback = self.onFinish;
    self.onFinish = nil;
    if (callback) callback();
}

@end

#pragma mark - Presentation & Cold-Launch Lifecycle

void SGLaunchAnimationDismissActive(void) {
    SGLaunchAnimationOverlayView *current = sg_activeOverlay;
    [current dismiss];
}

UIView *SGLaunchAnimationPresentOnWindow(UIWindow *window,
                                         SGLaunchAnimationStyle style,
                                         BOOL isPreview,
                                         UIImage *artworkOverride,
                                         dispatch_block_t completion) {
    return SGLaunchAnimationPresentWithWaitLimit(window, style, isPreview, artworkOverride,
                                                  SGLaunchAnimationWaitLimit, completion);
}

UIView *SGLaunchAnimationPresentWithWaitLimit(UIWindow *window, SGLaunchAnimationStyle style,
                                              BOOL isPreview, UIImage *artworkOverride,
                                              NSTimeInterval limit, dispatch_block_t completion) {
    if (!window) {
        if (completion) completion();
        return nil;
    }
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (!isPreview && !SGLaunchAnimationShouldPlayForLaunch(style, reduceMotion)) {
        if (completion) completion();
        return nil;
    }

    [sg_activeOverlay finishAndCleanup];
    SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(style, nil);
    SGLaunchAnimationOverlayView *overlay = [[SGLaunchAnimationOverlayView alloc] initWithFrame:window.bounds
                                                                                          style:resolved
                                                                                artworkOverride:artworkOverride
                                                                                   reduceMotion:reduceMotion];
    overlay.onFinish = completion;
    sg_activeOverlay = overlay;
    [window addSubview:overlay];
    [window bringSubviewToFront:overlay];
    [overlay startAnimationWithHandoff:!isPreview limit:limit];
    return overlay;
}

static BOOL sg_coldLaunchConsumed;
static NSMutableArray<id> *sg_coldLaunchTokens;

static void stopColdLaunchObservers(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (id token in sg_coldLaunchTokens) {
        [center removeObserver:token];
    }
    sg_coldLaunchTokens = nil;
}

BOOL SGLaunchAnimationTriggerColdLaunchIfNeeded(UIWindow *window) {
    if (sg_coldLaunchConsumed) return NO;
    if (!window) return NO;
    Class mainWindow = NSClassFromString(@"ContainerUI_RootUIInternalImpl.MainWindow");
    if (mainWindow && ![window isKindOfClass:mainWindow]) return NO;
    sg_coldLaunchConsumed = YES;
    stopColdLaunchObservers();
    SGLaunchAnimationStyle style = SGLaunchAnimationCurrentStyle();
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, style, NO, nil, nil);
    return overlay != nil;
}

__attribute__((constructor)) static void sg_installLaunchAnimationObserver(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    sg_coldLaunchTokens = [NSMutableArray arrayWithCapacity:3];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification,
                                      UISceneDidActivateNotification,
                                      UIWindowDidBecomeKeyNotification]) {
        id token = [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (sg_coldLaunchConsumed) return;
            void (^attempt)(void) = ^{
                if (sg_coldLaunchConsumed) return;
                UIWindow *target = [note.object isKindOfClass:UIWindow.class] ? (UIWindow *)note.object : SGAppWindow();
                if (!target) target = SGAppWindow();
                if (target && !target.hidden && target.windowLevel == UIWindowLevelNormal) {
                    SGLaunchAnimationTriggerColdLaunchIfNeeded(target);
                }
            };
            if (NSThread.isMainThread) attempt();
            else dispatch_async(dispatch_get_main_queue(), attempt);
        }];
        [sg_coldLaunchTokens addObject:token];
    }
}
