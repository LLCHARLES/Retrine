#import "Core/SGViewTree.h"
#import "Redesigned/Kit/SGRRefit.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

static SGBackgroundMode backgroundMode;
SGBackgroundMode SGBackgroundEffectiveMode(void) { return backgroundMode; }
NSNotificationName const SGAppBackgroundChanged = @"SGAppBackgroundChanged";

extern BOOL fixtureReduceTransparency, fixtureContrast;
extern BOOL fixtureLeadingStar;

static void layoutSection(UICollectionViewCell *cell) {
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
}

@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow @end

@interface LikedFixtureList : UICollectionView
@property (nonatomic) BOOL scanned;
@property (nonatomic, weak) UICollectionViewCell *liked;
@property (nonatomic, strong) UICollectionViewCell *popular;
@end
@implementation LikedFixtureList
- (NSArray<UICollectionViewCell *> *)visibleCells {
    self.scanned = YES;
    if (!self.liked) return @[];
    return self.popular ? @[self.liked, self.popular] : @[self.liked];
}
@end

static UICollectionViewCell *earlyLikedRow(UIView *page) {
    LikedFixtureList *list = [[LikedFixtureList alloc] initWithFrame:CGRectMake(0, 0, 320, 64)
                                               collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    UICollectionViewCell *cell = (id)box(list, _TtC12Element_List18CollectionViewCell.class, list.bounds, nil);
    list.liked = cell;
    UIView *row = box(cell.contentView, UIView.class, CGRectZero, @"Components.UI.LikedSongs.Row");
    UIView *content = box(row, UIView.class, CGRectZero, nil);
    row.backgroundColor = content.backgroundColor = UIColor.blackColor;
    UIView *avatar = box(content, UIButton.class, CGRectMake(12, 8, 48, 48), @"artist-avatar");
    UIView *disc = box(avatar, UIView.class, CGRectMake(28, 28, 26, 26.125), nil);
    disc.backgroundColor = UIColor.blackColor;
    box(disc, UIImageView.class, CGRectMake(4, 4, 16, 16), nil);
    label(content, cell.bounds, @"12 liked songs", 15, UIColor.whiteColor, nil);
    layoutSection(cell);
    HARNESS_CHECK(!row.layer.shadowOpacity && !content.layer.shadowOpacity && !avatar.layer.shadowOpacity);
    HARNESS_CHECK(disc.layer.shadowOpacity > 0 && [disc.backgroundColor isEqual:UIColor.clearColor]);
    row.frame = content.frame = cell.bounds;
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page));
    HARNESS_CHECK([row.subviews.firstObject isKindOfClass:UIVisualEffectView.class]);
    return cell;
}

