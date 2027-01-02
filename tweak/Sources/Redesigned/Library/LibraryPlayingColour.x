#import "Core/SGCore.h"
#import "Core/SGAccentWash.h"
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Home/SGRPageAmbient.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundView.h"
#import "Library.h"

@interface SGRLibraryWash : UIView
@end
@implementation SGRLibraryWash
+ (Class)layerClass { return CAGradientLayer.class; }
@end

static char washKey;
static char pageTintKey;
static char pageObserversKey;

static BOOL pageTintShouldYield(UIView *page) {
    if (!page) return YES;
    if (SGBackgroundForRoot(page) != nil) return YES;
    if ([NSUserDefaults.standardUserDefaults boolForKey:SGRKeyPageAmbient]) return YES;
    return NO;
}

static UIColor *tintToneForColor(UIColor *color, BOOL isLight) {
    CGFloat hue = 0, sat = 0, bri = 0, alpha = 0;
    if (![color getHue:&hue saturation:&sat brightness:&bri alpha:&alpha]) return color;
    if (isLight) {
        CGFloat softSat = MIN(sat, 0.55);
        CGFloat softBri = MAX(bri, 0.55);
        return [UIColor colorWithHue:hue saturation:softSat brightness:softBri alpha:1.0];
    }
    CGFloat darkSat = MIN(sat, 0.72);
    CGFloat darkBri = MIN(MAX(bri, 0.28), 0.78);
    return [UIColor colorWithHue:hue saturation:darkSat brightness:darkBri alpha:1.0];
}

