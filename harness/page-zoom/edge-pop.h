#import "../harness-wait.h"

@protocol EdgeAction <UIGestureRecognizerDelegate>
- (void)swipe:(UIScreenEdgePanGestureRecognizer *)gesture;
@end

typedef NS_ENUM(NSInteger, EdgeTrial) {
    EdgeCancel, EdgeFinish, EdgePlaylist, EdgeLiked, EdgeReused, EdgeOffscreen, EdgeHidden, EdgeTrialCount
};

@interface EdgePop : SPNavigationController
@end

@implementation EdgePop {
    CADisplayLink *_frames;
    UICollectionViewCell *_cell;
    UIImageView *_art;
    UIViewController *_page;
    UIScreenEdgePanGestureRecognizer *_edge;
    EdgeGesture *_input;
    CFTimeInterval _deadline;
    UIView *_container, *_carrier, *_shade;
    CGRect _frame;
    UIViewAutoresizing _mask;
    CGFloat _alpha;
    NSArray<NSNumber *> *_positions;
    EdgeTrial _trial;
    BOOL _began, _dragged, _released;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_frames) return;
    self.delegate = self;
    _cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(30, 180, 80, 80)];
    [self.topViewController.view addSubview:_cell];
    _art = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    _art.accessibilityIdentifier = @"Artwork.Row.Library";
    _art.frame = _cell.bounds;
    _art.layer.cornerRadius = 12;
    [_cell.contentView addSubview:_art];
    _frames = [CADisplayLink displayLinkWithTarget:self selector:@selector(sampleEdge)];
    [_frames addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)pushPage {
    [self setNavigationBarHidden:NO animated:NO];
    _art.hidden = NO;
    _art.frame = _cell.bounds;
    if (_trial == EdgeCancel) {
        _page = [AlbumPage new];
        _cell.accessibilityValue = @"spotify:album:example";
    } else {
        PlaylistPage *playlist = [PlaylistPage new];
        _cell.accessibilityValue = _trial == EdgeLiked ? @"spotify:collection:tracks" : @"spotify:playlist:example";
        playlist.URI = [NSURL URLWithString:_cell.accessibilityValue];
        playlist.view = [LayoutOnlyView new];
        _page = playlist;
    }
    ((LayoutOnlyView *)_page.view).sgr_readyForPageZoom = YES;
    _page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemSearch target:nil action:nil];
    NSArray *existing = self.view.gestureRecognizers;
    SGRPageZoomCapture(_cell);
    [self pushViewController:_page animated:YES];
    if (!_edge) {
        for (UIGestureRecognizer *gesture in self.view.gestureRecognizers) {
            if (![existing containsObject:gesture] && [gesture isKindOfClass:UIScreenEdgePanGestureRecognizer.class]
                && gesture != self.interactivePopGestureRecognizer) _edge = (id)gesture;
        }
        HARNESS_CHECK(_edge && _edge.edges == UIRectEdgeLeft);
    }
}

- (void)checkBypasses {
    checkMotionBypass(^{ HARNESS_CHECK(![self->_edge.delegate gestureRecognizerShouldBegin:self->_edge]); });
    TransientDelegate *temporary = [TransientDelegate new];
    temporary.original = self.delegate;
    self.delegate = temporary;
    HARNESS_CHECK(![_edge.delegate gestureRecognizerShouldBegin:_edge]);
    self.delegate = temporary.original;
}

// A synthetic state write isn't a UIKit touch sequence. Supply the pan
// measurements to the installed handler and let UIKit drive the real pop.
- (void)sendEdge:(UIGestureRecognizerState)state {
    _input.reportedState = state;
    HARNESS_CHECK([_edge.delegate respondsToSelector:@selector(swipe:)]);
    [(id<EdgeAction>)_edge.delegate swipe:_input];
}