static void verifyLikedRow(UICollectionViewCell *cell, UIView *page, UIView *header, MockArtistPageController *root) {
    LikedFixtureList *list = (id)cell.superview;
    UIView *row = cell.contentView.subviews.firstObject;
    HARNESS_CHECK([SGRArtistLikedLabelForPage(page) isEqual:@"12 liked songs"] && SGRArtistLikedRowForPage(page) == row);
    list.popular = [[UICollectionViewCell alloc] initWithFrame:list.bounds];
    UIView *loaded = box(list.popular.contentView, UIView.class, list.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    UIImageView *art = (id)box(loaded, UIImageView.class, CGRectMake(0, 0, 40, 40), nil);
    art.image = veilRedStill();
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id style = [prefs objectForKey:SGRKeyArtistLikedStyle], hidden = [prefs objectForKey:SGRKeyArtistHideLikedPill];
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStylePill);
    list.scanned = NO;
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    UIView *avatar = SGRFindByIdentifier(row, @"artist-avatar", NULL);
    UIView *card = row.subviews.firstObject;
    HARNESS_CHECK([card isKindOfClass:UIVisualEffectView.class] && CGRectContainsRect(card.frame, CGRectInset(avatar.frame, -4, -4)));
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", NULL);
    NSString *identifier = more.accessibilityIdentifier;
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-1Xyo4u8uXC1ZmMpatF05PJ";
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!SGRArtistPageArtist(page, NULL) && !SGRArtistLikedLabelForPage(page));
    HARNESS_CHECK(card.superview == row && CGRectEqualToRect(card.frame, CGRectMake(4, 2, 312, 60)));
    more.accessibilityIdentifier = identifier;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(card.superview == row && SGRArtistLikedRowForPage(page) == row);
    extern NSURL *artistHarnessRoute;
    NSURL *savedRoute = artistHarnessRoute;
    [page bringSubviewToFront:list];
    list.center = CGPointMake(CGRectGetMidX(page.bounds), CGRectGetMidY(page.bounds));
    UIWindow *window = cell.window;
    __block BOOL selected = NO;
    UIControl *action = [UIControl new];
    [action addAction:[UIAction actionWithHandler:^(UIAction *sender) {
        selected = YES;
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:action];
    for (NSNumber *x in @[@36, @160]) {
        artistHarnessRoute = nil;
        selected = NO;
        action.enabled = YES;
        CGPoint point = [cell convertPoint:CGPointMake(x.doubleValue, 32) toView:window];
        UIView *target = [window hitTest:point withEvent:nil];
        HARNESS_CHECK([target isDescendantOfView:cell] && [list touchesShouldCancelInContentView:target]);
        HARNESS_CHECK(!target.isAccessibilityElement && target.accessibilityElementsHidden);
        SGHarnessTap(window, point);
        HARNESS_AWAIT(selected);
        HARNESS_CHECK(!artistHarnessRoute);
        action.enabled = NO;
        selected = NO;
        SGHarnessTap(window, point);
        HARNESS_AWAIT([artistHarnessRoute.absoluteString isEqual:@"spotify:user:_:collection:artist:7n2wHs1TKAczGzO7Dd2rGr"]);
        HARNESS_CHECK(!selected);
    }
    [action removeFromSuperview];
    artistHarnessRoute = savedRoute;
    [cell prepareForReuse];
    HARNESS_CHECK(!card.superview && cell.contentView.subviews.count == 1);
    [cell layoutIfNeeded];
    HARNESS_CHECK([row.subviews.firstObject isKindOfClass:UIVisualEffectView.class]);
    UIView *content = avatar.superview;
    [row removeFromSuperview];
    row = box(cell.contentView, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class,
              cell.bounds, @"Components.UI.LikedSongs.Row");
    [row addSubview:content];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(SGRArtistLikedRowForPage(page) == row && [row.subviews.firstObject isKindOfClass:UIVisualEffectView.class]);
    [row.subviews.firstObject removeFromSuperview];
    HARNESS_AWAIT([row.subviews.firstObject isKindOfClass:UIVisualEffectView.class]);
    list.scanned = NO;
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStyleCovers);
    SGSetEnabled(SGRKeyArtistHideLikedPill, YES);
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    HARNESS_CHECK(row.subviews.count == 1 && cell.contentView.subviews.count == 1);
    SGSetEnabled(SGRKeyArtistHideLikedPill, NO);
    UICollectionViewLayoutAttributes *fit = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:discPath(0)];
    fit.frame = cell.bounds;
    [cell preferredLayoutAttributesFittingAttributes:fit];
    HARNESS_CHECK(!list.scanned && !SGRArtistLikedForPage(page).covers.count);
    layoutSection(cell);
    HARNESS_CHECK(list.scanned && SGRArtistLikedForPage(page).covers.firstObject == art.image);
    HARNESS_CHECK(CGRectContainsRect(row.subviews.firstObject.frame, CGRectInset(avatar.frame, -4, -4)));
    list.scanned = NO;
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStyleHeader);
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned && !SGRArtistLikedForPage(page).covers.count);
    HARNESS_CHECK(row.subviews.count == 1 && cell.contentView.subviews.count == 1);
    NSURL *original = root.fixtureURI;
    root.fixtureURI = [NSURL URLWithString:@"spotify:artist:1Xyo4u8uXC1ZmMpatF05PJ"];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-1Xyo4u8uXC1ZmMpatF05PJ";
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page) && !SGRArtistLikedRowForPage(page));
    [header setNeedsLayout];
    [header layoutIfNeeded];
    layoutSection(cell);
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page) && !SGRArtistLikedRowForPage(page));
    [list removeFromSuperview];
    [prefs setObject:style forKey:SGRKeyArtistLikedStyle];
    [prefs setObject:hidden forKey:SGRKeyArtistHideLikedPill];
    SGPrefsChanged();
    more.accessibilityIdentifier = identifier;
    root.fixtureURI = original;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page));
}

