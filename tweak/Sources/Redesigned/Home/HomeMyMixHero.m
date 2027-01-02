#import "HomeMyMixHero.h"
#import "HomeMyMixWave.h"
#import "HomeRules.h"
#import "Core/SGLocalize.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/SGRSpectrum.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlace.h"

extern void SGRNeedSpectrumReader(BOOL need);

static char viewportKey;
static const CGFloat margin = 16, diameter = 64, titleHeight = 62, rowGap = 14, bottomGap = 28;

@interface SGRMixRibbonView : UIView
@property (nonatomic) double phase, level;
@end

@implementation SGRMixRibbonView
- (void)drawRect:(CGRect)rect {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGFloat width = CGRectGetWidth(self.bounds), mid = CGRectGetMidY(self.bounds);
    UIColor *ink = SGRPrimary();
    CGContextSetShadowWithColor(context, CGSizeZero, 6, [ink colorWithAlphaComponent:0.75].CGColor);
    CGContextSetFillColorWithColor(context, ink.CGColor);
    const int segments = 96;
    CGContextMoveToPoint(context, 0, mid);
    for (int side = 1; side >= -1; side -= 2) {
        for (int i = 0; i <= segments; ++i) {
            double x = (double)i / segments;
            if (side < 0) x = 1 - x;
            double y = mid + (mid - 8) * SGRMixRibbon(x, _phase, _level);
            CGContextAddLineToPoint(context, width * x, y + side * (1.5 + _level) * sin(M_PI * x));
        }
    }
    CGContextClosePath(context);
    CGContextFillPath(context);
}
@end

@interface SGRHomeMyMixHeroView () <SGPlayerStateObserver>
- (void)tick:(CADisplayLink *)link;
@end

@interface SGRMixClock : NSObject
@property (nonatomic, weak) SGRHomeMyMixHeroView *hero;
@end
@implementation SGRMixClock
- (void)tick:(CADisplayLink *)link { [_hero tick:link]; }
@end

static SGRMixAction actionFor(SPTPlayerState *state) {
    return SGRMixNextAction(state.isPlaying, state.isPaused, state.track != nil);
}

@implementation SGRHomeMyMixHeroView {
    UILabel *_title;
    UIButton *_button;
    SGRMixRibbonView *_wave;
    NSHashTable *_scrolls;
    CADisplayLink *_link;
    BOOL _playing, _active;
    uint64_t _generation;
    double _previous, _lastAudio, _target;
}

