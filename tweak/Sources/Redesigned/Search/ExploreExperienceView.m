#import "ExploreExperienceView.h"
#import "ExploreMotifLayer.h"
#import "Core/SGLocalize.h"
#import "Core/SGViewTree.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRTokens.h"
#import <objc/runtime.h>

static const CGFloat kSectionMargin = 20.0;
static const CGFloat kSectionGap = 24.0;
static const CGFloat kHeaderHeight = 36.0;
static const CGFloat kSmallCircleSize = 36.0;
static const CGFloat kChipHeight = 36.0;
static const CGFloat kChipGap = 8.0;
static const CGFloat kChipPadX = 16.0;
static const CGFloat kHotRowHeight = 60.0;
static const CGFloat kHotRowGap = 8.0;
static const NSUInteger kHotMaxVisibleRows = 4;
static const CGFloat kHotThumbSize = 48.0;

static const CGFloat kArtistDiameter = 126.0;
static const CGFloat kArtistCardWidth = 136.0;
static const CGFloat kArtistCardGap = 14.0;
static const CGFloat kArtistCardHeight = 178.0;

static const CGFloat kMoodTileGap = 12.0;
static const CGFloat kMoodTileHeight = 112.0;
static const CGFloat kMoodTileRadius = 18.0;
static const CGFloat kBottomPad = 14.0;

static UIFont *cappedExploreFont(UIFontTextStyle style, UIFontWeight weight, CGFloat maxSize) {
    UIFont *base = [UIFont preferredFontForTextStyle:style];
    return [UIFont systemFontOfSize:MIN(base.pointSize, maxSize) weight:weight];
}

static UIColor *translucentPillFill(void) {
    if (SGRReduceTransparency()) return SGRSolidGlassFill();
    return [UIColor colorWithWhite:1.0 alpha:SGRIncreaseContrast() ? 0.22 : 0.12];
}

@interface SGRExploreHotRowView : UIControl
@property (nonatomic, strong) SGRExploreCardItem *item;
@property (nonatomic, readonly) UILabel *rankLabel;
@property (nonatomic, readonly) UIImageView *thumbView;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *subtitleLabel;
@property (nonatomic, readonly) UIButton *moreButton;
@property (nonatomic, copy) void (^onMore)(SGRExploreCardItem *item, UIView *source);
@end

@implementation SGRExploreHotRowView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;

    _rankLabel = [UILabel new];
    _rankLabel.font = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, 15.0);
    _rankLabel.textColor = SGRSecondary();
    _rankLabel.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_rankLabel];

    _thumbView = [UIImageView new];
    _thumbView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    _thumbView.contentMode = UIViewContentModeScaleAspectFill;
    _thumbView.clipsToBounds = YES;
    _thumbView.layer.cornerRadius = SGRRadiusThumb;
    _thumbView.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_thumbView];

    _titleLabel = [UILabel new];
    _titleLabel.font = cappedExploreFont(UIFontTextStyleHeadline, UIFontWeightSemibold, 16.0);
    _titleLabel.textColor = SGRPrimary();
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_titleLabel];

    _subtitleLabel = [UILabel new];
    _subtitleLabel.font = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightRegular, 14.0);
    _subtitleLabel.textColor = SGRSecondary();
    _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_subtitleLabel];

    _moreButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    [_moreButton setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:cfg] forState:UIControlStateNormal];
    _moreButton.tintColor = SGRSecondary();
    _moreButton.accessibilityLabel = SGL(@"explore.action.more", @"More options");
    [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_moreButton];
    return self;
}

- (void)moreTapped {
    if (_onMore && _item) _onMore(_item, _moreButton);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.65 : 1.0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat rankW = 22.0, moreW = 36.0, gap = 10.0;
    CGFloat thumbY = floor((size.height - kHotThumbSize) * 0.5);
    CGFloat textW = MAX(0, size.width - rankW - gap - kHotThumbSize - gap - moreW - 4.0);

    if (rtl) {
        _rankLabel.frame = CGRectMake(size.width - rankW, 0, rankW, size.height);
        _thumbView.frame = CGRectMake(CGRectGetMinX(_rankLabel.frame) - gap - kHotThumbSize, thumbY, kHotThumbSize, kHotThumbSize);
        _moreButton.frame = CGRectMake(0, 0, moreW, size.height);
        CGFloat textX = moreW + 4.0;
        _titleLabel.textAlignment = NSTextAlignmentRight;
        _subtitleLabel.textAlignment = NSTextAlignmentRight;
        CGFloat titleH = ceil(_titleLabel.font.lineHeight);
        CGFloat subH = _subtitleLabel.text.length ? ceil(_subtitleLabel.font.lineHeight) : 0;
        CGFloat blockH = titleH + (subH > 0 ? (2.0 + subH) : 0);
        CGFloat top = floor((size.height - blockH) * 0.5);
        _titleLabel.frame = CGRectMake(textX, top, textW, titleH);
        _subtitleLabel.frame = CGRectMake(textX, top + titleH + 2.0, textW, subH);
    } else {
        _rankLabel.frame = CGRectMake(0, 0, rankW, size.height);
        _thumbView.frame = CGRectMake(rankW + gap, thumbY, kHotThumbSize, kHotThumbSize);
        _moreButton.frame = CGRectMake(size.width - moreW, 0, moreW, size.height);
        CGFloat textX = CGRectGetMaxX(_thumbView.frame) + gap;
        _titleLabel.textAlignment = NSTextAlignmentLeft;
        _subtitleLabel.textAlignment = NSTextAlignmentLeft;
        CGFloat titleH = ceil(_titleLabel.font.lineHeight);
        CGFloat subH = _subtitleLabel.text.length ? ceil(_subtitleLabel.font.lineHeight) : 0;
        CGFloat blockH = titleH + (subH > 0 ? (2.0 + subH) : 0);
        CGFloat top = floor((size.height - blockH) * 0.5);
        _titleLabel.frame = CGRectMake(textX, top, textW, titleH);
        _subtitleLabel.frame = CGRectMake(textX, top + titleH + 2.0, textW, subH);
    }
}

@end

@interface SGRExploreArtistCardView : UIControl
@property (nonatomic, strong) SGRExploreArtistItem *artist;
@property (nonatomic, readonly) UIImageView *portraitView;
@property (nonatomic, readonly) UILabel *nameLabel;
@property (nonatomic, readonly) UILabel *captionLabel;
- (void)applyImage:(nullable UIImage *)image;
@end

