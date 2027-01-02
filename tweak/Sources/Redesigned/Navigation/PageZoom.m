#import "PageZoom.h"
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Library/Library.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/ArtworkManager/SGLibraryArtwork.h"

@interface UIViewController (SGRPageZoomPage)
- (NSURL *)URI;
@end

@interface NSObject (SGRPageZoomLikedSongs)
+ (BOOL)isNewLikedSongsPlaylistWithUrl:(NSURL *)url;
@end

@interface SGRPageZoomSource : NSObject
@property (nonatomic, weak) UIView *artwork;
@property (nonatomic, weak) UIImageView *picture;
@property (nonatomic) BOOL library;
@property (nonatomic, copy) NSString *itemURI;
@property (nonatomic, weak) UIImage *image;
@property (nonatomic, weak) UIView *cell;
@property (nonatomic, strong) id generation;
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic) BOOL album;
- (UIView *)visibleArtwork;
@end

static char reuseKey;
static char sourceKey;
static char proxyKey;
static char activeAnimatorKey;
static char chromeKey;
static NSMapTable<UIView *, UIBarButtonItem *> *barItems;
static SGRPageZoomSource *pending;
static const NSTimeInterval pageZoomDurationSeconds = 0.4;
static const CGFloat pageZoomBackgroundDimmingAlpha = 0.12;
static const CGFloat pageZoomSpringDampingRatio = 0.88;
static const NSTimeInterval pageZoomContentWaitSeconds = 0.6;
static const NSTimeInterval pageZoomContentFadeSeconds = 0.2;
static const NSTimeInterval pageZoomPopCoverFadeSeconds = 0.1;
static const CGFloat pageZoomFinishFraction = 0.5;
static const CGFloat pageZoomFinishVelocityPointsPerSecond = 600;
static const NSTimeInterval pageZoomReadinessIntervalSeconds = 0.05;

@interface SGRPageZoomChrome : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic) CGFloat alpha;
@property (nonatomic) BOOL revealing;
@end
@implementation SGRPageZoomChrome
@end

void SGRPageZoomRecordBarButton(UIView *button, UIBarButtonItem *item) {
    if (!barItems) barItems = [NSMapTable weakToWeakObjectsMapTable];
    [barItems setObject:item forKey:button];
}

CGFloat SGRPageZoomChromeAlpha(UIView *chrome, CGFloat alpha) {
    SGRPageZoomChrome *state = objc_getAssociatedObject(chrome, &chromeKey);
    return state && !state.revealing ? 0 : alpha;
}

// These are destination content, not the navigation bar or PageLoader.LoadingView.
static SGRArtworkField *pageField(UIView *view) {
    if ([view respondsToSelector:@selector(sgr_readyForPageZoom)]) return (SGRArtworkField *)view;
    for (UIView *child in view.subviews) {
        SGRArtworkField *field = pageField(child);
        if (field) return field;
    }
    return nil;
}

static BOOL pageContentLaidOut(UIView *view) {
    if (view.hidden || CGRectIsEmpty(view.bounds)) return NO;
    if ([view isKindOfClass:UICollectionView.class]) {
        UICollectionView *list = (UICollectionView *)view;
        if (list.visibleCells.count) return YES;
    }
    if ([NSStringFromClass(view.class) isEqualToString:@"_TtCO19LegacyUI_ECMCoreKit5Views10HeaderView"]) return YES;
    for (UIView *child in view.subviews) if (pageContentLaidOut(child)) return YES;
    return NO;
}

static CGFloat artworkCornerRadius(UIView *artwork) {
    CGFloat radius = artwork.layer.cornerRadius;
    for (UIView *view = artwork.superview; view; view = view.superview) {
        CGRect rect = [artwork convertRect:artwork.bounds toView:view];
        if (!CGRectEqualToRect(rect, view.bounds)) break;
        if (view.clipsToBounds) radius = MAX(radius, view.layer.cornerRadius);
    }
    return radius;
}

static BOOL artworkVisible(UIView *artwork, BOOL entire) {
    UIWindow *window = artwork.window;
    if (!window) return NO;
    CGRect frame = [artwork convertRect:artwork.bounds toView:window];
    CGRect visible = CGRectIntersection(frame, window.bounds);
    for (UIView *view = artwork; view; view = view.superview) {
        if (view.hidden || view.alpha <= 0) return NO;
        if (view.clipsToBounds) visible = CGRectIntersection(visible, [view convertRect:view.bounds toView:window]);
    }
    return !CGRectIsEmpty(visible) && (!entire || CGRectEqualToRect(frame, visible));
}

