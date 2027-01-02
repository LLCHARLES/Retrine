// Compact library's menu (Library.h): with the root's filter chips hidden, a button in the header whose menu
// reaches what the chips and the list's sort row offer, through Spotify's own controls. Nothing here keeps a sort
// order, a view or a filter of its own: each item finds Spotify's control as the menu opens and fires it the way a
// tap does, so Spotify's sheet, its list and its chips' model stay the only ones.
//
// The controls, by Spotify's identifiers and class names (Spotify 9.1.x): the sort row's
// sort button YourLibraryContent.sort and its list or grid toggle YourLibraryContent.gridToggle, in the list
// (YourLibraryContent.collectionView), which reuses them away as it scrolls; a grid card is
// Components.UI.CardLibrary; the chips are a collection view, Layout.CollectionView, under
// YourLibraryHeaderContentFiltersView, and while a filter is on its first cell is a clear chip, a cell whose class
// name holds ClearChip, which the chips' delegate clears on selection.
//
// When something the menu needs is missing, the chips stay: SGRLibraryMenuStandsIn answers NO until the page's sort
// and view controls have been seen, while a filter is on with no clear chip to clear it, and for good on a page
// where something the menu fired could not be found.
//
// Nothing the sort row says is kept: Spotify changes it from its own sheet, in a cell the list may have put away, so
// what was read once may no longer be so. The menu names the order only while the row is on screen to read it from.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Library.h"
#import "SGRLibraryCategoryCard.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Navigation/Links.h"

static NSString *const kSortID = @"YourLibraryContent.sort";
static NSString *const kViewID = @"YourLibraryContent.gridToggle";
static NSString *const kCardID = @"Components.UI.CardLibrary";
static NSString *const kChipsID = @"Layout.CollectionView";
static NSString *const kClearChipMarker = @"ClearChip";

// On the chips' view: their collection, found last. On the page: that the sort row and the toggle have been seen, and
// a failure.
static char kChipsKey, kSortSeenKey, kViewSeenKey, kFailedKey, kFilterRestoredKey, kLayoutSyncedKey;
// On the chips' collection: whether a filter of theirs could be cleared at the page's last look. On the list: the
// identifier of the sort row's control to fire once the list is back at its top.
static char kClearableKey, kPendingKey, kRestoringKey, kSyncQueuedKey;
// On the header: the menu button, and the capsule toolbar buttons.
static char kButtonKey, kToolbarDownloadsKey, kToolbarMoreKey;
// On the page: pending category switch after clearing an incompatible active filter.
static char kPendingCategoryKey, kPendingCategoryTimeKey;
// On the chips' collection: our Singles chip and the offsets between which the same chips are on screen. On the cell of Spotify's Albums chip: that
// it reads Singles.
static char kSinglesKey, kSinglesSeenKey, kSinglesTitleKey;

BOOL SGRLibraryCompact(void) {
    static BOOL compact;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ compact = SGFlag(SGRKeyLibraryHideChips, NO); });
    return compact;
}

BOOL SGRLibraryCategoryCardOn(void) {
    return SGFlag(SGRKeyLibraryCategoryCard, YES);
}

BOOL SGRLibraryCategoryCardActive(void) {
    return SGRLibraryCategoryCardOn() && !SGRLibraryCompact();
}

BOOL SGRLibrarySinglesOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGFlag(SGRKeyLibrarySingles, NO); });
    return on;
}

BOOL SGRLibraryKeepFilter(void) {
    return SGFlag(SGRKeyLibraryKeepFilter, NO);
}

BOOL SGRLibrarySearchStays(void) {
    return SGFlag(SGRKeyLibrarySearchStays, NO);
}

#pragma mark - Spotify's controls

static UIView *filtersOf(UIView *page) {
    return SGRChildNamed(SGRLibraryRootHeaderIn(page), @"YourLibraryHeaderContentFiltersView");
}

static UICollectionView *chipsIn(UIView *filters) {
    UIView *found = filters ? SGRFindByIdentifier(filters, kChipsID, &kChipsKey) : nil;
    return [found isKindOfClass:UICollectionView.class] ? (UICollectionView *)found : nil;
}

// One of the sort row's controls while it is on the page, looked for afresh each time and never under a hidden view:
// a cell the list has put away for reuse stays in it, hidden, its control no longer the row's.
static UIView *liveIn(UIView *root, BOOL (^match)(UIView *)) {
    if (root.hidden || root.alpha < 0.01) return nil;
    if (match(root)) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = liveIn(sub, match);
        if (found) return found;
    }
    return nil;
}

static UIView *liveControl(UIView *root, NSString *identifier) {
    return liveIn(root, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqualToString:identifier];
    });
}

// A chip drawn as chosen: its cell selected, or a control or element inside it that says so.
static BOOL selectedChip(UICollectionViewCell *cell) {
    __block BOOL chosen = cell.selected;
    SGForEachView(cell, ^(UIView *view) {
        if (chosen) return;
        chosen = (view.accessibilityTraits & UIAccessibilityTraitSelected) || ([view isKindOfClass:UIControl.class] && ((UIControl *)view).selected);
    });
    return chosen;
}

static BOOL shown(UIView *view, UIView *root) {
    for (UIView *up = view; up; up = up.superview) {
        if (up == root) return YES;
        if (up.hidden || up.alpha < 0.01) return NO;
    }
    return NO;
}

static void themeControl(UIView *control, BOOL chip, BOOL selected) {
    if (!control.window || !SGRThemeStyle) return;
    SGRThemePalette *palette = SGRThemeForPage(@"library");
    UICollectionViewCell *cell = [control isKindOfClass:UICollectionViewCell.class] ? (id)control : nil;
    UIView *content = cell.contentView;
    UIView *pill = chip ? SGFirstView(control, ^BOOL(UIView *view) {
        return view != cell && view != content && view.layer.cornerRadius > 0 &&
               ![view isKindOfClass:UIImageView.class] && ![view isKindOfClass:UILabel.class];
    }) : nil;
    if (chip && !pill) {
        if (content.layer.cornerRadius > 0) pill = content;
        else if (control.layer.cornerRadius > 0) pill = control;
    }
    BOOL chosen = selected && pill;
    UIColor *ink = chosen ? palette.card : palette.primary;
    SGForEachView(control, ^(UIView *view) {
        UIColor *fill = view == pill ? (chosen ? palette.accent : palette.card)
                      : (view == cell || view == content) ? UIColor.clearColor : nil;
        SGRThemeStyle(view, ink, fill);
    });
}

static void themeChips(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        BOOL clear = [NSStringFromClass(cell.class) containsString:kClearChipMarker];
        themeControl(cell, YES, !clear && selectedChip(cell));
    }
}

void SGRLibraryThemeFilters(UIView *filters) {
    if (!SGRThemeStyle || !filters.window) return;
    UICollectionView *chips = chipsIn(filters);
    if (chips) themeChips(chips);
    else SGForEachView(filters, ^(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) themeControl(view, YES, ((UIButton *)view).selected);
    });
}

void SGRLibraryThemeControl(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier isEqual:SGRLibraryListIdentifier]) SGRLibraryThemeList(view);
    else if ([identifier isEqual:kSortID] || [identifier isEqual:kViewID] || SGRLibraryHeaderAction(identifier))
        themeControl(view, NO, NO);
    else if ([view isKindOfClass:SGClassOnce(objc_lookUpClass("_TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView"))])
        SGRLibraryThemeFilters(view);
}

static void liveControls(UIView *root, UIView *__strong *sort, UIView *__strong *toggle) {
    liveIn(root, ^BOOL(UIView *view) {
        NSString *identifier = view.accessibilityIdentifier;
        if (!*sort && [identifier isEqualToString:kSortID]) *sort = view;
        if (!*toggle && [identifier isEqualToString:kViewID]) *toggle = view;
        return *sort && *toggle;
    });
}

@interface SGRLibrarySortControls : NSObject
@property (nonatomic, weak) UIView *sort, *toggle;
@property (nonatomic, copy) NSIndexPath *path;
@property (nonatomic, strong) NSMapTable<UIView *, NSHashTable<CALayer *> *> *misses;
@end
@implementation SGRLibrarySortControls
@end

