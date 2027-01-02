// Mac Catalyst host harness exercising the real Logos hooks in QueueHistory.x together with
// production SGNativeQueueHistory*.m, SGQueueHistory.m, SGImageFraming.m, SGShowCover.m,
// Protobuf.m, and SGLog.m against Spotify 9.2.10's QueueViewController layout.
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Appearance/NativePreferences.h"
#import "Native/Player/NowPlaying.h"
#import "Native/Player/SGNativeQueueHistory.h"
#import "Native/Player/SGNativeQueueHistoryPrivate.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/ImageFraming/SGImageFraming.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/SpotifyMetadata/SGShowCover.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

#pragma mark - Test harness accounting & helpers

static NSUInteger gPassed = 0;
static NSUInteger gTotal = 0;

static void check(BOOL ok, NSString *label) {
    gTotal++;
    if (ok) {
        gPassed++;
    } else {
        HARNESS_FAIL(@"%@", label);
    }
}

static void pumpMainRunLoop(NSTimeInterval seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
}

static BOOL waitForCondition(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while (!condition() && [deadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return condition();
}

static NSURL *writeTempPNG(NSString *name, UIColor *color, CGSize size) {
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.defaultFormat;
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt]
                    imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        [color setFill];
        UIRectFill((CGRect){CGPointZero, size});
    }];
    NSData *png = UIImagePNGRepresentation(img);
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                  URLByAppendingPathComponent:name];
    [png writeToURL:url atomically:YES];
    return url;
}

#pragma mark - Exact-header host doubles

static NSInteger gHapticPlays = 0;
static NSInteger gHapticPrepares = 0;
static NSString *gLastNoticeTitle = nil;
static NSURL *gLastOpenedURL = nil;
static NSMutableArray<void (^)(void)> *gPrefObservers = nil;
static NSMutableArray<id<SGPlayerStateObserver>> *gStateObservers = nil;
static NSMutableDictionary<NSString *, NSURL *> *gArtworkFileURLs = nil;
static id gActivePlayer = nil;
static SPTPlayerState *gActiveState = nil;

BOOL SGNativeUI(void) { return YES; }
BOOL SGRedesignedUI(void) { return NO; }
void SGPlayFeedback(SGFeedback feedback) { (void)feedback; gHapticPlays++; }
void SGPrepareFeedback(SGFeedback feedback) { (void)feedback; gHapticPrepares++; }
BOOL SGOpenSpotifyURI(NSURL *uri) { gLastOpenedURL = uri; return YES; }
NSDictionary *SGAlbumCoverPeekRecord(NSString *albumURI) { (void)albumURI; return nil; }
NSString *SGPlayingArtworkSource(SPTPlayerTrack *track, NSURL **url) {
    NSString *uri = ([track respondsToSelector:@selector(URI)] && track.URI) ? SGURIString(track.URI) : nil;
    NSURL *overrideURL = uri ? gArtworkFileURLs[uri] : nil;
    if (overrideURL) {
        if (url) *url = overrideURL;
        return [@"file:" stringByAppendingString:overrideURL.path];
    }
    if (url) *url = nil;
    return nil;
}
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    (void)path;
    (void)body;
    if (done) done(nil, 200, nil);
    return ^{};
}

BOOL SGFlag(NSString *key, BOOL fallback) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    return [defaults objectForKey:key] ? [defaults boolForKey:key] : fallback;
}
NSString *SGL(NSString *key, NSString *fallback) { (void)key; return fallback; }
void SGPresentDark(UIViewController *controller) { controller.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }
void SGPresentAfterMenu(UIViewController *controller) { SGPresentDark(controller); }
void SGObserveNativePreferences(void (^refresh)(void)) {
    if (!gPrefObservers) gPrefObservers = [NSMutableArray array];
    if (refresh) [gPrefObservers addObject:[refresh copy]];
}
static void firePrefChange(void) {
    for (void (^cb)(void) in [gPrefObservers copy]) cb();
}

NSString *SGURIString(id uri) {
    if ([uri isKindOfClass:NSURL.class]) return ((NSURL *)uri).absoluteString;
    return [uri isKindOfClass:NSString.class] ? uri : nil;
}
NSArray<SPTPlayerTrack *> *SGPlayerUpcomingTracks(SPTPlayerState *state, NSUInteger limit) {
    NSArray *next = [state respondsToSelector:@selector(future)] ? state.future : nil;
    if (!next.count) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (SPTPlayerTrack *track in next) {
        if (out.count >= limit) break;
        [out addObject:track];
    }
    return out;
}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!gStateObservers) gStateObservers = [NSMutableArray array];
    if (observer && ![gStateObservers containsObject:observer]) [gStateObservers addObject:observer];
}
static void dispatchStateReport(SPTPlayerState *state, BOOL authoritative) {
    for (id<SGPlayerStateObserver> observer in [gStateObservers copy]) {
        if (authoritative) [observer playerStateDidChange:state];
        else [observer playerStateDidReport:state];
    }
}
SPTPlayerState *SGPlayerState(void) { return gActiveState; }
id SGPlayerInstance(void) { return gActivePlayer; }
id<SPTPlayer> SGPublishedPlayer(void) { return gActivePlayer; }
static BOOL gDJActive;
BOOL SGDJQueueHandlesSelection(void) { return gDJActive; }
SGDJPlayableSnapshot *SGDJQueuePlayableSnapshot(void) { return nil; }
BOOL SGDJQueueSelectOccurrenceTracking(SGDJPlayableSnapshot *snapshot, NSUInteger index,
                                       void (^landed)(SPTPlayerTrack *), id *physicalCommand) {
    (void)snapshot;
    (void)index;
    return NO;
}
NSNotificationName const SGDJQueueDidChangeNotification = @"SGDJQueueDidChange";
NSNotificationName const SGDJQueueDidSelectTrackNotification = @"SGDJQueueDidSelectTrack";
NSString *const SGDJQueueSelectedTrackKey = @"track";
NSString *const SGDJQueueSkippedTracksKey = @"skipped";
NSString *const SGDJQueuePhysicalSelectionKey = @"physical";
NSString *const SGDJQueuePreviousTrackKey = @"from";

@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    (void)window;
    (void)detail;
    (void)symbol;
    gLastNoticeTitle = title;
}
@end

#pragma mark - Private test hooks (existing production selectors)

@interface SGNativeQueueHistorySession (Testing)
- (NSArray<SPTPlayerTrack *> *)currentUpcomingTracks;
- (nullable NSArray<NSArray<UIAction *> *> *)menuGroupsForTrack:(SPTPlayerTrack *)track sourceView:(UIView *)source;
- (BOOL)isHoldingEmptyHistory;
- (void)handleAccountDidChange;
@end

@interface SGNativeQueueHistoryMediaStore (Testing)
- (nullable NSURL *)coverURLForTrack:(SPTPlayerTrack *)track isStoredCover:(BOOL * _Nullable)isStoredCover;
@end

#pragma mark - Spotify player fakes

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end

@interface FakeTrack : SPTPlayerTrack
@property (nonatomic, copy) NSString *UID;
@property (nonatomic, strong) NSURL *URI;
@property (nonatomic, strong) NSString *trackTitle;
@property (nonatomic, strong) NSString *artistName;
@property (nonatomic, strong) NSDictionary *metadata;
@end
@implementation FakeTrack
@synthesize UID = _fakeUID, URI = _fakeURI, trackTitle = _fakeTrackTitle, artistName = _fakeArtistName, metadata = _fakeMetadata;
@end

@interface FakeState : SPTPlayerState
@property (nonatomic, copy) NSString *queueRevision;
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, strong) NSArray *reverse;
@property (nonatomic, strong) NSArray *future;
@property (nonatomic, strong) NSURL *contextURI;
@end
@implementation FakeState
@synthesize track = _fakeTrack, reverse = _fakeReverse, future = _fakeFuture, contextURI = _fakeContextURI;
@end

@interface SPTSkipPrevOptions : NSObject
@property (nonatomic) BOOL overrideRestrictions;
@end
@implementation SPTSkipPrevOptions
@end

@interface FakeTask : NSObject
@property (nonatomic, copy) void (^rejection)(NSError *);
@end
@implementation FakeTask
- (id)addCallback:(void (^)(id))ok { if (ok) ok(@YES); return self; }
- (id)addErrorCallback:(void (^)(NSError *))err { self.rejection = err; return self; }
- (id)addErrorCallback:(void (^)(NSError *))err on:(dispatch_queue_t)queue {
    self.rejection = ^(NSError *error) { dispatch_async(queue, ^{ err(error); }); };
    return self;
}
@end

@interface FakeQueueSnapshot : NSObject
@property (nonatomic, copy) NSString *revision;
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *prevTracks;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@implementation FakeQueueSnapshot
@end

@interface FakePlayer : NSObject
@property (nonatomic, strong) FakeTask *lastCommand;
@property (nonatomic, strong) SPTPlayerTrack *rewoundTo;
@property (nonatomic, strong) SPTPlayerTrack *skippedTo;
@property (nonatomic, strong) SPTPlayerTrack *queuedTrack;
@property (nonatomic, strong) FakeQueueSnapshot *snapshot;
@property (nonatomic) NSInteger fetchCount;
@property (nonatomic) BOOL syncFetch;
@property (nonatomic) BOOL deferFetch;
@property (nonatomic) BOOL rejectNext;
@property (nonatomic, strong) NSMutableArray<void (^)(void)> *pendingFetches;
@end
@implementation FakePlayer
- (id)skipToPreviousTrackWithOptions:(id)options track:(SPTPlayerTrack *)track {
    (void)options;
    self.rewoundTo = track;
    return self.lastCommand = [FakeTask new];
}
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)track {
    (void)options;
    if (self.rejectNext) return nil;
    self.skippedTo = track;
    return self.lastCommand = [FakeTask new];
}
- (id)addToQueue:(SPTPlayerTrack *)track {
    self.queuedTrack = track;
    return [FakeTask new];
}
- (void)fetchQueue:(void (^)(id))callback on:(dispatch_queue_t)queue {
    self.fetchCount++;
    if (!callback) return;
    FakeQueueSnapshot *snap = self.snapshot;
    if (self.deferFetch) {
        if (!self.pendingFetches) self.pendingFetches = [NSMutableArray array];
        [self.pendingFetches addObject:^{
            if (queue) dispatch_async(queue, ^{ callback(snap); });
            else callback(snap);
        }];
        return;
    }
    if (self.syncFetch || !queue) {
        callback(snap);
    } else {
        dispatch_async(queue, ^{ callback(snap); });
    }
}
- (void)flushPendingFetches {
    NSArray<void (^)(void)> *blocks = [self.pendingFetches copy];
    [self.pendingFetches removeAllObjects];
    for (void (^block)(void) in blocks) block();
}
@end

static NSString *pad22(NSString *prefix) {
    return [prefix stringByPaddingToLength:22 withString:@"0" startingAtIndex:0];
}

static FakeTrack *makeTrack(NSString *idSuffix, NSString *title, NSString *artist, NSDictionary *meta) {
    FakeTrack *track = [FakeTrack new];
    track.URI = [NSURL URLWithString:[@"spotify:track:" stringByAppendingString:pad22(idSuffix)]];
    track.UID = [@"uid-" stringByAppendingString:idSuffix];
    track.trackTitle = title;
    track.artistName = artist;
    track.metadata = meta ?: @{
        @"album_uri": [@"spotify:album:" stringByAppendingString:pad22(@"alb1")],
        @"artist_uri": [@"spotify:artist:" stringByAppendingString:pad22(@"art1")],
    };
    return track;
}

static FakeTrack *makeDelimiter(void) {
    FakeTrack *delim = [FakeTrack new];
    delim.URI = [NSURL URLWithString:@"spotify:delimiter"];
    delim.UID = @"delim-0";
    return delim;
}

static BOOL hasNestedTableView(UIView *view, UITableView *rootTable) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UITableView.class] && sub != rootTable) return YES;
        if (hasNestedTableView(sub, rootTable)) return YES;
    }
    return NO;
}

#pragma mark - Real QueueViewController subclass + superclass-preserving base

static NSInteger gBaseWillEndDraggingCalls = 0;
static NSInteger gBaseWillBeginReorderCalls = 0;
static NSInteger gQueueDidSelectCalls = 0;
static NSInteger gQueueWillBeginDragCalls = 0;
static NSInteger gQueueDidScrollCalls = 0;
static IMP gStockOffset, gStockAnimatedOffset, gStockLayout, gStockHit;
static Method gStockHidden;

@interface FakeQueueBaseVC : UIViewController <UIScrollViewDelegate, UITableViewDelegate>
@property (nonatomic) BOOL sawHeaderChange;
@property (nonatomic) NSUInteger hiddenChanges;
@property (nonatomic) BOOL lastHidden;
@property (nonatomic) BOOL superReordering;
@property (nonatomic) CGFloat lastSuperTargetY;
@end

@implementation FakeQueueBaseVC
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([key isEqual:@"tableHeaderViewSetCount"]) self.sawHeaderChange = YES;
    if ([key isEqual:@"hidden"]) {
        self.hiddenChanges++;
        self.lastHidden = [change[NSKeyValueChangeNewKey] boolValue];
    }
}
+ (void)load {
    Class table = objc_getClass("UITableView");
    gStockOffset = class_getMethodImplementation(table, @selector(setContentOffset:));
    gStockAnimatedOffset = class_getMethodImplementation(table, @selector(setContentOffset:animated:));
    // Accessibility replaces UIView's inherited setter after +load; keep the original method slot.
    gStockHidden = class_getInstanceMethod(table, @selector(setHidden:));
    gStockLayout = class_getMethodImplementation(table, @selector(layoutSubviews));
    gStockHit = class_getMethodImplementation(objc_getClass("UIStackView"), @selector(hitTest:withEvent:));
}
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView
                     withVelocity:(CGPoint)velocity
              targetContentOffset:(inout CGPoint *)targetContentOffset {
    (void)scrollView;
    (void)velocity;
    gBaseWillEndDraggingCalls++;
    if (targetContentOffset) self.lastSuperTargetY = targetContentOffset->y;
}
- (void)tableView:(UITableView *)tableView willBeginReorderingRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    (void)indexPath;
    gBaseWillBeginReorderCalls++;
    self.superReordering = YES;
}
@end