static NSString *libraryURI(UIView *cell) {
    return [NSClassFromString(@"SGRLibraryItem") pageZoomURIIn:cell].absoluteString;
}

static BOOL motionAllowed(void) {
    return !UIAccessibilityIsReduceMotionEnabled() && !SGOptimizedModeActive();
}

static UIImageView *pictureIn(UIView *view, BOOL insideHolder);

@implementation SGRPageZoomSource
- (UIView *)visibleArtwork {
    UIView *artwork = self.artwork;
    UIView *cell = self.cell;
    if (self.generation && (!cell || objc_getAssociatedObject(cell, &reuseKey) != self.generation ||
                            ![artwork isDescendantOfView:cell])) return nil;
    if (!artworkVisible(artwork, self.library)) return nil;
    if (self.itemURI && ![self.itemURI isEqual:libraryURI(cell)]) return nil;
    if (self.library) {
        UIImageView *current = pictureIn(artwork, YES);
        if (!self.itemURI && self.image && self.image != current.image) return nil;
        self.picture = current;
    } else if (self.picture.image != self.image) return nil;
    if (!self.library && !self.image) return nil;
    return artwork;
}
@end

@interface SGRPageZoomAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, strong) SGRPageZoomSource *source;
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
@property (nonatomic) BOOL pushing;
@property (nonatomic, strong) CADisplayLink *readinessLink;
@property (nonatomic) CFTimeInterval startedAtSeconds;
@property (nonatomic) CFTimeInterval lastInspectionAtSeconds;
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, strong) UINavigationItem *destinationItem;
@property (nonatomic, strong) UIBarButtonItem *backItem;
@property (nonatomic, strong) NSMutableArray<SGRPageZoomChrome *> *chrome;
@property (nonatomic) BOOL revealing;
@property (nonatomic, strong) UIImageView *snapshot;
@property (nonatomic, copy) dispatch_block_t contentZoom;
@property (nonatomic, strong) UIView *page;
@property (nonatomic) CGFloat pageAlpha;
@property (nonatomic) BOOL springFinished;
@property (nonatomic) BOOL revealFinished;
@property (nonatomic, copy) void (^completion)(void);
- (void)captureChrome:(UIView *)view;
@end

void SGRPageZoomLayoutChrome(UIView *chrome) {
    for (UIResponder *responder = chrome; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UINavigationController.class]) continue;
        SGRPageZoomAnimator *animator = objc_getAssociatedObject(responder, &activeAnimatorKey);
        [animator captureChrome:chrome];
        break;
    }
}

static BOOL ownedBarItems(UIView *view, UINavigationItem *destination, UIBarButtonItem *back, BOOL *found) {
    for (UIBarButtonItem *custom in destination.leftBarButtonItems)
        if (custom.customView == view) *found = YES;
    for (UIBarButtonItem *custom in destination.rightBarButtonItems)
        if (custom.customView == view) *found = YES;
    UIBarButtonItem *item = [barItems objectForKey:view];
    if (item) {
        if (item != back && ![destination.leftBarButtonItems containsObject:item] &&
            ![destination.rightBarButtonItems containsObject:item]) return NO;
        *found = YES;
    }
    for (UIView *child in view.subviews)
        if (!ownedBarItems(child, destination, back, found)) return NO;
    return YES;
}