static void removePageTint(UIView *page) {
    SGRLibraryWash *tint = objc_getAssociatedObject(page, &pageTintKey);
    if (!tint) return;
    UIScrollView *list = SGRLibraryListIn(page);
    if ([list isKindOfClass:UICollectionView.class] && ((UICollectionView *)list).backgroundView == tint) {
        ((UICollectionView *)list).backgroundView = nil;
    }
    [tint removeFromSuperview];
    objc_setAssociatedObject(page, &pageTintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRLibraryRefreshPageTint(UIView *page) {
    if (!page || !page.window) return;
    // Strictly mutually exclusive with paintHeaderWash: full-page tint runs only in Category Card mode.
    if (!SGRLibraryCategoryCardActive() || !SGRLibraryPlayingColourEffective() || pageTintShouldYield(page)) {
        removePageTint(page);
        return;
    }
    UIColor *color = [SGRPalette playingColour];
    if (!color) {
        removePageTint(page);
        return;
    }
    SGRLibraryWash *tint = objc_getAssociatedObject(page, &pageTintKey);
    if (!tint) {
        tint = [[SGRLibraryWash alloc] initWithFrame:page.bounds];
        tint.accessibilityIdentifier = @"SGR.Library.PlayingTint";
        tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        tint.userInteractionEnabled = NO;
        tint.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(page, &pageTintKey, tint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIScrollView *list = SGRLibraryListIn(page);
    UICollectionView *collection = [list isKindOfClass:UICollectionView.class] ? (UICollectionView *)list : nil;
    if (collection) {
        UIView *bg = collection.backgroundView;
        if (!bg || bg == tint) {
            if (tint.superview && bg != tint) [tint removeFromSuperview];
            if (bg != tint) collection.backgroundView = tint;
        } else {
            // Host inside an existing collection background (e.g. SGPageWash) so tint stays above opaque list canvas.
            if (tint.superview != bg) {
                tint.frame = bg.bounds;
                [bg addSubview:tint];
            } else if (!CGRectEqualToRect(tint.frame, bg.bounds)) {
                tint.frame = bg.bounds;
            }
        }
    } else if (tint.superview != page) {
        tint.frame = page.bounds;
        [page insertSubview:tint atIndex:0];
    } else if (page.subviews.firstObject != tint) {
        [page sendSubviewToBack:tint];
    }

    SGRThemePalette *palette = SGRThemeEnabled() ? SGRThemeForPage(@"library") : nil;
    BOOL isLight = palette && palette.style == UIUserInterfaceStyleLight;
    CGFloat topAlpha = SGRLibraryDynamicTintAlpha(isLight, SGRIncreaseContrast());
    UIColor *tone = tintToneForColor(color, isLight);
    NSArray *colors = @[
        (id)[tone colorWithAlphaComponent:topAlpha].CGColor,
        (id)[tone colorWithAlphaComponent:topAlpha * 0.45].CGColor,
        (id)[tone colorWithAlphaComponent:0.0].CGColor,
    ];

    CAGradientLayer *layer = (CAGradientLayer *)tint.layer;
    layer.locations = @[@0.0, @0.48, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    if (![layer.colors isEqualToArray:colors]) {
        if (layer.colors) {
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
            fade.fromValue = layer.colors;
            fade.toValue = colors;
            fade.duration = SGRCrossfade;
            [layer addAnimation:fade forKey:@"colors"];
        }
        layer.colors = colors;
    }
}

static void paintHeaderWash(UIView *header) {
    // Strictly mutually exclusive with SGRLibraryRefreshPageTint: header wash runs only outside Category Card mode.
    if (SGRLibraryCategoryCardActive() || !SGRLibraryPlayingColourEffective() ||
        pageTintShouldYield(SGRLibraryPageAbove(header))) {
        SGRLibraryWash *wash = objc_getAssociatedObject(header, &washKey);
        [wash removeFromSuperview];
        objc_setAssociatedObject(header, &washKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIColor *color = [SGRPalette playingColour];
    SGRLibraryWash *wash = objc_getAssociatedObject(header, &washKey);
    if (!color) {
        [wash removeFromSuperview];
        objc_setAssociatedObject(header, &washKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!wash) {
        wash = [[SGRLibraryWash alloc] initWithFrame:header.bounds];
        wash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        wash.userInteractionEnabled = NO;
        wash.accessibilityElementsHidden = YES;
        [header insertSubview:wash atIndex:0];
        objc_setAssociatedObject(header, &washKey, wash, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CAGradientLayer *layer = (CAGradientLayer *)wash.layer;
    if (layer.colors) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
        fade.fromValue = layer.colors;
        fade.duration = SGRCrossfade;
        [layer addAnimation:fade forKey:@"colors"];
    }
    layer.colors = @[(id)color.CGColor, (id)[color colorWithAlphaComponent:0].CGColor];
}

static NSArray<NSNotificationName> *pageTintNotifications(void) {
    return @[
        SGRPlayingColourDidChangeNotification,
        SGAccentWashDidChangeNotification,
        SGPageThemeDidChange,
        SGBackgroundHostDidChange,
        SGRPageAmbientChanged,
        SGRLibraryLayoutDidChangeNotification,
        UIAccessibilityDarkerSystemColorsStatusDidChangeNotification,
    ];
}

%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
// Leave didMoveToWindow inherited so App Background's UIView hook runs undisturbed.
- (void)willMoveToWindow:(UIWindow *)window {
    %orig;
    UIView *page = (UIView *)self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in pageTintNotifications()) [center removeObserver:page name:name object:nil];
    objc_setAssociatedObject(page, &pageObserversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!window) {
        removePageTint(page);
        return;
    }
    for (NSNotificationName name in pageTintNotifications()) {
        [center addObserver:page selector:@selector(sgr_pageTintChanged:) name:name object:nil];
    }
    objc_setAssociatedObject(page, &pageObserversKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *live = weakPage;
        if (live.window) SGRLibraryRefreshPageTint(live);
    });
}
- (void)layoutSubviews {
    %orig;
    SGRLibraryRefreshPageTint((UIView *)self);
}
%new
- (void)sgr_pageTintChanged:(NSNotification *)note {
    UIView *page = (UIView *)self;
    if (NSThread.isMainThread) SGRLibraryRefreshPageTint(page);
    else dispatch_async(dispatch_get_main_queue(), ^{ SGRLibraryRefreshPageTint(page); });
}
%end

%hook _TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView
- (void)didMoveToWindow {
    %orig;
    UIView *header = (UIView *)self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in pageTintNotifications()) [center removeObserver:header name:name object:nil];
    if (!header.window) return;
    for (NSNotificationName name in pageTintNotifications()) {
        [center addObserver:header selector:@selector(sgr_playingColourChanged:) name:name object:nil];
    }
    paintHeaderWash(header);
}
%new
- (void)sgr_playingColourChanged:(NSNotification *)note {
    UIView *header = (UIView *)self;
    if (NSThread.isMainThread) paintHeaderWash(header);
    else dispatch_async(dispatch_get_main_queue(), ^{ paintHeaderWash(header); });
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
}
