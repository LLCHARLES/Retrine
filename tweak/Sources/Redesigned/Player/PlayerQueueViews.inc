// The line over the first row: the merge glyph and the blend's name, read out as the name.
@interface SGRQueueBlendView : UIView
@property (nonatomic, readonly) UILabel *label;
- (void)setInk:(UIColor *)ink;
@end

@implementation SGRQueueBlendView {
    UIImageView *_glyph;
}

- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.triangle.merge"]];
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    _label = [UILabel new];
    _label.numberOfLines = 0;
    [self addSubview:_glyph];
    [self addSubview:_label];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText;
    [self takeFont];
    return self;
}

- (void)setInk:(UIColor *)ink {
    _glyph.tintColor = _label.textColor = ink;
}

- (void)takeFont {
    _label.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryAccessibilityMedium);
    _glyph.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithFont:_label.font];
}

- (void)setText:(NSString *)text {
    _label.text = text;
    self.accessibilityLabel = text;
    [self setNeedsLayout];
}

- (CGFloat)glyphWidth {
    return ceil(_glyph.intrinsicContentSize.width);
}

- (CGFloat)heightForWidth:(CGFloat)width {
    CGFloat text = width - self.layoutMargins.left - self.layoutMargins.right - [self glyphWidth] - kBlendGap;
    return ceil([_label sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height) + 2 * kBlendPadding;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat x = self.layoutMargins.left, glyph = [self glyphWidth];
    CGFloat width = self.bounds.size.width - x - self.layoutMargins.right - glyph - kBlendGap;
    CGFloat height = ceil([_label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    _glyph.frame = CGRectMake(x, kBlendPadding, glyph, _label.font.lineHeight);
    _label.frame = CGRectMake(x + glyph + kBlendGap, kBlendPadding, width, height);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self takeFont];
}

@end

static const CGFloat kQueueActionSide = 44;

@interface SGRQueueHeaderBar : UIStackView
@property (nonatomic, readonly) UIButton *autoplay, *save, *clearQueue;
- (void)applyRightToLeft:(BOOL)rtl;
- (void)showAutoplay:(SGAutoplay)state;
@end

@implementation SGRQueueHeaderBar

static UIButton *queueAction(NSString *symbol, NSString *title) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:config];
    [button setImage:image forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    button.accessibilityTraits = UIAccessibilityTraitButton;
    button.showsLargeContentViewer = YES;
    button.largeContentTitle = title;
    button.largeContentImage = image;
    button.scalesLargeContentImage = YES;
    return button;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.distribution = UIStackViewDistributionFillEqually;
    _autoplay = queueAction(@"infinity", SGL(@"settings.player.queue.autoplay", @"Autoplay"));
    _save = queueAction(@"text.badge.plus", SGL(@"settings.player.hide.add_to_playlist.title", @"Add to playlist"));
    _clearQueue = queueAction(@"trash", SGL(@"settings.player.queue.clear_queue", @"Clear queue"));
    for (UIButton *button in @[_autoplay, _save, _clearQueue]) [self addArrangedSubview:button];
    [self addInteraction:[UILargeContentViewerInteraction new]];
    return self;
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(self.arrangedSubviews.count * kQueueActionSide, kQueueActionSide);
}

- (void)applyRightToLeft:(BOOL)rtl {
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    if (self.semanticContentAttribute == direction) return;
    self.semanticContentAttribute = direction;
    for (UIView *button in self.arrangedSubviews) button.semanticContentAttribute = direction;
}

- (void)showAutoplay:(SGAutoplay)state {
    _autoplay.enabled = state != SGAutoplayUnavailable;
    _autoplay.tintColor = state == SGAutoplayOn ? self.tintColor : [self.tintColor colorWithAlphaComponent:0.6];
    _autoplay.accessibilityTraits = UIAccessibilityTraitButton | (state == SGAutoplayOn ? UIAccessibilityTraitSelected : 0);
}

@end

// The Up Next heading and, under it, the blend into the first song. A header view of the table's own kind, so the
// table gives it the margins it gives its own headers (History, Now Playing): the heading and the blend stand where
// their headings do, over the rows' covers.
@interface SGRQueueUpNextHeader : UITableViewHeaderFooterView
@property (nonatomic, readonly) UILabel *title;
@property (nonatomic, readonly) SGRQueueBlendView *blend;
@property (nonatomic, readonly) SGRQueueHeaderBar *bar;
@end

@implementation SGRQueueUpNextHeader

- (instancetype)initWithReuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithReuseIdentifier:identifier])) return nil;
    _title = [UILabel new];
    _title.text = SGL(@"settings.player.queue.up_next", @"Up Next");
    _title.textColor = SGRPrimary();
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    _title.adjustsFontSizeToFitWidth = YES;
    _bar = [SGRQueueHeaderBar new];
    _blend = [SGRQueueBlendView new];
    [self.contentView addSubview:_title];
    [self.contentView addSubview:_bar];
    [self.contentView addSubview:_blend];
    return self;
}