@implementation SGRExploreArtistCardView {
    UIImageView *_fallbackGlyph;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _portraitView = [UIImageView new];
    _portraitView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    _portraitView.contentMode = UIViewContentModeScaleAspectFill;
    _portraitView.clipsToBounds = YES;
    _portraitView.layer.cornerRadius = kArtistDiameter * 0.5;
    [self addSubview:_portraitView];

    UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular];
    _fallbackGlyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.fill" withConfiguration:sym]];
    _fallbackGlyph.tintColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    _fallbackGlyph.contentMode = UIViewContentModeCenter;
    [_portraitView addSubview:_fallbackGlyph];

    _nameLabel = [UILabel new];
    _nameLabel.font = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, 15.0);
    _nameLabel.textColor = SGRPrimary();
    _nameLabel.textAlignment = NSTextAlignmentCenter;
    _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_nameLabel];

    _captionLabel = [UILabel new];
    _captionLabel.font = cappedExploreFont(UIFontTextStyleCaption1, UIFontWeightRegular, 13.0);
    _captionLabel.textColor = SGRSecondary();
    _captionLabel.textAlignment = NSTextAlignmentCenter;
    _captionLabel.text = SGL(@"explore.kind.artist", @"Artist");
    [self addSubview:_captionLabel];
    return self;
}

- (void)applyImage:(UIImage *)image {
    _portraitView.image = image;
    _fallbackGlyph.hidden = (image != nil);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.7 : 1.0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat diameter = MIN(kArtistDiameter, w);
    _portraitView.frame = CGRectMake(floor((w - diameter) * 0.5), 0, diameter, diameter);
    _portraitView.layer.cornerRadius = diameter * 0.5;
    _fallbackGlyph.frame = _portraitView.bounds;

    CGFloat nameY = CGRectGetMaxY(_portraitView.frame) + 10.0;
    CGFloat nameH = ceil(_nameLabel.font.lineHeight);
    _nameLabel.frame = CGRectMake(0, nameY, w, nameH);

    CGFloat capY = CGRectGetMaxY(_nameLabel.frame) + 2.0;
    CGFloat capH = ceil(_captionLabel.font.lineHeight);
    _captionLabel.frame = CGRectMake(0, capY, w, capH);
}

@end

@interface SGRExploreMoodTileView : UIControl
@property (nonatomic, strong) SGRExploreMoodTile *tile;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) SGRExploreMotifLayer *motifLayer;
- (void)configureWithTile:(SGRExploreMoodTile *)tile;
@end

@implementation SGRExploreMoodTileView {
    CAGradientLayer *_gradient;
    SGRExploreMotifLayer *_motifLayer;
    UILabel *_titleLabel;
    UIColor *_baseColor;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = kMoodTileRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    _gradient = [CAGradientLayer layer];
    _gradient.startPoint = CGPointMake(0, 0);
    _gradient.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:_gradient];

    _motifLayer = [SGRExploreMotifLayer new];
    [self.layer addSublayer:_motifLayer];

    _titleLabel = [UILabel new];
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.minimumScaleFactor = 0.78;
    _titleLabel.userInteractionEnabled = NO;
    [self addSubview:_titleLabel];
    return self;
}

- (UILabel *)titleLabel { return _titleLabel; }
- (SGRExploreMotifLayer *)motifLayer { return _motifLayer; }

- (void)configureWithTile:(SGRExploreMoodTile *)tile {
    _tile = tile;
    UIColor *color = [UIColor colorWithRed:(CGFloat)tile.red green:(CGFloat)tile.green blue:(CGFloat)tile.blue alpha:(CGFloat)tile.alpha];
    _baseColor = color;
    CGFloat h = 0, s = 0, b = 0, a = 1;
    UIColor *dark = color;
    if ([color getHue:&h saturation:&s brightness:&b alpha:&a]) {
        dark = [UIColor colorWithHue:h saturation:MIN(1.0, s * 1.08) brightness:MAX(0.14, b * 0.48) alpha:a];
    }
    _gradient.colors = @[(id)dark.CGColor, (id)color.CGColor];
    _titleLabel.text = tile.title;
    self.accessibilityLabel = tile.title;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.isAccessibilityElement = YES;
    [self setNeedsLayout];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (SGRReduceMotion()) {
        self.alpha = highlighted ? 0.75 : 1.0;
        return;
    }
    SGRAnimate(SGRMotionPress, ^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
    }, nil);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _gradient.frame = bounds;
    _motifLayer.frame = bounds;
    [CATransaction commit];
    [_motifLayer configureWithTitle:_tile.title tintColor:_baseColor rtl:rtl];

    _titleLabel.font = cappedExploreFont(UIFontTextStyleHeadline, UIFontWeightBold, 18.0);
    _titleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    CGFloat pad = 14.0;
    CGFloat maxW = MAX(0, bounds.size.width - 2.0 * pad);
    CGFloat textH = MIN(bounds.size.height - 2.0 * pad, ceil([_titleLabel sizeThatFits:CGSizeMake(maxW, CGFLOAT_MAX)].height));
    _titleLabel.frame = CGRectMake(pad, bounds.size.height - pad - textH, maxW, textH);
}

@end

