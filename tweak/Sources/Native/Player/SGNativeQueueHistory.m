// Controller, scroll physics, Now Playing ride/mask, sticky header, replay, clear sheet,
// context menu, and global player-state tracking for Native Queue History.
// Main thread only.
#import "SGNativeQueueHistoryPrivate.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Appearance/NativePreferences.h"
#import "Native/Player/NowPlaying.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/ImageFraming/SGImageFraming.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/WireGuard/SGWGABI.h"

@interface SGDJRowBridge : NSObject
+ (NSString *)rowIDInTable:(UITableView *)table atIndexPath:(NSIndexPath *)path;
@end

@protocol SGNativeQueueSnapshot <NSObject>
@optional
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, readonly) NSArray<SPTPlayerTrack *> *prevTracks;
@property (nonatomic, readonly) NSArray<SPTPlayerTrack *> *nextTracks;
@property (nonatomic, readonly) NSString *revision;
@end

@protocol SGNativeQueueFetchingPlayer <NSObject>
@optional
- (void)fetchQueue:(void (^)(id<SGNativeQueueSnapshot> queue))callback on:(dispatch_queue_t)queue;
- (id)addToQueue:(SPTPlayerTrack *)track;
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)track;
@end

static const void *kSessionForControllerKey = &kSessionForControllerKey;
static const CGFloat kPinnedZPosition = 100.0;
static const CGFloat kMinimumTableHeightForHistory = 120.0;
static const CFTimeInterval kReturnFailsafeSeconds = 1.0;
static const CFTimeInterval kClearReturnFailsafeSeconds = 0.35;
static const CFTimeInterval kFetchTimeoutSeconds = 4.0;
static NSString *const kAccountDidChangeNotification = @"SGAccountDidChange";
static NSString *const kEditCloseButtonIdentifier = @"queue-close-edit-button";

static SGQueueHistoryTracker *sSharedTracker;
static BOOL (^sPendingPick)(SPTPlayerState *);
static NSHashTable<SGNativeQueueHistorySession *> *sSessions;
static NSMapTable<UIView *, SGNativeQueueHistorySession *> *sAttachedViews;
static BOOL sStarted;
static BOOL sLastHistoryEnabled;
static BOOL sLastHideExplicit;
static BOOL sHasLastPrefs;

@interface SGNativeQueueHistoryObserver : NSObject <SGPlayerStateObserver>
@end

static SGNativeQueueHistoryObserver *sObserver;
static id<NSObject> sDJChangeToken;
static id<NSObject> sDJSelectToken;
static id<NSObject> sAccountToken;
static id<NSObject> sActiveToken;
static id<NSObject> sCoverToken;
static id<NSObject> sFramingToken;
static id<NSObject> sContentSizeToken;

static id<SGNativeQueueFetchingPlayer> activePlayer(void) {
    return (id<SGNativeQueueFetchingPlayer>)(SGPublishedPlayer() ?: SGPlayerInstance());
}

static BOOL historyFeatureEnabled(void) {
    return SGFlag(SGKeyPlayerQueueHistory, YES);
}

static BOOL userOwnsScroll(UIScrollView *view) {
    return view.tracking || view.dragging || view.decelerating;
}

static NSString *queueRevision(id state) {
    id revision = [state respondsToSelector:NSSelectorFromString(@"queueRevision")] ? [state valueForKey:@"queueRevision"] : nil;
    return [revision isKindOfClass:NSString.class] && [revision length] ? revision : nil;
}

static NSArray *liveUpcoming(SPTPlayerState *state) {
    return SGQueueHistoryFilterTracks([state respondsToSelector:@selector(future)] ? state.future : nil, NSUIntegerMax, NO);
}

static NSArray *upcomingKey(SPTPlayerState *state) {
    NSString *ctx = [state respondsToSelector:@selector(contextURI)] ? SGURIString(state.contextURI) : nil;
    id playbackId = [state respondsToSelector:NSSelectorFromString(@"playbackId")] ? [state valueForKey:@"playbackId"] : nil;
    BOOL shuffle = [state respondsToSelector:@selector(options)] &&
        [state.options respondsToSelector:@selector(shufflingContext)] && state.options.shufflingContext;
    NSMutableArray *order = [NSMutableArray array];
    for (SPTPlayerTrack *track in liveUpcoming(state)) [order addObject:SGQueueHistoryTrackKey(track)];
    return @[SGQueueHistoryTrackKey(state.track) ?: @"", ctx ?: @"", [queueRevision(state) copy] ?: @"",
             [playbackId description] ?: @"", @(shuffle), order];
}

static BOOL hideExplicitEnabled(void) {
    return SGFlag(SGKeyHideExplicit, NO);
}

static BOOL reduceMotionEnabled(void) {
    return UIAccessibilityIsReduceMotionEnabled();
}

static CGFloat pixelRound(CGFloat value, UIView *view) {
    CGFloat scale = view.traitCollection.displayScale ?: UIScreen.mainScreen.scale;
    if (scale < 1.0) scale = 1.0;
    return round(value * scale) / scale;
}

static CGFloat scaledSnapDistance(CGFloat rest, CGFloat open) {
    return MAX(32.0, MIN(SGNativeQueueHistorySnapDistance, (rest - open) * 0.45));
}

static NSString * _Nullable nonEmptyURIString(id _Nullable raw) {
    NSString *uri = SGURIString(raw);
    return uri.length ? uri : nil;
}

static NSString * _Nullable validatedURI(id _Nullable raw, NSString *kind) {
    NSString *uri = nonEmptyURIString(raw);
    return (uri && SGSpotifyValidURI(uri, kind)) ? uri : nil;
}

static NSURL * _Nullable shareURLForSpotifyURI(NSString * _Nullable uri, BOOL song, BOOL episode) {
    if (!song && !episode) return nil;
    NSString *kind = song ? @"track" : @"episode";
    if (!SGSpotifyValidURI(uri, kind)) return nil;
    NSString *prefix = song ? @"spotify:track:" : @"spotify:episode:";
    NSString *itemID = [uri substringFromIndex:prefix.length];
    if (!itemID.length) return nil;
    NSURLComponents *components = [NSURLComponents new];
    components.scheme = @"https";
    components.host = @"open.spotify.com";
    components.path = [NSString stringWithFormat:@"/%@/%@", kind, itemID];
    return components.URL;
}

static NSString * _Nullable trackTitle(SPTPlayerTrack *track) {
    NSString *title = SGNativeQueueHistoryRawTitle(track);
    if (title) return title;
    NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
    return uri ? [SGNativeQueueHistoryMediaStore.sharedStore cachedMetadataForURI:uri].title : nil;
}

static NSString * _Nullable trackArtist(SPTPlayerTrack *track) {
    NSString *artist = SGNativeQueueHistoryRawArtist(track);
    if (artist) return artist;
    NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
    NSString *show = SGNativeQueueHistoryIsEpisodeURI(uri) ? SGNativeQueueHistoryEpisodeShowName(track) : nil;
    return show ?: (uri ? [SGNativeQueueHistoryMediaStore.sharedStore cachedMetadataForURI:uri].artist : nil);
}

static BOOL viewIsVisible(UIView *view) {
    for (UIView *cursor = view; cursor; cursor = cursor.superview) {
        if (cursor.hidden || cursor.alpha <= 0.01) return NO;
    }
    return YES;
}

static UIView * _Nullable findVisibleViewWithIdentifier(UIView * _Nullable root, NSString *identifier) {
    if (!root || root.hidden || root.alpha <= 0.01) return nil;
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *subview in root.subviews) {
        UIView *found = findVisibleViewWithIdentifier(subview, identifier);
        if (found) return found;
    }
    return nil;
}

static UITableView * _Nullable queueTableIn(UIView *root, UIViewController *controller) {
    if ([root isKindOfClass:UITableView.class]) {
        UITableView *table = (UITableView *)root;
        return table.delegate == (id)controller ? table : nil;
    }
    for (UIView *subview in root.subviews) {
        UITableView *found = queueTableIn(subview, controller);
        if (found) return found;
    }
    return nil;
}

static NSLayoutConstraint * _Nullable findTopConstraint(UITableView *tableView,
                                                        UIStackView *stackView,
                                                        UIView *stopView,
                                                        BOOL *tableIsFirstItem) {
    if (!tableView || !stackView) return nil;
    for (UIView *cursor = tableView.superview; cursor; cursor = cursor.superview) {
        for (NSLayoutConstraint *constraint in cursor.constraints) {
            if (!constraint.active) continue;
            BOOL forward = (constraint.firstItem == tableView &&
                            constraint.firstAttribute == NSLayoutAttributeTop &&
                            constraint.secondItem == stackView &&
                            constraint.secondAttribute == NSLayoutAttributeBottom);
            BOOL reverse = (constraint.firstItem == stackView &&
                            constraint.firstAttribute == NSLayoutAttributeBottom &&
                            constraint.secondItem == tableView &&
                            constraint.secondAttribute == NSLayoutAttributeTop);
            if (forward || reverse) {
                if (tableIsFirstItem) *tableIsFirstItem = forward;
                return constraint;
            }
        }
        if (cursor == stopView) break;
    }
    return nil;
}

static BOOL isScrollIndicatorView(UIView *view) {
    NSString *className = NSStringFromClass(view.class);
    return className && [className containsString:@"ScrollIndicator"];
}

static UIViewController * _Nullable topPresenterFrom(UIView * _Nullable source, UIViewController * _Nullable fallback) {
    UIViewController *top = source.window.rootViewController ?: fallback;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    return top ?: fallback;
}

static BOOL isValidPlayerTrackObject(id _Nullable obj) {
    if (!obj) return NO;
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    return trackClass ? [obj isKindOfClass:trackClass] : NO;
}

SGQueueHistoryTracker *SGNativeQueueHistorySharedTracker(void) {
    if (!sSharedTracker) sSharedTracker = [SGQueueHistoryTracker new];
    return sSharedTracker;
}

@interface SGNativeQueueHistorySession ()
- (instancetype)initWithController:(UIViewController *)controller;
- (BOOL)isHoldingEmptyHistory;
- (BOOL)isVisibleInHierarchy;
- (void)clearUpcomingCache;
- (void)disableHistory;
- (void)invalidateUpcomingCacheIfNeededForState:(nullable SPTPlayerState *)state;
- (void)markNeedsRefresh;
- (void)handleDJQueueDidChange;
- (void)acceptTrack:(SPTPlayerTrack *)track replaying:(nullable SPTPlayerTrack *)replay current:(SPTPlayerTrack *)current skipped:(NSArray *)skipped;
- (void)awaitTrack:(SPTPlayerTrack *)track replaying:(nullable SPTPlayerTrack *)replay skipped:(NSArray *)skipped;
- (void)handleAccountDidChange;
- (void)handleDidBecomeActive;
- (void)handleArtworkOrFramingChanged:(nullable NSNotification *)note;
- (void)handleContentSizeCategoryChanged;
- (void)refreshExplicitOnly;
@end

static BOOL anyVisibleSessionHoldingEmpty(void) {
    for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
        if ([session isHoldingEmptyHistory]) return YES;
    }
    return NO;
}

static void broadcastStateChange(SPTPlayerState *state, BOOL authoritative) {
    BOOL (^pending)(SPTPlayerState *) = sPendingPick;
    if (pending && pending(state) && sPendingPick == pending) sPendingPick = nil;
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    NSArray *notePast = tracker.carrying ? SGQueueHistoryStatePast(state) : nil;
    BOOL canFetch = [activePlayer() respondsToSelector:@selector(fetchQueue:on:)];
    [tracker notePast:notePast current:state.track authoritative:(authoritative || !canFetch)];

    if (!authoritative) {
        for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
            [session invalidateUpcomingCacheIfNeededForState:state];
        }
        return;
    }

    BOOL holdEmpty = anyVisibleSessionHoldingEmpty();
    NSArray *past = SGQueueHistoryStatePast(state);
    if (past.count || !holdEmpty) {
        [tracker updateWithPast:past current:state.track holdEmpty:holdEmpty];
    }

    BOOL enabled = historyFeatureEnabled();
    for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
        if (!enabled) {
            if (session.isActive) [session deactivateRestoringOffset:YES];
            [session clearUpcomingCache];
            continue;
        }
        if ([session isVisibleInHierarchy]) {
            [session refreshNow];
        } else {
            [session clearUpcomingCache];
            [session markNeedsRefresh];
        }
    }
}