- (CGFloat)headingHeight {
    return MAX(kQueueActionSide, ceil(_title.font.lineHeight) + 2 * kBlendPadding);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *content = self.contentView;
    UIEdgeInsets margins = content.layoutMargins;
    CGFloat width = content.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    [_bar applyRightToLeft:rtl];
    CGSize bar = [_bar sizeThatFits:content.bounds.size];
    CGFloat reserved = bar.width + kMusicHeadActionGap;
    _bar.frame = CGRectMake(rtl ? margins.left : width - margins.right - bar.width, ([self headingHeight] - bar.height) / 2, bar.width, bar.height);
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(margins.left + (rtl ? reserved : 0), 0, MAX(0, width - margins.left - margins.right - reserved), [self headingHeight]);
    _blend.layoutMargins = UIEdgeInsetsMake(0, margins.left, 0, margins.right);
    _blend.frame = CGRectMake(0, [self headingHeight], width, _blend.hidden ? 0 : [_blend heightForWidth:width]);
}

@end

// The switch at the end of the Autoplay heading. The whole of this is the switch to a finger.
@interface SGRQueueAutoplaySwitch : UIView
@property (nonatomic, readonly) UISwitch *control;
@end

@implementation SGRQueueAutoplaySwitch

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _control = [UISwitch new];
    _control.onTintColor = SGRPlayerLitColor();
    _control.accessibilityLabel = SGL(@"settings.player.queue.autoplay", @"Autoplay");
    [self addSubview:_control];
    return self;
}

- (CGSize)sizeThatFits:(CGSize)size {
    [_control sizeToFit];
    return CGSizeMake(_control.bounds.size.width, MAX(44, _control.bounds.size.height));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _control.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

// A touch beside the switch is given to the part of it that takes touches, which is not the UISwitch itself.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return !self.hidden && [self pointInside:point withEvent:event]
        ? [_control hitTest:CGPointMake(CGRectGetMidX(_control.bounds), CGRectGetMidY(_control.bounds)) withEvent:event]
        : nil;
}

@end

// A heading of the Music app's queue: its title, the line under it, and the blend into the first song under the first
// heading of the songs to come. Laid out by hand at the player's margin, the heading not pinned (the list is grouped).
@interface SGRQueueMusicHeader : UITableViewHeaderFooterView
@property (nonatomic, readonly) UILabel *title, *subtitle;
@property (nonatomic, readonly) SGRQueueBlendView *blend;
@property (nonatomic, readonly) SGRQueueHeaderBar *bar;
@property (nonatomic, readonly) UIButton *action;
@property (nonatomic, copy) void (^onAction)(void);
// Autoplay's switch, at the heading's trailing end when Spotify's account allows changing Autoplay.
@property (nonatomic, readonly) SGRQueueAutoplaySwitch *autoplaySwitch;
@property (nonatomic, copy) void (^onAutoplay)(BOOL on);
- (void)setActionTitle:(NSString *)title;
- (void)setAutoplaySwitchShown:(BOOL)shown on:(BOOL)on;
- (void)showAutoplay:(SGAutoplay)state;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGRQueueMusicHeader

