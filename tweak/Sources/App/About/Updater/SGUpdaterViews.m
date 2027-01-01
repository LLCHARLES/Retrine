#import "SGUpdaterViews.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"

UILabel *SGUpdateLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

UIStackView *SGUpdateStack(NSArray<UIView *> *views, CGFloat spacing) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    return stack;
}

UIView *SGUpdateRule(void) {
    UIView *line = [UIView new];
    line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    return line;
}

void SGUpdateGlass(UIView *host, CGFloat radius) {
    UIView *pane = SGGlassAt(host, 0);
    pane.frame = host.bounds;
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    SGShapeGlass(pane, radius, NO);
    host.layer.cornerRadius = radius;
    host.layer.cornerCurve = kCACornerCurveContinuous;
    host.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    host.layer.borderWidth = 0.75;
    host.backgroundColor = [UIColor colorWithWhite:1 alpha:0.075];
}

UIButton *SGUpdateClose(id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0, 0, 44, 44);
    [button setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = SGL(@"common.close", @"Close");
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    UIView *circle = [[UIView alloc] initWithFrame:CGRectInset(button.bounds, 5, 5)];
    circle.userInteractionEnabled = NO;
    SGUpdateGlass(circle, 17);
    [button insertSubview:circle atIndex:0];
    return button;
}

UIColor *SGUpdateFill(void) { return [SGPagePrimary() colorWithAlphaComponent:0.14]; }

static const CGFloat kSide = 16, kTile = 29, kTileGap = 14, kRowPad = 9, kLeastRow = 54;

static UILabel *pageLabel(UIFont *font) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    return label;
}

@implementation SGUpdateRow {
    UIImageView *_icon;
    UILabel *_name, *_detail, *_reading;
    UIStackView *_texts;
    UILayoutGuide *_room;
    NSLayoutConstraint *_share, *_whole;
    NSArray<NSLayoutConstraint *> *_beside;
}

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol end:(UIView *)end {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _enabled = YES;
    _symbol = symbol.copy;
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeCenter;
    _name = pageLabel(SGTitleFont());
    _name.text = title;
    _detail = pageLabel(SGSubtitleFont());
    _detail.hidden = YES;
    _reading = pageLabel(SGTitleFont());
    _reading.translatesAutoresizingMaskIntoConstraints = NO;
    _reading.lineBreakMode = _truncation = NSLineBreakByTruncatingTail;
    [_reading setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [_reading setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    _texts = SGUpdateStack(@[_name, _detail], 2);
    _end = end;
    if (end.bounds.size.width == 0) [end sizeToFit];
    _room = [UILayoutGuide new];
    [self addLayoutGuide:_room];
    for (UIView *view in end ? @[_icon, _texts, end] : @[_icon, _texts]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:view];
    }
    NSLayoutConstraint *least = [self.heightAnchor constraintEqualToConstant:kLeastRow];
    least.priority = UILayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        least,
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:kLeastRow],
        [_icon.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kSide],
        [_icon.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_icon.widthAnchor constraintEqualToConstant:kTile],
        [_icon.heightAnchor constraintEqualToConstant:kTile],
        [_room.leadingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:kTileGap],
        [_room.trailingAnchor constraintEqualToAnchor:end ? end.leadingAnchor : self.trailingAnchor constant:end ? -6 : -kSide],
        [_texts.leadingAnchor constraintEqualToAnchor:_room.leadingAnchor],
        [_texts.trailingAnchor constraintLessThanOrEqualToAnchor:_room.trailingAnchor],
        [_texts.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_texts.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:kRowPad],
    ]];
    if (end) [NSLayoutConstraint activateConstraints:@[
        [end.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kSide],
        [end.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [end.widthAnchor constraintEqualToConstant:end.bounds.size.width],
        [end.heightAnchor constraintEqualToConstant:end.bounds.size.height],
    ]];
    _share = [_texts.widthAnchor constraintLessThanOrEqualToAnchor:_room.widthAnchor multiplier:0.6];
    _whole = [_texts.trailingAnchor constraintEqualToAnchor:_room.trailingAnchor];
    [self arrange];
    [self restyle];
    return self;
}