@implementation SGRPageZoomAnimator
- (void)captureChrome:(UIView *)view {
    if (!view || self.revealing || !self.chrome || objc_getAssociatedObject(view, &chromeKey)) return;
    if (view != self.destinationItem.titleView) {
        NSString *name = NSStringFromClass(view.class);
        if (![name isEqualToString:@"_UINavigationBarPlatterView"] && ![name isEqualToString:@"UIKit.NavigationBarPlatterContainer"]) return;
        BOOL found = NO;
        if (!ownedBarItems(view, self.destinationItem, self.backItem, &found) || !found) return;
    }
    SGRPageZoomChrome *state = [SGRPageZoomChrome new];
    state.view = view;
    state.alpha = view.alpha;
    [self.chrome addObject:state];
    objc_setAssociatedObject(view, &chromeKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.alpha = 0;
}
- (void)captureChromeIn:(UIView *)view {
    [self captureChrome:view];
    for (UIView *child in view.subviews) [self captureChromeIn:child];
}
- (void)restoreChrome {
    UINavigationController *navigation = self.navigation;
    if (navigation && objc_getAssociatedObject(navigation, &activeAnimatorKey) == self)
        objc_setAssociatedObject(navigation, &activeAnimatorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGRPageZoomChrome *state in self.chrome) {
        objc_setAssociatedObject(state.view, &chromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state.view.alpha = state.alpha;
    }
    self.chrome = nil;
}
- (void)layoutArtworkInCarrier:(UIView *)carrier {
    if (!self.pushing) {
        self.snapshot.frame = carrier.bounds;
        return;
    }
    CGFloat widthPoints = CGRectGetWidth(carrier.bounds);
    self.snapshot.frame = CGRectMake(0, 0, widthPoints, widthPoints);
}
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    if (!self.pushing) return pageZoomDurationSeconds;
    return pageZoomContentWaitSeconds + (self.source.album || self.source.library ? pageZoomDurationSeconds : pageZoomContentFadeSeconds);
}
- (void)finishIfReady {
    if (!self.springFinished || !self.revealFinished) return;
    [self.readinessLink invalidate];
    self.readinessLink = nil;
    [self restoreChrome];
    void (^completion)(void) = self.completion;
    self.completion = nil;
    completion();
    self.page = nil;
    self.snapshot = nil;
}
- (void)checkContent:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    BOOL waiting = now - self.startedAtSeconds < pageZoomContentWaitSeconds;
    if (waiting && now - self.lastInspectionAtSeconds < pageZoomReadinessIntervalSeconds) return;
    self.lastInspectionAtSeconds = now;
    SGRArtworkField *field = self.source.album || self.source.library ? pageField(self.page) : nil;
    if (self.contentZoom) [self captureChromeIn:self.navigation.navigationBar];
    if (waiting && !((self.source.album || field) ? field.sgr_readyForPageZoom : pageContentLaidOut(self.page))) return;
    [self.readinessLink invalidate];
    self.readinessLink = nil;
    [field sgr_revealImmediately];
    self.revealing = YES;
    for (SGRPageZoomChrome *state in self.chrome) state.revealing = YES;
    if (self.contentZoom) {
        self.contentZoom();
        self.contentZoom = nil;
    }
    [UIView animateWithDuration:pageZoomContentFadeSeconds animations:^{
        self.page.alpha = self.pageAlpha;
        self.snapshot.alpha = 0;
        for (SGRPageZoomChrome *state in self.chrome) state.view.alpha = state.alpha;
    } completion:^(BOOL finished) {
        self.revealFinished = YES;
        [self finishIfReady];
    }];
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    self.startedAtSeconds = CACurrentMediaTime();
    UIView *container = context.containerView;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *fromView = [context viewForKey:UITransitionContextFromViewKey];
    UIView *toView = [context viewForKey:UITransitionContextToViewKey];
    toView.frame = [context finalFrameForViewController:to];
    if (self.pushing) [container addSubview:toView];
    else [container insertSubview:toView belowSubview:fromView];
    [toView layoutIfNeeded];

    UIView *page = self.pushing ? toView : fromView;
    CGRect pageFrame = page.frame;
    UIView *artwork = self.source.visibleArtwork;
    CGRect sourceFrame = [artwork convertRect:artwork.bounds toView:container];
    BOOL zoom = artwork && !CGRectIsEmpty(sourceFrame) && motionAllowed();
    BOOL zoomingBack = !self.pushing && zoom;
    BOOL zoomingContent = self.pushing && (self.source.album || self.source.library) && zoom;
    CGAffineTransform pageTransform = page.transform;
    // Encore's CATransformLayer root cannot be masked/flattened by UIKit's zoom portal.
    // Move the actual page into a CALayer-backed carrier; never replace its controller or root.
    UIView *carrier = [[UIView alloc] initWithFrame:pageFrame];
    carrier.clipsToBounds = YES;
    carrier.layer.cornerCurve = kCACornerCurveContinuous;
    [container addSubview:carrier];
    [carrier addSubview:page];
    page.frame = carrier.bounds;
    UIViewAutoresizing pageAutoresizing = page.autoresizingMask;
    if (self.pushing || zoom) page.autoresizingMask = UIViewAutoresizingNone;
    UIView *shade = [[UIView alloc] initWithFrame:container.bounds];
    shade.backgroundColor = UIColor.blackColor;
    shade.userInteractionEnabled = NO;
    shade.accessibilityElementsHidden = YES;
    [container insertSubview:shade belowSubview:carrier];
    shade.alpha = self.pushing ? 0 : pageZoomBackgroundDimmingAlpha;

    if (zoom) {
        self.pageAlpha = page.alpha;
        UIImage *image = self.source.picture.image;
        if (self.source.library && (!image || !CGRectEqualToRect([self.source.picture convertRect:self.source.picture.bounds toView:artwork], artwork.bounds))) {
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:artwork.bounds];
            image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [artwork.layer renderInContext:context.CGContext];
            }];
        }
        self.snapshot = [[UIImageView alloc] initWithImage:image];
        self.snapshot.contentMode = UIViewContentModeScaleAspectFill;
        self.snapshot.clipsToBounds = YES;
        self.snapshot.layer.cornerCurve = carrier.layer.cornerCurve;
        self.snapshot.accessibilityElementsHidden = YES;
        [carrier addSubview:self.snapshot];
    }
    self.revealFinished = YES;
    if (self.pushing) {
        carrier.alpha = zoom ? 1 : 0;
        if (zoom) {
            carrier.backgroundColor = UIColor.blackColor;
            self.page = page;
            if (!zoomingContent) page.alpha = 0;
            UINavigationController *navigation = to.navigationController ?: self.source.navigation;
            if (navigation) {
                self.navigation = navigation;
                self.destinationItem = to.navigationItem;
                self.backItem = [context viewControllerForKey:UITransitionContextFromViewControllerKey].navigationItem.backBarButtonItem;
                self.chrome = [NSMutableArray array];
                objc_setAssociatedObject(navigation, &activeAnimatorKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [self captureChromeIn:navigation.navigationBar];
            }
            self.revealFinished = NO;
            // Animate bounds so the full-resolution image keeps its square aspect while growing.
            carrier.frame = sourceFrame;
            carrier.layer.cornerRadius = artworkCornerRadius(artwork);
        }
        self.snapshot.layer.cornerRadius = carrier.layer.cornerRadius;
    } else if (zoom) {
        self.snapshot.alpha = 0;
    }
    if (zoomingContent) self.snapshot.frame = carrier.bounds;
    else [self layoutArtworkInCarrier:carrier];
    UIImageView *snapshot = self.snapshot;
    CGFloat pageAlpha = self.pageAlpha;
    self.completion = ^{
        BOOL completed = !context.transitionWasCancelled;
        if (zoomingBack || zoomingContent) page.transform = pageTransform;
        if (snapshot) page.alpha = pageAlpha;
        page.frame = pageFrame;
        page.autoresizingMask = pageAutoresizing;
        [container insertSubview:page aboveSubview:carrier];
        [carrier removeFromSuperview];
        [shade removeFromSuperview];
        if (!completed) [toView removeFromSuperview];
        [context completeTransition:completed];
        // A header read while its page was scaled was not yet behind the status bar.
        if (SGRThemeHeaderCoverageChanged) SGRThemeHeaderCoverageChanged(completed ? toView : fromView);
    };
    if (zoomingBack && !self.interaction) {
        [UIView animateWithDuration:pageZoomPopCoverFadeSeconds animations:^{
            snapshot.alpha = 1;
        } completion:^(BOOL finished) {
            if (finished && self.completion && !context.transitionWasCancelled) page.alpha = 0;
        }];
    }
    void (^fitToSource)(void) = ^{
        CGFloat scale = MAX(CGRectGetWidth(sourceFrame) / CGRectGetWidth(pageFrame),
                            CGRectGetHeight(sourceFrame) / CGRectGetHeight(pageFrame));
        page.transform = CGAffineTransformMakeScale(scale, scale);
        page.center = CGPointMake(CGRectGetMidX(carrier.bounds), CGRectGetHeight(pageFrame) * scale / 2);
    };
    dispatch_block_t animate = ^{
        if (self.pushing) {
            carrier.frame = pageFrame;
            carrier.layer.cornerRadius = 0;
            self.snapshot.layer.cornerRadius = 0;
            if (zoomingContent) {
                page.transform = pageTransform;
                page.frame = carrier.bounds;
            }
        } else if (zoom) {
            carrier.frame = sourceFrame;
            carrier.layer.cornerRadius = artworkCornerRadius(artwork);
            fitToSource();
            if (self.interaction) snapshot.alpha = 1;
        }
        [self layoutArtworkInCarrier:carrier];
        carrier.alpha = self.pushing || zoom ? 1 : 0;
        shade.alpha = self.pushing ? pageZoomBackgroundDimmingAlpha : 0;
    };
    void (^finish)(BOOL) = ^(BOOL finished) {
        self.springFinished = YES;
        [self finishIfReady];
    };
    if (self.interaction) {
        [UIView animateWithDuration:pageZoomDurationSeconds delay:0 options:UIViewAnimationOptionCurveLinear
                         animations:animate completion:finish];
        return;
    }
    dispatch_block_t spring = ^{
        if (zoomingContent) fitToSource();
        [UIView animateWithDuration:pageZoomDurationSeconds delay:0
            usingSpringWithDamping:pageZoomSpringDampingRatio initialSpringVelocity:0
            options:UIViewAnimationOptionCurveEaseInOut animations:animate completion:finish];
    };
    // The field's veil must lift before the live page grows with its artwork.
    if (zoomingContent) self.contentZoom = spring;
    else spring();
    if (!self.revealFinished) {
        self.readinessLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(checkContent:)];
        [self.readinessLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [self checkContent:nil];
    }
}
@end

