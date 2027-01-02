// Presentation views for Native Queue History: header, track rows, explicit badge,
// fade-clip mask, and tableHeaderView container.
// Uses UIColor.clearColor surfaces so #121212, AMOLED #000000, and iOS 26 glass sheet show through.
#import "SGNativeQueueHistoryPrivate.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Native/Appearance/Appearance.h"
#import "Shared/Player/PlayerState.h"

const CGFloat SGNativeQueueHistoryRowHeight = 64.0;
const CGFloat SGNativeQueueHistoryHeaderHeight = 44.0;
const CGFloat SGNativeQueueHistoryDividerHeight = 16.0;
const CGFloat SGNativeQueueHistorySnapDistance = 200.0;
const CGFloat SGNativeQueueHistoryPinFade = 8.0;

static const CGFloat kCoverSide = 48.0;
static const CGFloat kCoverCornerRadius = 4.0;
static const CGFloat kHorizontalMargin = 16.0;
static const CGFloat kCoverTextGap = 12.0;
static const CGFloat kBadgeHeight = 14.0;
static const CGFloat kBadgeGap = 6.0;
static const CGFloat kRowVerticalPadding = 16.0;
static const NSUInteger kMaxPooledRows = 10;
static const void *kCutMaskHiddenKey = &kCutMaskHiddenKey;

static BOOL darkerColorsEnabled(UITraitCollection * _Nullable traits) {
    if (UIAccessibilityDarkerSystemColorsEnabled()) return YES;
    return traits && traits.accessibilityContrast == UIAccessibilityContrastHigh;
}

static UITraitCollection *cappedTraitCollection(UITraitCollection * _Nullable traits) {
    UITraitCollection *base = traits ?: UITraitCollection.currentTraitCollection;
    UIContentSizeCategory category = base.preferredContentSizeCategory;
    if (category &&
        UIContentSizeCategoryCompareToCategory(category, UIContentSizeCategoryAccessibilityMedium) == NSOrderedDescending) {
        return [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryAccessibilityMedium];
    }
    return base;
}

static UIFont *spotifyQueueFont(CGFloat size, BOOL bold, UIFontTextStyle style, UITraitCollection * _Nullable traits) {
    NSString *name = bold ? @"SpotifyMixUI-Bold" : @"SpotifyMixUI-Regular";
    UIFont *base = [UIFont fontWithName:name size:size];
    if (!base) base = [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
    UIFontMetrics *metrics = [UIFontMetrics metricsForTextStyle:style];
    return [metrics scaledFontForFont:base compatibleWithTraitCollection:cappedTraitCollection(traits)];
}

static UIFont *spotifyBadgeFont(UITraitCollection * _Nullable traits) {
    UIFont *base = [UIFont systemFontOfSize:9.0 weight:UIFontWeightBold];
    UIFontMetrics *metrics = [UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption2];
    return [metrics scaledFontForFont:base compatibleWithTraitCollection:cappedTraitCollection(traits)];
}

static UIColor *spotifySecondaryColorForTraits(UITraitCollection * _Nullable traits) {
    if (darkerColorsEnabled(traits)) {
        return [UIColor colorWithWhite:0xDC / 255.0 alpha:1.0];
    }
    return [UIColor colorWithRed:0xB3 / 255.0 green:0xB3 / 255.0 blue:0xB3 / 255.0 alpha:1.0];
}

static UIColor *spotifyHighlightColorForTraits(UITraitCollection * _Nullable traits) {
    return [UIColor colorWithWhite:1.0 alpha:darkerColorsEnabled(traits) ? 0.16 : 0.06];
}

static UIColor *spotifyDividerColorForTraits(UITraitCollection * _Nullable traits) {
    return [UIColor colorWithWhite:1.0 alpha:darkerColorsEnabled(traits) ? 0.24 : 0.10];
}

static UIColor *spotifyBadgeInkColor(void) {
    return [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1.0];
}

static UIImage *placeholderCover(BOOL highContrast) {
    static UIImage *normalPlaceholder;
    static UIImage *highContrastPlaceholder;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize size = CGSizeMake(kCoverSide, kCoverSide);
        normalPlaceholder = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:1.0 alpha:0.12] setFill];
            UIRectFill((CGRect){CGPointZero, size});
        }];
        highContrastPlaceholder = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:1.0 alpha:0.22] setFill];
            UIRectFill((CGRect){CGPointZero, size});
        }];
    });
    return highContrast ? highContrastPlaceholder : normalPlaceholder;
}

