#import "ExploreCarouselView.h"
#import "Core/SGLocalize.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Redesigned/Kit/SGRTokens.h"

static const CGFloat kSideMargin = 20.0;
static const CGFloat kTopPadding = 12.0;
static const CGFloat kFrontMaxSide = 264.0;
static const CGFloat kFrontMinSide = 176.0;
static const CGFloat kPeekReserve = 76.0;
static const CGFloat kCoverRadius = 22.0;
static const CGFloat kPeekScale1 = 0.85;
static const CGFloat kPeekScale2 = 0.72;
static const CGFloat kPeekOffset1 = 42.0;
static const CGFloat kPeekOffset2 = 74.0;
static const CGFloat kPeekDim1 = 0.24;
static const CGFloat kPeekDim2 = 0.42;

static const CGFloat kDotsTopGap = 18.0;
static const CGFloat kDotHeight = 5.0;
static const CGFloat kDotInactiveWidth = 5.0;
static const CGFloat kDotActiveWidth = 22.0;
static const CGFloat kDotGap = 6.0;

static const CGFloat kPillsTopGap = 16.0;
static const CGFloat kPillHeight = 28.0;
static const CGFloat kPillGap = 8.0;
static const CGFloat kPillPadX = 12.0;

static const CGFloat kTitleTopGap = 12.0;
static const CGFloat kSubtitleGap = 4.0;
static const CGFloat kActionsTopGap = 16.0;
static const CGFloat kActionHeight = 46.0;
static const CGFloat kActionGap = 12.0;
static const CGFloat kBottomPadding = 12.0;
static const CGFloat kSwipeCommitFraction = 0.24;
static const CGFloat kSwipeVelocityThreshold = 420.0;

@interface SGRExploreCoverCardView : UIView
@property (nonatomic, readonly) UIImageView *imageView;
@property (nonatomic, readonly) UIView *dimView;
@property (nonatomic, readonly) UIImageView *placeholderGlyph;
- (void)applyImage:(nullable UIImage *)image;
@end

@implementation SGRExploreCoverCardView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1.0];
    self.layer.cornerRadius = kCoverRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.36;
    self.layer.shadowRadius = 16.0;
    self.layer.shadowOffset = CGSizeMake(0, 10);

    _imageView = [UIImageView new];
    _imageView.contentMode = UIViewContentModeScaleAspectFill;
    _imageView.clipsToBounds = YES;
    _imageView.layer.cornerRadius = kCoverRadius;
    _imageView.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_imageView];

    UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightMedium];
    _placeholderGlyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note" withConfiguration:sym]];
    _placeholderGlyph.tintColor = [UIColor colorWithWhite:1.0 alpha:0.28];
    _placeholderGlyph.contentMode = UIViewContentModeCenter;
    [_imageView addSubview:_placeholderGlyph];

    _dimView = [UIView new];
    _dimView.backgroundColor = UIColor.blackColor;
    _dimView.alpha = 0.0;
    _dimView.userInteractionEnabled = NO;
    _dimView.layer.cornerRadius = kCoverRadius;
    _dimView.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_dimView];

    return self;
}

- (void)applyImage:(UIImage *)image {
    _imageView.image = image;
    _placeholderGlyph.hidden = (image != nil);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _imageView.frame = self.bounds;
    _placeholderGlyph.frame = self.bounds;
    _dimView.frame = self.bounds;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:kCoverRadius].CGPath;
}

@end

@interface SGRExploreCarouselView () <UIGestureRecognizerDelegate>
@end