static CGFloat sectionLinear(CGFloat value) {
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

static UIColor *checkCardInk(UIView *card, UILabel *label, BOOL solid, CGFloat minimum) {
    UIVisualEffectView *pane = (id)card.subviews.firstObject;
    HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && !!pane.effect == !solid &&
                  !pane.userInteractionEnabled && CGRectEqualToRect(pane.frame, card.bounds));
    HARNESS_CHECK(sameColor(label.textColor, UIColor.whiteColor));
    CAGradientLayer *film = nil;
    for (CALayer *layer in pane.contentView.layer.sublayers)
        if ([layer isKindOfClass:CAGradientLayer.class]) film = (id)layer;
    HARNESS_CHECK(film.colors.count && CGRectEqualToRect(film.frame, card.bounds));
    for (id color in film.colors) {
        CGFloat r, g, b, a;
        HARNESS_CHECK([[UIColor colorWithCGColor:(__bridge CGColorRef)color] getRed:&r green:&g blue:&b alpha:&a]);
        if (solid) HARNESS_CHECK(a == 1);
        CGFloat luminance = 0.2126 * sectionLinear(r * a + 1 - a) + 0.7152 * sectionLinear(g * a + 1 - a) +
                            0.0722 * sectionLinear(b * a + 1 - a);
        HARNESS_CHECK(1.05 / (luminance + 0.05) >= minimum);
    }
    return [UIColor colorWithCGColor:(__bridge CGColorRef)film.colors.firstObject];
}

@interface FixtureSwipeView : UIView @end
@implementation FixtureSwipeView @end
@interface _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton : UIButton @end
@implementation _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton @end

static UIView *sectionArrow(UIView *heading) {
    UIView *arrow = nil;
    for (UIView *child in heading.subviews) {
        if (child.hidden || child.alpha == 0) continue;
        if (([child isKindOfClass:UIButton.class] && [(UIButton *)child currentImage]) ||
            ([child isKindOfClass:UIImageView.class] && [(UIImageView *)child image])) {
            HARNESS_CHECK(!arrow);
            arrow = child;
        }
    }
    return arrow;
}

@interface _TtC12Element_List21SupplementaryItemView : UICollectionViewCell @end
@implementation _TtC12Element_List21SupplementaryItemView @end

static UIView *shelfHeading(UICollectionViewCell *supplement) {
    UIView *element = box(supplement.contentView, UIView.class, supplement.contentView.bounds, nil);
    return box(element, UIView.class, element.bounds, @"Components.UI.SectionHeadingHome");
}

static BOOL deferFirstCarousel, keepFittedHeights;
@interface DeferredCarouselCell : _TtC12Element_List18CollectionViewCell @end
@implementation DeferredCarouselCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    if (keepFittedHeights || (deferFirstCarousel && attributes.indexPath.item == 4)) return attributes;
    return [super preferredLayoutAttributesFittingAttributes:attributes];
}
@end

@interface FeaturingShelfSource : SGRListSource
@property (nonatomic) BOOL delayed;
@property (nonatomic, weak) UICollectionViewCell *supplement;
@end
@implementation FeaturingShelfSource
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [super collectionView:list cellForItemAtIndexPath:path];
    NSArray *item = self.items[path.item];
    if (item.count < 3) return cell;
    UIView *content = cell.contentView.subviews.firstObject;
    UICollectionView *carousel = [[UICollectionView alloc] initWithFrame:content.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    [content addSubview:carousel];
    if (self.delayed) carousel.accessibilityIdentifier = @"Fixture.Carousel";
    UIView *cards = box(carousel, UIScrollView.class, CGRectMake(16, 39, 288, 188), nil);
    label(cards, cards.bounds, @"The Weeknd, Ariana Grande, Madonna", 13, UIColor.whiteColor, @"Encore.Label-internal");
    UICollectionViewCell *supplement = (UICollectionViewCell *)box(carousel, _TtC12Element_List21SupplementaryItemView.class, CGRectMake(16, 0, 288, 23), nil);
    supplement.hidden = [item[2] boolValue];
    if (self.delayed && !supplement.hidden) {
        self.supplement = supplement;
        return cell;
    }
    UIView *heading = shelfHeading(supplement);
    label(heading, heading.bounds, @"The Weeknd 피처링", 19, UIColor.whiteColor, @"Encore.Label-internal");
    return cell;
}
@end

