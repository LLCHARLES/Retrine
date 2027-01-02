// Grouped translucent glass category card (Playlists, Artists, Albums, Songs, Downloads) and bold
// 'Recently added' section header placed above the root Your Library list.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Library.h"
#import "SGRLibraryCategoryCard.h"
#import <objc/runtime.h>

static const CGFloat kCardCornerRadius = 24.0;
static const CGFloat kCardTopGap = 12.0;
static const CGFloat kSectionTopGap = 24.0;
static const CGFloat kSectionBottomGap = 8.0;
static const CGFloat kRowPadX = 18.0;
static const CGFloat kIconBoxSide = 24.0;
static const CGFloat kIconTitleGap = 14.0;
static const CGFloat kChevronSide = 14.0;
static const CGFloat kTitleChevronGap = 10.0;
static const CGFloat kClearPadX = 12.0;
static const CGFloat kClearHeight = 28.0;

static char kCategoryHeaderKey;
static char kCardGlassConfiguredKey;

static NSString *categoryLocalizedTitle(SGRLibraryCategory category) {
    switch (category) {
        case SGRLibraryCategoryPlaylists: return SGL(@"library.category.playlists", @"Playlists");
        case SGRLibraryCategoryArtists: return SGL(@"library.category.artists", @"Artists");
        case SGRLibraryCategoryAlbums: return SGL(@"library.category.albums", @"Albums");
        case SGRLibraryCategorySongs: return SGL(@"library.category.songs", @"Songs");
        case SGRLibraryCategoryDownloads: return SGL(@"library.category.downloads", @"Downloads");
    }
    return @"";
}

@interface SGRLibraryCategoryRowControl : UIButton
@property (nonatomic, readonly) SGRLibraryCategory category;
@property (nonatomic, readonly) UIImageView *iconView;
@property (nonatomic, readonly) UILabel *rowTitleLabel;
@property (nonatomic, readonly) UIImageView *chevronView;
@property (nonatomic, readonly) CALayer *separatorLayer;
@property (nonatomic) BOOL activeCategory;
@property (nonatomic) BOOL showsSeparator;
@end

@implementation SGRLibraryCategoryRowControl {
    UIView *_washView;
}

- (instancetype)initWithCategory:(SGRLibraryCategory)category showsSeparator:(BOOL)showsSeparator {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _category = category;
    _showsSeparator = showsSeparator;
    self.clipsToBounds = YES;
    self.accessibilityIdentifier = [NSString stringWithFormat:@"SGR.Library.Category.%@", SGRLibraryCategoryIdentifier(category)];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = categoryLocalizedTitle(category);

    _washView = [UIView new];
    _washView.userInteractionEnabled = NO;
    [self addSubview:_washView];

    UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
    _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:SGRLibraryCategorySymbolName(category) withConfiguration:iconCfg]];
    _iconView.contentMode = UIViewContentModeCenter;
    _iconView.userInteractionEnabled = NO;
    [self addSubview:_iconView];

    _rowTitleLabel = [UILabel new];
    _rowTitleLabel.text = categoryLocalizedTitle(category);
    _rowTitleLabel.numberOfLines = 1;
    _rowTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _rowTitleLabel.userInteractionEnabled = NO;
    [self addSubview:_rowTitleLabel];

    _chevronView = [UIImageView new];
    _chevronView.contentMode = UIViewContentModeCenter;
    _chevronView.userInteractionEnabled = NO;
    [self addSubview:_chevronView];

    if (showsSeparator) {
        _separatorLayer = [CALayer layer];
        [self.layer addSublayer:_separatorLayer];
    }
    return self;
}