@implementation SGRExploreCarouselView {
    UIView *_cardStackView;
    SGRExploreCoverCardView *_frontCard;
    SGRExploreCoverCardView *_peek1Card;
    SGRExploreCoverCardView *_peek2Card;
    UIView *_dotsContainer;
    NSMutableArray<UIView *> *_dotViews;
    UIScrollView *_pillsScroll;
    NSMutableArray<UIView *> *_pillViews;
    UILabel *_titleLabel;
    UILabel *_subtitleLabel;
    UIButton *_playButton;
    UIButton *_moreButton;
    UIPanGestureRecognizer *_pan;
    NSMutableDictionary<NSString *, UIImage *> *_imagesByKey;
    CGFloat _dragDeltaX;
    BOOL _dragging;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _items = @[];
    _dotViews = [NSMutableArray array];
    _pillViews = [NSMutableArray array];
    _imagesByKey = [NSMutableDictionary dictionary];

    _cardStackView = [UIView new];
    _cardStackView.clipsToBounds = NO;
    [self addSubview:_cardStackView];

    _peek2Card = [SGRExploreCoverCardView new];
    _peek1Card = [SGRExploreCoverCardView new];
    _frontCard = [SGRExploreCoverCardView new];
    [_cardStackView addSubview:_peek2Card];
    [_cardStackView addSubview:_peek1Card];
    [_cardStackView addSubview:_frontCard];

    _frontCard.isAccessibilityElement = YES;
    _frontCard.accessibilityTraits = UIAccessibilityTraitButton;
    UITapGestureRecognizer *frontTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(frontTapped)];
    [_frontCard addGestureRecognizer:frontTap];

    UITapGestureRecognizer *peek1Tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(peekTapped)];
    [_peek1Card addGestureRecognizer:peek1Tap];
    UITapGestureRecognizer *peek2Tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(peekTapped)];
    [_peek2Card addGestureRecognizer:peek2Tap];

    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    _pan.delegate = self;
    [_cardStackView addGestureRecognizer:_pan];

    _dotsContainer = [UIView new];
    _dotsContainer.userInteractionEnabled = NO;
    [self addSubview:_dotsContainer];

    _pillsScroll = [UIScrollView new];
    _pillsScroll.showsHorizontalScrollIndicator = NO;
    _pillsScroll.showsVerticalScrollIndicator = NO;
    _pillsScroll.alwaysBounceHorizontal = NO;
    _pillsScroll.clipsToBounds = NO;
    [self addSubview:_pillsScroll];

    _titleLabel = [UILabel new];
    _titleLabel.textColor = SGRPrimary();
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_titleLabel];

    _subtitleLabel = [UILabel new];
    _subtitleLabel.textColor = SGRSecondary();
    _subtitleLabel.numberOfLines = 1;
    _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_subtitleLabel];

    _playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_playButton];

    _moreButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_moreButton];

    [self styleActionButtons];
    return self;
}

- (UIView *)cardStackView { return _cardStackView; }
- (UIView *)frontCardView { return _frontCard; }
- (NSArray<UIView *> *)peekingCardViews { return @[_peek1Card, _peek2Card]; }
- (NSArray<UIView *> *)pageDotViews { return [_dotViews copy]; }
- (NSArray<UIView *> *)metadataPillViews { return [_pillViews copy]; }
- (UILabel *)titleLabel { return _titleLabel; }
- (UILabel *)subtitleLabel { return _subtitleLabel; }
- (UIButton *)playButton { return _playButton; }
- (UIButton *)moreButton { return _moreButton; }
- (NSUInteger)retainedImageCount { return _imagesByKey.count; }

static NSString *itemImageKey(SGRExploreCardItem *item) {
    if (item.uri.length) return item.uri;
    return [NSString stringWithFormat:@"%@|%@", item.title ?: @"", item.subtitle ?: @""];
}

static UIFont *cappedCarouselFont(UIFontTextStyle style, UIFontWeight weight, CGFloat maxPointSize) {
    UIFont *preferred = [UIFont preferredFontForTextStyle:style];
    CGFloat size = MIN(preferred.pointSize, maxPointSize);
    return [UIFont systemFontOfSize:size weight:weight];
}