@implementation SGRExploreExperienceView {
    CAGradientLayer *_ambientLayer;
    UIColor *_ambientColor;
    NSUInteger _paletteGeneration;

    SGRExploreCarouselView *_carouselView;

    UIView *_whatsHotSectionView;
    UIButton *_whatsHotHeaderButton;
    UIButton *_whatsHotPlayButton;
    UIButton *_whatsHotShuffleButton;
    UIScrollView *_chipsScrollView;
    NSMutableArray<UIButton *> *_chipButtons;
    NSMutableArray<SGRExploreHotRowView *> *_hotRows;
    NSArray<SGRExploreCardItem *> *_visibleHotItems;

    UIView *_topArtistsSectionView;
    UILabel *_topArtistsTitleLabel;
    UILabel *_topArtistsSubtitleLabel;
    UIScrollView *_artistsScrollView;
    NSMutableArray<SGRExploreArtistCardView *> *_artistCards;

    UIView *_moodsSectionView;
    UILabel *_moodsTitleLabel;
    NSMutableArray<SGRExploreMoodTileView *> *_moodTiles;

    NSMutableDictionary<NSString *, UIImage *> *_imagesByURI;
    CGFloat _lastReportedHeight;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.clipsToBounds = NO;
    _chipButtons = [NSMutableArray array];
    _hotRows = [NSMutableArray array];
    _visibleHotItems = @[];
    _artistCards = [NSMutableArray array];
    _moodTiles = [NSMutableArray array];
    _imagesByURI = [NSMutableDictionary dictionary];

    _ambientLayer = [CAGradientLayer layer];
    _ambientLayer.startPoint = CGPointMake(0.5, 0.0);
    _ambientLayer.endPoint = CGPointMake(0.5, 1.0);
    _ambientLayer.locations = @[@0.0, @0.52, @1.0];
    [self.layer addSublayer:_ambientLayer];
    [self applyAmbientColor:SGRFieldColorFor([UIColor colorWithRed:0.32 green:0.14 blue:0.42 alpha:1.0]) animated:NO];

    __weak typeof(self) weakSelf = self;
    _carouselView = [SGRExploreCarouselView new];
    _carouselView.onPlayItem = ^(SGRExploreCardItem *item) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.onPlayCard) strongSelf.onPlayCard(item);
    };
    _carouselView.onMoreItem = ^(SGRExploreCardItem *item, UIView *sourceView) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.onMoreCard) strongSelf.onMoreCard(item, sourceView);
    };
    _carouselView.onSelectItem = ^(SGRExploreCardItem *item) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.onSelectCard) strongSelf.onSelectCard(item);
    };
    _carouselView.onCurrentItemChanged = ^(SGRExploreCardItem *item, NSUInteger index, UIImage *image) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf updateAmbientForImage:image];
        [strongSelf setNeedsLayout];
    };
    [self addSubview:_carouselView];

    // What's hot section
    _whatsHotSectionView = [UIView new];
    [self addSubview:_whatsHotSectionView];

    _whatsHotHeaderButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_whatsHotHeaderButton addTarget:self action:@selector(whatsHotHeaderTapped) forControlEvents:UIControlEventTouchUpInside];
    [self styleWhatsHotHeader];
    [_whatsHotSectionView addSubview:_whatsHotHeaderButton];

    _whatsHotPlayButton = [self makeCircleActionButton:@"play.fill" a11y:SGL(@"explore.action.play", @"Play") action:@selector(whatsHotPlayTapped)];
    _whatsHotShuffleButton = [self makeCircleActionButton:@"shuffle" a11y:SGL(@"explore.action.shuffle", @"Shuffle") action:@selector(whatsHotShuffleTapped)];
    [_whatsHotSectionView addSubview:_whatsHotPlayButton];
    [_whatsHotSectionView addSubview:_whatsHotShuffleButton];

    _chipsScrollView = [UIScrollView new];
    _chipsScrollView.showsHorizontalScrollIndicator = NO;
    _chipsScrollView.showsVerticalScrollIndicator = NO;
    _chipsScrollView.clipsToBounds = NO;
    [_whatsHotSectionView addSubview:_chipsScrollView];

    // Top artists section
    _topArtistsSectionView = [UIView new];
    [self addSubview:_topArtistsSectionView];

    _topArtistsTitleLabel = [UILabel new];
    _topArtistsTitleLabel.text = SGL(@"explore.section.top_artists", @"Top artists");
    _topArtistsTitleLabel.textColor = SGRPrimary();
    [_topArtistsSectionView addSubview:_topArtistsTitleLabel];

    _topArtistsSubtitleLabel = [UILabel new];
    _topArtistsSubtitleLabel.textColor = SGRSecondary();
    [_topArtistsSectionView addSubview:_topArtistsSubtitleLabel];

    _artistsScrollView = [UIScrollView new];
    _artistsScrollView.showsHorizontalScrollIndicator = NO;
    _artistsScrollView.showsVerticalScrollIndicator = NO;
    _artistsScrollView.clipsToBounds = NO;
    [_topArtistsSectionView addSubview:_artistsScrollView];

    // Moods & genres section
    _moodsSectionView = [UIView new];
    [self addSubview:_moodsSectionView];

    _moodsTitleLabel = [UILabel new];
    _moodsTitleLabel.text = SGL(@"explore.section.moods_genres", @"Moods & genres");
    _moodsTitleLabel.textColor = SGRPrimary();
    [_moodsSectionView addSubview:_moodsTitleLabel];

    return self;
}

- (UIButton *)makeCircleActionButton:(NSString *)symbol a11y:(NSString *)label action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.baseBackgroundColor = translucentPillFill();
    cfg.baseForegroundColor = UIColor.whiteColor;
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold];
    button.configuration = cfg;
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)styleWhatsHotHeader {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.baseForegroundColor = SGRPrimary();
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    cfg.title = SGL(@"explore.section.whats_hot", @"What's hot");
    cfg.image = [UIImage systemImageNamed:@"chevron.right"];
    cfg.imagePlacement = NSDirectionalRectEdgeTrailing;
    cfg.imagePadding = 6.0;
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightBold];
    UIFont *font = cappedExploreFont(UIFontTextStyleTitle2, UIFontWeightBold, 22.0);
    cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = [incoming mutableCopy];
        attrs[NSFontAttributeName] = font;
        return attrs;
    };
    _whatsHotHeaderButton.configuration = cfg;
}

- (SGRExploreCarouselView *)carouselView { return _carouselView; }
- (UIView *)whatsHotSectionView { return _whatsHotSectionView; }
- (UIButton *)whatsHotPlayButton { return _whatsHotPlayButton; }
- (UIButton *)whatsHotShuffleButton { return _whatsHotShuffleButton; }
- (NSArray<UIButton *> *)hotChipButtons { return [_chipButtons copy]; }
- (NSArray<UIView *> *)hotRowViews { return [_hotRows copy]; }
- (NSArray<SGRExploreCardItem *> *)visibleHotItems { return _visibleHotItems; }
- (UIView *)topArtistsSectionView { return _topArtistsSectionView; }
- (NSArray<UIView *> *)artistCardViews { return [_artistCards copy]; }
- (NSArray<UIImageView *> *)artistPortraitViews {
    NSMutableArray<UIImageView *> *portraits = [NSMutableArray arrayWithCapacity:_artistCards.count];
    for (SGRExploreArtistCardView *card in _artistCards) [portraits addObject:card.portraitView];
    return portraits;
}
- (UIView *)moodsSectionView { return _moodsSectionView; }
- (NSArray<UIView *> *)moodTileViews { return [_moodTiles copy]; }
- (UIColor *)ambientColor { return _ambientColor; }
- (NSUInteger)retainedImageCount { return _imagesByURI.count; }

#pragma mark - Ambient Palette

