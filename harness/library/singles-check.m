// The Singles chip in Downloaded (LibraryMenu.m) over a mock of Spotify's chips with the names, order, sizes and
// spacing recorded on 9.2.10: Downloaded offers Playlists and Albums, and Albums chosen there leaves the two chosen
// chips. PinOrder.x's side is the double in stubs.m; the list's rules are checked in harness/m6-pages.
#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#import "Core/SGCore.h"
#import "Library.h"
#import "Shared/Account/SGAccountScope.h"

extern BOOL harnessSinglesChosen, harnessSinglesAsked;
extern SGAccountScope *harnessAccount;

// EncoreConsumerMobile_BaseKit's CollectionViewLayout, the row's own on 9.2.10, answers the same: UIKit mirrors the row.
@interface SGRSinglesHarnessLayout : UICollectionViewFlowLayout @end
@implementation SGRSinglesHarnessLayout
- (BOOL)flipsHorizontallyInOppositeLayoutDirection { return YES; }
@end

@interface SGRSinglesHarnessCell : UICollectionViewCell
@property (nonatomic, strong) UIView *chip;
@property (nonatomic, strong) UILabel *label;
@end
@implementation SGRSinglesHarnessCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _chip = [[UIView alloc] initWithFrame:self.contentView.bounds];
    _chip.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _chip.layer.cornerRadius = 13.5;
    _chip.isAccessibilityElement = YES;
    [self.contentView addSubview:_chip];
    _label = [[UILabel alloc] initWithFrame:_chip.bounds];
    _label.autoresizingMask = _chip.autoresizingMask;
    _label.textAlignment = NSTextAlignmentCenter;
    [_chip addSubview:_label];
    return self;
}
@end
@interface SGRSinglesHarnessClearChip : UICollectionViewCell @end
@implementation SGRSinglesHarnessClearChip @end

@interface SGRSinglesHarnessModel : NSObject <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic) BOOL downloaded, ignoresTaps;
@property (nonatomic, copy) NSString *child;
@end
@implementation SGRSinglesHarnessModel

- (NSArray<NSString *> *)names {
    if (!self.downloaded) return @[@"playlists", @"albums", @"artists", @"downloaded"];
    return [@[@"clear", @"downloaded"] arrayByAddingObjectsFromArray:self.child ? @[self.child] : @[@"downloaded_playlists", @"downloaded_albums"]];
}

- (UIFont *)font {
    return [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
}

- (NSString *)titleOf:(NSString *)name {
    return [name componentsSeparatedByString:@"_"].lastObject.capitalizedString;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)self.names.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    NSString *name = self.names[(NSUInteger)path.item];
    if ([name isEqualToString:@"clear"]) return [view dequeueReusableCellWithReuseIdentifier:@"clear" forIndexPath:path];
    SGRSinglesHarnessCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"chip" forIndexPath:path];
    BOOL chosen = self.downloaded && ([name isEqualToString:@"downloaded"] || [name isEqualToString:self.child]);
    NSString *before = cell.chip.accessibilityIdentifier;
    cell.chip.accessibilityIdentifier = name;
    // As Spotify's component does, a cell given the chip it already draws keeps its title.
    if (![before isEqualToString:name]) {
        cell.label.text = [self titleOf:name];
        cell.chip.accessibilityLabel = cell.label.text;
    }
    cell.label.font = self.font;
    cell.label.textColor = chosen ? UIColor.blackColor : UIColor.whiteColor;
    cell.chip.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    NSString *name = self.names[(NSUInteger)path.item];
    if ([name isEqualToString:@"clear"]) return CGSizeMake(27, 27);
    return CGSizeMake(ceil([[self titleOf:name] sizeWithAttributes:@{NSFontAttributeName: self.font}].width) + 32, 27);
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    if (self.ignoresTaps) return;
    NSString *name = self.names[(NSUInteger)path.item];
    if ([name isEqualToString:@"clear"]) {
        self.downloaded = NO;
        self.child = nil;
    } else if ([name isEqualToString:@"downloaded"]) {
        self.downloaded = !self.downloaded;
        self.child = nil;
    } else self.child = self.child ? nil : name;
    if ([self.child isEqualToString:@"downloaded_albums"] && harnessSinglesChosen) harnessSinglesAsked = YES;
    [view reloadData];
    [view layoutIfNeeded];
}
@end