static void verifyOffscreenSections(UIView *host) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id latest = [prefs objectForKey:SGRKeyArtistHideLatest];
    id popular = [prefs objectForKey:SGRKeyArtistHidePopular];
    SGSetEnabled(SGRKeyArtistHideFeaturing, NO);
    SGSetEnabled(SGRKeyArtistHideLatest, NO);
    __attribute__((objc_precise_lifetime)) FeaturingShelfSource *source = [FeaturingShelfSource new];
    NSMutableArray *items = [@[@[@"", @320], @[@"", @112], @[@"", @12], @[@"", @227, @NO]] mutableCopy];
    for (NSInteger i = 0; i < 40; i++) [items addObject:@[@"", @40]];
    source.items = items;
    source.delayed = YES;
    UICollectionView *list = scrollList(host, 40);
    list.traitOverrides.displayScale = 2;
    list.prefetchingEnabled = NO;
    list.frame = CGRectMake(0, 0, 320, 720);
    [list registerClass:DeferredCarouselCell.class forCellWithReuseIdentifier:@"cell"];
    list.dataSource = source;
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 2271 && source.supplement);
    keepFittedHeights = YES;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    list.contentOffset = CGPointMake(0, 1400);
    [list layoutIfNeeded];
    HARNESS_AWAIT(![list cellForItemAtIndexPath:discPath(0)] && ![list cellForItemAtIndexPath:discPath(3)]);
    for (NSString *key in @[SGRKeyArtistHideFeaturing, SGRKeyArtistHidePopular]) {
        SGSetEnabled(key, ![prefs boolForKey:key]);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        __block BOOL reconciled = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ reconciled = YES; });
        HARNESS_AWAIT(reconciled);
        NSDictionary *heights = SGRPageMeasurements(layout).sgr_pageRowHeights;
        HARNESS_CHECK([heights[discPath(0)] isEqual:@320] && [heights[discPath(1)] isEqual:@112] &&
                      [heights[discPath(2)] isEqual:@12] && [heights[discPath(3)] isEqual:@227]);
        [layout invalidateLayout];
        [list layoutIfNeeded];
        HARNESS_CHECK(list.contentSize.height == 2271 && list.contentOffset.y == 1400);
        HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 320);
    }
    SGSetEnabled(SGRKeyArtistHideFeaturing, NO);
    list.contentOffset = CGPointZero;
    [list layoutIfNeeded];
    HARNESS_AWAIT(source.supplement.window);
    UICollectionViewCell *supplement = source.supplement;
    UIView *heading = shelfHeading(supplement);
    label(heading, heading.bounds, @"The Weeknd 피처링", 20, UIColor.whiteColor, @"Encore.Label");
    [supplement setNeedsLayout];
    [supplement layoutIfNeeded];
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:discPath(1)];
    HARNESS_CHECK(cell);
    UIView *row = box(cell.contentView.subviews.firstObject, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class,
                      cell.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    label(row, CGRectMake(96, 8, 180, 15), @"New", 12, UIColor.whiteColor, @"Encore.Label");
    label(row, CGRectMake(96, 24, 180, 24), @"Record", 16, UIColor.whiteColor, @"Encore.Label");
    [row setNeedsLayout];
    [row layoutIfNeeded];
    __block BOOL laidOut = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ laidOut = YES; });
    HARNESS_AWAIT(laidOut);
    list.contentOffset = CGPointMake(0, 1400);
    [list layoutIfNeeded];
    HARNESS_AWAIT(![list cellForItemAtIndexPath:discPath(0)] && ![list cellForItemAtIndexPath:discPath(1)] &&
                  ![list cellForItemAtIndexPath:discPath(2)] && ![list cellForItemAtIndexPath:discPath(3)]);
    SGSetEnabled(SGRKeyArtistHideLatest, YES);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    HARNESS_AWAIT(list.contentSize.height == 2159);
    SGSetEnabled(SGRKeyArtistHideFeaturing, YES);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    HARNESS_AWAIT(list.contentSize.height == 1920);
    HARNESS_CHECK(![list cellForItemAtIndexPath:discPath(3)]);
    NSDictionary *heights = SGRPageMeasurements(layout).sgr_pageRowHeights;
    HARNESS_CHECK([heights[discPath(0)] isEqual:@320] && [heights[discPath(1)] isEqual:@0] &&
                  [heights[discPath(2)] isEqual:@0] && [heights[discPath(3)] isEqual:@0]);
    keepFittedHeights = NO;
    [list removeFromSuperview];
    [prefs setObject:latest forKey:SGRKeyArtistHideLatest];
    [prefs setObject:popular forKey:SGRKeyArtistHidePopular];
    SGPrefsChanged();
}