- (void)applyAmbientColor:(UIColor *)color animated:(BOOL)animated {
    if (!color) return;
    _ambientColor = color;
    NSArray *colors = @[
        (id)[color colorWithAlphaComponent:0.95].CGColor,
        (id)[color colorWithAlphaComponent:0.55].CGColor,
        (id)[UIColor.clearColor CGColor],
    ];
    BOOL canAnimate = animated && self.window && !SGRReduceMotion() && !SGRMotionHeldForPowerOrHeat();
    if (canAnimate) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
        fade.fromValue = ((CAGradientLayer *)_ambientLayer.presentationLayer).colors ?: _ambientLayer.colors;
        fade.duration = SGRCrossfade;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_ambientLayer addAnimation:fade forKey:@"colors"];
    } else {
        [_ambientLayer removeAnimationForKey:@"colors"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ambientLayer.colors = colors;
    [CATransaction commit];
}

- (void)updateAmbientForImage:(UIImage *)image {
    NSUInteger gen = ++_paletteGeneration;
    if (!image) return;
    SGRPaletteRequest request = {0};
    request.mainColor = YES;
    request.page = YES;
    __weak typeof(self) weakSelf = self;
    [SGRPalette paletteForImage:image request:request completion:^(SGRPalette *palette) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_paletteGeneration != gen) return;
        if (palette.fieldColor) {
            [strongSelf applyAmbientColor:palette.fieldColor animated:YES];
        }
    }];
}

#pragma mark - Data Binding

- (void)setReferenceDate:(NSDate *)referenceDate {
    _referenceDate = referenceDate;
    _carouselView.referenceDate = referenceDate;
    [self setNeedsLayout];
}

- (void)setCalendar:(NSCalendar *)calendar {
    _calendar = calendar;
    _carouselView.calendar = calendar;
    [self setNeedsLayout];
}

- (void)setPlayingURI:(NSString *)playingURI {
    _playingURI = [playingURI copy];
    _playingURIs = playingURI.length ? [NSSet setWithObject:playingURI] : [NSSet set];
    _carouselView.playingURIs = _playingURIs;
}

- (void)setPlayingURIs:(NSSet<NSString *> *)playingURIs {
    _playingURIs = playingURIs ? [playingURIs copy] : [NSSet set];
    _playingURI = _playingURIs.anyObject;
    _carouselView.playingURIs = _playingURIs;
}

- (void)purgeImages {
    [_imagesByURI removeAllObjects];
    [_carouselView purgeImages];
    for (SGRExploreHotRowView *row in _hotRows) row.thumbView.image = nil;
    for (SGRExploreArtistCardView *card in _artistCards) [card applyImage:nil];
}

- (NSSet<NSString *> *)activeImageURIsForSnapshot:(SGRExploreSnapshot *)snapshot {
    if (!snapshot) return [NSSet set];
    NSMutableSet<NSString *> *uris = [NSMutableSet set];
    for (SGRExploreCardItem *item in snapshot.carouselItems) {
        if (item.uri.length) [uris addObject:item.uri];
    }
    for (SGRExploreCardItem *item in snapshot.hotItems) {
        if (item.uri.length) [uris addObject:item.uri];
    }
    for (SGRExploreArtistItem *artist in snapshot.topArtists) {
        if (artist.uri.length) [uris addObject:artist.uri];
    }
    return uris;
}

- (void)setShowsBrowseCategoriesHeader:(BOOL)showsBrowseCategoriesHeader {
    if (_showsBrowseCategoriesHeader == showsBrowseCategoriesHeader) return;
    _showsBrowseCategoriesHeader = showsBrowseCategoriesHeader;
    [self setNeedsLayout];
}

- (void)setSnapshot:(SGRExploreSnapshot *)snapshot {
    _snapshot = snapshot;
    // Bound retained images strictly to URIs present in the active snapshot.
    NSSet<NSString *> *activeURIs = [self activeImageURIsForSnapshot:snapshot];
    for (NSString *uri in _imagesByURI.allKeys) {
        if (![activeURIs containsObject:uri]) [_imagesByURI removeObjectForKey:uri];
    }

    _carouselView.items = snapshot.carouselItems ?: @[];
    _carouselView.hidden = (snapshot.carouselItems.count == 0);
    for (SGRExploreCardItem *item in _carouselView.items) {
        if (item.uri.length && _imagesByURI[item.uri]) {
            [_carouselView setImage:_imagesByURI[item.uri] forItemURI:item.uri];
        }
    }

    // Keep selected category if still present, else first available category.
    NSString *nextCategory = nil;
    if (_selectedHotCategory.length) {
        for (NSString *cat in snapshot.hotCategories) {
            if ([cat caseInsensitiveCompare:_selectedHotCategory] == NSOrderedSame) {
                nextCategory = cat;
                break;
            }
        }
    }
    if (!nextCategory && snapshot.hotCategories.count) {
        nextCategory = snapshot.hotCategories.firstObject;
    }
    _selectedHotCategory = [nextCategory copy];

    [self rebuildHotChips];
    [self rebuildHotRows];
    [self rebuildArtists];
    [self rebuildMoodTiles];
    [self updateAmbientForImage:[_carouselView currentCoverImage]];
    [self setNeedsLayout];
}

- (void)selectHotCategory:(NSString *)category {
    _selectedHotCategory = [category copy];
    [self updateChipStyles];
    [self rebuildHotRows];
    [self setNeedsLayout];
}

- (void)setImage:(UIImage *)image forURI:(NSString *)uri {
    if (!uri.length) return;
    if (![[self activeImageURIsForSnapshot:_snapshot] containsObject:uri]) {
        [_imagesByURI removeObjectForKey:uri];
        return;
    }
    if (image) _imagesByURI[uri] = image;
    else [_imagesByURI removeObjectForKey:uri];

    [_carouselView setImage:image forItemURI:uri];
    for (SGRExploreHotRowView *row in _hotRows) {
        if ([row.item.uri isEqualToString:uri]) row.thumbView.image = image;
    }
    for (SGRExploreArtistCardView *card in _artistCards) {
        if ([card.artist.uri isEqualToString:uri]) [card applyImage:image];
    }
}

- (void)rebuildHotChips {
    for (UIButton *chip in _chipButtons) [chip removeFromSuperview];
    [_chipButtons removeAllObjects];
    NSArray<NSString *> *categories = _snapshot.hotCategories ?: @[];
    _chipsScrollView.hidden = (categories.count == 0);
    for (NSUInteger i = 0; i < categories.count; i++) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = (NSInteger)i;
        [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_chipsScrollView addSubview:chip];
        [_chipButtons addObject:chip];
    }
    [self updateChipStyles];
}