static void discoverSortControls(SGRLibrarySortControls *cache, UIView *root, UIView *list,
                                 UIView *__strong *sort, UIView *__strong *toggle) {
    if (!cache.misses) cache.misses = NSMapTable.weakToStrongObjectsMapTable;
    for (UIView *row in root == list ? list.subviews : @[root]) {
        if (row.hidden || row.alpha < 0.01) {
            [cache.misses removeObjectForKey:row];
            continue;
        }
        // A cell can populate its content after the list has already laid out an empty row.
        UIView *content = [row isKindOfClass:UICollectionViewCell.class] ? ((UICollectionViewCell *)row).contentView : row;
        NSArray<CALayer *> *children = content.layer.sublayers;
        NSHashTable<CALayer *> *previous = [cache.misses objectForKey:row];
        if (previous && ![row.accessibilityIdentifier isEqual:kSortID] && ![row.accessibilityIdentifier isEqual:kViewID]) {
            NSUInteger visible = 0;
            BOOL changed = NO;
            for (CALayer *layer in children) {
                if (layer.hidden || layer.opacity < 0.01) continue;
                if (![previous containsObject:layer]) { changed = YES; break; }
                visible++;
            }
            if (!changed && visible == previous.count) continue;
        }
        liveControls(row, sort, toggle);
        if ((*sort && [*sort isDescendantOfView:row]) || (*toggle && [*toggle isDescendantOfView:row])) {
            [cache.misses removeObjectForKey:row];
            if (*sort && *toggle) break;
        } else {
            NSHashTable<CALayer *> *snapshot = NSHashTable.weakObjectsHashTable;
            for (CALayer *layer in children)
                if (!layer.hidden && layer.opacity >= 0.01) [snapshot addObject:layer];
            [cache.misses setObject:snapshot forKey:row];
        }
    }
}

static void themeSortRow(UIView *list) {
    static char cacheKey;
    SGRLibrarySortControls *cache = objc_getAssociatedObject(list, &cacheKey);
    UIView *sort = cache.sort, *toggle = cache.toggle;
    if (![sort.accessibilityIdentifier isEqual:kSortID] || !shown(sort, list) ||
        ![toggle.accessibilityIdentifier isEqual:kViewID] || !shown(toggle, list)) {
        UICollectionView *collection = [list isKindOfClass:UICollectionView.class] ? (id)list : nil;
        UIView *root = list;
        if (collection.dataSource && collection.contentOffset.y > -collection.adjustedContentInset.top) {
            NSIndexPath *path = cache.path ?: [NSIndexPath indexPathForItem:0 inSection:0];
            if (![collection.indexPathsForVisibleItems containsObject:path]) return;
            if (cache.path) root = [collection cellForItemAtIndexPath:path];
        }
        if (!root) return;
        if (!cache) {
            cache = [SGRLibrarySortControls new];
            objc_setAssociatedObject(list, &cacheKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        sort = toggle = nil;
        discoverSortControls(cache, root, list, &sort, &toggle);
        if (!sort && !toggle) return;
        cache.sort = sort;
        cache.toggle = toggle;
        cache.path = nil;
        for (UIView *up = sort ?: toggle; up && up != list; up = up.superview) {
            if (![up isKindOfClass:UICollectionViewCell.class]) continue;
            cache.path = [collection indexPathForCell:(id)up];
            break;
        }
    }
    themeControl(sort, NO, NO);
    themeControl(toggle, NO, NO);
}

void SGRLibraryThemeList(UIView *list) {
    if (!SGRThemeStyle || !list.window) return;
    UIColor *canvas = SGRThemeForPage(@"library").canvas;
    SGRThemeStyle(list, nil, canvas);
    UIView *page = SGRLibraryPageAbove(list);
    if (page) {
        for (UIView *v = list.superview; v != page.superview; v = v.superview)
            SGRThemeStyle(v, nil, canvas);
    }
    themeSortRow(list);
}

static BOOL filterOn(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) return YES;
        if (selectedChip(cell)) return YES;
    }
    return NO;
}

static NSString *shownText(UIView *root);
static NSString *readOut(UIView *chip);
static void laySingles(UICollectionView *chips);

static UICollectionViewCell *clearChipIn(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker] && shown(cell, chips)) return cell;
    }
    return nil;
}

static NSString *activeFilterTitle(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) continue;
        // Singles is no chip of Spotify's to choose again: Downloaded, chosen beside it, is what is remembered.
        if (!selectedChip(cell) || objc_getAssociatedObject(cell, &kSinglesTitleKey)) continue;
        NSString *title = SGRLibraryNormalizedFilterTitle(shownText(cell));
        if (!title.length) title = SGRLibraryNormalizedFilterTitle(readOut(cell));
        if (title.length) return title;
    }
    return nil;
}

static void recordFilterIfKeeping(UIView *page, UICollectionView *chips, BOOL selected) {
    if (!SGRLibraryKeepFilter() || !page) return;
    if (!objc_getAssociatedObject(page, &kFilterRestoredKey)) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (selected) {
        NSString *title = activeFilterTitle(chips);
        if (title.length && ![[defaults stringForKey:SGRKeyLibrarySavedFilter] isEqualToString:title]) {
            [defaults setObject:title forKey:SGRKeyLibrarySavedFilter];
        }
    } else if ([defaults objectForKey:SGRKeyLibrarySavedFilter]) {
        [defaults removeObjectForKey:SGRKeyLibrarySavedFilter];
    }
}

