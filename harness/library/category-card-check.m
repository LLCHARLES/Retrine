// Simulator checks for the Apple Music-style grouped translucent glass category card, top-right
// glass capsule toolbar, 'Recently added' section header, dynamic playing-track background tint
// (dark & light themes + yielding to custom backgrounds / Page Ambient), RTL mirroring, Dynamic
// Type scaling, layout style preservation, and folder exclusion.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Home/SGRPageAmbient.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AppBackground/SGAppBackgroundView.h"
#import "Library.h"
#import "SGRLibraryCategoryCard.h"

extern NSURL *harnessLastOpenedURI;
extern SGAppBackgroundView *harnessCustomBackground;
extern BOOL harnessSinglesChosen, harnessSinglesAsked;
extern SGAccountScope *harnessAccount;
void CheckPlayingColour(void (^expect)(UIColor *), void (^scroll)(void));

@interface SGRCategorySinglesCell : UICollectionViewCell
@property (nonatomic, strong) UIView *chip;
@property (nonatomic, strong) UILabel *label;
@end
@implementation SGRCategorySinglesCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _chip = [[UIView alloc] initWithFrame:self.contentView.bounds];
    _chip.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _chip.isAccessibilityElement = YES;
    [self.contentView addSubview:_chip];
    _label = [[UILabel alloc] initWithFrame:_chip.bounds];
    _label.autoresizingMask = _chip.autoresizingMask;
    _label.textAlignment = NSTextAlignmentCenter;
    [_chip addSubview:_label];
    return self;
}
@end
@interface SGRCategorySinglesClearChip : UICollectionViewCell @end
@implementation SGRCategorySinglesClearChip @end

@interface SGRCategorySinglesModel : NSObject <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic) BOOL downloaded;
@property (nonatomic, copy) NSString *child;
@end
@implementation SGRCategorySinglesModel
- (NSArray<NSString *> *)names {
    if (!self.downloaded) return @[@"playlists", @"albums", @"artists", @"downloaded"];
    return [@[@"clear", @"downloaded"] arrayByAddingObjectsFromArray:self.child ? @[self.child] : @[@"downloaded_playlists", @"downloaded_albums"]];
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)self.names.count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    NSString *name = self.names[(NSUInteger)path.item];
    if ([name isEqualToString:@"clear"]) return [view dequeueReusableCellWithReuseIdentifier:@"catSinglesClear" forIndexPath:path];
    SGRCategorySinglesCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"catSinglesChip" forIndexPath:path];
    BOOL chosen = self.downloaded && ([name isEqualToString:@"downloaded"] || [name isEqualToString:self.child]);
    cell.chip.accessibilityIdentifier = name;
    NSString *title = [name componentsSeparatedByString:@"_"].lastObject.capitalizedString;
    cell.label.text = title;
    cell.chip.accessibilityLabel = title;
    cell.chip.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    return cell;
}
- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    NSString *name = self.names[(NSUInteger)path.item];
    return [name isEqualToString:@"clear"] ? CGSizeMake(28, 28) : CGSizeMake(96, 28);
}
- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    NSString *name = self.names[(NSUInteger)path.item];
    if ([name isEqualToString:@"clear"]) {
        self.downloaded = NO;
        self.child = nil;
    } else if ([name isEqualToString:@"downloaded"]) {
        self.downloaded = !self.downloaded;
        self.child = nil;
    } else if ([name hasPrefix:@"downloaded_"]) {
        self.child = [self.child isEqualToString:name] ? nil : name;
        if ([name isEqualToString:@"downloaded_albums"]) harnessSinglesAsked = YES;
    }
    [view reloadData];
    [view layoutIfNeeded];
}
@end

@interface SGRHarnessThemePalette : NSObject <SGPageTheme>
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *canvas, *card, *primary, *secondary, *tertiary, *accent, *hairline, *glass;
@end

@implementation SGRHarnessThemePalette
- (UIColor *)pressInkWithAlpha:(CGFloat)alpha {
    return [self.primary colorWithAlphaComponent:alpha];
}
@end

static SGRHarnessThemePalette *makeLightPalette(void) {
    SGRHarnessThemePalette *p = [SGRHarnessThemePalette new];
    p.style = UIUserInterfaceStyleLight;
    p.canvas = [UIColor colorWithRed:0.96 green:0.96 blue:0.97 alpha:1.0];
    p.card = UIColor.whiteColor;
    p.primary = [UIColor colorWithWhite:0.08 alpha:1.0];
    p.secondary = [UIColor colorWithWhite:0.38 alpha:1.0];
    p.tertiary = [UIColor colorWithWhite:0.55 alpha:1.0];
    p.accent = [UIColor colorWithRed:0.98 green:0.18 blue:0.28 alpha:1.0];
    p.hairline = [UIColor colorWithWhite:0.0 alpha:0.12];
    p.glass = [UIColor colorWithWhite:1.0 alpha:0.85];
    return p;
}