static void broadcastPreferencesChanged(void) {
    BOOL enabled = historyFeatureEnabled();
    BOOL hideExplicit = hideExplicitEnabled();
    BOOL enabledChanged = !sHasLastPrefs || enabled != sLastHistoryEnabled;
    BOOL explicitChanged = !sHasLastPrefs || hideExplicit != sLastHideExplicit;
    sHasLastPrefs = YES;
    sLastHistoryEnabled = enabled;
    sLastHideExplicit = hideExplicit;
    if (!enabledChanged && !explicitChanged) return;
    if (!enabled) {
        sPendingPick = nil;
        sAttachedViews = nil;
    }

    for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
        if (enabledChanged && !enabled) {
            [session disableHistory];
            continue;
        }
        if (![session isVisibleInHierarchy]) {
            [session markNeedsRefresh];
            continue;
        }
        if (enabledChanged) {
            [session refreshNow];
        } else if (explicitChanged) {
            [session refreshExplicitOnly];
        }
    }
}

@implementation SGNativeQueueHistoryObserver

- (void)playerStateDidReport:(SPTPlayerState *)state {
    broadcastStateChange(state, NO);
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    broadcastStateChange(state, YES);
}

@end

static void onMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

void SGNativeQueueHistoryStart(void) {
    if (sStarted) return;
    sStarted = YES;
    sHasLastPrefs = YES;
    sLastHistoryEnabled = historyFeatureEnabled();
    sLastHideExplicit = hideExplicitEnabled();
    (void)SGNativeQueueHistorySharedTracker();
    if (!sSessions) sSessions = [NSHashTable weakObjectsHashTable];
    sObserver = [SGNativeQueueHistoryObserver new];
    SGAddPlayerStateObserver(sObserver);
    SGObserveNativePreferences(^{
        broadcastPreferencesChanged();
    });

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    sDJChangeToken = [center addObserverForName:SGDJQueueDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        onMain(^{
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleDJQueueDidChange];
            }
        });
    }];
    sDJSelectToken = [center addObserverForName:SGDJQueueDidSelectTrackNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        NSDictionary *info = note.userInfo;
        SPTPlayerTrack *track = isValidPlayerTrackObject(info[SGDJQueueSelectedTrackKey]) ? info[SGDJQueueSelectedTrackKey] : nil;
        NSArray *rawSkipped = [info[SGDJQueueSkippedTracksKey] isKindOfClass:NSArray.class] ? info[SGDJQueueSkippedTracksKey] : nil;
        NSArray<SPTPlayerTrack *> *skipped = rawSkipped ? SGQueueHistoryFilterTracks(rawSkipped, NSUIntegerMax, NO) : nil;
        onMain(^{
            if (!historyFeatureEnabled() || !track) return;
            SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(note.object, NO);
            if (!session.tableView) return;
            if ([info[SGDJQueuePhysicalSelectionKey] boolValue]) {
                [session awaitTrack:track replaying:nil skipped:skipped];
            } else {
                SPTPlayerTrack *from = info[SGDJQueuePreviousTrackKey];
                if (!isValidPlayerTrackObject(from) || !SGQueueHistorySameSong(track, SGPlayerState().track)) return;
                sPendingPick = nil;
                [session acceptTrack:track replaying:nil current:from skipped:skipped];
            }
        });
    }];
    sAccountToken = [center addObserverForName:kAccountDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        onMain(^{
            sPendingPick = nil;
            [SGNativeQueueHistorySharedTracker() reset];
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleAccountDidChange];
            }
        });
    }];
    sActiveToken = [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        onMain(^{
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleDidBecomeActive];
            }
        });
    }];
    sCoverToken = [center addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        onMain(^{
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleArtworkOrFramingChanged:note];
            }
        });
    }];
    sFramingToken = [center addObserverForName:SGImageFramingDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        onMain(^{
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleArtworkOrFramingChanged:note];
            }
        });
    }];
    sContentSizeToken = [center addObserverForName:UIContentSizeCategoryDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        onMain(^{
            for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
                [session handleContentSizeCategoryChanged];
            }
        });
    }];

    SPTPlayerState *initial = SGPlayerState();
    if (initial) [SGNativeQueueHistorySharedTracker() notePast:SGQueueHistoryStatePast(initial) current:initial.track authoritative:YES];
}

void SGNativeQueueHistoryResetForTesting(void) {
    sPendingPick = nil;
    for (SGNativeQueueHistorySession *session in sSessions.allObjects) {
        [session deactivateRestoringOffset:YES];
        [session clearUpcomingCache];
    }
    sSharedTracker = [SGQueueHistoryTracker new];
    sHasLastPrefs = YES;
    sLastHistoryEnabled = historyFeatureEnabled();
    sLastHideExplicit = hideExplicitEnabled();
    [SGNativeQueueHistoryMediaStore.sharedStore resetForTesting];
}

SGNativeQueueHistorySession *SGNativeQueueHistorySessionForController(UIViewController *controller, BOOL create) {
    if (!controller) return nil;
    SGNativeQueueHistorySession *session = objc_getAssociatedObject(controller, kSessionForControllerKey);
    if (!session && create) {
        session = [[SGNativeQueueHistorySession alloc] initWithController:controller];
        objc_setAssociatedObject(controller, kSessionForControllerKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sSessions) sSessions = [NSHashTable weakObjectsHashTable];
        [sSessions addObject:session];
    }
    return session;
}

SGNativeQueueHistorySession *SGNativeQueueHistorySessionForTable(UITableView *tableView) {
    return [sAttachedViews objectForKey:tableView];
}

SGNativeQueueHistorySession *SGNativeQueueHistorySessionForStack(UIStackView *stackView) {
    return [sAttachedViews objectForKey:stackView];
}

@implementation SGNativeQueueHistorySession {
    __weak UIViewController *_controller;
    __weak UITableView *_tableView;
    __weak UIStackView *_stackView;
    __weak UIView *_queueHeaderView;
    __weak UIView *_currentTrackContainerView;
    __weak UIView *_editCloseButton;
    __weak NSLayoutConstraint *_tableTopConstraint;
    BOOL _tableTopIsFirstItem;
    CGFloat _originalTableTopConstant;
    BOOL _hasSavedTableTopConstant;
    BOOL _originalStackClipsToBounds;
    BOOL _hasSavedStackClips;
    BOOL _originalCurrentTrackInteraction;
    CGAffineTransform _originalCurrentTrackTransform;
    BOOL _hasSavedCurrentTrackInteraction;
    BOOL _originalCurrentTrackA11yHidden;
    BOOL _hasSavedCurrentTrackA11yHidden;
    CALayer *_originalCurrentTrackMask;
    BOOL _hasSavedCurrentTrackMask;
    UIScrollViewDecelerationRate _originalDecelerationRate;
    BOOL _hasSavedDecelerationRate;
    CGFloat _baseBottomInset;
    CGFloat _lastWrittenBottomInset;
    BOOL _hasSavedBottomInset;
    NSInteger _originalStackSubviewIndex;
    BOOL _hasSavedStackSubviewIndex;
    BOOL _active;
    BOOL _unsupportedViews;
    BOOL _placed;
    BOOL _applyingLayout;
    NSUInteger _internalOffsetDepth;
    BOOL _returning;
    BOOL _clearingReturn;
    BOOL _reordering;
    BOOL _deferredApply;
    BOOL _hapticArmed;
    BOOL _isVisible;
    BOOL _needsRefresh;
    BOOL _fetching;
    BOOL _headerHiddenForPin;
    BOOL _hasActiveRowCuts;
    BOOL _hasVisualStateMemo;
    CGFloat _memoOffsetY;
    CGFloat _memoAdjustedTop;
    CGRect _memoTableBounds;
    CGFloat _memoHistoryHeight;
    CGFloat _memoNowPlayingSlotHeight;
    CGFloat _lastBoundsHeight;
    CGFloat _lastSettledOffset;
    BOOL _wasAtRestBeforeResize;
    BOOL _hasResizeState;
    NSString *_upcomingAnchorUID;
    NSIndexPath *_upcomingAnchorPath;
    CGFloat _upcomingAnchorY;
    NSUInteger _returnGeneration;
    NSUInteger _fetchGeneration;
    CGFloat _dragStart;
    CGFloat _nowPlayingSlotHeight;
    CGFloat _lastContainerWidth;
    CGFloat _committedHeaderHeight;
    BOOL _artworkNeedsForceReload;
    NSArray<SPTPlayerTrack *> *_displayedTracks;
    NSArray<SPTPlayerTrack *> *_lastFetchedUpcoming;
    NSArray *_lastFetchedUpcomingKey;
    SGNativeQueueHistoryContainerView *_containerView;
    SGNativeQueueHistoryHeaderView *_pinnedHeaderView;
    CALayer *_currentTrackMask;
    NSArray *_reportedStateKey;
    NSArray *_fetchingStateKey;
    NSArray *_completedFetchStateKey;
    NSString *_lastDiagSummary;
}

- (instancetype)initWithController:(UIViewController *)controller {
    if (!(self = [super init])) return nil;
    _controller = controller;
    _originalCurrentTrackInteraction = YES;
    _hapticArmed = YES;
    _committedHeaderHeight = -1.0;
    return self;
}

- (void)disableHistory {
    [self deactivateRestoringOffset:YES];
    [self clearUpcomingCache];
    _reportedStateKey = nil;
    _fetching = NO;
    _fetchingStateKey = nil;
    ++_fetchGeneration;
    _reordering = NO;
    _deferredApply = NO;
    _upcomingAnchorUID = nil;
    if (_tableView && SGNativeQueueHistorySessionForTable(_tableView) == self) [sAttachedViews removeObjectForKey:_tableView];
    if (_stackView && SGNativeQueueHistorySessionForStack(_stackView) == self) [sAttachedViews removeObjectForKey:_stackView];
    _tableView = nil;
    _stackView = nil;
    _currentTrackContainerView = nil;
    _queueHeaderView = nil;
    _tableTopConstraint = nil;
    _unsupportedViews = NO;
}

- (BOOL)isActive { return _active; }
- (BOOL)isReturning { return _returning; }
- (BOOL)isReordering { return _reordering; }
- (BOOL)isVisibleInHierarchy { return _isVisible; }
- (BOOL)isHoldingEmptyHistory {
    return (_isVisible && _active && _tableView && _tableView.contentOffset.y < [self restOffset] - 0.5) ||
           (_isVisible && _fetching);
}
- (void)clearUpcomingCache {
    _lastFetchedUpcoming = nil;
    _lastFetchedUpcomingKey = nil;
    _completedFetchStateKey = nil;
}
- (void)invalidateUpcomingCacheIfNeededForState:(nullable SPTPlayerState *)state {
    BOOL cacheStale = _lastFetchedUpcoming.count && ![_lastFetchedUpcomingKey isEqual:upcomingKey(state)];
    if (cacheStale || (_completedFetchStateKey && ![_completedFetchStateKey isEqual:[self stateSignatureFor:state]])) {
        [self clearUpcomingCache];
        if (_isVisible && historyFeatureEnabled()) {
            [self refreshNow];
        }
    }
}
- (void)markNeedsRefresh {
    _needsRefresh = YES;
}
- (CGFloat)historyHeight { return _active ? _containerView.historyHeight : 0.0; }
- (CGFloat)nowPlayingSlotHeight { return _active ? _nowPlayingSlotHeight : 0.0; }
- (UITableView *)tableView { return _tableView; }
- (UIView *)queueHeaderView { return _queueHeaderView; }
- (UIView *)currentTrackContainerView { return _currentTrackContainerView; }
- (UIView *)pinnedHeaderView { return _pinnedHeaderView; }

- (CGFloat)leastOffset {
    UITableView *table = _tableView;
    return table ? -table.adjustedContentInset.top : 0.0;
}

- (CGFloat)restOffset {
    if (!_active || !_tableView) return [self leastOffset];
    return _containerView.historyHeight - _tableView.adjustedContentInset.top;
}

- (CGFloat)historyOpenOffset {
    UITableView *table = _tableView;
    if (!_active || !table) return [self leastOffset];
    CGFloat least = [self leastOffset];
    CGFloat rest = [self restOffset];
    return least + MAX(0.0, (rest - least) - table.bounds.size.height);
}

#pragma mark - Hierarchy discovery

- (void)restoreCurrentTrackViewState:(UIView *)currentTrack {
    if (!currentTrack) return;
    if (_hasSavedCurrentTrackInteraction) currentTrack.transform = _originalCurrentTrackTransform;
    if (_hasSavedCurrentTrackMask) {
        if (currentTrack.layer.mask == _currentTrackMask) {
            currentTrack.layer.mask = _originalCurrentTrackMask;
        }
        _originalCurrentTrackMask = nil;
        _hasSavedCurrentTrackMask = NO;
    } else if (currentTrack.layer.mask == _currentTrackMask) {
        currentTrack.layer.mask = nil;
    }
    if (_hasSavedCurrentTrackInteraction) {
        currentTrack.userInteractionEnabled = _originalCurrentTrackInteraction;
        _hasSavedCurrentTrackInteraction = NO;
    }
    if (_hasSavedCurrentTrackA11yHidden) {
        currentTrack.accessibilityElementsHidden = _originalCurrentTrackA11yHidden;
        _hasSavedCurrentTrackA11yHidden = NO;
    }
}