- (void)applyPalette:(SGRThemePalette *)palette {
    BOOL light = palette && palette.style == UIUserInterfaceStyleLight;
    BOOL highContrast = SGRIncreaseContrast();
    UIColor *primary = palette ? palette.primary : SGRPrimary();
    UIColor *accent = palette ? palette.accent : SGRAccent();
    UIColor *chevronInk = palette ? (highContrast ? palette.secondary : palette.tertiary)
                                  : (highContrast ? SGRSecondary() : SGRTertiary());
    UIColor *hairline = palette ? palette.hairline : SGRHairline();

    UIFontWeight weight = _activeCategory ? UIFontWeightSemibold : UIFontWeightRegular;
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleBody, weight, UIContentSizeCategoryAccessibilityMedium);
    if (![_rowTitleLabel.font isEqual:font]) _rowTitleLabel.font = font;

    UIColor *ink = _activeCategory ? accent : primary;
    _iconView.tintColor = ink;
    _rowTitleLabel.textColor = ink;

    UIImageSymbolConfiguration *accessoryCfg = [UIImageSymbolConfiguration configurationWithPointSize:_activeCategory ? 16 : 13
                                                                                               weight:UIImageSymbolWeightSemibold];
    NSString *accessoryName = _activeCategory ? @"xmark.circle.fill" : @"chevron.right";
    UIImage *accessory = [UIImage systemImageNamed:accessoryName withConfiguration:accessoryCfg];
    if (!_activeCategory) accessory = [accessory imageFlippedForRightToLeftLayoutDirection];
    _chevronView.image = accessory;
    _chevronView.tintColor = _activeCategory ? accent : chevronInk;

    if (self.highlighted) {
        _washView.backgroundColor = palette ? [palette pressInkWithAlpha:light ? 0.08 : 0.12]
                                            : [UIColor colorWithWhite:1 alpha:0.09];
    } else if (_activeCategory) {
        _washView.backgroundColor = [accent colorWithAlphaComponent:light ? 0.14 : 0.18];
    } else {
        _washView.backgroundColor = UIColor.clearColor;
    }

    if (_separatorLayer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _separatorLayer.backgroundColor = hairline.CGColor;
        [CATransaction commit];
    }

    self.accessibilityTraits = UIAccessibilityTraitButton | (_activeCategory ? UIAccessibilityTraitSelected : 0);
    self.accessibilityHint = _activeCategory ? SGL(@"library.category.clear_hint", @"Double tap to clear filter") : nil;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    SGRThemePalette *palette = SGRThemeEnabled() && self.window ? SGRThemeForPage(@"library") : nil;
    [self applyPalette:palette];
}