static BOOL nearVal(CGFloat a, CGFloat b) { return fabs(a - b) <= 1.5; }

static UIView *findByID(UIView *root, NSString *identifier) {
    return SGFirstView(root, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqualToString:identifier];
    });
}

static UILabel *largeTitleIn(UIView *header) {
    return (UILabel *)SGFirstView(header, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && (view.accessibilityTraits & UIAccessibilityTraitHeader);
    });
}

static CAGradientLayer *headerFadeIn(UIView *header) {
    for (CALayer *layer in header.layer.sublayers) {
        if ([layer isKindOfClass:CAGradientLayer.class] && layer.delegate == nil) return (CAGradientLayer *)layer;
    }
    return nil;
}

static NSString *describeMoreMenu(NSArray<UIMenuElement *> *elements) {
    NSMutableArray<NSString *> *sections = [NSMutableArray array];
    for (UIMenuElement *el in elements) {
        NSArray<UIMenuElement *> *children = [el isKindOfClass:UIMenu.class] ? ((UIMenu *)el).children : @[el];
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (UIAction *a in children) {
            NSMutableString *entry = [a.title mutableCopy];
            if (a.state == UIMenuElementStateOn) [entry appendString:@"*"];
            [names addObject:entry];
        }
        [sections addObject:[names componentsJoinedByString:@", "]];
    }
    return [sections componentsJoinedByString:@" | "];
}

static UIAction *actionNamedIn(NSArray<UIMenuElement *> *elements, NSString *title) {
    for (UIMenuElement *el in elements) {
        NSArray<UIMenuElement *> *children = [el isKindOfClass:UIMenu.class] ? ((UIMenu *)el).children : @[el];
        for (UIAction *a in children) {
            if ([a.title isEqualToString:title]) return a;
        }
    }
    return nil;
}