- (void)syncStackHeaderViews {
    UIStackView *stack = _stackView;
    if (!stack) return;
    NSArray<UIView *> *arranged = stack.arrangedSubviews;
    // Spotify 9.2.10 may insert slottedHeaderView at index 0 of queueHeaderStackView (0x10788b17c),
    // shifting queueHeaderView to [count - 2] and keeping currentTrackContainerView as lastObject.
    UIView *nextCurrent = arranged.count >= 2 ? arranged.lastObject : nil;
    UIView *nextHeader = arranged.count >= 2 ? arranged[arranged.count - 2] : arranged.firstObject;
    if (nextCurrent != _currentTrackContainerView) {
        if (_currentTrackContainerView) {
            [self restoreCurrentTrackViewState:_currentTrackContainerView];
        }
        _currentTrackContainerView = nextCurrent;
        if (_active && nextCurrent) {
            _originalCurrentTrackTransform = nextCurrent.transform;
            _originalCurrentTrackInteraction = nextCurrent.userInteractionEnabled;
            _hasSavedCurrentTrackInteraction = YES;
            _originalCurrentTrackA11yHidden = nextCurrent.accessibilityElementsHidden;
            _hasSavedCurrentTrackA11yHidden = YES;
            _originalCurrentTrackMask = nextCurrent.layer.mask;
            _hasSavedCurrentTrackMask = YES;
        }
        _hasVisualStateMemo = NO;
    }
    _queueHeaderView = nextHeader;
}

- (void)discoverViewsIfNeeded {
    UIViewController *controller = _controller;
    if (!sStarted || !controller.isViewLoaded || _unsupportedViews || !historyFeatureEnabled()) return;
    UIView *root = controller.view;
    if ((_tableView || _stackView) &&
        (![_tableView isDescendantOfView:root] || _tableView.delegate != (id)controller ||
         !_stackView || _stackView.superview != _tableView.superview)) {
        [self disableHistory];
    }
    UITableView *table = _tableView ?: queueTableIn(root, controller);
    if (!table) return;
    if (!_stackView) {
        for (UIView *sibling in table.superview.subviews) {
            if (![sibling isKindOfClass:UIStackView.class]) continue;
            UIStackView *stack = (UIStackView *)sibling;
            if (stack.axis != UILayoutConstraintAxisVertical || stack.arrangedSubviews.count < 2) continue;
            NSLayoutConstraint *top = findTopConstraint(table, stack, root, &_tableTopIsFirstItem);
            if (!top) continue;
            if (!SGNativeQueueHistoryInstallViewHooks()) {
                _unsupportedViews = YES;
                return;
            }
            _tableTopConstraint = top;
            _tableView = table;
            _stackView = stack;
            if (!sAttachedViews) {
                sAttachedViews = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                                       valueOptions:NSPointerFunctionsWeakMemory];
            }
            [sAttachedViews setObject:self forKey:table];
            [sAttachedViews setObject:self forKey:stack];
            break;
        }
    }
    if (_stackView) {
        [self syncStackHeaderViews];
    }
    if (( !_tableTopConstraint || !_tableTopConstraint.active ) && _stackView) {
        BOOL firstItem = YES;
        NSLayoutConstraint *top = findTopConstraint(table, _stackView, root, &firstItem);
        if (top) {
            _tableTopConstraint = top;
            _tableTopIsFirstItem = firstItem;
            if (_active && !_hasSavedTableTopConstant) {
                _originalTableTopConstant = top.constant;
                _hasSavedTableTopConstant = YES;
            }
        }
    }
    if (_isVisible && (!_stackView || (_nowPlayingSlotHeight > 0.0 && !_tableTopConstraint.active))) {
        static NSMutableSet<NSString *> *loggedMissingHierarchy = nil;
        NSString *missing = !_stackView ? @"header stack" : @"tableTopConstraint";
        SGLogOnce(&loggedMissingHierarchy, missing, @"native queue history: missing %@ during hierarchy discovery");
    }
}

- (void)measureNowPlayingSlot {
    UIView *currentTrack = _currentTrackContainerView;
    UIStackView *stack = _stackView;
    if (!currentTrack || !stack || !viewIsVisible(currentTrack)) {
        _nowPlayingSlotHeight = 0.0;
        return;
    }
    CGFloat spacing = MAX(0.0, stack.spacing);
    CGFloat height = currentTrack.bounds.size.height;
    if (height < 1.0 && _queueHeaderView) {
        CGFloat fitted = [currentTrack systemLayoutSizeFittingSize:CGSizeMake(stack.bounds.size.width, UILayoutFittingCompressedSize.height)].height;
        if (fitted > 0.0) height = fitted;
    }
    if (height < 1.0) {
        _nowPlayingSlotHeight = 0.0;
        return;
    }
    _nowPlayingSlotHeight = height + spacing;
}

#pragma mark - Eligibility

// Spotify unconditionally sets tableView.editing = YES on its Queue table so drag-to-reorder
// grips stay live at all times (9.2.10 @ 0x1078ddbfc). Actual Edit mode is signalled only by
// queue-close-edit-button becoming visible (matching Shared/Player/DJQueue.x's queueInEdit).
// Restrict lookup strictly to the header/stack subtree so we never recurse into table cells.
- (BOOL)isInEditMode {
    UIView *cached = _editCloseButton;
    if (cached && [cached.accessibilityIdentifier isEqualToString:kEditCloseButtonIdentifier]) {
        if ((_queueHeaderView && [cached isDescendantOfView:_queueHeaderView]) ||
            (_stackView && [cached isDescendantOfView:_stackView])) {
            return viewIsVisible(cached);
        }
        _editCloseButton = nil;
    }
    UIView *scope = _queueHeaderView ?: _stackView;
    UIView *found = findVisibleViewWithIdentifier(scope, kEditCloseButtonIdentifier);
    if (!found && _queueHeaderView && _stackView && _stackView != _queueHeaderView) {
        found = findVisibleViewWithIdentifier(_stackView, kEditCloseButtonIdentifier);
    }
    if (found) _editCloseButton = found;
    return found != nil;
}

- (BOOL)isInPeekMode {
    UITableView *table = _tableView;
    if (!table || table.bounds.size.height < kMinimumTableHeightForHistory) return YES;
    return NO;
}

- (BOOL)shouldBeActiveWithHistoryCount:(NSUInteger)historyCount editMode:(BOOL)editMode {
    if (!historyFeatureEnabled()) return NO;
    if (historyCount == 0) return NO;
    UITableView *table = _tableView;
    if (!table || table.hidden) return NO;
    if (!_stackView || table.superview != _stackView.superview) return NO;
    if (table.tableHeaderView && table.tableHeaderView != _containerView) return NO;
    if (_nowPlayingSlotHeight > 0.0 && (!_tableTopConstraint || !_tableTopConstraint.active)) {
        BOOL firstItem = YES;
        UIView *root = _controller.isViewLoaded ? _controller.view : nil;
        NSLayoutConstraint *top = root ? findTopConstraint(table, _stackView, root, &firstItem) : nil;
        if (!top || !top.active) return NO;
        _tableTopConstraint = top;
        _tableTopIsFirstItem = firstItem;
    }
    if (editMode) return NO;
    if ([self isInPeekMode]) return NO;
    return YES;
}

#pragma mark - Controller lifecycle

- (void)controllerDidLoad {
    [self refreshNow];
}

- (void)controllerWillAppear:(BOOL)animated {
    (void)animated;
    _isVisible = YES;
    if (!historyFeatureEnabled()) {
        if (_active) [self deactivateRestoringOffset:YES];
        [self clearUpcomingCache];
        return;
    }
    [self discoverViewsIfNeeded];
    _needsRefresh = NO;
    [self syncQueueFromPlayer];
    [self refreshNow];
    [self reloadMissingArtworkIfNeeded];
}

- (void)controllerDidAppear:(BOOL)animated {
    (void)animated;
    _isVisible = YES;
    if (!historyFeatureEnabled()) {
        if (_active) [self deactivateRestoringOffset:YES];
        return;
    }
    [self discoverViewsIfNeeded];
    [self refreshNow];
}

- (void)controllerDidLayoutSubviews {
    if (_applyingLayout) return;
    if (!historyFeatureEnabled()) {
        if (_active) [self deactivateRestoringOffset:YES];
        return;
    }
    [self discoverViewsIfNeeded];
    UITableView *table = _tableView;
    if (!table) return;
    if (_active) {
        BOOL editMode = [self isInEditMode];
        if (![self shouldBeActiveWithHistoryCount:_displayedTracks.count editMode:editMode]) {
            [self deactivateRestoringOffset:YES];
            return;
        }
        CGFloat prevSlot = _nowPlayingSlotHeight;
        CGFloat prevHeight = _lastBoundsHeight;
        CGFloat newHeight = table.bounds.size.height;
        [self measureNowPlayingSlot];
        CGFloat width = table.bounds.size.width;
        BOOL headerHeightDrifted = _containerView &&
            (_committedHeaderHeight < 0.0 || fabs(_containerView.totalHeight - _committedHeaderHeight) > 0.5);
        if (fabs(_nowPlayingSlotHeight - prevSlot) > 0.5 ||
            fabs(width - _lastContainerWidth) > 0.5 ||
            headerHeightDrifted) {
            [self applyContainerAndConstraintsForTracks:_displayedTracks ?: @[] forcePlace:NO];
        } else {
            [self reconcileResizeFromHeight:prevHeight toHeight:newHeight];
            [self updateVisualState];
        }
    } else if (_isVisible) {
        [self refreshNow];
    }
}

- (void)controllerWillDisappear:(BOOL)animated {
    (void)animated;
    _isVisible = NO;
    [self finishReturningAtRest:YES];
}

- (void)controllerDidDisappear:(BOOL)animated {
    (void)animated;
    _isVisible = NO;
    _fetching = NO;
    _fetchingStateKey = nil;
    _lastFetchedUpcoming = nil;
    _lastFetchedUpcomingKey = nil;
    ++_fetchGeneration;
    [self finishReturningAtRest:YES];
    [[SGNativeQueueHistoryMediaStore sharedStore] cancelLoadsForToken:self];
}

#pragma mark - Resize handling (sheet expansion & rotation)

- (void)reconcileUpcomingRows {
    UITableView *table = _tableView;
    CGFloat rest = [self restOffset];
    if (_returning || _reordering || !table || table.hidden || userOwnsScroll(table) || table.contentOffset.y < rest - 1.5) {
        _upcomingAnchorUID = nil;
        return;
    }
    CGFloat origin = table.adjustedContentInset.top + self.nowPlayingSlotHeight;
    // UIKit can move a surviving song just outside the visible cells while deleting its predecessor.
    if (_upcomingAnchorUID && _upcomingAnchorPath.section < table.numberOfSections &&
        _upcomingAnchorPath.row < [table numberOfRowsInSection:_upcomingAnchorPath.section] &&
        [_upcomingAnchorUID isEqual:[SGDJRowBridge rowIDInTable:table atIndexPath:_upcomingAnchorPath]]) {
        CGFloat target = MAX(rest, CGRectGetMinY([table rectForRowAtIndexPath:_upcomingAnchorPath]) - _upcomingAnchorY - origin);
        if (fabs(target - table.contentOffset.y) > 0.5) {
            _dragStart += target - table.contentOffset.y;
            [self setTableOffsetY:target animated:NO];
        }
    }
    _upcomingAnchorUID = nil;
    if (table.contentOffset.y <= rest + 1.5) return;
    CGFloat top = table.contentOffset.y + origin;
    NSIndexPath *path = [table indexPathForRowAtPoint:CGPointMake(CGRectGetMidX(table.bounds), top)];
    if (!path) return;
    if (!path.row) {
        if ([table numberOfRowsInSection:path.section] < 2) return;
        path = [NSIndexPath indexPathForRow:1 inSection:path.section];
    }
    _upcomingAnchorUID = [SGDJRowBridge rowIDInTable:table atIndexPath:path];
    _upcomingAnchorPath = [NSIndexPath indexPathForRow:path.row - 1 inSection:path.section];
    _upcomingAnchorY = CGRectGetMinY([table rectForRowAtIndexPath:path]) - top;
}

- (void)recordSettledScrollState {
    UITableView *table = _tableView;
    if (!_active || !table) return;
    CGFloat rest = [self restOffset];
    CGFloat offsetY = table.contentOffset.y;
    _lastBoundsHeight = table.bounds.size.height;
    _lastSettledOffset = offsetY;
    _wasAtRestBeforeResize = fabs(offsetY - rest) < 1.5;
    _hasResizeState = !userOwnsScroll(table);
}