static void verifyFeaturing(UIView *page, UIView *header, UILabel *barName) {
    UILabel *title = (id)SGRFindByIdentifier(header, @"Encore.AdaptiveTitle-internal", NULL);
    HARNESS_CHECK([title isKindOfClass:UILabel.class]);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id saved = [prefs objectForKey:SGRKeyArtistHideFeaturing];
    [prefs removeObjectForKey:SGRKeyArtistHideFeaturing];
    SGPrefsChanged();
    UIView *host = box(page, _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView.class,
                       CGRectMake(0, 0, 320, 640), nil);
    host.traitOverrides.displayScale = 2;
    UICollectionView *list = scrollList(host, 40);
    list.frame = host.bounds;
    __attribute__((objc_precise_lifetime)) SGRListSource *source = [SGRListSource new];
    source.items = @[
        @[@"Components.UI.SectionHeadingHome", @36, @"Popular"], @[@"Components.UI.RetrievalRowElementUI", @64, @"Stitches"],
        @[@"", @16], @[@"Components.UI.SectionHeadingHome", @36, @"Featuring Shawn Mendes"],
        @[@"Components.UI.HomeCard", @96], @[@"Components.UI.HomeCard", @80],
        @[@"", @16], @[@"Components.UI.SectionHeadingHome", @36, @"Fans also like"], @[@"Components.UI.HomeCard", @96],
        @[@"", @16], @[@"Components.UI.SectionHeadingHome", @36, @"Appears on"], @[@"Components.UI.HomeCard", @96]
    ];
    list.dataSource = source;
    NSArray *shown = @[@36, @64, @16, @36, @96, @80, @16, @36, @96, @16, @36, @96];
    NSArray *hidden = @[@36, @64, @0, @0, @0, @0, @16, @36, @96, @16, @36, @96];
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 624);
    scrollExpect(list, 0, shown, YES);
    for (NSNumber *hide in @[@YES, @NO]) {
        SGSetEnabled(SGRKeyArtistHideFeaturing, hide.boolValue);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        HARNESS_AWAIT(list.contentSize.height == (hide.boolValue ? 396 : 624));
        scrollExpect(list, 0, hide.boolValue ? hidden : shown, YES);
    }
    [list removeFromSuperview];

    SGSetEnabled(SGRKeyArtistHideFeaturing, YES);
    NSString *originalTitle = title.text, *originalBar = barName.text;
    title.text = barName.text = @"";
    [header setNeedsLayout];
    [header layoutIfNeeded];
    NSString *name = nil;
    NSString *uri = SGRArtistPageArtist(page, &name);
    HARNESS_CHECK([uri isEqual:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr"] && !name.length);
    list = scrollList(host, 40);
    list.frame = host.bounds;
    list.dataSource = source;
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 624);
    scrollExpect(list, 0, shown, YES);
    title.text = originalTitle;
    barName.text = originalBar;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK([SGRArtistPageArtist(page, &name) isEqual:uri] && [name isEqual:@"Shawn Mendes"]);
    HARNESS_AWAIT(list.contentSize.height == 396);
    scrollExpect(list, 0, hidden, YES);
    [list removeFromSuperview];

    list = scrollList(host, 40);
    list.frame = host.bounds;
    [list registerClass:DeferredCarouselCell.class forCellWithReuseIdentifier:@"cell"];
    deferFirstCarousel = YES;
    list.dataSource = source;
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 516);
    scrollExpect(list, 0, @[@36, @64, @0, @0, @40, @80, @16, @36, @96, @16, @36, @96], YES);
    fitFixture(list, 5);
    deferFirstCarousel = NO;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    UICollectionViewLayoutInvalidationContext *context = [[[layout.class invalidationContextClass] alloc] init];
    [context invalidateItemsAtIndexPaths:@[discPath(4)]];
    [layout invalidateLayoutWithContext:context];
    HARNESS_AWAIT(list.contentSize.height == 396);
    scrollExpect(list, 0, hidden, YES);
    SGSetEnabled(SGRKeyArtistHideFeaturing, NO);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    HARNESS_AWAIT(list.contentSize.height == 624);
    scrollExpect(list, 0, shown, YES);
    [list removeFromSuperview];

    title.text = barName.text = @"The Weeknd";
    __attribute__((objc_precise_lifetime)) FeaturingShelfSource *shelves = [FeaturingShelfSource new];
    shelves.items = @[@[@"", @48], @[@"", @12], @[@"", @227, @NO], @[@"", @16], @[@"", @202, @YES]];
    NSArray *allShelves = @[@48, @12, @227, @16, @202];
    NSArray *withoutFeaturing = @[@48, @0, @0, @16, @202];
    for (NSNumber *initiallyHidden in @[@NO, @YES]) {
        SGSetEnabled(SGRKeyArtistHideFeaturing, initiallyHidden.boolValue);
        list = scrollList(host, 40);
        list.frame = host.bounds;
        list.dataSource = shelves;
        [list layoutIfNeeded];
        HARNESS_AWAIT(list.contentSize.height == (initiallyHidden.boolValue ? 266 : 505));
        scrollExpect(list, 0, initiallyHidden.boolValue ? withoutFeaturing : allShelves, YES);
        SGSetEnabled(SGRKeyArtistHideFeaturing, !initiallyHidden.boolValue);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        HARNESS_AWAIT(list.contentSize.height == (initiallyHidden.boolValue ? 505 : 266));
        scrollExpect(list, 0, initiallyHidden.boolValue ? allShelves : withoutFeaturing, YES);
        [list removeFromSuperview];
    }
    SGSetEnabled(SGRKeyArtistHideFeaturing, YES);
    shelves.delayed = YES;
    list = scrollList(host, 40);
    list.frame = host.bounds;
    [list registerClass:DeferredCarouselCell.class forCellWithReuseIdentifier:@"cell"];
    list.dataSource = shelves;
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 505 && shelves.supplement);
    keepFittedHeights = YES;
    UICollectionViewCell *supplement = shelves.supplement;
    shelves.delayed = NO;
    UIView *heading = shelfHeading(supplement);
    UIView *stack = box(heading, UIView.class, heading.bounds, nil);
    UIView *container = box(stack, UIView.class, stack.bounds, nil);
    UIView *button = box(container, _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton.class,
                         container.bounds, nil);
    button.accessibilityLabel = @"The Weeknd 피처링";
    [supplement setNeedsLayout];
    [supplement layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 266);
    scrollExpect(list, 0, withoutFeaturing, YES);
    for (NSNumber *hide in @[@NO, @YES, @NO]) {
        SGSetEnabled(SGRKeyArtistHideFeaturing, hide.boolValue);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        HARNESS_AWAIT(list.contentSize.height == (hide.boolValue ? 266 : 505));
        scrollExpect(list, 0, hide.boolValue ? withoutFeaturing : allShelves, YES);
    }
    keepFittedHeights = NO;
    [list removeFromSuperview];

    title.text = barName.text = @"";
    [header setNeedsLayout];
    [header layoutIfNeeded];
    SGSetEnabled(SGRKeyArtistHideFeaturing, YES);
    list = scrollList(host, 40);
    list.frame = host.bounds;
    [list registerClass:DeferredCarouselCell.class forCellWithReuseIdentifier:@"cell"];
    list.dataSource = shelves;
    [list layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 505);
    keepFittedHeights = YES;
    title.text = barName.text = @"The Weeknd";
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_AWAIT(list.contentSize.height == 266);
    scrollExpect(list, 0, withoutFeaturing, YES);
    list.frame = CGRectMake(0, 0, 320, 48);
    [list layoutIfNeeded];
    HARNESS_CHECK(![list.indexPathsForVisibleItems containsObject:discPath(2)]);
    for (NSNumber *hide in @[@NO, @YES, @NO]) {
        SGSetEnabled(SGRKeyArtistHideFeaturing, hide.boolValue);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        HARNESS_AWAIT(list.contentSize.height == (hide.boolValue ? 266 : 505));
    }
    list.frame = host.bounds;
    scrollExpect(list, 0, allShelves, YES);
    keepFittedHeights = NO;
    [list removeFromSuperview];
    verifyOffscreenSections(host);
    title.text = originalTitle;
    barName.text = originalBar;
    [host removeFromSuperview];
    [prefs setObject:saved forKey:SGRKeyArtistHideFeaturing];
    SGPrefsChanged();
}