typedef NS_ENUM(NSUInteger, ScrollPhase) {
    ScrollIdle, ScrollTracking, ScrollDragging, ScrollDecelerating
};

@interface TrackingQueueTableView : UITableView
@property (nonatomic) NSUInteger tableHeaderViewSetCount;
@end
@implementation TrackingQueueTableView
- (void)setTableHeaderView:(UIView *)tableHeaderView {
    self.tableHeaderViewSetCount++;
    [super setTableHeaderView:tableHeaderView];
}
@end

@interface MovingQueueTableView : TrackingQueueTableView
@property (nonatomic) ScrollPhase scrollPhase;
@property (nonatomic) NSUInteger placements;
@end
@implementation MovingQueueTableView
- (BOOL)isTracking { return self.scrollPhase == ScrollTracking || super.isTracking; }
- (BOOL)isDragging { return self.scrollPhase == ScrollDragging || super.isDragging; }
- (BOOL)isDecelerating { return self.scrollPhase == ScrollDecelerating || super.isDecelerating; }
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    // UIKit itself can compensate a deletion through the one-argument setter.
    self.placements++;
    [super setContentOffset:offset animated:animated];
}
@end

@interface _TtC14Queue_ViewImpl19QueueViewController : FakeQueueBaseVC <UITableViewDataSource>
@property (nonatomic, strong) UIView *contentContainerView;
@property (nonatomic, strong) UIStackView *queueHeaderStackView;
@property (nonatomic, strong) UIView *queueHeaderView;
@property (nonatomic, strong) UIView *currentTrackContainerView;
@property (nonatomic, strong) TrackingQueueTableView *tableView;
@property (nonatomic, strong) UIView *sessionModifiersView;
@property (nonatomic, strong) NSLayoutConstraint *tableTopConstraint;
@property (nonatomic, copy) NSArray<FakeTrack *> *upcoming;
@property (nonatomic) NSInteger sectionCount;
@property (nonatomic) BOOL skipTopConstraintOnLoad;
@property (nonatomic) BOOL watchPlacements;
@property (nonatomic, copy) dispatch_block_t onSelect;
@end

@implementation _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    if (self.sectionCount <= 0) self.sectionCount = 1;

    self.contentContainerView = [UIView new];
    self.contentContainerView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.contentContainerView];

    self.queueHeaderView = [UIView new];
    self.queueHeaderView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.queueHeaderView.heightAnchor constraintEqualToConstant:44.0].active = YES;

    self.currentTrackContainerView = [UIView new];
    self.currentTrackContainerView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.currentTrackContainerView.heightAnchor constraintEqualToConstant:64.0].active = YES;

    self.queueHeaderStackView = [[UIStackView alloc] initWithArrangedSubviews:@[self.queueHeaderView, self.currentTrackContainerView]];
    self.queueHeaderStackView.axis = UILayoutConstraintAxisVertical;
    self.queueHeaderStackView.spacing = 8.0;
    self.queueHeaderStackView.clipsToBounds = YES;
    self.queueHeaderStackView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentContainerView addSubview:self.queueHeaderStackView];

    Class tableClass = self.watchPlacements ? MovingQueueTableView.class : TrackingQueueTableView.class;
    self.tableView = [[tableClass alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.allowsSelectionDuringEditing = YES;
    self.tableView.editing = YES;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 20, 0);
    [self.contentContainerView addSubview:self.tableView];

    self.sessionModifiersView = [UIView new];
    self.sessionModifiersView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentContainerView addSubview:self.sessionModifiersView];

    self.tableTopConstraint = [self.tableView.topAnchor constraintEqualToAnchor:self.queueHeaderStackView.bottomAnchor];
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [self.contentContainerView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.contentContainerView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.contentContainerView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.contentContainerView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.queueHeaderStackView.topAnchor constraintEqualToAnchor:self.contentContainerView.topAnchor],
        [self.queueHeaderStackView.leadingAnchor constraintEqualToAnchor:self.contentContainerView.leadingAnchor],
        [self.queueHeaderStackView.trailingAnchor constraintEqualToAnchor:self.contentContainerView.trailingAnchor],

        [self.tableView.leadingAnchor constraintEqualToAnchor:self.contentContainerView.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.contentContainerView.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.sessionModifiersView.topAnchor],

        [self.sessionModifiersView.leadingAnchor constraintEqualToAnchor:self.contentContainerView.leadingAnchor],
        [self.sessionModifiersView.trailingAnchor constraintEqualToAnchor:self.contentContainerView.trailingAnchor],
        [self.sessionModifiersView.bottomAnchor constraintEqualToAnchor:self.contentContainerView.bottomAnchor],
        [self.sessionModifiersView.heightAnchor constraintEqualToConstant:56.0],
    ]];
    if (!self.skipTopConstraintOnLoad) {
        [constraints addObject:self.tableTopConstraint];
    }
    [NSLayoutConstraint activateConstraints:constraints];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return self.sectionCount;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    (void)section;
    return (NSInteger)self.upcoming.count;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    (void)indexPath;
    return 64.0;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"c"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    if (indexPath.row >= 0 && (NSUInteger)indexPath.row < self.upcoming.count) {
        cell.textLabel.text = self.upcoming[(NSUInteger)indexPath.row].trackTitle;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    (void)indexPath;
    gQueueDidSelectCalls++;
    if (self.onSelect) self.onSelect();
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    (void)scrollView;
    gQueueWillBeginDragCalls++;
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    (void)scrollView;
    gQueueDidScrollCalls++;
}
@end

@interface SGDJRowBridge : NSObject
@end
@implementation SGDJRowBridge
+ (NSString *)rowIDInTable:(UITableView *)table atIndexPath:(NSIndexPath *)path {
    _TtC14Queue_ViewImpl19QueueViewController *vc = (id)table.dataSource;
    return (NSUInteger)path.row < vc.upcoming.count ? vc.upcoming[path.row].UID : nil;
}
@end

static NSArray<FakeTrack *> *makeHistoryTracks(NSUInteger count) {
    NSMutableArray<FakeTrack *> *list = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 1; i <= count; i++) {
        NSString *key = [NSString stringWithFormat:@"hx%lu", (unsigned long)i];
        [list addObject:makeTrack(key, [NSString stringWithFormat:@"Hist %lu", (unsigned long)i], @"Artist H", nil)];
    }
    return list;
}

static NSString *actionTitlesJoined(NSArray<NSArray<UIAction *> *> *groups) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSArray<UIAction *> *group in groups) {
        for (UIAction *action in group) [titles addObject:action.title ?: @""];
    }
    return [titles componentsJoinedByString:@"|"];
}

#pragma mark - Checks

static BOOL stockViews(UITableView *table, UIStackView *stack) {
    return [table methodForSelector:@selector(setContentOffset:)] == gStockOffset &&
           [table methodForSelector:@selector(setContentOffset:animated:)] == gStockAnimatedOffset &&
           [table methodForSelector:@selector(setHidden:)] == method_getImplementation(gStockHidden) &&
           [table methodForSelector:@selector(layoutSubviews)] == gStockLayout &&
           [stack methodForSelector:@selector(hitTest:withEvent:)] == gStockHit;
}

static void checkUnrelatedViews(UITableView *table, UIStackView *stack) {
    check(!SGNativeQueueHistorySessionForTable(table) && !SGNativeQueueHistorySessionForStack(stack),
          @"unrelated views never acquire a session");
    table.frame = CGRectMake(0, 0, 200, 200);
    table.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 600)];
    table.hidden = YES;
    check(table.hidden, @"unrelated table accepts setHidden:YES");
    table.hidden = NO;
    [table layoutSubviews];
    check(!table.hidden && table.contentSize.height == 600, @"unrelated table unhides and lays out its own header");
    [table setContentOffset:CGPointMake(0, 83) animated:NO];
    check(CGPointEqualToPoint(table.contentOffset, CGPointMake(0, 83)), @"unrelated table receives the requested offset");
    table.contentOffset = CGPointZero;
    check(CGPointEqualToPoint(table.contentOffset, CGPointZero), @"unrelated reset to zero is not remapped");
    stack.frame = CGRectMake(0, 0, 200, 200);
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(20, 20, 60, 60);
    [stack addSubview:button];
    check([stack hitTest:CGPointMake(30, 30) withEvent:nil] == button &&
          ![stack hitTest:CGPointMake(-1, 0) withEvent:nil], @"unrelated stack preserves inside and outside hit tests");
    [button removeFromSuperview];
}

static void checkRejectedClass(Class cls) {
    unsigned before = 0, after = 0;
    Method *methods = class_copyMethodList(cls, &before);
    BOOL installed = SGNativeQueueHistoryInstall(cls);
    free(class_copyMethodList(cls, &after));
    check(!installed && before == after, @"bad queue ABI installs no inherited or optional methods");
    for (unsigned i = 0; i < before; ++i) {
        check(method_getImplementation(methods[i]) == (IMP)class_getMethodImplementation(FakeQueueBaseVC.class, @selector(viewDidLoad)),
              @"incompatible selector was not replaced");
    }
    free(methods);
}

typedef NS_ENUM(NSUInteger, ReturnOrder) {
    ReturnBeforeReload, ReloadBeforeReport, ReloadDuringReturn, ReloadAfterReturn, ReplayBeforeReload, InterruptReturn, NaturalChange
};

typedef NS_ENUM(NSUInteger, AdvanceOrder) {
    BeforeDelete, DuringDelete, AfterDelete, AfterCompletion, BeforeReload, AfterReload
};

static CGFloat upcomingRowY(_TtC14Queue_ViewImpl19QueueViewController *vc, FakeTrack *track) {
    NSUInteger index = [vc.upcoming indexOfObjectIdenticalTo:track];
    check(index != NSNotFound, @"the reference song remains in Upcoming");
    CGRect row = [vc.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0]];
    return [vc.tableView convertRect:row toView:vc.view].origin.y;
}

static void checkAdvance(UIViewController *host, AdvanceOrder order, BOOL compact, CGFloat initial) {
    SGNativeQueueHistoryResetForTesting();
    NSArray *future = makeHistoryTracks(20);
    FakeTrack *first = makeTrack(@"first", @"First", @"Artist", nil);
    FakeState *state = [FakeState new];
    state.contextURI = [NSURL URLWithString:[@"spotify:album:" stringByAppendingString:pad22(@"album")]];
    FakeQueueSnapshot *snap = [FakeQueueSnapshot new];
    state.track = snap.track = first;
    state.reverse = snap.prevTracks = @[];
    state.future = snap.nextTracks = future;
    FakePlayer *player = [FakePlayer new];
    player.syncFetch = YES;
    player.snapshot = snap;
    gActivePlayer = player;
    gActiveState = state;
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.upcoming = future;
    vc.watchPlacements = YES;
    [host addChildViewController:vc];
    vc.view.frame = compact ? CGRectMake(0, 0, 374, 458) : CGRectMake(0, 0, 390, 730);
    MovingQueueTableView *table = (id)vc.tableView;
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.contentInset = UIEdgeInsetsZero;
    table.estimatedRowHeight = 0;
    [host.view addSubview:vc.view];
    [vc didMoveToParentViewController:host];
    [vc.view layoutIfNeeded];
    [table layoutIfNeeded];
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(vc, NO);
    check(!session.active && table.bounds.size.height == (compact ? 286 : 558), @"empty history occupies no space");
    table.contentOffset = CGPointMake(0, initial);
    [table layoutIfNeeded];
    __block FakeTrack *reference = future[6];
    __block CGFloat referenceY = upcomingRowY(vc, reference);
    void (^verify)(NSString *, CGFloat, CGFloat) = ^(NSString *phase, CGFloat history, CGFloat depth) {
        [vc.view layoutIfNeeded];
        [table layoutIfNeeded];
        CGFloat y = table.contentOffset.y;
        UIView *current = vc.currentTrackContainerView;
        BOOL visible = !current.hidden && current.alpha > 0 && current.userInteractionEnabled &&
                       !current.accessibilityElementsHidden && !current.layer.mask && CGAffineTransformIsIdentity(current.transform);
        CGFloat rowY = upcomingRowY(vc, reference);
        check(session.active == (history > 0) && fabs(session.restOffset - history) < 0.5 &&
              fabs(y - history - depth) < 0.5 && visible == (!history || !depth) &&
              (!depth || fabs(rowY - referenceY) < 0.5),
              [NSString stringWithFormat:@"%@ order=%lu compact=%d initial=%.0f: offset %.1f expected %.1f, rest %.1f, visible %d, row %.1f (was %.1f)",
                  phase, (unsigned long)order, compact, initial, y, history + depth, session.restOffset, visible, rowY, referenceY]);
    };
    void (^advance)(NSArray *) = ^(NSArray *history) {
        NSArray *upcoming = vc.upcoming;
        NSArray *remaining = [upcoming subarrayWithRange:NSMakeRange(1, upcoming.count - 1)];
        void (^show)(void) = ^{
            state.track = snap.track = upcoming.firstObject;
            state.reverse = snap.prevTracks = history;
            state.future = snap.nextTracks = remaining;
            dispatchStateReport(state, NO);
            dispatchStateReport(state, YES);
        };
        if (order == BeforeDelete || order == BeforeReload) show();
        if (order == BeforeReload || order == AfterReload) {
            vc.upcoming = remaining;
            [table reloadData];
            if (order == AfterReload) show();
        } else {
            __block BOOL finished = NO;
            [table performBatchUpdates:^{
                vc.upcoming = remaining;
                [table deleteRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:0 inSection:0]] withRowAnimation:UITableViewRowAnimationFade];
                if (order == DuringDelete) show();
            } completion:^(BOOL done) { finished = YES; }];
            if (order == AfterDelete) show();
            check(waitForCondition(^BOOL{ return finished; }, 2), @"upcoming deletion finishes");
            if (order == AfterCompletion) show();
        }
    };
    advance(@[first]);
    if (compact) vc.view.frame = CGRectMake(0, 0, 374, 455);
    [vc.view layoutIfNeeded];
    [table layoutIfNeeded];
    check(table.bounds.size.height == (compact ? 355 : 630), @"first history row geometry");
    CGFloat depth = initial ? initial - 64 : 0;
    verify(@"empty to first row", 124, depth);
    vc.view.frame = compact ? CGRectMake(0, 0, 390, 730) : CGRectMake(0, 0, 374, 455);
    verify(@"sheet resize", 124, depth);
    UIView *close = [UIView new];
    close.accessibilityIdentifier = @"queue-close-edit-button";
    [vc.queueHeaderView addSubview:close];
    [table layoutSubviews];
    verify(@"edit", 0, depth);
    [close removeFromSuperview];
    [table layoutSubviews];
    verify(@"edit exit", 124, depth);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:NO forKey:SGKeyPlayerQueueHistory];
    firePrefChange();
    verify(@"disabled", 0, depth);
    [defaults setBool:YES forKey:SGKeyPlayerQueueHistory];
    firePrefChange();
    verify(@"enabled", 124, depth);
    state.reverse = snap.prevTracks = @[makeTrack(@"older", @"Older", @"Artist", nil), first];
    dispatchStateReport(state, YES);
    verify(@"history grows", 188, depth);
    state.reverse = snap.prevTracks = @[first];
    dispatchStateReport(state, YES);
    verify(@"history shrinks", 124, depth);
    [session clearHistory];
    verify(@"clear", 0, depth);
    advance(@[future[0]]);
    verify(@"advance after Clear", 124, initial ? initial - 128 : 0);
    advance(@[future[0], future[1]]);
    verify(@"advance while active", 188, initial ? initial - 192 : 0);
    advance(@[]);
    verify(@"advance to empty history", 0, initial ? initial - 256 : 0);
    if (order == AfterReload && initial) {
        NSArray *history = compact ? @[future[0]] : @[];
        state.reverse = snap.prevTracks = history;
        dispatchStateReport(state, YES);
        check(session.active == compact, @"exercise moving deletions with both active and empty history");
        for (ScrollPhase phase = ScrollTracking; phase <= ScrollDecelerating; ++phase) {
            table.contentOffset = CGPointMake(0, session.restOffset + 128);
            [table layoutIfNeeded];
            table.scrollPhase = phase;
            table.contentOffset = CGPointMake(0, session.restOffset + 145);
            NSUInteger prior = table.placements;
            advance(history);
            [table layoutIfNeeded];
            check(table.placements == prior, [NSString stringWithFormat:@"deletion never commands a scroll during phase %lu", (unsigned long)phase]);
            CGFloat moving = table.contentOffset.y;
            table.scrollPhase = ScrollIdle;
            [table layoutSubviews];
            check(table.contentOffset.y == moving && table.placements == prior, @"ending motion never replays a stale row anchor");
        }
        FakeTrack *played = makeTrack(@"held", @"Held", @"Artist", nil);
        for (ScrollPhase phase = ScrollTracking; phase <= ScrollDecelerating; ++phase) {
            for (NSUInteger deep = 0; deep < 2; ++deep) {
                CGFloat depth = deep ? 128 : 0;
                state.reverse = snap.prevTracks = @[];
                dispatchStateReport(state, YES);
                table.contentOffset = CGPointMake(0, depth);
                [table layoutIfNeeded];
                reference = (FakeTrack *)vc.upcoming[6];
                referenceY = upcomingRowY(vc, reference);
                table.scrollPhase = phase;
                for (NSUInteger rows = 1; rows <= 2; ++rows) {
                    state.reverse = snap.prevTracks = rows == 1 ? @[played] : @[makeTrack(@"older-held", @"Older", @"Artist", nil), played];
                    dispatchStateReport(state, YES);
                    verify(@"history changes under a finger", 60 + 64 * rows, depth);
                }
                table.scrollPhase = ScrollIdle;
                [table layoutSubviews];
                verify(@"finger lifts without a drag", 188, depth);
                table.scrollPhase = phase;
                state.reverse = snap.prevTracks = @[];
                dispatchStateReport(state, YES);
                table.scrollPhase = ScrollIdle;
                [table layoutSubviews];
                verify(@"history empties under a finger", 0, depth);
            }
        }
    }
    [vc willMoveToParentViewController:nil];
    [vc.view removeFromSuperview];
    [vc removeFromParentViewController];
}