- (BOOL)restClampedByContentShrink {
    UITableView *table = _tableView;
    if (!_hasResizeState || !_wasAtRestBeforeResize || _returning || _reordering || userOwnsScroll(table)) return NO;
    CGFloat lastReachable = MAX([self leastOffset], table.contentSize.height + table.adjustedContentInset.bottom - table.bounds.size.height);
    return lastReachable < [self restOffset] - 0.5 && fabs(table.contentOffset.y - lastReachable) < 0.5;
}

- (void)reconcileResizeFromHeight:(CGFloat)prevHeight toHeight:(CGFloat)newHeight {
    UITableView *table = _tableView;
    if (!_active || !table) return;
    BOOL heightChanged = _hasResizeState && fabs(newHeight - prevHeight) > 0.5;
    BOOL idle = !userOwnsScroll(table);
    BOOL wasAtRest = _wasAtRestBeforeResize;
    CGFloat prevOffset = _lastSettledOffset;
    CGFloat rest = [self restOffset];
    CGFloat least = [self leastOffset];

    // A reload can clamp the offset before the padding grows, even when the sheet didn't resize.
    BOOL clampedAtRest = [self restClampedByContentShrink];
    [self updateBottomInsetPadding];

    if (clampedAtRest || (heightChanged && idle && !_reordering && !_returning)) {
        CGFloat currentY = table.contentOffset.y;
        BOOL clampedBelowRest = (prevOffset >= rest - 1.5) && (currentY < rest - 1.5);
        if (wasAtRest || clampedBelowRest) {
            if (fabs(currentY - rest) > 0.5) {
                [self setTableOffsetY:rest animated:NO];
            }
        } else if (prevOffset < rest - 1.5) {
            // Preserve intentional reading position relative to History.
            CGFloat clamped = MAX(least, MIN(rest, prevOffset));
            if (fabs(currentY - clamped) > 0.5) {
                [self setTableOffsetY:clamped animated:NO];
            }
        }
    }
    [self recordSettledScrollState];
}

#pragma mark - State & queue sync

- (NSArray *)stateSignatureFor:(SPTPlayerState *)state {
    NSUInteger reverseCount = [state respondsToSelector:@selector(reverse)] && [state.reverse isKindOfClass:NSArray.class]
        ? state.reverse.count : 0;
    return @[upcomingKey(state), @(reverseCount)];
}

- (void)syncQueueFromPlayer {
    if (!historyFeatureEnabled()) return;
    id<SGNativeQueueFetchingPlayer> player = activePlayer();
    if (!player || ![player respondsToSelector:@selector(fetchQueue:on:)]) return;
    SPTPlayerState *startState = SGPlayerState();
    NSArray *sig = [self stateSignatureFor:startState];
    if (_fetching && [_fetchingStateKey isEqual:sig]) return;
    if ([_completedFetchStateKey isEqual:sig]) return;

    _fetching = YES;
    _fetchingStateKey = sig;
    NSUInteger generation = ++_fetchGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kFetchTimeoutSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_fetchGeneration != generation || !strongSelf->_fetching) return;
        strongSelf->_fetching = NO;
        strongSelf->_fetchingStateKey = nil;
    });

    [player fetchQueue:^(id<SGNativeQueueSnapshot> queue) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_fetchGeneration != generation) return;
        strongSelf->_fetching = NO;
        strongSelf->_fetchingStateKey = nil;
        if (player != activePlayer() || !historyFeatureEnabled()) return;

        SPTPlayerTrack *rawTrack = [queue respondsToSelector:@selector(track)] ? queue.track : nil;
        SPTPlayerTrack *queueTrack = isValidPlayerTrackObject(rawTrack) ? rawTrack : nil;
        NSArray *rawPrev = [queue respondsToSelector:@selector(prevTracks)] && [queue.prevTracks isKindOfClass:NSArray.class]
            ? queue.prevTracks : nil;
        NSArray *rawNext = [queue respondsToSelector:@selector(nextTracks)] && [queue.nextTracks isKindOfClass:NSArray.class]
            ? queue.nextTracks : nil;
        NSArray<SPTPlayerTrack *> *next = rawNext ? SGQueueHistoryFilterTracks(rawNext, NSUIntegerMax, NO) : nil;
        SPTPlayerState *state = SGPlayerState();
        if (![sig isEqual:[strongSelf stateSignatureFor:state]]) return;
        if (queueTrack && state.track && !SGQueueHistorySameSong(queueTrack, state.track)) {
            strongSelf->_completedFetchStateKey = sig;
            strongSelf->_lastFetchedUpcoming = nil;
            strongSelf->_lastFetchedUpcomingKey = nil;
            return;
        }
        // Without a revision the fetched order may already predate the current player report.
        BOOL cache = next.count && [queue respondsToSelector:@selector(revision)] && [queueRevision(state) isEqual:queue.revision];
        strongSelf->_lastFetchedUpcoming = cache ? [next copy] : nil;
        strongSelf->_lastFetchedUpcomingKey = cache ? sig.firstObject : nil;

        SPTPlayerTrack *current = queueTrack ?: state.track;
        SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
        BOOL holdEmpty = anyVisibleSessionHoldingEmpty();
        if (rawPrev && (rawPrev.count || !holdEmpty)) {
            [tracker notePast:rawPrev current:current authoritative:YES];
        }
        NSArray<SPTPlayerTrack *> *result = [tracker updateWithPast:rawPrev current:current holdEmpty:holdEmpty];
        if (!result.count) {
            strongSelf->_completedFetchStateKey = sig;
        } else {
            strongSelf->_completedFetchStateKey = nil;
        }
        [strongSelf applyTracksFromTrackerAnchoring:YES];
    } on:dispatch_get_main_queue()];
}

- (void)refreshNow {
    if (!historyFeatureEnabled()) {
        if (_active) [self deactivateRestoringOffset:YES];
        [self clearUpcomingCache];
        return;
    }
    [self discoverViewsIfNeeded];
    SPTPlayerState *state = SGPlayerState();
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    NSArray *sig = [self stateSignatureFor:state];
    BOOL stateChanged = ![_reportedStateKey isEqual:sig];
    if (stateChanged) {
        _reportedStateKey = sig;
        _lastFetchedUpcoming = nil;
        _lastFetchedUpcomingKey = nil;
        _completedFetchStateKey = nil;
        BOOL holdEmpty = anyVisibleSessionHoldingEmpty();
        NSArray *past = SGQueueHistoryStatePast(state);
        if (past.count || !holdEmpty) {
            [tracker updateWithPast:past current:state.track holdEmpty:holdEmpty];
        }
        if (_isVisible) [self syncQueueFromPlayer];
    } else if (_isVisible && !tracker.tracks.count && !_fetching &&
               ![_completedFetchStateKey isEqual:sig]) {
        [self syncQueueFromPlayer];
    }
    [self applyTracksFromTrackerAnchoring:YES];
}

- (void)logDiagnosticStateWithTrackCount:(NSUInteger)count editMode:(BOOL)editMode {
#if SG_DRIVER
    NSString *summary = [NSString stringWithFormat:@"active=%d tracks=%lu enabled=%d edit=%d peek=%d hidden=%d table=%d stack=%d top=%d slot=%.0f rest=%.0f",
        _active, (unsigned long)count, historyFeatureEnabled(), editMode, [self isInPeekMode],
        _tableView ? _tableView.hidden : -1, _tableView != nil, _stackView != nil, _tableTopConstraint != nil,
        _nowPlayingSlotHeight, [self restOffset]];
    if ([summary isEqualToString:_lastDiagSummary]) return;
    _lastDiagSummary = summary;
    SGLog(@"native queue history: %@", summary);
#else
    (void)count;
    (void)editMode;
#endif
}

- (nullable NSString *)topVisibleHistoryTrackKey {
    UITableView *table = _tableView;
    SGNativeQueueHistoryContainerView *container = _containerView;
    if (!table || !container || !container.rowViews.count) return nil;
    CGFloat visibleTop = table.contentOffset.y + table.adjustedContentInset.top + [container.inlineHeader preferredHeight];
    for (SGNativeQueueHistoryRowView *row in container.rowViews) {
        if (CGRectGetMaxY(row.frame) > visibleTop + 0.5 && row.track) {
            return SGQueueHistoryTrackKey(row.track);
        }
    }
    return nil;
}

- (void)applyTracksFromTrackerAnchoring:(BOOL)anchor {
    if (_reordering) {
        _deferredApply = YES;
        return;
    }
    if (_returning && _clearingReturn) {
        return;
    }
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    NSArray<SPTPlayerTrack *> *tracks = tracker.tracks ?: @[];
    [self measureNowPlayingSlot];
    BOOL editMode = [self isInEditMode];
    if (![self shouldBeActiveWithHistoryCount:tracks.count editMode:editMode]) {
        if (_active) [self deactivateRestoringOffset:YES];
        if (_isVisible) [self logDiagnosticStateWithTrackCount:tracks.count editMode:editMode];
        return;
    }
    if (_returning) return;

    BOOL wasActive = _active;
    BOOL tracksChanged = !wasActive || ![self tracks:_displayedTracks matchTracks:tracks];
    CGFloat prevRest = wasActive ? [self restOffset] : 0.0;
    CGFloat prevOffset = _tableView ? _tableView.contentOffset.y : 0.0;
    BOOL clampedAtRest = wasActive && [self restClampedByContentShrink];
    BOOL wasReadingHistory = anchor && wasActive && !clampedAtRest && prevOffset < prevRest - 1.5;
    BOOL wasInUpcoming = anchor && wasActive && prevOffset > prevRest + 1.5;
    NSString *anchorKey = wasReadingHistory ? [self topVisibleHistoryTrackKey] : nil;
    CGFloat anchorOffsetInRow = 0.0;
    if (anchorKey) {
        for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
            if ([SGQueueHistoryTrackKey(row.track) isEqualToString:anchorKey]) {
                anchorOffsetInRow = (prevOffset + _tableView.adjustedContentInset.top) - row.frame.origin.y;
                break;
            }
        }
    }

    _displayedTracks = [tracks copy];
    _active = YES;
    [self applyContainerAndConstraintsForTracks:tracks forcePlace:!wasActive || clampedAtRest];

    if (tracksChanged) {
        [self configureRowViewsForTracks:tracks];
    } else {
        for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
            [row refreshExplicitVisibility];
        }
    }

    if (wasActive && _tableView) {
        CGFloat newRest = [self restOffset];
        CGFloat deltaRest = newRest - prevRest;
        if (wasReadingHistory) {
            CGFloat targetY = MAX([self leastOffset], prevOffset + deltaRest);
            if (anchorKey) {
                for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
                    if ([SGQueueHistoryTrackKey(row.track) isEqualToString:anchorKey]) {
                        CGFloat anchoredY = (row.frame.origin.y + anchorOffsetInRow) - _tableView.adjustedContentInset.top;
                        targetY = MAX([self leastOffset], MIN(newRest, anchoredY));
                        break;
                    }
                }
            }
            [self setTableOffsetY:targetY animated:NO];
            _dragStart += (targetY - prevOffset);
        } else if (wasInUpcoming && fabs(deltaRest) > 0.5) {
            CGFloat shifted = MAX(newRest, prevOffset + deltaRest);
            [self setTableOffsetY:shifted animated:NO];
            _dragStart += deltaRest;
        }
    }
    _hasVisualStateMemo = NO;
    [self updateVisualState];
    [self recordSettledScrollState];
    if (!wasActive) {
        SGLog(@"native queue history: activated with %lu track(s)", (unsigned long)tracks.count);
    }
    [self logDiagnosticStateWithTrackCount:tracks.count editMode:editMode];
}

- (BOOL)tracks:(NSArray<SPTPlayerTrack *> *)a matchTracks:(NSArray<SPTPlayerTrack *> *)b {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) {
        if (a[i] != b[i] && ![SGQueueHistoryTrackKey(a[i]) isEqualToString:SGQueueHistoryTrackKey(b[i])]) {
            return NO;
        }
    }
    return YES;
}

#pragma mark - Activation, container, constraints & restoration