- (void)setActiveCategory:(BOOL)activeCategory {
    if (_activeCategory == activeCategory) return;
    _activeCategory = activeCategory;
    SGRThemePalette *palette = SGRThemeEnabled() && self.window ? SGRThemeForPage(@"library") : nil;
    [self applyPalette:palette];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    _washView.frame = self.bounds;
    BOOL rtl = SGRRightToLeft(self);

    CGFloat iconX = rtl ? size.width - kRowPadX - kIconBoxSide : kRowPadX;
    _iconView.frame = CGRectMake(iconX, round((size.height - kIconBoxSide) / 2.0), kIconBoxSide, kIconBoxSide);

    CGFloat chevSide = _activeCategory ? 20.0 : kChevronSide;
    CGFloat chevX = rtl ? kRowPadX : size.width - kRowPadX - chevSide;
    _chevronView.frame = CGRectMake(chevX, round((size.height - chevSide) / 2.0), chevSide, chevSide);

    CGFloat textLead = kRowPadX + kIconBoxSide + kIconTitleGap;
    CGFloat textTrail = kRowPadX + chevSide + kTitleChevronGap;
    CGFloat textW = MAX(0, size.width - textLead - textTrail);
    CGFloat textX = rtl ? textTrail : textLead;
    _rowTitleLabel.frame = CGRectMake(textX, 0, textW, size.height);
    _rowTitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;

    if (_separatorLayer) {
        CGFloat scale = MAX(1.0, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
        CGFloat px = 1.0 / scale;
        CGFloat lineLead = textLead;
        CGFloat lineTrail = kRowPadX;
        CGFloat lineW = MAX(0, size.width - lineLead - lineTrail);
        CGFloat lineX = rtl ? lineTrail : lineLead;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _separatorLayer.frame = CGRectMake(lineX, size.height - px, lineW, px);
        [CATransaction commit];
    }
}

@end

@implementation SGRLibraryCategoryHeaderView {
    UIView *_cardView;
    UIView *_cardSurfaceTint;
    NSArray<SGRLibraryCategoryRowControl *> *_rows;
    UIView *_sectionHeaderView;
    UILabel *_sectionTitleLabel;
    UIButton *_singlesButton;
    UIButton *_clearFilterButton;
    UIEdgeInsets _lastSafeInsets;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _activeCategory = NSNotFound;
    self.accessibilityIdentifier = @"SGR.Library.CategoryHeader";
    self.backgroundColor = UIColor.clearColor;
    self.clipsToBounds = NO;

    _cardView = [UIView new];
    _cardView.accessibilityIdentifier = @"SGR.Library.CategoryCard";
    _cardView.clipsToBounds = YES;
    _cardView.layer.cornerRadius = kCardCornerRadius;
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_cardView];

    _cardSurfaceTint = [UIView new];
    _cardSurfaceTint.userInteractionEnabled = NO;
    [_cardView addSubview:_cardSurfaceTint];

    NSMutableArray<SGRLibraryCategoryRowControl *> *rows = [NSMutableArray arrayWithCapacity:SGRLibraryCategoryCount];
    for (NSInteger i = 0; i < SGRLibraryCategoryCount; i++) {
        SGRLibraryCategoryRowControl *row = [[SGRLibraryCategoryRowControl alloc] initWithCategory:(SGRLibraryCategory)i
                                                                                    showsSeparator:(i + 1 < SGRLibraryCategoryCount)];
        [row addTarget:self action:@selector(sgr_categoryTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_cardView addSubview:row];
        [rows addObject:row];
    }
    _rows = [rows copy];

    _sectionHeaderView = [UIView new];
    _sectionHeaderView.accessibilityIdentifier = @"SGR.Library.SectionHeader";
    [self addSubview:_sectionHeaderView];

    _sectionTitleLabel = [UILabel new];
    _sectionTitleLabel.accessibilityIdentifier = @"SGR.Library.SectionHeader.Title";
    _sectionTitleLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    _sectionTitleLabel.numberOfLines = 1;
    _sectionTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _sectionTitleLabel.text = SGL(@"library.section.recently_added", @"Recently added");
    [_sectionHeaderView addSubview:_sectionTitleLabel];

    _singlesButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _singlesButton.accessibilityIdentifier = @"SGR.Library.SectionHeader.Singles";
    _singlesButton.layer.cornerCurve = kCACornerCurveContinuous;
    _singlesButton.clipsToBounds = YES;
    _singlesButton.hidden = YES;
    NSString *singlesText = SGL(@"library.filter.singles", @"Singles");
    [_singlesButton setTitle:singlesText forState:UIControlStateNormal];
    _singlesButton.accessibilityLabel = singlesText;
    [_singlesButton addTarget:self action:@selector(sgr_singlesTapped) forControlEvents:UIControlEventTouchUpInside];
    [_sectionHeaderView addSubview:_singlesButton];

    _clearFilterButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _clearFilterButton.accessibilityIdentifier = @"SGR.Library.SectionHeader.Clear";
    _clearFilterButton.layer.cornerCurve = kCACornerCurveContinuous;
    _clearFilterButton.clipsToBounds = YES;
    _clearFilterButton.hidden = YES;
    UIImageSymbolConfiguration *xCfg = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    [_clearFilterButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:xCfg] forState:UIControlStateNormal];
    [_clearFilterButton setTitle:[NSString stringWithFormat:@" %@", SGL(@"library.section.clear_filter", @"Clear")]
                        forState:UIControlStateNormal];
    _clearFilterButton.accessibilityLabel = SGL(@"settings.library.menu.clear_filter", @"Clear filter");
    [_clearFilterButton addTarget:self action:@selector(sgr_clearTapped) forControlEvents:UIControlEventTouchUpInside];
    [_sectionHeaderView addSubview:_clearFilterButton];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGPageThemeDidChange,
                                      UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                                      UIAccessibilityDarkerSystemColorsStatusDidChangeNotification]) {
        [center addObserver:self selector:@selector(sgr_environmentChanged) name:name object:nil];
    }
    [self applyThemeAndAccessibility];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSArray<UIControl *> *)categoryRows {
    return _rows;
}

- (void)sgr_environmentChanged {
    [self applyThemeAndAccessibility];
    [self setNeedsLayout];
}

- (void)sgr_categoryTapped:(SGRLibraryCategoryRowControl *)sender {
    UIView *page = self.page ?: SGRLibraryPageAbove(self);
    if (!page) return;
    SGRLibraryActivateCategory(page, sender.category);
}

- (void)sgr_clearTapped {
    UIView *page = self.page ?: SGRLibraryPageAbove(self);
    if (page) SGRLibraryClearFilter(page);
}

