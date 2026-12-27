#import "RadioNowPlaying.h"
#import "RadioArtwork.h"
#import "RadioBrowser.h"
#import "RadioPlayer.h"
#import "Core/SGTopController.h"
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRAdaptiveLayout.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/Player.h"
#import <AVKit/AVKit.h>

static UILabel *text(UIView *host, UIFont *font) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = UIColor.whiteColor;
    [host addSubview:label];
    return label;
}

static UIButton *control(UIView *host, NSString *symbol, CGFloat size, NSString *title, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = UIColor.whiteColor;
    if (size > 0) [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]
                                        forImageInState:UIControlStateNormal];
    if (symbol) [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [host addSubview:button];
    return button;
}

static void updateToggle(UIButton *button, SGRRadioPlayer *radio) {
    [button setImage:[UIImage systemImageNamed:radio.actionSymbol] forState:UIControlStateNormal];
    button.accessibilityLabel = radio.actionTitle;
}

static UILabel *badge(UIView *host) {
    UILabel *live = text(host, SGCategoryCappedFont(UIFontTextStyleCaption2, UIFontWeightHeavy, UIContentSizeCategoryLarge));
    live.text = SGL(@"radio.live", @"Live").localizedUppercaseString;
    live.textAlignment = NSTextAlignmentCenter;
    live.backgroundColor = UIColor.systemRedColor;
    live.layer.cornerRadius = SGRRadiusThumb;
    live.clipsToBounds = YES;
    live.adjustsFontSizeToFitWidth = YES;
    live.minimumScaleFactor = .7;
    return live;
}

@interface SGRRadioMini : UIView
@end

@implementation SGRRadioMini {
    UIImageView *_cover;
    UILabel *_title, *_detail, *_live;
    UIButton *_toggle, *_open;
    SGRStation *_station;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"radio.mini";
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    _cover.layer.cornerRadius = SGRRadiusThumb;
    _cover.clipsToBounds = YES;
    [self addSubview:_cover];
    _title = text(self, SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightBold, UIContentSizeCategoryLarge));
    _detail = text(self, SGCategoryCappedFont(UIFontTextStyleCaption1, UIFontWeightMedium, UIContentSizeCategoryLarge));
    _detail.textColor = [UIColor.whiteColor colorWithAlphaComponent:.78];
    _live = badge(self);
    _title.isAccessibilityElement = _detail.isAccessibilityElement = _live.isAccessibilityElement = NO;
    _open = control(self, nil, 0, SGL(@"radio.now_playing", @"Now playing"), self, @selector(open));
    _toggle = control(self, nil, 22, nil, SGRRadioPlayer.shared, @selector(toggle));
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [self refresh:nil];
    return self;
}

- (void)open {
    UIViewController *host = SGTopControllerInWindow(self.window, nil, nil);
    if (!SGRRadioPlayer.shared.station || host.presentedViewController || [host isKindOfClass:SGRRadioNowPlayingViewController.class]) return;
    SGRRadioNowPlayingViewController *screen = [SGRRadioNowPlayingViewController new];
    screen.modalPresentationStyle = UIModalPresentationOverFullScreen;
    SGPresentDark(screen);
    [host presentViewController:screen animated:!SGRReduceMotion() completion:nil];
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if (!radio.station) return;
    if (_station != radio.station) {
        SGRStation *station = _station = radio.station;
        _title.text = station.name;
        self.backgroundColor = [UIColor colorWithHue:station.hue saturation:.53 brightness:.24 alpha:1];
        __weak typeof(self) weakSelf = self;
        SGRRadioArtwork(station, YES, ^(UIImage *image) {
            SGRRadioMini *mini = weakSelf;
            if (mini && mini->_station == station) mini->_cover.image = image;
        });
    }
    _detail.text = radio.subtitle;
    _open.accessibilityValue = [NSString stringWithFormat:@"%@, %@", _title.text, _detail.text];
    _live.hidden = radio.state != SGRRadioPlaying;
    updateToggle(_toggle, radio);
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectIsEmpty(self.bounds)) return;
    CGFloat gap = SGRGrid, w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat side = MAX(0, h - 2 * gap), button = MIN(w, MAX(SGRGlassCircleSize, h));
    _cover.frame = CGRectMake(1.5 * gap, gap, side, side);
    _toggle.frame = CGRectMake(MAX(0, w - button - gap/2), 0, button, h);
    _open.frame = CGRectMake(0, 0, CGRectGetMinX(_toggle.frame), h);
    CGFloat x = CGRectGetMaxX(_cover.frame) + gap;
    CGFloat width = MAX(0, CGRectGetMinX(_toggle.frame) - x);
    CGFloat badgeWidth = _live.hidden ? 0 : MIN(width / 2, ceil(_live.intrinsicContentSize.width) + gap);
    CGFloat y = (h - _title.font.lineHeight - _detail.font.lineHeight) / 2;
    _title.frame = CGRectMake(x, y, width, _title.font.lineHeight);
    _live.frame = CGRectMake(x, CGRectGetMaxY(_title.frame), badgeWidth, _detail.font.lineHeight);
    CGFloat inset = badgeWidth ? badgeWidth + gap/2 : 0;
    _detail.frame = CGRectMake(x + inset, CGRectGetMinY(_live.frame), MAX(0, width-inset), _detail.font.lineHeight);
}
@end