- (void)applyContainerAndConstraintsForTracks:(NSArray<SPTPlayerTrack *> *)tracks forcePlace:(BOOL)forcePlace {
    UITableView *table = _tableView;
    if (!table) return;

    _applyingLayout = YES;
    @try {
        if (!_containerView) {
            _containerView = [[SGNativeQueueHistoryContainerView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, 0)];
            __weak typeof(self) weakSelf = self;
            _containerView.inlineHeader.onClear = ^(UIButton *button) {
                [weakSelf confirmClearHistoryFrom:button];
            };
        }

        if (!_hasSavedStackClips && _stackView) {
            _originalStackClipsToBounds = _stackView.clipsToBounds;
            _hasSavedStackClips = YES;
            _stackView.clipsToBounds = NO;
        }
        if (_stackView && table.superview == _stackView.superview) {
            NSArray<UIView *> *siblings = table.superview.subviews;
            NSUInteger stackIdx = [siblings indexOfObjectIdenticalTo:_stackView];
            NSUInteger tableIdx = [siblings indexOfObjectIdenticalTo:table];
            if (stackIdx != NSNotFound && tableIdx != NSNotFound && stackIdx < tableIdx) {
                if (!_hasSavedStackSubviewIndex) {
                    _originalStackSubviewIndex = (NSInteger)stackIdx;
                    _hasSavedStackSubviewIndex = YES;
                }
                [table.superview insertSubview:_stackView aboveSubview:table];
            }
        }
        if (!_hasSavedCurrentTrackInteraction && _currentTrackContainerView) {
            _originalCurrentTrackTransform = _currentTrackContainerView.transform;
            _originalCurrentTrackInteraction = _currentTrackContainerView.userInteractionEnabled;
            _hasSavedCurrentTrackInteraction = YES;
        }
        if (!_hasSavedCurrentTrackA11yHidden && _currentTrackContainerView) {
            _originalCurrentTrackA11yHidden = _currentTrackContainerView.accessibilityElementsHidden;
            _hasSavedCurrentTrackA11yHidden = YES;
        }
        if (!_hasSavedCurrentTrackMask && _currentTrackContainerView) {
            _originalCurrentTrackMask = _currentTrackContainerView.layer.mask;
            _hasSavedCurrentTrackMask = YES;
        }
        if (!_hasSavedDecelerationRate) {
            _originalDecelerationRate = table.decelerationRate;
            _hasSavedDecelerationRate = YES;
        }
        if (!_hasSavedBottomInset) {
            _baseBottomInset = table.contentInset.bottom;
            _lastWrittenBottomInset = table.contentInset.bottom;
            _hasSavedBottomInset = YES;
        }
        if (_tableTopConstraint && !_hasSavedTableTopConstant) {
            _originalTableTopConstant = _tableTopConstraint.constant;
            _hasSavedTableTopConstant = YES;
        }

        CGFloat prevRest = [self restOffset];
        CGFloat stockDepth = _placed ? 0 : MAX(0, table.contentOffset.y - [self leastOffset]);
        BOOL wasAtRest = _placed && !forcePlace && fabs(table.contentOffset.y - prevRest) < 1.5;

        CGFloat width = table.bounds.size.width;
        _lastContainerWidth = width;
        [_containerView configureWithRowCount:tracks.count nowPlayingSlotHeight:_nowPlayingSlotHeight width:width];

        // Set tableHeaderView BEFORE updating constraints and layout passes.
        // Compare against _committedHeaderHeight (not pre-configure totalHeight) so trait-triggered
        // self-resizes of _containerView still notify UITableView of the new header height.
        BOOL headerNeedsReassign = (table.tableHeaderView != _containerView) ||
            (_committedHeaderHeight < 0.0) ||
            fabs(_containerView.totalHeight - _committedHeaderHeight) > 0.5;
        if (headerNeedsReassign) {
            table.tableHeaderView = _containerView;
            _committedHeaderHeight = _containerView.totalHeight;
            if (wasAtRest) _placed = NO;
        }

        if (_tableTopConstraint && _hasSavedTableTopConstant) {
            CGFloat delta = _nowPlayingSlotHeight;
            CGFloat target = _tableTopIsFirstItem ? (_originalTableTopConstant - delta) : (_originalTableTopConstant + delta);
            if (fabs(_tableTopConstraint.constant - target) > 0.5) {
                _tableTopConstraint.constant = target;
                [table.superview setNeedsLayout];
                [table.superview layoutIfNeeded];
            }
        }

        [self updateBottomInsetPadding];

        if (forcePlace || !_placed) {
            _placed = YES;
            [self setTableOffsetY:[self restOffset] + stockDepth animated:NO];
            [self updateBottomInsetPadding];
        }
        _hasVisualStateMemo = NO;
        [self updateVisualState];
        [self recordSettledScrollState];
    } @finally {
        _applyingLayout = NO;
    }
}

- (void)updateBottomInsetPadding {
    UITableView *table = _tableView;
    if (!table || !_active || !_hasSavedBottomInset) return;
    CGFloat currentBottom = table.contentInset.bottom;
    if (fabs(currentBottom - _lastWrittenBottomInset) > 0.5) {
        // An external owner updated contentInset.bottom; treat it as the new baseline.
        _baseBottomInset = currentBottom;
        _lastWrittenBottomInset = currentBottom;
    }
    CGFloat safeAreaBottom = MAX(0.0, table.adjustedContentInset.bottom - table.contentInset.bottom);
    CGFloat belowHistory = MAX(0.0, table.contentSize.height - _containerView.historyHeight);
    CGFloat needed = MAX(0.0, table.bounds.size.height - table.adjustedContentInset.top - safeAreaBottom - belowHistory);
    CGFloat target = MAX(_baseBottomInset, needed);
    if (fabs(currentBottom - target) > 0.5) {
        _lastWrittenBottomInset = target;
        UIEdgeInsets inset = table.contentInset;
        inset.bottom = target;
        table.contentInset = inset;
    }
}

- (void)deactivateRestoringOffset:(BOOL)restoreOffset {
    if (!_active && !_containerView.superview && !_hasSavedTableTopConstant) return;
    _applyingLayout = YES;
    @try {
        UITableView *table = _tableView;
        CGFloat oldOffset = table ? table.contentOffset.y : 0.0;
        // The table moves down by the Now Playing slot as its header is removed.
        CGFloat oldHistory = self.historyHeight;
        BOOL wasPlaced = _active;
        _active = NO;
        _placed = NO;
        _returning = NO;
        _clearingReturn = NO;
        _reordering = NO;
        _deferredApply = NO;
        _hasVisualStateMemo = NO;
        _hasResizeState = NO;
        _hasActiveRowCuts = NO;
        ++_returnGeneration;
        _displayedTracks = nil;
        [[SGNativeQueueHistoryMediaStore sharedStore] cancelLoadsForToken:self];
        [self restoreLayoutState];
        if (restoreOffset && wasPlaced && table) {
            CGFloat adjusted = MAX([self leastOffset], oldOffset - oldHistory);
            [self setTableOffsetY:adjusted animated:NO];
        }
        if (wasPlaced) {
            SGLog(@"native queue history: deactivated");
        }
    } @finally {
        _applyingLayout = NO;
    }
}

- (void)restoreLayoutState {
    UITableView *table = _tableView;
    [self restoreCurrentTrackViewState:_currentTrackContainerView];
    if (table && _hasSavedDecelerationRate) {
        table.decelerationRate = _originalDecelerationRate;
        _hasSavedDecelerationRate = NO;
    }
    if (_stackView && _hasSavedStackClips) {
        _stackView.clipsToBounds = _originalStackClipsToBounds;
        _hasSavedStackClips = NO;
    }
    if (_stackView && _hasSavedStackSubviewIndex && _stackView.superview) {
        NSUInteger count = _stackView.superview.subviews.count;
        NSInteger target = MAX(0, MIN(_originalStackSubviewIndex, (NSInteger)count - 1));
        [_stackView.superview insertSubview:_stackView atIndex:target];
        _hasSavedStackSubviewIndex = NO;
    }
    if (_tableTopConstraint && _hasSavedTableTopConstant) {
        _tableTopConstraint.constant = _originalTableTopConstant;
        _hasSavedTableTopConstant = NO;
        [table.superview setNeedsLayout];
        [table.superview layoutIfNeeded];
    }
    if (_pinnedHeaderView) {
        _pinnedHeaderView.hidden = YES;
        [_pinnedHeaderView removeFromSuperview];
    }
    if (_containerView) {
        _containerView.userInteractionEnabled = YES;
        _containerView.accessibilityElementsHidden = NO;
        _containerView.inlineHeader.alpha = 1.0;
        for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
            SGNativeQueueHistoryClearCutMask(row);
        }
        if (table && table.tableHeaderView == _containerView) {
            table.tableHeaderView = nil;
        }
    }
    if (table && _hasSavedBottomInset) {
        UIEdgeInsets inset = table.contentInset;
        if (inset.bottom == _lastWrittenBottomInset) {
            inset.bottom = _baseBottomInset;
            table.contentInset = inset;
        }
        _hasSavedBottomInset = NO;
    }
    _headerHiddenForPin = NO;
    _nowPlayingSlotHeight = 0.0;
    _committedHeaderHeight = -1.0;
}

#pragma mark - Row binding & artwork

- (void)configureRowViewsForTracks:(NSArray<SPTPlayerTrack *> *)tracks {
    NSArray<SGNativeQueueHistoryRowView *> *rows = _containerView.rowViews;
    SGNativeQueueHistoryMediaStore *media = SGNativeQueueHistoryMediaStore.sharedStore;
    CGFloat scale = _tableView.traitCollection.displayScale ?: UIScreen.mainScreen.scale;
    CGFloat sideInPx = 48.0 * MAX(1.0, scale);
    id<SGNativeQueueFetchingPlayer> player = activePlayer();
    BOOL canReplay = SGQueueHistoryCanReplay(player);
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    NSArray<SPTPlayerTrack *> *upcoming = canReplay ? [self currentUpcomingTracks] : @[];

    NSMutableArray<SPTPlayerTrack *> *needingMeta = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < rows.count && i < tracks.count; i++) {
        SGNativeQueueHistoryRowView *row = rows[i];
        SPTPlayerTrack *track = tracks[i];
        BOOL playable = canReplay && [tracker replayableTrackFor:track upcoming:upcoming player:player back:NULL] != nil;
        NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
        UIImage *cached = [media cachedCoverForTrack:track sideInPx:sideInPx];
        [row configureWithTrack:track
                          title:trackTitle(track)
                         artist:trackArtist(track)
                   explicitKind:SGNativeQueueHistoryExplicitKindForTrack(track)
                       playable:playable
                          cover:cached];
        row.onTap = ^(SPTPlayerTrack *tapped) {
            [weakSelf handleTapTrack:tapped];
        };
        row.menuProvider = ^NSArray<NSArray<UIAction *> *> *(SGNativeQueueHistoryRowView *sourceRow) {
            return [weakSelf menuGroupsForTrack:sourceRow.track sourceView:sourceRow];
        };

        if (!cached && uri.length) {
            __weak SGNativeQueueHistoryRowView *weakRow = row;
            NSString *expectedURI = uri;
            [media loadCoverForTrack:track sideInPx:sideInPx token:self completion:^(UIImage *image) {
                SGNativeQueueHistoryRowView *strongRow = weakRow;
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf || !strongSelf->_active || !strongRow || !image) return;
                NSString *rowURI = [strongRow.track respondsToSelector:@selector(URI)] ? nonEmptyURIString(strongRow.track.URI) : nil;
                if ([rowURI isEqualToString:expectedURI]) [strongRow setCoverImage:image];
            }];
        }
        [needingMeta addObject:track];
    }

    if (needingMeta.count) {
        [media requestMetadataIfNeededForTracks:needingMeta includeMenuFields:NO token:self completion:^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_active || !strongSelf->_containerView || !fetched.count) return;
            id<SGNativeQueueFetchingPlayer> currentPlayer = activePlayer();
            BOOL canReplayNow = SGQueueHistoryCanReplay(currentPlayer);
            NSArray<SPTPlayerTrack *> *upcomingNow = canReplayNow ? [strongSelf currentUpcomingTracks] : @[];
            SGQueueHistoryTracker *currentTracker = SGNativeQueueHistorySharedTracker();
            for (SGNativeQueueHistoryRowView *candidate in strongSelf->_containerView.rowViews) {
                NSString *candURI = [candidate.track respondsToSelector:@selector(URI)] ? nonEmptyURIString(candidate.track.URI) : nil;
                SGNativeQueueHistoryMeta *meta = candURI ? fetched[candURI] : nil;
                if (!meta) continue;
                UIImage *updatedCover = [media cachedCoverForTrack:candidate.track sideInPx:sideInPx];
                BOOL rowPlayable = canReplayNow &&
                    [currentTracker replayableTrackFor:candidate.track upcoming:upcomingNow player:currentPlayer back:NULL] != nil;
                [candidate configureWithTrack:candidate.track
                                        title:trackTitle(candidate.track) ?: meta.title
                                       artist:trackArtist(candidate.track) ?: meta.artist
                                 explicitKind:SGNativeQueueHistoryExplicitKindForTrack(candidate.track)
                                     playable:rowPlayable
                                        cover:updatedCover ?: (candidate.usesPlaceholder ? nil : candidate.coverView.image)];
                if (!updatedCover && meta.coverURL) {
                    __weak SGNativeQueueHistoryRowView *weakCand = candidate;
                    NSString *expectedURI = candURI;
                    [media loadCoverForTrack:candidate.track sideInPx:sideInPx token:strongSelf completion:^(UIImage *image) {
                        SGNativeQueueHistoryRowView *strongCand = weakCand;
                        typeof(self) innerSelf = weakSelf;
                        if (!innerSelf || !innerSelf->_active || !strongCand || !image) return;
                        NSString *cur = [strongCand.track respondsToSelector:@selector(URI)] ? nonEmptyURIString(strongCand.track.URI) : nil;
                        if ([cur isEqualToString:expectedURI]) [strongCand setCoverImage:image];
                    }];
                }
            }
        }];
    }
}

