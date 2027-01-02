#import <UIKit/UIKit.h>
#import "../reduce-motion-fixture.h"
#import <objc/runtime.h>
#import "Redesigned/Navigation/PageZoom.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Library/Library.h"
#import "Core/SGPowerMode.h"
#import "../harness-fail.h"

BOOL SGRedesignedUI(void) { return YES; }
// The page is at its own size again when its header is asked for the status bar.
static __weak UIView *coveredPage;
static void coverageChanged(UIView *page) {
    HARNESS_CHECK(CGAffineTransformIsIdentity(page.transform));
    coveredPage = page;
}
void (*SGRThemeHeaderCoverageChanged)(UIView *) = coverageChanged;
static BOOL optimize, disableZoom;
static void checkMotionBypass(dispatch_block_t check) {
    harnessMotion = reduceMotion;
    check();
    harnessMotion = allowMotion;
    Method power = class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo), @selector(isLowPowerModeEnabled));
    IMP low = imp_implementationWithBlock(^BOOL(id unused) { return YES; });
    IMP original = method_setImplementation(power, low);
    optimize = YES;
    check();
    optimize = NO;
    method_setImplementation(power, original);
    imp_removeBlock(low);
    disableZoom = YES;
    check();
    disableZoom = NO;
}
BOOL SGEnabled(NSString *key) {
    return [key isEqual:SGKeyOptimizeLowPower] ? optimize : SGFlag(key, YES);
}

@interface SGRLibraryItem : NSObject @end
@implementation SGRLibraryItem
+ (NSURL *)pageZoomURIIn:(UIView *)cell {
    return cell.accessibilityValue ? [NSURL URLWithString:cell.accessibilityValue] : nil;
}
@end

UIScrollView *SGRLibraryListIn(UIView *page) {
    for (UIView *view in page.subviews)
        if ([view.accessibilityIdentifier isEqual:SGRLibraryListIdentifier]) return (UIScrollView *)view;
    return nil;
}
static char largeCoverKey;
UIImageView *SGRHomeLargeCardCover(UIView *card) {
    return objc_getAssociatedObject(card, &largeCoverKey);
}
BOOL SGFlag(NSString *key, BOOL fallback) {
    if (disableZoom && [key isEqual:SGRKeyPageZoom]) return NO;
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
void SGRequireClasses(NSArray *names) {
    for (NSString *name in names) HARNESS_CHECK(NSClassFromString(name));
}

@interface EdgeGesture : UIScreenEdgePanGestureRecognizer
@property (nonatomic) UIGestureRecognizerState reportedState;
@property (nonatomic) CGFloat distance, velocity;
@end
@implementation EdgeGesture
- (UIGestureRecognizerState)state { return self.reportedState; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(self.distance, 0); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(self.velocity, 0); }
@end

@interface BarRoot : UIViewController
@property (nonatomic) BOOL hiddenBar, synchronous;
@end
@implementation BarRoot
- (NSInteger)preferredNavigationBarState { return self.hiddenBar ? 2 : 0; }
@end

@interface SPNavigationController : UINavigationController <UINavigationControllerDelegate>
@property (nonatomic, strong) EdgeGesture *testEdge;
@end
@implementation SPNavigationController
- (UIGestureRecognizer *)interactivePopGestureRecognizer { return self.testEdge ?: [super interactivePopGestureRecognizer]; }
- (NSInteger)pageProbe { return 73; }
- (void)navigationController:(UINavigationController *)nav willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    if (![page isKindOfClass:BarRoot.class] || !animated) return;
    BarRoot *root = (id)page;
    if (root.synchronous && root.hiddenBar) [nav setNavigationBarHidden:YES animated:YES];
    [nav.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (context.isCancelled) [nav setNavigationBarHidden:NO animated:NO];
    }];
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nav
        animationControllerForOperation:(UINavigationControllerOperation)operation
        fromViewController:(UIViewController *)from toViewController:(UIViewController *)to { return nil; }
@end