UIView *SGRRadioMiniPlayer(UIView *existing) {
    if (SGRRadioLocation() == SGRRadioDisabled || !SGRRadioPlayer.shared.station) return nil;
    return existing ?: [SGRRadioMini new];
}

@interface SGRRadioNowPlayingViewController ()
@property (nonatomic, weak) UIViewController *spotifyHost;
@property (nonatomic, weak) CALayer *playerLayer;
@end

static char playerGeometry;

@implementation SGRRadioNowPlayingViewController {
    UIImageView *_backdrop, *_cover;
    UIView *_blur, *_grip;
    UIButton *_close, *_previous, *_toggle, *_next, *_stop;
    AVRoutePickerView *_route;
    UILabel *_title, *_track, *_region, *_live;
    SGRStation *_station;
}

- (void)matchPlayerGeometry:(CALayer *)layer {
    UIView *overlay = self.view;
    overlay.layer.anchorPoint = layer.anchorPoint;
    overlay.bounds = layer.bounds;
    overlay.center = layer.position;
    overlay.layer.transform = layer.transform;
}

- (void)setPlayerLayer:(CALayer *)layer {
    CALayer *previous = _playerLayer;
    if (previous == layer) return;
    _playerLayer = layer;
    // A frame change writes bounds and position; the frame itself is
    // undefined while the swipe-down transition applies a transform.
    for (NSString *key in @[@"bounds", @"position", @"anchorPoint", @"transform"]) {
        [previous removeObserver:self forKeyPath:key context:&playerGeometry];
        [layer addObserver:self forKeyPath:key options:0 context:&playerGeometry];
    }
    if (layer) [self matchPlayerGeometry:layer];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &playerGeometry) {
        if (object == _playerLayer) [self matchPlayerGeometry:object];
    } else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}

- (void)dealloc {
    self.playerLayer = nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *view = self.view;
    view.accessibilityIdentifier = @"radio.nowPlaying";
    view.accessibilityViewIsModal = YES;
    view.backgroundColor = UIColor.blackColor;
    _backdrop = [UIImageView new];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.alpha = .58;
    [view addSubview:_backdrop];
    _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    [view addSubview:_blur];
    _close = control(view, nil, 0, SGL(@"radio.collapse", @"Minimize player"), self, @selector(close));
    _grip = [UIView new];
    _grip.userInteractionEnabled = NO;
    _grip.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:.65];
    [_close addSubview:_grip];
    _cover = [UIImageView new];
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.clipsToBounds = YES;
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    [view addSubview:_cover];
    _title = text(view, SGRPlayerTitleFont(UIContentSizeCategoryExtraLarge));
    _track = text(view, SGRPlayerArtistFont(UIContentSizeCategoryExtraLarge));
    _region = text(view, SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightMedium, UIContentSizeCategoryLarge));
    _region.textColor = [UIColor.whiteColor colorWithAlphaComponent:.76];
    for (UILabel *label in @[_title, _track, _region]) {
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .75;
    }
    _live = badge(view);
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    _previous = control(view, @"backward.end.fill", 26, SGL(@"radio.previous", @"Previous station"), radio, @selector(previous));
    _next = control(view, @"forward.end.fill", 26, SGL(@"radio.next", @"Next station"), radio, @selector(next));
    _toggle = control(view, nil, 46, nil, radio, @selector(toggle));
    _stop = control(view, @"stop.fill", 18, SGL(@"radio.stop", @"Stop"), radio, @selector(stop));
    _route = [AVRoutePickerView new];
    _route.tintColor = UIColor.whiteColor;
    _route.activeTintColor = SGRAccent();
    _route.accessibilityLabel = SGL(@"radio.route", @"AirPlay");
    [view addSubview:_route];
    [view addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [self refresh:nil];
}

