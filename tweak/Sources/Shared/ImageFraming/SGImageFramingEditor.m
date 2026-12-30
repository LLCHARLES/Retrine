#import "SGImageFramingEditor.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"

NSString *SGImageFramingTitle(void) {
    return SGL(@"framing.adjust", @"Adjust position & crop…");
}
static NSString *guidance(void) {
    return SGL(@"framing.hint", @"Drag to move. Pinch to zoom. Double-tap to zoom or reset.");
}
static CGFloat unit(CGFloat value) { return MAX(0, MIN(1, value)); }

@interface SGImageFramingCanvas () <UIGestureRecognizerDelegate>
@end
@implementation SGImageFramingCanvas {
    UIPanGestureRecognizer *_pan;
    UIPinchGestureRecognizer *_pinch;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.blackColor;
    self.contentMode = UIViewContentModeRedraw;
    _framing = SGImageFramingDefault;
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(move:)];
    _pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(zoom:)];
    _pan.delegate = self;
    _pinch.delegate = self;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle:)];
    tap.numberOfTapsRequired = 2;
    [self addGestureRecognizer:_pan];
    [self addGestureRecognizer:_pinch];
    [self addGestureRecognizer:tap];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGImageFramingTitle();
    self.accessibilityHint = guidance();
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (NSString *axis in @[SGL(@"studio.x", @"Horizontal focus"), SGL(@"studio.y", @"Vertical focus")]) {
        BOOL horizontal = !actions.count;
        for (NSNumber *sign in @[@(-1), @1]) {
            NSString *label = [axis stringByAppendingString:sign.integerValue < 0 ? @" −" : @" +"];
            [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:label actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
                SGImageFraming f = weak.framing;
                if (horizontal) f.x = unit(f.x + sign.doubleValue / 20);
                else f.y = unit(f.y + sign.doubleValue / 20);
                [weak adjust:f];
                return YES;
            }]];
        }
    }
    self.accessibilityCustomActions = actions;
    return self;
}
- (void)setFraming:(SGImageFraming)f {
    _framing = f;
    [self setNeedsDisplay];
}
- (void)adjust:(SGImageFraming)f {
    self.framing = f;
    if (_changed) _changed(f);
}
- (void)setCircle:(BOOL)circle {
    _circle = circle;
    [self setNeedsDisplay];
}
- (CGRect)crop {
    CGRect box = CGRectInset(self.bounds, 12, 12);
    CGFloat aspect = _headerAspect && !_circle ? _headerAspect : 1;
    CGFloat w = MIN(box.size.width, box.size.height * aspect), h = w / aspect;
    return CGRectMake(CGRectGetMidX(box) - w/2, CGRectGetMidY(box) - h/2, w, h);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return other.view == self;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other.view isKindOfClass:UIScrollView.class] && [self isDescendantOfView:other.view];
}
- (void)move:(UIPanGestureRecognizer *)pan {
    CGPoint shift = [pan translationInView:self];
    [pan setTranslation:CGPointZero inView:self];
    CGSize size = self.crop.size;
    CGRect rect = SGImageFramingRect(_image.size, size, _framing);
    if (CGRectIsEmpty(rect)) return;
    SGImageFraming f = _framing;
    if (_designedPreview) {
        f.x = unit(f.x - shift.x / rect.size.width);
        f.y = unit(f.y - shift.y / rect.size.height);
    } else {
        if (shift.x && size.width != rect.size.width) f.x = unit((size.width/2 - rect.origin.x - shift.x) / rect.size.width);
        if (shift.y && size.height != rect.size.height) f.y = unit((size.height/2 - rect.origin.y - shift.y) / rect.size.height);
    }
    [self adjust:f];
}
- (void)scale:(CGFloat)scale at:(CGPoint)p {
    CGRect box = self.crop;
    CGRect r = SGImageFramingRect(_image.size, box.size, _framing);
    if (CGRectIsEmpty(r)) return;
    SGImageFraming f = _framing;
    f.scale = MIN(SGImageFramingMaxScale, MAX(SGImageFramingMinScale, scale));
    CGFloat factor = f.scale / _framing.scale;
    if (_designedPreview) r.origin = CGPointMake(box.size.width/2 - f.x * r.size.width, box.size.height/2 - f.y * r.size.height);
    if (factor != 1) {
        f.x = unit((p.x - box.origin.x - r.origin.x + (CGRectGetMidX(box) - p.x) / factor) / r.size.width);
        f.y = unit((p.y - box.origin.y - r.origin.y + (CGRectGetMidY(box) - p.y) / factor) / r.size.height);
    }
    [self adjust:f];
}
- (void)zoom:(UIPinchGestureRecognizer *)pinch {
    [self scale:_framing.scale * pinch.scale at:[pinch locationInView:self]];
    pinch.scale = 1;
}
- (void)toggle:(UITapGestureRecognizer *)tap {
    if (_framing.scale > 1) [self adjust:SGImageFramingDefault];
    else [self scale:2 at:[tap locationInView:self]];
}
- (void)drawRect:(CGRect)rect {
    CGRect box = self.crop;
    if (CGRectIsEmpty(box)) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, box.origin.x, box.origin.y);
    if (_designedPreview) [_designedPreview drawInRect:(CGRect){CGPointZero, box.size}];
    else SGImageFramingDraw(_image, box.size, _framing);
    CGContextRestoreGState(ctx);
    UIBezierPath *border = _circle ? [UIBezierPath bezierPathWithOvalInRect:box] : [UIBezierPath bezierPathWithRect:box];
    UIBezierPath *mask = [UIBezierPath bezierPathWithRect:self.bounds];
    mask.usesEvenOddFillRule = YES;
    [mask appendPath:border];
    [[UIColor.blackColor colorWithAlphaComponent:0.65] setFill];
    [mask fill];
    [[UIColor.whiteColor colorWithAlphaComponent:0.45] setStroke];
    if (_headerAspect && !_circle) {
        CGFloat radius = MIN(box.size.width, box.size.height) / 2;
        [[UIBezierPath bezierPathWithArcCenter:CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box))
            radius:radius startAngle:0 endAngle:2*M_PI clockwise:YES] stroke];
    }
    if (_pan.state == UIGestureRecognizerStateChanged || _pinch.state == UIGestureRecognizerStateChanged) {
        for (int i = 1; i < 3; i++) {
            CGFloat x = box.origin.x + box.size.width * i / 3, y = box.origin.y + box.size.height * i / 3;
            CGContextMoveToPoint(ctx, x, box.origin.y); CGContextAddLineToPoint(ctx, x, CGRectGetMaxY(box));
            CGContextMoveToPoint(ctx, box.origin.x, y); CGContextAddLineToPoint(ctx, CGRectGetMaxX(box), y);
        }
        CGContextStrokePath(ctx);
    }
    [UIColor.whiteColor setStroke];
    [border stroke];
    for (int dx = -1; dx <= 1; dx += 2) for (int dy = -1; dy <= 1; dy += 2) {
        CGFloat x = CGRectGetMidX(box) + dx * box.size.width/2, y = CGRectGetMidY(box) + dy * box.size.height/2;
        CGContextMoveToPoint(ctx, x - dx * 16, y);
        CGContextAddLineToPoint(ctx, x, y);
        CGContextAddLineToPoint(ctx, x, y - dy * 16);
    }
    CGContextSetLineWidth(ctx, 3);
    CGContextStrokePath(ctx);
}
@end