static BOOL matchesRoute(SGRPageZoomSource *source, UINavigationController *navigation, UIViewController *origin) {
    return source && source.navigation == navigation && source.page == origin && motionAllowed() && SGFlag(SGRKeyPageZoom, NO);
}

// UIKit's own edge handler initiates and settles its slide. Give it priority
// everywhere except a matched route, where one driver owns both page and bar.
@interface SGRPageZoomEdge : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
@end

@implementation SGRPageZoomEdge
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    UINavigationController *nav = self.navigation;
    NSArray<UIViewController *> *stack = nav.viewControllers;
    return nav.delegate == objc_getAssociatedObject(nav, &proxyKey) && !nav.transitionCoordinator &&
        stack.count > 1 && matchesRoute(objc_getAssociatedObject(stack.lastObject, &sourceKey), nav, stack[stack.count - 2]);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return [self gestureRecognizerShouldBegin:gesture];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (@available(iOS 26.0, *)) {
        if (other == self.navigation.interactiveContentPopGestureRecognizer) return YES;
    }
    return other == self.navigation.interactivePopGestureRecognizer;
}
- (void)swipe:(UIScreenEdgePanGestureRecognizer *)gesture {
    UINavigationController *nav = self.navigation;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.interaction = [UIPercentDrivenInteractiveTransition new];
        self.interaction.completionCurve = UIViewAnimationCurveEaseOut;
        if (![nav popViewControllerAnimated:YES]) self.interaction = nil;
        return;
    }
    CGFloat progress = [gesture translationInView:nav.view].x / CGRectGetWidth(nav.view.bounds);
    if (gesture.state == UIGestureRecognizerStateChanged) {
        [self.interaction updateInteractiveTransition:MIN(1, MAX(0, progress))];
        return;
    }
    if (gesture.state == UIGestureRecognizerStateEnded &&
        (progress >= pageZoomFinishFraction || [gesture velocityInView:nav.view].x >= pageZoomFinishVelocityPointsPerSecond))
        [self.interaction finishInteractiveTransition];
    else
        [self.interaction cancelInteractiveTransition];
    self.interaction = nil;
}
@end