static void verifySections(UIView *page, UIView *header, UILabel *barName) {
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 180, 320, 112)
                                                collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    fixtureLeadingStar = YES;
    HARNESS_CHECK(!SGRPlayingBarsEnabled());
    for (NSString *rowID in @[@"Components.UI.RetrievalRowElementUI", @"Components.UI.RetrievalRowElementUI_Loaded"]) {
        UICollectionViewCell *song = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 320, 64)];
        [list addSubview:song];
        UIView *content = box(song.contentView, UIView.class, song.bounds, rowID);
        UIView *row = box(content, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class, content.bounds, @"Encore.ListRow");
        UIView *rank = box(row, UIView.class, CGRectMake(16, 24, 15, 16), @"Rank.LeadingView");
        label(rank, rank.bounds, @"2", 13, UIColor.whiteColor, @"Rank");
        UIView *stack = box(row, UIView.class, CGRectMake(224, 8, 48, 48), @"Encore.StackView");
        UIView *saved = box(stack, UIButton.class, stack.bounds, @"Components.UI.CurateUndoButton");
        stack.hidden = YES;
        layoutSection(song);
        HARNESS_CHECK(!SGFirstView(row, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:SGRPlainCheckIdentifier]; }));
        stack.hidden = NO;
        UIView *star = SGFirstView(row, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:SGRPlainCheckIdentifier]; });
        HARNESS_CHECK(star.superview == row && CGRectEqualToRect(star.frame, CGRectMake(3, 27, 10, 10)));
        HARNESS_CHECK(!saved.userInteractionEnabled && CGRectGetMinX(rank.frame) == 16);
        saved.hidden = YES;
        HARNESS_CHECK(!star.superview && saved.userInteractionEnabled);
        saved.hidden = NO;
        HARNESS_CHECK(star.superview == row);
        [song prepareForReuse];
        stack.hidden = YES;
        stack.hidden = NO;
        HARNESS_CHECK(!star.superview && saved.userInteractionEnabled);
        [song removeFromSuperview];
    }
    fixtureLeadingStar = NO;
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:list.bounds];
    [list addSubview:cell];
    UIView *element = box(cell.contentView, UIView.class, cell.bounds, nil);
    UIView *card = box(element, UIView.class, CGRectInset(element.bounds, 16, 4), nil);
    card.layer.cornerRadius = 8;
    UIColor *muted = [UIColor colorWithWhite:1 alpha:0.55];
    UILabel *word = label(card, CGRectMake(12, 8, 180, 24), @"Release", 15, muted, @"Encore.Label");
    for (NSString *kind in @[@"Components.UI.AlbumReleaseCard", @"Components.UI.PinnedItemUI", @"Components.UI.UpcomingReleaseRow"]) {
        element.accessibilityIdentifier = kind;
        layoutSection(cell);
        layoutSection(cell);
        HARNESS_CHECK(card.subviews.count == 2);
        UIColor *last = nil;
        for (UIColor *color in @[UIColor.whiteColor, UIColor.blackColor, UIColor.magentaColor]) {
            SGRArtistField(page).overrideColor = color;
            UIColor *tint = checkCardInk(card, word, NO, 4.5);
            HARNESS_CHECK(![tint isEqual:last]);
            last = tint;
        }
        if ([kind isEqual:@"Components.UI.AlbumReleaseCard"]) {
            backgroundMode = SGBackgroundPhoto;
            [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
            UIVisualEffectView *pane = (id)card.subviews.firstObject;
            HARNESS_CHECK(!pane.effect && sameColor(word.textColor, UIColor.whiteColor));
            CAGradientLayer *film = (id)pane.contentView.layer.sublayers.lastObject;
            HARNESS_CHECK(film.colors.count > 0);
            for (id color in film.colors) {
                CGFloat opacity = CGColorGetAlpha((__bridge CGColorRef)color);
                HARNESS_CHECK(opacity > 0 && opacity < 0.5);
            }
            backgroundMode = SGBackgroundDefault;
            [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
            HARNESS_CHECK(sameColor(checkCardInk(card, word, NO, 4.5), last));
        }
        fixtureReduceTransparency = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkCardInk(card, word, YES, 4.5);
        fixtureReduceTransparency = NO;
        fixtureContrast = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
        checkCardInk(card, word, YES, 7);
        fixtureContrast = NO;
        element.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
        layoutSection(cell);
        HARNESS_CHECK(card.subviews.count == 1 && sameColor(word.textColor, muted));
    }
    element.accessibilityIdentifier = @"Components.UI.PinnedItemUI";
    layoutSection(cell);
    UIColor *pickTint = checkCardInk(card, word, NO, 4.5);
    [element removeFromSuperview];
    Class listRow = _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class;
    for (Class type in @[listRow, FixtureSwipeView.class]) {
        UIView *row = box(cell.contentView, type, cell.bounds, @"Components.UI.RetrievalRowElementUI");
        layoutSection(cell);
        row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
        UILabel *pre = label(row, CGRectMake(96, 8, 180, 15), @"New", 12, muted, @"Encore.Label");
        UILabel *album = label(row, CGRectMake(96, 24, 180, 24), @"Record", 16, muted, @"Encore.Label");
        label(row, CGRectMake(96, 48, 180, 16), @"Album", 14, muted, @"Encore.Label");
        if (type == listRow) {
            row.alpha = 0;
            pre.frame = CGRectZero;
            [row setNeedsLayout];
            [row layoutIfNeeded];
            row.alpha = 1;
            pre.frame = pre.superview.bounds;
            HARNESS_CHECK(sameColor(pre.textColor, UIColor.whiteColor));
            HARNESS_CHECK(sameColor(checkCardInk(row, album, NO, 4.5), pickTint));
            pre.superview.alpha = 0;
            [row setNeedsLayout];
            [row layoutIfNeeded];
            HARNESS_CHECK(![row.subviews.firstObject isKindOfClass:UIVisualEffectView.class] && sameColor(album.textColor, muted));
            [cell removeFromSuperview];
            [cell prepareForReuse];
            pre.superview.alpha = 1;
            layoutSection(cell);
            HARNESS_CHECK(sameColor(pre.textColor, muted));
            [list addSubview:cell];
            [cell layoutIfNeeded];
            checkCardInk(row, pre, NO, 4.5);
            pre.superview.hidden = YES;
            [row setNeedsLayout];
            [row layoutIfNeeded];
        } else layoutSection(cell);
        HARNESS_CHECK(![row.subviews.firstObject isKindOfClass:UIVisualEffectView.class] && sameColor(album.textColor, muted));
        [row removeFromSuperview];
    }
    [cell.contentView addSubview:element];
    [card removeFromSuperview];
    element.accessibilityIdentifier = @"Components.UI.SectionHeadingHome";
    element.frame = CGRectMake(0, 0, 320, 44);
    UIButton *button = (id)box(element, _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton.class,
                               CGRectMake(16, 8, 120, 28), nil);
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {}] forControlEvents:UIControlEventTouchUpInside];
    UILabel *title = label(button, button.bounds, @"Pick", 15, UIColor.whiteColor, @"Encore.Label");
    UIView *column = box(element, UIView.class, CGRectMake(232, 0, 88, 44), nil);
    UIButton *show = (id)box(column, UIButton.class, column.bounds, @"Components.UI.NavigationButtonHome");
    show.accessibilityLabel = @"Show all";
    show.isAccessibilityElement = YES;
    __block BOOL opened = NO;
    [show addAction:[UIAction actionWithHandler:^(UIAction *action) { opened = YES; }]
        forControlEvents:UIControlEventPrimaryActionTriggered];
    column.hidden = YES;
    show.alpha = 0;
    [button layoutIfNeeded];
    layoutSection(cell);
    HARNESS_CHECK(!sectionArrow(element) && !button.accessibilityCustomActions.count);
    column.hidden = NO;
    title.text = @"Releases";
    [button setNeedsLayout];
    layoutSection(cell);
    UIView *arrow = sectionArrow(element);
    HARNESS_CHECK(arrow && !arrow.isAccessibilityElement && [button.accessibilityCustomActions.firstObject.name isEqual:@"Show all"]);
    SGHarnessTap(title.window, [title convertPoint:CGPointMake(12, 12) toView:nil]);
    HARNESS_AWAIT(opened);
    element.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    button.frame = CGRectMake(184, 8, 120, 28);
    column.frame = CGRectMake(0, 0, 88, 44);
    layoutSection(cell);
    UIView *visibleTitle = SGFirstView(button, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && view.alpha && [((UILabel *)view).text isEqual:@"Releases"];
    });
    HARNESS_CHECK(sectionArrow(element) && visibleTitle &&
                  CGRectGetMaxX(arrow.frame) <= CGRectGetMinX([visibleTitle convertRect:visibleTitle.bounds toView:element]));
    column.hidden = YES;
    title.text = @"Popular";
    [button setNeedsLayout];
    layoutSection(cell);
    HARNESS_CHECK(!sectionArrow(element) && !button.accessibilityCustomActions.count);
    verifyFeaturing(page, header, barName);
    NSLog(@"[harness] PASS artist sections: cards, contrast, reuse, heading tap, exclusions, RTL and live Featuring");
    exit(0);
}