static NSString * _Nullable explicitAccessibilityDescriptor(SGNativeQueueExplicitKind kind) {
    switch (kind) {
        case SGNativeQueueExplicit19:
            return @"19+";
        case SGNativeQueueExplicitE:
            return @"Explicit";
        case SGNativeQueueExplicitNone:
            return nil;
    }
}

SGNativeQueueExplicitKind SGNativeQueueHistoryExplicitKindForTrack(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if (![metadata isKindOfClass:NSDictionary.class]) return SGNativeQueueExplicitNone;
    if ([[metadata[@"is_19_plus"] description] isEqualToString:@"true"]) return SGNativeQueueExplicit19;
    if ([[metadata[@"is_explicit"] description] isEqualToString:@"true"]) return SGNativeQueueExplicitE;
    return SGNativeQueueExplicitNone;
}

BOOL SGNativeQueueHistoryIsEpisodeURI(NSString * _Nullable uri) {
    return [uri hasPrefix:@"spotify:episode:"];
}

NSString * _Nullable SGNativeQueueHistoryEpisodeShowURI(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class]
        ? track.metadata : nil;
    NSString *show = SGURIString(metadata[@"album_uri"]);
    return [show hasPrefix:@"spotify:show:"] ? show : nil;
}

NSString * _Nullable SGNativeQueueHistoryEpisodeShowName(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class]
        ? track.metadata : nil;
    id name = metadata[@"album_title"];
    return [name isKindOfClass:NSString.class] && [name length] ? name : nil;
}

UIImage *SGNativeQueueHistoryPlaceholderCover(void) {
    return placeholderCover(UIAccessibilityDarkerSystemColorsEnabled());
}

#pragma mark - Pinned header fade mask

@implementation SGNativeQueueHistoryCutMask
@end