- (void)reloadMissingArtworkIfNeeded {
    if (!_active || !_containerView) return;
    BOOL forceAll = _artworkNeedsForceReload;
    _artworkNeedsForceReload = NO;
    SGNativeQueueHistoryMediaStore *media = SGNativeQueueHistoryMediaStore.sharedStore;
    CGFloat scale = _tableView.traitCollection.displayScale ?: UIScreen.mainScreen.scale;
    CGFloat sideInPx = 48.0 * MAX(1.0, scale);
    NSMutableArray<SPTPlayerTrack *> *needingMeta = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;

    for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
        SPTPlayerTrack *track = row.track;
        if (!track) continue;
        NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
        if (!uri.length) continue;
        BOOL missingTitle = !row.titleLabel.text.length;
        BOOL missingCover = !row.coverView.image || row.usesPlaceholder;
        if (forceAll || missingCover) {
            UIImage *cached = [media cachedCoverForTrack:track sideInPx:sideInPx];
            if (cached) {
                [row setCoverImage:cached];
            } else {
                __weak SGNativeQueueHistoryRowView *weakRow = row;
                NSString *expectedURI = uri;
                [media loadCoverForTrack:track sideInPx:sideInPx token:self completion:^(UIImage *image) {
                    SGNativeQueueHistoryRowView *strongRow = weakRow;
                    typeof(self) strongSelf = weakSelf;
                    if (!strongSelf || !strongSelf->_active || !strongRow || !image) return;
                    NSString *rowURI = [strongRow.track respondsToSelector:@selector(URI)] ? nonEmptyURIString(strongRow.track.URI) : nil;
                    if ([rowURI isEqualToString:expectedURI]) [strongRow setCoverImage:image];
                }];
            }
        }
        if (missingTitle || missingCover) {
            [needingMeta addObject:track];
        }
    }

    if (needingMeta.count) {
        [media requestMetadataIfNeededForTracks:needingMeta includeMenuFields:NO token:self completion:^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_active || !strongSelf->_containerView || !fetched.count) return;
            for (SGNativeQueueHistoryRowView *candidate in strongSelf->_containerView.rowViews) {
                NSString *candURI = [candidate.track respondsToSelector:@selector(URI)] ? nonEmptyURIString(candidate.track.URI) : nil;
                SGNativeQueueHistoryMeta *meta = candURI ? fetched[candURI] : nil;
                if (!meta) continue;
                UIImage *updatedCover = [media cachedCoverForTrack:candidate.track sideInPx:sideInPx];
                if (updatedCover) [candidate setCoverImage:updatedCover];
                if (!candidate.titleLabel.text.length && meta.title.length) {
                    id<SGNativeQueueFetchingPlayer> currentPlayer = activePlayer();
                    BOOL rowPlayable = SGQueueHistoryCanReplay(currentPlayer) &&
                        [SGNativeQueueHistorySharedTracker() replayableTrackFor:candidate.track
                                                                       upcoming:[strongSelf currentUpcomingTracks]
                                                                         player:currentPlayer
                                                                           back:NULL] != nil;
                    [candidate configureWithTrack:candidate.track
                                            title:meta.title
                                           artist:trackArtist(candidate.track) ?: meta.artist
                                     explicitKind:SGNativeQueueHistoryExplicitKindForTrack(candidate.track)
                                         playable:rowPlayable
                                            cover:updatedCover ?: (candidate.usesPlaceholder ? nil : candidate.coverView.image)];
                }
            }
        }];
    }
}

#pragma mark - Now Playing ride, mask & sticky History header

- (void)updateVisualState {
    UITableView *table = _tableView;
    if (!_active || !table || !_containerView) return;

    CGFloat offsetY = table.contentOffset.y;
    CGFloat adjustedTop = table.adjustedContentInset.top;
    CGRect tableBounds = table.bounds;
    CGFloat historyH = _containerView.historyHeight;
    CGFloat slotH = _nowPlayingSlotHeight;

    if (_hasVisualStateMemo &&
        fabs(offsetY - _memoOffsetY) < 0.01 &&
        fabs(adjustedTop - _memoAdjustedTop) < 0.01 &&
        CGRectEqualToRect(tableBounds, _memoTableBounds) &&
        fabs(historyH - _memoHistoryHeight) < 0.01 &&
        fabs(slotH - _memoNowPlayingSlotHeight) < 0.01) {
        return;
    }

    _hasVisualStateMemo = YES;
    _memoOffsetY = offsetY;
    _memoAdjustedTop = adjustedTop;
    _memoTableBounds = tableBounds;
    _memoHistoryHeight = historyH;
    _memoNowPlayingSlotHeight = slotH;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self updateCurrentTrackTransformAndMask];
    [self updatePinnedHeaderAndRowCuts];
    [CATransaction commit];
}

- (void)updateCurrentTrackTransformAndMask {
    UIView *currentTrack = _currentTrackContainerView;
    UITableView *table = _tableView;
    if (!currentTrack || !table) return;

    CGFloat rest = [self restOffset];
    CGFloat offsetY = table.contentOffset.y;
    CGFloat shift = pixelRound(rest - offsetY, table);

    // Keep resting History hidden from VoiceOver.
    if (_containerView) {
        BOOL hideHistoryA11y = (offsetY >= rest - 1.5);
        if (_containerView.accessibilityElementsHidden != hideHistoryA11y) {
            _containerView.accessibilityElementsHidden = hideHistoryA11y;
        }
    }

    if (_nowPlayingSlotHeight <= 0.0) {
        currentTrack.transform = CGAffineTransformIdentity;
        if (currentTrack.layer.mask == _currentTrackMask) {
            currentTrack.layer.mask = _originalCurrentTrackMask;
        }
        currentTrack.userInteractionEnabled = _originalCurrentTrackInteraction;
        currentTrack.accessibilityElementsHidden = _originalCurrentTrackA11yHidden;
        return;
    }

    currentTrack.transform = fabs(shift) < 0.01 ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0.0, shift);

    // Clip to the vertical band [tableView.top, tableView.bottom] whenever not fully inside.
    // Never unmask when !intersects: _stackView.clipsToBounds is NO and sits above tableView,
    // so unmasking would let Now Playing float over the Queue header or bottom controls.
    CGRect visibleBandInTable = table.bounds;
    CGRect bandInCurrent = [currentTrack convertRect:visibleBandInTable fromView:table];
    CGRect currentBounds = currentTrack.bounds;
    BOOL intersects = CGRectIntersectsRect(currentBounds, bandInCurrent);
    BOOL fullyInside = intersects && CGRectContainsRect(bandInCurrent, currentBounds);

    if (fullyInside) {
        if (currentTrack.layer.mask == _currentTrackMask) {
            currentTrack.layer.mask = _originalCurrentTrackMask;
        }
    } else {
        if (!_currentTrackMask) {
            _currentTrackMask = [CALayer layer];
            _currentTrackMask.backgroundColor = UIColor.blackColor.CGColor;
        }
        CGRect clippedMask = intersects
            ? CGRectMake(0.0, bandInCurrent.origin.y, currentBounds.size.width, MAX(0.0, bandInCurrent.size.height))
            : CGRectZero;
        if (!CGRectEqualToRect(_currentTrackMask.frame, clippedMask)) {
            _currentTrackMask.frame = clippedMask;
        }
        if (currentTrack.layer.mask != _currentTrackMask) {
            currentTrack.layer.mask = _currentTrackMask;
        }
    }

    BOOL scrolledAboveRest = offsetY > rest + 1.0;
    BOOL clippedOffScreen = !intersects || shift >= table.bounds.size.height - 1.0;
    BOOL interactive = _originalCurrentTrackInteraction && !scrolledAboveRest && !clippedOffScreen;
    currentTrack.userInteractionEnabled = interactive;
    currentTrack.accessibilityElementsHidden = _originalCurrentTrackA11yHidden || scrolledAboveRest || clippedOffScreen;
}

- (void)bringPinnedHeaderAboveContentInTable:(UITableView *)table {
    if (!_pinnedHeaderView || _pinnedHeaderView.superview != table) return;
    NSArray<UIView *> *subviews = table.subviews;
    NSUInteger idx = [subviews indexOfObjectIdenticalTo:_pinnedHeaderView];
    if (idx == NSNotFound) return;
    BOOL needsRaise = NO;
    for (NSUInteger i = idx + 1; i < subviews.count; i++) {
        if (!isScrollIndicatorView(subviews[i])) {
            needsRaise = YES;
            break;
        }
    }
    if (needsRaise) {
        [table bringSubviewToFront:_pinnedHeaderView];
    }
}

- (void)updatePinnedHeaderAndRowCuts {
    UITableView *table = _tableView;
    SGNativeQueueHistoryContainerView *container = _containerView;
    if (!table || !container) return;

    CGFloat topOfVisible = table.contentOffset.y + table.adjustedContentInset.top;
    CGFloat historyH = container.historyHeight;
    CGFloat headerH = [container.inlineHeader preferredHeight];
    BOOL shouldPin = topOfVisible > 0.5 && topOfVisible < historyH - 0.5;
    BOOL pinChanged = (shouldPin != _headerHiddenForPin);

    if (shouldPin) {
        if (!_pinnedHeaderView) {
            _pinnedHeaderView = [SGNativeQueueHistoryHeaderView new];
            _pinnedHeaderView.layer.zPosition = kPinnedZPosition;
            __weak typeof(self) weakSelf = self;
            _pinnedHeaderView.onClear = ^(UIButton *button) {
                [weakSelf confirmClearHistoryFrom:button];
            };
        }
        if (_pinnedHeaderView.superview != table) {
            [table addSubview:_pinnedHeaderView];
        }
        CGFloat pinnedY = MIN(topOfVisible, historyH - headerH);
        CGRect frame = CGRectMake(0.0, pinnedY, table.bounds.size.width, headerH);
        BOOL sizeChanged = !CGSizeEqualToSize(_pinnedHeaderView.frame.size, frame.size);
        if (!CGRectEqualToRect(_pinnedHeaderView.frame, frame)) {
            _pinnedHeaderView.frame = frame;
            if (sizeChanged) {
                [_pinnedHeaderView layoutIfNeeded];
            }
        }
        _pinnedHeaderView.hidden = NO;
        container.inlineHeader.alpha = 0.0;
        _headerHiddenForPin = YES;

        CGFloat cutInViewport = (pinnedY - topOfVisible) + headerH;
        BOOL anyMasked = NO;
        for (SGNativeQueueHistoryRowView *row in container.rowViews) {
            if (SGNativeQueueHistoryApplyCutMaskReturningMasked(row, table, cutInViewport)) {
                anyMasked = YES;
            }
        }
        _hasActiveRowCuts = anyMasked;
        [self bringPinnedHeaderAboveContentInTable:table];
    } else {
        if (_pinnedHeaderView) _pinnedHeaderView.hidden = YES;
        if (_headerHiddenForPin) {
            container.inlineHeader.alpha = 1.0;
            _headerHiddenForPin = NO;
        }
        if (_hasActiveRowCuts || pinChanged) {
            for (SGNativeQueueHistoryRowView *row in container.rowViews) {
                SGNativeQueueHistoryClearCutMask(row);
            }
            _hasActiveRowCuts = NO;
        }
    }

    if (pinChanged && UIAccessibilityIsVoiceOverRunning()) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,
                                        shouldPin ? _pinnedHeaderView : container.inlineHeader);
    }
}

#pragma mark - Scroll physics, reorder & offset remapping

- (void)setTableOffsetY:(CGFloat)y animated:(BOOL)animated {
    UITableView *table = _tableView;
    if (!table) return;
    _internalOffsetDepth++;
    @try {
        [table setContentOffset:CGPointMake(table.contentOffset.x, y) animated:animated];
    } @finally {
        _internalOffsetDepth--;
    }
}

- (void)armReturnFailsafe:(CFTimeInterval)timeout {
    _returning = YES;
    NSUInteger generation = ++_returnGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf && strongSelf->_returnGeneration == generation) {
            [strongSelf finishReturningAtRest:YES];
        }
    });
}