- (instancetype)initWithReuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithReuseIdentifier:identifier])) return nil;
    self.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
    _title = [UILabel new];
    _title.textColor = SGRPrimary();
    _title.numberOfLines = 0;
    _bar = [SGRQueueHeaderBar new];
    _subtitle = [UILabel new];
    _subtitle.textColor = SGRSecondary();
    _blend = [SGRQueueBlendView new];
    [_blend setInk:_subtitle.textColor];
    _blend.layoutMargins = UIEdgeInsetsMake(0, SGRPlayerSideMargin, 0, SGRPlayerSideMargin);
    // Its Clear is a plain button with its title only.
    UIButtonConfiguration *clear = [UIButtonConfiguration plainButtonConfiguration];
    clear.baseForegroundColor = SGRPrimary();
    _action = [UIButton buttonWithConfiguration:clear primaryAction:nil];
    _action.hidden = YES;
    [_action addTarget:self action:@selector(acted) forControlEvents:UIControlEventTouchUpInside];
    _autoplaySwitch = [SGRQueueAutoplaySwitch new];
    _autoplaySwitch.hidden = YES;
    [_autoplaySwitch.control addTarget:self action:@selector(autoplayToggled:) forControlEvents:UIControlEventValueChanged];
    for (UIView *view in @[_title, _subtitle, _blend, _action, _autoplaySwitch, _bar]) [self.contentView addSubview:view];
    [self takeFonts];
    return self;
}

- (void)acted {
    if (self.onAction) self.onAction();
}

- (void)autoplayToggled:(UISwitch *)sender {
    if (self.onAutoplay) self.onAutoplay(sender.on);
}

- (void)showAutoplay:(SGAutoplay)state {
    if (!_bar.hidden) [_bar showAutoplay:state];
    if (!_autoplaySwitch.hidden) [_autoplaySwitch.control setOn:state == SGAutoplayOn animated:YES];
}

- (void)setActionTitle:(NSString *)title {
    _action.hidden = !title.length;
    if (!title.length) return;
    UIButtonConfiguration *config = _action.configuration;
    config.title = title;
    _action.configuration = config;
    [self setNeedsLayout];
}

- (void)setAutoplaySwitchShown:(BOOL)shown on:(BOOL)on {
    _autoplaySwitch.hidden = !shown;
    if (shown) {
        _autoplaySwitch.control.onTintColor = SGRPlayerLitColor();
        if (_autoplaySwitch.control.on != on) _autoplaySwitch.control.on = on;
    }
    [self setNeedsLayout];
}

- (void)takeFonts {
    // Its title is Headline and the line under it Footnote, both capped at XXXL.
    _title.font = SGCategoryCappedFont(UIFontTextStyleHeadline, UIFontWeightBold, UIContentSizeCategoryExtraExtraExtraLarge);
    _subtitle.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraExtraExtraLarge);
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self takeFonts];
}