static void restoreCutMaskVisibilityIfNeeded(UIView *view) {
    if ([objc_getAssociatedObject(view, kCutMaskHiddenKey) boolValue]) {
        objc_setAssociatedObject(view, kCutMaskHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.alpha = 1.0;
        view.accessibilityElementsHidden = NO;
    }
}

void SGNativeQueueHistoryClearCutMask(UIView *view) {
    if ([view.layer.mask isKindOfClass:SGNativeQueueHistoryCutMask.class]) {
        view.layer.mask = nil;
    }
    restoreCutMaskVisibilityIfNeeded(view);
}

BOOL SGNativeQueueHistoryApplyCutMaskReturningMasked(UIView *view, UITableView *tableView, CGFloat cutInViewport) {
    CGFloat topOfVisible = tableView.contentOffset.y + tableView.adjustedContentInset.top;
    CGFloat topInViewport = CGRectGetMinY([tableView convertRect:view.bounds fromView:view]) - topOfVisible;
    CGFloat hidden = cutInViewport - topInViewport;
    if (cutInViewport <= 0.0 || hidden <= -SGNativeQueueHistoryPinFade) {
        SGNativeQueueHistoryClearCutMask(view);
        return NO;
    }
    CGFloat height = MAX(1.0, view.bounds.size.height);
    if (hidden >= height + SGNativeQueueHistoryPinFade) {
        if ([view.layer.mask isKindOfClass:SGNativeQueueHistoryCutMask.class]) {
            view.layer.mask = nil;
        }
        objc_setAssociatedObject(view, kCutMaskHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.alpha = 0.0;
        view.accessibilityElementsHidden = YES;
        return YES;
    }
    if (view.layer.mask && ![view.layer.mask isKindOfClass:SGNativeQueueHistoryCutMask.class]) return NO;
    if ([objc_getAssociatedObject(view, kCutMaskHiddenKey) boolValue]) {
        view.alpha = 1.0;
        if (hidden < height) {
            objc_setAssociatedObject(view, kCutMaskHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.accessibilityElementsHidden = NO;
        }
    } else if (hidden >= height) {
        objc_setAssociatedObject(view, kCutMaskHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.accessibilityElementsHidden = YES;
    }
    SGNativeQueueHistoryCutMask *mask = (SGNativeQueueHistoryCutMask *)view.layer.mask;
    if (!mask) {
        mask = [SGNativeQueueHistoryCutMask layer];
        mask.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
        view.layer.mask = mask;
    }
    CGRect bounds = view.bounds;
    if (!CGRectEqualToRect(mask.frame, bounds)) mask.frame = bounds;
    CGFloat start = MAX(0.0, MIN(1.0, (hidden - SGNativeQueueHistoryPinFade) / height));
    CGFloat end = MAX(0.0, MIN(1.0, hidden / height));
    if (!mask.hasCut || fabs(mask.cutStart - start) > 0.0005 || fabs(mask.cutEnd - end) > 0.0005) {
        mask.cutStart = start;
        mask.cutEnd = end;
        mask.hasCut = YES;
        mask.locations = @[@(start), @(end)];
    }
    return YES;
}

void SGNativeQueueHistoryApplyCutMask(UIView *view, UITableView *tableView, CGFloat cutInViewport) {
    (void)SGNativeQueueHistoryApplyCutMaskReturningMasked(view, tableView, cutInViewport);
}

#pragma mark - Header ("History" + "Clear")

@implementation SGNativeQueueHistoryHeaderView {
    UIFont *_clearFont;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.accessibilityIdentifier = @"retrine-native-queue-history-header";

    _titleLabel = [UILabel new];
    _titleLabel.text = SGL(@"settings.player.queue.history", @"History");
    _titleLabel.font = spotifyQueueFont(16.0, YES, UIFontTextStyleHeadline, self.traitCollection);
    _titleLabel.adjustsFontForContentSizeCategory = YES;
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.textAlignment = NSTextAlignmentNatural;
    _titleLabel.numberOfLines = 1;
    _titleLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    [self addSubview:_titleLabel];

    _clearFont = spotifyQueueFont(14.0, YES, UIFontTextStyleSubheadline, self.traitCollection);
    _clearButton = [UIButton buttonWithConfiguration:[self makeClearButtonConfiguration] primaryAction:nil];
    _clearButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    _clearButton.accessibilityIdentifier = @"retrine-native-queue-history-clear";
    [_clearButton addTarget:self action:@selector(clearTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_clearButton];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleContrastChange)
                                               name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification
                                             object:nil];
    if (@available(iOS 17.0, *)) {
        [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitAccessibilityContrast.class]
                          withHandler:^(__kindof id<UITraitEnvironment> env, UITraitCollection *previousTraitCollection) {
            (void)previousTraitCollection;
            [(SGNativeQueueHistoryHeaderView *)env refreshForContentSizeCategory];
        }];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UIButtonConfiguration *)makeClearButtonConfiguration {
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.title = SGL(@"settings.player.queue.clear", @"Clear");
    config.baseForegroundColor = spotifySecondaryColorForTraits(self.traitCollection);
    config.contentInsets = NSDirectionalEdgeInsetsMake(0, 8, 0, 0);
    config.titleLineBreakMode = NSLineBreakByTruncatingTail;
    UIFont *font = _clearFont ?: spotifyQueueFont(14.0, YES, UIFontTextStyleSubheadline, self.traitCollection);
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = [incoming mutableCopy];
        attrs[NSFontAttributeName] = font;
        return attrs;
    };
    return config;
}

- (void)handleContrastChange {
    if (NSThread.isMainThread) [self refreshForContentSizeCategory];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self refreshForContentSizeCategory]; });
}

- (void)refreshForContentSizeCategory {
    _titleLabel.font = spotifyQueueFont(16.0, YES, UIFontTextStyleHeadline, self.traitCollection);
    _clearFont = spotifyQueueFont(14.0, YES, UIFontTextStyleSubheadline, self.traitCollection);
    _clearButton.configuration = [self makeClearButtonConfiguration];
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 17.0, *)) return;
    if (!previousTraitCollection ||
        ![previousTraitCollection.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory] ||
        previousTraitCollection.accessibilityContrast != self.traitCollection.accessibilityContrast) {
        [self refreshForContentSizeCategory];
    }
}

