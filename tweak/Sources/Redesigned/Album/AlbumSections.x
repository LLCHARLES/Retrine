// Album redesign: everything under the track list dropped but what the album itself says.
//
// Spotify closes an album page with a run of sections the server sends -- more by the artist, related music
// videos, concerts, merch, you might also like -- and more of them whenever it likes. None of them is the
// album. So the rule is not a list of their names, which would be a list in one language that the next
// section walks past: every one of those cells reports no height, and only two are kept.
//
// Tree (trees/clean/album/04.txt:979-2576). Everything under the tracks comes as an Element_List cell whose
// content is an ElementContentView over Album_PageImpl.FooterStructuredData -- the headings, the carousels,
// the merch cards, the 16pt spacers between them, and the two worth keeping:
//
//     Album.ConsumptionExperience   "22 songs • 1hr 24min", the line the Music app puts under a track list
//     Album.Copyright               the © and ℗ lines, which are the label's and stay
//
// The tracks themselves are the same cell class over RetrievalListStructuredData and are never touched here.
//
// A section comes back when its switch is off (AlbumSettings.m). Which one a cell is in is read the way the
// native look's Album.x reads it: the nearest heading above it, by its English or confirmed Korean title.
// More by and You might also like are the same carousel of cards. Unrecognized headings follow the last switch. With every
// switch on, which is how they come, nothing is read and the rule is the one above.
//
// A dropped cell is 0 tall, but what it holds keeps the height it measured at, hidden and cut off by the
// cell: Spotify's content squeezed to 0 with the cell breaks its own required constraints on every layout
// pass, which is what held the main thread where dropped sections scrolled in on Home (2026-09-17). The two
// kept cells are given the gap the spacers used to draw and their content is pinned under it.
#import "Core/SGCore.h"
#import "Redesigned/ContextMenu/PageURI.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefit.h"
#import "Album.h"
#import "AlbumNotes.h"
#import "AlbumRecommendations.h"

// Over the album's own line, and between it and the copyright: the spacers they sat between are gone.
static const CGFloat kLead = 16;

static char kSettledKey, kFooterMutationsKey, kCopyrightBaseKey;
static NSHashTable<UICollectionView *> *sg_footerLists;

static inline const void *footerOrigKey(void) { return sel_registerName("sgr_albumFooterOrigText"); }
static inline const void *footerAppliedKey(void) { return sel_registerName("sgr_albumFooterAppliedText"); }

static NSUInteger footerFilterMask(void) {
    return (SGHidden(SGRKeyAlbumHideDate) ? 1u : 0u) |
           (SGHidden(SGRKeyAlbumHideCount) ? 2u : 0u) |
           (SGHidden(SGRKeyAlbumHideLength) ? 4u : 0u) |
           (SGHidden(SGRKeyAlbumHideLabel) ? 8u : 0u);
}

static void recordFooterMutation(UICollectionViewCell *cell, UIView *view) {
    NSMapTable *mutations = objc_getAssociatedObject(cell, &kFooterMutationsKey);
    if (!mutations) {
        mutations = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                         valueOptions:NSPointerFunctionsStrongMemory];
        objc_setAssociatedObject(cell, &kFooterMutationsKey, mutations, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![mutations objectForKey:view]) [mutations setObject:@(view.hidden) forKey:view];
}