@interface SGRPageZoomDelegateProxy : NSProxy <UINavigationControllerDelegate>
@property (nonatomic, weak) id<UINavigationControllerDelegate> original;
@property (nonatomic, strong) SGRPageZoomEdge *edge;
@end

@implementation SGRPageZoomDelegateProxy
- (BOOL)respondsToSelector:(SEL)selector {
    return selector == @selector(navigationController:animationControllerForOperation:fromViewController:toViewController:) ||
           selector == @selector(navigationController:interactionControllerForAnimationController:) ||
           [self.original respondsToSelector:selector];
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [(NSObject *)self.original methodSignatureForSelector:selector];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [invocation invokeWithTarget:self.original];
}
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)navigation
        interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)animator {
    if ([animator isKindOfClass:SGRPageZoomAnimator.class]) return ((SGRPageZoomAnimator *)animator).interaction;
    if ([self.original respondsToSelector:_cmd])
        return [self.original navigationController:navigation interactionControllerForAnimationController:animator];
    return nil;
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)navigation
        animationControllerForOperation:(UINavigationControllerOperation)operation
        fromViewController:(UIViewController *)from toViewController:(UIViewController *)to {
    SGRPageZoomSource *source = objc_getAssociatedObject(operation == UINavigationControllerOperationPush ? to : from, &sourceKey);
    BOOL push = operation == UINavigationControllerOperationPush;
    if ((push || operation == UINavigationControllerOperationPop) && matchesRoute(source, navigation, push ? from : to)) {
        if (!push && !self.edge.interaction) {
            if (navigation.transitionCoordinator.isInteractive) return nil;
            if (@available(iOS 26.0, *)) {
                UIGestureRecognizerState edge = navigation.interactivePopGestureRecognizer.state;
                UIGestureRecognizerState content = navigation.interactiveContentPopGestureRecognizer.state;
                if (edge == UIGestureRecognizerStateBegan || edge == UIGestureRecognizerStateChanged ||
                    content == UIGestureRecognizerStateBegan || content == UIGestureRecognizerStateChanged) return nil;
            }
        }
        SGRPageZoomAnimator *animator = [SGRPageZoomAnimator new];
        animator.source = source;
        animator.pushing = push;
        if (!push) animator.interaction = self.edge.interaction;
        return animator;
    }
    if ([self.original respondsToSelector:_cmd])
        return [self.original navigationController:navigation animationControllerForOperation:operation fromViewController:from toViewController:to];
    return nil;
}
@end

