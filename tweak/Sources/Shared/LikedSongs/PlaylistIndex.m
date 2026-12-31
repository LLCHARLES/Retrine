#import "PlaylistIndex.h"
#import "Core/SGCore.h"

@interface SGLikedTracks : NSObject
+ (SGLikedRows *)indexedRowsIn:(UICollectionView *)list;
+ (NSURL *)itemURL:(NSIndexPath *)path inList:(UICollectionView *)list;
+ (SGTrackMetadata *)searchMetadataIn:(id)page source:(id)source;
@end

@implementation SGTitleSections {
    NSMutableArray<NSMutableArray<NSIndexPath *> *> *_paths;
    BOOL _sorted;
    NSInteger _previous;
    NSUInteger _cursor;
}
- (instancetype)initWithRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata {
    if (!(self = [super init])) return nil;
    UILocalizedIndexedCollation *collation = UILocalizedIndexedCollation.currentCollation;
    _titles = collation.sectionTitles;
    _paths = [NSMutableArray array];
    for (NSUInteger i = 0; i < _titles.count; i++) [_paths addObject:[NSMutableArray array]];
    NSInteger other = [_titles indexOfObject:@"#"];
    NSInteger last = NSNotFound, direction = 0;
    NSString *previousTitle = nil;
    _previous = NSNotFound;
    _sorted = YES;
    for (NSIndexPath *path in [rows.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *title = [metadata[rows[path]].firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length) continue;
        NSInteger bucket = [collation sectionForObject:title collationStringSelector:@selector(description)];
        if (other != NSNotFound && [title rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet options:NSAnchoredSearch].location == NSNotFound)
            bucket = other;
        if (last != NSNotFound && _sorted) {
            // Spotify can put the symbol group at either end; its own titles still have an order.
            NSInteger step = bucket == last ? [title localizedStandardCompare:previousTitle] :
                (bucket == other || last == other) ? 0 : bucket > last ? 1 : -1;
            if ((direction && step && direction != step) || (bucket != last && _paths[bucket].count)) _sorted = NO;
            if (step) direction = step;
        }
        last = bucket;
        previousTitle = title;
        [_paths[bucket] addObject:path];
    }
    return self;
}
- (NSIndexPath *)target:(NSInteger)section {
    NSArray *paths = _paths[section];
    if (!paths.count) return nil;
    _cursor = !_sorted && section == _previous ? (_cursor + 1) % paths.count : 0;
    _previous = section;
    return paths[_cursor];
}
@end

@protocol SGIndexHeader <NSObject>
@property (nonatomic, readonly) CGFloat minimumHeight;
@end

static CGFloat collapsedTop(UICollectionView *list, UIViewController *page) {
    static char headerKey;
    id<SGIndexHeader> header = (id)SGFindIdentifier(page.view, @"PL.Header", &headerKey).nextResponder;
    CGFloat top = [header respondsToSelector:@selector(minimumHeight)] ? header.minimumHeight : 0;
    if (top <= 0) {
        UINavigationBar *bar = page.navigationController.navigationBar;
        top = page.view.safeAreaInsets.top - CGRectGetMinY([list convertRect:list.bounds toView:page.view]);
        if (bar.window && !bar.hidden) top = MAX(top, CGRectGetMaxY([bar convertRect:bar.bounds toView:list]) - list.contentOffset.y);
    }
    return MAX(0, top);
}

static void jump(UICollectionView *list, UIViewController *page, NSIndexPath *path) {
    [list layoutIfNeeded];
    UICollectionViewLayoutAttributes *item = [list layoutAttributesForItemAtIndexPath:path];
    if (!item) return;
    // adjustedContentInset includes the expanded artwork. Only the minimum header stays over a distant row.
    CGFloat top = collapsedTop(list, page);
    CGFloat end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height;
    CGFloat y = MAX(-list.adjustedContentInset.top, MIN(end, CGRectGetMinY(item.frame) - top));
    [list setContentOffset:CGPointMake(list.contentOffset.x, y) animated:NO];
    [list layoutIfNeeded];
    // Self-sizing cells and the pinned native toolbar acquire their final frames at the new offset.
    for (UIView *view in list.superview.subviews) {
        if (SGClassNamed(view.class, @"DefaultToolbarElement") && !view.hidden && view.alpha > 0.01)
            top = MAX(top, CGRectGetMaxY([view convertRect:view.bounds toView:list]) - list.contentOffset.y);
    }
    item = [list layoutAttributesForItemAtIndexPath:path];
    if (!item) return;
    end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height;
    CGFloat settled = MAX(-list.adjustedContentInset.top, MIN(end, CGRectGetMinY(item.frame) - top));
    if (settled != list.contentOffset.y) [list setContentOffset:CGPointMake(list.contentOffset.x, settled) animated:NO];
}

@interface SGPlaylistIndex () <UIGestureRecognizerDelegate>
@end

@implementation SGPlaylistIndex {
    __weak UIViewController *_page;
    __weak UICollectionView *_list;
    SGTitleSections *_sections;
    SGLikedRows *_rows;
    NSIndexPath *_last;
    NSMutableDictionary *_metadata;
    dispatch_block_t _cancel;
    UISelectionFeedbackGenerator *_feedback;
    NSInteger _section;
    UITapGestureRecognizer *_tap;
    UIPanGestureRecognizer *_drag;
    BOOL _covered, _pending, _below, _visibilityPending;
}

- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _page = page;
    _list = list;
    _section = NSNotFound;
    self.hidden = YES;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    self.accessibilityLabel = SGL(@"liked.index", @"Song title index");
    self.accessibilityIdentifier = @"Retrine.Playlist.Index";
    self.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.35];
    self.layer.cornerRadius = 7;
    _feedback = [UISelectionFeedbackGenerator new];
    _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(choose:)];
    _drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(choose:)];
    _tap.delegate = _drag.delegate = self;
    [page.view addGestureRecognizer:_tap];
    [page.view addGestureRecognizer:_drag];
    [page.view addSubview:self];
    self.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = page.view.safeAreaLayoutGuide;
    CGFloat bottom = MAX(0, list.adjustedContentInset.bottom - page.view.safeAreaInsets.bottom);
    CGFloat top = MAX(0, collapsedTop(list, page) - page.view.safeAreaInsets.top);
    NSLayoutConstraint *height = [self.heightAnchor constraintEqualToConstant:16 * UILocalizedIndexedCollation.currentCollation.sectionTitles.count];
    height.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        height, [self.widthAnchor constraintEqualToConstant:15],
        [self.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor constant:(top - bottom) / 2],
        [self.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:top],
        [self.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-bottom]
    ]];
    self.contentMode = UIViewContentModeRedraw;
    [self changed];
    return self;
}
- (void)detach {
    if (_cancel) _cancel();
    _cancel = nil;
    [_tap.view removeGestureRecognizer:_tap];
    [_drag.view removeGestureRecognizer:_drag];
    [self removeFromSuperview];
}
- (void)setCovered:(BOOL)covered {
    _covered = covered;
    self.hidden = covered || !_sections || _below || _list.editing;
}
- (void)willDisplay:(NSIndexPath *)path {
    if (_pending) return;
    NSString *uri = SGLikedValidTrack([SGLikedTracks itemURL:path inList:_list].absoluteString);
    if ((uri || _rows[path]) && ![uri isEqual:_rows[path]]) [self changed];
    else if (_below || (_last && [path compare:_last] == NSOrderedDescending)) [self visibleRowsChanged];
}
- (void)visibleRowsChanged {
    if (_visibilityPending || !_last) return;
    _visibilityPending = YES;
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak updateVisibility]; });
}
- (void)updateVisibility {
    _visibilityPending = NO;
    if (!_last || !self.superview) return;
    BOOL below = NO;
    for (NSIndexPath *path in _list.indexPathsForVisibleItems) {
        if (_rows[path]) { below = NO; break; }
        if ([path compare:_last] == NSOrderedDescending) below = YES;
    }
    _below = below;
    [self setCovered:_covered];
}
- (void)changed {
    if (_pending) return;
    _pending = YES;
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak reload]; });
}
- (void)reload {
    _pending = NO;
    if (!self.superview) return;
    NSMutableDictionary *current = [NSMutableDictionary dictionary];
    SGLikedRows *snapshot = [SGLikedTracks indexedRowsIn:_list];
    for (NSIndexPath *path in snapshot) {
        NSString *uri = SGLikedValidTrack(snapshot[path]);
        if (uri) current[path] = uri;
    }
    if ([current isEqual:_rows]) return;
    if (_cancel) _cancel();
    _cancel = nil;
    _rows = current;
    _sections = nil;
    _section = NSNotFound;
    _below = NO;
    _last = nil;
    [self setCovered:_covered];
    if (current.count < UILocalizedIndexedCollation.currentCollation.sectionTitles.count) return;
    _last = [current.allKeys valueForKeyPath:@"@max.self"];
    [self updateVisibility];
    if (!_metadata) _metadata = [NSMutableDictionary dictionary];
    [_metadata addEntriesFromDictionary:[SGLikedTracks searchMetadataIn:_page source:_list.dataSource]];
    NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
    for (NSString *uri in current.allValues) if (![_metadata[uri][0] length]) [missing addObject:uri];
    if (!missing.count) { [self ready]; return; }
    __weak typeof(self) weak = self;
    _cancel = SGLoadTrackMetadata(missing.array, YES, ^(SGTrackMetadata *loaded, SGMetadataBatch status, BOOL finished) {
        SGPlaylistIndex *live = weak;
        if (!live) return;
        [live->_metadata addEntriesFromDictionary:loaded];
        if (finished) {
            live->_cancel = nil;
            [live ready];
        }
    });
}
- (void)ready {
    _sections = [[SGTitleSections alloc] initWithRows:_rows metadata:_metadata];
    self.accessibilityValue = _sections.titles.firstObject;
    [self setNeedsDisplay];
    [self setCovered:_covered];
}
- (void)drawRect:(CGRect)rect {
    NSArray *titles = _sections.titles;
    if (!titles.count) return;
    UIFont *font = [UIFont boldSystemFontOfSize:10];
    NSDictionary *attributes = @{NSFontAttributeName:font, NSForegroundColorAttributeName:UIColor.whiteColor};
    CGFloat step = self.bounds.size.height / titles.count;
    if (step <= 0) return;
    NSUInteger slots = MIN(titles.count, (NSUInteger)floor(self.bounds.size.height / font.lineHeight));
    for (NSUInteger slot = 0; slot < slots; slot++) {
        NSUInteger i = slots > 1 ? lround((double)slot * (titles.count - 1) / (slots - 1)) : 0;
        NSString *title = titles[i];
        CGSize size = [title sizeWithAttributes:attributes];
        CGFloat y = MIN(self.bounds.size.height - size.height, MAX(0, (i + 0.5) * step - size.height / 2));
        [title drawAtPoint:CGPointMake((self.bounds.size.width - size.width) / 2, y)
            withAttributes:attributes];
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (self.hidden || _list.editing || !CGRectContainsPoint(self.bounds, [touch locationInView:self])) return NO;
    for (UIView *v = touch.view; v && v != _list; v = v.superview)
        if ([v isKindOfClass:UIButton.class] || [v.accessibilityIdentifier hasPrefix:@"Components.UI.ContextMenuButton-"]) return NO;
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (gesture != _drag) return YES;
    CGPoint velocity = [_drag velocityInView:self];
    return fabs(velocity.y) > fabs(velocity.x);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture == _drag && other == _list.panGestureRecognizer;
}
- (void)choose:(UIGestureRecognizer *)gesture {
    if (self.hidden || !self.bounds.size.height) return;
    CGFloat y = [gesture locationInView:self].y;
    NSInteger index = floor(_sections.titles.count * y / self.bounds.size.height);
    if (index < 0 || index >= _sections.titles.count) return;
    if (gesture == _tap || (index != _section && (gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateChanged)))
        [self go:index];
}
- (void)go:(NSInteger)index {
    if (_section != index) [_feedback selectionChanged];
    _section = index;
    self.accessibilityValue = _sections.titles[index];
    NSIndexPath *path = [_sections target:index];
    if (!path) return;
    UICollectionView *list = _list;
    if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section] ||
        ![_rows[path] isEqual:SGLikedValidTrack([SGLikedTracks itemURL:path inList:list].absoluteString)]) {
        [self changed];
        return;
    }
    jump(list, _page, path);
}
- (void)accessibilityIncrement { [self go:_section == NSNotFound ? 0 : MIN(_section + 1, (NSInteger)_sections.titles.count - 1)]; }
- (void)accessibilityDecrement { [self go:_section == NSNotFound ? 0 : MAX(0, _section - 1)]; }
@end