- (void)sgr_singlesTapped {
    UIView *page = self.page ?: SGRLibraryPageAbove(self);
    if (page) SGRLibraryToggleSingles(page);
}

- (void)syncActiveCategory:(NSInteger)category filterTitle:(NSString *)filterTitle {
    [self syncActiveCategory:category filterTitle:filterTitle singlesAvailable:_singlesAvailable singlesActive:_singlesActive];
}

- (void)syncActiveCategory:(NSInteger)category
               filterTitle:(NSString *)filterTitle
          singlesAvailable:(BOOL)singlesAvailable
             singlesActive:(BOOL)singlesActive {
    NSString *trimmed = SGRLibraryNormalizedFilterTitle(filterTitle);
    BOOL changed = (_activeCategory != category) ||
                   (_activeFilterTitle != trimmed && ![_activeFilterTitle isEqualToString:trimmed]) ||
                   (_singlesAvailable != singlesAvailable) ||
                   (_singlesActive != singlesActive);
    _activeCategory = category;
    _activeFilterTitle = [trimmed copy];
    _singlesAvailable = singlesAvailable;
    _singlesActive = singlesActive;
    for (SGRLibraryCategoryRowControl *row in _rows) {
        row.activeCategory = ((NSInteger)row.category == category);
    }
    BOOL hasFilter = (category != NSNotFound) || (trimmed.length > 0);
    NSString *heading = nil;
    if (singlesActive) {
        heading = SGL(@"library.filter.singles", @"Singles");
    } else if (category >= 0 && category < SGRLibraryCategoryCount) {
        heading = categoryLocalizedTitle((SGRLibraryCategory)category);
    } else if (trimmed.length) {
        heading = trimmed;
    } else {
        heading = SGL(@"library.section.recently_added", @"Recently added");
    }
    if (![_sectionTitleLabel.text isEqualToString:heading]) {
        _sectionTitleLabel.text = heading;
        _sectionTitleLabel.accessibilityLabel = heading;
    }
    if (_singlesButton.hidden == singlesAvailable) {
        _singlesButton.hidden = !singlesAvailable;
        changed = YES;
    }
    _singlesButton.selected = singlesActive;
    _singlesButton.accessibilityTraits = UIAccessibilityTraitButton | (singlesActive ? UIAccessibilityTraitSelected : 0);
    if (_clearFilterButton.hidden == hasFilter) {
        _clearFilterButton.hidden = !hasFilter;
        changed = YES;
    }
    if (changed) {
        [self applyThemeAndAccessibility];
        [self setNeedsLayout];
    }
}