- (void)styleActionButtons {
    SGRExploreCardItem *current = _currentIndex < _items.count ? _items[_currentIndex] : nil;
    BOOL actionable = SGRExploreIsActionableURI(current.uri);
    BOOL playing = actionable && (([_playingURIs containsObject:current.uri]) ||
                                  (_playingURI.length && [current.uri isEqualToString:_playingURI]));

    UIButtonConfiguration *playCfg = [UIButtonConfiguration filledButtonConfiguration];
    playCfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    playCfg.baseBackgroundColor = UIColor.whiteColor;
    playCfg.baseForegroundColor = UIColor.blackColor;
    playCfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 22, 0, 24);
    playCfg.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"];
    playCfg.imagePadding = 8.0;
    playCfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold];
    NSString *playTitle = playing ? SGL(@"explore.action.pause", @"Pause") : SGL(@"explore.action.play", @"Play");
    playCfg.title = playTitle;
    UIFont *playFont = cappedCarouselFont(UIFontTextStyleHeadline, UIFontWeightBold, 17.0);
    playCfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = [incoming mutableCopy];
        attrs[NSFontAttributeName] = playFont;
        return attrs;
    };
    _playButton.configuration = playCfg;
    _playButton.accessibilityLabel = playTitle;
    _playButton.enabled = actionable;
    _playButton.hidden = !actionable;

    UIButtonConfiguration *moreCfg = [UIButtonConfiguration filledButtonConfiguration];
    moreCfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    moreCfg.baseBackgroundColor = SGRReduceTransparency()
        ? SGRSolidGlassFill()
        : [UIColor colorWithWhite:1.0 alpha:SGRIncreaseContrast() ? 0.22 : 0.13];
    moreCfg.baseForegroundColor = UIColor.whiteColor;
    moreCfg.contentInsets = NSDirectionalEdgeInsetsZero;
    moreCfg.image = [UIImage systemImageNamed:@"ellipsis"];
    moreCfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    _moreButton.configuration = moreCfg;
    _moreButton.accessibilityLabel = SGL(@"explore.action.more", @"More options");
    _moreButton.enabled = actionable;
    _moreButton.hidden = !actionable;
}

- (void)setItems:(NSArray<SGRExploreCardItem *> *)items {
    _items = [items copy] ?: @[];
    if (_currentIndex >= _items.count) _currentIndex = 0;
    // Purge retained images that no longer belong to the active item set.
    NSMutableSet<NSString *> *activeKeys = [NSMutableSet setWithCapacity:_items.count];
    for (SGRExploreCardItem *item in _items) [activeKeys addObject:itemImageKey(item)];
    for (NSString *key in _imagesByKey.allKeys) {
        if (![activeKeys containsObject:key]) [_imagesByKey removeObjectForKey:key];
    }
    [self rebuildDots];
    [self refreshCurrentContentNotify:YES];
    [self setNeedsLayout];
}

- (void)purgeImages {
    [_imagesByKey removeAllObjects];
    [self applyCardImages];
}

- (void)setReferenceDate:(NSDate *)referenceDate {
    _referenceDate = referenceDate;
    [self rebuildMetadataPills];
    [self setNeedsLayout];
}

- (void)setCalendar:(NSCalendar *)calendar {
    _calendar = calendar;
    [self rebuildMetadataPills];
    [self setNeedsLayout];
}

- (void)setPlayingURI:(NSString *)playingURI {
    if ((_playingURI == playingURI) || [_playingURI isEqualToString:playingURI]) return;
    _playingURI = [playingURI copy];
    _playingURIs = playingURI.length ? [NSSet setWithObject:playingURI] : [NSSet set];
    [self styleActionButtons];
}

- (void)setPlayingURIs:(NSSet<NSString *> *)playingURIs {
    NSSet<NSString *> *next = playingURIs ? [playingURIs copy] : [NSSet set];
    if ([_playingURIs isEqualToSet:next]) return;
    _playingURIs = next;
    _playingURI = next.anyObject;
    [self styleActionButtons];
}

- (void)setImage:(UIImage *)image forItemURI:(NSString *)uri {
    if (!uri.length) return;
    // Ignore stale image deliveries for items no longer in the active stack.
    BOOL needed = NO;
    for (SGRExploreCardItem *item in _items) {
        if ([itemImageKey(item) isEqualToString:uri]) { needed = YES; break; }
    }
    if (!needed) {
        [_imagesByKey removeObjectForKey:uri];
        return;
    }
    if (image) _imagesByKey[uri] = image;
    else [_imagesByKey removeObjectForKey:uri];
    [self applyCardImages];
    if (_currentIndex < _items.count) {
        SGRExploreCardItem *current = _items[_currentIndex];
        if ([itemImageKey(current) isEqualToString:uri] && _onCurrentItemChanged) {
            _onCurrentItemChanged(current, _currentIndex, image);
        }
    }
}

- (UIImage *)currentCoverImage {
    if (_currentIndex >= _items.count) return nil;
    return _imagesByKey[itemImageKey(_items[_currentIndex])];
}