@interface TransientDelegate : NSObject <UINavigationControllerDelegate>
@property (nonatomic, weak) id<UINavigationControllerDelegate> original;
@end
@implementation TransientDelegate
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.original respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector { return self.original; }
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nav
        interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)animator {
    return nil;
}
- (void)navigationController:(UINavigationController *)nav didShowViewController:(UIViewController *)page animated:(BOOL)animated {
    nav.delegate = self.original;
}
@end

@interface LayoutOnlyView : UIView
@property (nonatomic) BOOL fadedOut;
@property (nonatomic) BOOL sgr_readyForPageZoom;
@property (nonatomic, strong) UIView *veil;
@end
@implementation LayoutOnlyView
- (void)sgr_revealImmediately {
    if (self.veil) HARNESS_CHECK(CGRectEqualToRect(self.superview.frame, [self.veil convertRect:self.veil.bounds toView:self.superview.superview]));
    [self.veil removeFromSuperview];
}
+ (Class)layerClass { return CATransformLayer.class; }
- (void)setAlpha:(CGFloat)alpha {
    [super setAlpha:alpha];
    if (alpha == 0) self.fadedOut = YES;
}
@end

@interface ContentList : UICollectionView <UICollectionViewDataSource>
@end
@implementation ContentList
- (instancetype)init {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(100, 50);
    self = [super initWithFrame:CGRectMake(0, 0, 300, 500) collectionViewLayout:layout];
    if (self) {
        self.dataSource = self;
        [self registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"row"];
    }
    return self;
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    return [view dequeueReusableCellWithReuseIdentifier:@"row" forIndexPath:path];
}
@end

@interface AlbumPage : UIViewController
@property (nonatomic, copy) void (^appeared)(void);
@end
@implementation AlbumPage
- (NSURL *)URI { return [NSURL URLWithString:@"spotify:album:example"]; }
- (NSURL *)spt_pageURI { return nil; }
- (void)loadView {
    self.view = [LayoutOnlyView new];
    UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    content.backgroundColor = UIColor.blueColor;
    [self.view addSubview:content];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.appeared) self.appeared();
}
@end

@interface PopContext : NSObject <UIViewControllerContextTransitioning>
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIViewController *from;
@property (nonatomic, strong) UIViewController *to;
@property (nonatomic) BOOL cancelled;
@property (nonatomic, copy) void (^completed)(void);
@end
@implementation PopContext
- (BOOL)isAnimated { return YES; }
- (BOOL)isInteractive { return NO; }
- (BOOL)transitionWasCancelled { return self.cancelled; }
- (UIModalPresentationStyle)presentationStyle { return UIModalPresentationNone; }
- (CGAffineTransform)targetTransform { return CGAffineTransformIdentity; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqualToString:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqualToString:UITransitionContextFromViewKey] ? self.from.view : self.to.view;
}
- (CGRect)initialFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (CGRect)finalFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (void)updateInteractiveTransition:(CGFloat)percentComplete {}
- (void)finishInteractiveTransition {}
- (void)cancelInteractiveTransition {}
- (void)pauseInteractiveTransition {}
- (void)completeTransition:(BOOL)complete {
    HARNESS_CHECK(complete == !self.cancelled);
    HARNESS_CHECK(self.from.view.superview == self.containerView);
    dispatch_block_t completion = self.completed;
    self.completed = nil;
    completion();
}
@end

@interface PlaylistPage : UIViewController
@property (nonatomic, strong) NSURL *URI;
@end
@implementation PlaylistPage
@end

