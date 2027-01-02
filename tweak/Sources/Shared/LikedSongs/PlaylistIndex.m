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
    SGLikedRows *_rows;
    SGTrackMetadata *_metadata;
    NSArray<NSIndexPath *> *_order;
    NSUInteger _added;
    NSInteger _last, _direction;
    NSString *_previousTitle;
    UILocalizedIndexedCollation *_collation;
}
- (instancetype)initWithRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata {
    if ((self = [self initForRows:rows metadata:metadata])) [self addRows:NSUIntegerMax];
    return self;
}
- (instancetype)initForRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata {
    if (!(self = [super init])) return nil;
    _collation = UILocalizedIndexedCollation.currentCollation;
    _titles = _collation.sectionTitles;
    _paths = [NSMutableArray array];
    for (NSUInteger i = 0; i < _titles.count; i++) [_paths addObject:[NSMutableArray array]];
    _rows = rows;
    _metadata = metadata;
    _order = [rows.allKeys sortedArrayUsingSelector:@selector(compare:)];
    _last = _previous = NSNotFound;
    _sorted = YES;
    return self;
}
- (BOOL)addRows:(NSUInteger)count {
    NSInteger other = [_titles indexOfObject:@"#"];
    NSUInteger end = _added + MIN(count, _order.count - _added);
    for (; _added < end; _added++) {
        NSIndexPath *path = _order[_added];
        NSString *title = [_metadata[_rows[path]].firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length) continue;
        NSInteger bucket = [_collation sectionForObject:title collationStringSelector:@selector(description)];
        if (other != NSNotFound && [title rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet options:NSAnchoredSearch].location == NSNotFound)
            bucket = other;
        if (_last != NSNotFound && _sorted) {
            // Spotify can put the symbol group at either end; its own titles still have an order.
            NSInteger step = bucket == _last ? [title localizedStandardCompare:_previousTitle] :
                (bucket == other || _last == other) ? 0 : bucket > _last ? 1 : -1;
            if ((_direction && step && _direction != step) || (bucket != _last && _paths[bucket].count)) _sorted = NO;
            if (step) _direction = step;
        }
        _last = bucket;
        _previousTitle = title;
        [_paths[bucket] addObject:path];
    }
    if (_added < _order.count) return NO;
    _rows = nil;
    _metadata = nil;
    _order = nil;
    _added = 0;
    return YES;
}
- (BOOL)hasTitles { return _last != NSNotFound; }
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
    SGTitleSections *_sections, *_building;
    SGLikedRows *_rows;
    NSIndexPath *_last;
    NSMutableDictionary *_metadata;
    dispatch_block_t _cancel;
    UISelectionFeedbackGenerator *_feedback;
    NSInteger _section;
    UITapGestureRecognizer *_tap;
    UIPanGestureRecognizer *_drag;
    BOOL _covered, _pending, _below, _visibilityPending;
    NSUInteger _retries;
    NSTimer *_retry;
    BOOL _retryDue;
    NSString *_locale;
}

// Titles already asked for: the index is made again every time its page comes back.
static NSCache<NSString *, NSArray<NSString *> *> *knownTitles(NSString *locale) {
    static NSCache *known;
    static NSString *language;
    if (![language isEqual:locale]) {
        language = locale;
        known = [NSCache new];
        known.countLimit = 20000;
    }
    return known;
}

- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _page = page;
    _list = list;
    _section = NSNotFound;
    self.hidden = YES;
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
    [self addGestureRecognizer:_tap];
    [self addGestureRecognizer:_drag];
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
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(localeChanged:) name:NSCurrentLocaleDidChangeNotification object:nil];
    [self changed];
    return self;
}
- (void)localeChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{ [self changed]; });
}
- (void)cancelRetry {
    [_retry invalidate];
    _retry = nil;
    _retryDue = NO;
}
- (void)cancelTitles {
    [self cancelRetry];
    _building = nil;
    if (_cancel) _cancel();
    _cancel = nil;
}
- (void)detach {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self cancelTitles];
    [_tap.view removeGestureRecognizer:_tap];
    [_drag.view removeGestureRecognizer:_drag];
    [self removeFromSuperview];
}
- (void)setCovered:(BOOL)covered {
    _covered = covered;
    self.hidden = covered || !_sections || _below || _list.editing;
    if (_retryDue && !covered && !_pending && self.superview) {
        _retryDue = NO;
        _retries++;
        [self loadTitles];
    }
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
    NSString *locale = NSLocale.currentLocale.localeIdentifier;
    BOOL same = [current isEqual:_rows] && [_locale isEqual:locale];
    if (!same) {
        [self cancelTitles];
        _locale = locale;
        _metadata = [NSMutableDictionary dictionary];
        _retries = 0;
    }
    BOOL enough = current.count >= UILocalizedIndexedCollation.currentCollation.sectionTitles.count;
    BOOL changed = NO;
    if (enough) {
        SGTrackMetadata *local = [SGLikedTracks searchMetadataIn:_page source:_list.dataSource];
        NSCache *known = knownTitles(locale);
        for (NSString *uri in local) {
            NSString *title = local[uri].firstObject;
            if (!title.length || [title isEqual:_metadata[uri][0]]) continue;
            _metadata[uri] = local[uri];
            [known setObject:local[uri] forKey:uri];
            changed = YES;
        }
    }
    if (same) {
        if (changed && !_cancel) {
            if ((_retry || _retryDue) && ![self missingTitles]) [self cancelRetry];
            [self ready];
        }
        [self setCovered:_covered];
        return;
    }
    _rows = current;
    _sections = nil;
    _section = NSNotFound;
    _below = NO;
    _last = nil;
    [self setCovered:_covered];
    if (!enough) return;
    _last = [current.allKeys valueForKeyPath:@"@max.self"];
    [self updateVisibility];
    [self loadTitles];
}
- (void)loadTitles {
    _building = nil;
    NSCache *known = knownTitles(_locale);
    NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
    for (NSString *uri in _rows.allValues) {
        if ([_metadata[uri][0] length]) continue;
        NSArray *cached = [known objectForKey:uri];
        if (cached) _metadata[uri] = cached;
        else [missing addObject:uri];
    }
    if (!missing.count) { [self ready]; return; }
    __block BOOL failed = NO;
    __weak typeof(self) weak = self;
    _cancel = SGLoadTrackMetadata(missing.array, YES, ^(SGTrackMetadata *loaded, SGMetadataBatch status, BOOL finished) {
        SGPlaylistIndex *live = weak;
        if (!live) return;
        for (NSString *uri in loaded) {
            if (live->_metadata[uri]) continue;
            live->_metadata[uri] = loaded[uri];
            [known setObject:loaded[uri] forKey:uri];
        }
        if (status == SGMetadataFailed) failed = YES;
        if (finished) {
            live->_cancel = nil;
            [live ready];
            if (failed) [live retryTitles];
        }
    });
}
- (BOOL)missingTitles {
    for (NSIndexPath *path in _rows) if (![_metadata[_rows[path]][0] length]) return YES;
    return NO;
}
// Letters whose songs did not load lead nowhere, and the list may not change again while the page is open.
- (void)retryTitles {
    static const NSUInteger mostRetries = 3;
    if (_retries >= mostRetries || ![self missingTitles]) return;
    __weak typeof(self) weak = self;
    _retry = [NSTimer scheduledTimerWithTimeInterval:20 repeats:NO block:^(NSTimer *timer) {
        SGPlaylistIndex *live = weak;
        if (!live.superview) return;
        live->_retry = nil;
        live->_retryDue = YES;
        [live setCovered:live->_covered];
    }];
}
- (void)ready {
    _building = [[SGTitleSections alloc] initForRows:_rows metadata:_metadata];
    [self build:_building];
}
// The system's collation belongs to the main thread, so a large library is sorted a little per turn.
- (void)build:(SGTitleSections *)sections {
    static const NSUInteger rowsPerTurn = 300;
    if (!self.superview || _building != sections) return;
    if (![sections addRows:rowsPerTurn]) {
        __weak typeof(self) weak = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weak build:sections]; });
        return;
    }
    _building = nil;
    _sections = sections.hasTitles ? sections : nil;
    _section = NSNotFound;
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
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return !_list.editing && [super pointInside:point withEvent:event];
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
    if (!_sections || self.hidden) return;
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