- (CGFloat)heightForWidth:(CGFloat)width {
    CGFloat inner = MAX(0, width - 2 * SGRPlayerSideMargin);
    UIView *trailing = nil;
    if (!_bar.hidden) trailing = _bar;
    else if (!_action.hidden) trailing = _action;
    else if (!_autoplaySwitch.hidden) trailing = _autoplaySwitch;
    CGSize size = [trailing sizeThatFits:CGSizeMake(inner / 2, CGFLOAT_MAX)];
    CGFloat reserved = trailing ? ceil(size.width) + kMusicHeadActionGap : 0;
    CGFloat textWidth = MAX(0, inner - reserved);
    CGFloat textHeight = ceil([_title sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    BOOL line = _subtitle.text.length > 0;
    CGFloat y = MAX(line ? kMusicHeadTopWithLine : kMusicHeadTop, ceil((size.height - textHeight) / 2));
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    [_bar applyRightToLeft:rtl];
    trailing.frame = CGRectMake(rtl ? SGRPlayerSideMargin : width - SGRPlayerSideMargin - ceil(size.width),
                                y + (textHeight - size.height) / 2, ceil(size.width), size.height);
    _title.frame = CGRectMake(SGRPlayerSideMargin + (rtl ? reserved : 0), y, textWidth, textHeight);
    y = MAX(CGRectGetMaxY(_title.frame), CGRectGetMaxY(trailing.frame));
    _subtitle.hidden = !line;
    if (line) {
        _subtitle.frame = CGRectMake(SGRPlayerSideMargin, y + kMusicHeadGap, inner, ceil(_subtitle.font.lineHeight));
        y = CGRectGetMaxY(_subtitle.frame) + kMusicHeadBottomWithLine;
    } else {
        y = MAX(y, CGRectGetMaxY(_title.frame) + kMusicHeadBottom);
    }
    _blend.hidden = !_blend.label.text.length;
    _blend.layoutMargins = UIEdgeInsetsMake(0, SGRPlayerSideMargin, 0, SGRPlayerSideMargin);
    _blend.frame = CGRectMake(0, y, width, _blend.hidden ? 0 : [_blend heightForWidth:width]);
    NSTextAlignment alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.textAlignment = _subtitle.textAlignment = alignment;
    return CGRectGetMaxY(_blend.frame);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self heightForWidth:self.bounds.size.width];
}

@end

// What a row shows, so a report that changed nothing in the list leaves it alone.
static NSArray<NSString *> *signatureOf(NSArray<SPTPlayerTrack *> *tracks) {
    NSMutableArray<NSString *> *signature = [NSMutableArray arrayWithCapacity:tracks.count];
    for (SPTPlayerTrack *track in tracks) {
        [signature addObject:[NSString stringWithFormat:@"%@\t%@\t%@\t%@\t%ld", trackIdentity(track), SGURIString(track.URI), track.trackTitle, track.artistName ?: @"", (long)trackBadge(track)]];
    }
    return signature;
}

#ifndef __IPHONE_17_0
// UIKit calls it from iOS 13 on (back-deployed); the iOS 16.5 SDK the tweak builds with does not declare it.
@interface UIViewController (SGRIsAppearing)
- (void)viewIsAppearing:(BOOL)animated;
@end
#endif

@interface SGRQueueCutMask : CAGradientLayer
@property (nonatomic) BOOL hasCut;
@property (nonatomic) CGFloat cutStart, cutEnd;
@end
@implementation SGRQueueCutMask
@end

@class SGRQueueToggle;

@interface SGRQueueAttachedTable : UITableView <SGLyricsPiPPinchExcluded>
@property (nonatomic, copy) void (^visibilityChanged)(void);
@end

@interface UITableView (SGRQueueMenuStyle)
- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration;
@end

@implementation SGRQueueAttachedTable
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.visibilityChanged) self.visibilityChanged();
}

- (void)setHidden:(BOOL)hidden {
    BOOL changed = self.hidden != hidden;
    [super setHidden:hidden];
    if (changed && self.visibilityChanged) self.visibilityChanged();
}

- (id)_contextMenuInteraction:(UIContextMenuInteraction *)interaction styleForMenuWithConfiguration:(UIContextMenuConfiguration *)configuration {
    return SGRMenuStyle([UITableView instancesRespondToSelector:_cmd] ? [super _contextMenuInteraction:interaction styleForMenuWithConfiguration:configuration] : nil, self);
}
@end