@interface SourcePage : UIViewController
@property (nonatomic, strong) AlbumPage *destination;
@property (nonatomic, strong) UICollectionViewCell *cell;
@property (nonatomic, strong) UIImageView *artwork;
@property (nonatomic, strong) UINavigationController *testedNavigation;
@property (nonatomic, strong) UIView *testContainer;
@property (nonatomic) BOOL started;
@end
@implementation SourcePage
- (void)checkTopPicks:(UIButton *)button {
    UINavigationController *nav = self.testedNavigation;
    AlbumPage *page = [AlbumPage new];
    BOOL (^prepared)(void) = ^BOOL{
        SGRPageZoomPrepare(nav, page, YES);
        return [nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page] != nil;
    };
    UIView *native = self.artwork.superview;
    UIImageView *cover = [[UIImageView alloc] initWithImage:self.artwork.image];
    cover.frame = CGRectMake(15, 10, 60, 60);
    [button addSubview:cover];
    objc_setAssociatedObject(button, &largeCoverKey, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRPageZoomCapture(button);
    native.alpha = 0;
    HARNESS_CHECK(prepared());
    SGRPageZoomCapture(button);
    cover.alpha = 0;
    HARNESS_CHECK(!prepared());
    SGRPageZoomCapture(button);
    cover.alpha = native.alpha = 1;
    HARNESS_CHECK(!prepared());
    cover.hidden = YES;
    SGRPageZoomCapture(button);
    HARNESS_CHECK(prepared());
    button.hidden = YES;
    SGRPageZoomCapture(button);
    button.hidden = NO;
    HARNESS_CHECK(!prepared());
    objc_setAssociatedObject(button, &largeCoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [cover removeFromSuperview];
}
- (void)checkTransientDelegate:(UIButton *)button {
    UINavigationController *nav = self.testedNavigation;
    AlbumPage *page = [AlbumPage new];
    __weak id proxy;
    __weak TransientDelegate *released;
    SEL interaction = @selector(navigationController:interactionControllerForAnimationController:);
    @autoreleasepool {
        SGRPageZoomCapture(button);
        SGRPageZoomPrepare(nav, page, YES);
        proxy = nav.delegate;
        HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page]);
    }
    @autoreleasepool {
        TransientDelegate *temporary = [TransientDelegate new];
        released = temporary;
        temporary.original = nav.delegate;
        nav.delegate = temporary;
        HARNESS_CHECK(nav.delegate == temporary);
        HARNESS_CHECK([nav.delegate respondsToSelector:@selector(pageProbe)]);
        HARNESS_CHECK([(id)nav.delegate pageProbe] == 73);
        HARNESS_CHECK([nav.delegate respondsToSelector:interaction]);
        SGRPageZoomCapture(button);
        SGRPageZoomPrepare(nav, page, YES);
        HARNESS_CHECK(nav.delegate == temporary);
        HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page] == nil);
        [nav.delegate navigationController:nav didShowViewController:page animated:YES];
    }
    HARNESS_CHECK(!released);
    HARNESS_CHECK(proxy && nav.delegate == proxy);
    HARNESS_CHECK([nav.delegate respondsToSelector:interaction]);
    HARNESS_CHECK([(id)nav.delegate pageProbe] == 73);
    HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPop
        fromViewController:page toViewController:self] == nil);
}
- (void)open:(id)sender {
    [self.navigationController pushViewController:self.destination animated:YES];
}
- (void)checkPush:(NSUInteger)stage {
    NSLog(@"[harness] page zoom push %lu", (unsigned long)stage);
    if (stage == 3) { [self checkPop:0]; return; }
    for (UIView *view in self.destination.view.subviews.copy) [view removeFromSuperview];
    UIButton *action = [UIButton buttonWithType:UIButtonTypeSystem];
    action.frame = CGRectMake(0, 0, 44, 44);
    [action setTitle:@"More" forState:UIControlStateNormal];
    self.destination.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:action];
    [self.testedNavigation.view layoutIfNeeded];
    [self.testedNavigation.navigationBar layoutIfNeeded];
    UIView *chrome = action;
    while (chrome && ![NSStringFromClass(chrome.class) isEqualToString:@"_UINavigationBarPlatterView"]) chrome = chrome.superview;
    HARNESS_CHECK(chrome);
    chrome.alpha = 0.75;
    BOOL chromeHidden = chrome.hidden;
    UIView *sourceChrome = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 20, 20)];
    sourceChrome.alpha = 0.5;
    [self.view addSubview:sourceChrome];
    PopContext *context = [PopContext new];
    context.cancelled = stage == 2;
    context.containerView = self.testContainer;
    context.from = self;
    context.to = self.destination;
    LayoutOnlyView *page = (id)context.to.view;
    page.sgr_readyForPageZoom = NO;
    context.from.view.frame = context.containerView.bounds;
    [context.containerView addSubview:context.from.view];
    CFTimeInterval start = CACurrentMediaTime();
    context.completed = ^{
        HARNESS_CHECK(CGRectEqualToRect(self.view.frame, self.testContainer.bounds));
        HARNESS_CHECK(self.destination.view.alpha == 1);
        HARNESS_CHECK(!page.veil.superview);
        HARNESS_CHECK(self.destination.view.superview == (stage == 2 ? nil : self.testContainer));
        HARNESS_CHECK(chrome.alpha == 0.75 && chrome.hidden == chromeHidden);
        HARNESS_CHECK(sourceChrome.alpha == 0.5);
        [sourceChrome removeFromSuperview];
        if (stage == 1) HARNESS_CHECK(CACurrentMediaTime() - start >= 0.6);
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkPush:stage + 1]; });
    };
    id<UIViewControllerAnimatedTransitioning> animator = [self.testedNavigation.delegate
        navigationController:self.testedNavigation animationControllerForOperation:UINavigationControllerOperationPush
        fromViewController:self toViewController:self.destination];
    [animator animateTransition:context];
    CADisplayLink *readiness = [(NSObject *)animator valueForKey:@"readinessLink"];
    HARNESS_CHECK(readiness && readiness.preferredFramesPerSecond == 0);
    HARNESS_CHECK(CAFrameRateRangeIsEqualToRange(readiness.preferredFrameRateRange, CAFrameRateRangeDefault));
    HARNESS_CHECK(chrome.alpha == 0 && chrome.hidden == chromeHidden);
    HARNESS_CHECK(sourceChrome.alpha == 0.5);
    HARNESS_CHECK(self.destination.view.alpha == 1);
    UIView *carrier = self.destination.view.superview;
    CGRect tapped = [self.artwork convertRect:self.artwork.bounds toView:self.testContainer];
    HARNESS_CHECK(CGRectEqualToRect(carrier.frame, tapped) && carrier.clipsToBounds);
    page.veil = [[UIView alloc] initWithFrame:carrier.bounds];
    [page addSubview:page.veil];
    UIImageView *cover = nil;
    for (UIView *view in carrier.subviews) {
        if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image == self.artwork.image) cover = (id)view;
    }
    HARNESS_CHECK(cover && cover.alpha == 1 && cover.contentMode == UIViewContentModeScaleAspectFill);
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, carrier.bounds));
    ContentList *list = [ContentList new];
    [self.destination.view addSubview:list];
    [list layoutIfNeeded];
    HARNESS_CHECK(list.visibleCells.count == 1);
    ((LayoutOnlyView *)context.to.view).sgr_readyForPageZoom = stage != 1;
}
- (void)checkLibrary:(NSUInteger)stage {
    NSArray *uris = @[@"spotify:playlist:list", @"spotify:user:owner:playlist:grid?si=share",
                      @"spotify:collection:tracks", @"spotify:user:owner:collection", @"spotify:playlist:compact",
                      @"spotify:playlist:removed", @"spotify:playlist:reused", @"spotify:playlist:changed",
                      @"spotify:playlist:cancel"];
    if (stage == uris.count) {
        fprintf(stderr, "PASS page zoom on: album and library push/pop, playlist and collection readiness, motion policy, native pop fallback, cancellation, reuse and delegate restoration\n");
        fflush(stderr);
        exit(0);
    }
    NSLog(@"[harness] library zoom %@", uris[stage]);
    BOOL grid = stage == 1, pin = stage == 2, liked = stage == 3;
    CGFloat side = grid ? 100 : pin ? 90 : stage == 4 ? 44 : 64;
    CGFloat radius = grid || pin ? 12 : 6;
    SPNavigationController *nav = (id)self.testedNavigation;
    UIViewController *root = nav.topViewController;
    UIView *container = self.testContainer;
    root.view.frame = container.bounds;
    [container addSubview:root.view];
    ContentList *library = [ContentList new];
    library.accessibilityIdentifier = SGRLibraryListIdentifier;
    library.frame = CGRectMake(20, 140, 300, 260);
    library.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    ((UICollectionViewFlowLayout *)library.collectionViewLayout).itemSize = CGSizeMake(300, 140);
    [root.view addSubview:library];
    [library layoutIfNeeded];
    UICollectionViewCell *cell = library.visibleCells.firstObject;
    HARNESS_CHECK(cell);
    cell.accessibilityValue = grid ? @"spotify:playlist:grid" : uris[stage];
    UIButton *sender = [[UIButton alloc] initWithFrame:CGRectMake(175, 0, 110, 40)];
    [cell.contentView addSubview:sender];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(16, 8, side, side)];
    holder.accessibilityIdentifier = grid ? @"Components.UI.CardLibrary.Artwork" : @"Artwork.Row.Library";
    holder.clipsToBounds = YES;
    holder.layer.cornerRadius = radius;
    holder.backgroundColor = UIColor.purpleColor;
    if (pin) {
        cell.contentView.alpha = 0;
        [cell addSubview:holder];
    } else [cell.contentView addSubview:holder];
    UIImage *visible = self.artwork.image;
    if (liked) {
        UIImageView *native = [[UIImageView alloc] initWithImage:visible];
        native.frame = holder.bounds;
        [holder addSubview:native];
        visible = [UIImage systemImageNamed:@"heart.fill"];
    }
    if (!pin) {
        UIImageView *cover = [[UIImageView alloc] initWithImage:visible];
        cover.frame = holder.bounds;
        [holder addSubview:cover];
    }
    PlaylistPage *page = [PlaylistPage new];
    page.URI = [NSURL URLWithString:uris[stage]];
    LayoutOnlyView *field = [[LayoutOnlyView alloc] initWithFrame:container.bounds];
    page.view = field;
    field.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    field.alpha = 0.75;
    ContentList *tracks = [ContentList new];
    [field addSubview:tracks];
    [tracks layoutIfNeeded];
    HARNESS_CHECK(tracks.visibleCells.count == 1);
    id (^animation)(BOOL) = ^id(BOOL pushing) {
        return [nav.delegate navigationController:nav animationControllerForOperation:
            pushing ? UINavigationControllerOperationPush : UINavigationControllerOperationPop
            fromViewController:pushing ? root : page toViewController:pushing ? page : root];
    };
    if (!stage) {
        harnessMotion = reduceMotion;
        SGRPageZoomCapture(sender);
        SGRPageZoomPrepare(nav, page, YES);
        HARNESS_CHECK(!animation(YES));
        harnessMotion = allowMotion;
        NSURL *target = page.URI;
        page.URI = [NSURL URLWithString:@"spotify:collection:your-episodes"];
        SGRPageZoomCapture(sender);
        SGRPageZoomPrepare(nav, page, YES);
        HARNESS_CHECK(!animation(YES));
        page.URI = target;
    }
    SGRPageZoomCapture(grid ? nil : pin ? cell.contentView : sender);
    SGRPageZoomPrepare(nav, page, YES);
    id<UIViewControllerAnimatedTransitioning> push = animation(YES);
    HARNESS_CHECK(push);
    if (!stage) {
        nav.testEdge = [EdgeGesture new];
        nav.testEdge.reportedState = UIGestureRecognizerStateChanged;
        HARNESS_CHECK(!animation(NO));
        nav.testEdge = nil;
        checkMotionBypass(^{ HARNESS_CHECK(!animation(NO) && !animation(YES)); });
    }
    PopContext *open = [PopContext new];
    open.containerView = container;
    open.from = root;
    open.to = page;
    BOOL cancelled = stage == 8;
    open.cancelled = cancelled;
    HARNESS_CHECK(!page.navigationController);
    UIView *title = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 80, 24)];
    title.alpha = 0.75;
    page.navigationItem.titleView = title;
    [nav.navigationBar addSubview:title];
    dispatch_block_t next = ^{
        [library removeFromSuperview];
        [field removeFromSuperview];
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkLibrary:stage + 1]; });
    };
    open.completed = ^{
        HARNESS_CHECK(!field.veil.superview && !field.fadedOut);
        HARNESS_CHECK(field.alpha == 0.75 && field.autoresizingMask == UIViewAutoresizingFlexibleHeight);
        HARNESS_CHECK(CGAffineTransformIsIdentity(field.transform));
        HARNESS_CHECK(title.alpha == 0.75);
        [title removeFromSuperview];
        HARNESS_CHECK(field.superview == (cancelled ? nil : container));
        if (cancelled) { next(); return; }
        // UIKit starts no transition inside another's completeTransition:, even for a pop asked for there.
        dispatch_async(dispatch_get_main_queue(), ^{
            holder.frame = CGRectMake(42, 20, side, side);
            if (stage == 4) holder.frame = CGRectMake(42, -100, side, side);
            if (stage == 5) [cell removeFromSuperview];
            if (stage == 6) [cell prepareForReuse];
            if (stage == 7) cell.accessibilityValue = @"spotify:playlist:other";
            PopContext *close = [PopContext new];
            close.containerView = container;
            close.from = page;
            close.to = root;
            close.cancelled = liked;
            close.completed = ^{
                HARNESS_CHECK(field.alpha == 0.75 && field.autoresizingMask == UIViewAutoresizingFlexibleHeight);
                HARNESS_CHECK(CGAffineTransformIsIdentity(field.transform) && CGRectEqualToRect(field.frame, container.bounds));
                HARNESS_CHECK(root.view.superview == (liked ? nil : container));
                next();
            };
            id<UIViewControllerAnimatedTransitioning> pop = animation(NO);
            HARNESS_CHECK(pop);
            [pop animateTransition:close];
            UIView *carrier = field.superview;
            if (stage >= 4) {
                HARNESS_CHECK(carrier.alpha == 0 && CGRectEqualToRect(carrier.frame, container.bounds));
            } else {
                HARNESS_CHECK(CGRectEqualToRect(carrier.frame, CGRectMake(62, 160, side, side)));
                HARNESS_CHECK(carrier.layer.cornerRadius == radius && field.transform.a == field.transform.d);
            }
        });
    };
    [push animateTransition:open];
    HARNESS_CHECK(title.alpha == 0);
    UIView *carrier = field.superview;
    HARNESS_CHECK(CGRectEqualToRect(carrier.frame, CGRectMake(36, 148, side, side)));
    HARNESS_CHECK(carrier.layer.cornerRadius == radius && carrier.clipsToBounds);
    UIImageView *snapshot = (id)carrier.subviews.lastObject;
    HARNESS_CHECK([snapshot isKindOfClass:UIImageView.class] && snapshot.image);
    HARNESS_CHECK(pin ? CGSizeEqualToSize(snapshot.image.size, holder.bounds.size) : snapshot.image == visible);
    field.veil = [[UIView alloc] initWithFrame:carrier.bounds];
    [field addSubview:field.veil];
    field.sgr_readyForPageZoom = YES;
}
- (void)checkPop:(NSUInteger)stage {
    NSLog(@"[harness] page zoom pop %lu", (unsigned long)stage);
    if (stage == 5) {
        [self.view removeFromSuperview];
        [self checkLibrary:0];
        return;
    }
    BOOL landscape = stage == 1 || stage == 2;
    BOOL cancelled = stage == 2;
    if (stage == 2) {
        self.artwork.superview.frame = CGRectMake(0, 0, 100, 80);
        self.artwork.frame = self.artwork.superview.bounds;
    }
    if (stage == 3) [self.cell removeFromSuperview];
    if (stage == 4) {
        [self.view addSubview:self.cell];
        [self.cell prepareForReuse];
    }
    PopContext *context = [PopContext new];
    context.containerView = self.testContainer;
    context.from = self.destination;
    context.to = self;
    context.cancelled = cancelled;
    LayoutOnlyView *page = (id)self.destination.view;
    page.fadedOut = NO;
    CGRect pageFrame = landscape ? CGRectMake(0, 10, 1024, 768) : CGRectInset(context.containerView.bounds, 0, 10);
    CGFloat pageAlpha = landscape ? 1 : 0.75;
    UIViewAutoresizing mask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    page.frame = pageFrame;
    page.autoresizingMask = mask;
    page.alpha = pageAlpha;
    UIView *backdrop = [[UIView alloc] initWithFrame:page.bounds];
    backdrop.backgroundColor = UIColor.blueColor;
    [page insertSubview:backdrop atIndex:0];
    [context.containerView addSubview:page];
    context.completed = ^{
        [backdrop removeFromSuperview];
        if (stage < 2) HARNESS_CHECK(page.fadedOut);
        HARNESS_CHECK(CGAffineTransformIsIdentity(page.transform));
        HARNESS_CHECK(CGRectEqualToRect(page.frame, pageFrame));
        HARNESS_CHECK(page.alpha == pageAlpha && page.autoresizingMask == mask);
        HARNESS_CHECK(self.view.superview == (cancelled ? nil : self.testContainer));
        HARNESS_CHECK(self.testContainer.subviews.count == (cancelled ? 1 : 2));
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(page.alpha == pageAlpha);
            [self checkPop:stage + 1];
        });
    };
    id<UIViewControllerAnimatedTransitioning> animator = [self.testedNavigation.delegate
        navigationController:self.testedNavigation animationControllerForOperation:UINavigationControllerOperationPop
        fromViewController:self.destination toViewController:self];
    HARNESS_CHECK(animator);
    [animator animateTransition:context];
    // Inspect the rendered page's animated carrier, not a copied geometry calculation.
    UIView *carrier = self.destination.view.superview;
    if (stage < 3) {
        HARNESS_CHECK(CGRectEqualToRect(carrier.frame, CGRectMake(20, 150, 100, stage == 2 ? 80 : 100)));
        HARNESS_CHECK(carrier.alpha == 1);
        HARNESS_CHECK(CGAffineTransformIsIdentity(carrier.transform));
        HARNESS_CHECK(carrier.clipsToBounds && carrier.layer.cornerRadius == 12);
        HARNESS_CHECK(CGSizeEqualToSize(page.bounds.size, pageFrame.size));
        HARNESS_CHECK(page.transform.a == page.transform.d);
        HARNESS_CHECK(CGRectContainsRect([backdrop convertRect:backdrop.bounds toView:carrier], carrier.bounds));
        UIImageView *cover = (id)carrier.subviews.lastObject;
        HARNESS_CHECK([cover isKindOfClass:UIImageView.class] && cover.image == self.artwork.image);
        HARNESS_CHECK(CGRectEqualToRect(cover.frame, carrier.bounds));
        HARNESS_CHECK(cover.contentMode == UIViewContentModeScaleAspectFill && cover.clipsToBounds);
        HARNESS_CHECK(page.alpha == pageAlpha && cover.alpha == 1);
        CAAnimation *fade = [cover.layer animationForKey:@"opacity"];
        HARNESS_CHECK(fade.duration > 0 && fade.duration <= 0.12 && fade.duration < [animator transitionDuration:context]);
    } else {
        HARNESS_CHECK(CGRectEqualToRect(carrier.frame, pageFrame));
        HARNESS_CHECK(carrier.alpha == 0);
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.started) return;
    NSLog(@"[harness] page zoom source appeared");
    self.started = YES;
    self.testedNavigation = self.navigationController;
    self.testedNavigation.delegate = (id)self.testedNavigation;
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(20, 150, 100, 100)];
    self.cell = cell;
    [self.view addSubview:cell];
    UIButton *button = [[UIButton alloc] initWithFrame:cell.bounds];
    [cell.contentView addSubview:button];
    UIView *holder = [[UIView alloc] initWithFrame:button.bounds];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    holder.layer.cornerRadius = 12;
    holder.clipsToBounds = YES;
    [button addSubview:holder];
    UIImageView *artwork = [[UIImageView alloc] initWithFrame:holder.bounds];
    self.artwork = artwork;
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    artwork.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(400, 400) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill(CGRectMake(0, 0, 400, 400));
    }];
    [holder addSubview:artwork];
    [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
    self.destination = [AlbumPage new];
    BOOL enabled = SGFlag(SGRKeyPageZoom, NO);
    UIViewControllerTransition *existing = [UIViewControllerTransition crossDissolveTransition];
    if (!enabled) self.destination.preferredTransition = existing;
    __weak SourcePage *weakSelf = self;
    self.destination.appeared = ^{
        SourcePage *source = weakSelf;
        if (!enabled) {
            HARNESS_CHECK(source.destination.preferredTransition == existing);
            HARNESS_CHECK(source.testedNavigation.delegate == (id)source.testedNavigation);
            fprintf(stderr, "PASS page zoom off: existing transition and delegate untouched\n");
            fflush(stderr);
            exit(0);
        }
        id delegate = source.testedNavigation.delegate;
        HARNESS_CHECK([delegate pageProbe] == 73);
        SPNavigationController *nav = (id)source.testedNavigation;
        nav.testEdge = [EdgeGesture new];
        nav.testEdge.reportedState = UIGestureRecognizerStateBegan;
        HARNESS_CHECK([delegate navigationController:nav
            animationControllerForOperation:UINavigationControllerOperationPop
            fromViewController:source.destination toViewController:source] == nil);
        nav.testEdge = nil;
        HARNESS_CHECK([delegate navigationController:source.testedNavigation
            animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:source.destination toViewController:[UIViewController new]] == nil);
        SPNavigationController *replacement = [SPNavigationController new];
        source.testedNavigation.delegate = replacement;
        HARNESS_CHECK(source.testedNavigation.delegate == replacement);
        HARNESS_CHECK([(id)source.testedNavigation.delegate pageProbe] == 73);
        source.testedNavigation.delegate = delegate;
        source.testContainer = [[UIView alloc] initWithFrame:source.destination.view.window.bounds];
        [source.destination.view.window addSubview:source.testContainer];
        [source checkPush:0];
    };
    if (enabled) {
        [self checkTransientDelegate:button];
        [self checkTopPicks:button];
    }
    // Real UIControl activation also covers the path used without a finger by accessibility.
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(self.navigationController.topViewController == self.destination);
}
@end