- (CGPoint)remappedContentOffsetForTable:(UITableView *)tableView
                         requestedOffset:(CGPoint)offset
                                animated:(BOOL)animated {
    if (_internalOffsetDepth > 0 || !_active || tableView != _tableView || self.historyHeight <= 0.0) {
        return offset;
    }
    CGFloat least = [self leastOffset];
    CGFloat rest = [self restOffset];
    if (!animated) {
        // Never intercept live user dragging, tracking, or deceleration frames (including reaching
        // historyOpenOffset == 0 or rubber-band bouncing past the top of History).
        if (userOwnsScroll(tableView)) {
            return offset;
        }
        // Only remap idle programmatic reset-to-top from at/below rest; never yank a user reading History.
        if (tableView.contentOffset.y < rest - 1.5) {
            return offset;
        }
        // During a deletion UIKit aligns the first row with the table top, past the Now Playing slot.
        if (tableView.contentOffset.y < rest + _nowPlayingSlotHeight &&
            fabs(offset.y - rest - _nowPlayingSlotHeight) < 0.5) {
            return CGPointMake(offset.x, MAX(rest, tableView.contentOffset.y));
        }
    } else {
        // Allow intentional status-bar scrollsToTop while reading History (unless returning to rest).
        if (!_returning && tableView.contentOffset.y < rest - 1.5 && offset.y <= least + 0.5) {
            return offset;
        }
    }
    BOOL targetsTop = (fabs(offset.y - least) <= 0.5) || (least >= -0.5 && fabs(offset.y) <= 0.5);
    if (targetsTop) {
        if (animated && fabs(tableView.contentOffset.y - rest) >= 0.5 && tableView.window && !reduceMotionEnabled()) {
            // Defer track-count height changes until Spotify's animated scroll-to-rest finishes so
            // the glide settles on the updated restOffset without leaking History.
            [self armReturnFailsafe:kReturnFailsafeSeconds];
        }
        return CGPointMake(offset.x, rest);
    }
    return offset;
}

- (void)tableDidChangeHidden:(BOOL)hidden {
    if (hidden && _active) {
        [self deactivateRestoringOffset:YES];
    } else if (!hidden && !_active && _isVisible && historyFeatureEnabled()) {
        [self refreshNow];
    }
}

- (void)tableDidLayoutSubviews {
    if (_applyingLayout) return;
    if (!historyFeatureEnabled()) {
        if (_active) [self deactivateRestoringOffset:YES];
        return;
    }
    if (_active) {
        BOOL editMode = [self isInEditMode];
        if (![self shouldBeActiveWithHistoryCount:_displayedTracks.count editMode:editMode]) {
            [self deactivateRestoringOffset:YES];
            return;
        }
        if (_reordering && _tableView && _tableView.contentOffset.y < [self restOffset] - 0.5) {
            [self setTableOffsetY:[self restOffset] animated:NO];
        }
        [self reconcileUpcomingRows];
        [self reconcileResizeFromHeight:_lastBoundsHeight toHeight:_tableView.bounds.size.height];
        [self updateVisualState];
    } else if (_isVisible && ![self isInEditMode]) {
        [self refreshNow];
        if (!_active) [self reconcileUpcomingRows];
    }
}

- (void)tableWillBeginReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath {
    (void)indexPath;
    _reordering = _tableView != nil;
}

- (void)tableDidEndReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath {
    (void)indexPath;
    _reordering = NO;
    if (_active && _tableView && _tableView.contentOffset.y < [self restOffset] - 0.5) {
        [self setTableOffsetY:[self restOffset] animated:NO];
        [self updateVisualState];
    }
    if (_isVisible && historyFeatureEnabled()) {
        _completedFetchStateKey = nil;
        [self syncQueueFromPlayer];
    }
    if (_deferredApply) {
        _deferredApply = NO;
        [self applyTracksFromTrackerAnchoring:YES];
    }
}