- (void)applyThemeAndAccessibility {
    SGRThemePalette *palette = SGRThemeEnabled() && self.window ? SGRThemeForPage(@"library") : nil;
    BOOL light = palette && palette.style == UIUserInterfaceStyleLight;
    BOOL solid = SGRReduceTransparency();
    BOOL highContrast = SGRIncreaseContrast();
    UIUserInterfaceStyle style = palette ? palette.style : UIUserInterfaceStyleDark;

    CGFloat scale = MAX(1.0, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
    _cardView.layer.borderWidth = 1.0 / scale;

    UIView *glass = SGGlassAt(_cardView, 0);
    if (solid) {
        if ([glass isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *ev = (UIVisualEffectView *)glass;
            ev.effect = nil;
            ev.contentView.backgroundColor = UIColor.clearColor;
        }
        glass.hidden = YES;
        _cardView.backgroundColor = palette ? palette.card : SGRSolidGlassFill();
        _cardSurfaceTint.backgroundColor = UIColor.clearColor;
    } else {
        glass.hidden = NO;
        _cardView.backgroundColor = UIColor.clearColor;
        if ([glass isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *ev = (UIVisualEffectView *)glass;
            if (SGBelowiOS26()) {
                UIBlurEffectStyle blurStyle = light ? UIBlurEffectStyleSystemUltraThinMaterialLight
                                                    : UIBlurEffectStyleSystemUltraThinMaterialDark;
                ev.effect = [UIBlurEffect effectWithStyle:blurStyle];
                ev.overrideUserInterfaceStyle = style;
                ev.contentView.backgroundColor = UIColor.clearColor;
            } else {
                if (!objc_getAssociatedObject(ev, &kCardGlassConfiguredKey) || !ev.effect) {
                    ev.effect = SGRGlassEffect();
                    objc_setAssociatedObject(ev, &kCardGlassConfiguredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (ev.overrideUserInterfaceStyle != style) ev.overrideUserInterfaceStyle = style;
                ev.contentView.backgroundColor = UIColor.clearColor;
            }
        } else if (glass.overrideUserInterfaceStyle != style) {
            glass.overrideUserInterfaceStyle = style;
        }
        SGShapeGlass(glass, kCardCornerRadius, NO);
        if (light) {
            _cardSurfaceTint.backgroundColor = palette ? [palette.card colorWithAlphaComponent:highContrast ? 0.88 : 0.74]
                                                       : [UIColor colorWithWhite:1.0 alpha:highContrast ? 0.88 : 0.72];
        } else {
            _cardSurfaceTint.backgroundColor = palette ? [palette.card colorWithAlphaComponent:highContrast ? 0.56 : 0.36]
                                                       : [UIColor colorWithWhite:0.14 alpha:highContrast ? 0.56 : 0.38];
        }
    }

    UIColor *borderColor = light
        ? [UIColor colorWithWhite:0.0 alpha:highContrast ? 0.24 : 0.10]
        : [UIColor colorWithWhite:1.0 alpha:highContrast ? 0.26 : 0.12];
    _cardView.layer.borderColor = borderColor.CGColor;

    for (SGRLibraryCategoryRowControl *row in _rows) {
        row.semanticContentAttribute = self.semanticContentAttribute;
        [row applyPalette:palette];
    }

    UIFont *sectionFont = SGCategoryCappedFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryAccessibilityLarge);
    if (![_sectionTitleLabel.font isEqual:sectionFont]) _sectionTitleLabel.font = sectionFont;
    _sectionTitleLabel.textColor = palette ? palette.primary : SGRPrimary();

    UIFont *clearFont = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityMedium);
    UIColor *accent = palette ? palette.accent : SGRAccent();
    _singlesButton.titleLabel.font = clearFont;
    if (_singlesActive) {
        UIColor *onAccent = palette ? palette.card : UIColor.blackColor;
        _singlesButton.tintColor = onAccent;
        [_singlesButton setTitleColor:onAccent forState:UIControlStateNormal];
        [_singlesButton setTitleColor:onAccent forState:UIControlStateSelected];
        [_singlesButton setTitleColor:[onAccent colorWithAlphaComponent:0.65] forState:UIControlStateHighlighted];
        [_singlesButton setTitleColor:[onAccent colorWithAlphaComponent:0.65] forState:UIControlStateSelected | UIControlStateHighlighted];
        _singlesButton.backgroundColor = accent;
    } else {
        UIColor *pillInk = palette ? palette.primary : SGRPrimary();
        _singlesButton.tintColor = pillInk;
        [_singlesButton setTitleColor:pillInk forState:UIControlStateNormal];
        [_singlesButton setTitleColor:pillInk forState:UIControlStateSelected];
        [_singlesButton setTitleColor:[pillInk colorWithAlphaComponent:0.65] forState:UIControlStateHighlighted];
        _singlesButton.backgroundColor = [pillInk colorWithAlphaComponent:light ? 0.10 : 0.14];
    }
    _singlesButton.overrideUserInterfaceStyle = style;

    _clearFilterButton.titleLabel.font = clearFont;
    _clearFilterButton.tintColor = accent;
    [_clearFilterButton setTitleColor:accent forState:UIControlStateNormal];
    _clearFilterButton.backgroundColor = [accent colorWithAlphaComponent:light ? 0.14 : 0.18];
    _clearFilterButton.overrideUserInterfaceStyle = style;
}

- (CGFloat)layoutForWidth:(CGFloat)width safeInsets:(UIEdgeInsets)safeInsets {
    _lastSafeInsets = safeInsets;
    [self applyThemeAndAccessibility];

    UIFont *bodyFont = SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityMedium);
    CGFloat rowH = SGRLibraryCategoryRowHeight(bodyFont.lineHeight);
    CGFloat cardH = SGRLibraryCategoryCardHeight(rowH);
    CGFloat sectionH = MAX(ceil(_sectionTitleLabel.font.lineHeight), kClearHeight);
    CGFloat totalH = SGRLibraryCategoryHeaderTotalHeight(cardH, sectionH, kCardTopGap, kSectionTopGap, kSectionBottomGap);

    CGFloat leftMargin = safeInsets.left + SGRSideMargin;
    CGFloat rightMargin = safeInsets.right + SGRSideMargin;
    CGFloat contentW = MAX(0, width - leftMargin - rightMargin);

    CGRect cardFrame = CGRectMake(leftMargin, kCardTopGap, contentW, cardH);
    if (!CGRectEqualToRect(_cardView.frame, cardFrame)) _cardView.frame = cardFrame;
    UIView *glass = SGGlassAt(_cardView, 0);
    if (glass && !CGRectEqualToRect(glass.frame, _cardView.bounds)) {
        glass.frame = _cardView.bounds;
        SGShapeGlass(glass, kCardCornerRadius, NO);
    }
    if (!CGRectEqualToRect(_cardSurfaceTint.frame, _cardView.bounds)) _cardSurfaceTint.frame = _cardView.bounds;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        CGRect rowFrame = CGRectMake(0, (CGFloat)i * rowH, contentW, rowH);
        if (!CGRectEqualToRect(_rows[i].frame, rowFrame)) _rows[i].frame = rowFrame;
    }

    CGRect sectionFrame = CGRectMake(leftMargin, kCardTopGap + cardH + kSectionTopGap, contentW, sectionH);
    if (!CGRectEqualToRect(_sectionHeaderView.frame, sectionFrame)) _sectionHeaderView.frame = sectionFrame;
    BOOL rtl = SGRRightToLeft(self);
    CGFloat pillY = round((sectionH - kClearHeight) / 2.0);
    CGFloat trailingUsed = 0;
    if (!_clearFilterButton.hidden) {
        CGSize fit = [_clearFilterButton sizeThatFits:CGSizeMake(contentW * 0.35, kClearHeight)];
        CGFloat clearW = ceil(fit.width) + kClearPadX * 2.0;
        CGFloat clearX = rtl ? trailingUsed : MAX(0, contentW - trailingUsed - clearW);
        _clearFilterButton.frame = CGRectMake(clearX, pillY, clearW, kClearHeight);
        _clearFilterButton.layer.cornerRadius = kClearHeight / 2.0;
        trailingUsed += clearW + SGRGrid;
    }
    if (!_singlesButton.hidden) {
        CGSize fit = [_singlesButton sizeThatFits:CGSizeMake(contentW * 0.35, kClearHeight)];
        CGFloat singlesW = ceil(fit.width) + kClearPadX * 2.0;
        CGFloat singlesX = rtl ? trailingUsed : MAX(0, contentW - trailingUsed - singlesW);
        _singlesButton.frame = CGRectMake(singlesX, pillY, singlesW, kClearHeight);
        _singlesButton.layer.cornerRadius = kClearHeight / 2.0;
        trailingUsed += singlesW + SGRGrid;
    }
    CGFloat titleW = MAX(0, contentW - trailingUsed);
    CGFloat titleX = rtl ? trailingUsed : 0;
    _sectionTitleLabel.frame = CGRectMake(titleX, 0, titleW, sectionH);
    _sectionTitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    return totalH;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self applyThemeAndAccessibility];
    [self setNeedsLayout];
    [self.page setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.bounds.size.width > 0) {
        [self layoutForWidth:self.bounds.size.width safeInsets:_lastSafeInsets];
    }
}

@end

SGRLibraryCategoryHeaderView *SGRLibraryCategoryHeaderIn(UIScrollView *list, UIView *page, BOOL create) {
    if (!list) return nil;
    SGRLibraryCategoryHeaderView *view = objc_getAssociatedObject(list, &kCategoryHeaderKey);
    if (!view && create) {
        view = [[SGRLibraryCategoryHeaderView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(list, &kCategoryHeaderKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (view) {
        view.page = page;
        if (create && view.superview != list) [list addSubview:view];
    }
    return view;
}

void SGRLibraryRemoveCategoryHeaderFrom(UIScrollView *list) {
    if (!list) return;
    SGRLibraryCategoryHeaderView *view = objc_getAssociatedObject(list, &kCategoryHeaderKey);
    if (!view) return;
    [view removeFromSuperview];
    objc_setAssociatedObject(list, &kCategoryHeaderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