- (void)updateChipStyles {
    NSArray<NSString *> *categories = _snapshot.hotCategories ?: @[];
    UIFont *font = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, 14.0);
    for (NSUInteger i = 0; i < _chipButtons.count && i < categories.count; i++) {
        NSString *title = categories[i];
        BOOL selected = _selectedHotCategory.length && [title caseInsensitiveCompare:_selectedHotCategory] == NSOrderedSame;
        UIButton *chip = _chipButtons[i];
        UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
        cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        cfg.baseBackgroundColor = selected ? UIColor.whiteColor : translucentPillFill();
        cfg.baseForegroundColor = selected ? UIColor.blackColor : [UIColor colorWithWhite:1.0 alpha:0.92];
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, kChipPadX, 0, kChipPadX);
        cfg.title = title;
        cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
            NSMutableDictionary *attrs = [incoming mutableCopy];
            attrs[NSFontAttributeName] = font;
            return attrs;
        };
        chip.configuration = cfg;
        chip.selected = selected;
        chip.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)rebuildHotRows {
    for (UIView *row in _hotRows) [row removeFromSuperview];
    [_hotRows removeAllObjects];

    NSArray<SGRExploreCardItem *> *filtered = _snapshot ? [_snapshot hotItemsForCategory:_selectedHotCategory] : @[];
    if (filtered.count > kHotMaxVisibleRows) {
        filtered = [filtered subarrayWithRange:NSMakeRange(0, kHotMaxVisibleRows)];
    }
    _visibleHotItems = filtered;
    _whatsHotSectionView.hidden = (_snapshot.hotItems.count == 0);

    BOOL anyActionable = NO;
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < filtered.count; i++) {
        SGRExploreCardItem *item = filtered[i];
        BOOL actionable = SGRExploreIsActionableURI(item.uri);
        if (actionable) anyActionable = YES;
        SGRExploreHotRowView *row = [SGRExploreHotRowView new];
        row.item = item;
        row.rankLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)];
        row.titleLabel.text = item.title;
        row.subtitleLabel.text = item.subtitle;
        row.enabled = actionable;
        row.moreButton.hidden = !actionable;
        row.moreButton.enabled = actionable;
        if (item.uri.length && _imagesByURI[item.uri]) row.thumbView.image = _imagesByURI[item.uri];
        row.tag = (NSInteger)i;
        [row addTarget:self action:@selector(hotRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        row.onMore = ^(SGRExploreCardItem *moreItem, UIView *source) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf.onMoreCard) strongSelf.onMoreCard(moreItem, source);
        };
        [_whatsHotSectionView addSubview:row];
        [_hotRows addObject:row];
    }
    _whatsHotPlayButton.enabled = anyActionable;
    _whatsHotPlayButton.hidden = !anyActionable;
    _whatsHotShuffleButton.enabled = anyActionable;
    _whatsHotShuffleButton.hidden = !anyActionable;
}