void SGRLibraryRestoreSavedFilter(UIView *page, UIView *filters) {
    if (!SGRLibraryKeepFilter() || !page || !page.window || !filters) return;
    if (objc_getAssociatedObject(page, &kFilterRestoredKey)) return;
    UICollectionView *chips = chipsIn(filters);
    if (!chips || !chips.visibleCells.count) return;
    if (filterOn(chips)) {
        objc_setAssociatedObject(page, &kFilterRestoredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        recordFilterIfKeeping(page, chips, YES);
        return;
    }
    NSString *saved = SGRLibraryNormalizedFilterTitle([NSUserDefaults.standardUserDefaults stringForKey:SGRKeyLibrarySavedFilter]);
    if (!saved.length) {
        objc_setAssociatedObject(page, &kFilterRestoredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (objc_getAssociatedObject(page, &kRestoringKey)) return;
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) continue;
        NSString *candidate = shownText(cell) ?: readOut(cell);
        if (!SGRLibraryFilterMatches(saved, candidate)) continue;
        NSIndexPath *path = [chips indexPathForCell:cell];
        id<UICollectionViewDelegate> delegate = chips.delegate;
        if (!path || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return;
        NSObject *request = [NSObject new];
        objc_setAssociatedObject(page, &kRestoringKey, request, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakPage = page;
        __weak UICollectionView *weakChips = chips;
        __weak id<UICollectionViewDelegate> weakDelegate = delegate;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *owner = weakPage;
            if (objc_getAssociatedObject(owner, &kRestoringKey) != request) return;
            objc_setAssociatedObject(owner, &kRestoringKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UICollectionView *live = weakChips;
            id<UICollectionViewDelegate> liveDelegate = live.delegate;
            if (!owner.window || !live || live != chipsIn(filtersOf(owner)) || !liveDelegate || liveDelegate != weakDelegate ||
                !SGRLibraryKeepFilter() || objc_getAssociatedObject(owner, &kFilterRestoredKey) || filterOn(live) ||
                !SGRLibraryFilterMatches(saved, [NSUserDefaults.standardUserDefaults stringForKey:SGRKeyLibrarySavedFilter])) return;
            if (path.section >= live.numberOfSections || path.item >= [live numberOfItemsInSection:path.section]) return;
            UICollectionViewCell *current = [live cellForItemAtIndexPath:path];
            if (!current || ![live.indexPathsForVisibleItems containsObject:path] ||
                !SGRLibraryFilterMatches(saved, shownText(current) ?: readOut(current))) {
                SGRLibraryRestoreSavedFilter(owner, filtersOf(owner));
                return;
            }
            objc_setAssociatedObject(owner, &kFilterRestoredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [liveDelegate collectionView:live didSelectItemAtIndexPath:path];
        });
        return;
    }
}

void SGRLibraryResetSavedFilterRestore(UIView *page) {
    if (page) objc_setAssociatedObject(page, &kRestoringKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (page) objc_setAssociatedObject(page, &kFilterRestoredKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// A toggle can reload just the chips while the sort controls are scrolled under them.
void SGRLibraryWatchFilterChanges(UIView *filters) {
    static char selectionKey;
    UICollectionView *chips = chipsIn(filters);
    if (!chips || objc_getAssociatedObject(chips, &selectionKey)) return;
    __weak UIView *weakFilters = filters;
    if (!SGRObserveLayout(chips, ^(UIView *view) {
        UICollectionView *collection = (id)view;
        laySingles(collection);
        if (SGRThemeStyle) themeChips(collection);
        UIView *band = weakFilters;
        UIView *page = SGRLibraryPageAbove(band);
        if (page && band) SGRLibraryRestoreSavedFilter(page, band);
        if (page) {
            SGRLibrarySyncCategoryCard(page);
            NSNumber *pendingCat = objc_getAssociatedObject(page, &kPendingCategoryKey);
            if (pendingCat && !filterOn(collection)) {
                NSNumber *stamp = objc_getAssociatedObject(page, &kPendingCategoryTimeKey);
                objc_setAssociatedObject(page, &kPendingCategoryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(page, &kPendingCategoryTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!stamp || CACurrentMediaTime() - stamp.doubleValue <= 2.0) {
                    SGRLibraryCategory target = (SGRLibraryCategory)pendingCat.integerValue;
                    __weak UIView *weakPage = page;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        UIView *owner = weakPage;
                        if (owner.window) SGRLibraryActivateCategory(owner, target);
                    });
                }
            }
        }
        if (collection.tracking || collection.decelerating ||
            ![collection.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForItem:0 inSection:0]]) return;
        NSNumber *before = objc_getAssociatedObject(collection, &selectionKey);
        BOOL selected = filterOn(collection);
        if (selected) recordFilterIfKeeping(page, collection, YES);
        if (before.boolValue == selected) return;
        objc_setAssociatedObject(collection, &selectionKey, @(selected), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!selected) recordFilterIfKeeping(page, collection, NO);
        if (page) SGRLibrarySyncCategoryCard(page);
        if (!page || band.hidden || band.alpha < 0.01) return;
        UIScrollView *list = SGRLibraryListIn(page);
        if (SGRThemeStyle) SGRLibraryThemeList(list);
        if (!list || list.tracking || list.dragging || list.decelerating) return;
        UIView *sort = liveControl(list, kSortID);
        if (sort && CGRectIntersectsRect(SGFrameIn(sort, page), SGFrameIn(band, page)))
            list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
    })) return;
    objc_setAssociatedObject(chips, &selectionKey, @(filterOn(chips)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    laySingles(chips);
    UIView *page = SGRLibraryPageAbove(filters);
    if (page) SGRLibrarySyncCategoryCard(page);
}

// No filter on, or one the clear chip clears.
static BOOL clearable(UICollectionView *chips) {
    return !filterOn(chips) || clearChipIn(chips) != nil;
}

// What VoiceOver reads for a chip: the first name it or a view inside it gives.
static NSString *readOut(UIView *chip) {
    __block NSString *name = nil;
    SGForEachView(chip, ^(UIView *view) {
        if (!name.length) name = view.accessibilityLabel;
    });
    return name;
}

// The first label showing a text under `root`, a hidden one not counting.
static UILabel *shownLabel(UIView *root) {
    return (UILabel *)liveIn(root, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && SGRLibraryNormalizedFilterTitle(((UILabel *)view).text);
    });
}

static NSString *shownText(UIView *root) {
    return SGRLibraryNormalizedFilterTitle(shownLabel(root).text);
}

// What the sort row says its order is: the text it shows, else what it reads out.
static NSString *sortName(UIView *sort) {
    NSString *name = shownText(sort);
    if (!name.length) name = sort.accessibilityValue.length ? sort.accessibilityValue : sort.accessibilityLabel;
    return name ?: @"";
}

static void noteSeen(UIView *page, UIView *sort, UIView *toggle) {
    if (sort) objc_setAssociatedObject(page, &kSortSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (toggle) objc_setAssociatedObject(page, &kViewSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL seen(UIView *page, const void *key) {
    return objc_getAssociatedObject(page, key) != nil;
}

typedef NS_ENUM(NSInteger, SGRLibraryView) {
    SGRLibraryViewUnknown,
    SGRLibraryViewList,
    SGRLibraryViewGrid,
};

// Grid while a card of Spotify's grid is on screen, list while an item that is no card is; unknown with no item
// (an empty library, a list still loading), the sort row's own cell not counting as one.
static SGRLibraryView currentView(UIView *page, UIView *sort) {
    UIScrollView *list = SGRLibraryListIn(page);
    if (![list isKindOfClass:UICollectionView.class]) return SGRLibraryViewUnknown;
    BOOL item = NO;
    for (UICollectionViewCell *cell in ((UICollectionView *)list).visibleCells) {
        if (sort && [sort isDescendantOfView:cell]) continue;
        __block BOOL card = NO;
        SGForEachView(cell, ^(UIView *view) {
            if (!card && [view.accessibilityIdentifier isEqualToString:kCardID]) card = YES;
        });
        if (card) return SGRLibraryViewGrid;
        item = YES;
    }
    return item ? SGRLibraryViewList : SGRLibraryViewUnknown;
}

// The page's chips come back, for good on this page.
static void giveUp(UIView *page, NSString *what) {
    SGLog(@"redesign library: %@ not found, the chips stay", what);
    objc_setAssociatedObject(page, &kFailedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [page setNeedsLayout];
}

static BOOL atTop(UIScrollView *list) {
    return list.contentOffset.y <= -list.adjustedContentInset.top + 0.5;
}

static void activateRow(UIView *page, UIView *control, NSString *identifier) {
    if (![identifier isEqual:kViewID] || !SGRLibraryLayoutValid([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryLayout])) {
        SGRActivate(control);
        return;
    }
    BOOL grid = SGRLibraryLayoutIsGrid(SGRLibraryLayoutStored());
    SGRLibraryView target = grid ? SGRLibraryViewGrid : SGRLibraryViewList;
    UIView *sort = liveControl(page, kSortID);
    if (currentView(page, sort) != target) {
        if (!SGRActivate(control)) return;
        if (currentView(page, sort) != target) return;
    }
    objc_setAssociatedObject(page, &kLayoutSyncedKey, @(grid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Fires the sort row's control `identifier`: in place while the row is on screen. The list reuses the row away once
// it scrolls out of sight, so a row not on screen is brought back the way the user would bring it back: the list
// scrolls to its top, in sight, and stays there, and the control fires once it is (SGRLibraryCollectionLaidOut), so
// Spotify's sheet or its new view opens over the row it came from.
static void fireRow(UIView *page, NSString *identifier) {
    UIScrollView *list = SGRLibraryListIn(page);
    if (list) objc_setAssociatedObject(list, &kPendingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    UIView *control = liveControl(page, identifier);
    if (control) {
        activateRow(page, control, identifier);
        return;
    }
    if (!list || atTop(list)) {
        if (SGRLibraryCompact()) giveUp(page, identifier);
        else if (list) {
            // If a tall category header pushed y = 0 below the viewport, scroll to y = 0 so the sort row mounts.
            UIView *header = SGRLibraryRootHeaderIn(page);
            CGFloat headerBottom = header ? CGRectGetMaxY([header convertRect:header.bounds toView:page]) : 0;
            CGFloat targetY = -headerBottom;
            if (fabs(list.contentOffset.y - targetY) > 1.0) {
                objc_setAssociatedObject(list, &kPendingKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
                [list setContentOffset:CGPointMake(list.contentOffset.x, targetY) animated:!SGRReduceMotion()];
                [list layoutIfNeeded];
            }
        }
        return;
    }
    objc_setAssociatedObject(list, &kPendingKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [list setContentOffset:CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top) animated:!SGRReduceMotion()];
    [list layoutIfNeeded];
}

// What fireRow left for the list, once it is back at its top. A finger on the list before then takes it over, and
// the control is not fired.
static void firePending(UICollectionView *list) {
    NSString *identifier = objc_getAssociatedObject(list, &kPendingKey);
    if (!identifier) return;
    if (list.isTracking) {
        objc_setAssociatedObject(list, &kPendingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }
    UIView *page = SGRLibraryPageAbove(list);
    if (!atTop(list) && (!page || !liveControl(page, identifier))) return;
    objc_setAssociatedObject(list, &kPendingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!page) return;
    // Out of the list's pass: what the control does (a sheet, the list reloaded in its other view) is not done in
    // the middle of laying the list out.
    __weak UICollectionView *weakList = list;
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *live = weakList;
        UIView *owner = weakPage;
        if (!owner.window || !live || live.isTracking || SGRLibraryPageAbove(live) != owner) return;
        if (!atTop(live) && !liveControl(owner, identifier)) return;
        fireRow(owner, identifier);
    });
}

void SGRLibraryCollectionLaidOut(UICollectionView *view) {
    firePending(view);
    static Class listClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ listClass = objc_getClass("_TtC21YourLibrary_CommonKit25YourLibraryCollectionView"); });
    if (listClass && [view isKindOfClass:listClass]) {
        if (view.isTracking || view.isDecelerating) return;
        UIView *page = SGRLibraryPageAbove(view);
        if (!page || objc_getAssociatedObject(page, &kFailedKey)) return;
        BOOL needSort = !seen(page, &kSortSeenKey), needView = !seen(page, &kViewSeenKey);
        if (!needSort && !needView) return;
        UIView *sort = nil, *toggle = nil;
        if (needSort && needView) liveControls(view, &sort, &toggle);
        else if (needSort) sort = liveControl(view, kSortID);
        else toggle = liveControl(view, kViewID);
        noteSeen(page, sort, toggle);
        if (seen(page, &kSortSeenKey) && seen(page, &kViewSeenKey)) [page setNeedsLayout];
        return;
    }
    NSNumber *was = objc_getAssociatedObject(view, &kClearableKey);
    if (!was) return;
    BOOL now = clearable(view);
    if (now == was.boolValue) return;
    objc_setAssociatedObject(view, &kClearableKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [SGRLibraryPageAbove(view) setNeedsLayout];
}

static NSIndexPath *findClearChipPath(UICollectionView *chips,
                                      UIView *filters,
                                      NSString *__autoreleasing *spokenTitle);

// Clears the filter the way a tap on Spotify's clear chip does: the chips' delegate told the chip was selected.
static void clearFilter(UIView *page) {
    if (SGRLibraryKeepFilter()) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLibrarySavedFilter];
    }
    UIView *filters = filtersOf(page);
    UICollectionView *chips = chipsIn(filters);
    NSIndexPath *path = findClearChipPath(chips, filters, NULL);
    id<UICollectionViewDelegate> delegate = chips.delegate;
    if (!path || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
        if (SGRLibraryCompact()) giveUp(page, @"the clear chip");
        return;
    }
    [delegate collectionView:chips didSelectItemAtIndexPath:path];
}

void SGRLibraryClearFilter(UIView *page) {
    if (!page) return;
    objc_setAssociatedObject(page, &kPendingCategoryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(page, &kPendingCategoryTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    clearFilter(page);
    SGRLibrarySyncCategoryCard(page);
}

// The page remembers which family (grid or not) it last matched Spotify's view to, so a layout chosen in Settings
// after the page appeared is matched once on its next pass, and one chosen from the menu, which flips the view
// itself, is not flipped again.
void SGRLibrarySyncLayoutToggleIfNeeded(UIView *page) {
    if (!page || !page.window) return;
    id storedObj = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryLayout];
    if (!SGRLibraryLayoutValid(storedObj)) return;
    BOOL wantGrid = SGRLibraryLayoutIsGrid(SGRLibraryLayoutFromObject(storedObj));
    NSNumber *synced = objc_getAssociatedObject(page, &kLayoutSyncedKey);
    if (synced && synced.boolValue == wantGrid) return;
    UIScrollView *list = SGRLibraryListIn(page);
    if (list.tracking || list.decelerating || objc_getAssociatedObject(list, &kPendingKey) ||
        objc_getAssociatedObject(page, &kSyncQueuedKey)) return;
    UIView *sort = nil, *toggle = nil;
    liveControls(page, &sort, &toggle);
    if (!toggle) return;
    SGRLibraryView view = currentView(page, sort);
    if (view == SGRLibraryViewUnknown) return;
    BOOL isGrid = view == SGRLibraryViewGrid;
    if (wantGrid == isGrid) {
        objc_setAssociatedObject(page, &kLayoutSyncedKey, @(wantGrid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    objc_setAssociatedObject(page, &kLayoutSyncedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(page, &kSyncQueuedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *owner = weakPage;
        if (!owner) return;
        objc_setAssociatedObject(owner, &kSyncQueuedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIScrollView *live = SGRLibraryListIn(owner);
        id current = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryLayout];
        if (!owner.window || live.tracking || live.decelerating || objc_getAssociatedObject(live, &kPendingKey) ||
            !SGRLibraryLayoutValid(current) || wantGrid != SGRLibraryLayoutIsGrid(SGRLibraryLayoutFromObject(current))) return;
        UIView *button = liveControl(owner, kViewID);
        if (button) activateRow(owner, button, kViewID);
    });
}

#pragma mark - Singles in Downloaded

// With Downloaded chosen, a chip of ours stands after Spotify's last one. A tap chooses Spotify's own Albums there, whose
// list PinOrder.x cuts to the singles, and Spotify's chosen Albums chip then reads Singles: its look, its place over
// Downloaded, the tap that leaves it and what the other chips do stay Spotify's.
static NSString *const kDownloadedID = @"downloaded", *const kDownloadedPrefix = @"downloaded_", *const kDownloadedAlbumsID = @"downloaded_albums";

// Spotify asks for the list on the tap itself; a tap with none asked for by then did nothing.
static const NSTimeInterval kSinglesTapWait = 1;
static __weak UIView *singlesPage;   // the library page on screen

typedef NS_ENUM(NSInteger, SGRSinglesPhase) {
    SGRSinglesOff,
    SGRSinglesTapped,   // Albums fired, Spotify's chips not yet showing it chosen
    SGRSinglesShown,
};

static NSString *singlesTitle(void) {
    return SGL(@"library.filter.singles", @"Singles");
}

// `title` drawn as `label` draws its text.
static NSAttributedString *drawnAs(UILabel *label, NSString *title) {
    NSMutableAttributedString *text = [label.attributedText mutableCopy];
    [text replaceCharactersInRange:NSMakeRange(0, text.length) withString:title];
    return text;
}

static CGFloat drawnWidth(NSAttributedString *text) {
    return ceil(text.size.width);
}

// Spotify's layout has UIKit mirror the row right to left: the frames in it still run from the left, and only the cells
// are turned back to read. What else stands in the row has to turn itself.
static BOOL mirrored(UICollectionView *chips) {
    return [chips convertPoint:CGPointMake(1, 0) toView:chips.superview].x < [chips convertPoint:CGPointZero toView:chips.superview].x;
}

@interface SGRLibrarySinglesChip : UIControl
@property (nonatomic, weak) UICollectionView *chips;
@property (nonatomic, copy) NSIndexPath *albums;
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, readonly) SGRSinglesPhase phase;
- (void)enter:(SGRSinglesPhase)phase;
- (void)sgr_tapped;
@end

@implementation SGRLibrarySinglesChip {
    UIView *_pill;
    UILabel *_label;
    NSAttributedString *_text;   // as Spotify's chip had it; a theme recolors the label's own
    CGFloat _padding, _room, _written;
    NSUInteger _taps;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _pill = [UIView new];
    _pill.userInteractionEnabled = NO;
    [self addSubview:_pill];
    _label = [UILabel new];
    _label.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_label];
    self.accessibilityIdentifier = @"SGR.Library.Singles";
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = singlesTitle();
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsLayout) name:SGPageThemeDidChange object:nil];
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (SGRThemeStyle || SGBelowiOS26() || SGRReduceTransparency()) self.alpha = highlighted ? 0.78 : 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _pill.frame = bounds;
    _pill.layer.cornerRadius = bounds.size.height / 2;
    _pill.layer.cornerCurve = kCACornerCurveContinuous;
    _label.frame = CGRectInset(bounds, _padding / 2, 0);
    static char glassKey;
    SGRGlassCapsuleInside(self, &glassKey, SGRThemeStyle ? CGSizeZero : bounds.size, NO);
    if (SGRThemeStyle) themeControl(self, YES, NO);
    else _pill.backgroundColor = nil;
}

- (void)enter:(SGRSinglesPhase)phase {
    if (phase == _phase) return;
    _phase = phase;
    self.account = phase == SGRSinglesOff ? nil : SGAccountScope.current;
    if (SGRLibraryPageAbove(self.chips) == singlesPage) SGRLibraryChooseSingles(phase != SGRSinglesOff);
}

- (void)sgr_tapped {
    UICollectionView *chips = self.chips;
    id<UICollectionViewDelegate> delegate = chips.delegate;
    if (![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return;
    [self enter:SGRSinglesTapped];
    SGRLibraryTapSingles();
    NSUInteger tap = ++_taps;
    [delegate collectionView:chips didSelectItemAtIndexPath:self.albums];
    __weak SGRLibrarySinglesChip *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSinglesTapWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRLibrarySinglesChip *chip = weakSelf;
        if (chip && chip->_taps == tap && chip.phase == SGRSinglesTapped && SGRLibraryDropUnaskedSingles()) [chip enter:SGRSinglesOff];
    });
}

// The room the chip takes past the end of Spotify's chips, given back when it goes.
- (void)keepRoom:(CGFloat)room {
    UICollectionView *chips = self.chips;
    UIEdgeInsets inset = chips.contentInset;
    CGFloat spotify = inset.right == _written ? inset.right - _room : inset.right;
    _room = room;
    _written = spotify + room;
    if (inset.right == _written) return;
    inset.right = _written;
    chips.contentInset = inset;
}

- (void)leave {
    if (!self.superview) return;
    [self removeFromSuperview];
    [self keepRoom:0];
}

// After Spotify's last chip, as far from it as the chips stand from each other, in the text and padding of `albums`.
- (void)standAfter:(NSArray<UICollectionViewLayoutAttributes *> *)row like:(UILabel *)label width:(CGFloat)width {
    UICollectionView *chips = self.chips;
    CGRect first = row.firstObject.frame, before = row[row.count - 2].frame, last = row.lastObject.frame;
    NSAttributedString *text = drawnAs(label, singlesTitle());
    if (![_text isEqualToAttributedString:text]) {
        _text = text;
        _label.attributedText = text;
        _label.textAlignment = NSTextAlignmentCenter;
        [self setNeedsLayout];
    }
    _padding = width - drawnWidth(label.attributedText);
    CGFloat gap = CGRectGetMinX(last) - CGRectGetMaxX(before);
    CGFloat own = drawnWidth(text) + _padding;
    CGRect frame = CGRectMake(CGRectGetMaxX(last) + gap, CGRectGetMinY(last), own, last.size.height);
    BOOL coming = self.superview != chips;
    if (coming || !CGRectEqualToRect(self.frame, frame)) {
        [UIView performWithoutAnimation:^{
            if (coming) self.transform = mirrored(chips) ? CGAffineTransformMakeScale(-1, 1) : CGAffineTransformIdentity;
            self.frame = frame;
            if (coming) [chips addSubview:self];
            [self layoutIfNeeded];
        }];
    }
    [self keepRoom:MAX(0, CGRectGetMaxX(frame) + CGRectGetMinX(first) - chips.contentSize.width)];
}
@end

// What Spotify's Albums chip said before it read Singles.
@interface SGRSinglesTitle : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) CGFloat padding;
@property (nonatomic, strong) NSMapTable<UIView *, NSString *> *spoken;
@end
@implementation SGRSinglesTitle
@end

static void readSingles(UIView *cell, CGRect place, BOOL fromRight) {
    UILabel *label = shownLabel(cell);
    if (!label) return;
    NSString *title = singlesTitle();
    SGRSinglesTitle *was = objc_getAssociatedObject(cell, &kSinglesTitleKey);
    if (!was || ![label.text isEqualToString:title]) {
        NSString *albums = label.text;
        if (!was) {
            was = [SGRSinglesTitle new];
            was.text = albums;
            was.padding = place.size.width - drawnWidth(label.attributedText);
            was.spoken = NSMapTable.weakToStrongObjectsMapTable;
            objc_setAssociatedObject(cell, &kSinglesTitleKey, was, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        label.attributedText = drawnAs(label, title);
        // A label with no name of its own reads its text, so what still says Albums was given it.
        SGForEachView(cell, ^(UIView *view) {
            NSString *spoken = view.accessibilityLabel;
            if (![spoken containsString:albums]) return;
            [was.spoken setObject:spoken forKey:view];
            view.accessibilityLabel = [spoken stringByReplacingOccurrencesOfString:albums withString:title];
        });
    }
    CGFloat width = was.padding + drawnWidth(label.attributedText);
    CGRect frame = CGRectMake(fromRight ? CGRectGetMaxX(place) - width : CGRectGetMinX(place), CGRectGetMinY(place), width, place.size.height);
    if (!CGRectEqualToRect(cell.frame, frame)) cell.frame = frame;
}

// Spotify slides a copy of the chip over the row, beside it and so not mirrored with it, until the cell itself shows.
static void readSinglesInCopies(UICollectionView *chips) {
    for (UIView *copy in chips.superview.subviews)
        if ([copy.accessibilityIdentifier isEqualToString:kDownloadedAlbumsID]) readSingles(copy, copy.frame, mirrored(chips));
}

// Spotify may give the cell to another chip, or keep it and find its own title unchanged, so ours goes from both.
static void readAlbums(UICollectionViewCell *cell, CGRect place) {
    SGRSinglesTitle *was = objc_getAssociatedObject(cell, &kSinglesTitleKey);
    if (!was) return;
    objc_setAssociatedObject(cell, &kSinglesTitleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *title = singlesTitle();
    UILabel *label = shownLabel(cell);
    if ([label.text isEqualToString:title]) label.attributedText = drawnAs(label, was.text);
    for (UIView *view in was.spoken) {
        NSString *spoken = [was.spoken objectForKey:view];
        if ([view.accessibilityLabel isEqualToString:[spoken stringByReplacingOccurrencesOfString:was.text withString:title]])
            view.accessibilityLabel = spoken;
    }
    if (!CGRectEqualToRect(cell.frame, place)) cell.frame = place;
}

// Spotify's name for a chip, on the chip view in its cell.
static NSString *chipID(UICollectionViewCell *cell) {
    if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) return nil;
    return SGFirstView(cell, ^BOOL(UIView *view) { return view.accessibilityIdentifier.length > 0; }).accessibilityIdentifier;
}

// After every pass of the root's chips: what they show chosen says whether our chip stands and whether Singles is on.
static void laySingles(UICollectionView *chips) {
    if (!SGRLibrarySinglesOn() || !chips.window || !SGRLibraryPageAbove(chips)) return;
    // Scrolling changes nothing here but which chips are on screen, and between two of their edges not even that.
    CGFloat x = chips.contentOffset.x;
    if (chips.isDragging || chips.isDecelerating) {
        NSValue *seen = objc_getAssociatedObject(chips, &kSinglesSeenKey);
        if (seen && x >= seen.CGPointValue.x && x <= seen.CGPointValue.y) return;
    }
    SGRLibrarySinglesChip *singles = objc_getAssociatedObject(chips, &kSinglesKey);
    NSMutableDictionary<NSIndexPath *, UICollectionViewLayoutAttributes *> *places = [NSMutableDictionary dictionary];
    NSMutableArray<UICollectionViewLayoutAttributes *> *row = [NSMutableArray array];
    for (NSInteger section = 0; section < chips.numberOfSections; section++) {
        for (NSInteger item = 0; item < [chips numberOfItemsInSection:section]; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
            UICollectionViewLayoutAttributes *place = [chips layoutAttributesForItemAtIndexPath:path];
            if (!place) return;
            places[path] = place;
            [row addObject:place];
        }
    }
    if (row.count < 2) return;
    CGPoint seen = CGPointMake(-CGFLOAT_MAX, CGFLOAT_MAX);
    for (UICollectionViewLayoutAttributes *place in row) {
        for (NSNumber *edge in @[@(CGRectGetMinX(place.frame) - chips.bounds.size.width), @(CGRectGetMaxX(place.frame))]) {
            if (edge.doubleValue <= x) seen.x = MAX(seen.x, edge.doubleValue);
            else seen.y = MIN(seen.y, edge.doubleValue);
        }
    }
    objc_setAssociatedObject(chips, &kSinglesSeenKey, [NSValue valueWithCGPoint:seen], OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UICollectionViewCell *albums = nil;
    BOOL elsewhere = singles && !places[singles.albums];
    for (UICollectionViewCell *cell in chips.visibleCells) {
        NSString *name = chipID(cell);
        if (!name) continue;
        if ([name isEqualToString:kDownloadedAlbumsID]) {
            albums = cell;
            continue;
        }
        UICollectionViewLayoutAttributes *own = places[[chips indexPathForCell:cell]];
        if (own) readAlbums(cell, own.frame);
        if ([name hasPrefix:kDownloadedPrefix] ? selectedChip(cell) : ![name isEqualToString:kDownloadedID]) elsewhere = YES;
    }
    if (singles.phase != SGRSinglesOff && singles.account != SGAccountScope.current) [singles enter:SGRSinglesOff];

    NSIndexPath *path = albums ? [chips indexPathForCell:albums] : nil;
    if (path && places[path]) {
        CGRect place = places[path].frame;
        singles.albums = path;
        BOOL chosen = selectedChip(albums);
        if (chosen && singles.phase == SGRSinglesTapped) [singles enter:SGRSinglesShown];
        if (!chosen && singles.phase == SGRSinglesShown) [singles enter:SGRSinglesOff];
        if (chosen && singles.phase == SGRSinglesShown) {
            readSingles(albums, place, NO);
            readSinglesInCopies(chips);
        } else readAlbums(albums, place);
        UILabel *label = chosen ? nil : shownLabel(albums);
        if (label) {
            if (!singles) {
                singles = [[SGRLibrarySinglesChip alloc] initWithFrame:CGRectZero];
                singles.chips = chips;
                singles.albums = path;
                objc_setAssociatedObject(chips, &kSinglesKey, singles, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [singles standAfter:row like:label width:place.size.width];
        } else [singles leave];
    } else if (elsewhere) {
        [singles enter:SGRSinglesOff];
        [singles leave];
    }
}

void SGRLibrarySinglesPage(UIView *page, BOOL shown) {
    if (!SGRLibrarySinglesOn() || !page) return;
    if (!shown) {
        // Two pages can change places, the one coming on screen first.
        if (page != singlesPage) return;
        singlesPage = nil;
        SGRLibraryChooseSingles(NO);
        return;
    }
    singlesPage = page;
    UICollectionView *chips = chipsIn(filtersOf(page));
    SGRLibrarySinglesChip *singles = chips ? objc_getAssociatedObject(chips, &kSinglesKey) : nil;
    SGRLibraryChooseSingles(singles.phase != SGRSinglesOff && singles.account == SGAccountScope.current);
}

#pragma mark - the menu

static UIImage *symbol(NSString *name) {
    return [UIImage systemImageNamed:name];
}

static UIMenu *section(NSArray<UIMenuElement *> *children) {
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:children];
}

static NSString *layoutTitle(SGRLibraryLayout layout) {
    switch (layout) {
        case SGRLibraryLayoutCompact: return SGL(@"settings.library.layout.compact", @"Compact");
        case SGRLibraryLayoutGrid: return SGL(@"settings.library.menu.grid", @"Grid");
        case SGRLibraryLayoutSmallGrid: return SGL(@"settings.library.layout.small_grid", @"Small grid");
        default: return SGL(@"settings.library.menu.list", @"List");
    }
}

static NSString *layoutSymbol(SGRLibraryLayout layout) {
    switch (layout) {
        case SGRLibraryLayoutCompact: return @"line.3.horizontal";
        case SGRLibraryLayoutGrid: return @"square.grid.2x2";
        case SGRLibraryLayoutSmallGrid: return @"square.grid.3x3";
        default: return @"list.bullet";
    }
}

NSArray<UIMenuElement *> *SGRLibraryMenuElements(UIView *page) {
    // The page looks again first: a filter the chips or the list took on since its last pass may be one the menu
    // cannot clear, and then the chips are back by the time the menu is.
    [page setNeedsLayout];
    [page layoutIfNeeded];

    NSMutableArray<UIMenuElement *> *elements = [NSMutableArray array];
    __weak UIView *weakPage = page;
    UIView *sort = nil, *toggle = nil;
    liveControls(page, &sort, &toggle);
    noteSeen(page, sort, toggle);

    if (seen(page, &kSortSeenKey)) {
        UIAction *action = [UIAction actionWithTitle:SGL(@"settings.library.menu.sort", @"Sort") image:symbol(@"arrow.up.arrow.down")
                                          identifier:nil handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kSortID);
        }];
        NSString *order = sort ? sortName(sort) : nil;
        if (order.length) action.subtitle = order;
        [elements addObject:section(@[action])];
    }

    if (seen(page, &kViewSeenKey)) {
        void (^flip)(UIAction *) = ^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kViewID);
        };
        SGRLibraryView view = currentView(page, sort);
        if (view == SGRLibraryViewUnknown) {
            NSString *toggleName = toggle.accessibilityLabel;
            NSString *title = toggleName.length ? toggleName : SGL(@"settings.library.menu.change_view", @"Change view");
            [elements addObject:section(@[[UIAction actionWithTitle:title image:symbol(@"square.grid.2x2") identifier:nil handler:flip]])];
        } else {
            BOOL currentlyGrid = view == SGRLibraryViewGrid;
            SGRLibraryLayout active = SGRLibraryEffectiveLayout(SGRLibraryLayoutStored(), currentlyGrid);
            NSMutableArray<UIAction *> *views = [NSMutableArray arrayWithCapacity:4];
            for (SGRLibraryLayout option = SGRLibraryLayoutList; option <= SGRLibraryLayoutSmallGrid; option++) {
                BOOL current = option == active;
                BOOL needsToggle = SGRLibraryLayoutIsGrid(option) != currentlyGrid;
                UIAction *action = [UIAction actionWithTitle:layoutTitle(option)
                                                       image:symbol(layoutSymbol(option))
                                                  identifier:nil
                                                     handler:^(UIAction *a) {
                    if (current) return;
                    UIView *owner = weakPage;
                    if (owner) objc_setAssociatedObject(owner, &kLayoutSyncedKey, needsToggle ? nil : @(currentlyGrid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    SGSetInt(SGRKeyLibraryLayout, option);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
                    if (owner && needsToggle) fireRow(owner, kViewID);
                }];
                action.state = current ? UIMenuElementStateOn : UIMenuElementStateOff;
                [views addObject:action];
            }
            [elements addObject:section(views)];
        }
    }

    UICollectionViewCell *chip = clearChipIn(chipsIn(filtersOf(page)));
    if (chip) {
        NSString *spoken = readOut(chip);
        NSString *title = spoken.length ? spoken : SGL(@"settings.library.menu.clear_filter", @"Clear filter");
        UIAction *clear = [UIAction actionWithTitle:title image:symbol(@"xmark") identifier:nil handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) clearFilter(owner);
        }];
        [elements addObject:section(@[clear])];
    }
    return elements;
}

BOOL SGRLibraryMenuStandsIn(UIView *page, UIView *filters) {
    if (objc_getAssociatedObject(page, &kFailedKey)) return NO;
    UICollectionView *chips = chipsIn(filters);
    if (!chips) return NO;
    // Watched from here on (SGRLibraryCollectionLaidOut), with what it says now.
    BOOL canClear = clearable(chips);
    objc_setAssociatedObject(chips, &kClearableKey, @(canClear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Looked for until both have been seen; after that the menu looks as it opens.
    if (!seen(page, &kSortSeenKey) || !seen(page, &kViewSeenKey)) {
        UIView *sort = nil, *toggle = nil;
        liveControls(page, &sort, &toggle);
        noteSeen(page, sort, toggle);
        if (!seen(page, &kSortSeenKey) || !seen(page, &kViewSeenKey)) return NO;
    }
    return canClear;
}

UIButton *SGRLibraryMenuButton(UIView *header) {
    UIButton *button = objc_getAssociatedObject(header, &kButtonKey);
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        // Spotify's header glyphs are 24pt in their 48pt buttons; a symbol at 20pt draws that size.
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
        UIImage *image = [UIImage systemImageNamed:@"line.3.horizontal.decrease" withConfiguration:size];
        [button setImage:image forState:UIControlStateNormal];
        button.tintColor = SGRPrimary();
        // The menu takes the appearance of its button; Spotify's pages are dark whatever the system is.
        button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        button.accessibilityLabel = SGL(@"settings.library.menu.a11y", @"Sort and view");
        button.accessibilityHint = SGL(@"settings.library.menu.hint", @"Sorts the library, changes its view or clears its filter");
        // A glyph that keeps its size at every text size shows larger on a long press, as a bar's buttons do.
        button.showsLargeContentViewer = YES;
        button.largeContentTitle = button.accessibilityLabel;
        button.largeContentImage = image;
        [button addInteraction:[UILargeContentViewerInteraction new]];
        __weak UIView *weakHeader = header;
        button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            UIView *page = SGRLibraryPageAbove(weakHeader);
            completion(page ? SGRLibraryMenuElements(page) : @[]);
        }]]];
        button.showsMenuAsPrimaryAction = YES;
        objc_setAssociatedObject(header, &kButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.superview != header) [header addSubview:button];
    return button;
}

#pragma mark - Category card and top-right glass capsule toolbar

static NSString *categoryLocalizedName(SGRLibraryCategory category) {
    switch (category) {
        case SGRLibraryCategoryPlaylists: return SGL(@"library.category.playlists", @"Playlists");
        case SGRLibraryCategoryArtists: return SGL(@"library.category.artists", @"Artists");
        case SGRLibraryCategoryAlbums: return SGL(@"library.category.albums", @"Albums");
        case SGRLibraryCategorySongs: return SGL(@"library.category.songs", @"Songs");
        case SGRLibraryCategoryDownloads: return SGL(@"library.category.downloads", @"Downloads");
    }
    return @"";
}

static BOOL cellMatchesCategory(UICollectionViewCell *cell, SGRLibraryCategory category) {
    if (!cell || [NSStringFromClass(cell.class) containsString:kClearChipMarker]) return NO;
    if (objc_getAssociatedObject(cell, &kSinglesTitleKey)) return NO;
    NSString *cid = chipID(cell);
    NSString *title = shownText(cell) ?: readOut(cell);
    if (SGRLibraryCategoryMatchesChip(category, cid, title)) return YES;
    if (!cid.length && SGRLibraryFilterMatches(categoryLocalizedName(category), title)) return YES;
    return NO;
}

static NSIndexPath *scanChipsForMatch(UICollectionView *chips,
                                      UIView *filters,
                                      BOOL (^match)(UICollectionViewCell *cell)) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if (match(cell)) return [chips indexPathForCell:cell];
    }
    if (!filters || (filters.alpha >= 0.01 && !filters.hidden)) return nil;
    if (chips.bounds.size.width < 1.0) return nil;
    static BOOL scanning;
    if (scanning) return nil;
    CGFloat minX = -chips.adjustedContentInset.left;
    CGFloat maxX = MAX(minX, chips.contentSize.width + chips.adjustedContentInset.right - chips.bounds.size.width);
    CGPoint originalOffset = chips.contentOffset;
    if (maxX - minX <= 0.5 && fabs(originalOffset.x - minX) <= 0.5) return nil;

    scanning = YES;
    NSIndexPath *found = nil;
    CGFloat step = MAX(40.0, chips.bounds.size.width * 0.5);
    CGFloat x = minX;
    while (!found) {
        chips.contentOffset = CGPointMake(x, originalOffset.y);
        [chips layoutIfNeeded];
        for (UICollectionViewCell *cell in chips.visibleCells) {
            if (match(cell)) {
                found = [chips indexPathForCell:cell];
                break;
            }
        }
        if (found || x >= maxX - 0.5) break;
        x = MIN(maxX, x + step);
    }
    CGFloat restoredX = MIN(MAX(originalOffset.x, minX), maxX);
    chips.contentOffset = CGPointMake(restoredX, originalOffset.y);
    [chips layoutIfNeeded];
    scanning = NO;
    return found;
}

static NSIndexPath *findClearChipPath(UICollectionView *chips,
                                      UIView *filters,
                                      NSString *__autoreleasing *spokenTitle) {
    if (spokenTitle) *spokenTitle = nil;
    if (!chips) return nil;
    UICollectionViewCell *visible = clearChipIn(chips);
    if (visible) {
        if (spokenTitle) *spokenTitle = readOut(visible);
        return [chips indexPathForCell:visible];
    }
    __block NSString *spoken = nil;
    NSIndexPath *path = scanChipsForMatch(chips, filters, ^BOOL(UICollectionViewCell *cell) {
        if (![NSStringFromClass(cell.class) containsString:kClearChipMarker] || !shown(cell, chips)) return NO;
        spoken = readOut(cell);
        return YES;
    });
    if (spokenTitle) *spokenTitle = spoken;
    return path;
}

static BOOL readActiveCategoryCell(UICollectionViewCell *cell, NSInteger *outCategory, NSString *__autoreleasing *outTitle) {
    if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) return NO;
    if (objc_getAssociatedObject(cell, &kSinglesTitleKey)) return NO;
    if (!selectedChip(cell)) return NO;
    if (outTitle) *outTitle = SGRLibraryNormalizedFilterTitle(shownText(cell) ?: readOut(cell));
    NSInteger matched = NSNotFound;
    for (NSInteger i = 0; i < SGRLibraryCategoryCount; i++) {
        if (cellMatchesCategory(cell, (SGRLibraryCategory)i)) {
            matched = i;
            break;
        }
    }
    if (outCategory) *outCategory = matched;
    return YES;
}

NSInteger SGRLibraryActiveCategory(UIView *page, NSString *__autoreleasing *activeTitle) {
    if (activeTitle) *activeTitle = nil;
    UIView *filters = filtersOf(page);
    UICollectionView *chips = chipsIn(filters);
    if (!chips) return NSNotFound;
    NSInteger matched = NSNotFound;
    NSString *title = nil;
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if (readActiveCategoryCell(cell, &matched, &title)) {
            if (activeTitle) *activeTitle = title;
            return matched;
        }
    }
    // When the hidden chip row is scrolled right, leading selected chips can be offscreen to the left.
    if (filters && (filters.alpha < 0.01 || filters.hidden) &&
        chips.contentOffset.x > -chips.adjustedContentInset.left + 0.5) {
        __block NSInteger scannedCategory = NSNotFound;
        __block NSString *scannedTitle = nil;
        scanChipsForMatch(chips, filters, ^BOOL(UICollectionViewCell *cell) {
            return readActiveCategoryCell(cell, &scannedCategory, &scannedTitle);
        });
        if (activeTitle) *activeTitle = scannedTitle;
        return scannedCategory;
    }
    return NSNotFound;
}

static NSIndexPath *findCategoryChipPath(UICollectionView *chips, UIView *filters, SGRLibraryCategory category) {
    return scanChipsForMatch(chips, filters, ^BOOL(UICollectionViewCell *cell) {
        return cellMatchesCategory(cell, category);
    });
}

static NSIndexPath *findDownloadedAlbumsPath(UICollectionView *chips, UIView *filters) {
    return scanChipsForMatch(chips, filters, ^BOOL(UICollectionViewCell *cell) {
        return [chipID(cell) isEqualToString:kDownloadedAlbumsID];
    });
}

void SGRLibrarySinglesState(UIView *page, BOOL *available, BOOL *active) {
    if (available) *available = NO;
    if (active) *active = NO;
    if (!SGRLibrarySinglesOn() || !page) return;
    UIView *filters = filtersOf(page);
    UICollectionView *chips = chipsIn(filters);
    if (!chips) return;
    SGRLibrarySinglesChip *singles = objc_getAssociatedObject(chips, &kSinglesKey);
    BOOL isOn = singles && singles.phase != SGRSinglesOff && singles.account == SGAccountScope.current;
    BOOL hasAlbums = isOn || (findDownloadedAlbumsPath(chips, filters) != nil);
    if (available) *available = hasAlbums;
    if (active) *active = isOn;
}

BOOL SGRLibraryToggleSingles(UIView *page) {
    if (!SGRLibrarySinglesOn() || !page) return NO;
    UIView *filters = filtersOf(page);
    UICollectionView *chips = chipsIn(filters);
    id<UICollectionViewDelegate> delegate = chips.delegate;
    if (!chips || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return NO;

    SGRLibrarySinglesChip *singles = objc_getAssociatedObject(chips, &kSinglesKey);
    BOOL isOn = singles && singles.phase != SGRSinglesOff && singles.account == SGAccountScope.current;
    NSIndexPath *albumsPath = findDownloadedAlbumsPath(chips, filters);
    if (isOn) {
        [singles enter:SGRSinglesOff];
        if (albumsPath) [delegate collectionView:chips didSelectItemAtIndexPath:albumsPath];
        else if (findClearChipPath(chips, filters, NULL)) clearFilter(page);
        SGRLibrarySyncCategoryCard(page);
        return YES;
    }
    if (!albumsPath) return NO;
    if (!singles) {
        singles = [[SGRLibrarySinglesChip alloc] initWithFrame:CGRectZero];
        singles.chips = chips;
        objc_setAssociatedObject(chips, &kSinglesKey, singles, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    singles.albums = albumsPath;
    [singles sgr_tapped];
    SGRLibrarySyncCategoryCard(page);
    return YES;
}

BOOL SGRLibraryActivateCategory(UIView *page, SGRLibraryCategory category) {
    if (!page) return NO;
    if (category == SGRLibraryCategorySongs) {
        NSString *uri = SGRLibraryCategoryTargetURI(category);
        return uri.length ? SGOpenSpotifyURI([NSURL URLWithString:uri]) : NO;
    }
    if (SGRLibraryActiveCategory(page, NULL) == (NSInteger)category) {
        SGRLibraryClearFilter(page);
        return YES;
    }
    UIView *filters = filtersOf(page);
    UICollectionView *chips = chipsIn(filters);
    id<UICollectionViewDelegate> delegate = chips.delegate;
    if (!chips || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return NO;

    NSIndexPath *path = findCategoryChipPath(chips, filters, category);
    if (path) {
        objc_setAssociatedObject(page, &kPendingCategoryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(page, &kPendingCategoryTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [delegate collectionView:chips didSelectItemAtIndexPath:path];
        SGRLibrarySyncCategoryCard(page);
        return YES;
    }
    if (findClearChipPath(chips, filters, NULL)) {
        objc_setAssociatedObject(page, &kPendingCategoryKey, @(category), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(page, &kPendingCategoryTimeKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        clearFilter(page);
        return YES;
    }
    return NO;
}

void SGRLibrarySyncCategoryCard(UIView *page) {
    if (!page) return;
    UIScrollView *list = SGRLibraryListIn(page);
    SGRLibraryCategoryHeaderView *header = SGRLibraryCategoryHeaderIn(list, page, NO);
    if (!header) return;
    NSString *title = nil;
    NSInteger active = SGRLibraryActiveCategory(page, &title);
    BOOL singlesAvail = NO, singlesOn = NO;
    SGRLibrarySinglesState(page, &singlesAvail, &singlesOn);
    [header syncActiveCategory:active filterTitle:title singlesAvailable:singlesAvail singlesActive:singlesOn];
}

static UIView *headerControlNamed(UIView *header, NSString *identifier) {
    if (!header) return nil;
    return SGFirstView(header, ^BOOL(UIView *view) {
        return identifier ? [view.accessibilityIdentifier isEqualToString:identifier] : SGRIsAvatar(view);
    });
}

static BOOL nativeHeaderControlAvailable(UIView *control) {
    return control && !control.hidden && !CGRectIsEmpty(control.bounds);
}

static void handleToolbarDownloadsTap(UIView *header) {
    UIView *page = SGRLibraryPageAbove(header);
    UIView *downloadCenter = headerControlNamed(header, @"YourLibraryHeader.downloadCenter");
    if (nativeHeaderControlAvailable(downloadCenter)) {
        SGRActivate(downloadCenter);
        return;
    }
    if (page) SGRLibraryActivateCategory(page, SGRLibraryCategoryDownloads);
}

NSArray<UIMenuElement *> *SGRLibraryMoreMenuElements(UIView *page) {
    if (!page) return @[];
    [page setNeedsLayout];
    [page layoutIfNeeded];

    NSMutableArray<UIMenuElement *> *elements = [NSMutableArray array];
    __weak UIView *weakPage = page;
    UIView *sort = nil, *toggle = nil;
    liveControls(page, &sort, &toggle);
    noteSeen(page, sort, toggle);

    if (sort || seen(page, &kSortSeenKey)) {
        UIAction *action = [UIAction actionWithTitle:SGL(@"settings.library.menu.sort", @"Sort")
                                               image:symbol(@"arrow.up.arrow.down")
                                          identifier:nil
                                             handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kSortID);
        }];
        NSString *order = sort ? sortName(sort) : nil;
        if (order.length) action.subtitle = order;
        [elements addObject:section(@[action])];
    }

    if (toggle || seen(page, &kViewSeenKey)) {
        void (^flip)(UIAction *) = ^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kViewID);
        };
        SGRLibraryView view = currentView(page, sort);
        if (view == SGRLibraryViewUnknown) {
            NSString *toggleName = toggle.accessibilityLabel;
            NSString *title = toggleName.length ? toggleName : SGL(@"settings.library.menu.change_view", @"Change view");
            [elements addObject:section(@[[UIAction actionWithTitle:title image:symbol(@"square.grid.2x2") identifier:nil handler:flip]])];
        } else {
            BOOL currentlyGrid = view == SGRLibraryViewGrid;
            SGRLibraryLayout active = SGRLibraryEffectiveLayout(SGRLibraryLayoutStored(), currentlyGrid);
            NSMutableArray<UIAction *> *views = [NSMutableArray arrayWithCapacity:4];
            for (SGRLibraryLayout option = SGRLibraryLayoutList; option <= SGRLibraryLayoutSmallGrid; option++) {
                BOOL current = option == active;
                BOOL needsToggle = SGRLibraryLayoutIsGrid(option) != currentlyGrid;
                UIAction *action = [UIAction actionWithTitle:layoutTitle(option)
                                                       image:symbol(layoutSymbol(option))
                                                  identifier:nil
                                                     handler:^(UIAction *a) {
                    if (current) return;
                    UIView *owner = weakPage;
                    if (owner) objc_setAssociatedObject(owner, &kLayoutSyncedKey, needsToggle ? nil : @(currentlyGrid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    SGSetInt(SGRKeyLibraryLayout, option);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
                    if (owner && needsToggle) fireRow(owner, kViewID);
                }];
                action.state = current ? UIMenuElementStateOn : UIMenuElementStateOff;
                [views addObject:action];
            }
            [elements addObject:section(views)];
        }
    }

    UIView *header = SGRLibraryRootHeaderIn(page);
    NSMutableArray<UIAction *> *quickActions = [NSMutableArray array];
    UIView *searchControl = headerControlNamed(header, @"YourLibraryHeader.search");
    if (nativeHeaderControlAvailable(searchControl)) {
        [quickActions addObject:[UIAction actionWithTitle:SGL(@"library.toolbar.menu.search", @"Search")
                                                    image:symbol(@"magnifyingglass")
                                               identifier:nil
                                                  handler:^(UIAction *a) {
            UIView *owner = weakPage;
            UIView *live = headerControlNamed(SGRLibraryRootHeaderIn(owner), @"YourLibraryHeader.search");
            if (live) SGRActivate(live);
        }]];
    }
    UIView *recentsControl = headerControlNamed(header, @"YourLibraryHeader.recents");
    if (nativeHeaderControlAvailable(recentsControl)) {
        [quickActions addObject:[UIAction actionWithTitle:SGL(@"library.toolbar.menu.recents", @"Recents")
                                                    image:symbol(@"clock")
                                               identifier:nil
                                                  handler:^(UIAction *a) {
            UIView *owner = weakPage;
            UIView *live = headerControlNamed(SGRLibraryRootHeaderIn(owner), @"YourLibraryHeader.recents");
            if (live) SGRActivate(live);
        }]];
    }
    UIView *drawerControl = headerControlNamed(header, @"Components.UI.SideDrawerButton") ?: headerControlNamed(header, nil);
    if (nativeHeaderControlAvailable(drawerControl)) {
        [quickActions addObject:[UIAction actionWithTitle:SGL(@"library.toolbar.menu.profile", @"Profile")
                                                    image:symbol(@"person.crop.circle")
                                               identifier:nil
                                                  handler:^(UIAction *a) {
            UIView *owner = weakPage;
            UIView *liveHeader = SGRLibraryRootHeaderIn(owner);
            UIView *live = headerControlNamed(liveHeader, @"Components.UI.SideDrawerButton") ?: headerControlNamed(liveHeader, nil);
            if (live) SGRActivate(live);
        }]];
    }
    if (quickActions.count) [elements addObject:section(quickActions)];

    if (SGRLibrarySinglesOn()) {
        BOOL singlesAvail = NO, singlesOn = NO;
        SGRLibrarySinglesState(page, &singlesAvail, &singlesOn);
        if (singlesAvail) {
            UIAction *singlesAction = [UIAction actionWithTitle:singlesTitle()
                                                          image:symbol(@"music.note")
                                                     identifier:nil
                                                        handler:^(UIAction *a) {
                UIView *owner = weakPage;
                if (owner) SGRLibraryToggleSingles(owner);
            }];
            singlesAction.state = singlesOn ? UIMenuElementStateOn : UIMenuElementStateOff;
            [elements addObject:section(@[singlesAction])];
        }
    }

    UIView *filters = filtersOf(page);
    NSString *spoken = nil;
    if (findClearChipPath(chipsIn(filters), filters, &spoken)) {
        NSString *title = spoken.length ? spoken : SGL(@"settings.library.menu.clear_filter", @"Clear filter");
        UIAction *clear = [UIAction actionWithTitle:title image:symbol(@"xmark") identifier:nil handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) SGRLibraryClearFilter(owner);
        }];
        [elements addObject:section(@[clear])];
    }
    return elements;
}

static void styleToolbarButton(UIButton *button, UIView *header) {
    if (!button) return;
    SGRThemePalette *palette = SGRThemeEnabled() && header.window ? SGRThemeForPage(@"library") : nil;
    button.tintColor = palette ? palette.primary : SGRPrimary();
    button.overrideUserInterfaceStyle = palette ? palette.style : UIUserInterfaceStyleDark;
}

void SGRLibraryRefreshToolbarButtons(UIView *header) {
    if (!header) return;
    styleToolbarButton(objc_getAssociatedObject(header, &kToolbarDownloadsKey), header);
    styleToolbarButton(objc_getAssociatedObject(header, &kToolbarMoreKey), header);
    styleToolbarButton(objc_getAssociatedObject(header, &kButtonKey), header);
}

UIButton *SGRLibraryToolbarDownloadsButton(UIView *header) {
    UIButton *button = objc_getAssociatedObject(header, &kToolbarDownloadsKey);
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.accessibilityIdentifier = @"SGR.Library.Toolbar.Downloads";
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
        UIImage *image = [UIImage systemImageNamed:@"arrow.down.circle" withConfiguration:cfg];
        [button setImage:image forState:UIControlStateNormal];
        button.accessibilityLabel = SGL(@"library.toolbar.downloads.a11y", @"Downloads");
        button.accessibilityHint = SGL(@"library.toolbar.downloads.hint", @"Open downloads or filter downloaded items");
        button.showsLargeContentViewer = YES;
        button.largeContentTitle = button.accessibilityLabel;
        button.largeContentImage = image;
        [button addInteraction:[UILargeContentViewerInteraction new]];
        __weak UIView *weakHeader = header;
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
            UIView *owner = weakHeader;
            if (owner) handleToolbarDownloadsTap(owner);
        }] forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(header, &kToolbarDownloadsKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    styleToolbarButton(button, header);
    return button;
}

UIButton *SGRLibraryToolbarMoreButton(UIView *header) {
    UIButton *button = objc_getAssociatedObject(header, &kToolbarMoreKey);
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.accessibilityIdentifier = @"SGR.Library.Toolbar.More";
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
        UIImage *image = [UIImage systemImageNamed:@"ellipsis" withConfiguration:cfg];
        [button setImage:image forState:UIControlStateNormal];
        button.accessibilityLabel = SGL(@"library.toolbar.more.a11y", @"More");
        button.accessibilityHint = SGL(@"library.toolbar.more.hint", @"Sort, change layout, search, or open profile");
        button.showsLargeContentViewer = YES;
        button.largeContentTitle = button.accessibilityLabel;
        button.largeContentImage = image;
        [button addInteraction:[UILargeContentViewerInteraction new]];
        __weak UIView *weakHeader = header;
        button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            UIView *page = SGRLibraryPageAbove(weakHeader);
            completion(page ? SGRLibraryMoreMenuElements(page) : @[]);
        }]]];
        button.showsMenuAsPrimaryAction = YES;
        objc_setAssociatedObject(header, &kToolbarMoreKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    styleToolbarButton(button, header);
    return button;
}