- (void)clearTapped:(UIButton *)sender {
    if (self.onClear) self.onClear(sender);
}

- (CGFloat)preferredHeight {
    CGFloat titleH = ceil(_titleLabel.font.lineHeight) + 20.0;
    CGFloat clearH = MAX(44.0, ceil((_clearFont ?: _titleLabel.font).lineHeight) + 16.0);
    return MAX(SGNativeQueueHistoryHeaderHeight, MAX(titleH, clearH));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    CGFloat innerWidth = MAX(0.0, width - 2.0 * kHorizontalMargin);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;

    CGSize clearSize = [_clearButton sizeThatFits:CGSizeMake(innerWidth * 0.5, height)];
    CGFloat clearWidth = MIN(floor(innerWidth * 0.5), MAX(44.0, ceil(clearSize.width)));
    CGFloat clearHeight = MAX(44.0, MIN(height, ceil(clearSize.height)));
    CGFloat clearX = rtl ? kHorizontalMargin : (width - kHorizontalMargin - clearWidth);
    _clearButton.frame = CGRectMake(clearX, round((height - clearHeight) * 0.5), clearWidth, clearHeight);

    CGFloat titleGap = 8.0;
    CGFloat titleHeight = ceil(_titleLabel.font.lineHeight);
    CGFloat titleWidth = MAX(0.0, innerWidth - clearWidth - titleGap);
    CGFloat titleX = rtl ? (kHorizontalMargin + clearWidth + titleGap) : kHorizontalMargin;
    _titleLabel.frame = CGRectMake(titleX, round((height - titleHeight) * 0.5), titleWidth, titleHeight);
}

@end

#pragma mark - Track row

@implementation SGNativeQueueHistoryRowView {
    UILabel *_explicitLabel;
    SGNativeQueueExplicitKind _explicitKind;
    UIContextMenuInteraction *_menuInteraction;
    BOOL _usesPlaceholder;
}

+ (CGFloat)preferredRowHeight {
    return [self preferredRowHeightForTraitCollection:nil];
}

+ (CGFloat)preferredRowHeightForTraitCollection:(nullable UITraitCollection *)traits {
    UIFont *titleFont = spotifyQueueFont(16.0, NO, UIFontTextStyleBody, traits);
    UIFont *artistFont = spotifyQueueFont(14.0, NO, UIFontTextStyleSubheadline, traits);
    UIFont *badgeFont = spotifyBadgeFont(traits);
    CGFloat badgeHeight = MAX(kBadgeHeight, ceil(badgeFont.lineHeight));
    CGFloat contentHeight = ceil(titleFont.lineHeight) + 2.0 + MAX(ceil(artistFont.lineHeight), badgeHeight);
    return MAX(SGNativeQueueHistoryRowHeight, contentHeight + kRowVerticalPadding);
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = YES;
    self.accessibilityIdentifier = @"retrine-native-queue-history-row";

    _usesPlaceholder = YES;
    _coverView = [UIImageView new];
    _coverView.contentMode = UIViewContentModeScaleAspectFill;
    _coverView.clipsToBounds = YES;
    _coverView.layer.cornerRadius = kCoverCornerRadius;
    _coverView.image = placeholderCover(darkerColorsEnabled(self.traitCollection));
    _coverView.userInteractionEnabled = NO;
    [self addSubview:_coverView];

    _titleLabel = [UILabel new];
    _titleLabel.font = spotifyQueueFont(16.0, NO, UIFontTextStyleBody, self.traitCollection);
    _titleLabel.adjustsFontForContentSizeCategory = YES;
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.textAlignment = NSTextAlignmentNatural;
    _titleLabel.numberOfLines = 1;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _titleLabel.userInteractionEnabled = NO;
    [self addSubview:_titleLabel];

    _explicitBadgeView = [UIView new];
    _explicitBadgeView.backgroundColor = spotifySecondaryColorForTraits(self.traitCollection);
    _explicitBadgeView.layer.cornerRadius = 2.0;
    _explicitBadgeView.clipsToBounds = YES;
    _explicitBadgeView.hidden = YES;
    _explicitBadgeView.userInteractionEnabled = NO;
    _explicitBadgeView.isAccessibilityElement = NO;
    _explicitBadgeView.accessibilityIdentifier = @"retrine-native-queue-explicit-badge";

    _explicitLabel = [UILabel new];
    _explicitLabel.font = spotifyBadgeFont(self.traitCollection);
    _explicitLabel.adjustsFontForContentSizeCategory = YES;
    _explicitLabel.textColor = spotifyBadgeInkColor();
    _explicitLabel.textAlignment = NSTextAlignmentCenter;
    _explicitLabel.userInteractionEnabled = NO;
    [_explicitBadgeView addSubview:_explicitLabel];
    [self addSubview:_explicitBadgeView];

    _artistLabel = [UILabel new];
    _artistLabel.font = spotifyQueueFont(14.0, NO, UIFontTextStyleSubheadline, self.traitCollection);
    _artistLabel.adjustsFontForContentSizeCategory = YES;
    _artistLabel.textColor = spotifySecondaryColorForTraits(self.traitCollection);
    _artistLabel.textAlignment = NSTextAlignmentNatural;
    _artistLabel.numberOfLines = 1;
    _artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _artistLabel.userInteractionEnabled = NO;
    [self addSubview:_artistLabel];

    [self addTarget:self action:@selector(handleTouchUpInside) forControlEvents:UIControlEventTouchUpInside];

    _menuInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
    [self addInteraction:_menuInteraction];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleContrastChange)
                                               name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification
                                             object:nil];
    if (@available(iOS 17.0, *)) {
        [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitAccessibilityContrast.class]
                          withHandler:^(__kindof id<UITraitEnvironment> env, UITraitCollection *previousTraitCollection) {
            (void)previousTraitCollection;
            [(SGNativeQueueHistoryRowView *)env refreshForContentSizeCategory];
        }];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (BOOL)usesPlaceholder {
    return _usesPlaceholder;
}

