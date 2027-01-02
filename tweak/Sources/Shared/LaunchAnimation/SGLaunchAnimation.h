#pragma once
#import <UIKit/UIKit.h>

#define SGKeyLaunchAnimationStyle @"spotifyglass.launch.animationStyle"
#define SGKeyLaunchAnimationWaitForHome @"spotifyglass.launch.waitForHome"
static const NSTimeInterval SGLaunchAnimationWaitLimit = 8;

typedef NS_ENUM(NSInteger, SGLaunchAnimationStyle) {
    SGLaunchAnimationStyleNone = 0,
    SGLaunchAnimationStyleGlass = 1,
    SGLaunchAnimationStyleSpotifyDefault = 2,
    SGLaunchAnimationStyleLastPlayed = 3,
    SGLaunchAnimationStyleVinyl = 4,
    SGLaunchAnimationStyleWaves = 5,
    SGLaunchAnimationStyleDrops = 6,
    SGLaunchAnimationStyleShuffle = 7,
};

static const NSInteger SGLaunchAnimationStyleCount = 8;

// Preference helpers (default is None so cold launch adds zero overhead until opted in).
SGLaunchAnimationStyle SGLaunchAnimationSanitizeStyle(NSInteger rawValue);
SGLaunchAnimationStyle SGLaunchAnimationCurrentStyle(void);
void SGSetLaunchAnimationStyle(SGLaunchAnimationStyle style);
BOOL SGLaunchAnimationWaitForHome(void);
void SGSetLaunchAnimationWaitForHome(BOOL enabled);

// Resolves Shuffle into one of the 6 animated styles (never Shuffle or None).
// Pass nil for `randomIndex` to use arc4random_uniform.
SGLaunchAnimationStyle SGLaunchAnimationResolveStyle(SGLaunchAnimationStyle style,
                                                     uint32_t (^randomIndex)(uint32_t upperBound));

// Display metadata in picker presentation order.
NSArray<NSNumber *> *SGLaunchAnimationAllStyles(void);
NSString *SGLaunchAnimationStyleName(SGLaunchAnimationStyle style);
NSString *SGLaunchAnimationStyleDetail(SGLaunchAnimationStyle style);
NSString *SGLaunchAnimationStyleSymbol(SGLaunchAnimationStyle style);

// Policy & presentation.
BOOL SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyle style, BOOL reduceMotion);
BOOL SGLaunchAnimationTriggerColdLaunchIfNeeded(UIWindow *window);

// Main thread. Return CGRectNull when unavailable; frame and radius are in window points.
typedef CGRect (^SGLaunchArtworkTargetProvider)(UIWindow *window, CGFloat *radius, UIView **artwork);
void SGLaunchSetArtworkTargetProvider(SGLaunchArtworkTargetProvider provider);

// Presents an overlay on `window` and returns it, or nil if skipped (e.g. None or Reduce Motion on launch).
// `artworkOverride` is optional; when nil, Last played and Vinyl read the cached thumbnail.
UIView *SGLaunchAnimationPresentOnWindow(UIWindow *window,
                                         SGLaunchAnimationStyle style,
                                         BOOL isPreview,
                                         UIImage *artworkOverride,
                                         dispatch_block_t completion);
UIView *SGLaunchAnimationPresentWithWaitLimit(UIWindow *window, SGLaunchAnimationStyle style,
                                              BOOL isPreview, UIImage *artworkOverride,
                                              NSTimeInterval limit, dispatch_block_t completion);
void SGLaunchAnimationDismissActive(void);

// Last-played artwork thumbnail cache (Caches/RetrineLaunchArtwork.jpg, max 256x256 px).
NSURL *SGLaunchArtworkCacheURL(void);
void SGLaunchArtworkPrepareForStyle(SGLaunchAnimationStyle style);
UIImage *SGLaunchArtworkMemoryImage(void);
// Synchronous disk validation for explicit callers, never for presentation.
UIImage *SGLaunchArtworkLoadCachedImage(void);
void SGLaunchArtworkPersistImage(UIImage *image, NSString *identity, dispatch_block_t completion);
void SGLaunchArtworkClearCache(void);