static void restoreFooterLabels(UICollectionViewCell *cell) {
    NSMapTable<UIView *, NSNumber *> *mutations = objc_getAssociatedObject(cell, &kFooterMutationsKey);
    if (!mutations) return;
    objc_setAssociatedObject(cell, &kFooterMutationsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *v in mutations.keyEnumerator) {
        v.hidden = [mutations objectForKey:v].boolValue;
        if (![v isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)v;
        NSString *orig = objc_getAssociatedObject(label, footerOrigKey());
        if (!orig) continue;
        NSString *applied = objc_getAssociatedObject(label, footerAppliedKey());
        if (applied && ([label.text isEqualToString:applied] || (!label.text && !applied.length))) {
            label.text = orig;
        }
        objc_setAssociatedObject(label, footerOrigKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label, footerAppliedKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void refreshFooterLists(void) {
    for (UICollectionView *list in sg_footerLists.allObjects) {
        NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
        for (UICollectionViewCell *cell in list.visibleCells) {
            UIView *content = cell.contentView.subviews.firstObject;
            if (!SGRAlbumFooterContent(content)) continue;
            NSIndexPath *path = [list indexPathForCell:cell];
            if (!path) continue;
            restoreFooterLabels(cell);
            if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
            [paths addObject:path];
        }
        if (paths.count) SGRRefitItems(list, paths);
    }
}

static NSIndexPath *refitOpeningCopyright(UICollectionView *list, CGFloat (^shelfHeight)(CGFloat));

void SGRAlbumNotesChanged(UIView *page) {
    SGRAlbumFooterChanged(page, nil);
}

void SGRAlbumFooterChanged(UIView *page, CGFloat (^shelfHeight)(CGFloat)) {
    NSMapTable *offscreen = shelfHeight ? [NSMapTable strongToStrongObjectsMapTable] : nil;
    SGForEachView(page, ^(UIView *view) {
        if ([view isKindOfClass:UICollectionView.class]) {
            NSIndexPath *path = refitOpeningCopyright((UICollectionView *)view, shelfHeight);
            if (path) [offscreen setObject:path forKey:view];
        }
        if (![view isKindOfClass:UICollectionViewCell.class] || !objc_getAssociatedObject(view, &kSettledKey)) return;
        UICollectionViewCell *cell = (UICollectionViewCell *)view;
        if (!SGRFindByIdentifier(cell.contentView, @"Album.Copyright", NULL)) return;
        UIView *parent = cell.superview;
        while (parent && ![parent isKindOfClass:UICollectionView.class]) parent = parent.superview;
        UICollectionView *list = (UICollectionView *)parent;
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) return;
        SGRRestoreCell(cell, &kSettledKey);
        if ([path isEqual:[offscreen objectForKey:list]]) return;
        SGRRefitItems(list, @[path]);
    });
}

static CGFloat footerHeight(UICollectionViewCell *cell, CGFloat width, SGRPageRowSizes *copyrightRows, CGFloat body) {
    CGFloat notes = SGRAlbumNotesFooterHeight(cell, width);
    if (copyrightRows) {
        CGFloat base = body || notes ? body + kLead + notes : 0;
        objc_setAssociatedObject(copyrightRows, &kCopyrightBaseKey, @(base), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return notes + SGRAlbumRecommendationsHeight(cell, width);
}

// The two the album says about itself, restyled as it is kept: Spotify draws both in white, and under a
// track list they are a footnote, not a line to read. Respects the granular footer hide toggles.
static BOOL isKept(UIView *content, UICollectionViewCell *cell, CGFloat width) {
    UIView *consumption = SGRFindByIdentifier(content, @"Album.ConsumptionExperience", NULL);
    UIView *copyright = consumption ? nil : SGRFindByIdentifier(content, @"Album.Copyright", NULL);
    UIView *kept = consumption ?: copyright;
    if (!kept) return NO;
    if (copyright) {
        BOOL hideLabel = SGHidden(SGRKeyAlbumHideLabel);
        if (hideLabel) {
            if (!cell || footerHeight(cell, width, nil, 0) <= 0) {
                restoreFooterLabels(cell);
                return NO;
            }
            recordFooterMutation(cell, copyright);
            copyright.hidden = YES;
            return YES;
        }
        restoreFooterLabels(cell);
        SGForEachView(copyright, ^(UIView *v) {
            if (![v isKindOfClass:UILabel.class]) return;
            UILabel *label = (UILabel *)v;
            if (![label.textColor isEqual:SGRPageSecondary()]) label.textColor = SGRPageSecondary();
        });
        return YES;
    }
    BOOL hideDate = SGHidden(SGRKeyAlbumHideDate);
    BOOL hideCount = SGHidden(SGRKeyAlbumHideCount);
    BOOL hideLength = SGHidden(SGRKeyAlbumHideLength);
    BOOL filter = hideDate || hideCount || hideLength;
    if (!filter) restoreFooterLabels(cell);
    __block BOOL anyVisible = NO;
    __block BOOL sawLabel = NO;
    SGForEachView(consumption, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)v;
        NSString *original = SGRAlbumUnfilteredLabelText(label);
        if (!original.length) return;
        sawLabel = YES;
        if (![label.textColor isEqual:SGRPageSecondary()]) label.textColor = SGRPageSecondary();
        if (!filter) {
            anyVisible = YES;
            return;
        }
        NSString *filtered = SGRAlbumFilterFooterText(original, hideDate, hideCount, hideLength);
        recordFooterMutation(cell, label);
        objc_setAssociatedObject(label, footerOrigKey(), original, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSString *shownText = filtered ?: @"";
        objc_setAssociatedObject(label, footerAppliedKey(), shownText, OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (![label.text isEqualToString:shownText]) label.text = shownText;
        label.hidden = !filtered.length;
        if (filtered.length) anyVisible = YES;
    });
    return !sawLabel || anyVisible;
}

// The height a settled cell answers at: what it measured plus the gap over it, or nothing at all when dropped.
static CGFloat settledHeight(CGFloat natural, CGFloat lead) {
    return lead > 0 ? natural + lead : 0;
}

// The content laid at `lead` down the cell, at the height it measured at, and the cell sized for both.
// Kept on the cell with the width and the text size it was measured at, so its own passes, which size the
// content to the cell again, do not undo it, and a second ask at that width answers without measuring it.
static void settle(UICollectionViewCell *cell, CGFloat natural, CGFloat lead, CGFloat width, NSString *textSize, NSUInteger mask) {
    UIView *content = cell.contentView;
    objc_setAssociatedObject(cell, &kSettledKey, @[@(natural), @(lead), @(width), textSize ?: @"", @(mask)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRHoldContent(cell, CGRectMake(0, lead, cell.bounds.size.width, natural));
    BOOL dropped = lead == 0;
    if (content.hidden != dropped) content.hidden = dropped;
    if (!cell.clipsToBounds) cell.clipsToBounds = YES;
    cell.accessibilityElementsHidden = dropped;
    SGRAlbumNotesLayoutFooter(cell);
    SGRAlbumRecommendationsLayout(cell);
}

#pragma mark - the switches

static const struct { __unsafe_unretained NSString *title, *key; BOOL prefix; __unsafe_unretained NSString *korean; } kSections[] = {
    {@"More by ", SGRKeyAlbumHideMoreBy, YES, @"의 곡 더 보기"},
    {@"Related Music Videos", SGRKeyAlbumHideVideos, NO},
    {@"Concerts", SGRKeyAlbumHideConcerts, NO, @"콘서트"},
    {@"Merch", SGRKeyAlbumHideMerch, NO, @"굿즈"},
    {@"You might also like", SGRKeyAlbumHideYouMightLike, NO, @"이건 어떠세요"},
};
static const NSInteger kOther = sizeof(kSections) / sizeof(kSections[0]);

// What a cell is to the sections, kept per list by index path: a heading's section is its index in kSections
// or kOther.
static const NSInteger kNoHeading = -1, kBoundary = -2;

// Bit i set when section i is switched back on, bit kOther for the rest; read once, as switches are.
static NSUInteger shownSections(void) {
    static NSUInteger shown = NSUIntegerMax;
    if (shown != NSUIntegerMax) return shown;
    shown = 0;
    for (NSInteger i = 0; i < kOther; i++) {
        if (!SGEnabled(kSections[i].key)) shown |= 1u << i;
    }
    if (!SGEnabled(SGRKeyAlbumHideOther)) shown |= 1u << kOther;
    return shown;
}

static NSInteger sectionTitled(NSString *title) {
    for (NSInteger i = 0; i < kOther; i++) {
        NSString *wanted = kSections[i].title;
        BOOL match = kSections[i].prefix
            ? [title.lowercaseString hasPrefix:wanted.lowercaseString]
            : [title caseInsensitiveCompare:wanted] == NSOrderedSame;
        if (match) return i;
        NSString *korean = kSections[i].korean;
        if (korean && (kSections[i].prefix ? [title hasSuffix:korean] : [title isEqual:korean])) return i;
    }
    return kOther;
}

// The section a heading opens, by any of its labels, or kNoHeading. Concerts may come under Spotify's events
// heading (Components.UI.EventsSectionHeadingHome), so any SectionHeadingHome counts.
static NSInteger headingIn(UIView *content) {
    __block BOOL heading = NO;
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    SGForEachView(content, ^(UIView *v) {
        if ([v.accessibilityIdentifier containsString:@"SectionHeadingHome"] ||
            SGClassNamed(v.class, @"SectionHeadingHome")) heading = YES;
        NSString *title = [v isKindOfClass:UILabel.class] ? ((UILabel *)v).text : v.accessibilityLabel;
        if (title.length) [titles addObject:title];
    });
    if (!heading) return kNoHeading;
    for (NSString *title in titles) {
        NSInteger section = sectionTitled(title);
        if (section != kOther) return section;
    }
    return kOther;
}

static char kFooterCellsKey, kFooterRefitKey, kOpeningRowsKey, kSizingPathKey, kCopyrightPathKey;

static BOOL atOpening(UIScrollView *scroll) {
    return !scroll.tracking && !scroll.dragging && !scroll.decelerating && scroll.contentOffset.y == 0;
}

@interface SGRAlbumOpeningRows : NSObject
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, weak) UIScrollView *overlay;
@property (nonatomic, weak) SGRPageRowSizes *rows;
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic) CGRect visible;
@property (nonatomic, strong) NSIndexPath *path;
@property (nonatomic, strong) NSIndexPath *refit;
@property (nonatomic, strong) NSNumber *shelfFit;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic) BOOL pausedPrefetch;
@end

// Let UIKit self-size the requested cell without materializing the intervening
// records a second time on every pass. The visible rows retain their real frames.
%hook UICollectionViewCompositionalLayout
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect {
    SGRAlbumOpeningRows *work = objc_getAssociatedObject(self, &kSizingPathKey);
    if (!work || !CGRectEqualToRect(rect, work.visible)) return %orig;
    NSArray *visible = %orig;
    UICollectionViewLayoutAttributes *attr = [(UICollectionViewLayout *)self layoutAttributesForItemAtIndexPath:work.path];
    if (!attr || CGRectIntersectsRect(work.visible, attr.frame)) return visible;
    UICollectionViewLayoutAttributes *copy = [attr copy];
    CGRect box = copy.frame;
    // UIKit only prepares intersecting cells. Expose one transparent pixel for this sizing pass.
    CGFloat pixel = 1 / work.list.traitCollection.displayScale;
    box.origin.y = CGRectGetMaxY(rect) - pixel;
    // Only an unfitted, previously collapsed row needs a seed. Replacing a fitted
    // zero with one pixel would invalidate the same hidden row on every pass.
    if (box.size.height == 0) {
        if (work.rows.sgr_pageRowHeights[work.path]) return visible;
        box.size.height = pixel;
    }
    copy.frame = box;
    copy.alpha = 0;
    return [visible arrayByAddingObject:copy];
}
%end

@implementation SGRAlbumOpeningRows
- (void)stop {
    if (_shelfFit && _refit && _rows == SGRPageMeasurements(_list.collectionViewLayout) && _rows.sgr_pageRowHeights[_refit]) {
        SGRFitHeight(_list.collectionViewLayout, _refit, _shelfFit.doubleValue);
        _shelfFit = nil;
    }
    [_link invalidate];
    _link = nil;
}
- (void)tick:(CADisplayLink *)link {
    UICollectionView *list = _list;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    UIViewController *owner = _owner;
    if (!list.window || !owner ||
        !atOpening(list) || (_overlay && !atOpening(_overlay)) || !rows || rows != _rows ||
        !CGRectEqualToRect(list.bounds, _visible) || ![rows.category isEqual:list.traitCollection.preferredContentSizeCategory]) {
        [self stop];
        return;
    }
    for (UIViewController *page = owner; page; page = page.parentViewController) {
        UIViewController *parent = page.parentViewController;
        if (page.transitionCoordinator || parent.transitionCoordinator) return;
        if (page.isMovingFromParentViewController || page.isBeingDismissed || page.presentedViewController ||
            ([parent isKindOfClass:UINavigationController.class] && ((UINavigationController *)parent).visibleViewController != page)) {
            [self stop];
            return;
        }
    }
    if (layout.collectionViewContentSize.height <= _visible.size.height) { [self stop]; return; }
    // Element_List invalidates measurements from the first changed row onward.
    NSInteger section = _path.section, item = _path ? _path.item + 1 : 0;
    BOOL refitting = _refit != nil;
    _path = _refit;
    _refit = nil;
    _shelfFit = nil;
    if (refitting) SGRRefitItems(list, @[_path]);
    while (!_path && section < list.numberOfSections) {
        NSInteger count = [list numberOfItemsInSection:section];
        while (item < count) {
            NSIndexPath *candidate = [NSIndexPath indexPathForItem:item++ inSection:section];
            if (!rows.sgr_pageRowHeights[candidate]) { _path = candidate; break; }
        }
        if (_path) break;
        section++;
        item = 0;
    }
    if (!_path) {
        // All rows have already been prepared. Re-prefetching them in UIKit's
        // scroll idle phase competes with the next display deadline.
        if (list.prefetchingEnabled) {
            self.pausedPrefetch = YES;
            list.prefetchingEnabled = NO;
        }
        [self stop];
        return;
    }
    UICollectionViewLayoutAttributes *attr = [layout layoutAttributesForItemAtIndexPath:_path];
    if (!attr || CGRectGetMinY(attr.frame) < CGRectGetMaxY(_visible)) { [self stop]; return; }
    CGRect ahead = CGRectMake(0, CGRectGetMinY(attr.frame), _visible.size.width, _visible.size.height);
    NSMutableArray *next = [NSMutableArray array];
    for (UICollectionViewLayoutAttributes *a in [layout layoutAttributesForElementsInRect:ahead])
        if (a.representedElementCategory == UICollectionElementCategoryCell && [a.indexPath compare:_path] != NSOrderedAscending)
            [next addObject:a.indexPath];
    if (next.count) [list.prefetchDataSource collectionView:list prefetchItemsAtIndexPaths:next];
    if (!_link || SGRPageMeasurements(layout) != rows) { [self stop]; return; }
    [UIView performWithoutAnimation:^{
        objc_setAssociatedObject(layout, &kSizingPathKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UICollectionViewLayoutInvalidationContext *context = [[[layout.class invalidationContextClass] alloc] init];
        [layout invalidateLayoutWithContext:context];
        [list layoutIfNeeded];
        objc_setAssociatedObject(layout, &kSizingPathKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [layout invalidateLayoutWithContext:[[[layout.class invalidationContextClass] alloc] init]];
        [list layoutIfNeeded];
    }];
    if (!rows.sgr_pageRowHeights[_path]) [self stop];
    if (refitting) _path = nil;
}
@end

void SGRAlbumFitOpeningRows(UICollectionView *list) {
    if (shownSections() || objc_getAssociatedObject(list.collectionViewLayout, &kSizingPathKey)) return;
    SGRPageRowSizes *rows = SGRPageMeasurements(list.collectionViewLayout);
    SGRAlbumOpeningRows *previous = objc_getAssociatedObject(list, &kOpeningRowsKey);
    if (previous && previous.rows == rows && CGSizeEqualToSize(previous.visible.size, list.bounds.size)) return;
    if (previous) SGRAlbumCancelOpeningRows(list);
    if (!rows || !list.window || !atOpening(list) || CGRectIsEmpty(list.bounds)) return;
    UIView *page = SGRAlbumPageOf(list);
    if (![SGRCreativeWorkURI(page) hasPrefix:@"spotify:album:"]) return;
    SGRAlbumOpeningRows *work = [SGRAlbumOpeningRows new];
    work.list = list;
    work.rows = rows;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder)
        if ([r isKindOfClass:UIViewController.class]) { work.owner = (id)r; break; }
    work.visible = list.bounds;
    work.overlay = (id)SGRFindByIdentifier(page, @"PCFFTabLayoutViewController.overlayScrollView", NULL);
    objc_setAssociatedObject(list, &kOpeningRowsKey, work, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    work.link = [CADisplayLink displayLinkWithTarget:work selector:@selector(tick:)];
    [work.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static NSIndexPath *refitOpeningCopyright(UICollectionView *list, CGFloat (^shelfHeight)(CGFloat)) {
    SGRAlbumOpeningRows *work = objc_getAssociatedObject(list, &kOpeningRowsKey);
    UICollectionViewLayout *layout = list.collectionViewLayout;
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    NSIndexPath *path = objc_getAssociatedObject(rows, &kCopyrightPathKey);
    if (shelfHeight && work.shelfFit) {
        work.refit = nil;
        work.shelfFit = nil;
    }
    if (!path || !rows.sgr_pageRowHeights[path] || [list.indexPathsForVisibleItems containsObject:path]) return nil;
    NSNumber *base = objc_getAssociatedObject(rows, &kCopyrightBaseKey);
    if (shelfHeight && (!base || rows.width != list.bounds.size.width)) return nil;
    if (work.rows != rows || !atOpening(list) || (work.overlay && !atOpening(work.overlay))) work = nil;
    else if (!work.link) {
        SGRAlbumCancelOpeningRows(list);
        SGRAlbumFitOpeningRows(list);
        work = objc_getAssociatedObject(list, &kOpeningRowsKey);
    }
    work.refit = path;
    if (shelfHeight) {
        // A fling can interrupt opening before the next sizing tick. Keep the measured
        // footer and add only the shelf, including the leading gap on a collapsed row.
        CGFloat shelf = shelfHeight(rows.width);
        CGFloat fit = base.doubleValue + shelf;
        if (shelf && !base.doubleValue) fit += kLead;
        if (work) work.shelfFit = @(fit);
        else SGRFitHeight(layout, path, fit);
    }
    return path;
}

void SGRAlbumCancelOpeningRows(UICollectionView *list) {
    SGRAlbumOpeningRows *work = objc_getAssociatedObject(list, &kOpeningRowsKey);
    [work stop];
    objc_setAssociatedObject(list, &kOpeningRowsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (work.pausedPrefetch) list.prefetchingEnabled = YES;
}

// The nearest heading at or above `path`, or kNoHeading under the album's own line, before anything above it
// is known, or with no list.
static NSInteger sectionOf(NSDictionary<NSIndexPath *, NSNumber *> *cells, NSIndexPath *path) {
    for (NSInteger item = path.item; item >= 0; item--) {
        NSNumber *cell = cells[[NSIndexPath indexPathForItem:item inSection:path.section]];
        if (!cell || cell.integerValue == kBoundary) return kNoHeading;
        if (cell.integerValue != kNoHeading) return cell.integerValue;
    }
    return kNoHeading;
}

static void refitFooter(UICollectionView *list, NSIndexPath *path) {
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    if (pending) {
        [pending addObject:path];
        return;
    }
    pending = [NSMutableSet setWithObject:path];
    objc_setAssociatedObject(list, &kFooterRefitKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *current = weakList;
        if (objc_getAssociatedObject(current, &kFooterRefitKey) != pending) return;
        objc_setAssociatedObject(current, &kFooterRefitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRRefitItems(current, pending.allObjects);
    });
}

// Measured followers marked kNoHeading depend on this gap, up to the next heading or boundary.
static void refitFollowers(UICollectionView *list, NSDictionary *cells, NSIndexPath *path) {
    for (NSInteger item = path.item + 1; ; item++) {
        NSIndexPath *next = [NSIndexPath indexPathForItem:item inSection:path.section];
        if ([cells[next] integerValue] != kNoHeading) break;
        refitFooter(list, next);
    }
}

static BOOL sectionVisible(NSDictionary *cells, NSIndexPath *path) {
    NSInteger section = sectionOf(cells, path);
    return section != kNoHeading && (shownSections() & (1u << section));
}

static void forgetCopyright(UICollectionView *list, SGRPageRowSizes *rows) {
    if (!objc_getAssociatedObject(rows, &kCopyrightBaseKey)) return;
    objc_setAssociatedObject(rows, &kCopyrightPathKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(rows, &kCopyrightBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRAlbumOpeningRows *work = objc_getAssociatedObject(list, &kOpeningRowsKey);
    work.refit = nil;
    work.shelfFit = nil;
}

static void forgetFooterItems(UICollectionView *list, NSArray<NSIndexPath *> *paths, BOOL shifts) {
    SGRPageRowSizes *rows = SGRPageMeasurements(list.collectionViewLayout);
    NSIndexPath *copyright = objc_getAssociatedObject(rows, &kCopyrightPathKey);
    if (copyright) for (NSIndexPath *first in paths) {
        if (first.section == copyright.section && (shifts ? first.item <= copyright.item : first.item == copyright.item)) {
            forgetCopyright(list, rows);
            break;
        }
    }
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) return;
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    if (!shifts) {
        for (NSIndexPath *path in paths) {
            if (sectionVisible(cells, path)) refitFollowers(list, cells, path);
            [cells removeObjectForKey:path];
            [pending removeObject:path];
        }
        return;
    }
    for (NSIndexPath *path in cells.allKeys) {
        for (NSIndexPath *first in paths) {
            if (path.section != first.section || path.item < first.item) continue;
            [cells removeObjectForKey:path];
            [pending removeObject:path];
            break;
        }
    }
}

static void forgetFooterSections(UICollectionView *list, NSIndexSet *sections, BOOL shifts) {
    SGRPageRowSizes *rows = SGRPageMeasurements(list.collectionViewLayout);
    NSIndexPath *copyright = objc_getAssociatedObject(rows, &kCopyrightPathKey);
    if (copyright && (shifts ? sections.firstIndex <= copyright.section : [sections containsIndex:copyright.section]))
        forgetCopyright(list, rows);
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) return;
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    for (NSIndexPath *path in cells.allKeys) {
        if (shifts ? path.section < sections.firstIndex : ![sections containsIndex:path.section]) continue;
        [cells removeObjectForKey:path];
        [pending removeObject:path];
    }
}

// Records what the cell is and answers whether its section is switched back on.
static BOOL shown(UICollectionViewCell *cell, UIView *content, NSIndexPath *path, BOOL kept) {
    NSUInteger switched = shownSections();
    UICollectionView *list = nil;
    for (UIView *v = cell.superview; v && !list; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) list = (UICollectionView *)v;
    }
    if (!switched || !list || !path) return NO;
    if (SGHidden(SGRKeyAlbumRecommendations) && !kept &&
        [SGRAlbumFooterPlugin isRecommendation:path.section inList:list]) return NO;
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) {
        cells = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kFooterCellsKey, cells, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [objc_getAssociatedObject(list, &kFooterRefitKey) removeObject:path];
    NSInteger kind = kept ? kBoundary : headingIn(content);
    if (kind >= 0 && kind < kOther && [kSections[kind].key isEqual:SGRKeyAlbumHideYouMightLike] &&
        SGHidden(SGRKeyAlbumRecommendations)) kind = kBoundary;
    BOOL previous = sectionVisible(cells, path);
    if (cells[path] && [cells[path] integerValue] == kind) return previous;
    cells[path] = @(kind);
    BOOL visible = sectionVisible(cells, path);
    if (visible != previous) refitFollowers(list, cells, path);
    return visible;
}

static NSMutableSet<NSString *> *sg_loggedMessages;
#define kLogFormat @"redesign album: %@"

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UIView *content = cell.contentView.subviews.firstObject;
    // Cells are reused across kinds, and one settled before can hold a track row now.
    if (!SGRAlbumFooterContent(content) || !SGRAlbumPageOf(cell)) {
        SGRAlbumNotesForgetFooter(cell);
        SGRAlbumRecommendationsForget(cell);
        restoreFooterLabels(cell);
        if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        return %orig;
    }
    SGRPageRowSizes *copyrightRows = nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) {
            [sg_footerLists addObject:(UICollectionView *)v];
            SGRPageRowSizes *rows = SGRPageMeasurements(((UICollectionView *)v).collectionViewLayout);
            if (rows && SGRFindByIdentifier(content, @"Album.Copyright", NULL)) {
                objc_setAssociatedObject(rows, &kCopyrightPathKey, attributes.indexPath, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (SGHidden(SGRKeyAlbumRecommendations)) copyrightRows = rows;
            }
            break;
        }
    }
    // Asked again at the width and text size it was settled at: the content is pinned, so measuring it again
    // answers another height every pass and the list never settles. Answer what was settled instead, unless
    // what the cell is has changed since -- a switch turned back on, or the content swapped under it.
    NSArray *settled = objc_getAssociatedObject(cell, &kSettledKey);
    NSString *textSize = cell.traitCollection.preferredContentSizeCategory ?: @"";
    NSUInteger mask = footerFilterMask();
    if (settled && ABS(attributes.size.width - [settled[2] doubleValue]) <= 0.5 && [(NSString *)settled[3] isEqual:textSize] &&
        settled.count >= 5 && [settled[4] unsignedIntegerValue] == mask) {
        BOOL kept = [settled[1] doubleValue] > 0;
        // shown() records what the cell is for its section and reads what the switches say, as its own %orig
        // path does on every pass, so re-asking it here costs no more than the measure the cache replaces.
        BOOL stillKept = isKept(content, cell, attributes.size.width);
        BOOL visible = shown(cell, content, attributes.indexPath, stillKept);
        BOOL holds = kept == stillKept && !visible;
        CGFloat extra = footerHeight(cell, attributes.size.width, copyrightRows, kept ? [settled[0] doubleValue] : 0);
        if (kept && fabs([settled[1] doubleValue] - (kLead + extra)) > 0.5) holds = NO;
        if (holds) {
            UICollectionViewLayoutAttributes *again = [attributes copy];
            again.size = CGSizeMake(attributes.size.width, settledHeight([settled[0] doubleValue], [settled[1] doubleValue]));
            return again;
        }
        SGRRestoreCell(cell, &kSettledKey);
    }
    BOOL keptNow = isKept(content, cell, attributes.size.width);
    UICollectionViewLayoutAttributes *result = %orig;
    CGFloat natural = MAX(1, result.size.height);
    CGFloat width = attributes.size.width;
    if (keptNow) {
        shown(cell, content, attributes.indexPath, YES);
        BOOL copyrightHidden = SGHidden(SGRKeyAlbumHideLabel) && SGRFindByIdentifier(content, @"Album.Copyright", NULL) != nil;
        CGFloat bodyHeight = copyrightHidden ? 0 : natural;
        CGFloat lead = kLead + footerHeight(cell, width, copyrightRows, bodyHeight);
        settle(cell, bodyHeight, lead, width, textSize, mask);
        result.size = CGSizeMake(result.size.width, bodyHeight + lead);
        SGLogOnce(&sg_loggedMessages, @"the album's own line and its copyright kept under the tracks", kLogFormat);
    } else if (shown(cell, content, attributes.indexPath, NO)) {
        if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        SGLogOnce(&sg_loggedMessages, @"a section under the tracks shown, its switch off", kLogFormat);
    } else {
        if (copyrightRows) objc_setAssociatedObject(copyrightRows, &kCopyrightBaseKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        settle(cell, natural, 0, width, textSize, mask);
        result.size = CGSizeMake(result.size.width, 0);
        SGLogOnce(&sg_loggedMessages, @"the sections under the tracks dropped", kLogFormat);
    }
    return result;
}

// The cell's own passes size the content to the cell again.
- (void)layoutSubviews {
    %orig;
    SGRAlbumNotesObserveCell((UICollectionViewCell *)self);
    NSArray *settled = objc_getAssociatedObject(self, &kSettledKey);
    if (settled) settle((UICollectionViewCell *)self, [settled[0] doubleValue], [settled[1] doubleValue],
                        [settled[2] doubleValue], (NSString *)settled[3],
                        settled.count >= 5 ? [settled[4] unsignedIntegerValue] : footerFilterMask());
}

- (void)prepareForReuse {
    restoreFooterLabels((UICollectionViewCell *)self);
    %orig;
    SGRAlbumNotesForgetFooter((UICollectionViewCell *)self);
    SGRAlbumRecommendationsForget((UICollectionViewCell *)self);
    if (objc_getAssociatedObject(self, &kSettledKey)) SGRRestoreCell((UICollectionViewCell *)self, &kSettledKey);
}
%end

%hook UICollectionView
- (void)layoutSubviews {
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesObserveSnapshot((UICollectionView *)self);
    %orig;
}
- (void)reloadData {
    if (objc_getAssociatedObject(self, &kFooterCellsKey)) {
        objc_setAssociatedObject(self, &kFooterCellsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &kFooterRefitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey)) {
        %orig;
        return;
    }
    SGRAlbumNotesWillReload((UICollectionView *)self);
    %orig;
    SGRAlbumNotesDidChangeSnapshot((UICollectionView *)self);
}
- (void)insertItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)deleteItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)reloadItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, NO);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)moveItemAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    forgetFooterItems((UICollectionView *)self, @[from, to], YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, @[from, to]);
    %orig;
}
- (void)insertSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, YES);
    %orig;
}
- (void)deleteSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, YES);
    %orig;
}
- (void)reloadSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, NO);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, NO);
    %orig;
}
- (void)moveSection:(NSInteger)from toSection:(NSInteger)to {
    BOOL notes = objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey) != nil;
    if (notes || objc_getAssociatedObject(self, &kFooterCellsKey) ||
        objc_getAssociatedObject(SGRPageMeasurements(((UICollectionView *)self).collectionViewLayout), &kCopyrightBaseKey)) {
        NSIndexSet *sections = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(MIN(from, to), MAX(from, to) - MIN(from, to) + 1)];
        forgetFooterSections((UICollectionView *)self, sections, NO);
        if (notes) SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, NO);
    }
    %orig;
}
- (void)performBatchUpdates:(void (^)(void))updates completion:(void (^)(BOOL))completion {
    if (!objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey)) {
        %orig;
        return;
    }