id<UINavigationControllerDelegate> SGRPageZoomDelegate(UINavigationController *navigation, id<UINavigationControllerDelegate> delegate) {
    // Temporary delegates can wrap the proxy. UIKit must see each identity change to refresh its delegate flags.
    return delegate;
}

static BOOL libraryHolder(UIView *view) {
    return [view.accessibilityIdentifier isEqual:@"Artwork.Row.Library"] || gridArtwork(view);
}

// Top Picks renders its own cover outside the transparent native holder.
static UIImageView *pictureIn(UIView *view, BOOL insideHolder) {
    if (view.hidden || view.alpha <= 0) return nil;
    UIImageView *large = SGRHomeLargeCardCover(view);
    if (large.image && [large isDescendantOfView:view] && artworkVisible(large, NO)) return large;
    insideHolder |= [view.accessibilityIdentifier isEqual:@"Encore.ImageView"];
    if (insideHolder && [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image &&
        artworkVisible(view, NO)) return (UIImageView *)view;
    NSArray *children = view.subviews;
    for (UIView *child in (insideHolder ? (id)children.reverseObjectEnumerator : children)) {
        UIImageView *image = pictureIn(child, insideHolder);
        if (image) return image;
    }
    return nil;
}

static SGRPageZoomSource *sourceFor(UIView *sender) {
    UIView *control = nil, *cell = nil;
    for (UIView *view = sender; view; view = view.superview) {
        if (!control && [view isKindOfClass:UIControl.class]) control = view;
        if ([view isKindOfClass:UICollectionViewCell.class] || [view isKindOfClass:UITableViewCell.class]) {
            cell = view;
            break;
        }
    }
    if (!cell && !control) return nil;
    // A pin's visible replacement is a sibling of contentView, outside the original button.
    UIView *holder = SGFirstView(cell ?: control, ^BOOL(UIView *view) {
        return libraryHolder(view) && artworkVisible(view, NO);
    });
    UIImageView *image = pictureIn(holder ?: control ?: cell, holder != nil);
    if (!holder && !image) return nil;
    SGRPageZoomSource *source = [SGRPageZoomSource new];
    source.library = holder != nil;
    source.artwork = holder ?: image;
    source.picture = image;
    source.image = image.image;
    if (cell) {
        source.cell = cell;
        if (!objc_getAssociatedObject(cell, &reuseKey)) SGRPageZoomReuse(cell);
        source.generation = objc_getAssociatedObject(cell, &reuseKey);
        if (holder) source.itemURI = libraryURI(cell);
    }
    for (UIResponder *responder = sender; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class]) continue;
        UINavigationController *nav = ((UIViewController *)responder).navigationController;
        if (!nav) continue;
        source.navigation = nav;
        source.page = nav.topViewController;
        break;
    }
    return source.navigation ? source : nil;
}