- (void)sampleEdge {
    if (self.view.window.windowScene.activationState != UISceneActivationStateForegroundActive) return;
    BarRoot *root = (id)self.viewControllers.firstObject;
    if (!_page) {
        if (self.transitionCoordinator) return;
        root.hiddenBar = NO;
        [self pushPage];
        return;
    }
    UIView *page = _page.view;
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator;
    CGFloat progress = _trial == EdgeCancel || _trial == EdgeLiked ? 0.3 : 0.65;
    if (_began && CACurrentMediaTime() >= _deadline)
        HARNESS_FAIL(@"edge trial %ld stalled after state %ld: coordinator=%@ progress=%g carrier=%@",
                     (long)_trial, (long)_input.reportedState, transition, transition.percentComplete,
                     _carrier.layer.presentationLayer);
    if (!_began) {
        if (transition || _edge.state != UIGestureRecognizerStatePossible) return;
        [self.view layoutIfNeeded];
        _positions = buttonPositions(self.navigationBar);
        HARNESS_CHECK(_positions.count >= 2);
        if (_trial == EdgeCancel) [self checkBypasses];
        root.hiddenBar = root.synchronous = YES;
        _container = page.superview;
        _frame = page.frame;
        _mask = page.autoresizingMask;
        _alpha = page.alpha;
        if (_trial == EdgeReused) [_cell prepareForReuse];
        if (_trial == EdgeOffscreen) _art.frame = CGRectMake(0, -400, 80, 80);
        if (_trial == EdgeHidden) _art.hidden = YES;
        HARNESS_CHECK([_edge.delegate gestureRecognizerShouldBegin:_edge]);
        coveredPage = nil;
        _began = YES;
        NSLog(@"[harness] edge zoom trial %ld", (long)_trial);
        _deadline = CACurrentMediaTime() + HarnessWaitSeconds;
        _input = [EdgeGesture new];
        [self sendEdge:UIGestureRecognizerStateBegan];
        return;
    }
    if (!_released) {
        if (!transition || page.superview == _container) return;
        HARNESS_CHECK(transition.isInteractive);
        if (!_dragged) {
            _carrier = page.superview;
            NSUInteger index = [_container.subviews indexOfObject:_carrier];
            HARNESS_CHECK(index != NSNotFound && index > 0);
            _shade = _container.subviews[index - 1];
            _input.distance = progress * self.view.bounds.size.width;
            [self sendEdge:UIGestureRecognizerStateChanged];
            _dragged = YES;
            return;
        }
        if (transition.percentComplete == 0) return;
        HARNESS_CHECK(fabs(transition.percentComplete - progress) < 0.001);
        CALayer *layer = _carrier.layer.presentationLayer;
        if (!layer || (CGRectEqualToRect(layer.frame, _frame) && layer.opacity == 1)) return;
        if (_trial < EdgeReused) {
            CGRect target = [_art convertRect:_art.bounds toView:_container];
            CGRect actual = layer.frame;
            HARNESS_CHECK(fabs(actual.origin.x - target.origin.x * progress - _frame.origin.x * (1 - progress)) < 1);
            HARNESS_CHECK(fabs(actual.size.width - (80 * progress + _frame.size.width * (1 - progress))) < 1);
            HARNESS_CHECK(fabs(layer.cornerRadius - 12 * progress) < 0.1);
            CALayer *cover = _carrier.subviews.lastObject.layer.presentationLayer;
            HARNESS_CHECK([_carrier.subviews.lastObject isKindOfClass:UIImageView.class]);
            HARNESS_CHECK(fabs(cover.opacity - progress) < 0.01);
            HARNESS_CHECK(page.layer.presentationLayer.transform.m11 < 1);
        } else {
            HARNESS_CHECK(CGRectEqualToRect(layer.frame, _frame));
            HARNESS_CHECK(fabs(layer.opacity - (1 - progress)) < 0.01);
        }
        HARNESS_CHECK(fabs(_shade.layer.presentationLayer.opacity - 0.12 * (1 - progress)) < 0.01);
        _released = YES;
        if (_trial == EdgeLiked) _input.velocity = 900;
        [self sendEdge:UIGestureRecognizerStateEnded];
        return;
    }
    if (transition) return;
    HARNESS_CHECK(_edge.state == UIGestureRecognizerStatePossible);
    BOOL cancel = _trial == EdgeCancel;
    HARNESS_CHECK(self.topViewController == (cancel ? _page : root));
    HARNESS_CHECK(coveredPage == (cancel ? page : root.view));
    HARNESS_CHECK(!_carrier.superview && !_shade.superview);
    HARNESS_CHECK(CGAffineTransformIsIdentity(page.transform) && CGRectEqualToRect(page.frame, _frame));
    HARNESS_CHECK(page.alpha == _alpha && page.autoresizingMask == _mask);
    HARNESS_CHECK(self.navigationBarHidden == !cancel);
    if (cancel) {
        HARNESS_CHECK(page.superview == _container && page.userInteractionEnabled);
        HARNESS_CHECK(self.navigationBar.userInteractionEnabled && self.navigationBar.topItem == _page.navigationItem);
        HARNESS_CHECK([buttonPositions(self.navigationBar) isEqual:_positions]);
    } else {
        HARNESS_CHECK(![_edge.delegate gestureRecognizerShouldBegin:_edge]);
        _page = nil;
    }
    _began = _dragged = _released = NO;
    if (++_trial == EdgeTrialCount) {
        fprintf(stderr, "PASS page zoom edge: progress, cancel, repeat to finish, reused/offscreen/hidden fade and policy bypass\n");
        exit(0);
    }
}
@end