- (void)setCurrentIndex:(NSUInteger)index animated:(BOOL)animated {
    if (!_items.count) return;
    NSUInteger clamped = MIN(index, _items.count - 1);
    BOOL changed = (clamped != _currentIndex);
    _currentIndex = clamped;
    _dragDeltaX = 0;
    _dragging = NO;

    void (^update)(void) = ^{
        [self refreshCurrentContentNotify:changed];
        [self layoutCardStackWithDrag:0];
        [self layoutDots];
    };
    BOOL shouldAnimate = animated && !SGRReduceMotion() && !SGRMotionHeldForPowerOrHeat();
    if (shouldAnimate) {
        SGRAnimate(SGRMotionLayout, update, nil);
    } else {
        update();
    }
    [self setNeedsLayout];
}

- (void)rebuildDots {
    for (UIView *dot in _dotViews) [dot removeFromSuperview];
    [_dotViews removeAllObjects];
    if (_items.count <= 1) {
        _dotsContainer.hidden = YES;
        return;
    }
    _dotsContainer.hidden = NO;
    for (NSUInteger i = 0; i < _items.count; i++) {
        UIView *dot = [UIView new];
        dot.layer.cornerRadius = kDotHeight * 0.5;
        dot.layer.cornerCurve = kCACornerCurveContinuous;
        [_dotsContainer addSubview:dot];
        [_dotViews addObject:dot];
    }
}

- (void)rebuildMetadataPills {
    for (UIView *pill in _pillViews) [pill removeFromSuperview];
    [_pillViews removeAllObjects];
    if (_currentIndex >= _items.count) {
        _pillsScroll.hidden = YES;
        return;
    }
    SGRExploreCardItem *current = _items[_currentIndex];
    NSArray<NSString *> *texts = SGRExploreMetadataPills(current, _referenceDate ?: NSDate.date, _calendar);
    _pillsScroll.hidden = (texts.count == 0);
    UIFont *pillFont = cappedCarouselFont(UIFontTextStyleCaption1, UIFontWeightSemibold, 13.0);
    UIColor *pillFill = SGRReduceTransparency()
        ? SGRSolidGlassFill()
        : [UIColor colorWithWhite:1.0 alpha:SGRIncreaseContrast() ? 0.22 : 0.12];
    for (NSString *text in texts) {
        UIView *pill = [UIView new];
        pill.backgroundColor = pillFill;
        pill.layer.cornerRadius = kPillHeight * 0.5;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.clipsToBounds = YES;

        UILabel *label = [UILabel new];
        label.text = text;
        label.font = pillFont;
        label.textColor = [UIColor colorWithWhite:1.0 alpha:0.94];
        label.textAlignment = NSTextAlignmentCenter;
        label.tag = 101;
        [pill addSubview:label];

        [_pillsScroll addSubview:pill];
        [_pillViews addObject:pill];
    }
}

- (void)applyCardImages {
    SGRExploreCardItem *c0 = _currentIndex < _items.count ? _items[_currentIndex] : nil;
    SGRExploreCardItem *c1 = (_currentIndex + 1) < _items.count ? _items[_currentIndex + 1] : nil;
    SGRExploreCardItem *c2 = (_currentIndex + 2) < _items.count ? _items[_currentIndex + 2] : nil;

    [_frontCard applyImage:c0 ? _imagesByKey[itemImageKey(c0)] : nil];
    [_peek1Card applyImage:c1 ? _imagesByKey[itemImageKey(c1)] : nil];
    [_peek2Card applyImage:c2 ? _imagesByKey[itemImageKey(c2)] : nil];
    _frontCard.accessibilityLabel = c0 ? (c0.subtitle.length ? [NSString stringWithFormat:@"%@, %@", c0.title, c0.subtitle] : c0.title) : nil;
}

- (void)refreshCurrentContentNotify:(BOOL)notify {
    [self applyCardImages];
    [self rebuildMetadataPills];
    SGRExploreCardItem *current = _currentIndex < _items.count ? _items[_currentIndex] : nil;
    _titleLabel.text = current.title;
    _subtitleLabel.text = current.subtitle;
    _subtitleLabel.hidden = !current.subtitle.length;
    [self styleActionButtons];
    if (notify && current && _onCurrentItemChanged) {
        _onCurrentItemChanged(current, _currentIndex, _imagesByKey[itemImageKey(current)]);
    }
}