#ifdef SG_ALBUM_NOTES_TEST_PROBE
    extern void SGRAlbumNotesTestDidWrapBatch(void);
    SGRAlbumNotesTestDidWrapBatch();
#endif
    UICollectionView *list = (UICollectionView *)self;
    SGRAlbumNotesWillChangeSnapshot(list);
    %orig(updates, ^(BOOL finished) {
        SGRAlbumNotesDidChangeSnapshot(list);
        if (completion) completion(finished);
    });
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_footerLists = [NSHashTable weakObjectsHashTable];
    __block NSUInteger lastMask = footerFilterMask();
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPrefsChanged();
            NSUInteger mask = footerFilterMask();
            if (mask == lastMask) return;
            lastMask = mask;
            refreshFooterLists();
        });
    }];
    Class collection = UICollectionView.class;
    Class cell = NSClassFromString(@"_TtC12Element_List18CollectionViewCell");
#ifdef SG_ALBUM_NOTES_TEST_PROBE
    // Run these same hooks against deterministic collection/cell boundaries on
    // the host, without Spotify's classes or UIKit's animated data source.
    collection = NSClassFromString(@"NotesCollection");
    cell = NSClassFromString(@"NotesCell");
#endif
    %init(UICollectionView = collection, _TtC12Element_List18CollectionViewCell = cell);
#ifndef SG_ALBUM_NOTES_TEST_PROBE
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell"]);
#endif
}