void SGRPageZoomCapture(UIView *sender) {
    pending = sender.window && SGFlag(SGRKeyPageZoom, NO) && motionAllowed() ? sourceFor(sender) : nil;
}

void SGRPageZoomReuse(UIView *cell) {
    objc_setAssociatedObject(cell, &reuseKey, [NSObject new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSString *playlistIdentity(NSString *uri) {
    NSString *value = [uri componentsSeparatedByString:@"?"].firstObject;
    if (!value.length) return nil;
    NSString *liked = @"spotify:collection:tracks";
    if (SGRLibraryIsLikedSongsURI(value)) return liked;
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@":"];
    if (parts.count == 5 && [value hasPrefix:@"spotify:user:"] && parts[2].length &&
        [parts[3] isEqual:@"playlist"] && parts.lastObject.length)
        value = [@"spotify:playlist:" stringByAppendingString:parts.lastObject];
    else if (parts.count != 3 || ![value hasPrefix:@"spotify:playlist:"] || !parts.lastObject.length) return nil;
    Class validator = NSClassFromString(@"SPTLikedSongsPlaylistValidator");
    return [validator respondsToSelector:@selector(isNewLikedSongsPlaylistWithUrl:)] &&
        [validator isNewLikedSongsPlaylistWithUrl:[NSURL URLWithString:value]] ? liked : value;
}

// Selection and context-menu commits can push without a touch or a UIControl sender.
static SGRPageZoomSource *librarySelection(UIView *page, NSString *identity) {
    UIScrollView *list = SGRLibraryListIn(page);
    if (![list isKindOfClass:UICollectionView.class]) return nil;
    for (UICollectionViewCell *cell in ((UICollectionView *)list).visibleCells) {
        if (![identity isEqual:playlistIdentity(libraryURI(cell))]) continue;
        SGRPageZoomSource *source = sourceFor(cell);
        if (source.library) return source;
    }
    return nil;
}

void SGRPageZoomPrepare(UINavigationController *navigation, UIViewController *page, BOOL animated) {
    SGRPageZoomSource *source = pending;
    pending = nil;
    SGRPageZoomDelegateProxy *proxy = objc_getAssociatedObject(navigation, &proxyKey);
    objc_setAssociatedObject(page, &sourceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (proxy && navigation.delegate != (id)proxy) return;
    if (!SGFlag(SGRKeyPageZoom, NO) || !animated || !motionAllowed() || ![page respondsToSelector:@selector(URI)]) return;
    // IdentifiedPageHostingViewController has its URI before the push; spt_pageURI is still nil then.
    NSURL *uri = [page URI];
    if (![uri isKindOfClass:NSURL.class]) return;
    NSString *value = uri.absoluteString;
    BOOL album = [value hasPrefix:@"spotify:album:"];
    if (!album) {
        NSString *identity = playlistIdentity(value);
        if (!identity) return;
        if (!source || (source.itemURI && ![identity isEqual:playlistIdentity(source.itemURI)]))
            source = librarySelection(navigation.topViewController.viewIfLoaded, identity);
        if (!source.library && ![value hasPrefix:@"spotify:playlist:"]) return;
    }
    if (!source || source.navigation != navigation || source.page != navigation.topViewController ||
        !source.visibleArtwork) return;
    source.album = album;
    if (@available(iOS 26.0, *)) {
        objc_setAssociatedObject(page, &sourceKey, source, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!proxy) {
            proxy = [SGRPageZoomDelegateProxy alloc];
            proxy.original = navigation.delegate;
            proxy.edge = [SGRPageZoomEdge new];
            proxy.edge.navigation = navigation;
            UIScreenEdgePanGestureRecognizer *edge = [[UIScreenEdgePanGestureRecognizer alloc]
                initWithTarget:proxy.edge action:@selector(swipe:)];
            edge.edges = UIRectEdgeLeft;
            edge.delegate = proxy.edge;
            [navigation.view addGestureRecognizer:edge];
            objc_setAssociatedObject(navigation, &proxyKey, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            navigation.delegate = (id)proxy;
        }
    }
}