- (CGFloat)preferredRowHeight {
    return [[self class] preferredRowHeightForTraitCollection:self.traitCollection];
}

- (void)handleContrastChange {
    if (NSThread.isMainThread) [self refreshForContentSizeCategory];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self refreshForContentSizeCategory]; });
}

- (void)refreshForContentSizeCategory {
    _titleLabel.font = spotifyQueueFont(16.0, NO, UIFontTextStyleBody, self.traitCollection);
    _artistLabel.font = spotifyQueueFont(14.0, NO, UIFontTextStyleSubheadline, self.traitCollection);
    _explicitLabel.font = spotifyBadgeFont(self.traitCollection);
    UIColor *secondary = spotifySecondaryColorForTraits(self.traitCollection);
    _artistLabel.textColor = secondary;
    _explicitBadgeView.backgroundColor = secondary;
    if (_usesPlaceholder) {
        _coverView.image = placeholderCover(darkerColorsEnabled(self.traitCollection));
    }
    if (self.highlighted) {
        self.backgroundColor = spotifyHighlightColorForTraits(self.traitCollection);
    }
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 17.0, *)) return;
    if (!previousTraitCollection ||
        ![previousTraitCollection.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory] ||
        previousTraitCollection.accessibilityContrast != self.traitCollection.accessibilityContrast) {
        [self refreshForContentSizeCategory];
    }
}

- (void)handleTouchUpInside {
    SPTPlayerTrack *track = self.track;
    if (track && self.onTap) self.onTap(track);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? spotifyHighlightColorForTraits(self.traitCollection) : UIColor.clearColor;
}

- (void)configureWithTrack:(SPTPlayerTrack *)track
                     title:(nullable NSString *)title
                    artist:(nullable NSString *)artist
              explicitKind:(SGNativeQueueExplicitKind)explicitKind
                  playable:(BOOL)playable
                     cover:(nullable UIImage *)cover {
    self.track = track;
    NSString *nextTitle = title ?: @"";
    NSString *nextArtist = artist ?: @"";
    BOOL layoutChanged = ![_titleLabel.text ?: @"" isEqualToString:nextTitle] ||
                         ![_artistLabel.text ?: @"" isEqualToString:nextArtist] ||
                         _explicitKind != explicitKind;
    if (![_titleLabel.text ?: @"" isEqualToString:nextTitle]) _titleLabel.text = nextTitle;
    if (![_artistLabel.text ?: @"" isEqualToString:nextArtist]) _artistLabel.text = nextArtist;
    _explicitKind = explicitKind;

    [self setCoverImage:cover];

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (nextTitle.length) [parts addObject:nextTitle];
    if (nextArtist.length) [parts addObject:nextArtist];
    NSString *explicitDescriptor = explicitAccessibilityDescriptor(explicitKind);
    if (explicitDescriptor.length) [parts addObject:explicitDescriptor];
    self.accessibilityLabel = parts.count ? [parts componentsJoinedByString:@", "] : @"";
    self.accessibilityTraits = playable ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;

    if ([self updateExplicitVisibility]) layoutChanged = YES;
    if (layoutChanged) [self setNeedsLayout];
}