- (void)tableDidCancelReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath {
    (void)indexPath;
    _reordering = NO;
    if (_active && _tableView && _tableView.contentOffset.y < [self restOffset] - 0.5) {
        [self setTableOffsetY:[self restOffset] animated:NO];
        [self updateVisualState];
    }
    if (_deferredApply) {
        _deferredApply = NO;
        [self applyTracksFromTrackerAnchoring:YES];
    }
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (scrollView != _tableView) return;
    _upcomingAnchorUID = nil;
    if (!_active) return;
    _hasResizeState = NO;
    [self finishReturningAtRest:NO];
    _dragStart = scrollView.contentOffset.y;
    _hapticArmed = YES;
    SGPrepareFeedback(SGFeedbackDetent);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (!_active || scrollView != _tableView) return;
    if (_reordering) {
        CGFloat rest = [self restOffset];
        if (scrollView.contentOffset.y < rest - 0.5) {
            [self setTableOffsetY:rest animated:NO];
        }
    }
    [self updateVisualState];
    if (!scrollView.tracking) return;
    CGFloat rest = [self restOffset];
    CGFloat open = [self historyOpenOffset];
    CGFloat snapDist = scaledSnapDistance(rest, open);
    CGFloat y = scrollView.contentOffset.y;
    CGFloat pull = _dragStart >= rest ? (rest - y) : (y - open);
    if (pull < snapDist) {
        _hapticArmed = YES;
    } else if (_hapticArmed) {
        SGPlayFeedback(SGFeedbackDetent);
        _hapticArmed = NO;
    }
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView
                     withVelocity:(CGPoint)velocity
              targetContentOffset:(inout CGPoint *)targetContentOffset {
    if (!_active || scrollView != _tableView || !targetContentOffset) return;
    CGFloat rest = [self restOffset];
    CGFloat open = [self historyOpenOffset];
    CGFloat snapDist = scaledSnapDistance(rest, open);
    CGFloat y = scrollView.contentOffset.y;
    CGFloat height = scrollView.bounds.size.height;
    CGFloat start = _dragStart;
    CGFloat v = velocity.y;
    CGFloat proposed = targetContentOffset->y;
    CGFloat t = proposed;

    BOOL fromRest = start >= rest - 0.5;
    BOOL flicked = fabs(v) > 0.01;
    if (fromRest && y > rest && t < rest) {
        // Prevent downward flicks from Upcoming from overshooting unsnapped into History.
        t = rest;
    } else if (fromRest && flicked && v < 0.0) {
        if (y <= rest) t = open;
    } else if (!fromRest && flicked && v > 0.0) {
        if ((t > open + 0.5 || y >= open - 0.5) && t + height >= rest) t = rest;
    } else if (y < rest - 0.5 && open < y - 0.5) {
        if (fromRest) t = (rest - t >= snapDist) ? open : rest;
        else t = (y - open >= snapDist) ? rest : open;
    }

    if (_nowPlayingSlotHeight > 0.0 && t > rest + 0.5 && t < rest + _nowPlayingSlotHeight - 0.5) {
        t = rest + _nowPlayingSlotHeight;
    }
    targetContentOffset->y = t;
    scrollView.decelerationRate = fabs(t - proposed) > 0.5
        ? UIScrollViewDecelerationRateFast
        : UIScrollViewDecelerationRateNormal;
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    if (scrollView == _tableView) [self finishReturningAtRest:YES];
}

- (void)finishReturningAtRest:(BOOL)settle {
    if (!_returning) return;
    BOOL wasClearing = _clearingReturn;
    _returning = NO;
    _clearingReturn = NO;
    if (_containerView) _containerView.userInteractionEnabled = YES;
    // Mid-glide rows are not a reading anchor, particularly if the finger takes over a skipped row.
    [self applyTracksFromTrackerAnchoring:NO];
    UITableView *table = _tableView;
    if (settle && !wasClearing && _active && table && !table.dragging) {
        CGFloat rest = [self restOffset];
        if (fabs(table.contentOffset.y - rest) > 0.5) {
            [self setTableOffsetY:rest animated:NO];
        }
        _hasVisualStateMemo = NO;
        [self updateVisualState];
        [self recordSettledScrollState];
    }
}

- (void)returnToRestWithFailsafe:(CFTimeInterval)timeout {
    UITableView *table = _tableView;
    if (!_active || !table) {
        _clearingReturn = NO;
        if (_containerView) _containerView.userInteractionEnabled = YES;
        return;
    }
    CGFloat rest = [self restOffset];
    if (fabs(table.contentOffset.y - rest) < 0.5) {
        _clearingReturn = NO;
        if (_containerView) _containerView.userInteractionEnabled = YES;
        [self applyTracksFromTrackerAnchoring:NO];
        return;
    }
    if (!table.window || reduceMotionEnabled()) {
        [self setTableOffsetY:rest animated:NO];
        _clearingReturn = NO;
        if (_containerView) _containerView.userInteractionEnabled = YES;
        [self updateVisualState];
        [self applyTracksFromTrackerAnchoring:NO];
        return;
    }
    [self armReturnFailsafe:timeout];
    [self setTableOffsetY:rest animated:YES];
}

- (void)returnToRest {
    [self returnToRestWithFailsafe:kReturnFailsafeSeconds];
}

#pragma mark - Notifications

- (void)handleDJQueueDidChange {
    _lastFetchedUpcoming = nil;
    _lastFetchedUpcomingKey = nil;
    _completedFetchStateKey = nil;
    if (_isVisible && historyFeatureEnabled()) {
        [self refreshNow];
    }
}

- (void)acceptTrack:(SPTPlayerTrack *)track replaying:(SPTPlayerTrack *)replay current:(SPTPlayerTrack *)current skipped:(NSArray *)skipped {
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    if (skipped.count) [tracker hideTracks:skipped];
    [tracker carryTo:track replaying:replay current:current];
    if (_isVisible && _active && _tableView && (replay || _tableView.contentOffset.y < [self restOffset] - 1.5)) {
        [self returnToRest];
    }
}

- (void)awaitTrack:(SPTPlayerTrack *)track replaying:(SPTPlayerTrack *)replay skipped:(NSArray *)skipped {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *from = state.track;
    NSString *targetKey = SGQueueHistoryTrackKey(track);
    NSString *fromKey = SGQueueHistoryTrackKey(from);
    __weak id source = activePlayer();
    sPendingPick = nil;
    if (!targetKey || !fromKey || [fromKey isEqual:targetKey] || !source) return;
    NSArray *order = upcomingKey(state);
    // A void delegate can silently refuse a pick. Use the DJ player's landing window, not the shorter fetch deadline.
    CFTimeInterval deadline = CACurrentMediaTime() + SGQueueLandingSeconds;
    __weak typeof(self) weakSelf = self;
    sPendingPick = ^BOOL(SPTPlayerState *report) {
        if (!historyFeatureEnabled() || !source || source != activePlayer() || CACurrentMediaTime() >= deadline) return YES;
        NSString *playing = SGQueueHistoryTrackKey(report.track);
        if ([playing isEqual:fromKey]) return ![order isEqual:upcomingKey(report)];
        sPendingPick = nil;
        if ([playing isEqual:targetKey]) [weakSelf acceptTrack:track replaying:replay current:from skipped:skipped];
        return YES;
    };
}

- (void)handleAccountDidChange {
    _lastFetchedUpcoming = nil;
    _lastFetchedUpcomingKey = nil;
    _completedFetchStateKey = nil;
    _reportedStateKey = nil;
    _fetching = NO;
    _fetchingStateKey = nil;
    ++_fetchGeneration;
    [[SGNativeQueueHistoryMediaStore sharedStore] cancelLoadsForToken:self];
    if (_active) [self deactivateRestoringOffset:YES];
}

- (void)handleDidBecomeActive {
    if (!_isVisible || !historyFeatureEnabled()) return;
    [self refreshNow];
    [self reloadMissingArtworkIfNeeded];
}

- (void)handleArtworkOrFramingChanged:(nullable NSNotification *)note {
    (void)note;
    _artworkNeedsForceReload = YES;
    if (!_active || !_isVisible) return;
    [self reloadMissingArtworkIfNeeded];
}

- (void)handleContentSizeCategoryChanged {
    if (!_containerView) return;
    [_containerView refreshForContentSizeCategory];
    if (_pinnedHeaderView) [_pinnedHeaderView refreshForContentSizeCategory];
    if (_active) {
        [self measureNowPlayingSlot];
        [self applyContainerAndConstraintsForTracks:_displayedTracks ?: @[] forcePlace:NO];
    }
}

- (void)refreshExplicitOnly {
    if (!_active || !_containerView) return;
    for (SGNativeQueueHistoryRowView *row in _containerView.rowViews) {
        [row refreshExplicitVisibility];
    }
}

#pragma mark - Replay, selection & clear

- (NSArray<SPTPlayerTrack *> *)currentUpcomingTracks {
    SGDJPlayableSnapshot *dj = SGDJQueuePlayableSnapshot();
    if (dj || SGDJQueueHandlesSelection()) return dj.tracks ?: @[];
    SPTPlayerState *state = SGPlayerState();
    if (_lastFetchedUpcoming.count && queueRevision(state) && [_lastFetchedUpcomingKey isEqual:upcomingKey(state)]) {
        return _lastFetchedUpcoming;
    }
    return liveUpcoming(state);
}

- (void)handleTapTrack:(SPTPlayerTrack *)track {
    if (!track || _returning || !historyFeatureEnabled()) return;
    SGQueueHistoryTracker *tracker = SGNativeQueueHistorySharedTracker();
    id<SGNativeQueueFetchingPlayer> player = activePlayer();
    if (!SGQueueHistoryCanReplay(player)) return;

    NSArray<SPTPlayerTrack *> *upcoming = [self currentUpcomingTracks];
    BOOL back = NO;
    SPTPlayerTrack *resolved = [tracker replayableTrackFor:track upcoming:upcoming player:player back:&back];
    if (!resolved) return;

    NSUInteger at = back ? NSNotFound : [upcoming indexOfObjectIdenticalTo:resolved];
    if (!back && at == NSNotFound) return;
    SGDJPlayableSnapshot *dj = SGDJQueuePlayableSnapshot();
    if (!back && (dj || SGDJQueueHandlesSelection()) && (!dj || dj.tracks != upcoming)) return;
    SEL next = @selector(skipToNextTrackWithOptions:track:);
    if (!back && !dj && !SGWGMethodMatches(class_getInstanceMethod(object_getClass(player), next), "@", @[@"@", @"@"])) return;
    NSArray *skipped = !back && at ? [upcoming subarrayWithRange:NSMakeRange(0, at)] : @[];
    id command = nil;
    if (!back && dj) {
        sPendingPick = nil;
        SPTPlayerTrack *from = SGPlayerState().track;
        __weak typeof(self) weakSelf = self;
        BOOL issued = SGDJQueueSelectOccurrenceTracking(dj, at, ^(SPTPlayerTrack *playing) {
            typeof(self) session = weakSelf;
            if (historyFeatureEnabled() && session.tableView) {
                [session acceptTrack:playing replaying:track current:from skipped:skipped];
            }
        }, &command);
        if (!issued || !command) return;
        if (SGQueueHistorySameSong(resolved, SGPlayerState().track)) {
            [self acceptTrack:resolved replaying:track current:from skipped:skipped];
            return;
        }
    }
    [self awaitTrack:resolved replaying:track skipped:skipped];
    BOOL (^pending)(SPTPlayerState *) = sPendingPick;
    BOOL issued = YES;
    if (back) {
        issued = SGQueueHistoryReplayTrack(player, resolved, &command);
    } else if (!dj) {
        command = [player skipToNextTrackWithOptions:nil track:resolved];
        issued = command != nil;
    }
    if (!pending || sPendingPick != pending) return;
    if (!issued) sPendingPick = nil;
    else if (command) {
        __weak typeof(pending) weakPick = pending;
        SGQueueHistoryObserveFailure(command, ^{
            if (sPendingPick == weakPick) sPendingPick = nil;
        });
    }
}

- (nullable UIView *)hitTestStackView:(UIStackView *)stackView
                                point:(CGPoint)point
                            withEvent:(nullable UIEvent *)event
                           defaultHit:(nullable UIView *)defaultHit {
    if (!_active || stackView != _stackView) return defaultHit;
    UITableView *table = _tableView;
    UIView *currentTrack = _currentTrackContainerView;
    UIView *queueHeader = _queueHeaderView;

    if (defaultHit == stackView) return nil;

    if (defaultHit && currentTrack && [defaultHit isDescendantOfView:currentTrack] && table) {
        CGPoint ptInTable = [table convertPoint:point fromView:stackView];
        if (!CGRectContainsPoint(table.bounds, ptInTable)) {
            if (queueHeader) {
                CGPoint ptInHeader = [queueHeader convertPoint:point fromView:stackView];
                UIView *headerHit = [queueHeader hitTest:ptInHeader withEvent:event];
                if (headerHit) return headerHit;
            }
            return nil;
        }
        return defaultHit;
    }

    if (!defaultHit && currentTrack && currentTrack.userInteractionEnabled && table) {
        CGPoint ptInTable = [table convertPoint:point fromView:stackView];
        if (CGRectContainsPoint(table.bounds, ptInTable)) {
            CGPoint ptInCurrent = [currentTrack convertPoint:point fromView:stackView];
            UIView *currentHit = [currentTrack hitTest:ptInCurrent withEvent:event];
            if (currentHit) return currentHit;
        }
    }

    return defaultHit;
}

- (void)prepareUpcomingSelectionInTable:(UITableView *)tableView atIndexPath:(NSIndexPath *)indexPath {
    if (!historyFeatureEnabled() || !tableView || tableView != _tableView || !indexPath ||
        SGDJQueueHandlesSelection() || [self isInEditMode]) {
        return;
    }
    sPendingPick = nil;
    NSInteger sectionCount = [tableView numberOfSections];
    if (indexPath.section < 0 || indexPath.section >= sectionCount || indexPath.row < 0 ||
        indexPath.row >= [tableView numberOfRowsInSection:indexPath.section]) {
        return;
    }
    NSUInteger flat = (NSUInteger)indexPath.row;
    for (NSInteger section = 0; section < indexPath.section; section++) {
        NSInteger rowsInSection = [tableView numberOfRowsInSection:section];
        if (rowsInSection > 0) flat += (NSUInteger)rowsInSection;
    }
    NSArray<SPTPlayerTrack *> *upcoming = [self currentUpcomingTracks];
    if (flat >= upcoming.count) return;
    SPTPlayerTrack *target = upcoming[flat];
    NSArray<SPTPlayerTrack *> *skipped = flat > 0 ? [upcoming subarrayWithRange:NSMakeRange(0, flat)] : @[];
    [self awaitTrack:target replaying:nil skipped:skipped];
}

- (void)confirmClearHistoryFrom:(nullable UIView *)sourceView {
    UIViewController *presenter = topPresenterFrom(sourceView, _controller);
    if (!presenter || !presenter.viewIfLoaded.window || presenter.presentedViewController || presenter.transitionCoordinator) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:SGL(@"settings.player.queue.clear_history.message", @"Hide the history shown on this page? Your Spotify history and upcoming songs won't change.")
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.player.queue.clear", @"Clear")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        (void)action;
        [weakSelf clearHistory];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    UIView *anchor = sourceView.window ? sourceView : presenter.view;
    alert.popoverPresentationController.sourceView = anchor;
    alert.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentDark(alert);
    [presenter presentViewController:alert animated:YES completion:nil];
}

- (void)clearHistory {
    sPendingPick = nil;
    [[SGNativeQueueHistoryMediaStore sharedStore] clearHistoryCache];
    [SGNativeQueueHistorySharedTracker() clear];
    if (_active && _tableView && _tableView.contentOffset.y < [self restOffset] - 0.5 && _tableView.window && !reduceMotionEnabled()) {
        _clearingReturn = YES;
        if (_containerView) _containerView.userInteractionEnabled = NO;
        [self returnToRestWithFailsafe:kClearReturnFailsafeSeconds];
    } else {
        [self deactivateRestoringOffset:YES];
    }
}

#pragma mark - Context menu & actions

- (void)addTrackToQueue:(SPTPlayerTrack *)track {
    NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
    if (!uri || (!SGSpotifyValidURI(uri, @"track") && !SGSpotifyValidURI(uri, @"episode"))) return;
    id<SGNativeQueueFetchingPlayer> player = activePlayer();
    if (![player respondsToSelector:@selector(addToQueue:)]) return;
    NSURL *url = [NSURL URLWithString:uri];
    if (!url) return;
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    SEL makeSel = NSSelectorFromString(@"trackWithURI:andUID:");
    id fresh = [trackClass respondsToSelector:makeSel]
        ? ((id (*)(id, SEL, NSURL *, NSString *))objc_msgSend)(trackClass, makeSel, url, nil)
        : track;
    if (!fresh) return;
    void (^report)(BOOL) = ^(BOOL added) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (added) SGPlayFeedback(SGFeedbackAdd);
            [SGAlbumQueueNotice showIn:nil
                                 title:added ? SGL(@"settings.player.queue.added", @"Added to Queue")
                                             : SGL(@"settings.player.queue.add_failed", @"Could not add to the queue")
                                detail:nil
                                symbol:added ? @"text.line.last.and.arrowtriangle.forward" : @"exclamationmark.circle"];
        });
    };
    id task = [player addToQueue:fresh];
    SEL okSel = NSSelectorFromString(@"addCallback:");
    SEL errSel = NSSelectorFromString(@"addErrorCallback:");
    if (task && [task respondsToSelector:okSel] && [task respondsToSelector:errSel]) {
        ((id (*)(id, SEL, void (^)(id)))objc_msgSend)(task, okSel, ^(id value) { (void)value; report(YES); });
        ((id (*)(id, SEL, void (^)(NSError *)))objc_msgSend)(task, errSel, ^(NSError *error) { (void)error; report(NO); });
    } else {
        report(YES);
    }
}

- (void)shareTrackURL:(NSURL *)url from:(UIView *)source {
    if (!url) return;
    UIViewController *top = topPresenterFrom(source, _controller);
    if (!top) return;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    UIView *anchor = source.window ? source : top.view;
    sheet.popoverPresentationController.sourceView = anchor;
    sheet.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentAfterMenu(sheet);
}

- (nullable NSArray<NSArray<UIAction *> *> *)menuGroupsForTrack:(SPTPlayerTrack *)track sourceView:(UIView *)source {
    if (!track) return nil;
    NSString *uri = [track respondsToSelector:@selector(URI)] ? nonEmptyURIString(track.URI) : nil;
    BOOL song = SGSpotifyValidURI(uri, @"track");
    BOOL episode = SGSpotifyValidURI(uri, @"episode");
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class]
        ? track.metadata : nil;
    SGNativeQueueHistoryMeta *meta = uri ? [[SGNativeQueueHistoryMediaStore sharedStore] cachedMetadataForURI:uri] : nil;
    __weak typeof(self) weakSelf = self;
    __weak UIView *weakSource = source;
    UIAction *(^item)(NSString *, NSString *, dispatch_block_t) = ^UIAction *(NSString *title, NSString *symbol, dispatch_block_t then) {
        return [UIAction actionWithTitle:title
                                   image:[UIImage systemImageNamed:symbol]
                              identifier:nil
                                 handler:^(UIAction *action) { (void)action; then(); }];
    };

    NSMutableArray<UIAction *> *order = [NSMutableArray array];
    NSMutableArray<UIAction *> *places = [NSMutableArray array];
    if ((song || episode) && [activePlayer() respondsToSelector:@selector(addToQueue:)]) {
        [order addObject:item(SGL(@"settings.player.queue.add", @"Add to Queue"), @"text.line.last.and.arrowtriangle.forward", ^{
            [weakSelf addTrackToQueue:track];
        })];
    }

    NSString *album = validatedURI(nonEmptyURIString(metadata[@"album_uri"]) ?: meta.albumURI, @"album");
    NSString *artist = validatedURI(nonEmptyURIString(metadata[@"artist_uri"]) ?: meta.artistURI, @"artist");
    if (song && album) {
        [places addObject:item(SGL(@"settings.player.queue.go_album", @"Go to Album"), @"square.stack", ^{
            NSURL *albumURL = [NSURL URLWithString:album];
            if (albumURL) SGOpenSpotifyURI(albumURL);
        })];
    }
    if (song && artist) {
        [places addObject:item(SGL(@"settings.player.queue.go_artist", @"Go to Artist"), @"music.mic", ^{
            NSURL *artistURL = [NSURL URLWithString:artist];
            if (artistURL) SGOpenSpotifyURI(artistURL);
        })];
    }
    NSString *show = episode ? validatedURI(SGNativeQueueHistoryEpisodeShowURI(track) ?: meta.showURI, @"show") : nil;
    if (show) {
        [places addObject:item(SGL(@"settings.player.queue.go_show", @"Go to Show"), @"square.stack", ^{
            NSURL *showURL = [NSURL URLWithString:show];
            if (showURL) SGOpenSpotifyURI(showURL);
        })];
    }
    NSURL *link = shareURLForSpotifyURI(uri, song, episode);
    if (link) {
        [places addObject:item(SGL(@"common.share", @"Share"), @"square.and.arrow.up", ^{
            [weakSelf shareTrackURL:link from:weakSource];
        })];
    }

    NSMutableArray<NSArray<UIAction *> *> *groups = [NSMutableArray array];
    if (order.count) [groups addObject:order];
    if (places.count) [groups addObject:places];
    return groups.count ? groups : nil;
}

@end