- (void)close {
    UIViewController *host = self.spotifyHost ?: self;
    if (host.isBeingDismissed) return;
    if (host.navigationController.topViewController == host && host.navigationController.viewControllers.count > 1)
        [host.navigationController popViewControllerAnimated:!SGRReduceMotion()];
    else [host dismissViewControllerAnimated:!SGRReduceMotion() completion:nil];
}

- (BOOL)accessibilityPerformEscape { [self close]; return YES; }

- (void)drag:(UIPanGestureRecognizer *)pan {
    UIView *target = self.view;
    CGFloat distance = MAX(0, [pan translationInView:target.superview].y);
    CALayer *player = _playerLayer;
    CATransform3D base = player ? player.transform : CATransform3DIdentity;
    if (pan.state == UIGestureRecognizerStateChanged && !SGRReduceMotion()) {
        CATransform3D dragged = base;
        dragged.m42 += distance;
        target.layer.transform = dragged;
    }
    if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateEnded) {
        BOOL close = pan.state == UIGestureRecognizerStateEnded && distance > self.view.bounds.size.height / 6;
        [UIView animateWithDuration:SGRReduceMotion() || close ? 0 : SGRCrossfade animations:^{
            target.layer.transform = base;
        }];
        if (close) [self close];
    }
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if (!radio.station) {
        if (!self.spotifyHost && self.presentingViewController) [self dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    if (_station != radio.station) {
        SGRStation *station = _station = radio.station;
        _title.text = station.name;
        _region.text = [NSString stringWithFormat:@"%@ · %@", station.region.length ? station.region : station.countryCode,
                        SGRRadioFilterName(station.genre)];
        __weak typeof(self) weakSelf = self;
        SGRRadioArtwork(station, NO, ^(UIImage *image) {
            SGRRadioNowPlayingViewController *screen = weakSelf;
            if (screen && screen->_station == station) screen->_backdrop.image = screen->_cover.image = image;
        });
    }
    _track.text = radio.subtitle;
    _live.hidden = radio.state != SGRRadioPlaying;
    _previous.enabled = _next.enabled = radio.canSkip;
    updateToggle(_toggle, radio);
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    if (CGRectIsEmpty(bounds)) return;
    _blur.frame = _backdrop.frame = bounds;
    CGRect area = SGRFitHorizontalSafeArea(self.view, bounds);
    UIEdgeInsets safe = self.view.safeAreaInsets;
    area.origin.y += safe.top;
    area.size.height = MAX(0, area.size.height - safe.top - safe.bottom);
    if (CGRectIsEmpty(area)) return;
    CGFloat gap = SGRGrid, hit = SGRGlassCircleSize, mid = CGRectGetMidX(area);
    _close.frame = CGRectMake(mid - hit, CGRectGetMinY(area), 2 * hit, hit);
    _grip.frame = CGRectMake(hit/2, hit/2, hit, gap/2);
    _grip.layer.cornerRadius = gap/4;
    CGFloat margin = MIN(SGRPlayerSideMargin, area.size.width/2);
    area.origin.x += margin;
    area.size.width = MAX(0, area.size.width - 2 * margin);
    area.origin.y += MIN(hit, area.size.height);
    area.size.height = MAX(0, area.size.height - hit);
    BOOL wide = area.size.width > area.size.height;
    CGFloat title = ceil(_title.font.lineHeight), track = ceil(_track.font.lineHeight), region = ceil(_region.font.lineHeight);
    CGFloat controls = title + track + region + 3 * hit + 3 * gap;
    CGFloat side = MAX(0, wide ? MIN(area.size.width * .42, area.size.height - 2 * gap) :
        MIN(area.size.width, area.size.height - controls - 2 * gap));
    CGFloat centerY = wide ? CGRectGetMidY(area) : CGRectGetMidY(area) - controls/2;
    _cover.bounds = CGRectMake(0, 0, side, side);
    _cover.center = CGPointMake(wide ? CGRectGetMinX(area) + side/2 : mid, centerY);
    _cover.layer.cornerRadius = MIN(side/2, SGRPlayerCoverRadius());
    BOOL paused = !SGRRadioPlayer.shared.active;
    _cover.alpha = paused ? .72 : 1;
    _cover.transform = paused && !SGRReduceMotion() ? CGAffineTransformMakeScale(.9, .9) : CGAffineTransformIdentity;
    CGFloat left = CGRectGetMinX(area) + (wide ? MIN(area.size.width, side + 3 * gap) : 0);
    CGFloat width = MAX(0, CGRectGetMaxX(area) - left);
    mid = left + width/2;
    CGFloat top = wide ? MAX(CGRectGetMinY(area), centerY-controls/2) : centerY + side/2 + 2 * gap;
    CGFloat liveWidth = _live.hidden ? 0 : MIN(width/3, _live.intrinsicContentSize.width + 2 * gap);
    _live.frame = CGRectMake(left, top, liveWidth, title);
    CGFloat inset = liveWidth ? MIN(width, liveWidth + gap) : 0;
    _title.frame = CGRectMake(left + inset, top, MAX(0, width-inset), title);
    _track.frame = CGRectMake(left, top + title + gap/2, width, track);
    _region.frame = CGRectMake(left, CGRectGetMaxY(_track.frame) + gap/2, width, region);
    CGFloat row = MIN(CGRectGetMaxY(area) - 3 * hit, CGRectGetMaxY(_region.frame) + gap);
    _toggle.frame = CGRectMake(mid - hit, row, 2 * hit, 2 * hit);
    _previous.frame = CGRectMake(mid - width/3 - hit/2, row + hit/2, hit, hit);
    _next.frame = CGRectMake(mid + width/3 - hit/2, row + hit/2, hit, hit);
    _stop.frame = CGRectMake(mid - 1.5 * hit, row + 2 * hit, hit, hit);
    _route.frame = CGRectMake(mid + hit/2, row + 2 * hit, hit, hit);
}
@end

static void syncPlayer(void) {
    static SGRRadioNowPlayingViewController *attached;
    UIViewController *host = nil;
    if (SGRRadioLocation() != SGRRadioDisabled && SGRRadioPlayer.shared.station && SGRPlayerIsVisible()) {
        Class player = NSClassFromString(@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController");
        for (UIResponder *r = (UIView *)SGRPlayerField(); r; r = r.nextResponder) {
            if ([r isKindOfClass:player]) { host = (UIViewController *)r; break; }
        }
    }
    UIView *player = host.viewIfLoaded, *container = player.superview;
    SGRRadioNowPlayingViewController *screen = attached;
    if (screen && (!container || screen.spotifyHost != host || screen.playerLayer != player.layer || screen.view.superview != container)) {
        screen.playerLayer = nil;
        [screen willMoveToParentViewController:nil];
        [screen.view removeFromSuperview];
        [screen removeFromParentViewController];
        attached = screen = nil;
    }
    if (!container || screen) return;
    // Spotify raises its lyrics and queue inside the player on every wide
    // layout. Keep both drawing and hit testing above that entire subtree.
    attached = screen = [SGRRadioNowPlayingViewController new];
    screen.spotifyHost = host;
    UIViewController *owner = host.parentViewController;
    [owner addChildViewController:screen];
    UIView *overlay = screen.view;
    overlay.translatesAutoresizingMaskIntoConstraints = YES;
    overlay.autoresizingMask = player.autoresizingMask;
    screen.playerLayer = player.layer;
    [container insertSubview:overlay aboveSubview:player];
    if (owner) [screen didMoveToParentViewController:owner];
}

__attribute__((constructor)) static void observePlayer(void) {
    if (!SGRedesignedUI()) return;
    for (NSNotificationName name in @[SGRRadioDidChange, SGRPlayerVisibilityDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { syncPlayer(); }];
}