- (void)rebuildArtists {
    for (UIView *card in _artistCards) [card removeFromSuperview];
    [_artistCards removeAllObjects];
    NSArray<SGRExploreArtistItem *> *artists = _snapshot.topArtists ?: @[];
    _topArtistsSectionView.hidden = (artists.count == 0);
    _topArtistsSubtitleLabel.text = _snapshot.topArtistsSubtitle;
    _topArtistsSubtitleLabel.hidden = !_snapshot.topArtistsSubtitle.length;
    for (NSUInteger i = 0; i < artists.count; i++) {
        SGRExploreArtistItem *artist = artists[i];
        SGRExploreArtistCardView *card = [SGRExploreArtistCardView new];
        card.artist = artist;
        card.nameLabel.text = artist.name;
        if (artist.uri.length && _imagesByURI[artist.uri]) [card applyImage:_imagesByURI[artist.uri]];
        card.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", artist.name, SGL(@"explore.kind.artist", @"Artist")];
        card.accessibilityTraits = UIAccessibilityTraitButton;
        card.isAccessibilityElement = YES;
        card.tag = (NSInteger)i;
        [card addTarget:self action:@selector(artistTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_artistsScrollView addSubview:card];
        [_artistCards addObject:card];
    }
}

- (void)rebuildMoodTiles {
    for (UIView *tile in _moodTiles) [tile removeFromSuperview];
    [_moodTiles removeAllObjects];
    NSArray<SGRExploreMoodTile *> *tiles = _snapshot.moodTiles ?: @[];
    for (NSUInteger i = 0; i < tiles.count; i++) {
        SGRExploreMoodTileView *tileView = [SGRExploreMoodTileView new];
        [tileView configureWithTile:tiles[i]];
        tileView.tag = (NSInteger)i;
        [tileView addTarget:self action:@selector(moodTileTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_moodsSectionView addSubview:tileView];
        [_moodTiles addObject:tileView];
    }
}

#pragma mark - Actions

- (void)chipTapped:(UIButton *)sender {
    NSArray<NSString *> *categories = _snapshot.hotCategories;
    if (sender.tag < 0 || (NSUInteger)sender.tag >= categories.count) return;
    [self selectHotCategory:categories[(NSUInteger)sender.tag]];
}

- (void)hotRowTapped:(SGRExploreHotRowView *)sender {
    if (!sender.item) return;
    if (_onSelectCard) _onSelectCard(sender.item);
    else if (_onPlayCard) _onPlayCard(sender.item);
}

- (void)whatsHotHeaderTapped {
    if (_onOpenWhatsHot) _onOpenWhatsHot(_selectedHotCategory);
}

- (void)whatsHotPlayTapped {
    if (_visibleHotItems.count && _onPlayHotList) _onPlayHotList(_visibleHotItems, NO);
}

- (void)whatsHotShuffleTapped {
    if (_visibleHotItems.count && _onPlayHotList) _onPlayHotList(_visibleHotItems, YES);
}

- (void)artistTapped:(SGRExploreArtistCardView *)sender {
    if (sender.artist && _onSelectArtist) _onSelectArtist(sender.artist);
}

- (void)moodTileTapped:(SGRExploreMoodTileView *)sender {
    if (sender.tile && _onSelectMoodTile) _onSelectMoodTile(sender.tile);
}

#pragma mark - Layout & Height

- (CGFloat)whatsHotHeightForWidth:(CGFloat)width {
    if (!_snapshot.hotItems.count) return 0;
    CGFloat h = kHeaderHeight;
    if (_snapshot.hotCategories.count) h += 12.0 + kChipHeight;
    if (_visibleHotItems.count) {
        h += 14.0 + _visibleHotItems.count * kHotRowHeight + (_visibleHotItems.count - 1) * kHotRowGap;
    }
    return h;
}

- (CGFloat)topArtistsHeightForWidth:(CGFloat)width {
    if (!_snapshot.topArtists.count) return 0;
    UIFont *titleFont = cappedExploreFont(UIFontTextStyleTitle2, UIFontWeightBold, 22.0);
    CGFloat h = ceil(titleFont.lineHeight);
    if (_snapshot.topArtistsSubtitle.length) {
        UIFont *subFont = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightRegular, 14.0);
        h += 4.0 + ceil(subFont.lineHeight);
    }
    h += 14.0 + kArtistCardHeight;
    return h;
}

- (CGFloat)moodsHeightForWidth:(CGFloat)width {
    BOOL hasTiles = (_snapshot.moodTiles.count > 0);
    if (!hasTiles && !_showsBrowseCategoriesHeader) return 0;
    UIFont *titleFont = cappedExploreFont(UIFontTextStyleTitle2, UIFontWeightBold, 22.0);
    CGFloat h = ceil(titleFont.lineHeight);
    if (hasTiles) {
        NSUInteger rows = (_snapshot.moodTiles.count + 1) / 2;
        h += 14.0 + rows * kMoodTileHeight + (rows > 0 ? (rows - 1) * kMoodTileGap : 0);
    } else {
        h += 8.0;
    }
    return h;
}

- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    if (width <= 0) return 0;
    CGFloat y = 0;
    BOOL any = NO;

    CGFloat carouselH = [_carouselView preferredHeightForWidth:width];
    if (carouselH > 0) {
        y += carouselH;
        any = YES;
    }
    CGFloat hotH = [self whatsHotHeightForWidth:width];
    if (hotH > 0) {
        if (any) y += kSectionGap;
        y += hotH;
        any = YES;
    }
    CGFloat artistsH = [self topArtistsHeightForWidth:width];
    if (artistsH > 0) {
        if (any) y += kSectionGap;
        y += artistsH;
        any = YES;
    }
    CGFloat moodsH = [self moodsHeightForWidth:width];
    if (moodsH > 0) {
        if (any) y += kSectionGap;
        y += moodsH;
        any = YES;
    }
    return any ? ceil(y + kBottomPad) : 0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 0) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat contentW = MAX(0, width - 2.0 * kSectionMargin);

    CGFloat y = 0;
    BOOL any = NO;

    // 1. Carousel
    CGFloat carouselH = [_carouselView preferredHeightForWidth:width];
    _carouselView.hidden = (carouselH <= 0);
    if (carouselH > 0) {
        _carouselView.frame = CGRectMake(0, y, width, carouselH);
        y += carouselH;
        any = YES;
    }

    // 2. What's hot
    CGFloat hotH = [self whatsHotHeightForWidth:width];
    _whatsHotSectionView.hidden = (hotH <= 0);
    if (hotH > 0) {
        if (any) y += kSectionGap;
        _whatsHotSectionView.frame = CGRectMake(0, y, width, hotH);
        [self layoutWhatsHotInWidth:width contentWidth:contentW rtl:rtl];
        y += hotH;
        any = YES;
    }

    // 3. Top artists
    CGFloat artistsH = [self topArtistsHeightForWidth:width];
    _topArtistsSectionView.hidden = (artistsH <= 0);
    if (artistsH > 0) {
        if (any) y += kSectionGap;
        _topArtistsSectionView.frame = CGRectMake(0, y, width, artistsH);
        [self layoutTopArtistsInWidth:width contentWidth:contentW rtl:rtl];
        y += artistsH;
        any = YES;
    }

    // 4. Moods & genres
    CGFloat moodsH = [self moodsHeightForWidth:width];
    _moodsSectionView.hidden = (moodsH <= 0);
    if (moodsH > 0) {
        if (any) y += kSectionGap;
        _moodsSectionView.frame = CGRectMake(0, y, width, moodsH);
        [self layoutMoodsInWidth:width contentWidth:contentW rtl:rtl];
        y += moodsH;
        any = YES;
    }

    // Ambient backdrop spans top of Explore through carousel + What's hot.
    CGFloat ambientH = MAX(320.0, MIN(self.bounds.size.height, (carouselH > 0 ? carouselH + 220.0 : 320.0)));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _ambientLayer.hidden = !any;
    _ambientLayer.frame = CGRectMake(0, -140.0, width, ambientH + 140.0);
    [CATransaction commit];

    CGFloat totalH = any ? ceil(y + kBottomPad) : 0;
    if (fabs(totalH - _lastReportedHeight) > 0.5) {
        _lastReportedHeight = totalH;
        if (_onHeightDidChange) _onHeightDidChange(totalH);
    }
}

- (void)layoutWhatsHotInWidth:(CGFloat)width contentWidth:(CGFloat)contentW rtl:(BOOL)rtl {
    CGFloat buttonsSpan = kSmallCircleSize * 2.0 + 10.0;
    CGSize headerFit = [_whatsHotHeaderButton sizeThatFits:CGSizeMake(MAX(0, contentW - buttonsSpan - 8.0), kHeaderHeight)];
    CGFloat headerW = MIN(ceil(headerFit.width), MAX(0, contentW - buttonsSpan - 8.0));
    if (rtl) {
        _whatsHotHeaderButton.frame = CGRectMake(width - kSectionMargin - headerW, 0, headerW, kHeaderHeight);
        _whatsHotShuffleButton.frame = CGRectMake(kSectionMargin, 0, kSmallCircleSize, kSmallCircleSize);
        _whatsHotPlayButton.frame = CGRectMake(kSectionMargin + kSmallCircleSize + 10.0, 0, kSmallCircleSize, kSmallCircleSize);
    } else {
        _whatsHotHeaderButton.frame = CGRectMake(kSectionMargin, 0, headerW, kHeaderHeight);
        _whatsHotShuffleButton.frame = CGRectMake(width - kSectionMargin - kSmallCircleSize, 0, kSmallCircleSize, kSmallCircleSize);
        _whatsHotPlayButton.frame = CGRectMake(CGRectGetMinX(_whatsHotShuffleButton.frame) - 10.0 - kSmallCircleSize, 0, kSmallCircleSize, kSmallCircleSize);
    }

    CGFloat y = kHeaderHeight;
    if (!_chipsScrollView.hidden && _chipButtons.count) {
        y += 12.0;
        _chipsScrollView.frame = CGRectMake(0, y, width, kChipHeight);
        CGFloat x = kSectionMargin;
        for (UIButton *chip in _chipButtons) {
            CGSize fit = [chip sizeThatFits:CGSizeMake(CGFLOAT_MAX, kChipHeight)];
            CGFloat cw = MAX(56.0, ceil(fit.width));
            chip.frame = CGRectMake(x, 0, cw, kChipHeight);
            x += cw + kChipGap;
        }
        CGFloat totalW = x - kChipGap + kSectionMargin;
        if (rtl && totalW < width) {
            CGFloat shift = width - totalW;
            for (UIButton *chip in _chipButtons) {
                CGRect f = chip.frame;
                f.origin.x += shift;
                chip.frame = f;
            }
        }
        _chipsScrollView.contentSize = CGSizeMake(MAX(totalW, width), kChipHeight);
        y += kChipHeight;
    }

    if (_hotRows.count) {
        y += 14.0;
        for (SGRExploreHotRowView *row in _hotRows) {
            row.frame = CGRectMake(kSectionMargin, y, contentW, kHotRowHeight);
            y += kHotRowHeight + kHotRowGap;
        }
    }
}