static void checkShortQueueReturn(UIViewController *host, ReturnOrder order) {
    SGNativeQueueHistoryResetForTesting();
    NSArray *past = makeHistoryTracks(4);
    FakeTrack *now = makeTrack(@"now", @"Too Late", @"Artist", nil);
    FakeTrack *pick = makeTrack(@"pick", @"Escape From LA", @"Artist", nil);
    NSArray *tail = [makeHistoryTracks(12) subarrayWithRange:NSMakeRange(4, 8)];
    NSArray *upcoming = [@[past[1], past[2], past[3], pick] arrayByAddingObjectsFromArray:tail];
    FakeState *state = [FakeState new];
    state.contextURI = [NSURL URLWithString:[@"spotify:album:" stringByAppendingString:pad22(@"album")]];
    FakeQueueSnapshot *snap = [FakeQueueSnapshot new];
    state.track = snap.track = now;
    state.reverse = snap.prevTracks = past;
    state.future = snap.nextTracks = upcoming;
    FakePlayer *player = [FakePlayer new];
    player.syncFetch = YES;
    player.snapshot = snap;
    gActivePlayer = player;
    gActiveState = state;
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.upcoming = upcoming;
    [host addChildViewController:vc];
    vc.view.frame = CGRectMake(0, 0, 390, 730);
    UITableView *table = vc.tableView;
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.contentInset = UIEdgeInsetsZero;
    table.estimatedRowHeight = 0;
    [host.view addSubview:vc.view];
    [vc didMoveToParentViewController:host];
    [vc.view layoutIfNeeded];
    [table layoutIfNeeded];
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(vc, NO);
    check(CGSizeEqualToSize(table.bounds.size, CGSizeMake(390, 630)) && session.nowPlayingSlotHeight == 72 &&
          session.restOffset == 316 && [table numberOfRowsInSection:0] == 12,
          @"expanded sheet has 4 history rows, a 72pt slot and 12 upcoming rows");
    table.contentOffset = CGPointMake(0, 80);
    table.contentOffset = CGPointZero;
    check(table.contentOffset.y == 0, @"pick starts with history fully open");
    BOOL replay = order == ReplayBeforeReload;
    void (^report)(void) = ^{
        state.track = snap.track = replay ? past[1] : pick;
        state.reverse = snap.prevTracks = replay ? @[past[0]] : [past arrayByAddingObject:now];
        state.future = snap.nextTracks = tail;
        dispatchStateReport(state, NO);
    };
    void (^reload)(void) = ^{
        vc.upcoming = tail;
        table.contentInset = UIEdgeInsetsZero;
        [table reloadData];
        [table layoutIfNeeded];
    };
    if (order == NaturalChange) {
        table.contentOffset = CGPointMake(0, 80);
        [table layoutIfNeeded];
        report();
        dispatchStateReport(state, YES);
        reload();
        check(!session.returning && session.restOffset == 380 && table.contentOffset.y == 80,
              @"external track change preserves the reader's visible history row");
        return;
    }
    if (replay) {
        [session handleTapTrack:past[1]];
        report();
    } else {
        vc.onSelect = order == ReturnBeforeReload ? report : ^{ dispatch_async(dispatch_get_main_queue(), report); };
        [vc tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:0]];
        vc.onSelect = nil;
        if (order == ReloadBeforeReport) reload();
        check(waitForCondition(^BOOL{ return state.track == pick; }, 2), @"Spotify publishes the tapped fourth occurrence");
    }
    check(session.returning, @"the accepted selection starts a glide from open History");
    if (order != ReturnBeforeReload) dispatchStateReport(state, YES);
    if (order == InterruptReturn) {
        table.contentOffset = CGPointMake(0, 120);
        [vc scrollViewWillBeginDragging:table];
        [vc scrollViewDidEndScrollingAnimation:table];
        reload();
        check(!session.returning && fabs(table.contentOffset.y - 120) < 0.5,
              @"drag takeover cancels the return even if the old animation completion arrives");
        return;
    }
    if (order != ReloadDuringReturn && order != ReloadBeforeReport) {
        check(waitForCondition(^BOOL{ return !session.returning; }, 2), @"return animation completes before queue reload");
    }
    if (order != ReloadBeforeReport) reload();
    if (order == ReturnBeforeReload) dispatchStateReport(state, YES);
    check(waitForCondition(^BOOL{ return !session.returning; }, 2), @"return completes after the queue update");
    [table layoutIfNeeded];
    if (order == ReloadAfterReturn) {
        table.contentInset = UIEdgeInsetsZero;
        [table setNeedsLayout];
        [table layoutIfNeeded];
    }
    check(fabs(table.contentInset.bottom - 46) < 0.5 && [table numberOfRowsInSection:0] == 8,
          @"eight remaining rows need 46pt of bottom padding to reach rest");
    check(session.restOffset == (replay ? 316 : 188) && fabs(table.contentOffset.y - session.restOffset) < 0.5,
          @"accepted selection settles at the current rest offset after the queue shrinks");
}