#import "bar-pop.h"
#import "edge-pop.h"

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController : UIViewController
@end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController
@end

static void checkPlaylistSearchTransition(void) {
    UIViewController *playlist = [UIViewController new];
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:playlist];
    CALayer *layer = nav.view.layer;
    UIViewController *search = [_TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController new];
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.3;
    [layer addAnimation:fade forKey:nil];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav pushViewController:search animated:NO];
    HARNESS_CHECK(nav.topViewController == search && ![layer animationForKey:kCATransition]);
    [layer addAnimation:fade forKey:nil];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    HARNESS_CHECK([nav popViewControllerAnimated:NO] == search);
    HARNESS_CHECK(nav.topViewController == playlist && ![layer animationForKey:kCATransition]);

    [layer addAnimation:fade forKey:nil];
    [nav pushViewController:[UIViewController new] animated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav popViewControllerAnimated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);

    CATransition *slide = [CATransition animation];
    slide.type = kCATransitionPush;
    [layer addAnimation:slide forKey:nil];
    [nav pushViewController:search animated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav popViewControllerAnimated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
}

@interface App : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    harnessMotion = allowMotion;
    NSLog(@"[harness] page zoom launched");
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 3;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"checkEdge"]) {
        self.window.rootViewController = [[EdgePop alloc] initWithRootViewController:[BarRoot new]];
        return YES;
    }
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"checkBar"]) {
        checkPlaylistSearchTransition();
        self.window.rootViewController = [[BarPop alloc] initWithRootViewController:[BarRoot new]];
        return YES;
    }
    self.window.rootViewController = [[SPNavigationController alloc] initWithRootViewController:[SourcePage new]];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