- (void)setCoverImage:(nullable UIImage *)image {
    if (image) {
        _usesPlaceholder = NO;
        if (_coverView.image != image) _coverView.image = image;
    } else {
        UIImage *placeholder = placeholderCover(darkerColorsEnabled(self.traitCollection));
        _usesPlaceholder = YES;
        if (_coverView.image != placeholder) _coverView.image = placeholder;
    }
}

- (BOOL)updateExplicitVisibility {
    BOOL show = _explicitKind != SGNativeQueueExplicitNone && !SGFlag(SGKeyHideExplicit, NO);
    BOOL changed = (_explicitBadgeView.hidden == show);
    _explicitBadgeView.hidden = !show;
    if (show) {
        NSString *glyph = _explicitKind == SGNativeQueueExplicit19 ? @"19" : @"E";
        if (![_explicitLabel.text isEqualToString:glyph]) {
            _explicitLabel.text = glyph;
            changed = YES;
        }
    }
    return changed;
}

- (void)refreshExplicitVisibility {
    if ([self updateExplicitVisibility]) {
        [self setNeedsLayout];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;

    CGFloat coverX = rtl ? (width - kHorizontalMargin - kCoverSide) : kHorizontalMargin;
    CGFloat coverY = round((height - kCoverSide) * 0.5);
    _coverView.frame = CGRectMake(coverX, coverY, kCoverSide, kCoverSide);

    CGFloat textStart = kHorizontalMargin + kCoverSide + kCoverTextGap;
    CGFloat textWidth = MAX(0.0, width - textStart - kHorizontalMargin);
    CGFloat textX = rtl ? kHorizontalMargin : textStart;

    CGFloat titleHeight = ceil(_titleLabel.font.lineHeight);
    CGFloat artistHeight = ceil(_artistLabel.font.lineHeight);
    CGFloat badgeHeight = MAX(kBadgeHeight, ceil(_explicitLabel.font.lineHeight));
    BOOL hasSubtitle = _artistLabel.text.length > 0 || !_explicitBadgeView.hidden;
    CGFloat lineGap = hasSubtitle ? 2.0 : 0.0;
    CGFloat subRowHeight = MAX(artistHeight, badgeHeight);
    CGFloat totalTextHeight = titleHeight + (hasSubtitle ? (lineGap + subRowHeight) : 0.0);
    CGFloat textTop = round((height - totalTextHeight) * 0.5);

    _titleLabel.frame = CGRectMake(textX, textTop, textWidth, titleHeight);

    CGFloat subRowY = CGRectGetMaxY(_titleLabel.frame) + lineGap;
    if (!_explicitBadgeView.hidden) {
        CGFloat badgeScale = badgeHeight / kBadgeHeight;
        CGFloat badgeWidth = ceil((_explicitKind == SGNativeQueueExplicit19 ? 16.0 : 14.0) * badgeScale);
        CGFloat badgeX = rtl ? (textX + textWidth - badgeWidth) : textX;
        CGFloat badgeY = subRowY + round((subRowHeight - badgeHeight) * 0.5);
        _explicitBadgeView.frame = CGRectMake(badgeX, badgeY, badgeWidth, badgeHeight);
        _explicitLabel.frame = _explicitBadgeView.bounds;

        CGFloat artistWidth = MAX(0.0, textWidth - badgeWidth - kBadgeGap);
        CGFloat artistX = rtl ? textX : (textX + badgeWidth + kBadgeGap);
        _artistLabel.frame = CGRectMake(artistX, subRowY + round((subRowHeight - artistHeight) * 0.5), artistWidth, artistHeight);
    } else {
        _artistLabel.frame = CGRectMake(textX, subRowY + round((subRowHeight - artistHeight) * 0.5), textWidth, artistHeight);
    }
}

- (nullable NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions {
    if (!self.menuProvider) return nil;
    NSArray<NSArray<UIAction *> *> *groups = self.menuProvider(self);
    if (!groups.count) return nil;
    NSMutableArray<UIAccessibilityCustomAction *> *actions = [NSMutableArray array];
    for (NSArray<UIAction *> *group in groups) {
        for (UIAction *action in group) {
            [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:action.title
                                                                 actionHandler:^BOOL(UIAccessibilityCustomAction *custom) {
                [action performWithSender:nil target:nil];
                return YES;
            }]];
        }
    }
    return actions.count ? actions : nil;
}

#pragma mark - UIContextMenuInteractionDelegate

- (nullable UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                                 configurationForMenuAtLocation:(CGPoint)location {
    if (!self.menuProvider) return nil;
    NSArray<NSArray<UIAction *> *> *groups = self.menuProvider(self);
    if (!groups.count) return nil;
    self.highlighted = NO;
    NSMutableArray<UIMenu *> *menus = [NSMutableArray arrayWithCapacity:groups.count];
    for (NSArray<UIAction *> *items in groups) {
        [menus addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items]];
    }
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                   previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        return [UIMenu menuWithChildren:menus];
    }];
}