- (void)layoutTopArtistsInWidth:(CGFloat)width contentWidth:(CGFloat)contentW rtl:(BOOL)rtl {
    UIFont *titleFont = cappedExploreFont(UIFontTextStyleTitle2, UIFontWeightBold, 22.0);
    _topArtistsTitleLabel.font = titleFont;
    _topArtistsTitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    CGFloat titleH = ceil(titleFont.lineHeight);
    _topArtistsTitleLabel.frame = CGRectMake(kSectionMargin, 0, contentW, titleH);
    CGFloat y = titleH;

    if (!_topArtistsSubtitleLabel.hidden) {
        UIFont *subFont = cappedExploreFont(UIFontTextStyleSubheadline, UIFontWeightRegular, 14.0);
        _topArtistsSubtitleLabel.font = subFont;
        _topArtistsSubtitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        CGFloat subH = ceil(subFont.lineHeight);
        y += 4.0;
        _topArtistsSubtitleLabel.frame = CGRectMake(kSectionMargin, y, contentW, subH);
        y += subH;
    }

    y += 14.0;
    _artistsScrollView.frame = CGRectMake(0, y, width, kArtistCardHeight);
    CGFloat x = kSectionMargin;
    for (SGRExploreArtistCardView *card in _artistCards) {
        card.frame = CGRectMake(x, 0, kArtistCardWidth, kArtistCardHeight);
        x += kArtistCardWidth + kArtistCardGap;
    }
    CGFloat totalW = x - kArtistCardGap + kSectionMargin;
    if (rtl && totalW < width) {
        CGFloat shift = width - totalW;
        for (SGRExploreArtistCardView *card in _artistCards) {
            CGRect f = card.frame;
            f.origin.x += shift;
            card.frame = f;
        }
    }
    _artistsScrollView.contentSize = CGSizeMake(MAX(totalW, width), kArtistCardHeight);
}

- (void)layoutMoodsInWidth:(CGFloat)width contentWidth:(CGFloat)contentW rtl:(BOOL)rtl {
    UIFont *titleFont = cappedExploreFont(UIFontTextStyleTitle2, UIFontWeightBold, 22.0);
    _moodsTitleLabel.font = titleFont;
    _moodsTitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    CGFloat titleH = ceil(titleFont.lineHeight);
    _moodsTitleLabel.frame = CGRectMake(kSectionMargin, 0, contentW, titleH);

    if (!_moodTiles.count) return;
    CGFloat y = titleH + 14.0;
    CGFloat tileW = floor((contentW - kMoodTileGap) * 0.5);
    for (NSUInteger i = 0; i < _moodTiles.count; i++) {
        NSUInteger row = i / 2;
        NSUInteger col = i % 2;
        NSUInteger visualCol = rtl ? (1 - col) : col;
        CGFloat x = kSectionMargin + visualCol * (tileW + kMoodTileGap);
        CGFloat ty = y + row * (kMoodTileHeight + kMoodTileGap);
        _moodTiles[i].frame = CGRectMake(x, ty, tileW, kMoodTileHeight);
    }
}

@end

BOOL SGRExploreListHasVisibleCategoryCards(UICollectionView *list, BOOL hidesGenres) {
    if (!list || hidesGenres) return NO;
    NSMutableSet<UICollectionViewCell *> *cells = [NSMutableSet setWithArray:list.visibleCells ?: @[]];
    for (UIView *sub in list.subviews) {
        if ([sub isKindOfClass:UICollectionViewCell.class]) [cells addObject:(UICollectionViewCell *)sub];
    }
    for (UICollectionViewCell *cell in cells) {
        if (cell.hidden || cell.alpha <= 0.01 || CGRectGetHeight(cell.bounds) <= 1.0) continue;
        UIView *found = SGFirstView(cell.contentView, ^BOOL(UIView *v) {
            return !v.hidden && v.alpha > 0.01 &&
                   [v.accessibilityIdentifier isEqualToString:@"Components.UI.CategoryCardBrowse"];
        });
        if (found) return YES;
    }
    return NO;
}

static char kExploreInsetOwnerKey;

@interface SGRExploreInsetOwner : NSObject
@property (nonatomic) SGRExploreInsetOwnership state;
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, weak) UIView *experienceView;
@property (nonatomic, weak) UIGestureRecognizer *observedPan;
@property (nonatomic) BOOL reconcileScheduled;
- (void)armSettleObserverForList:(UICollectionView *)list experienceView:(UIView *)experienceView;
- (void)disarmSettleObserver;
@end

@implementation SGRExploreInsetOwner {
    CFRunLoopObserverRef _idleObserver;
}

- (void)dealloc {
    [self disarmSettleObserver];
}

- (void)disarmSettleObserver {
    if (_idleObserver) {
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), _idleObserver, kCFRunLoopDefaultMode);
        CFRelease(_idleObserver);
        _idleObserver = NULL;
    }
    if (_observedPan) {
        [_observedPan removeTarget:self action:@selector(panStateChanged:)];
        _observedPan = nil;
    }
}

- (void)armSettleObserverForList:(UICollectionView *)list experienceView:(UIView *)experienceView {
    _list = list;
    _experienceView = experienceView;

    UIGestureRecognizer *pan = list.panGestureRecognizer;
    if (pan && pan != _observedPan) {
        if (_observedPan) [_observedPan removeTarget:self action:@selector(panStateChanged:)];
        [pan addTarget:self action:@selector(panStateChanged:)];
        _observedPan = pan;
    }

    if (!_idleObserver) {
        __weak typeof(self) weakSelf = self;
        // Fires only on kCFRunLoopDefaultMode (idle during UITrackingRunLoopMode scroll/deceleration),
        // reconciling pending height once motion settles with zero NSTimer polling.
        _idleObserver = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            kCFRunLoopBeforeWaiting,
            true,
            0,
            ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
                (void)observer; (void)activity;
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                [strongSelf checkSettledAndSchedule];
            });
        if (_idleObserver) {
            CFRunLoopAddObserver(CFRunLoopGetMain(), _idleObserver, kCFRunLoopDefaultMode);
        }
    }
}