void SGRRunCategoryCardChecks(UIView *page, id chipsModel, UICollectionView *chipsView, NSDictionary<NSString *, UIView *> *controls) {
    UIView *header = [page valueForKey:@"header"];
    UICollectionView *list = [page valueForKey:@"list"];
    UIView *filters = [header valueForKey:@"filters"];
    BOOL rtl = [NSProcessInfo.processInfo.arguments containsObject:@"rtl"];

    // Include Downloaded chip (offscreen to the right on narrow widths) so offscreen discovery is tested too.
    [chipsModel setValue:@[@"Playlists", @"Podcasts", @"Albums", @"Artists", @"Downloaded"] forKey:@"choices"];
    [chipsView reloadData];
    [chipsView layoutIfNeeded];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_AWAIT(SGRLibraryCategoryHeaderIn(list, page, NO) != nil);

    // 1. Grouped category card + 5 rows + SF Symbols + inset hairlines + chevrons.
    SGRLibraryCategoryHeaderView *catHeader = SGRLibraryCategoryHeaderIn(list, page, NO);
    HARNESS_CHECK(catHeader && catHeader.superview == list);
    HARNESS_CHECK(catHeader.cardView && [catHeader.cardView.accessibilityIdentifier isEqualToString:@"SGR.Library.CategoryCard"]);
    HARNESS_CHECK(catHeader.categoryRows.count == SGRLibraryCategoryCount);
    HARNESS_CHECK(nearVal(CGRectGetMaxY(catHeader.frame), 0.0));
    HARNESS_CHECK(catHeader.frame.size.height > 280.0);

    NSArray<NSString *> *expectedNames = @[@"Playlists", @"Artists", @"Albums", @"Songs", @"Downloads"];
    NSArray<NSString *> *expectedIDs = @[
        @"SGR.Library.Category.playlists",
        @"SGR.Library.Category.artists",
        @"SGR.Library.Category.albums",
        @"SGR.Library.Category.songs",
        @"SGR.Library.Category.downloads",
    ];
    for (NSUInteger i = 0; i < expectedNames.count; i++) {
        UIControl *row = catHeader.categoryRows[i];
        HARNESS_CHECK([list touchesShouldCancelInContentView:row]);
        HARNESS_CHECK([row.accessibilityIdentifier isEqualToString:expectedIDs[i]]);
        HARNESS_CHECK([row.accessibilityLabel isEqualToString:expectedNames[i]]);
        HARNESS_CHECK(row.isAccessibilityElement && (row.accessibilityTraits & UIAccessibilityTraitButton));
        UIImageView *icon = [row valueForKey:@"iconView"];
        UILabel *title = [row valueForKey:@"rowTitleLabel"];
        UIImageView *chevron = [row valueForKey:@"chevronView"];
        CALayer *sep = [row valueForKey:@"separatorLayer"];
        HARNESS_CHECK(icon.image != nil && [title.text isEqualToString:expectedNames[i]] && chevron.image != nil);
        if (i + 1 < expectedNames.count) {
            HARNESS_CHECK(sep != nil && sep.frame.size.width > 100.0 && sep.frame.size.height > 0.0 && sep.frame.size.height <= 1.0);
        } else {
            HARNESS_CHECK(sep == nil);
        }
        // Check LTR / RTL internal ordering: icon -> title -> chevron.
        CGRect iconF = icon.frame, titleF = title.frame, chevF = chevron.frame;
        if (rtl) {
            HARNESS_CHECK(CGRectGetMinX(iconF) > CGRectGetMaxX(titleF) - 1.0);
            HARNESS_CHECK(CGRectGetMinX(titleF) > CGRectGetMaxX(chevF) - 1.0);
        } else {
            HARNESS_CHECK(CGRectGetMaxX(iconF) <= CGRectGetMinX(titleF) + 1.0);
            HARNESS_CHECK(CGRectGetMaxX(titleF) <= CGRectGetMinX(chevF) + 1.0);
        }
    }
    HARNESS_CHECK([list touchesShouldCancelInContentView:catHeader.clearFilterButton]);
    HARNESS_CHECK([list touchesShouldCancelInContentView:catHeader.singlesButton]);
    UIControl *unrelatedControl = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    [list addSubview:unrelatedControl];
    HARNESS_CHECK(![list touchesShouldCancelInContentView:unrelatedControl]);
    [unrelatedControl removeFromSuperview];
    printf("PASS category card: 5 rows, SF Symbols, 4 inset hairlines, chevrons (%s)\n", rtl ? "RTL" : "LTR");

    // 2. 'Recently added' section header sits below the card and above y = 0.
    HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Recently added"]);
    HARNESS_CHECK(catHeader.sectionTitleLabel.accessibilityTraits & UIAccessibilityTraitHeader);
    HARNESS_CHECK(catHeader.clearFilterButton.hidden);
    CGRect cardInHeader = catHeader.cardView.frame;
    CGRect sectionInHeader = [catHeader.sectionTitleLabel convertRect:catHeader.sectionTitleLabel.bounds toView:catHeader];
    HARNESS_CHECK(CGRectGetMinY(sectionInHeader) >= CGRectGetMaxY(cardInHeader) + 16.0);
    HARNESS_CHECK(CGRectGetMaxY(sectionInHeader) <= catHeader.bounds.size.height);
    // List inset accommodates header + category card band so the card does not overlap y = 0 items.
    CGFloat headerBottom = CGRectGetMaxY([header convertRect:header.bounds toView:page]);
    HARNESS_CHECK(list.adjustedContentInset.top >= headerBottom + catHeader.frame.size.height - 2.0);
    printf("PASS Recently added header positioned cleanly above list items (inset %.1f)\n", list.adjustedContentInset.top);

    // 3. Top-right glass capsule toolbar: Downloads, +, More in one glass pill, large 'Library' title.
    UIButton *downloadsBtn = (UIButton *)findByID(header, @"SGR.Library.Toolbar.Downloads");
    UIButton *moreBtn = (UIButton *)findByID(header, @"SGR.Library.Toolbar.More");
    UIView *plus = controls[@"plus"];
    HARNESS_CHECK(downloadsBtn && moreBtn && plus);
    HARNESS_CHECK(downloadsBtn.superview == plus.superview && moreBtn.superview == plus.superview);
    HARNESS_CHECK(downloadsBtn.accessibilityLabel.length > 0 && moreBtn.accessibilityLabel.length > 0);
    UILabel *titleLabel = largeTitleIn(header);
    HARNESS_CHECK(titleLabel && [titleLabel.text isEqualToString:@"Library"]);
    HARNESS_CHECK(filters.alpha == 0 && filters.accessibilityElementsHidden);

    CGRect dlF = [downloadsBtn convertRect:downloadsBtn.bounds toView:page];
    CGRect plusF = [plus convertRect:plus.bounds toView:page];
    CGRect moreF = [moreBtn convertRect:moreBtn.bounds toView:page];
    if (rtl) {
        HARNESS_CHECK(CGRectGetMaxX(moreF) <= CGRectGetMinX(plusF) + 2.0);
        HARNESS_CHECK(CGRectGetMaxX(plusF) <= CGRectGetMinX(dlF) + 2.0);
    } else {
        HARNESS_CHECK(CGRectGetMaxX(dlF) <= CGRectGetMinX(plusF) + 2.0);
        HARNESS_CHECK(CGRectGetMaxX(plusF) <= CGRectGetMinX(moreF) + 2.0);
    }
    UIView *capsuleGlass = SGFirstView(plus.superview, ^BOOL(UIView *v) { return SGRIsGlassShape(v) && !v.hidden; });
    HARNESS_CHECK(capsuleGlass != nil);

    // 3b. Native search/recents/download and avatar views stay alpha-locked at 0 even if Spotify resets alpha to 1.0.
    UIView *searchCtrl = controls[@"search"];
    UIView *recentsCtrl = controls[@"recents"];
    UIView *downloadCtrl = controls[@"download"];
    UIView *avatarBox = controls[@"face"];
    UIView *avatarButton = findByID(avatarBox, @"Components.UI.SideDrawerButton");
    HARNESS_CHECK(searchCtrl && recentsCtrl && downloadCtrl && avatarBox && avatarButton);
    HARNESS_CHECK(searchCtrl.alpha == 0 && downloadCtrl.alpha == 0 && avatarBox.alpha == 0 && avatarButton.alpha == 0);
    BOOL recentsWasHidden = recentsCtrl.hidden;
    [searchCtrl setAlpha:1.0];
    [downloadCtrl setAlpha:1.0];
    [avatarBox setAlpha:1.0];
    [avatarButton setAlpha:1.0];
    recentsCtrl.hidden = NO;
    [recentsCtrl setAlpha:1.0];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(searchCtrl.alpha == 0 && !searchCtrl.userInteractionEnabled && searchCtrl.accessibilityElementsHidden);
    HARNESS_CHECK(downloadCtrl.alpha == 0 && recentsCtrl.alpha == 0);
    HARNESS_CHECK(avatarBox.alpha == 0 && !avatarBox.userInteractionEnabled && avatarBox.accessibilityElementsHidden);
    HARNESS_CHECK(avatarButton.alpha == 0 && !avatarButton.userInteractionEnabled && avatarButton.accessibilityElementsHidden);
    recentsCtrl.hidden = recentsWasHidden;

    // Toolbar host never falls back to a 48x48 avatar container when plus is absent.
    plus.hidden = YES;
    [page setNeedsLayout];
    [page layoutIfNeeded];
    UIButton *dlNoPlus = (UIButton *)findByID(header, @"SGR.Library.Toolbar.Downloads");
    UIButton *moreNoPlus = (UIButton *)findByID(header, @"SGR.Library.Toolbar.More");
    HARNESS_CHECK(dlNoPlus && moreNoPlus && !SGRIsAvatar(dlNoPlus.superview) && !SGRIsAvatar(moreNoPlus.superview));
    plus.hidden = NO;
    [page setNeedsLayout];
    [page layoutIfNeeded];

    // 3c. Top header backdrop fade covers the visible header band in Category Card mode (dark theme default).
    CAGradientLayer *darkFade = headerFadeIn(header);
    HARNESS_CHECK(darkFade != nil && !darkFade.hidden && CGRectEqualToRect(darkFade.frame, header.bounds) && darkFade.colors.count == 3);
    CGFloat darkWhite = 1.0, darkAlpha = 0.0;
    [[UIColor colorWithCGColor:(__bridge CGColorRef)darkFade.colors.firstObject] getWhite:&darkWhite alpha:&darkAlpha];
    HARNESS_CHECK(darkWhite < 0.10 && fabs(darkAlpha - 0.90) < 0.02);
    HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)darkFade.colors.lastObject) == 0.0);
    printf("PASS top-right glass capsule toolbar (Downloads, +, More), locked native controls, header fade, and Library title (%s)\n", rtl ? "RTL" : "LTR");

    // 4. Category tap actions: Playlists -> active -> switch to Albums -> Downloads (offscreen) -> Clear -> Songs URI.
    [catHeader.categoryRows[SGRLibraryCategoryPlaylists] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([[chipsModel valueForKey:@"filter"] isEqual:@"Playlists"]);
    [chipsView layoutIfNeeded];
    SGRLibrarySyncCategoryCard(page);
    HARNESS_CHECK(catHeader.activeCategory == SGRLibraryCategoryPlaylists);
    HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Playlists"]);
    HARNESS_CHECK(!catHeader.clearFilterButton.hidden);
    HARNESS_CHECK((catHeader.categoryRows[SGRLibraryCategoryPlaylists].accessibilityTraits & UIAccessibilityTraitSelected) != 0);

    // Tapping active category again clears the filter.
    [catHeader.categoryRows[SGRLibraryCategoryPlaylists] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([chipsModel valueForKey:@"filter"] == nil);
    [chipsView layoutIfNeeded];
    SGRLibrarySyncCategoryCard(page);
    HARNESS_CHECK(catHeader.activeCategory == NSNotFound);
    HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Recently added"]);
    HARNESS_CHECK(catHeader.clearFilterButton.hidden);

    // Switching directly from Playlists to Albums clears Playlists then activates Albums.
    [catHeader.categoryRows[SGRLibraryCategoryPlaylists] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([[chipsModel valueForKey:@"filter"] isEqual:@"Playlists"]);
    [catHeader.categoryRows[SGRLibraryCategoryAlbums] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([[chipsModel valueForKey:@"filter"] isEqual:@"Albums"]);
    [chipsView layoutIfNeeded];
    SGRLibrarySyncCategoryCard(page);
    HARNESS_CHECK(catHeader.activeCategory == SGRLibraryCategoryAlbums);
    HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Albums"]);

    // Section header Clear button returns cleanly to unfiltered Library.
    [catHeader.clearFilterButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([chipsModel valueForKey:@"filter"] == nil);
    [chipsView layoutIfNeeded];
    SGRLibrarySyncCategoryCard(page);
    HARNESS_CHECK(catHeader.activeCategory == NSNotFound);

    // Downloads category activates Downloaded filter under genuine narrow overflow (0 < maxOffset < 0.35 * width)
    // where the target Downloads chip is strictly outside chipsView.indexPathsForVisibleItems (R2-2a).
    NSArray<NSString *> *wideChoices = @[@"Playlists", @"Podcasts", @"Albums", @"Artists", @"Audiobooks", @"Saved shows", @"Downloaded"];
    [chipsModel setValue:wideChoices forKey:@"choices"];
    [chipsView reloadData];
    [chipsView layoutIfNeeded];
    NSIndexPath *firstPath = [NSIndexPath indexPathForItem:0 inSection:0];
    NSIndexPath *lastPath = [NSIndexPath indexPathForItem:(NSInteger)wideChoices.count - 1 inSection:0];
    UICollectionViewLayoutAttributes *firstAttrs = [chipsView layoutAttributesForItemAtIndexPath:firstPath];
    UICollectionViewLayoutAttributes *lastAttrs = [chipsView layoutAttributesForItemAtIndexPath:lastPath];
    HARNESS_CHECK(firstAttrs && lastAttrs);
    // Size viewport just before the last chip starts so lastPath is completely offscreen while overflow stays < 0.35 * width.
    CGRect narrowFrame = chipsView.frame;
    narrowFrame.size.width = floor(CGRectGetMinX(lastAttrs.frame) - 4.0);
    chipsView.frame = narrowFrame;
    [chipsView setContentOffset:CGPointZero animated:NO];
    [chipsView layoutIfNeeded];
    CGFloat measuredOverflow = chipsView.contentSize.width - chipsView.bounds.size.width;
    HARNESS_CHECK(measuredOverflow > 1.0 && measuredOverflow < chipsView.bounds.size.width * 0.35);
    HARNESS_CHECK(![chipsView.indexPathsForVisibleItems containsObject:lastPath]);
    [catHeader.categoryRows[SGRLibraryCategoryDownloads] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([[chipsModel valueForKey:@"filter"] isEqual:@"Downloaded"]);
    [chipsView layoutIfNeeded];
    SGRLibrarySyncCategoryCard(page);
    HARNESS_CHECK(catHeader.activeCategory == SGRLibraryCategoryDownloads);
    HARNESS_CHECK(nearVal(chipsView.contentOffset.x, 0.0));
    [catHeader.clearFilterButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([chipsModel valueForKey:@"filter"] == nil);

    // Verify non-zero offset restoration on scan when target chip is absent (no reload masking).
    NSArray<NSString *> *noDownloadsChoices = @[@"Playlists", @"Podcasts", @"Albums", @"Artists", @"Audiobooks", @"Saved shows"];
    [chipsModel setValue:noDownloadsChoices forKey:@"choices"];
    [chipsView reloadData];
    [chipsView layoutIfNeeded];
    CGRect restoreFrame = chipsView.frame;
    restoreFrame.size.width = MAX(200.0, chipsView.contentSize.width - 140.0);
    chipsView.frame = restoreFrame;
    [chipsView setContentOffset:CGPointMake(64.0, 0) animated:NO];
    [chipsView layoutIfNeeded];
    HARNESS_CHECK(!SGRLibraryActivateCategory(page, SGRLibraryCategoryDownloads));
    HARNESS_CHECK(nearVal(chipsView.contentOffset.x, 64.0));

    // Pre-scrolled right chip row: Playlists (item 0) is genuinely outside indexPathsForVisibleItems; activating scans back to x = 0 (R2-2b).
    [chipsModel setValue:wideChoices forKey:@"choices"];
    [chipsView reloadData];
    [chipsView layoutIfNeeded];
    chipsView.frame = narrowFrame;
    [chipsView layoutIfNeeded];
    CGFloat maxScrollX = MAX(0, chipsView.contentSize.width - chipsView.bounds.size.width);
    HARNESS_CHECK(maxScrollX > CGRectGetMaxX(firstAttrs.frame) + 2.0);
    [chipsView setContentOffset:CGPointMake(maxScrollX, 0) animated:NO];
    [chipsView layoutIfNeeded];
    HARNESS_CHECK(![chipsView.indexPathsForVisibleItems containsObject:firstPath]);
    [catHeader.categoryRows[SGRLibraryCategoryPlaylists] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([[chipsModel valueForKey:@"filter"] isEqual:@"Playlists"]);
    [catHeader.clearFilterButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([chipsModel valueForKey:@"filter"] == nil);
    chipsView.frame = filters.bounds;
    [chipsView setContentOffset:CGPointZero animated:NO];
    [chipsView reloadData];
    [chipsView layoutIfNeeded];

    // Songs category opens Liked Songs URI.
    harnessLastOpenedURI = nil;
    [catHeader.categoryRows[SGRLibraryCategorySongs] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK([harnessLastOpenedURI.absoluteString isEqualToString:@"spotify:collection:tracks"]);
    printf("PASS category taps (Playlists, toggle-clear, switch-to-Albums, narrow-overflow Downloads, pre-scrolled Playlists, Songs URI)\n");

    // 4b. Singles in Downloaded accessible in Category Card mode when SGRKeyLibrarySingles is ON (B5).
    if (SGRLibrarySinglesOn()) {
        id<UICollectionViewDataSource> prevDS = chipsView.dataSource;
        id<UICollectionViewDelegate> prevDel = chipsView.delegate;
        harnessAccount = [SGAccountScope new];
        harnessSinglesChosen = NO;
        harnessSinglesAsked = NO;
        SGRCategorySinglesModel *singlesModel = [SGRCategorySinglesModel new];
        [chipsView registerClass:SGRCategorySinglesCell.class forCellWithReuseIdentifier:@"catSinglesChip"];
        [chipsView registerClass:SGRCategorySinglesClearChip.class forCellWithReuseIdentifier:@"catSinglesClear"];
        chipsView.dataSource = singlesModel;
        chipsView.delegate = singlesModel;
        [chipsView reloadData];
        [chipsView layoutIfNeeded];

        // Enter Downloads via category card -> Singles pill appears in section header and More menu.
        [catHeader.categoryRows[SGRLibraryCategoryDownloads] sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT(singlesModel.downloaded);
        [chipsView layoutIfNeeded];
        SGRLibrarySyncCategoryCard(page);
        HARNESS_CHECK(!catHeader.singlesButton.hidden && !catHeader.singlesActive);
        NSString *menuWithSingles = describeMoreMenu(SGRLibraryMoreMenuElements(page));
        HARNESS_CHECK([menuWithSingles containsString:@"Singles"]);

        // Activate Singles -> harnessSinglesChosen becomes YES, button uses UIButtonTypeCustom, and title/bg colors contrast cleanly (R2-1).
        HARNESS_CHECK(catHeader.singlesButton.buttonType == UIButtonTypeCustom);
        [catHeader.singlesButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT([singlesModel.child isEqualToString:@"downloaded_albums"]);
        [chipsView layoutIfNeeded];
        SGRLibrarySyncCategoryCard(page);
        HARNESS_CHECK(harnessSinglesChosen && catHeader.singlesActive);
        HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Singles"]);
        UIColor *activeTitle = [catHeader.singlesButton titleColorForState:UIControlStateSelected];
        UIColor *activeBg = catHeader.singlesButton.backgroundColor;
        HARNESS_CHECK(activeTitle != nil && activeBg != nil && ![activeTitle isEqual:activeBg]);

        // Tap Singles again -> cleanly clears Singles back to Downloads.
        [catHeader.singlesButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT(singlesModel.child == nil);
        [chipsView layoutIfNeeded];
        SGRLibrarySyncCategoryCard(page);
        HARNESS_CHECK(!harnessSinglesChosen && !catHeader.singlesActive);
        HARNESS_CHECK([catHeader.sectionTitleLabel.text isEqualToString:@"Downloads"]);

        // Clear filter returns cleanly to unfiltered Recently added.
        [catHeader.clearFilterButton sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT(!singlesModel.downloaded);
        [chipsView layoutIfNeeded];
        SGRLibrarySyncCategoryCard(page);
        HARNESS_CHECK(catHeader.singlesButton.hidden && [catHeader.sectionTitleLabel.text isEqualToString:@"Recently added"]);

        chipsView.dataSource = prevDS;
        chipsView.delegate = prevDel;
        [chipsView reloadData];
        [chipsView layoutIfNeeded];
        printf("PASS Singles in Downloaded accessible and clearable in Category Card mode\n");
    }

    // 5. More (...) menu contents & layout style preservation across List/Compact/Grid/Small grid.
    NSArray<UIMenuElement *> *moreElements = SGRLibraryMoreMenuElements(page);
    NSString *moreText = describeMoreMenu(moreElements);
    HARNESS_CHECK([moreText containsString:@"Sort"]);
    HARNESS_CHECK([moreText containsString:@"List"] && [moreText containsString:@"Compact"] &&
                  [moreText containsString:@"Grid"] && [moreText containsString:@"Small grid"]);
    HARNESS_CHECK([moreText containsString:@"Search"] && [moreText containsString:@"Profile"]);
    for (SGRLibraryLayout mode = SGRLibraryLayoutList; mode <= SGRLibraryLayoutSmallGrid; mode++) {
        SGSetInt(SGRKeyLibraryLayout, mode);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
        [page setNeedsLayout];
        [page layoutIfNeeded];
        HARNESS_CHECK(SGRLibraryCategoryHeaderIn(list, page, NO) == catHeader);
        HARNESS_CHECK(nearVal(CGRectGetMaxY(catHeader.frame), 0.0));
    }
    SGSetInt(SGRKeyLibraryLayout, SGRLibraryLayoutList);
    HARNESS_CHECK(actionNamedIn(moreElements, @"Search") != nil);
    printf("PASS More menu contents and 4-way layout style preservation\n");

    // 6. Dynamic background tinting: dark theme, light theme, crossfade, yielding to custom bg & Page Ambient.
    CheckPlayingColour(^(UIColor *color) {
        [page setNeedsLayout];
        [page layoutIfNeeded];
        UIView *tint = findByID(page, @"SGR.Library.PlayingTint");
        HARNESS_CHECK((tint != nil) == (color != nil));
        if (!color) return;
        CAGradientLayer *layer = (CAGradientLayer *)tint.layer;
        HARNESS_CHECK([layer isKindOfClass:CAGradientLayer.class] && layer.colors.count == 3);
        CGFloat topAlpha = CGColorGetAlpha((__bridge CGColorRef)layer.colors.firstObject);
        CGFloat bottomAlpha = CGColorGetAlpha((__bridge CGColorRef)layer.colors.lastObject);
        HARNESS_CHECK(fabs(topAlpha - SGRLibraryDynamicTintAlpha(NO, SGRIncreaseContrast())) < 0.02);
        HARNESS_CHECK(bottomAlpha == 0.0);

        // Switch to Light theme: verify card ink & dynamic tint adapt to light theme.
        SGRHarnessThemePalette *light = makeLightPalette();
        SGRSetTokenTheme(@{@"": (id)light, @"library": (id)light});
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
        [page setNeedsLayout];
        [page layoutIfNeeded];
        CGFloat lightAlpha = CGColorGetAlpha((__bridge CGColorRef)layer.colors.firstObject);
        HARNESS_CHECK(fabs(lightAlpha - SGRLibraryDynamicTintAlpha(YES, SGRIncreaseContrast())) < 0.02);
        SGRLibraryCategoryHeaderView *liveHeader = SGRLibraryCategoryHeaderIn(list, page, NO);
        UIButton *liveMoreBtn = (UIButton *)findByID(header, @"SGR.Library.Toolbar.More");
        HARNESS_CHECK(liveHeader && [liveHeader.sectionTitleLabel.textColor isEqual:light.primary]);
        HARNESS_CHECK(liveMoreBtn && liveMoreBtn.overrideUserInterfaceStyle == UIUserInterfaceStyleLight);
        CAGradientLayer *lightFade = headerFadeIn(header);
        HARNESS_CHECK(lightFade != nil && !lightFade.hidden && lightFade.colors.count == 3);
        CGFloat lr = 0.0, lg = 0.0, lb = 0.0, la = 0.0;
        [[UIColor colorWithCGColor:(__bridge CGColorRef)lightFade.colors.firstObject] getRed:&lr green:&lg blue:&lb alpha:&la];
        HARNESS_CHECK(lr > 0.90 && lg > 0.90 && lb > 0.90 && fabs(la - 0.90) < 0.02);

        // Yield to custom SGAppBackgroundView.
        harnessCustomBackground = (id)[UIView new];
        [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:page];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") == nil);
        HARNESS_CHECK(headerFadeIn(header).hidden);
        harnessCustomBackground = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:page];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") != nil);
        HARNESS_CHECK(headerFadeIn(header) != nil && !headerFadeIn(header).hidden);

        // Yield to SGRPageAmbient.
        SGSetEnabled(SGRKeyPageAmbient, YES);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPageAmbientChanged object:nil];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") == nil);
        SGSetEnabled(SGRKeyPageAmbient, NO);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPageAmbientChanged object:nil];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") != nil);

        // Coexist above list canvas when collection.backgroundView already hosts a wash (e.g. SGPageWash) (B3).
        UIView *simulatedPageWash = [[UIView alloc] initWithFrame:list.bounds];
        list.backgroundView = simulatedPageWash;
        SGRLibraryRefreshPageTint(page);
        UIView *hostedTint = findByID(page, @"SGR.Library.PlayingTint");
        HARNESS_CHECK(hostedTint != nil && hostedTint.superview == simulatedPageWash && list.backgroundView == simulatedPageWash);
        HARNESS_CHECK(CGRectEqualToRect(hostedTint.frame, simulatedPageWash.bounds));
        list.backgroundView = nil;
        SGRLibraryRefreshPageTint(page);
        HARNESS_CHECK(list.backgroundView == findByID(page, @"SGR.Library.PlayingTint"));

        // Explicit Playing song's color toggle OFF disables tint live; removing key restores unset default ON (B2).
        HARNESS_CHECK(SGRLibraryPlayingColourEffective() == YES);
        SGSetEnabled(SGRKeyLibraryPlayingColour, NO);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") == nil);
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLibraryPlayingColour];
        SGPrefsChanged();
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") != nil);

        // Mutual exclusivity: with CategoryCard OFF and PlayingColour ON, only header wash exists (never full-page tint) (B2).
        SGSetEnabled(SGRKeyLibraryCategoryCard, NO);
        SGSetEnabled(SGRKeyLibraryPlayingColour, YES);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
        [page setNeedsLayout];
        [page layoutIfNeeded];
        HARNESS_CHECK(findByID(page, @"SGR.Library.PlayingTint") == nil);
        BOOL headerWashPresent = NO;
        for (UIView *sub in header.subviews) {
            if ([sub.layer isKindOfClass:CAGradientLayer.class]) headerWashPresent = YES;
        }
        HARNESS_CHECK(headerWashPresent);
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLibraryCategoryCard];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLibraryPlayingColour];
        SGPrefsChanged();
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
        [page setNeedsLayout];
        [page layoutIfNeeded];

        // Restore default dark theme.
        SGRSetTokenTheme(nil);
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
        [page setNeedsLayout];
        [page layoutIfNeeded];
        CAGradientLayer *restoredDarkFade = headerFadeIn(header);
        CGFloat rw = 1.0, ra = 0.0;
        HARNESS_CHECK(restoredDarkFade != nil && !restoredDarkFade.hidden);
        [[UIColor colorWithCGColor:(__bridge CGColorRef)restoredDarkFade.colors.firstObject] getWhite:&rw alpha:&ra];
        HARNESS_CHECK(rw < 0.10 && fabs(ra - 0.90) < 0.02);
    }, ^{
        list.contentOffset = CGPointMake(0, list.contentOffset.y + 1);
        [page layoutIfNeeded];
    });
    printf("PASS dynamic playing-track tint (dark, light, crossfade, custom background & ambient yield)\n");

    // 7. Folder page never gets the category card.
    Class folderClass = objc_getClass("_TtC22YourLibrary_FolderImpl10FolderView");
    UIView *folder = [[folderClass alloc] initWithFrame:page.bounds];
    [page.superview addSubview:folder];
    [folder layoutIfNeeded];
    HARNESS_CHECK(findByID(folder, @"SGR.Library.CategoryCard") == nil);
    [folder removeFromSuperview];
    printf("PASS folder page excludes category card\n");

    // 8. Live toggle OFF removes card, cleans up iOS 26 fade, and restores chips + native search/avatar; live toggle ON brings card and locks back.
    SGSetEnabled(SGRKeyLibraryCategoryCard, NO);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(SGRLibraryCategoryHeaderIn(list, page, NO) == nil);
    HARNESS_CHECK(filters.alpha > 0.99 && !filters.accessibilityElementsHidden);
    HARNESS_CHECK(searchCtrl.alpha == 1.0 && searchCtrl.userInteractionEnabled && !searchCtrl.accessibilityElementsHidden);
    HARNESS_CHECK(avatarBox.alpha == 1.0 && avatarBox.userInteractionEnabled && !avatarBox.accessibilityElementsHidden);
    HARNESS_CHECK(avatarButton.alpha == 1.0 && avatarButton.userInteractionEnabled && !avatarButton.accessibilityElementsHidden);
    if (!SGBelowiOS26()) HARNESS_CHECK(headerFadeIn(header) == nil);
    SGSetEnabled(SGRKeyLibraryCategoryCard, YES);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(SGRLibraryCategoryHeaderIn(list, page, NO) != nil);
    [searchCtrl setAlpha:1.0];
    [avatarBox setAlpha:1.0];
    [avatarButton setAlpha:1.0];
    HARNESS_CHECK(searchCtrl.alpha == 0 && avatarBox.alpha == 0 && avatarButton.alpha == 0);
    CAGradientLayer *readdedFade = headerFadeIn(header);
    HARNESS_CHECK(readdedFade != nil && !readdedFade.hidden && CGRectEqualToRect(readdedFade.frame, header.bounds));
    printf("PASS live toggle off/on restores chips, native search/avatar, fade cleanup, and category card cleanly\n");

    printf("PASS all categorycard\n");
    exit(0);
}