@end

#pragma mark - Container (tableHeaderView)

@implementation SGNativeQueueHistoryContainerView {
    NSMutableArray<SGNativeQueueHistoryRowView *> *_rows;
    NSMutableArray<SGNativeQueueHistoryRowView *> *_rowPool;
    BOOL _hasConfigured;
    NSUInteger _lastRowCount;
    CGFloat _lastSlotHeight;
    CGFloat _lastWidth;
    CGFloat _lastHeaderHeight;
    CGFloat _lastRowHeight;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.accessibilityIdentifier = @"retrine-native-queue-history-container";
    _rows = [NSMutableArray array];
    _rowPool = [NSMutableArray array];
    _rowHeight = [SGNativeQueueHistoryRowView preferredRowHeightForTraitCollection:self.traitCollection];

    _inlineHeader = [SGNativeQueueHistoryHeaderView new];
    [self addSubview:_inlineHeader];

    _dividerView = [UIView new];
    _dividerView.backgroundColor = spotifyDividerColorForTraits(self.traitCollection);
    _dividerView.userInteractionEnabled = NO;
    [self addSubview:_dividerView];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(handleContrastChange)
                                               name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification
                                             object:nil];
    if (@available(iOS 17.0, *)) {
        [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitAccessibilityContrast.class]
                          withHandler:^(__kindof id<UITraitEnvironment> env, UITraitCollection *previousTraitCollection) {
            (void)previousTraitCollection;
            [(SGNativeQueueHistoryContainerView *)env refreshForContentSizeCategory];
        }];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)handleContrastChange {
    if (NSThread.isMainThread) [self refreshForContentSizeCategory];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self refreshForContentSizeCategory]; });
}

- (void)refreshForContentSizeCategory {
    _dividerView.backgroundColor = spotifyDividerColorForTraits(self.traitCollection);
    [_inlineHeader refreshForContentSizeCategory];
    for (SGNativeQueueHistoryRowView *row in _rows) {
        [row refreshForContentSizeCategory];
    }
    for (SGNativeQueueHistoryRowView *row in _rowPool) {
        [row refreshForContentSizeCategory];
    }
    CGFloat nextRowHeight = [SGNativeQueueHistoryRowView preferredRowHeightForTraitCollection:self.traitCollection];
    CGFloat nextHeaderHeight = [_inlineHeader preferredHeight];
    if (_hasConfigured &&
        (fabs(nextRowHeight - _lastRowHeight) > 0.5 || fabs(nextHeaderHeight - _lastHeaderHeight) > 0.5)) {
        [self configureWithRowCount:_lastRowCount nowPlayingSlotHeight:_lastSlotHeight width:_lastWidth];
    } else {
        _rowHeight = nextRowHeight;
        [self setNeedsLayout];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 17.0, *)) return;
    if (!previousTraitCollection ||
        ![previousTraitCollection.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory] ||
        previousTraitCollection.accessibilityContrast != self.traitCollection.accessibilityContrast) {
        [self refreshForContentSizeCategory];
    }
}