- (void)panStateChanged:(UIGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateEnded ||
        pan.state == UIGestureRecognizerStateCancelled ||
        pan.state == UIGestureRecognizerStateFailed) {
        [self checkSettledAndSchedule];
    }
}

- (void)checkSettledAndSchedule {
    UICollectionView *list = _list;
    if (!list || !_state.hasPendingHeight) {
        [self disarmSettleObserver];
        return;
    }
    if (list.dragging || list.decelerating) return;
    [self disarmSettleObserver];
    if (_reconcileScheduled) return;
    _reconcileScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_reconcileScheduled = NO;
        UICollectionView *targetList = strongSelf->_list;
        if (!targetList || !strongSelf->_state.hasPendingHeight) return;
        if (targetList.dragging || targetList.decelerating) {
            [strongSelf armSettleObserverForList:targetList experienceView:strongSelf->_experienceView];
            return;
        }
        CGFloat pending = (CGFloat)strongSelf->_state.pendingHeight;
        SGRExploreApplyListInset(targetList, strongSelf->_experienceView, pending);
    });
}

@end

@implementation SGRExploreExperienceView (InsetInterception)

+ (BOOL)interceptContentInset:(UIEdgeInsets *)inset forList:(UICollectionView *)list {
    if (!inset || !list) return NO;
    SGRExploreInsetOwner *owner = objc_getAssociatedObject(list, &kExploreInsetOwnerKey);
    if (!owner) return NO;
    SGRExploreInsetOwnership state = owner.state;
    if (state.writing || !state.active || state.committedHeight <= 0.5) return NO;

    UIEdgeInsets current = list.contentInset;
    SGRExploreInsets cur = { current.top, current.left, current.bottom, current.right };
    SGRExploreInsets inc = { inset->top, inset->left, inset->bottom, inset->right };
    SGRExploreSetterResult result = SGRExploreInterceptContentInset(state, cur, inc);
    *inset = UIEdgeInsetsMake((CGFloat)result.effectiveInset.top,
                              (CGFloat)result.effectiveInset.left,
                              (CGFloat)result.effectiveInset.bottom,
                              (CGFloat)result.effectiveInset.right);
    return result.shouldSkipOrig;
}

@end

void SGRExploreCancelDeferredInset(UICollectionView *list) {
    if (!list) return;
    SGRExploreInsetOwner *owner = objc_getAssociatedObject(list, &kExploreInsetOwnerKey);
    if (!owner) return;
    SGRExploreInsetOwnership state = owner.state;
    state.hasPendingHeight = NO;
    state.pendingHeight = 0;
    owner.state = state;
    [owner disarmSettleObserver];
}

BOOL SGRExploreHasDeferredInset(UICollectionView *list) {
    if (!list) return NO;
    SGRExploreInsetOwner *owner = objc_getAssociatedObject(list, &kExploreInsetOwnerKey);
    return owner.state.hasPendingHeight;
}

BOOL SGRExploreIsListInsetOwned(UICollectionView *list, CGFloat *committedHeight) {
    if (!list) return NO;
    SGRExploreInsetOwner *owner = objc_getAssociatedObject(list, &kExploreInsetOwnerKey);
    if (!owner || !owner.state.active) return NO;
    if (committedHeight) *committedHeight = (CGFloat)owner.state.committedHeight;
    return YES;
}

BOOL SGRExploreReleaseListInset(UICollectionView *list, UIView *experienceView) {
    if (!list) return NO;
    return SGRExploreApplyListInset(list, experienceView, 0.0);
}

BOOL SGRExploreApplyListInset(UICollectionView *list, UIView *experienceView, CGFloat desiredHeight) {
    if (!list) return NO;

    SGRExploreInsetOwner *owner = objc_getAssociatedObject(list, &kExploreInsetOwnerKey);
    if (owner.state.writing) return NO;
    CGFloat clampedDesired = MAX(0.0, desiredHeight);
    if (!owner) {
        if (clampedDesired <= 0.5) {
            if (experienceView) {
                experienceView.hidden = YES;
                if (experienceView.superview == list) [experienceView removeFromSuperview];
            }
            return NO;
        }
        owner = [SGRExploreInsetOwner new];
        objc_setAssociatedObject(list, &kExploreInsetOwnerKey, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIEdgeInsets inset = list.contentInset;
    BOOL isScrolling = list.dragging || list.decelerating;
    CGFloat currentAdjustedTop = list.adjustedContentInset.top;
    CGFloat autoTopInset = MAX(0.0, currentAdjustedTop - inset.top);
    BOOL atTopRest = SGRExploreIsAtTopRest(
        owner.state,
        (double)currentAdjustedTop,
        (double)autoTopInset,
        (double)list.contentOffset.y,
        isScrolling);

    SGRExploreCommitDecision decision = SGRExploreCommitHeight(
        owner.state,
        (double)inset.top,
        (double)clampedDesired,
        isScrolling,
        atTopRest);

    // Publish committed state BEFORE forwarding to UIKit so setContentInset: sees the new contract.
    owner.state = decision.nextState;

    if (owner.state.hasPendingHeight) {
        [owner armSettleObserverForList:list experienceView:experienceView];
    } else {
        [owner disarmSettleObserver];
    }

    CGFloat effectiveHeight = (CGFloat)decision.effectiveHeight;
    CGFloat width = list.bounds.size.width;
    if (experienceView) {
        if (effectiveHeight > 0.5 && width > 0) {
            if (experienceView.superview != list) [list addSubview:experienceView];
            experienceView.hidden = NO;
            CGRect frame = CGRectMake(0, -effectiveHeight, width, effectiveHeight);
            if (!CGRectEqualToRect(experienceView.frame, frame)) {
                experienceView.frame = frame;
            }
        } else {
            experienceView.hidden = YES;
            if (experienceView.superview == list) [experienceView removeFromSuperview];
        }
    }

    BOOL wrote = NO;
    if (decision.shouldWriteInset) {
        inset.top = (CGFloat)decision.targetTop;
        SGRExploreInsetOwnership writingState = owner.state;
        writingState.writing = YES;
        owner.state = writingState;
        list.contentInset = inset;
        writingState.writing = NO;
        owner.state = writingState;
        wrote = YES;

        // Only adjust contentOffset outside setContentInset: on genuine idle top-rest transitions.
        if (decision.shouldSnapOffsetToTop && !list.dragging && !list.decelerating) {
            list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
        }
    }

    if (!owner.state.active && !owner.state.hasPendingHeight) {
        [owner disarmSettleObserver];
        objc_setAssociatedObject(list, &kExploreInsetOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return wrote;
}