static UIControl *singlesIn(UICollectionView *chips) {
    for (UIView *view in chips.subviews)
        if ([view.accessibilityIdentifier isEqualToString:@"SGR.Library.Singles"]) return (UIControl *)view;
    return nil;
}

static SGRSinglesHarnessCell *chipNamed(UICollectionView *chips, NSString *name) {
    for (UICollectionViewCell *cell in chips.visibleCells)
        if ([cell isKindOfClass:SGRSinglesHarnessCell.class] && [((SGRSinglesHarnessCell *)cell).chip.accessibilityIdentifier isEqualToString:name])
            return (SGRSinglesHarnessCell *)cell;
    return nil;
}

static void tap(UICollectionView *chips, NSString *name) {
    NSUInteger item = [((SGRSinglesHarnessModel *)chips.dataSource).names indexOfObject:name];
    HARNESS_CHECK(item != NSNotFound);
    [chips.delegate collectionView:chips didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:(NSInteger)item inSection:0]];
}

static void showEnd(UICollectionView *chips) {
    NSInteger last = [chips numberOfItemsInSection:0] - 1;
    [chips scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:last inSection:0] atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
    [chips layoutIfNeeded];
}

static void expectAlbums(UICollectionView *chips) {
    SGRSinglesHarnessCell *albums = chipNamed(chips, @"downloaded_albums");
    HARNESS_CHECK([albums.label.text isEqualToString:@"Albums"] && [albums.chip.accessibilityLabel isEqualToString:@"Albums"]);
}

static void expectSinglesChosen(UICollectionView *chips) {
    SGRSinglesHarnessCell *chosen = chipNamed(chips, @"downloaded_albums");
    HARNESS_CHECK(harnessSinglesChosen && !singlesIn(chips));
    HARNESS_CHECK([chosen.label.text isEqualToString:@"Singles"] && [chosen.chip.accessibilityLabel isEqualToString:@"Singles"]);
    HARNESS_CHECK(chosen.chip.accessibilityTraits == (UIAccessibilityTraitButton | UIAccessibilityTraitSelected));
    HARNESS_CHECK(chosen.label.bounds.size.width >= chosen.label.intrinsicContentSize.width);
}