#pragma mark - Gestures & Actions

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer != _pan) return YES;
    if (_items.count <= 1) return NO;
    CGPoint velocity = [_pan velocityInView:_cardStackView];
    return fabs(velocity.x) > fabs(velocity.y);
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (_items.count <= 1) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat rawTx = [pan translationInView:_cardStackView].x;
    // Normalize so negative progress means advancing to next card, positive means going to previous card.
    CGFloat directionalTx = rtl ? -rawTx : rawTx;
    CGFloat frontSide = [self frontSideForWidth:self.bounds.size.width];

    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        _dragging = YES;
        BOOL atStart = (_currentIndex == 0 && directionalTx > 0);
        BOOL atEnd = (_currentIndex + 1 >= _items.count && directionalTx < 0);
        _dragDeltaX = (atStart || atEnd) ? (directionalTx * 0.28) : directionalTx;
        [self layoutCardStackWithDrag:_dragDeltaX];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat rawVx = [pan velocityInView:_cardStackView].x;
        CGFloat directionalVx = rtl ? -rawVx : rawVx;
        NSUInteger target = _currentIndex;
        if ((directionalTx < -frontSide * kSwipeCommitFraction || directionalVx < -kSwipeVelocityThreshold) && _currentIndex + 1 < _items.count) {
            target = _currentIndex + 1;
        } else if ((directionalTx > frontSide * kSwipeCommitFraction || directionalVx > kSwipeVelocityThreshold) && _currentIndex > 0) {
            target = _currentIndex - 1;
        }
        [self setCurrentIndex:target animated:YES];
    }
}

- (void)frontTapped {
    if (_currentIndex >= _items.count) return;
    SGRExploreCardItem *item = _items[_currentIndex];
    if (_onSelectItem) _onSelectItem(item);
    else if (_onPlayItem) _onPlayItem(item);
}

- (void)peekTapped {
    if (_currentIndex + 1 < _items.count) {
        [self setCurrentIndex:_currentIndex + 1 animated:YES];
    }
}

- (void)playTapped {
    if (_currentIndex >= _items.count) return;
    if (_onPlayItem) _onPlayItem(_items[_currentIndex]);
}

- (void)moreTapped {
    if (_currentIndex >= _items.count) return;
    if (_onMoreItem) _onMoreItem(_items[_currentIndex], _moreButton);
}

#pragma mark - Layout

- (CGFloat)frontSideForWidth:(CGFloat)width {
    if (width <= 0) return kFrontMinSide;
    CGFloat available = width - 2.0 * kSideMargin - kPeekReserve;
    return floor(MAX(kFrontMinSide, MIN(kFrontMaxSide, available)));
}