- (NSArray<SGNativeQueueHistoryRowView *> *)rowViews {
    return [_rows copy];
}

- (void)configureWithRowCount:(NSUInteger)rowCount
         nowPlayingSlotHeight:(CGFloat)slotHeight
                        width:(CGFloat)width {
    NSUInteger clampedCount = MIN(rowCount, SGQueueHistoryMaxRows);
    CGFloat clampedSlot = MAX(0.0, slotHeight);
    CGFloat clampedWidth = MAX(0.0, width);
    CGFloat headerH = [_inlineHeader preferredHeight];
    CGFloat rowH = [SGNativeQueueHistoryRowView preferredRowHeightForTraitCollection:self.traitCollection];

    if (_hasConfigured &&
        _lastRowCount == clampedCount &&
        fabs(_lastSlotHeight - clampedSlot) < 0.5 &&
        fabs(_lastWidth - clampedWidth) < 0.5 &&
        fabs(_lastHeaderHeight - headerH) < 0.5 &&
        fabs(_lastRowHeight - rowH) < 0.5) {
        return;
    }

    while (_rows.count < clampedCount) {
        SGNativeQueueHistoryRowView *row = _rowPool.lastObject;
        if (row) {
            [_rowPool removeLastObject];
            row.hidden = NO;
        } else {
            row = [SGNativeQueueHistoryRowView new];
            [self addSubview:row];
        }
        [_rows addObject:row];
    }
    while (_rows.count > clampedCount) {
        SGNativeQueueHistoryRowView *last = _rows.lastObject;
        [_rows removeLastObject];
        SGNativeQueueHistoryClearCutMask(last);
        last.track = nil;
        last.onTap = nil;
        last.menuProvider = nil;
        last.highlighted = NO;
        [last setCoverImage:nil];
        if (_rowPool.count < kMaxPooledRows) {
            last.hidden = YES;
            [_rowPool addObject:last];
        } else {
            [last removeFromSuperview];
        }
    }

    _hasConfigured = YES;
    _lastRowCount = clampedCount;
    _lastSlotHeight = clampedSlot;
    _lastWidth = clampedWidth;
    _lastHeaderHeight = headerH;
    _lastRowHeight = rowH;
    _rowHeight = rowH;
    _nowPlayingSlotHeight = clampedSlot;
    _historyHeight = headerH + (CGFloat)clampedCount * rowH + SGNativeQueueHistoryDividerHeight;
    _totalHeight = _historyHeight + _nowPlayingSlotHeight;
    CGRect target = CGRectMake(0.0, 0.0, clampedWidth, _totalHeight);
    if (!CGRectEqualToRect(self.frame, target)) self.frame = target;
    [self setNeedsLayout];
    [self layoutIfNeeded];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat headerH = [_inlineHeader preferredHeight];
    CGFloat rowH = _rowHeight > 0.0 ? _rowHeight : [SGNativeQueueHistoryRowView preferredRowHeightForTraitCollection:self.traitCollection];
    _inlineHeader.frame = CGRectMake(0.0, 0.0, width, headerH);

    CGFloat y = headerH;
    for (SGNativeQueueHistoryRowView *row in _rows) {
        row.frame = CGRectMake(0.0, y, width, rowH);
        y += rowH;
    }

    CGFloat scale = self.traitCollection.displayScale ?: UIScreen.mainScreen.scale;
    CGFloat hairline = 1.0 / MAX(1.0, scale);
    CGFloat dividerY = y + round((SGNativeQueueHistoryDividerHeight - hairline) * 0.5);
    _dividerView.frame = CGRectMake(kHorizontalMargin, dividerY, MAX(0.0, width - 2.0 * kHorizontalMargin), hairline);
}

// Pass touches in the transparent Now Playing spacer (and empty margins) through to tableView / siblings.
- (nullable UIView *)hitTest:(CGPoint)point withEvent:(nullable UIEvent *)event {
    if (point.y >= _historyHeight) return nil;
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end