+ (instancetype)liveHero {
    return [[self alloc] initWithFrame:CGRectMake(0, 0, 0, titleHeight + rowGap + diameter + bottomGap)];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [UILabel new];
    _title.text = SGL(@"settings.home.my_mix.title", @"My Mix");
    _title.textColor = SGRPrimary();
    _title.font = [UIFont systemFontOfSize:50 weight:UIFontWeightHeavy];
    _title.adjustsFontSizeToFitWidth = YES;
    _title.minimumScaleFactor = 0.45;
    _title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self addSubview:_title];
    _button = [UIButton buttonWithType:UIButtonTypeSystem];
    _button.backgroundColor = UIColor.whiteColor;
    _button.tintColor = UIColor.blackColor;
    _button.layer.cornerRadius = diameter / 2;
    _button.accessibilityTraits |= UIAccessibilityTraitButton | UIAccessibilityTraitStartsMediaSession;
    [_button addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_button];
    _wave = [SGRMixRibbonView new];
    _wave.opaque = NO;
    _wave.userInteractionEnabled = NO;
    _wave.contentMode = UIViewContentModeRedraw;
    [self addSubview:_wave];
    _active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    _scrolls = NSHashTable.weakObjectsHashTable;
    __weak typeof(self) weak = self;
    SGRObserveVisibility(self, ^{
        SGRHomeMyMixHeroView *hero = weak;
        if (!hero) return;
        SGRBindViewportScrolls(hero, hero->_scrolls, hero, &viewportKey);
        [hero refresh];
    });
    for (NSString *name in @[UIAccessibilityReduceMotionStatusDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification,
                             NSProcessInfoThermalStateDidChangeNotification, SGOptimizedModeDidChange,
                             UIApplicationWillResignActiveNotification, UIApplicationDidBecomeActiveNotification,
                             UIWindowDidBecomeKeyNotification, UIWindowDidResignKeyNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    SGRObserveSceneChanges(self, @selector(changed:));
    SGAddPlayerStateObserver(self);
    [self playerStateDidChange:SGPlayerState()];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    SGRBindViewportScrolls(nil, _scrolls, self, &viewportKey);
    [_link invalidate];
    if (_link) SGRNeedSpectrumReader(NO);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(margin, 0, MAX(0, width - 2 * margin), titleHeight);
    CGFloat y = titleHeight + rowGap, gap = 10;
    _button.frame = CGRectMake(rtl ? width - margin - diameter : margin, y, diameter, diameter);
    _wave.frame = CGRectMake(rtl ? 0 : margin + diameter + gap, y, MAX(0, width - margin - diameter - gap), diameter);
    [self refresh];
}

- (void)toggle {
    id<SPTPlayer> player = SGPlayer();
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    switch (actionFor(SGPlayerState())) {
        case SGRMixPause: [player pause:nil]; break;
        case SGRMixStart:
            if (SGPlayContext(SGRHomeShortcutTargetLikedSongs)) break;
            __attribute__((fallthrough));
        case SGRMixResume: [player resume:nil]; break;
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    _playing = actionFor(state) == SGRMixPause;
    _button.accessibilityLabel = _playing ? SGL(@"settings.player.landscape.pause", @"Pause") : SGL(@"settings.player.landscape.play", @"Play");
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightBold];
    [_button setImage:[UIImage systemImageNamed:_playing ? @"pause.fill" : @"play.fill" withConfiguration:config] forState:UIControlStateNormal];
    [self refresh];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &viewportKey) [self refresh];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    if ([note.name isEqual:UIApplicationWillResignActiveNotification]) _active = NO;
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) _active = YES;
    [self refresh];
}

- (void)refresh {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    BOOL run = _playing && _active && self.window.isKeyWindow && !SGRSceneBackgrounded(self.window) &&
        !CGRectIsEmpty(SGRVisibleRectInWindow(_wave)) &&
        !SGRMixMotionHeld(UIAccessibilityIsReduceMotionEnabled(), info.lowPowerModeEnabled, info.thermalState);
    if (run == (_link != nil)) return;
    if (run) {
        SGRNeedSpectrumReader(YES);
        SGRMixClock *clock = [SGRMixClock new];
        clock.hero = self;
        _link = [CADisplayLink displayLinkWithTarget:clock selector:@selector(tick:)];
        _link.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else {
        [_link invalidate];
        _link = nil;
        SGRNeedSpectrumReader(NO);
        _previous = _lastAudio = 0;
        _wave.level = 0;
        [_wave setNeedsDisplay];
    }
}

- (void)tick:(CADisplayLink *)link {
    double now = link.timestamp;
    double seconds = _previous ? now - _previous : link.targetTimestamp - now;
    _previous = now;
    float samples[SGRSpectrumWaveformSamples];
    uint64_t generation = SGRSpectrumReadWaveform(samples);
    if (generation && generation != _generation) {
        _generation = generation;
        _lastAudio = now;
        _target = SGRMixEnergy(samples, SGRSpectrumWaveformSamples);
    }
    const double staleSeconds = 0.15;
    if (!_lastAudio || now - _lastAudio > staleSeconds) _target = 0.15 + 0.06 * sin(now * 2);
    _wave.level = SGRMixEnvelope(_wave.level, _target, seconds);
    _wave.phase += seconds * (2 + 4 * _wave.level);
    [_wave setNeedsDisplay];
}
@end