- (void)layoutCardStackWithDrag:(CGFloat)directionalDrag {
    CGFloat width = self.bounds.size.width;
    if (width <= 0) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat side = [self frontSideForWidth:width];
    CGFloat sign = rtl ? -1.0 : 1.0;

    CGFloat frontX = rtl ? (width - kSideMargin - side) : kSideMargin;
    CGFloat frontCenterX = frontX + side * 0.5;
    CGFloat centerY = side * 0.5;

    CGFloat advanceProgress = MAX(0.0, MIN(1.0, -directionalDrag / MAX(1.0, side)));
    CGFloat physicalDrag = rtl ? -directionalDrag : directionalDrag;

    _frontCard.hidden = (_items.count == 0);
    _frontCard.bounds = CGRectMake(0, 0, side, side);
    _frontCard.center = CGPointMake(frontCenterX + physicalDrag, centerY);
    _frontCard.layer.zPosition = 2;
    _frontCard.alpha = MAX(0.45, 1.0 - advanceProgress * 0.45);
    if (SGRReduceMotion()) {
        _frontCard.transform = CGAffineTransformIdentity;
    } else {
        CGFloat tilt = (physicalDrag / MAX(1.0, side)) * 0.04;
        _frontCard.transform = CGAffineTransformMakeRotation(tilt);
    }

    BOOL hasPeek1 = (_currentIndex + 1) < _items.count;
    _peek1Card.hidden = !hasPeek1;
    if (hasPeek1) {
        CGFloat scale = kPeekScale1 + (1.0 - kPeekScale1) * advanceProgress;
        CGFloat peekSpan = side * scale;
        CGFloat peekTrailOffset = kPeekOffset1 * (1.0 - advanceProgress);
        CGFloat peekCenterX = frontCenterX + sign * (side * 0.5 + peekTrailOffset - peekSpan * 0.5);
        _peek1Card.transform = CGAffineTransformIdentity;
        _peek1Card.bounds = CGRectMake(0, 0, side, side);
        _peek1Card.center = CGPointMake(peekCenterX, centerY);
        _peek1Card.transform = CGAffineTransformMakeScale(scale, scale);
        _peek1Card.dimView.alpha = kPeekDim1 * (1.0 - advanceProgress);
        _peek1Card.layer.zPosition = 1;
    }

    BOOL hasPeek2 = (_currentIndex + 2) < _items.count;
    _peek2Card.hidden = !hasPeek2;
    if (hasPeek2) {
        CGFloat scale = kPeekScale2 + (kPeekScale1 - kPeekScale2) * advanceProgress;
        CGFloat peekSpan = side * scale;
        CGFloat peekTrailOffset = kPeekOffset2 + (kPeekOffset1 - kPeekOffset2) * advanceProgress;
        CGFloat peekCenterX = frontCenterX + sign * (side * 0.5 + peekTrailOffset - peekSpan * 0.5);
        _peek2Card.transform = CGAffineTransformIdentity;
        _peek2Card.bounds = CGRectMake(0, 0, side, side);
        _peek2Card.center = CGPointMake(peekCenterX, centerY);
        _peek2Card.transform = CGAffineTransformMakeScale(scale, scale);
        _peek2Card.dimView.alpha = kPeekDim2 + (kPeekDim1 - kPeekDim2) * advanceProgress;
        _peek2Card.layer.zPosition = 0;
    }
}

- (void)layoutDots {
    if (_dotsContainer.hidden || !_dotViews.count) return;
    CGFloat totalWidth = 0;
    for (NSUInteger i = 0; i < _dotViews.count; i++) {
        totalWidth += (i == _currentIndex) ? kDotActiveWidth : kDotInactiveWidth;
        if (i + 1 < _dotViews.count) totalWidth += kDotGap;
    }
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = floor((_dotsContainer.bounds.size.width - totalWidth) * 0.5);
    for (NSUInteger step = 0; step < _dotViews.count; step++) {
        NSUInteger idx = rtl ? (_dotViews.count - 1 - step) : step;
        UIView *dot = _dotViews[idx];
        BOOL active = (idx == _currentIndex);
        CGFloat w = active ? kDotActiveWidth : kDotInactiveWidth;
        dot.frame = CGRectMake(x, 0, w, kDotHeight);
        dot.backgroundColor = active ? UIColor.whiteColor : [UIColor colorWithWhite:1.0 alpha:0.35];
        x += w + kDotGap;
    }
}

- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    if (!_items.count || width <= 0) return 0;
    CGFloat y = kTopPadding + [self frontSideForWidth:width];
    if (_items.count > 1) {
        y += kDotsTopGap + kDotHeight;
    }
    SGRExploreCardItem *current = _currentIndex < _items.count ? _items[_currentIndex] : _items.firstObject;
    NSArray<NSString *> *pills = SGRExploreMetadataPills(current, _referenceDate ?: NSDate.date, _calendar);
    if (pills.count) {
        y += kPillsTopGap + kPillHeight;
    }
    UIFont *titleFont = cappedCarouselFont(UIFontTextStyleTitle1, UIFontWeightHeavy, 26.0);
    _titleLabel.font = titleFont;
    CGFloat textWidth = MAX(1.0, width - 2.0 * kSideMargin);
    CGFloat titleHeight = ceil([_titleLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    titleHeight = MIN(titleHeight, ceil(titleFont.lineHeight * 2.0 + 2.0));
    y += (pills.count ? kTitleTopGap : kPillsTopGap) + MAX(ceil(titleFont.lineHeight), titleHeight);

    if (current.subtitle.length) {
        UIFont *subFont = cappedCarouselFont(UIFontTextStyleSubheadline, UIFontWeightRegular, 16.0);
        y += kSubtitleGap + ceil(subFont.lineHeight);
    }
    if (SGRExploreIsActionableURI(current.uri)) {
        y += kActionsTopGap + kActionHeight + kBottomPadding;
    } else {
        y += kBottomPadding;
    }
    return ceil(y);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 0 || !_items.count) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat textWidth = MAX(1.0, width - 2.0 * kSideMargin);

    CGFloat side = [self frontSideForWidth:width];
    _cardStackView.frame = CGRectMake(0, kTopPadding, width, side);
    [self layoutCardStackWithDrag:_dragging ? _dragDeltaX : 0];
    CGFloat y = CGRectGetMaxY(_cardStackView.frame);

    if (!_dotsContainer.hidden) {
        y += kDotsTopGap;
        _dotsContainer.frame = CGRectMake(0, y, width, kDotHeight);
        [self layoutDots];
        y = CGRectGetMaxY(_dotsContainer.frame);
    }

    if (!_pillsScroll.hidden && _pillViews.count) {
        y += kPillsTopGap;
        _pillsScroll.frame = CGRectMake(kSideMargin, y, textWidth, kPillHeight);
        CGFloat x = 0;
        for (UIView *pill in _pillViews) {
            UILabel *label = [pill viewWithTag:101];
            CGFloat textW = ceil([label sizeThatFits:CGSizeMake(CGFLOAT_MAX, kPillHeight)].width);
            CGFloat pillW = textW + 2.0 * kPillPadX;
            pill.frame = CGRectMake(x, 0, pillW, kPillHeight);
            label.frame = CGRectMake(kPillPadX, 0, textW, kPillHeight);
            x += pillW + kPillGap;
        }
        CGFloat totalW = MAX(0, x - kPillGap);
        if (rtl && totalW < textWidth) {
            CGFloat shift = textWidth - totalW;
            for (UIView *pill in _pillViews) {
                CGRect f = pill.frame;
                f.origin.x += shift;
                pill.frame = f;
            }
        }
        _pillsScroll.contentSize = CGSizeMake(MAX(totalW, textWidth), kPillHeight);
        y = CGRectGetMaxY(_pillsScroll.frame);
    }

    UIFont *titleFont = cappedCarouselFont(UIFontTextStyleTitle1, UIFontWeightHeavy, 26.0);
    _titleLabel.font = titleFont;
    _titleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    CGFloat titleH = MIN(ceil([_titleLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height),
                         ceil(titleFont.lineHeight * 2.0 + 2.0));
    y += _pillViews.count ? kTitleTopGap : kPillsTopGap;
    _titleLabel.frame = CGRectMake(kSideMargin, y, textWidth, MAX(ceil(titleFont.lineHeight), titleH));
    y = CGRectGetMaxY(_titleLabel.frame);

    if (!_subtitleLabel.hidden) {
        UIFont *subFont = cappedCarouselFont(UIFontTextStyleSubheadline, UIFontWeightRegular, 16.0);
        _subtitleLabel.font = subFont;
        _subtitleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        CGFloat subH = ceil(subFont.lineHeight);
        y += kSubtitleGap;
        _subtitleLabel.frame = CGRectMake(kSideMargin, y, textWidth, subH);
        y = CGRectGetMaxY(_subtitleLabel.frame);
    }

    y += kActionsTopGap;
    CGSize playFit = [_playButton sizeThatFits:CGSizeMake(textWidth - kActionHeight - kActionGap, kActionHeight)];
    CGFloat playW = MAX(124.0, MIN(textWidth - kActionHeight - kActionGap, ceil(playFit.width)));
    if (rtl) {
        _playButton.frame = CGRectMake(width - kSideMargin - playW, y, playW, kActionHeight);
        _moreButton.frame = CGRectMake(CGRectGetMinX(_playButton.frame) - kActionGap - kActionHeight, y, kActionHeight, kActionHeight);
    } else {
        _playButton.frame = CGRectMake(kSideMargin, y, playW, kActionHeight);
        _moreButton.frame = CGRectMake(CGRectGetMaxX(_playButton.frame) + kActionGap, y, kActionHeight, kActionHeight);
    }
}

@end