static BOOL queueViewIsVisible(UIView *view) {
    if (!view.window || !SGRArtworkAppIsActive()) return NO;
    for (; view; view = view.superview) {
        if (view.hidden) return NO;
    }
    return YES;
}

static BOOL queueGrip(UIView *view) {
    return [NSStringFromClass(view.class) containsString:@"Reorder"];
}

// A queue report can replace the touched cell before UIKit begins reordering it. Decide who owns the
// pull at touch-down, while the original grip is still known; UIKit still receives the grip's touches.
@interface SGRQueueGripTouch : UIGestureRecognizer
@end

@implementation SGRQueueGripTouch
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UIView *v = touches.anyObject.view; v && v != self.view; v = v.superview) {
        if (queueGrip(v)) {
            self.state = UIGestureRecognizerStateRecognized;
            return;
        }
    }
    self.state = UIGestureRecognizerStateFailed;
}

- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (other == ((UITableView *)self.view).panGestureRecognizer) return YES;
    return [other isKindOfClass:UIPanGestureRecognizer.class] && other.view &&
        [self.view.superview isDescendantOfView:other.view];
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
@end

#import "Redesigned/Player/PlayerPan.h"

@interface SGRQueuePlayerPanBoundary : UIGestureRecognizer
@end
@implementation SGRQueuePlayerPanBoundary
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.state = UIGestureRecognizerStateRecognized;
}

- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return SGRPlayerAncestorPan(self.view, other);
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
@end

// The Music app's queue table: gripping a song's reorder control starts a drag at once rather than waiting through
// UIScrollView's 150 ms touch delay (where a quick drag on iPad or inside Spotify's outer player scroll view turned
// into scrolling instead of moving the row), while drags starting on the toggles or Clear still scroll the list.
@interface SGRQueueTableView : SGRQueueAttachedTable
@property(nonatomic, copy) dispatch_block_t beforeReload;
@end

@implementation SGRQueueTableView {
    NSHashTable<UIScrollView *> *_outerDelays;
}

- (instancetype)initWithFrame:(CGRect)frame style:(UITableViewStyle)style {
    if (!(self = [super initWithFrame:frame style:style])) return nil;
    self.delaysContentTouches = NO;
    self.alwaysBounceVertical = YES;
    self.dragInteractionEnabled = NO;
    SGRQueueGripTouch *grip = [[SGRQueueGripTouch alloc] initWithTarget:nil action:nil];
    grip.cancelsTouchesInView = NO;
    grip.delaysTouchesEnded = NO;
    [self addGestureRecognizer:grip];
    SGRQueuePlayerPanBoundary *boundary = [[SGRQueuePlayerPanBoundary alloc] initWithTarget:nil action:nil];
    boundary.cancelsTouchesInView = NO;
    boundary.delaysTouchesEnded = NO;
    [self addGestureRecognizer:boundary];
    return self;
}

- (void)reloadData {
    if (_beforeReload) _beforeReload();
    [super reloadData];
}

- (void)dealloc {
    [self restoreOuterDelays];
}

- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    if ([view isKindOfClass:UIButton.class] || [view isKindOfClass:NSClassFromString(@"SGRQueueToggle")]) return YES;
    return [super touchesShouldCancelInContentView:view];
}

- (void)restoreOuterDelays {
    for (UIScrollView *scroll in _outerDelays) scroll.delaysContentTouches = YES;
    [_outerDelays removeAllObjects];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self restoreOuterDelays];
    if (!self.window) return;
    if (!_outerDelays) _outerDelays = [NSHashTable weakObjectsHashTable];
    for (UIView *v = self.superview; v; v = v.superview) {
        if (![v isKindOfClass:UIScrollView.class]) continue;
        UIScrollView *scroll = (UIScrollView *)v;
        if (!scroll.delaysContentTouches) continue;
        scroll.delaysContentTouches = NO;
        [_outerDelays addObject:scroll];
    }
}

@end