- (void)arrange {
    BOOL stacked = SGAccessibilityTextSize();
    [NSLayoutConstraint deactivateConstraints:_beside ?: @[]];
    [_reading removeFromSuperview];
    _reading.numberOfLines = stacked ? 0 : 1;
    if (stacked) {
        [_texts insertArrangedSubview:_reading atIndex:1];
        _beside = nil;
    } else {
        [self addSubview:_reading];
        _beside = @[
            [_reading.leadingAnchor constraintGreaterThanOrEqualToAnchor:_texts.trailingAnchor constant:12],
            [_reading.trailingAnchor constraintEqualToAnchor:_room.trailingAnchor],
            [_reading.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ];
        [NSLayoutConstraint activateConstraints:_beside];
    }
    [self fitValue];
    [self fitHeading];
}

- (void)fitValue {
    BOOL stacked = SGAccessibilityTextSize();
    // An identifier, cut in its middle on one line, has no words to wrap by.
    _reading.lineBreakMode = !stacked ? _truncation : _truncation == NSLineBreakByTruncatingMiddle ? NSLineBreakByCharWrapping : NSLineBreakByWordWrapping;
    _reading.hidden = !_reading.text.length;
    BOOL shared = !stacked && _reading.text.length;
    [NSLayoutConstraint deactivateConstraints:@[shared ? _whole : _share]];
    (shared ? _share : _whole).active = YES;
}

// A heading keeps a long version on one line, down to three quarters of its size.
- (void)fitHeading {
    BOOL one = _statusColor && !SGAccessibilityTextSize();
    _name.numberOfLines = one ? 1 : 0;
    _name.adjustsFontSizeToFitWidth = one;
    _name.minimumScaleFactor = one ? 0.75 : 0;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous && ![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) [self arrange];
}

- (NSString *)title { return _name.text; }
- (void)setTitle:(NSString *)title { _name.text = title; }
- (NSString *)subtitle { return _detail.text; }
- (void)setSubtitle:(NSString *)subtitle {
    _detail.text = subtitle;
    _detail.hidden = !subtitle.length;
}
- (NSString *)value { return _reading.text; }
- (void)setValue:(NSString *)value {
    _reading.text = value;
    [self fitValue];
}
- (void)setTruncation:(NSLineBreakMode)mode {
    _truncation = mode;
    [self fitValue];
}
- (void)setSymbol:(NSString *)symbol {
    if ([_symbol isEqual:symbol]) return;
    _symbol = symbol.copy;
    [self restyle];
}
- (void)setTitleColor:(UIColor *)color {
    _titleColor = color;
    [self restyle];
}
- (void)setValueColor:(UIColor *)color {
    _valueColor = color;
    [self restyle];
}
- (void)setStatusColor:(UIColor *)color {
    if ([_statusColor isEqual:color]) return;
    if (!_statusColor) _name.font = SGPageFont(16, YES);
    _statusColor = color;
    [self fitHeading];
    [self restyle];
}
- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    self.alpha = enabled ? 1 : SGWaitingAlpha;
    if ([_end isKindOfClass:UIControl.class]) ((UIControl *)_end).enabled = enabled;
}

- (void)restyle {
    _name.textColor = _titleColor ?: SGPagePrimary();
    _detail.textColor = _statusColor ?: SGGrey();
    _reading.textColor = _valueColor ?: SGGrey();
    _icon.tintColor = _statusColor;
    _icon.image = !_statusColor ? SGTileImage(_symbol) : [UIImage systemImageNamed:_symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightRegular]];
    if ([_end isKindOfClass:UISwitch.class]) ((UISwitch *)_end).onTintColor = SGAccentFill();
    else _end.tintColor = SGChevronView().tintColor;
}
@end

@implementation SGUpdateButton

- (instancetype)initWithRow:(SGUpdateRow *)row {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _row = row;
    _opens = YES;
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    return self;
}

- (void)setOpens:(BOOL)opens {
    _opens = opens;
    self.userInteractionEnabled = opens;
    _row.end.hidden = !opens;
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    _row.enabled = enabled;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? SGUpdateFill() : nil;
}

- (UIAccessibilityTraits)accessibilityTraits {
    if (!_opens) return UIAccessibilityTraitStaticText;
    return UIAccessibilityTraitButton | (self.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}
@end

@implementation SGUpdateCard {
    NSArray<UIView *> *_rows, *_lines;
    NSArray<NSLayoutConstraint *> *_hairs;
}

- (instancetype)initWithRows:(NSArray<UIView *> *)rows {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _rows = rows;
    self.axis = UILayoutConstraintAxisVertical;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = SGBelowiOS26() ? 10 : SGCardRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    // Where a cell's own separator ends, as SGSeparatorFrom has it.
    CGFloat tail = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil].separatorInset.right;
    NSMutableArray<UIView *> *lines = [NSMutableArray array];
    NSMutableArray<NSLayoutConstraint *> *hairs = [NSMutableArray array];
    for (UIView *row in rows) {
        if (row != rows.firstObject) {
            UIView *line = [UIView new];
            [hairs addObject:[line.heightAnchor constraintEqualToConstant:0]];
            line.translatesAutoresizingMaskIntoConstraints = NO;
            UIView *strip = [UIView new];
            [strip addSubview:line];
            [NSLayoutConstraint activateConstraints:@[
                [line.leadingAnchor constraintEqualToAnchor:strip.leadingAnchor constant:SGTileRowInset],
                [line.trailingAnchor constraintEqualToAnchor:strip.trailingAnchor constant:-tail],
                [line.topAnchor constraintEqualToAnchor:strip.topAnchor],
                [line.bottomAnchor constraintEqualToAnchor:strip.bottomAnchor],
            ]];
            [lines addObject:line];
            [self addArrangedSubview:strip];
        }
        [self addArrangedSubview:row];
    }
    _lines = lines;
    _hairs = hairs;
    [NSLayoutConstraint activateConstraints:hairs];
    [self drawHairs];
    return self;
}