@implementation SGImageFramingEditor {
    SGImageFramingKind _kind;
    NSString *_uri;
    UILabel *_value;
    UISlider *_slider;
}
- (instancetype)initWithImage:(UIImage *)image kind:(SGImageFramingKind)kind uri:(NSString *)uri {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _kind = kind;
    _uri = uri.copy;
    _canvas = [SGImageFramingCanvas new];
    _canvas.image = image;
    _canvas.framing = SGImageFramingGet(kind, uri);
    if (kind == SGImageFramingArtist) _canvas.headerAspect = 16.0/9;
    return self;
}
- (void)presentFrom:(UIViewController *)presenter {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:self];
    SGPresentDark(nav);
    [presenter presentViewController:nav animated:YES completion:nil];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)save {
    if ((_canSave && !_canSave()) || !SGImageFramingSave(_kind, _uri, _canvas.framing)) {
        self.navigationItem.prompt = SGL(@"framing.failed", @"Couldn’t save this crop.");
        return;
    }
    if (_saved) _saved();
    [self cancel];
}
- (void)sync {
    CGFloat scale = _canvas.framing.scale;
    _slider.value = scale;
    _slider.accessibilityValue = [NSString stringWithFormat:SGL(@"settings.artist.logo.percent", @"%.0f percent"), scale*100];
    _value.text = [NSString stringWithFormat:@"%@   %.0f%%", _slider.accessibilityLabel, scale*100];
}
- (void)slide {
    SGImageFraming f = _canvas.framing;
    f.scale = MAX(SGImageFramingMinScale, _slider.value);
    [_canvas adjust:f];
}
- (void)preview:(UISegmentedControl *)control { _canvas.circle = control.selectedSegmentIndex == 1; }
- (void)quick:(UIButton *)button {
    SGImageFraming f = button.tag == 2 ? SGImageFramingDefault : _canvas.framing;
    f.scale = !button.tag ? SGImageFramingFitScale(_canvas.image.size, _canvas.crop.size) : 1;
    [_canvas adjust:f];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGImageFramingTitle();
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.cancel", @"Cancel")
        style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.save", @"Save")
        style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    [scroll addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:16], [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16], [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    if (_kind == SGImageFramingArtist) {
        UISegmentedControl *mode = [[UISegmentedControl alloc] initWithItems:@[
            SGL(@"settings.artist.header.header", @"Header"), SGL(@"settings.artist.header_style.circle", @"Circle")]];
        mode.selectedSegmentIndex = 0;
        [mode addTarget:self action:@selector(preview:) forControlEvents:UIControlEventValueChanged];
        [stack addArrangedSubview:mode];
    }
    [stack addArrangedSubview:_canvas];
    [_canvas.heightAnchor constraintEqualToAnchor:_canvas.widthAnchor].active = YES;
    UILabel *hint = [UILabel new];
    hint.text = guidance();
    hint.textColor = UIColor.secondaryLabelColor;
    _value = [UILabel new];
    for (UILabel *label in @[hint, _value]) {
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        label.adjustsFontForContentSizeCategory = YES;
        [stack addArrangedSubview:label];
    }
    _slider = [UISlider new];
    _slider.accessibilityLabel = SGL(@"framing.zoom", @"Zoom");
    _slider.minimumValue = SGImageFramingMinScale;
    _slider.maximumValue = SGImageFramingMaxScale;
    [_slider addTarget:self action:@selector(slide) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:_slider];
    __weak typeof(self) weak = self;
    _canvas.changed = ^(SGImageFraming f) { [weak sync]; };
    [self sync];
    UIStackView *actions = [UIStackView new];
    actions.spacing = 8;
    actions.distribution = UIStackViewDistributionFillEqually;
    if (UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory))
        actions.axis = UILayoutConstraintAxisVertical;
    [stack addArrangedSubview:actions];
    for (NSString *title in @[SGL(@"framing.fit", @"Fit"), SGL(@"settings.player.landscape.artwork.fill", @"Fill"), SGL(@"common.reset", @"Reset")]) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
        config.title = title;
        config.titleLineBreakMode = NSLineBreakByWordWrapping;
        button.configuration = config;
        button.tag = actions.arrangedSubviews.count;
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [button addTarget:self action:@selector(quick:) forControlEvents:UIControlEventTouchUpInside];
        [actions addArrangedSubview:button];
    }
}
@end