void SGRRunSinglesChecks(UIView *page, UIView *filters) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    BOOL on = [store boolForKey:SGRKeyLibrarySingles];
    for (UIView *view in filters.subviews) [view removeFromSuperview];
    SGRSinglesHarnessLayout *layout = [SGRSinglesHarnessLayout new];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.minimumInteritemSpacing = 8;
    layout.sectionInset = UIEdgeInsetsMake(0, 16, 0, 16);
    UICollectionView *chips = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, filters.bounds.size.width, 27) collectionViewLayout:layout];
    chips.accessibilityIdentifier = @"Layout.CollectionView";
    [chips registerClass:SGRSinglesHarnessCell.class forCellWithReuseIdentifier:@"chip"];
    [chips registerClass:SGRSinglesHarnessClearChip.class forCellWithReuseIdentifier:@"clear"];
    SGRSinglesHarnessModel *model = [SGRSinglesHarnessModel new];
    chips.dataSource = model;
    chips.delegate = model;
    [filters addSubview:chips];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    [chips layoutIfNeeded];
    HARNESS_CHECK(!singlesIn(chips));
    SGSetEnabled(SGRKeyLibraryKeepFilter, YES);
    SGRLibraryRestoreSavedFilter(page, filters);

    tap(chips, @"downloaded");
    showEnd(chips);
    if (!on) {
        HARNESS_CHECK(!singlesIn(chips) && UIEdgeInsetsEqualToEdgeInsets(chips.contentInset, UIEdgeInsetsZero));
        tap(chips, @"downloaded_albums");
        HARNESS_CHECK(!harnessSinglesChosen);
        expectAlbums(chips);
        puts("PASS all singles off");
        exit(0);
    }

    BOOL rtl = [NSProcessInfo.processInfo.arguments containsObject:@"rtl"];
    UIControl *singles = singlesIn(chips);
    HARNESS_CHECK(singles && singles.isAccessibilityElement && [singles.accessibilityLabel isEqualToString:@"Singles"]);
    HARNESS_CHECK(singles.accessibilityTraits == UIAccessibilityTraitButton);
    // Where the two stand on screen: the frames inside a mirrored row are not mirrored.
    CGRect albums = SGFrameIn(chipNamed(chips, @"downloaded_albums"), filters), own = SGFrameIn(singles, filters);
    CGFloat gap = rtl ? CGRectGetMinX(albums) - CGRectGetMaxX(own) : CGRectGetMinX(own) - CGRectGetMaxX(albums);
    HARNESS_CHECK(fabs(gap - 8) < 0.5 && CGRectGetMinY(own) == CGRectGetMinY(albums) && own.size.height == 27);
    UILabel *label = (UILabel *)SGFirstView(singles, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class]; });
    HARNESS_CHECK([label.font isEqual:model.font] && label.bounds.size.width >= label.intrinsicContentSize.width);
    HARNESS_CHECK([label convertPoint:CGPointMake(1, 0) toView:filters].x > [label convertPoint:CGPointZero toView:filters].x);
    // Scrolled to its end, the row shows all of it, with the chips' 16pt after it.
    chips.contentOffset = CGPointMake(MAX(-chips.contentInset.left, chips.contentSize.width + chips.contentInset.right - chips.bounds.size.width), 0);
    own = SGFrameIn(singles, filters);
    HARNESS_CHECK(rtl ? CGRectGetMinX(own) >= 15.5 : CGRectGetMaxX(own) <= filters.bounds.size.width - 15.5);
    HARNESS_CHECK([chips hitTest:[singles convertPoint:CGPointMake(own.size.width / 2, 13) toView:chips] withEvent:nil] == singles);
    puts("PASS Singles stands 8pt after Albums, in its font and height, reading as it does, within the row's scroll");

    [singles sendActionsForControlEvents:UIControlEventTouchUpInside];
    [chips layoutIfNeeded];
    HARNESS_CHECK([model.child isEqualToString:@"downloaded_albums"]);
    expectSinglesChosen(chips);
    HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(chips.contentInset, UIEdgeInsetsZero));
    HARNESS_CHECK([[store stringForKey:SGRKeyLibrarySavedFilter] isEqualToString:@"Downloaded"]);
    [chips setNeedsLayout];
    [chips layoutIfNeeded];
    expectSinglesChosen(chips);
    puts("PASS a tap chooses Spotify's Albums reading Singles, and Downloaded is the filter remembered");

    UIView *host = page.superview;
    [page removeFromSuperview];
    HARNESS_CHECK(!harnessSinglesChosen);
    [host addSubview:page];
    [page layoutIfNeeded];
    expectSinglesChosen(chips);
    puts("PASS Singles counts for no list while the page is away, and is still chosen when it comes back");

    tap(chips, @"downloaded_albums");
    showEnd(chips);
    HARNESS_CHECK(!harnessSinglesChosen && singlesIn(chips));
    expectAlbums(chips);
    tap(chips, @"downloaded_albums");
    HARNESS_CHECK(!harnessSinglesChosen && !singlesIn(chips));
    expectAlbums(chips);
    puts("PASS a second tap gives Downloaded back, and Albums there stays Albums");

    tap(chips, @"downloaded_albums");
    showEnd(chips);
    model.ignoresTaps = YES;
    [singlesIn(chips) sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(harnessSinglesChosen);
    HARNESS_AWAIT(!harnessSinglesChosen);
    model.ignoresTaps = NO;
    tap(chips, @"downloaded_albums");
    HARNESS_CHECK(!harnessSinglesChosen);
    expectAlbums(chips);
    puts("PASS a tap Spotify does not act on ends with Singles not chosen");

    tap(chips, @"downloaded_albums");
    showEnd(chips);
    [singlesIn(chips) sendActionsForControlEvents:UIControlEventTouchUpInside];
    expectSinglesChosen(chips);
    tap(chips, @"clear");
    HARNESS_CHECK(!harnessSinglesChosen && !singlesIn(chips));
    for (UICollectionViewCell *cell in chips.visibleCells) HARNESS_CHECK(![((SGRSinglesHarnessCell *)cell).label.text isEqualToString:@"Singles"]);
    puts("PASS Clear leaves no Singles in the row");

    tap(chips, @"downloaded");
    showEnd(chips);
    [singlesIn(chips) sendActionsForControlEvents:UIControlEventTouchUpInside];
    expectSinglesChosen(chips);
    harnessAccount = [SGAccountScope new];
    [chips setNeedsLayout];
    [chips layoutIfNeeded];
    HARNESS_CHECK(!harnessSinglesChosen);
    expectAlbums(chips);
    puts("PASS another account starts without Singles");
    puts("PASS all singles");
    exit(0);
}