// One pixel, as a table draws its separators.
- (void)drawHairs {
    for (NSLayoutConstraint *hair in _hairs) hair.constant = 1 / MAX(1, self.traitCollection.displayScale);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.displayScale != self.traitCollection.displayScale) [self drawHairs];
}

- (void)restyleWithSeparator:(UIColor *)color {
    self.backgroundColor = SGCardBackground();
    for (UIView *line in _lines) line.backgroundColor = color;
    for (UIView *row in _rows) [[row isKindOfClass:SGUpdateButton.class] ? ((SGUpdateButton *)row).row : (SGUpdateRow *)row restyle];
}
@end

@implementation SGUpdateNote {
    UIImageView *_icon;
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new];
    [_icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _label = pageLabel(SGSubtitleFont());
    for (UIView *view in @[_icon, _label]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:view];
    }
    // The text alone sets the height; a stack aligned by baseline can settle on the symbol's.
    [NSLayoutConstraint activateConstraints:@[
        [_icon.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_icon.firstBaselineAnchor constraintEqualToAnchor:_label.firstBaselineAnchor],
        [_label.leadingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:6],
        [_label.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_label.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_label.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    self.hidden = YES;
    return self;
}

- (void)showText:(NSString *)text symbol:(NSString *)symbol mark:(UIColor *)mark ink:(UIColor *)ink {
    _label.text = text;
    _label.textColor = ink;
    _icon.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithFont:SGSubtitleFont()]];
    _icon.tintColor = mark;
    self.hidden = !text.length;
}
@end

static const CGFloat kKnob = 48, kKnobInset = 4;

@implementation SGInstallSlider {
    UILabel *_caption;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.minimumTrackTintColor = self.maximumTrackTintColor = UIColor.clearColor;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    [self setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisVertical];
    _caption = pageLabel(SGPageFont(15, YES));
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.translatesAutoresizingMaskIntoConstraints = NO;
    // Under the knob, which UISlider adds when it first lays out.
    _caption.layer.zPosition = -1;
    [self addSubview:_caption];
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:kKnob + 2 * kKnobInset],
        [_caption.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_caption.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_caption.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-2 * (kKnob + 3 * kKnobInset)],
        [_caption.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:8]
    ]];
    [self addTarget:self action:@selector(fadeTitle) forControlEvents:UIControlEventValueChanged];
    [self restyle];
    return self;
}

- (void)setTitle:(NSString *)title {
    _title = title.copy;
    _caption.text = title;
    self.accessibilityLabel = title;
}

- (void)fadeTitle { _caption.alpha = 1 - self.value; }

- (void)setEnabled:(BOOL)enabled {
    BOOL changed = enabled != self.enabled;
    [super setEnabled:enabled];
    if (changed) [self restyle];
}

- (void)restyle {
    UIColor *fill = self.enabled ? SGAccentFill() : SGUpdateFill();
    UIColor *ink = self.enabled ? SGOnAccent() : SGGrey();
    self.backgroundColor = fill;
    _caption.textColor = ink;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UIImage *arrow = [[UIImage systemImageNamed:rtl ? @"arrow.left" : @"arrow.right" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]]
        imageWithTintColor:self.enabled ? fill : SGPageBackground() renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIImage *knob = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kKnob, kKnob)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [ink setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, kKnob, kKnob)] fill];
        [arrow drawAtPoint:CGPointMake((kKnob - arrow.size.width) / 2, (kKnob - arrow.size.height) / 2)];
    }];
    for (NSNumber *state in @[@(UIControlStateNormal), @(UIControlStateHighlighted), @(UIControlStateDisabled)])
        [self setThumbImage:knob forState:state.unsignedIntegerValue];
}

- (CGRect)trackRectForBounds:(CGRect)bounds { return CGRectInset(bounds, kKnobInset, kKnobInset); }

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.cornerRadius = MIN(CGRectGetHeight(self.bounds), kKnob + 2 * kKnobInset) / 2;
    [self fadeTitle];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton | (self.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}

- (BOOL)accessibilityActivate {
    if (!self.enabled) return NO;
    self.value = self.maximumValue;
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self restyle];
}
@end