static void runChecks(UIWindow *window) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:NO forKey:SGKeyPlayerQueueHistory];
    [defaults removeObjectForKey:SGKeyHideExplicit];
    [defaults removeObjectForKey:SGKeyImageFraming];
    gArtworkFileURLs = [NSMutableDictionary dictionary];

    // Verify Logos %ctor actually ran and registered the real observer before any reset/manual setup.
    check(gStateObservers.count >= 1, @"Logos %ctor registers real SGPlayerStateObserver");
    SGNativeQueueHistoryResetForTesting();
    Class queueCls = objc_getClass("_TtC14Queue_ViewImpl19QueueViewController");
    SEL willBeginReorderSel = NSSelectorFromString(@"tableView:willBeginReorderingRowAtIndexPath:");
    SEL didEndReorderSel = NSSelectorFromString(@"tableView:didEndReorderingRowAtIndexPath:");
    SEL didCancelReorderSel = NSSelectorFromString(@"tableView:didCancelReorderingRowAtIndexPath:");
    check(queueCls != Nil, @"defines real _TtC14Queue_ViewImpl19QueueViewController class");
    Class missing = objc_allocateClassPair(FakeQueueBaseVC.class, "SGNQMissingRequired", 0);
    check(missing != Nil, @"create missing delegate class");
    objc_registerClassPair(missing);
    checkRejectedClass(missing);
    for (NSString *name in @[@"scrollViewDidScroll:", @"scrollViewWillEndDragging:withVelocity:targetContentOffset:",
                             @"tableView:didCancelReorderingRowAtIndexPath:"]) {
        NSString *className = [@"SGNQWrong_" stringByAppendingString:[name stringByReplacingOccurrencesOfString:@":" withString:@"_"]];
        Class bad = objc_allocateClassPair(queueCls, className.UTF8String, 0);
        check(bad && class_addMethod(bad, NSSelectorFromString(name),
              class_getMethodImplementation(FakeQueueBaseVC.class, @selector(viewDidLoad)),
              [name hasPrefix:@"table"] ? "v@:@q" : [name hasPrefix:@"scrollViewWill"] ? "v@:@{CGPoint=dd}^d" : "q@:@"),
              @"create bad ABI fixture");
        objc_registerClassPair(bad);
        checkRejectedClass(bad);
    }
    check([queueCls instancesRespondToSelector:didEndReorderSel], @"sg_installOptionalDelegates installs didEndReordering");
    check([queueCls instancesRespondToSelector:didCancelReorderSel], @"sg_installOptionalDelegates installs didCancelReordering");
    check(class_getMethodImplementation(queueCls, willBeginReorderSel) !=
          class_getMethodImplementation(FakeQueueBaseVC.class, willBeginReorderSel),
          @"sg_installDelegateHook overrides subclass without replacing FakeQueueBaseVC IMP");

    FakePlayer *player = [FakePlayer new];
    player.syncFetch = YES;
    gActivePlayer = player;

    FakeTrack *h1 = makeTrack(@"h1", @"Past One", @"Artist A", @{
        @"is_explicit": @"true",
        @"album_uri": [@"spotify:album:" stringByAppendingString:pad22(@"a1")],
        @"artist_uri": [@"spotify:artist:" stringByAppendingString:pad22(@"ar1")],
    });
    FakeTrack *h2 = makeTrack(@"h2", @"Past Two", @"Artist B", @{
        @"is_19_plus": @"true",
        @"album_uri": [@"spotify:album:" stringByAppendingString:pad22(@"a2")],
        @"artist_uri": [@"spotify:artist:" stringByAppendingString:pad22(@"ar2")],
    });
    FakeTrack *h3 = makeTrack(@"h3", @"Past Three", @"Artist C", nil);
    FakeTrack *now = makeTrack(@"now", @"Now Song", @"Artist N", nil);
    FakeTrack *u1 = makeTrack(@"u1", @"Up One", @"Artist U1", nil);
    FakeTrack *u2 = makeTrack(@"u2", @"Up Two", @"Artist U2", nil);

    FakeState *state = [FakeState new];
    state.track = now;
    state.reverse = @[h1, h2, h3];
    state.future = @[u1, u2];
    state.contextURI = [NSURL URLWithString:[@"spotify:playlist:" stringByAppendingString:pad22(@"pl1")]];
    gActiveState = state;

    FakeQueueSnapshot *snap = [FakeQueueSnapshot new];
    snap.track = now;
    snap.prevTracks = @[h1, h2, h3];
    snap.nextTracks = @[u1, u2];
    player.snapshot = snap;

    UITableView *unrelated = [UITableView new];
    UIStackView *otherStack = [UIStackView new];
    _TtC14Queue_ViewImpl19QueueViewController *vc = [_TtC14Queue_ViewImpl19QueueViewController new];
    vc.upcoming = @[u1, u2];
    window.rootViewController = vc;
    vc.view.frame = CGRectMake(0, 0, 390, 844);
    [vc viewWillAppear:NO];
    [vc.view layoutIfNeeded];
    [vc.tableView reloadData];
    [vc.tableView layoutIfNeeded];
    [vc viewDidLayoutSubviews];
    [vc viewDidAppear:NO];
    [vc.view layoutIfNeeded];

    check(player.fetchCount == 0, @"opening a disabled queue makes no fetch");
    check(stockViews(vc.tableView, vc.queueHeaderStackView), @"disabled queue leaves its table and stack stock");
    check(stockViews(unrelated, otherStack), @"disabled queue leaves unrelated views stock");
    check(!SGNativeQueueHistorySessionForTable(vc.tableView) && !SGNativeQueueHistorySessionForStack(vc.queueHeaderStackView),
          @"disabled queue associates no view sessions");
    vc.tableTopConstraint.active = NO;
    [defaults setBool:YES forKey:SGKeyPlayerQueueHistory];
    firePrefChange();
    check(stockViews(unrelated, otherStack) && stockViews(vc.tableView, vc.queueHeaderStackView),
          @"enabled preference alone does not install hooks before a valid queue pair exists");
    [vc.tableView addObserver:vc forKeyPath:@"tableHeaderViewSetCount" options:0 context:NULL];
    vc.tableTopConstraint.active = YES;
    [vc viewDidLayoutSubviews];
    check(!stockViews(unrelated, otherStack), @"eligible queue installs the lazy UIKit hooks");
    IMP hookedOffset = [unrelated methodForSelector:@selector(setContentOffset:)];
    checkUnrelatedViews(unrelated, otherStack);
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(vc, NO);
    check(session != nil, @"real Logos viewDidLoad attaches session lazily");
    check(session.isActive, @"activates via real Logos hooks when pref ON and history non-empty");
    check(vc.sawHeaderChange && vc.tableView.class == TrackingQueueTableView.class,
          @"live ON preserves the existing observation and reported table class");
    check(SGNativeQueueHistorySessionForTable(vc.tableView) == session, @"tags Spotify tableView");
    check(!hasNestedTableView(vc.view, vc.tableView), @"adds zero nested UITableView instances");
    check(vc.tableView.tableHeaderView != nil, @"installs tableHeaderView container");
    check(fabs(session.nowPlayingSlotHeight - 72.0) < 1.0, @"computes nowPlayingSlotHeight = 64 + 8 spacing");
    check(fabs(vc.tableTopConstraint.constant - (-72.0)) < 1.0, @"shifts tableTopConstraint up by nowPlayingSlotHeight");
    check(!vc.queueHeaderStackView.clipsToBounds, @"disables clipsToBounds on header stack while active");
    NSArray<UIView *> *siblings = vc.contentContainerView.subviews;
    check([siblings indexOfObjectIdenticalTo:vc.queueHeaderStackView] > [siblings indexOfObjectIdenticalTo:vc.tableView],
          @"orders header stack above tableView");
    CGFloat expectedHistoryH = SGNativeQueueHistoryHeaderHeight + 3.0 * SGNativeQueueHistoryRowHeight + SGNativeQueueHistoryDividerHeight;
    check(fabs(session.historyHeight - expectedHistoryH) < 1.0, @"historyHeight matches header + 3 rows + divider");
    check(fabs(vc.tableView.contentOffset.y - session.restOffset) < 1.0, @"places tableView at restOffset");
    check(CGAffineTransformIsIdentity(vc.currentTrackContainerView.transform), @"currentTrack transform is identity at rest");
    check(vc.currentTrackContainerView.layer.mask == nil, @"zero permanent offscreen GPU mask on currentTrack at rest");
    check(vc.tableView.contentInset.bottom >= 20.0, @"preserves baseline bottom contentInset");
    CGFloat maxReachable = vc.tableView.contentSize.height + vc.tableView.contentInset.bottom - vc.tableView.bounds.size.height;
    check(maxReachable >= session.restOffset - 1.0, @"pads bottom inset so restOffset is reachable with 2 upcoming rows");

    // 2. Real UITableView setContentOffset: / setContentOffset:animated: hooks + scrollsToTop while reading
    [vc.tableView setContentOffset:CGPointZero];
    check(fabs(vc.tableView.contentOffset.y - session.restOffset) < 1.0, @"real setContentOffset: hook remaps CGPointZero to restOffset");
    [vc.tableView setContentOffset:CGPointZero animated:YES];
    check(fabs(vc.tableView.contentOffset.y - session.restOffset) < 1.0, @"real setContentOffset:animated: hook remaps CGPointZero to restOffset");
    [vc.tableView setContentOffset:CGPointMake(0, session.restOffset - 120.0) animated:NO];
    CGPoint statusBarTop = [session remappedContentOffsetForTable:vc.tableView requestedOffset:CGPointZero animated:YES];
    check(fabs(statusBarTop.y) < 0.5, @"allows animated status-bar scrollsToTop while reading History");
    [vc.tableView setContentOffset:CGPointMake(0, session.restOffset) animated:NO];

    // 3. Ride, mask, VoiceOver hidden state, & hit-testing (via real UIStackView hook)
    SGNativeQueueHistoryContainerView *container = (SGNativeQueueHistoryContainerView *)vc.tableView.tableHeaderView;
    check(container.accessibilityElementsHidden, @"hides resting History container from VoiceOver");

    vc.tableView.contentOffset = CGPointMake(0, session.restOffset - 100.0);
    [vc scrollViewDidScroll:vc.tableView];
    check(!container.accessibilityElementsHidden, @"exposes History container to VoiceOver when pulled down");
    check(fabs(vc.currentTrackContainerView.transform.ty - 100.0) < 1.0, @"currentTrack rides down +100 pt mid-pull");
    check(vc.currentTrackContainerView.layer.mask == nil, @"skips clip mask while currentTrack is fully inside table bounds");
    check(vc.currentTrackContainerView.userInteractionEnabled, @"keeps currentTrack interactive when pulled down");
    check(!vc.currentTrackContainerView.accessibilityElementsHidden, @"keeps Now Playing accessible when pulled down");

    vc.tableView.contentOffset = CGPointMake(0, session.restOffset + 40.0);
    [vc scrollViewDidScroll:vc.tableView];
    check(fabs(vc.currentTrackContainerView.transform.ty - (-40.0)) < 1.0, @"currentTrack slides up -40 pt into Upcoming");
    check(vc.currentTrackContainerView.layer.mask != nil, @"installs vertical clip mask when currentTrack straddles table top");
    check(!vc.currentTrackContainerView.userInteractionEnabled, @"disables currentTrack interaction above rest");
    check(vc.currentTrackContainerView.accessibilityElementsHidden, @"hides clipped Now Playing from VoiceOver above rest");

    // 4. Sticky History header, fade-cut mask & fully cut-masked row cleanup
    vc.tableView.contentOffset = CGPointMake(0, 60.0);
    [vc scrollViewDidScroll:vc.tableView];
    check(session.pinnedHeaderView != nil && !session.pinnedHeaderView.hidden, @"pins History header while scrolled inside History");
    {
        NSArray<UIView *> *tableSubs = vc.tableView.subviews;
        NSUInteger pinIdx = [tableSubs indexOfObjectIdenticalTo:session.pinnedHeaderView];
        BOOL aboveContent = (pinIdx != NSNotFound);
        for (NSUInteger i = pinIdx + 1; i < tableSubs.count; i++) {
            NSString *clsName = NSStringFromClass(tableSubs[i].class);
            if (![clsName containsString:@"ScrollIndicator"] && ![clsName containsString:@"ScrollerImpContainerView"]) {
                aboveContent = NO;
                break;
            }
        }
        check(aboveContent, @"brings pinned header above all content subviews in tableView");
    }
    check(container.inlineHeader.alpha < 0.01, @"hides inline header while pinned header stands in");
    check(container.rowViews.firstObject.layer.mask != nil, @"applies fade-cut mask to row passing under pinned header");

    // Scroll row 0 completely above pinned header (hidden >= height + PinFade).
    vc.tableView.contentOffset = CGPointMake(0, 140.0);
    [vc scrollViewDidScroll:vc.tableView];
    check(container.rowViews.firstObject.layer.mask == nil, @"clears cut mask on fully scrolled-past row");
    check(container.rowViews.firstObject.alpha < 0.01, @"hides fully scrolled-past row (alpha == 0)");
    check(container.rowViews.firstObject.accessibilityElementsHidden, @"hides fully scrolled-past row from VoiceOver");

    vc.tableView.contentOffset = CGPointMake(0, session.restOffset);
    [vc scrollViewDidScroll:vc.tableView];
    check(session.pinnedHeaderView.hidden, @"hides pinned header back at rest");
    check(container.inlineHeader.alpha > 0.99, @"restores inline header alpha at rest");
    check(container.rowViews.firstObject.layer.mask == nil, @"clears cut mask back at rest");
    check(container.rowViews.firstObject.alpha > 0.99, @"restores row alpha back at rest");
    check(!container.rowViews.firstObject.accessibilityElementsHidden, @"restores row VoiceOver visibility back at rest");

    // 5. Real Logos hook firing for scrollViewWillEndDragging + superclass-preserving sg_installDelegateHook
    gBaseWillEndDraggingCalls = 0;
    gHapticPlays = 0;
    gHapticPrepares = 0;
    NSInteger beforeBeginDrag = gQueueWillBeginDragCalls;
    NSInteger beforeDidScroll = gQueueDidScrollCalls;
    [vc scrollViewWillBeginDragging:vc.tableView];
    check(gHapticPrepares == 1 && gQueueWillBeginDragCalls == beforeBeginDrag + 1,
          @"real scrollViewWillBeginDragging hook prepares detent haptic and invokes orig");
    [vc scrollViewDidScroll:vc.tableView];
    check(gQueueDidScrollCalls == beforeDidScroll + 1,
          @"real scrollViewDidScroll hook invokes orig");

    CGPoint target = CGPointMake(0, session.restOffset - 100.0);
    vc.tableView.contentOffset = target;
    [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointZero targetContentOffset:&target];
    check(gBaseWillEndDraggingCalls == 1, @"subclass hook preserves and calls FakeQueueBaseVC scrollViewWillEndDragging IMP");
    check(fabs(target.y - session.restOffset) < 1.0, @"pull < snap threshold snaps back to restOffset");
    check(vc.tableView.decelerationRate == UIScrollViewDecelerationRateFast, @"uses fast deceleration when snapped");

    target = CGPointMake(0, session.restOffset - 220.0);
    vc.tableView.contentOffset = target;
    [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointZero targetContentOffset:&target];
    check(fabs(target.y - session.historyOpenOffset) < 1.0, @"pull >= snap threshold snaps to historyOpenOffset");

    target = CGPointMake(0, session.restOffset + 30.0);
    vc.tableView.contentOffset = target;
    [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointMake(0, 0.2) targetContentOffset:&target];
    check(fabs(target.y - (session.restOffset + session.nowPlayingSlotHeight)) < 1.0, @"skips partial Now Playing slot scrolling into Upcoming");

    // Upcoming downward flick clamped to restOffset (never overshoots into History).
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset);
    [vc scrollViewWillBeginDragging:vc.tableView];
    target = CGPointMake(0, session.restOffset - 90.0);
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset + 40.0);
    [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointMake(0, -1.5) targetContentOffset:&target];
    check(fabs(target.y - session.restOffset) < 1.0, @"clamps downward flick from Upcoming to restOffset");

    // Standalone FakeQueueBaseVC instance MUST NOT run subclass hook.
    FakeQueueBaseVC *plainBase = [FakeQueueBaseVC new];
    gBaseWillEndDraggingCalls = 0;
    CGPoint baseTarget = CGPointMake(0, 123.0);
    [plainBase scrollViewWillEndDragging:vc.tableView withVelocity:CGPointZero targetContentOffset:&baseTarget];
    check(gBaseWillEndDraggingCalls == 1 && fabs(baseTarget.y - 123.0) < 0.1,
          @"FakeQueueBaseVC direct call skips subclass hook untouched");

    // 6. Real reorder delegate callbacks + autoscroll clamp + superclass IMP preservation
    gBaseWillBeginReorderCalls = 0;
    NSInteger fetchesBeforeReorder = player.fetchCount;
    NSIndexPath *idx0 = [NSIndexPath indexPathForRow:0 inSection:0];
    ((void (*)(id, SEL, UITableView *, NSIndexPath *))objc_msgSend)(vc, willBeginReorderSel, vc.tableView, idx0);
    check(session.isReordering && gBaseWillBeginReorderCalls == 1 && vc.superReordering,
          @"willBeginReordering hook sets isReordering and invokes superclass IMP");
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset - 80.0);
    [vc scrollViewDidScroll:vc.tableView];
    check(vc.tableView.contentOffset.y >= session.restOffset - 0.5,
          @"reorder drag autoscroll is clamped >= restOffset");
    ((void (*)(id, SEL, UITableView *, NSIndexPath *))objc_msgSend)(vc, didCancelReorderSel, vc.tableView, idx0);
    check(!session.isReordering, @"didCancelReordering clears isReordering");
    check(player.fetchCount == fetchesBeforeReorder, @"didCancelReordering does not trigger extra fetchQueue");
    ((void (*)(id, SEL, UITableView *, NSIndexPath *))objc_msgSend)(vc, willBeginReorderSel, vc.tableView, idx0);
    ((void (*)(id, SEL, UITableView *, NSIndexPath *))objc_msgSend)(vc, didEndReorderSel, vc.tableView, idx0);
    check(!session.isReordering && player.fetchCount > fetchesBeforeReorder,
          @"didEndReordering clears isReordering and triggers sync fetchQueue");

    // 7. Explicit badges, VoiceOver descriptors (Explicit / 19+ / empty title), RTL Clear button, & Increase Contrast
    check(container.rowViews.count == 3, @"renders 3 history row views");
    check(!container.rowViews[0].explicitBadgeView.hidden, @"shows explicit badge on explicit track");
    check([container.rowViews[0].explicitBadgeView.accessibilityIdentifier isEqualToString:@"retrine-native-queue-explicit-badge"],
          @"uses Retrine-owned explicit badge identifier");
    check([container.rowViews[0].accessibilityLabel containsString:@"Explicit"],
          @"includes Explicit descriptor in VoiceOver label");
    check(!container.rowViews[1].explicitBadgeView.hidden, @"shows 19+ badge on is_19_plus track");
    check([container.rowViews[1].accessibilityLabel containsString:@"19+"],
          @"includes 19+ descriptor in VoiceOver label");
    check(container.rowViews[2].explicitBadgeView.hidden, @"hides explicit badge on clean track");

    // Empty-title formatting (must NOT produce ", <artist>").
    SGNativeQueueHistoryRowView *probeRow = [SGNativeQueueHistoryRowView new];
    [probeRow configureWithTrack:h3 title:@"" artist:@"Solo Artist" explicitKind:SGNativeQueueExplicitNone playable:YES cover:nil];
    check([probeRow.accessibilityLabel isEqualToString:@"Solo Artist"],
          @"empty title formats VoiceOver label without leading comma");

    // RTL Clear button alignment.
    SGNativeQueueHistoryHeaderView *rtlHeader = [[SGNativeQueueHistoryHeaderView alloc] initWithFrame:CGRectMake(0, 0, 390, 44)];
    rtlHeader.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
    [window addSubview:rtlHeader];
    [rtlHeader updateTraitsIfNeeded];
    [rtlHeader setNeedsLayout];
    [rtlHeader layoutIfNeeded];
    [rtlHeader.clearButton setNeedsLayout];
    [rtlHeader.clearButton layoutIfNeeded];
    CGRect titleInHeader = [rtlHeader convertRect:rtlHeader.clearButton.titleLabel.bounds fromView:rtlHeader.clearButton.titleLabel];
    check(rtlHeader.clearButton.contentHorizontalAlignment == UIControlContentHorizontalAlignmentTrailing,
          @"Clear button uses trailing horizontal alignment");
    check(fabs(CGRectGetMinX(rtlHeader.clearButton.frame) - 16.0) < 1.0,
          @"RTL places Clear button on leading (left) margin");
    check(CGRectGetMinX(rtlHeader.titleLabel.frame) > CGRectGetMaxX(rtlHeader.clearButton.frame),
          @"RTL places History title to the right of Clear button");
    check(fabs(CGRectGetMinX(titleInHeader) - CGRectGetMinX(rtlHeader.clearButton.frame)) < 1.5,
          @"RTL Clear button titleLabel outer edge sits flush with button edge");
    [rtlHeader removeFromSuperview];

    // Increase Contrast colors.
    SGNativeQueueHistoryRowView *normalRow = [SGNativeQueueHistoryRowView new];
    SGNativeQueueHistoryRowView *contrastRow = [SGNativeQueueHistoryRowView new];
    [normalRow configureWithTrack:h1 title:@"T" artist:@"A" explicitKind:SGNativeQueueExplicitE playable:YES cover:nil];
    [contrastRow configureWithTrack:h1 title:@"T" artist:@"A" explicitKind:SGNativeQueueExplicitE playable:YES cover:nil];
    contrastRow.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
    [contrastRow updateTraitsIfNeeded];
    [contrastRow refreshForContentSizeCategory];
    CGFloat normWhite = 0, highWhite = 0;
    [normalRow.artistLabel.textColor getRed:&normWhite green:NULL blue:NULL alpha:NULL];
    [contrastRow.artistLabel.textColor getRed:&highWhite green:NULL blue:NULL alpha:NULL];
    check(highWhite > normWhite + 0.05, @"Increase Contrast brightens secondary artist text color");

    [defaults setBool:YES forKey:SGKeyHideExplicit];
    firePrefChange();
    check(container.rowViews[0].explicitBadgeView.hidden && container.rowViews[1].explicitBadgeView.hidden,
          @"live-hides explicit badges when SGKeyHideExplicit toggles ON");
    [defaults setBool:NO forKey:SGKeyHideExplicit];
    firePrefChange();

    NSArray<UIAccessibilityCustomAction *> *voActions = container.rowViews[0].accessibilityCustomActions;
    check(voActions.count >= 4, @"exposes VoiceOver custom actions for Add/Album/Artist/Share");
    BOOL hasMenuInteraction = NO;
    for (id<UIInteraction> inter in container.rowViews[0].interactions) {
        if ([inter isKindOfClass:UIContextMenuInteraction.class]) hasMenuInteraction = YES;
    }
    check(hasMenuInteraction, @"attaches UIContextMenuInteraction to history rows");

    // 8. Tap-to-replay & real didSelectRowAtIndexPath hook
    vc.tableView.contentOffset = CGPointMake(0, session.historyOpenOffset);
    [session handleTapTrack:h2];
    check(player.rewoundTo == h2, @"tapping History track replays it via skipToPreviousTrackWithOptions:track:");
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    check(!tracker.carrying && !session.returning, @"dispatch alone does not move or carry History");
    FakeTask *failed = player.lastCommand;
    check(failed.rejection != nil, @"replay listens for SPTask failures");
    failed.rejection([NSError errorWithDomain:@"queue" code:1 userInfo:nil]);
    __block BOOL delivered = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ delivered = YES; });
    check(waitForCondition(^BOOL{ return delivered; }, 2), @"receive queued playback rejection");
    state.track = h2;
    dispatchStateReport(state, NO);
    check(!tracker.carrying && !session.returning, @"unrelated Previous after an asynchronous rejection cannot commit the replay");
    state.track = now;
    [session handleTapTrack:h2];
    dispatchStateReport(state, NO);
    state.track = h2;
    dispatchStateReport(state, NO);
    check([tracker.carry isEqual:@[h1, h3, now]], @"replay carries the old history only when its target plays");
    [vc scrollViewDidEndScrollingAnimation:vc.tableView];
    state.track = now;

    gQueueDidSelectCalls = 0;
    [SGNativeQueueHistorySharedTracker() resetCarry];
    check(!SGNativeQueueHistorySharedTracker().isCarrying, @"carry reset cleanly before upcoming selection hook check");
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset - 50.0);
    [vc tableView:vc.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    check(gQueueDidSelectCalls == 1 && !tracker.carrying && !session.returning, @"unconfirmed selection calls Spotify without committing");
    state.track = h1;
    dispatchStateReport(state, NO);
    state.track = u2;
    dispatchStateReport(state, NO);
    check(!tracker.carrying && [[tracker updateWithPast:@[u1] current:u2 holdEmpty:NO] isEqual:@[u1]],
          @"another song invalidates the pick even if the target plays later");
    state.track = now;
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];
    [vc tableView:vc.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    state.track = u2;
    dispatchStateReport(state, NO);
    check([tracker.carry isEqual:@[h1,h2,h3,now]], @"an actual landing carries exactly the displayed history");
    [vc scrollViewDidEndScrollingAnimation:vc.tableView];
    [tracker resetCarry];
    check([[tracker updateWithPast:@[now,u1] current:u2 holdEmpty:NO] isEqual:@[now]],
          @"confirmed upcoming pick hides skipped songs even after carry ends");
    state.track = now;
    [tracker reset];
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];

    // 9. _lastFetchedUpcoming delimiter filter, context switch clear, OOB/negative bounds, SGDJQueueDidSelectTrackNotification
    snap.nextTracks = @[makeDelimiter(), u1, makeDelimiter(), u2];
    snap.revision = state.queueRevision = @"queue-2";
    state.future = @[u1];
    state.contextURI = [NSURL URLWithString:[@"spotify:playlist:" stringByAppendingString:pad22(@"pl2")]];
    [session refreshNow];
    NSArray<SPTPlayerTrack *> *filteredUpcoming = [session currentUpcomingTracks];
    check(filteredUpcoming.count == 2 && filteredUpcoming[0] == u1 && filteredUpcoming[1] == u2,
          @"_lastFetchedUpcoming filters spotify:delimiter entries");

    // Context switch clears cached upcoming when fetch is deferred.
    player.deferFetch = YES;
    state.queueRevision = nil;
    state.contextURI = [NSURL URLWithString:[@"spotify:playlist:" stringByAppendingString:pad22(@"pl3")]];
    state.future = @[u2];
    [session refreshNow];
    check([session currentUpcomingTracks].count == 1 && [session currentUpcomingTracks][0] == u2,
          @"context switch clears stale _lastFetchedUpcoming");
    [player flushPendingFetches];
    pumpMainRunLoop(0.05);
    player.deferFetch = NO;
    state.future = @[u1, u2];
    snap.nextTracks = @[u1, u2];
    [session refreshNow];

    // OOB section & negative row bounds safety.
    [session prepareUpcomingSelectionInTable:vc.tableView atIndexPath:[NSIndexPath indexPathForRow:0 inSection:5]];
    [session prepareUpcomingSelectionInTable:vc.tableView atIndexPath:[NSIndexPath indexPathForRow:-1 inSection:0]];
    check(!tracker.carrying && !session.returning, @"invalid indices do not commit a selection");

    FakeTrack *midA = makeTrack(@"midA", @"Middle A", @"Artist", nil);
    FakeTrack *midB = makeTrack(@"midB", @"Middle B", @"Artist", nil);
    state.future = snap.nextTracks = @[u1, midA, midB, u2];
    [session refreshNow];
    vc.upcoming = state.future = @[u1, midB, midA, u2];
    [vc.tableView reloadData];
    check([[session currentUpcomingTracks] isEqual:state.future], @"nil revision never reuses a changed middle order");
    [vc tableView:vc.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    state.track = midA;
    dispatchStateReport(state, NO);
    check(tracker.carrying, @"upcoming tap uses the live middle occurrence");
    [tracker resetCarry];
    check([[tracker updateWithPast:@[u1,midB,u2] current:midA holdEmpty:NO] isEqual:@[u2]],
          @"only the live prefix was skipped");
    [vc scrollViewDidEndScrollingAnimation:vc.tableView];
    state.track = now;
    [tracker reset];
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];
    player.rejectNext = YES;
    [session handleTapTrack:midA];
    player.rejectNext = NO;
    state.track = midA;
    dispatchStateReport(state, NO);
    check(!tracker.carrying && !session.returning && [[tracker updateWithPast:@[u1,midB] current:midA holdEmpty:NO] isEqual:@[u1,midB]],
          @"failed forward command leaves no hidden keys or pending replay");
    state.track = now;
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];
    [session handleTapTrack:midA];
    check(player.skippedTo == midA && !tracker.carrying, @"replay skips to the live occurrence without committing early");
    state.track = midB;
    dispatchStateReport(state, NO);
    check(!tracker.carrying && [[tracker updateWithPast:@[u1] current:midB holdEmpty:NO] isEqual:@[u1]],
          @"forward replay that never lands does not hide its prefix");
    state.track = now;
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];
    [session handleTapTrack:midA];
    state.track = midA;
    dispatchStateReport(state, NO);
    check(tracker.carrying, @"a landed forward replay is accepted");
    [vc scrollViewDidEndScrollingAnimation:vc.tableView];
    [tracker resetCarry];
    check([[tracker updateWithPast:@[u1,midB,u2] current:midA holdEmpty:NO] isEqual:@[u2]],
          @"replaying from History hides the live middle prefix, not the fetched prefix");
    [tracker reset];
    state.track = now;
    vc.upcoming = state.future = snap.nextTracks = @[u1,u2];
    [vc.tableView reloadData];
    [session refreshNow];

    gDJActive = YES;
    NSArray *beforeDJ = tracker.tracks, *pastBeforeDJ = tracker.rawPast;
    [vc tableView:vc.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    check(tracker.tracks == beforeDJ && tracker.rawPast == pastBeforeDJ && !tracker.carry && !session.returning,
          @"a rejected DJ tap leaves the tracker and scroll state untouched");
    state.track = u2;
    dispatchStateReport(state, NO);
    check(!tracker.carrying && [[tracker updateWithPast:@[u1] current:u2 holdEmpty:NO] isEqual:@[u1]],
          @"rejected DJ tap did not arm a physical selection");
    state.track = now;
    [tracker updateWithPast:state.reverse current:now holdEmpty:NO];
    state.track = u2;
    [NSNotificationCenter.defaultCenter postNotificationName:SGDJQueueDidSelectTrackNotification
                                                      object:vc
                                                    userInfo:@{
        SGDJQueueSelectedTrackKey: u2,
        SGDJQueueSkippedTracksKey: @[u1],
        SGDJQueuePreviousTrackKey: now,
    }];
    state.track = now;
    gDJActive = NO;
    check([tracker.carry isEqual:@[h1,h2,h3,now]], @"accepted DJ pick carries the selected queue's history");
    [vc scrollViewDidEndScrollingAnimation:vc.tableView];

    // 10. Edit mode via REAL tableView layoutSubviews hook + hidden hook
    check(vc.tableView.isEditing, @"Spotify queue table keeps tableView.editing = YES for reorder grips");
    UIView *closeEdit = [UIView new];
    closeEdit.accessibilityIdentifier = @"queue-close-edit-button";
    [vc.queueHeaderView addSubview:closeEdit];
    [vc.tableView layoutSubviews];
    check(!session.isActive, @"deactivates via real tableView layoutSubviews hook when queue-close-edit-button appears");
    check(vc.tableView.tableHeaderView == nil, @"removes tableHeaderView in edit mode");
    check(fabs(vc.tableTopConstraint.constant) < 0.5, @"restores tableTopConstraint in edit mode");
    check(vc.queueHeaderStackView.clipsToBounds, @"restores header stack clipsToBounds in edit mode");
    check(CGAffineTransformIsIdentity(vc.currentTrackContainerView.transform), @"restores currentTrack transform in edit mode");
    check(vc.currentTrackContainerView.layer.mask == nil, @"removes currentTrack mask in edit mode");
    check(vc.currentTrackContainerView.userInteractionEnabled, @"restores currentTrack interaction in edit mode");
    [closeEdit removeFromSuperview];
    [vc.tableView layoutSubviews];
    check(session.isActive, @"re-activates via real tableView layoutSubviews hook after exiting edit mode");
    check(fabs(vc.tableTopConstraint.constant - (-72.0)) < 1.0, @"re-shifts tableTopConstraint after exiting edit mode");

    TrackingQueueTableView *peer = [TrackingQueueTableView new];
    [peer addObserver:vc forKeyPath:@"hidden" options:NSKeyValueObservingOptionNew context:NULL];
    peer.hidden = YES;
    check(vc.hiddenChanges == 1 && vc.lastHidden, @"a peer using the same notifying class still delivers KVO");
    check(session.isActive && !SGNativeQueueHistorySessionForTable(peer), @"peer visibility never changes queue state");
    [peer removeObserver:vc forKeyPath:@"hidden"];
    [vc.tableView addObserver:vc forKeyPath:@"hidden" options:NSKeyValueObservingOptionNew context:NULL];
    vc.tableView.hidden = YES;
    check(vc.hiddenChanges == 2 && vc.lastHidden, @"queue observer added after activation receives the hide");
    check(!session.isActive, @"real setHidden: hook deactivates when tableView is hidden");
    vc.tableView.hidden = NO;
    check(vc.hiddenChanges == 3 && !vc.lastHidden, @"queue observer receives the unhide exactly once");
    [vc.tableView removeObserver:vc forKeyPath:@"hidden"];
    check(session.isActive, @"real setHidden: hook re-activates when tableView becomes visible again");
    check(fabs(vc.tableTopConstraint.constant - (-72.0)) < 1.0, @"re-shifts tableTopConstraint after table unhide");

    // 11. Real UIStackView hitTest:withEvent: hook
    UIButton *headerBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    headerBtn.frame = CGRectMake(300, 0, 60, 44);
    [vc.queueHeaderView addSubview:headerBtn];
    UIButton *playBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    playBtn.frame = CGRectMake(320, 10, 44, 44);
    [vc.currentTrackContainerView addSubview:playBtn];
    [vc.view layoutIfNeeded];

    vc.tableView.contentOffset = CGPointMake(0, session.restOffset - 100.0);
    [vc scrollViewDidScroll:vc.tableView];
    CGPoint playInStack = [vc.queueHeaderStackView convertPoint:CGPointMake(CGRectGetMidX(playBtn.bounds), CGRectGetMidY(playBtn.bounds)) fromView:playBtn];
    UIView *midPullHit = [vc.queueHeaderStackView hitTest:playInStack withEvent:nil];
    check(midPullHit == playBtn, @"real UIStackView hitTest hook keeps translated Now Playing button tappable mid-pull");

    vc.tableView.contentOffset = CGPointMake(0, session.restOffset + 40.0);
    [vc scrollViewDidScroll:vc.tableView];
    CGPoint headerInStack = [vc.queueHeaderStackView convertPoint:CGPointMake(CGRectGetMidX(headerBtn.bounds), CGRectGetMidY(headerBtn.bounds)) fromView:headerBtn];
    UIView *bleedHit = [vc.queueHeaderStackView hitTest:headerInStack withEvent:nil];
    check(bleedHit == headerBtn, @"real UIStackView hitTest hook blocks clipped bleed above tableView");
    [headerBtn removeFromSuperview];
    [playBtn removeFromSuperview];

    // 12. _baseBottomInset NOT zeroed when Spotify resets contentInset.bottom
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset);
    [vc scrollViewDidScroll:vc.tableView];
    UIEdgeInsets resetInset = vc.tableView.contentInset;
    resetInset.bottom = 20.0; // Spotify resets back to baseline without our pad.
    vc.tableView.contentInset = resetInset;
    [vc.tableView layoutSubviews];
    CGFloat paddedAgain = vc.tableView.contentInset.bottom;
    check(paddedAgain >= 20.0, @"re-pads cleanly after Spotify resets contentInset.bottom");

    // 13. Live preference toggle OFF -> full restore (pinned header removed, decelerationRate Normal, interaction restored)
    vc.tableView.contentOffset = CGPointMake(0, 60.0);
    [vc scrollViewDidScroll:vc.tableView]; // Ensure pinnedHeaderView is attached to tableView.subviews
    UIView *pinnedBeforeOff = session.pinnedHeaderView;
    check(pinnedBeforeOff.superview == vc.tableView, @"pinned header attached before deactivate");

    CGFloat offsetBeforeDeactivate = session.restOffset + 200.0;
    CGFloat historyBeforeDeactivate = session.historyHeight;
    vc.tableView.contentOffset = CGPointMake(0, offsetBeforeDeactivate);
    [vc scrollViewDidScroll:vc.tableView];
    vc.sawHeaderChange = NO;
    [defaults setBool:NO forKey:SGKeyPlayerQueueHistory];
    firePrefChange();
    check(!session.isActive, @"deactivates live when SGKeyPlayerQueueHistory toggles OFF");
    check(!SGNativeQueueHistorySessionForTable(vc.tableView) &&
          !SGNativeQueueHistorySessionForStack(vc.queueHeaderStackView), @"OFF detaches both views");
    check(vc.sawHeaderChange && vc.hiddenChanges == 3, @"OFF preserves only the remaining observer");
    check([unrelated methodForSelector:@selector(setContentOffset:)] == hookedOffset, @"OFF leaves UIKit hooks installed");
    checkUnrelatedViews(unrelated, otherStack);
    [vc.tableView removeObserver:vc forKeyPath:@"tableHeaderViewSetCount"];
    check(vc.tableView.tableHeaderView == nil, @"clears tableHeaderView when toggled OFF");
    check(pinnedBeforeOff.superview == nil, @"removes _pinnedHeaderView from tableView.subviews on deactivate");
    check(vc.tableView.decelerationRate == UIScrollViewDecelerationRateNormal, @"restores decelerationRate to Normal on deactivate");
    check(vc.currentTrackContainerView.userInteractionEnabled, @"restores _originalCurrentTrackInteraction on deactivate");
    check(fabs(vc.tableTopConstraint.constant) < 0.5, @"restores tableTopConstraint when toggled OFF");
    check(fabs(vc.tableView.contentInset.bottom - 20.0) < 0.5, @"restores baseline bottom contentInset (not zeroed) when toggled OFF");
    check(fabs(vc.tableView.contentOffset.y - MAX(0.0, offsetBeforeDeactivate - historyBeforeDeactivate)) < 1.0,
          @"deactivating subtracts only history because the table moves down by the slot");

    // Feature OFF ignores upcoming selection & SGDJQueueDidSelectTrackNotification & performs ZERO fetchQueue calls.
    [SGNativeQueueHistorySharedTracker() resetCarry];
    [vc tableView:vc.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    [NSNotificationCenter.defaultCenter postNotificationName:SGDJQueueDidSelectTrackNotification
                                                      object:vc
                                                    userInfo:@{SGDJQueueSelectedTrackKey: u2}];
    pumpMainRunLoop(0.02);
    check(!SGNativeQueueHistorySharedTracker().isCarrying, @"ignores SGDJQueueDidSelectTrackNotification when feature OFF");
    NSInteger fetchesWhileOff = player.fetchCount;
    [vc viewWillAppear:NO];
    [vc viewDidAppear:NO];
    [vc viewDidLayoutSubviews];
    [session refreshNow];
    check(player.fetchCount == fetchesWhileOff, @"feature OFF triggers 0 fetchQueue:on: calls");

    [defaults setBool:YES forKey:SGKeyPlayerQueueHistory];
    firePrefChange();
    check(session.isActive && SGNativeQueueHistorySessionForTable(vc.tableView) == session &&
          SGNativeQueueHistorySessionForStack(vc.queueHeaderStackView) == session &&
          [unrelated methodForSelector:@selector(setContentOffset:)] == hookedOffset,
          @"ON reattaches the open queue without reinstalling the hooks");
    checkUnrelatedViews(unrelated, otherStack);

    // 14. 10-track sheet expansion (460 -> 844), 1- & 2-track slow drag snap, 10-track gentle upward flick
    NSArray<FakeTrack *> *tenTracks = makeHistoryTracks(10);
    state.track = makeTrack(@"now10", @"Now Ten", @"Artist N10", nil);
    state.reverse = tenTracks;
    snap.prevTracks = tenTracks;
    snap.track = state.track;
    [SGNativeQueueHistorySharedTracker() resetCarry];
    [session refreshNow];

    vc.view.frame = CGRectMake(0, 0, 390, 460);
    [vc.view layoutIfNeeded];
    [vc viewDidLayoutSubviews];
    [vc.tableView setContentOffset:CGPointMake(0, session.restOffset) animated:NO];
    [vc viewDidLayoutSubviews];

    vc.view.frame = CGRectMake(0, 0, 390, 844);
    [vc.view layoutIfNeeded];
    [vc viewDidLayoutSubviews];
    check(fabs(vc.tableView.contentOffset.y - session.restOffset) < 1.5,
          @"sheet expansion 460->844 with 10 History + 2 Upcoming stays at restOffset");
    check(CGAffineTransformIsIdentity(vc.currentTrackContainerView.transform),
          @"sheet expansion 460->844 keeps nowPlayingShift == 0");

    // 10-track gentle upward flick (t + height < rest) must NOT close-slam to restOffset.
    vc.tableView.contentOffset = CGPointMake(0, session.historyOpenOffset);
    [vc scrollViewWillBeginDragging:vc.tableView];
    CGPoint gentleTarget = CGPointMake(0, session.historyOpenOffset + 40.0);
    vc.tableView.contentOffset = CGPointMake(0, session.historyOpenOffset + 20.0);
    [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointMake(0, 0.3) targetContentOffset:&gentleTarget];
    check(gentleTarget.y < session.restOffset - 10.0,
          @"10-track gentle upward flick does not close-slam to restOffset");

    // 1-track and 2-track slow drag snap (no 200pt deadlock).
    for (NSUInteger count = 1; count <= 2; count++) {
        NSArray<FakeTrack *> *few = makeHistoryTracks(count);
        state.track = makeTrack([NSString stringWithFormat:@"now%lu", (unsigned long)count], @"Now Few", @"Artist", nil);
        state.reverse = few;
        snap.prevTracks = few;
        snap.track = state.track;
        [SGNativeQueueHistorySharedTracker() reset];
        [session refreshNow];
        CGFloat rest = session.restOffset;
        CGFloat open = session.historyOpenOffset;
        CGFloat dragDist = (rest - open) * 0.6;
        vc.tableView.contentOffset = CGPointMake(0, rest);
        [vc scrollViewWillBeginDragging:vc.tableView];
        CGPoint fewTarget = CGPointMake(0, rest - dragDist);
        vc.tableView.contentOffset = fewTarget;
        [vc scrollViewWillEndDragging:vc.tableView withVelocity:CGPointZero targetContentOffset:&fewTarget];
        check(fabs(fewTarget.y - open) < 1.0,
              [NSString stringWithFormat:@"%lu-track slow drag snaps open (no 200pt deadlock)", (unsigned long)count]);
    }

    // Restore 3 tracks for subsequent checks.
    state.track = now;
    state.reverse = @[h1, h2, h3];
    snap.prevTracks = @[h1, h2, h3];
    snap.track = now;
    [SGNativeQueueHistorySharedTracker() reset];
    [session refreshNow];

    // 15. Empty History single-fetch guard (no fetchQueue:on: loop across repeated layouts)
    SGNativeQueueHistoryResetForTesting();
    state.reverse = @[];
    snap.prevTracks = @[];
    player.fetchCount = 0;
    [session refreshNow];
    [vc viewDidLayoutSubviews];
    [vc viewDidLayoutSubviews];
    [session refreshNow];
    check(player.fetchCount == 1, @"empty History performs single fetchQueue:on: across repeated layouts");

    snap.track = u2;
    state.queueRevision = @"mismatch";
    [session refreshNow];
    [vc.tableView layoutSubviews];
    [vc viewDidLayoutSubviews];
    [session refreshNow];
    check(player.fetchCount == 2 && !session.isActive, @"mismatched snapshot completes one read for an empty report");
    snap.track = now;
    state.queueRevision = nil;
    dispatchStateReport(state, NO);
    [vc.tableView layoutSubviews];
    check(player.fetchCount == 3, @"a new report after a mismatched snapshot gets one fresh read");

    FakeTrack *malformed = makeTrack(@"malformed", @"", @"", @{@"album_title": @"Fallback Show"});
    malformed.URI = [NSURL URLWithString:[@"spotify:episode:" stringByAppendingString:pad22(@"malformed")]];
    malformed.trackTitle = (id)NSNull.null;
    malformed.artistName = (id)@42;
    state.reverse = snap.prevTracks = @[malformed];
    [session refreshNow];
    SGNativeQueueHistoryRowView *fallbackRow = [(SGNativeQueueHistoryContainerView *)vc.tableView.tableHeaderView rowViews].firstObject;
    check(fallbackRow.track == malformed && !fallbackRow.titleLabel.text.length &&
          [fallbackRow.artistLabel.text isEqual:@"Fallback Show"], @"non-string title and artist render the empty title and show-name fallback");

    // Restore 3 tracks.
    state.reverse = @[h1, h2, h3];
    snap.prevTracks = @[h1, h2, h3];
    [SGNativeQueueHistorySharedTracker() reset];
    [session refreshNow];

    // 16. Missing/inactive _tableTopConstraint fails closed & inactive top constant NOT clobbered
    _TtC14Queue_ViewImpl19QueueViewController *noTopVC = [_TtC14Queue_ViewImpl19QueueViewController new];
    noTopVC.skipTopConstraintOnLoad = YES;
    noTopVC.upcoming = @[u1, u2];
    noTopVC.view.frame = CGRectMake(0, 0, 390, 844);
    noTopVC.tableTopConstraint.constant = 17.0;
    [noTopVC viewWillAppear:NO];
    [noTopVC.view layoutIfNeeded];
    [noTopVC viewDidLayoutSubviews];
    SGNativeQueueHistorySession *noTopSession = SGNativeQueueHistorySessionForController(noTopVC, NO);
    check(!noTopSession.isActive && noTopVC.currentTrackContainerView.layer.mask == nil,
          @"missing/inactive _tableTopConstraint fails closed with Now Playing unmasked");
    noTopVC.tableTopConstraint.constant = 23.0;
    [noTopSession deactivateRestoringOffset:YES];
    check(fabs(noTopVC.tableTopConstraint.constant - 23.0) < 0.1,
          @"deactivate does not clobber inactive _tableTopConstraint constant");

    // 17. Multi-session holdEmpty protection + non-authoritative playerStateDidReport:
    vc.tableView.contentOffset = CGPointMake(0, session.restOffset - 60.0);
    [vc scrollViewDidScroll:vc.tableView];
    check([session isHoldingEmptyHistory], @"pulled-open visible session reports holding empty history");

    FakeState *emptyState = [FakeState new];
    emptyState.track = now;
    emptyState.reverse = @[];
    emptyState.future = @[u1, u2];
    emptyState.contextURI = state.contextURI;
    dispatchStateReport(emptyState, NO);
    check(SGNativeQueueHistorySharedTracker().tracks.count == 3,
          @"non-authoritative playerStateDidReport: does not wipe displayed history");
    dispatchStateReport(emptyState, YES);
    check(SGNativeQueueHistorySharedTracker().tracks.count == 3,
          @"multi-session holdEmpty preserves history on authoritative empty report");

    // 18. clearHistory from pulled-down offset (survives mid-glide refresh, settles inactive)
    [session clearHistory];
    check(SGNativeQueueHistorySharedTracker().tracks.count == 0, @"empties tracker history on clearHistory");
    if (session.isReturning) {
        // Simulate mid-glide authoritative refresh while clearing return animation runs.
        dispatchStateReport(state, YES);
        check(SGNativeQueueHistorySharedTracker().tracks.count == 0,
              @"clearHistory mid-glide survives authoritative refresh");
        [vc scrollViewDidEndScrollingAnimation:vc.tableView];
    }
    check(!session.isActive, @"collapses cleanly after clearHistory finishes");

    // 19. SGAccountDidChange resets tracker and deactivates active session
    state.track = makeTrack(@"acct0", @"Acct Song", @"Artist", nil);
    state.reverse = @[h1, h2, h3];
    snap.track = state.track;
    snap.prevTracks = @[h1, h2, h3];
    [SGNativeQueueHistorySharedTracker() reset];
    [session refreshNow];
    check(session.isActive, @"re-activates before account switch test");
    gActiveState = nil;
    player.snapshot = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:@"SGAccountDidChange" object:nil];
    check(!session.isActive && SGNativeQueueHistorySharedTracker().tracks.count == 0,
          @"SGAccountDidChange resets tracker and deactivates active session immediately");
    pumpMainRunLoop(0.03);
    check(!session.isActive && SGNativeQueueHistorySharedTracker().tracks.count == 0,
          @"SGAccountDidChange stays deactivated after layout pass");
    gActiveState = state;
    player.snapshot = snap;

    // 20. Per-session media cancel isolation + real ImageIO decode + reappear reloading placeholder cover
    SGNativeQueueHistoryMediaStore *media = SGNativeQueueHistoryMediaStore.sharedStore;
    [media resetForTesting];
    NSURL *tmpCoverURL = writeTempPNG(@"nqh-test-cover.png", UIColor.systemGreenColor, CGSizeMake(96, 96));
    FakeTrack *coverTrack = makeTrack(@"cv1", @"Cover Song", @"Cover Artist", @{
        @"album_uri": [@"spotify:album:" stringByAppendingString:pad22(@"alb9")],
        @"artist_uri": [@"spotify:artist:" stringByAppendingString:pad22(@"art9")],
    });
    gArtworkFileURLs[SGURIString(coverTrack.URI)] = tmpCoverURL;

    NSObject *tokenA = [NSObject new];
    NSObject *tokenB = [NSObject new];
    __block BOOL tokenAFired = NO;
    __block UIImage *tokenBImage = nil;
    [media loadCoverForTrack:coverTrack sideInPx:96 token:tokenA completion:^(UIImage *image) {
        (void)image;
        tokenAFired = YES;
    }];
    [media loadCoverForTrack:coverTrack sideInPx:96 token:tokenB completion:^(UIImage *image) {
        tokenBImage = image;
    }];
    [media cancelLoadsForToken:tokenA];
    waitForCondition(^BOOL{ return tokenBImage != nil; }, 2.0);
    check(!tokenAFired && tokenBImage != nil,
          @"cancelLoadsForToken: isolates cancellation without blocking sibling token");

    // Reappear reloads placeholder cover.
    [media resetForTesting];
    state.track = now;
    state.reverse = @[coverTrack];
    snap.prevTracks = @[coverTrack];
    snap.track = now;
    [SGNativeQueueHistorySharedTracker() reset];
    [session refreshNow];
    SGNativeQueueHistoryContainerView *coverContainer = (SGNativeQueueHistoryContainerView *)vc.tableView.tableHeaderView;
    [vc viewWillDisappear:NO];
    [vc viewDidDisappear:NO];
    [coverContainer.rowViews.firstObject setCoverImage:nil];
    UIImage *placeholder = coverContainer.rowViews.firstObject.coverView.image;
    [vc viewWillAppear:NO];
    waitForCondition(^BOOL{ return coverContainer.rowViews.firstObject.coverView.image != placeholder; }, 2.0);
    check(coverContainer.rowViews.firstObject.coverView.image != placeholder,
          @"viewWillAppear reloads placeholder cover image");

    // 21. Strict URI allowlists (menus/share + untrusted cover URLs)
    FakeTrack *badTrack = [FakeTrack new];
    badTrack.URI = [NSURL URLWithString:@"spotify:track:../../../etc/passwd"];
    badTrack.trackTitle = @"Bad Track";
    badTrack.artistName = @"Bad Artist";
    badTrack.metadata = @{
        @"album_uri": @"spotify:album:abc?foo=bar",
        @"artist_uri": @"spotify:artist:bad!char00000000000000",
    };
    NSString *badMenuTitles = actionTitlesJoined([session menuGroupsForTrack:badTrack sourceView:vc.view] ?: @[]);
    check(![badMenuTitles containsString:@"Go to Album"] &&
          ![badMenuTitles containsString:@"Go to Artist"] &&
          ![badMenuTitles containsString:@"Share"] &&
          ![badMenuTitles containsString:@"Add to Queue"],
          @"menu rejects malformed/traversal/query URIs");

    NSArray<NSString *> *untrustedCoverURLs = @[
        @"https://127.0.0.1/secret.png",
        @"https://i.scdn.co.evil.com/x.png",
        @"https://user:pass@i.scdn.co/x.png",
        @"https://i.scdn.co:8443/x.png",
        @"http://i.scdn.co/x.png",
        @"https://i.scdn.co./x.png",
    ];
    BOOL allUntrustedRejected = YES;
    for (NSString *badURL in untrustedCoverURLs) {
        FakeTrack *uTrack = makeTrack(@"uc1", @"Untrusted", @"Host", @{@"image_url": badURL});
        if ([media coverURLForTrack:uTrack isStoredCover:NULL] != nil) allUntrustedRejected = NO;
    }
    check(allUntrustedRejected, @"cover URL allowlist rejects https://127.0.0.1 and untrusted host variants");

    FakeTrack *trustedCoverTrack = makeTrack(@"tc1", @"Trusted", @"Host", @{
        @"image_url": @"https://i.scdn.co/image/ab67616d00001e020123456789abcdef01234567",
    });
    check([media coverURLForTrack:trustedCoverTrack isStoredCover:NULL] != nil,
          @"cover URL allowlist accepts valid https://i.scdn.co image URL");

    // 22. Real SGImageFraming save/has/get/render + MediaStore off-main framed cover rendering
    NSString *framedAlb = [@"spotify:album:" stringByAppendingString:pad22(@"frm1")];
    SGImageFraming wantedFraming = {0.25, 0.75, 1.5};
    BOOL saved = SGImageFramingSave(SGImageFramingAlbum, framedAlb, wantedFraming);
    SGImageFraming loadedFraming = SGImageFramingGet(SGImageFramingAlbum, framedAlb);
    UIImage *rendered = SGImageFramingRender(tokenBImage, loadedFraming, CGSizeMake(64, 64));
    check(saved && SGImageFramingHas(SGImageFramingAlbum, framedAlb) &&
          fabs(loadedFraming.x - 0.25) < 0.001 && fabs(loadedFraming.scale - 1.5) < 0.001 &&
          rendered != nil && rendered.size.width == 64 && rendered.size.height == 64,
          @"real SGImageFraming save/has/get/render works with exact struct ABI");

    [media resetForTesting];
    FakeTrack *framedTrack = makeTrack(@"ft1", @"Framed", @"Artist", @{@"album_uri": framedAlb});
    gArtworkFileURLs[SGURIString(framedTrack.URI)] = tmpCoverURL;
    __block UIImage *framedCoverResult = nil;
    [media loadCoverForTrack:framedTrack sideInPx:96 token:tokenB completion:^(UIImage *image) {
        framedCoverResult = image;
    }];
    waitForCondition(^BOOL{ return framedCoverResult != nil; }, 2.0);
    check(framedCoverResult != nil && framedCoverResult.size.width == 96,
          @"MediaStore renders framed album cover using real SGImageFramingRender");
    SGImageFramingClear(SGImageFramingAlbum, @[framedAlb]);

    // 23. Real SGShowCover protobuf parsing (verifies linked SGShowCover.m ABI)
    uint8_t fileBytes[20];
    for (int i = 0; i < 20; i++) fileBytes[i] = (uint8_t)(i + 1);
    NSData *imgFileID = [NSData dataWithBytes:fileBytes length:sizeof(fileBytes)];
    NSData *imgMsg = SGPBSerialize(@[SGPBBytes(1, imgFileID), SGPBVarint(3, 600)]);
    NSData *groupMsg = SGPBSerialize(@[SGPBBytes(1, imgMsg)]);
    NSData *albumMsg = SGPBSerialize(@[SGPBBytes(17, groupMsg)]);
    NSData *trackMsg = SGPBSerialize(@[SGPBBytes(3, albumMsg)]);
    NSString *coverHex = SGTrackCoverIn(SGPBParse(trackMsg));
    check([coverHex isEqualToString:@"0102030405060708090a0b0c0d0e0f1011121314"],
          @"real SGShowCover SGTrackCoverIn parses TrackV4 cover id");

    // 24. Regression tests for live-verified scroll, mask, cut-clear, post-tap rest, slottedHeaderView,
    //     tableHeaderView height drift, and placeholder preservation bugs.
    {
        SGNativeQueueHistoryResetForTesting();
        FakeTrack *r1 = makeTrack(@"r1", @"Reg 1", @"Artist", nil);
        FakeTrack *r2 = makeTrack(@"r2", @"Reg 2", @"Artist", nil);
        FakeTrack *r3 = makeTrack(@"r3", @"Reg 3", @"Artist", nil);
        FakeTrack *r4 = makeTrack(@"r4", @"Reg 4", @"Artist", nil);
        FakeTrack *rCur = makeTrack(@"rcur", @"Reg Current", @"Artist", nil);
        FakeTrack *rUp = makeTrack(@"rup", @"Reg Up", @"Artist", nil);
        FakeState *rState = [FakeState new];
        rState.track = rCur;
        rState.reverse = @[r1, r2, r3];
        rState.future = @[rUp];
        gActiveState = rState;
        FakeQueueSnapshot *rSnap = [FakeQueueSnapshot new];
        rSnap.track = rCur;
        rSnap.prevTracks = @[r1, r2, r3];
        rSnap.nextTracks = @[rUp];
        player.snapshot = rSnap;

        _TtC14Queue_ViewImpl19QueueViewController *rvc = [_TtC14Queue_ViewImpl19QueueViewController new];
        rvc.upcoming = @[rUp];
        window.rootViewController = rvc;
        rvc.view.frame = CGRectMake(0, 0, 390, 844);
        [rvc.view layoutIfNeeded];
        [rvc viewWillAppear:NO];
        [rvc viewDidAppear:NO];
        [rvc viewDidLayoutSubviews];
        SGNativeQueueHistorySession *rs = SGNativeQueueHistorySessionForController(rvc, NO);
        SGNativeQueueHistoryContainerView *rCont = (SGNativeQueueHistoryContainerView *)rvc.tableView.tableHeaderView;
        check(rs.isActive && rCont.rowViews.count == 3, @"regression VC activates with 3 history rows");

        // Bug #1: reaching top of History (0.0) or negative bounce while reading History must NOT teleport to rest
        [rvc.tableView setContentOffset:CGPointMake(0, rs.restOffset - 80.0) animated:NO];
        [rvc.tableView setContentOffset:CGPointZero];
        check(fabs(rvc.tableView.contentOffset.y) < 0.5,
              @"Bug #1: non-animated setContentOffset:CGPointZero while reading History does not teleport to rest");
        [rvc.tableView setContentOffset:CGPointMake(0, -24.0)];
        check(rvc.tableView.contentOffset.y < -20.0,
              @"Bug #1: negative rubber-band bounce at top of History does not teleport to rest");
        [rvc.tableView setContentOffset:CGPointMake(0, rs.restOffset) animated:NO];

        // Bug #2: scrolling Now Playing completely off the top or bottom must keep CGRectZero clip mask (never unmask)
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset + 220.0);
        [rvc scrollViewDidScroll:rvc.tableView];
        check(rvc.currentTrackContainerView.layer.mask != nil &&
              CGRectIsEmpty(rvc.currentTrackContainerView.layer.mask.frame),
              @"Bug #2: Now Playing scrolled completely above table top stays masked to CGRectZero");
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset - 900.0);
        [rvc scrollViewDidScroll:rvc.tableView];
        check(rvc.currentTrackContainerView.layer.mask != nil &&
              CGRectIsEmpty(rvc.currentTrackContainerView.layer.mask.frame),
              @"Bug #2: Now Playing pulled completely below table bottom stays masked to CGRectZero");
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset);
        [rvc scrollViewDidScroll:rvc.tableView];
        check(rvc.currentTrackContainerView.layer.mask == nil,
              @"Bug #2: Now Playing removes clip mask again once back fully inside table bounds");

        // Bug #3: scrolling ALL history rows completely past cutInViewport before unpinning must restore alpha == 1
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset - 4.0);
        [rvc scrollViewDidScroll:rvc.tableView];
        BOOL allHidden = YES;
        for (SGNativeQueueHistoryRowView *row in rCont.rowViews) {
            if (row.alpha > 0.01) allHidden = NO;
        }
        check(allHidden, @"Bug #3: all rows hide when scrolled completely past pinned header");
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset);
        [rvc scrollViewDidScroll:rvc.tableView];
        BOOL allRestored = YES;
        for (SGNativeQueueHistoryRowView *row in rCont.rowViews) {
            if (row.alpha < 0.99 || row.accessibilityElementsHidden) allRestored = NO;
        }
        check(allRestored, @"Bug #3: unpinning restores alpha and a11y on every row even when all rows were hidden");

        // Bug #4: post-tap restOffset settles onto newRest when History grows/shrinks during animated return
        rvc.tableView.contentOffset = CGPointMake(0, rs.restOffset + 80.0);
        [rvc.tableView setContentOffset:CGPointZero animated:YES];
        check(rs.isReturning, @"Bug #4: remapped animated scroll-to-top from Upcoming arms returning state");
        FakeState *grownState = [FakeState new];
        grownState.track = rUp;
        grownState.reverse = @[r1, r2, r3, r4];
        grownState.future = @[];
        gActiveState = grownState;
        FakeQueueSnapshot *grownSnap = [FakeQueueSnapshot new];
        grownSnap.track = rUp;
        grownSnap.prevTracks = @[r1, r2, r3, r4];
        grownSnap.nextTracks = @[];
        player.snapshot = grownSnap;
        [SGNativeQueueHistorySharedTracker() updateWithPast:grownState.reverse current:rUp holdEmpty:NO];
        [rs scrollViewDidEndScrollingAnimation:rvc.tableView];
        check(!rs.isReturning && rCont.rowViews.count == 4 &&
              fabs(rvc.tableView.contentOffset.y - rs.restOffset) < 1.0,
              @"Bug #4: endReturning settles cleanly onto new restOffset after History grows mid-animation");

        // Bug #5: slottedHeaderView inserted at index 0 shifts arrangedSubviews without losing currentTrackContainerView
        UIView *slotted = [UIView new];
        slotted.translatesAutoresizingMaskIntoConstraints = NO;
        [slotted.heightAnchor constraintEqualToConstant:32.0].active = YES;
        [rvc.queueHeaderStackView insertArrangedSubview:slotted atIndex:0];
        [rvc.view layoutIfNeeded];
        [rvc viewDidLayoutSubviews];
        check(rs.currentTrackContainerView == rvc.currentTrackContainerView &&
              rs.queueHeaderView == rvc.queueHeaderView,
              @"Bug #5: inserting slottedHeaderView at index 0 keeps currentTrackContainerView and queueHeaderView bound");

        // Bug #6: pre-mutated _containerView totalHeight behind tableView still reassigns tableHeaderView
        CGFloat beforeH = rCont.totalHeight;
        CGFloat beforeSlotH = rCont.nowPlayingSlotHeight;
        NSLayoutConstraint *curHeightConstraint = nil;
        for (NSLayoutConstraint *c in rvc.currentTrackContainerView.constraints) {
            if (c.firstAttribute == NSLayoutAttributeHeight && c.secondItem == nil) {
                curHeightConstraint = c;
                break;
            }
        }
        curHeightConstraint.constant = beforeSlotH + 24.0;
        [rvc.view layoutIfNeeded];
        [rCont configureWithRowCount:rCont.rowViews.count nowPlayingSlotHeight:beforeSlotH + 24.0 width:rCont.bounds.size.width];
        check(rCont.totalHeight > beforeH + 20.0, @"Bug #6 setup: container mutated height behind tableView");
        NSUInteger headerSetsBefore = rvc.tableView.tableHeaderViewSetCount;
        [rvc viewDidLayoutSubviews];
        check(rvc.tableView.tableHeaderViewSetCount > headerSetsBefore &&
              fabs(rvc.tableView.tableHeaderView.frame.size.height - rCont.totalHeight) < 1.0,
              @"Bug #6: layout pass detects committed header height drift and reassigns tableHeaderView");
        curHeightConstraint.constant = beforeSlotH;
        [rvc.view layoutIfNeeded];
        [rvc viewDidLayoutSubviews];

        // Bug #7: placeholder row preserves usesPlaceholder == YES when cover is nil
        SGNativeQueueHistoryRowView *phRow = [SGNativeQueueHistoryRowView new];
        [phRow configureWithTrack:r1 title:@"T" artist:@"A" explicitKind:SGNativeQueueExplicitNone playable:YES cover:nil];
        check(phRow.usesPlaceholder, @"Bug #7: row with nil cover preserves usesPlaceholder == YES");
        [phRow configureWithTrack:r1 title:@"T2" artist:@"A2" explicitKind:SGNativeQueueExplicitNone playable:YES cover:phRow.usesPlaceholder ? nil : phRow.coverView.image];
        check(phRow.usesPlaceholder, @"Bug #7: metadata refresh with no fetched cover keeps usesPlaceholder == YES");

        // Review regression #4: stale _lastFetchedUpcoming is invalidated when queue mutates under same track
        FakeTrack *qA = makeTrack(@"qa", @"Queue A", @"Artist QA", nil);
        FakeTrack *qB = makeTrack(@"qb", @"Queue B", @"Artist QB", nil);
        FakeState *qState = [FakeState new];
        qState.track = rCur;
        qState.reverse = @[r1, r2];
        qState.future = @[qA, qB];
        qState.contextURI = [NSURL URLWithString:[@"spotify:playlist:" stringByAppendingString:pad22(@"qmut")]];
        gActiveState = qState;
        FakeQueueSnapshot *qSnap = [FakeQueueSnapshot new];
        qSnap.track = rCur;
        qSnap.prevTracks = @[r1, r2];
        qSnap.nextTracks = @[qA, qB];
        player.snapshot = qSnap;
        [rs refreshNow];
        check([rs currentUpcomingTracks].count == 2 && [rs currentUpcomingTracks][0] == qA,
              @"upcoming cache populated with [A, B]");
        // Delete qA while rCur stays playing (only playerStateDidReport fires).
        qState.future = @[qB];
        qSnap.nextTracks = @[qB];
        player.deferFetch = YES;
        for (id obs in gStateObservers) {
            if ([obs respondsToSelector:@selector(playerStateDidReport:)]) [obs playerStateDidReport:qState];
        }
        NSArray<SPTPlayerTrack *> *afterDelete = [rs currentUpcomingTracks];
        check(afterDelete.count == 1 && afterDelete[0] == qB,
              @"stale _lastFetchedUpcoming is invalidated when upcoming queue mutates under same playing track");
        player.deferFetch = NO;
        [player flushPendingFetches];

        rvc.upcoming = @[qB];
        [rvc.tableView reloadData];
        [rvc.view layoutIfNeeded];
        [rvc viewDidLayoutSubviews];
        UIEdgeInsets extInset = rvc.tableView.contentInset;
        check(extInset.bottom > 20.0, @"bottom inset has active padding before external update");
        const CGFloat externalBottom = extInset.bottom + 200.0;
        extInset.bottom = externalBottom;
        rvc.tableView.contentInset = extInset;
        [rvc viewDidLayoutSubviews];
        [defaults setBool:NO forKey:SGKeyPlayerQueueHistory];
        firePrefChange();
        check(fabs(rvc.tableView.contentInset.bottom - externalBottom) < 0.5,
              @"external bottom inset increase (above padded inset) is preserved on deactivate without subtracting stale pad");
        [defaults setBool:YES forKey:SGKeyPlayerQueueHistory];
        firePrefChange();

        // Review regression #7: late stale empty fetch response after advancing to carried target does not reset carry
        FakeTrack *stC = makeTrack(@"stc", @"Stale Current", @"Artist", nil);
        FakeTrack *stT = makeTrack(@"stt", @"Stale Target", @"Artist", nil);
        FakeState *stState = [FakeState new];
        stState.track = stC;
        stState.reverse = @[r1, r2];
        stState.future = @[stT];
        stState.contextURI = [NSURL URLWithString:[@"spotify:playlist:" stringByAppendingString:pad22(@"stft")]];
        gActiveState = stState;
        FakeQueueSnapshot *staleSnap = [FakeQueueSnapshot new];
        staleSnap.track = stC;
        staleSnap.prevTracks = @[];
        staleSnap.nextTracks = @[stT];
        player.snapshot = staleSnap;
        player.deferFetch = YES;
        [rs refreshNow];
        [SGNativeQueueHistorySharedTracker() updateWithPast:@[r1, r2] current:stC holdEmpty:NO];
        [SGNativeQueueHistorySharedTracker() carryTo:stT replaying:nil current:stC];
        stState.track = stT;
        stState.reverse = @[r1, r2, stC];
        stState.future = @[];
        for (id obs in gStateObservers) {
            if ([obs respondsToSelector:@selector(playerStateDidReport:)]) [obs playerStateDidReport:stState];
        }
        check(SGNativeQueueHistorySharedTracker().isCarrying, @"carry enters phase 1 after non-authoritative report of target T");
        // Flush the earlier fetch {track: stC, prevTracks: []} with same generation.
        [player flushPendingFetches];
        check(SGNativeQueueHistorySharedTracker().isCarrying,
              @"late stale empty fetch response for prior track C does not reset active carry for T");
        player.deferFetch = NO;
        gActiveState = qState;
        player.snapshot = qSnap;
        [SGNativeQueueHistorySharedTracker() resetCarry];
        [SGNativeQueueHistorySharedTracker() updateWithPast:@[r1, r2] current:rCur holdEmpty:NO];

        // Review regression #6: artwork/framing change refreshes already-populated row covers (including across hide/reappear)
        NSURL *altCoverURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"nqh-alt-%@.png", NSUUID.UUID.UUIDString]]];
        UIGraphicsImageRenderer *altRenderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
        UIImage *altImg = [altRenderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor systemGreenColor] setFill];
            [ctx fillRect:CGRectMake(0, 0, 24, 24)];
        }];
        [UIImagePNGRepresentation(altImg) writeToURL:altCoverURL atomically:YES];
        gArtworkFileURLs[r1.URI.absoluteString] = tmpCoverURL;
        [rvc viewWillAppear:NO];
        SGNativeQueueHistoryRowView *artRow = rCont.rowViews.firstObject;
        waitForCondition(^BOOL{ return artRow.coverView.image != nil && !artRow.usesPlaceholder; }, 2.0);
        UIImage *initialRowImg = artRow.coverView.image;
        check(initialRowImg != nil && !artRow.usesPlaceholder, @"row has loaded cover image before artwork change");
        [rvc viewDidDisappear:NO];
        gArtworkFileURLs[r1.URI.absoluteString] = altCoverURL;
        [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:nil];
        [rvc viewWillAppear:NO];
        waitForCondition(^BOOL{ return artRow.coverView.image != nil && artRow.coverView.image != initialRowImg; }, 2.0);
        check(artRow.coverView.image != nil && artRow.coverView.image != initialRowImg,
              @"artwork change while hidden refreshes existing row cover on reappear with unchanged tracks");
        [NSFileManager.defaultManager removeItemAtURL:altCoverURL error:nil];
    }

    UITableView *ephemeralTable = nil;
    UIStackView *ephemeralStack = nil;
    _TtC14Queue_ViewImpl19QueueViewController *liveVC = (id)window.rootViewController;
    SGNativeQueueHistorySession *liveSession = SGNativeQueueHistorySessionForController(liveVC, NO);
    check(liveSession != nil, @"visible queue has a session before opening another queue");
    @autoreleasepool {
        _TtC14Queue_ViewImpl19QueueViewController *tempVC = [_TtC14Queue_ViewImpl19QueueViewController new];
        tempVC.view.frame = CGRectMake(0, 0, 390, 844);
        [tempVC.view layoutIfNeeded];
        ephemeralTable = tempVC.tableView;
        ephemeralStack = tempVC.queueHeaderStackView;
        SGNativeQueueHistorySession *tempSession = SGNativeQueueHistorySessionForController(tempVC, NO);
        check(tempSession != nil && tempSession != liveSession, @"real viewDidLoad attaches a distinct ephemeral session");
        check(SGNativeQueueHistorySessionForTable(ephemeralTable) == tempSession &&
              SGNativeQueueHistorySessionForTable(liveVC.tableView) == liveSession, @"two live queue tables route to their own sessions");
        check(SGNativeQueueHistorySessionForStack(ephemeralStack) == tempSession &&
              SGNativeQueueHistorySessionForStack(liveVC.queueHeaderStackView) == liveSession, @"two live queue stacks route to their own sessions");
    }
    check(SGNativeQueueHistorySessionForTable(ephemeralTable) == nil, @"table session clears after VC dealloc");
    check(SGNativeQueueHistorySessionForStack(ephemeralStack) == nil, @"stack session clears after VC dealloc");

    [NSFileManager.defaultManager removeItemAtURL:tmpCoverURL error:nil];

    for (ReturnOrder order = ReturnBeforeReload; order <= NaturalChange; ++order) {
        @autoreleasepool {
            UIViewController *host = window.rootViewController;
            checkShortQueueReturn(host, order);
            UIViewController *testVC = host.childViewControllers.lastObject;
            [testVC willMoveToParentViewController:nil];
            [testVC.view removeFromSuperview];
            [testVC removeFromParentViewController];
        }
    }

    for (AdvanceOrder order = BeforeDelete; order <= AfterReload; ++order) {
        for (NSNumber *compact in @[@NO, @YES]) {
            @autoreleasepool { checkAdvance(window.rootViewController, order, compact.boolValue, 0); }
            @autoreleasepool { checkAdvance(window.rootViewController, order, compact.boolValue, compact.boolValue ? 291 : 320); }
        }
    }
    fprintf(stdout, "native queue history checks: %lu of %lu right -- %s\n",
            (unsigned long)gPassed, (unsigned long)gTotal, gPassed == gTotal ? "PASS" : "FAIL");
    fflush(stdout);
    exit(gPassed == gTotal ? 0 : 1);
}

@interface SGNQHarnessScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGNQHarnessScene
- (void)startChecks {
    runChecks(self.window);
}
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    (void)session;
    (void)connectionOptions;
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    self.window.frame = CGRectMake(0, 0, 390, 844);
    [self.window makeKeyAndVisible];
    // Run on a run-loop timer rather than dispatch_async(main_queue) so pumping the run loop
    // inside waitForCondition drains subsequent dispatch_async(main_queue) callbacks without deadlocking.
    [self performSelector:@selector(startChecks) withObject:nil afterDelay:0.0];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
