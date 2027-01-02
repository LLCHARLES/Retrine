#import "ExploreBrowse.h"
#import "ExploreExperienceView.h"
#import "ExploreModel.h"
#import "Search.h"
#import "SearchKeyboard.h"
#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlace.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGShowCover.h"
#import "Shared/SpotifyMetadata/SGSongCovers.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import <objc/runtime.h>

static const NSUInteger kExploreFollowedArtistLimit = 20;
static const NSUInteger kExploreArtistMetaBatchSize = 10;
static const NSTimeInterval kExploreCacheFreshnessSeconds = 10 * 60;
static const int64_t kExploreRecentWindowSeconds = 30 * 24 * 3600;

static char kControllerKey;
static char kExploreCacheKey;

@interface SGRExploreCachedData : NSObject
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *releases;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *artistNamesByURI;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *artistGenresByURI;
@property (nonatomic, copy) NSDictionary<NSString *, NSURL *> *artistPortraitsByURI;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *artistURIsByReleaseURI;
@property (nonatomic, copy) NSDictionary<NSString *, NSURL *> *trackCoversByURI;
@property (nonatomic) CFTimeInterval fetchedAt;
@property (nonatomic) BOOL complete;
@end

@implementation SGRExploreCachedData
@end

@interface SGRExploreListeningSummary : NSObject
@property (nonatomic, copy) NSArray<SGRExploreCardItem *> *topTracks;
@property (nonatomic, copy) NSArray<SGRExploreArtistItem *> *topArtists;
@property (nonatomic) NSUInteger playsGeneration;
@property (nonatomic) NSUInteger playsCount;
@end

@implementation SGRExploreListeningSummary
@end

static dispatch_queue_t sg_statsQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        queue = dispatch_queue_create("app.retrine.explore.stats", attr);
    });
    return queue;
}

static NSHashTable<SGRExploreController *> *sg_activeControllers(void) {
    static NSHashTable<SGRExploreController *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
    return table;
}

static NSCache<NSString *, UIImage *> *sg_imageCache(void) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 48;
    });
    return cache;
}

static NSString *canonicalTrackURI(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    return [raw hasPrefix:@"spotify:track:"] ? raw : nil;
}

static NSString *webLinkForSpotifyURI(NSString *uri) {
    if (![uri hasPrefix:@"spotify:"]) return uri;
    NSArray<NSString *> *parts = [uri componentsSeparatedByString:@":"];
    if (parts.count < 3) return uri;
    return [NSString stringWithFormat:@"https://open.spotify.com/%@/%@", parts[1], parts[2]];
}

@interface SGRExploreController () <SGPlayerStateObserver>
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, strong) SGRExploreExperienceView *experienceView;
@end

@implementation SGRExploreController {
    SGAccountScope *_account;
    SGSpotifyReleaseLoad *_releaseLoad;
    dispatch_block_t _cancelArtistPage;
    NSMutableArray<dispatch_block_t> *_cancelArtistMetaBatches;
    dispatch_block_t _cancelTrackMeta;
    NSMutableDictionary<NSString *, NSURLSessionDataTask *> *_inFlightImageTasks;
    SGRExploreCachedData *_cached;
    SGRExploreListeningSummary *_listeningSummary;
    NSUInteger _generation;
    NSUInteger _statsGeneration;
    NSUInteger _pendingStatsPlayGen;
    NSUInteger _pendingStatsCount;
    BOOL _statsInFlight;
    BOOL _fetchStarted;
    BOOL _releasesPending;
    NSUInteger _pendingArtistMetaBatches;
    BOOL _fetchHadError;
    BOOL _disappeared;
    BOOL _layoutUnavailable;
    BOOL _initialSyncDone;
    BOOL _observedCategoryCards;
    BOOL _commitScheduled;
    NSUInteger _snapshotVersion;
    NSUInteger _measuredSnapshotVersion;
    CGFloat _measuredWidth;
    CGFloat _cachedPreferredHeight;
}

- (instancetype)initWithOwner:(UIViewController *)owner {
    if (!(self = [super init])) return nil;
    _owner = owner;
    _cancelArtistMetaBatches = [NSMutableArray array];
    _inFlightImageTasks = [NSMutableDictionary dictionary];
    _experienceView = [SGRExploreExperienceView new];
    _experienceView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self wireCallbacks];
    [sg_activeControllers() addObject:self];
    SGAddPlayerStateObserver(self);
    [self syncPlayerState:SGPlayerState()];
    for (NSString *event in @[SGAccountDidChange, SGScopedHeadersDidChange, SGPlayLogDidChangeNotification, SGPlayLogDidEraseNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dataSourceDidChange:) name:event object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self cancelRequests];
    UICollectionView *list = _list;
    UIView *view = _experienceView;
    if (list) {
        if (NSThread.isMainThread) SGRExploreReleaseListInset(list, view);
        else dispatch_async(dispatch_get_main_queue(), ^{ SGRExploreReleaseListInset(list, view); });
    }
}

- (void)cancelRequests {
    _generation++;
    _statsGeneration++;
    _statsInFlight = NO;
    _initialSyncDone = NO;
    SGRExploreCancelDeferredInset(_list);
    if (_cancelArtistPage) _cancelArtistPage();
    _cancelArtistPage = nil;
    for (dispatch_block_t cancel in _cancelArtistMetaBatches) cancel();
    [_cancelArtistMetaBatches removeAllObjects];
    if (_cancelTrackMeta) _cancelTrackMeta();
    _cancelTrackMeta = nil;
    [_releaseLoad cancelTransfers];
    _releaseLoad = nil;
    for (NSURLSessionDataTask *task in _inFlightImageTasks.allValues) [task cancel];
    [_inFlightImageTasks removeAllObjects];
    if ((_releasesPending || _pendingArtistMetaBatches > 0 || _fetchStarted) && _cached && !_cached.complete) {
        _cached.fetchedAt = 0;
    }
    _releasesPending = NO;
    _pendingArtistMetaBatches = 0;
    _fetchHadError = NO;
    _fetchStarted = NO;
}

- (void)teardownDisabled {
    [self cancelRequests];
    _initialSyncDone = NO;
    _observedCategoryCards = NO;
    _listeningSummary = nil;
    [_experienceView purgeImages];
    _experienceView.snapshot = nil;
    _snapshotVersion++;
    [self scheduleCommitLayout];
}

- (BOOL)isActiveForWork {
    UIViewController *owner = _owner;
    UIView *view = owner.viewIfLoaded;
    BOOL hasWindow = (owner != nil && view != nil && view.window != nil);
    BOOL searching = hasWindow ? [self isActivelySearching] : NO;
    return SGRExploreShouldStayActive(
        SGEnabled(SGRKeySearchExploreCards),
        _disappeared,
        _layoutUnavailable,
        hasWindow,
        searching);
}

- (void)dataSourceDidChange:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([note.name isEqualToString:SGAccountDidChange] || self->_account != SGAccountScope.current) {
            [self cancelRequests];
            self->_account = nil;
            self->_cached = nil;
        }
        if ([note.name isEqualToString:SGPlayLogDidEraseNotification]) {
            self->_statsGeneration++;
            self->_statsInFlight = NO;
            self->_listeningSummary = nil;
        }
        if (![self isActiveForWork]) {
            if (!SGEnabled(SGRKeySearchExploreCards)) [self teardownDisabled];
            else [self cancelRequests];
            return;
        }
        [self scheduleListeningStatsIfNeeded];
        [self applyCurrentSnapshot];
        [self startRemoteFetchIfNeeded];
        [self scheduleCommitLayout];
    });
}

- (void)syncPlayerState:(SPTPlayerState *)state {
    NSMutableSet<NSString *> *active = [NSMutableSet set];
    if (state && !state.isPaused) {
        NSString *contextURI = SGURIString(state.contextURI);
        NSString *trackURI = SGURIString(state.track.URI);
        if (contextURI.length) [active addObject:contextURI];
        if (trackURI.length) [active addObject:trackURI];
    }
    _experienceView.playingURIs = active;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!SGEnabled(SGRKeySearchExploreCards)) return;
    [self syncPlayerState:state];
}

#pragma mark - Entry Points from SearchPage.x

+ (SGRExploreController *)controllerFor:(UIViewController *)controller create:(BOOL)create {
    if (!controller) return nil;
    SGRExploreController *existing = objc_getAssociatedObject(controller, &kControllerKey);
    if (existing || !create) return existing;
    existing = [[SGRExploreController alloc] initWithOwner:controller];
    objc_setAssociatedObject(controller, &kControllerKey, existing, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return existing;
}

+ (void)layoutUnavailableForController:(UIViewController *)controller {
    SGRExploreController *ctrl = [self controllerFor:controller create:NO];
    if (!ctrl) return;
    ctrl->_layoutUnavailable = YES;
    [ctrl cancelRequests];
    [ctrl scheduleCommitLayout];
}

+ (void)layoutForController:(UIViewController *)controller list:(UICollectionView *)list headerRow:(UIView *)row {
    if (!controller || !list) return;
    BOOL enabled = SGEnabled(SGRKeySearchExploreCards);
    SGRExploreController *ctrl = [self controllerFor:controller create:enabled];
    if (!ctrl) return;
    ctrl->_layoutUnavailable = NO;
    if (ctrl.list != list) {
        UICollectionView *previousList = ctrl.list;
        if (previousList) {
            SGRExploreReleaseListInset(previousList, ctrl->_experienceView);
        }
        ctrl.list = list;
        ctrl->_observedCategoryCards = NO;
        ctrl->_initialSyncDone = NO;
    }
    if (!enabled) {
        [ctrl teardownDisabled];
        return;
    }
    // Always evaluate Search/active state (never bypass isActivelySearching while scrolling).
    if (![ctrl isActiveForWork]) {
        [ctrl cancelRequests];
        [ctrl scheduleCommitLayout];
        return;
    }
    if (!ctrl->_initialSyncDone) {
        ctrl->_initialSyncDone = YES;
        [ctrl syncPlayerState:SGPlayerState()];
        [ctrl scheduleListeningStatsIfNeeded];
        [ctrl applyCurrentSnapshot];
        [ctrl startRemoteFetchIfNeeded];
    } else if (!ctrl->_experienceView.snapshot) {
        [ctrl applyCurrentSnapshot];
    }

    // Never synchronously mutate contentInset inside viewDidLayoutSubviews: coalesce an async
    // commit only when ownership, height, width, or idle pending-reconcile state requires work.
    CGFloat width = list.bounds.size.width;
    BOOL hasData = (ctrl->_experienceView.snapshot && !ctrl->_experienceView.snapshot.isEmpty && width > 0);
    CGFloat committed = 0;
    BOOL owned = SGRExploreIsListInsetOwned(list, &committed);
    BOOL isScrolling = list.dragging || list.decelerating;
    BOOL needsMeasure = (ctrl->_measuredSnapshotVersion != ctrl->_snapshotVersion || fabs(ctrl->_measuredWidth - width) >= 0.5);
    BOOL needsCommit = (hasData != owned) || needsMeasure || (!isScrolling && SGRExploreHasDeferredInset(list));
    if (!needsCommit && hasData && fabs(ctrl->_cachedPreferredHeight - committed) >= 0.5) {
        needsCommit = YES;
    }
    if (needsCommit) {
        [ctrl scheduleCommitLayout];
    }
}

+ (void)didAppearForController:(UIViewController *)controller {
    SGRExploreController *ctrl = [self controllerFor:controller create:SGEnabled(SGRKeySearchExploreCards)];
    if (!ctrl) return;
    ctrl->_disappeared = NO;
    ctrl->_initialSyncDone = NO;
    if (!SGEnabled(SGRKeySearchExploreCards)) {
        [ctrl teardownDisabled];
        return;
    }
    if (![ctrl isActiveForWork]) {
        [ctrl scheduleCommitLayout];
        return;
    }
    ctrl->_initialSyncDone = YES;
    [ctrl syncPlayerState:SGPlayerState()];
    [ctrl scheduleListeningStatsIfNeeded];
    [ctrl applyCurrentSnapshot];
    [ctrl startRemoteFetchIfNeeded];
    [ctrl scheduleCommitLayout];
}

+ (void)willDisappearForController:(UIViewController *)controller {
    SGRExploreController *ctrl = [self controllerFor:controller create:NO];
    if (!ctrl) return;
    ctrl->_disappeared = YES;
    ctrl->_initialSyncDone = NO;
    [ctrl cancelRequests];
}

+ (void)preferencesDidChange {
    BOOL enabled = SGEnabled(SGRKeySearchExploreCards);
    for (SGRExploreController *ctrl in sg_activeControllers().allObjects) {
        if (!enabled) {
            [ctrl teardownDisabled];
            continue;
        }
        if (SGRSearchHidesKind(SGRSearchContentGenre)) {
            ctrl->_observedCategoryCards = NO;
        }
        if (![ctrl isActiveForWork]) {
            [ctrl cancelRequests];
            [ctrl scheduleCommitLayout];
            continue;
        }
        ctrl->_initialSyncDone = YES;
        [ctrl syncPlayerState:SGPlayerState()];
        [ctrl scheduleListeningStatsIfNeeded];
        [ctrl applyCurrentSnapshot];
        [ctrl startRemoteFetchIfNeeded];
        [ctrl scheduleCommitLayout];
    }
}

#pragma mark - Callbacks & Actions

- (void)wireCallbacks {
    __weak typeof(self) weakSelf = self;
    _experienceView.onPlayCard = ^(SGRExploreCardItem *item) {
        [weakSelf playCardItem:item];
    };
    _experienceView.onSelectCard = ^(SGRExploreCardItem *item) {
        [weakSelf openSpotifyURI:item.uri];
    };
    _experienceView.onMoreCard = ^(SGRExploreCardItem *item, UIView *sourceView) {
        [weakSelf presentMoreMenuForItem:item sourceView:sourceView];
    };
    _experienceView.onPlayHotList = ^(NSArray<SGRExploreCardItem *> *items, BOOL shuffled) {
        [weakSelf playHotItems:items shuffled:shuffled];
    };
    _experienceView.onOpenWhatsHot = ^(NSString *category) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        for (SGRExploreCardItem *item in strongSelf->_experienceView.visibleHotItems) {
            if (SGRExploreIsActionableURI(item.uri)) {
                [strongSelf openSpotifyURI:item.uri];
                break;
            }
        }
    };
    _experienceView.onSelectArtist = ^(SGRExploreArtistItem *artist) {
        [weakSelf openArtist:artist];
    };
    _experienceView.onSelectMoodTile = ^(SGRExploreMoodTile *tile) {
        if (SGRExploreIsActionableURI(tile.uri)) [weakSelf openSpotifyURI:tile.uri];
    };
    _experienceView.onHeightDidChange = ^(CGFloat height) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_snapshotVersion++;
        [strongSelf scheduleCommitLayout];
    };
}

- (void)playCardItem:(SGRExploreCardItem *)item {
    NSString *uri = item.uri;
    if (!SGRExploreIsActionableURI(uri)) return;
    SPTPlayerState *state = SGPlayerState();
    id<SPTPlayer> player = SGPlayer();
    NSString *currentContext = SGURIString(state.contextURI);
    NSString *currentTrack = SGURIString(state.track.URI);
    if (SGRExploreURIMatchesPlayback(uri, currentContext, currentTrack, NO)) {
        if (state.isPaused) [player resume:nil];
        else [player pause:nil];
        return;
    }
    BOOL started = [uri hasPrefix:@"spotify:track:"] ? SGPlaySong(uri) : SGPlayContext(uri);
    if (!started) [self openSpotifyURI:uri];
}

- (void)playHotItems:(NSArray<SGRExploreCardItem *> *)items shuffled:(BOOL)shuffled {
    if (!items.count) return;
    NSMutableArray<SPTPlayerTrack *> *tracks = [NSMutableArray array];
    NSMutableArray<SGRExploreCardItem *> *actionable = [NSMutableArray array];
    Class trackCls = NSClassFromString(@"SPTPlayerTrack");
    BOOL canMakeTrack = [trackCls instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)];
    for (SGRExploreCardItem *item in items) {
        if (SGRExploreIsActionableURI(item.uri)) [actionable addObject:item];
        NSString *trackURI = canonicalTrackURI(item.uri);
        if (!trackURI || !canMakeTrack) continue;
        NSURL *url = [NSURL URLWithString:trackURI];
        if (!url) continue;
        SPTPlayerTrack *track = [[trackCls alloc] initWithURI:url albumURI:nil artistURI:nil andUID:NSUUID.UUID.UUIDString];
        if (track) [tracks addObject:track];
    }
    if (tracks.count) {
        id<SGContextPlayer> player = SGPlayer();
        NSURL *page = [NSURL URLWithString:@"spotify:search"];
        SPTPlayerContext *context = SGTrackContext(tracks, page);
        SPTPlayOptions *options = SGTrackPlayOptions(nil, @(0), shuffled);
        if (context && options && [player respondsToSelector:@selector(playContext:options:)]) {
            [player playContext:context options:options];
            return;
        }
    }
    if (!actionable.count) return;
    NSUInteger pick = shuffled && actionable.count > 1 ? arc4random_uniform((uint32_t)actionable.count) : 0;
    [self playCardItem:actionable[pick]];
}

- (void)openSpotifyURI:(NSString *)uri {
    if (!SGRExploreIsActionableURI(uri)) return;
    NSURL *url = [NSURL URLWithString:uri];
    if (url) SGOpenSpotifyURI(url);
}

- (void)openArtist:(SGRExploreArtistItem *)artist {
    if (SGRExploreIsActionableURI(artist.uri)) {
        [self openSpotifyURI:artist.uri];
        return;
    }
    if (!artist.name.length) return;
    NSString *encoded = [artist.name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    if (encoded.length) {
        NSURL *url = [NSURL URLWithString:[@"spotify:search:" stringByAppendingString:encoded]];
        if (url) SGOpenSpotifyURI(url);
    }
}

- (void)presentMoreMenuForItem:(SGRExploreCardItem *)item sourceView:(UIView *)sourceView {
    UIViewController *presenter = _owner;
    if (!presenter || !item || !SGRExploreIsActionableURI(item.uri)) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.title
                                                                   message:item.subtitle
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    SPTPlayerState *state = SGPlayerState();
    BOOL isPlaying = SGRExploreURIMatchesPlayback(item.uri, SGURIString(state.contextURI), SGURIString(state.track.URI), state.isPaused);
    NSString *playActionTitle = isPlaying
        ? SGL(@"explore.action.pause", @"Pause")
        : SGL(@"explore.action.play", @"Play");
    [sheet addAction:[UIAlertAction actionWithTitle:playActionTitle
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) { [weakSelf playCardItem:item]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"explore.action.open_in_spotify", @"Open in Spotify")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) { [weakSelf openSpotifyURI:item.uri]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"explore.action.copy_link", @"Copy link")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        UIPasteboard.generalPasteboard.string = webLinkForSpotifyURI(item.uri);
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover && sourceView) {
        popover.sourceView = sourceView;
        popover.sourceRect = sourceView.bounds;
    }
    SGPresentDark(sheet);
    [presenter presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Live Data Extraction (Real Data Only)

- (BOOL)listHasCategoryCards {
    if (SGRSearchHidesKind(SGRSearchContentGenre)) {
        _observedCategoryCards = NO;
        return NO;
    }
    // Latch once observed on this list so cells scrolling below the fold under a tall Explore
    // header do not oscillate showsBrowseCategoriesHeader or force repeated subview walks.
    if (_observedCategoryCards) return YES;
    if (SGRExploreListHasVisibleCategoryCards(_list, NO)) {
        _observedCategoryCards = YES;
        return YES;
    }
    return NO;
}

- (BOOL)isActivelySearching {
    UIViewController *owner = _owner;
    UIView *view = owner.viewIfLoaded;
    UIWindow *window = view.window;
    if (!owner || !view || !window) return NO;
    if (SGRSearchTextResponder(window) != nil) return YES;
    if (SGRSearchBelowTop(owner)) return YES;
    // Detect active search results list overlaying Browse inside the same controller hierarchy.
    Class resultsListClass = NSClassFromString(@"_TtC18Search_FeatureImpl29TouchCancellingCollectionView");
    if (resultsListClass) {
        UIView *results = SGFirstView(view, ^BOOL(UIView *v) {
            return [v isKindOfClass:resultsListClass] && !v.hidden && v.alpha > 0.05 && !CGRectIsEmpty(v.bounds);
        });
        if (results) return YES;
    }
    return NO;
}

- (void)scheduleListeningStatsIfNeeded {
    if (![self isActiveForWork]) return;
    SGPlayLog *log = SGListeningLog();
    NSArray<SGPlay *> *plays = log.plays;
    NSUInteger playGen = log.playsGeneration;
    NSUInteger playCount = plays.count;

    if (!playCount) {
        _statsGeneration++;
        _listeningSummary = nil;
        _statsInFlight = NO;
        return;
    }
    if (_listeningSummary &&
        _listeningSummary.playsGeneration == playGen &&
        _listeningSummary.playsCount == playCount) {
        return;
    }
    if (_statsInFlight && _pendingStatsPlayGen == playGen && _pendingStatsCount == playCount) {
        return;
    }

    NSUInteger gen = ++_statsGeneration;
    _statsInFlight = YES;
    _pendingStatsPlayGen = playGen;
    _pendingStatsCount = playCount;
    NSDate *now = NSDate.date;
    NSString *hitsTag = SGL(@"explore.filter.hits", @"Hits");
    __weak typeof(self) weakSelf = self;

    dispatch_async(sg_statsQueue(), ^{
        int64_t cutoff = (int64_t)now.timeIntervalSince1970 - kExploreRecentWindowSeconds;
        SGStats *stats = SGStatsSince(plays, cutoff, 16);
        if (!stats.tracks.count && !stats.artists.count) {
            stats = SGStatsSince(plays, 0, 16);
        }

        // Index latest actionable track URI per track key off the main thread.
        NSMutableDictionary<NSString *, NSString *> *uriByTrackKey = [NSMutableDictionary dictionary];
        for (SGPlay *play in plays.reverseObjectEnumerator) {
            if (!SGRExploreIsActionableURI(play.uri) || !play.title.length) continue;
            NSString *key = SGTrackKey(play);
            if (key.length && !uriByTrackKey[key]) uriByTrackKey[key] = play.uri;
        }

        NSMutableArray<SGRExploreCardItem *> *topTracks = [NSMutableArray array];
        NSUInteger rank = 1;
        for (SGStatEntry *entry in stats.tracks) {
            if (!entry.name.length) continue;
            SGPlay *probe = [SGPlay new];
            probe.title = entry.name;
            probe.artist = entry.detail ?: @"";
            NSString *trackURI = uriByTrackKey[SGTrackKey(probe)];
            if (!SGRExploreIsActionableURI(trackURI)) continue;
            SGRExploreCardItem *item = [SGRExploreCardItem new];
            item.uri = trackURI;
            item.title = entry.name;
            item.subtitle = entry.detail;
            item.kind = SGRExploreItemKindTrack;
            item.rank = rank++;
            item.categoryTags = @[hitsTag];
            [topTracks addObject:item];
        }

        NSMutableArray<SGRExploreArtistItem *> *topArtists = [NSMutableArray array];
        for (SGStatEntry *entry in stats.artists) {
            if (!entry.name.length) continue;
            SGRExploreArtistItem *artist = [SGRExploreArtistItem new];
            artist.name = entry.name;
            artist.playCount = entry.plays;
            [topArtists addObject:artist];
        }

        SGRExploreListeningSummary *summary = [SGRExploreListeningSummary new];
        summary.topTracks = topTracks;
        summary.topArtists = topArtists;
        summary.playsGeneration = playGen;
        summary.playsCount = playCount;

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_statsGeneration != gen) return;
            strongSelf->_statsInFlight = NO;
            if (![strongSelf isActiveForWork]) return;
            strongSelf->_listeningSummary = summary;
            [strongSelf applyCurrentSnapshot];
            [strongSelf scheduleCommitLayout];
        });
    });
}

- (void)applyCurrentSnapshot {
    if (![self isActiveForWork]) return;
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = NSTimeZone.localTimeZone;
    NSDate *now = NSDate.date;

    NSMutableArray<SGRExploreCardItem *> *rawCarousel = [NSMutableArray array];
    NSMutableArray<SGRExploreCardItem *> *rawHot = [NSMutableArray array];

    // Map real artist name -> URI from cached artist metadata.
    NSMutableDictionary<NSString *, NSString *> *artistURIByLowerName = [NSMutableDictionary dictionary];
    [_cached.artistNamesByURI enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSString *name, BOOL *stop) {
        if (name.length) artistURIByLowerName[name.lowercaseString] = uri;
    }];

    // 1. Real followed-artist releases (carousel + recent releases in What's hot).
    for (SGSpotifyRelease *rel in _cached.releases) {
        if (!rel.title.length || !SGRExploreIsActionableURI(rel.uri)) continue;
        SGRExploreCardItem *card = [SGRExploreCardItem new];
        card.uri = rel.uri;
        card.title = rel.title;
        card.subtitle = rel.artists.length ? rel.artists : rel.artist;
        card.releaseDate = SGRExploreParseReleaseDate(rel.date, cal);
        card.imageURL = rel.image;
        if (rel.kind == SGAlbums || rel.kind == SGCompilations) card.kind = SGRExploreItemKindAlbum;
        else if (rel.kind == SGSingles) card.kind = rel.ep ? SGRExploreItemKindEP : SGRExploreItemKindSingle;
        else card.kind = SGRExploreItemKindAlbum;

        card.genre = SGRExploreResolveReleaseGenre(
            rel.uri,
            rel.editions,
            rel.artistIDs,
            rel.artist,
            _cached.artistURIsByReleaseURI,
            artistURIByLowerName,
            _cached.artistGenresByURI);
        [rawCarousel addObject:card];

        if (rawHot.count < 16) {
            [rawHot addObject:card];
        }
    }

    // 2. Real local Listening Stats computed off the main thread.
    NSMutableArray<SGRExploreArtistItem *> *playedArtists = [NSMutableArray array];
    if (_listeningSummary) {
        NSMutableArray<SGRExploreCardItem *> *statTracks = [NSMutableArray arrayWithCapacity:_listeningSummary.topTracks.count];
        for (SGRExploreCardItem *track in _listeningSummary.topTracks) {
            if (!SGRExploreIsActionableURI(track.uri)) continue;
            SGRExploreCardItem *copy = [SGRExploreCardItem new];
            copy.uri = track.uri;
            copy.title = track.title;
            copy.subtitle = track.subtitle;
            copy.kind = track.kind;
            copy.rank = track.rank;
            copy.categoryTags = track.categoryTags;
            copy.imageURL = _cached.trackCoversByURI[track.uri];
            [statTracks addObject:copy];
        }
        if (statTracks.count) {
            rawHot = [[statTracks arrayByAddingObjectsFromArray:rawHot] mutableCopy];
        }

        for (SGRExploreArtistItem *entry in _listeningSummary.topArtists) {
            SGRExploreArtistItem *artist = [SGRExploreArtistItem new];
            artist.name = entry.name;
            artist.playCount = entry.playCount;
            NSString *uri = artistURIByLowerName[entry.name.lowercaseString];
            artist.uri = uri;
            artist.imageURL = uri.length ? _cached.artistPortraitsByURI[uri] : nil;
            [playedArtists addObject:artist];
        }
    }

    NSMutableArray<SGRExploreArtistItem *> *followedArtists = [NSMutableArray array];
    [_cached.artistNamesByURI enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSString *name, BOOL *stop) {
        if (!name.length) return;
        SGRExploreArtistItem *artist = [SGRExploreArtistItem new];
        artist.uri = uri;
        artist.name = name;
        artist.imageURL = _cached.artistPortraitsByURI[uri];
        [followedArtists addObject:artist];
    }];

    NSString *artistsSubtitle = nil;
    NSArray<SGRExploreArtistItem *> *selectedArtists = SGRExploreSelectTopArtists(
        playedArtists,
        followedArtists,
        SGL(@"explore.section.top_artists.subtitle", @"Most played in your library"),
        &artistsSubtitle);

    // 3. Fallback real player state item for carousel only if no followed releases exist yet.
    if (!rawCarousel.count) {
        SPTPlayerState *state = SGPlayerState();
        NSMutableArray<SPTPlayerTrack *> *candidates = [NSMutableArray array];
        if (state.track) [candidates addObject:state.track];
        NSArray<SPTPlayerTrack *> *upcoming = SGPlayerUpcomingTracks(state, 5);
        if (upcoming.count) [candidates addObjectsFromArray:upcoming];
        for (SPTPlayerTrack *track in candidates) {
            NSDictionary *meta = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
            if (![meta isKindOfClass:NSDictionary.class]) continue;
            NSString *albumTitle = [meta[@"album_title"] isKindOfClass:NSString.class] ? meta[@"album_title"] : nil;
            NSString *title = albumTitle.length ? albumTitle : ([track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil);
            if (!title.length) continue;
            NSString *albumURI = SGTrackAlbumURI(track);
            NSString *uri = albumURI.length ? albumURI : SGURIString(track.URI);
            if (!SGRExploreIsActionableURI(uri)) continue;
            SGRExploreCardItem *card = [SGRExploreCardItem new];
            card.uri = uri;
            card.title = title;
            card.subtitle = [meta[@"artist_name"] isKindOfClass:NSString.class] ? meta[@"artist_name"] : nil;
            card.kind = albumURI.length ? SGRExploreItemKindAlbum : SGRExploreItemKindTrack;
            NSString *img = [meta[@"image_url"] isKindOfClass:NSString.class] ? meta[@"image_url"] : nil;
            if ([img hasPrefix:@"spotify:image:"]) {
                card.imageURL = SGSongCoverURL([img substringFromIndex:14]);
            } else if ([img hasPrefix:@"https://"]) {
                card.imageURL = [NSURL URLWithString:img];
            }
            [rawCarousel addObject:card];
        }
    }

    SGRExploreSnapshot *snapshot = SGRExploreBuildSnapshot(rawCarousel, rawHot, selectedArtists, artistsSubtitle, nil, now, cal);
    _experienceView.referenceDate = now;
    _experienceView.calendar = cal;
    _experienceView.showsBrowseCategoriesHeader = (!snapshot.isEmpty && [self listHasCategoryCards]);
    _experienceView.snapshot = snapshot;
    _snapshotVersion++;

    [self fetchMissingImagesForSnapshot:snapshot];
    [self fetchMissingTrackCoversForSnapshot:snapshot];
}

#pragma mark - Async Real Spotify Metadata Fetch

- (void)startRemoteFetchIfNeeded {
    if (![self isActiveForWork]) return;
    SGAccountScope *account = SGAccountScope.current;
    if (_fetchStarted || !account || account != SGSpclientHeaderAccount()) return;

    SGRExploreCachedData *existing = objc_getAssociatedObject(account, &kExploreCacheKey);
    if (existing && existing.complete && CACurrentMediaTime() - existing.fetchedAt < kExploreCacheFreshnessSeconds) {
        _account = account;
        _cached = existing;
        _fetchStarted = YES;
        [self applyCurrentSnapshot];
        [self scheduleCommitLayout];
        return;
    }

    NSData *body = [account artistPageRequestAfter:nil limit:kExploreFollowedArtistLimit];
    if (!body) return;
    _account = account;
    _fetchStarted = YES;
    NSUInteger gen = _generation;
    __weak typeof(self) weakSelf = self;
    _cancelArtistPage = SGSpotifyReadArtistPage(body, ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *page = (!error && status == 200) ? SGPBParse(data) : nil;
        NSMutableOrderedSet<NSString *> *artists = [NSMutableOrderedSet orderedSet];
        for (SGPBField *field in SGTrackFields(page, 1, 2)) {
            NSArray *item = SGPBParse(field.payload);
            NSString *uri = SGPBText(SGPBFirst(item, 1));
            if (!SGPBFirst(item, 3).varint && SGSpotifyValidURI(uri, @"artist")) [artists addObject:uri];
            if (artists.count == kExploreFollowedArtistLimit) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_generation != gen || strongSelf->_account != account) return;
            strongSelf->_cancelArtistPage = nil;
            if (![strongSelf isActiveForWork] || !artists.count) return;
            [strongSelf loadReleasesAndArtistMetadata:artists.array account:account generation:gen];
        });
    });
}

- (void)markFetchCompleteIfReadyForAccount:(SGAccountScope *)account {
    if (_releasesPending || _pendingArtistMetaBatches > 0 || _fetchHadError) return;
    if (_cached && _account == account) {
        _cached.complete = YES;
        _cached.fetchedAt = CACurrentMediaTime();
    }
}

- (void)loadReleasesAndArtistMetadata:(NSArray<NSString *> *)artistURIs
                              account:(SGAccountScope *)account
                           generation:(NSUInteger)gen {
    if (![self isActiveForWork]) return;
    if (!_cached) {
        _cached = [SGRExploreCachedData new];
        objc_setAssociatedObject(account, &kExploreCacheKey, _cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    _cached.complete = NO;
    _cached.fetchedAt = 0;
    _fetchHadError = NO;
    _releasesPending = YES;

    // 1. Load real latest releases from followed artists.
    _releaseLoad = [SGSpotifyReleaseLoad new];
    __weak typeof(self) weakSelf = self;
    [_releaseLoad following:artistURIs finished:^(NSArray<SGSpotifyRelease *> *items) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_generation != gen || strongSelf->_account != account) return;
        strongSelf->_releaseLoad = nil;
        strongSelf->_releasesPending = NO;
        if (![strongSelf isActiveForWork]) return;
        if (!items) {
            strongSelf->_fetchHadError = YES;
            return;
        }
        NSDateFormatter *fmt = [NSDateFormatter new];
        fmt.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat = @"yyyy-MM-dd";
        NSSet<NSString *> *editions = nil, *upcs = nil;
        NSArray<SGSpotifyRelease *> *ordered = SGSpotifyFollowingReleases(items, [fmt stringFromDate:NSDate.date], &editions, &upcs);
        strongSelf->_cached.releases = ordered;
        [strongSelf markFetchCompleteIfReadyForAccount:account];
        [strongSelf applyCurrentSnapshot];
        [strongSelf scheduleCommitLayout];
    }];

    // 2. Load real artist names, portraits, genres, and release->artist URI ownership across all followed artists.
    NSArray<NSArray<NSString *> *> *batches = SGSpotifyReleaseBatches(artistURIs, kExploreArtistMetaBatchSize);
    _pendingArtistMetaBatches = batches.count;
    for (NSArray<NSString *> *batch in batches) {
        NSData *metaBody = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyArtistV4)]);
        NSSet<NSString *> *wanted = [NSSet setWithArray:batch];
        dispatch_block_t cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, metaBody, ^(NSData *data, NSInteger status, NSError *error) {
            BOOL ok = (!error && status == 200);
            NSMutableDictionary<NSString *, NSString *> *names = [NSMutableDictionary dictionary];
            NSMutableDictionary<NSString *, NSString *> *genres = [NSMutableDictionary dictionary];
            NSMutableDictionary<NSString *, NSURL *> *portraits = [NSMutableDictionary dictionary];
            NSMutableDictionary<NSString *, NSString *> *releaseOwners = [NSMutableDictionary dictionary];
            if (ok) {
                SGSpotifyVisitEntityPage(data, wanted, SGSpotifyArtistV4, @"Artist", YES, ^BOOL(NSString *uri, NSArray<SGPBField *> *artistFields) {
                    NSString *name = SGPBText(SGPBFirst(artistFields, 2));
                    if (name.length) names[uri] = name;
                    for (SGPBField *genreField in SGTrackFields(artistFields, 4, 2)) {
                        NSString *genre = SGPBText(genreField);
                        if (genre.length) {
                            genres[uri] = genre.capitalizedString;
                            break;
                        }
                    }
                    NSURL *portrait = SGSpotifyAlbumCover(artistFields);
                    if (portrait) portraits[uri] = portrait;
                    // Record album->artist ownership directly from ArtistV4 release groups so genres attach
                    // even when SGSpotifyReleaseLoad leaves rel.artistIDs nil on the following: path.
                    for (SGPBField *group in artistFields) {
                        if (group.wire != 2 || group.number < SGAlbums || group.number > SGAppearsOn) continue;
                        for (SGPBField *edition in SGTrackFields(SGPBParse(group.payload), 1, 2)) {
                            NSString *albumURI = SGSpotifyEntityURI(SGPBParse(edition.payload), @"album");
                            if (albumURI.length && !releaseOwners[albumURI]) releaseOwners[albumURI] = uri;
                        }
                    }
                    return NO;
                });
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || strongSelf->_generation != gen || strongSelf->_account != account) return;
                if (strongSelf->_pendingArtistMetaBatches > 0) strongSelf->_pendingArtistMetaBatches--;
                if (!ok) strongSelf->_fetchHadError = YES;
                if (![strongSelf isActiveForWork]) return;
                if (names.count) {
                    NSMutableDictionary *merged = [strongSelf->_cached.artistNamesByURI mutableCopy] ?: [NSMutableDictionary dictionary];
                    [merged addEntriesFromDictionary:names];
                    strongSelf->_cached.artistNamesByURI = merged;
                }
                if (genres.count) {
                    NSMutableDictionary *merged = [strongSelf->_cached.artistGenresByURI mutableCopy] ?: [NSMutableDictionary dictionary];
                    [merged addEntriesFromDictionary:genres];
                    strongSelf->_cached.artistGenresByURI = merged;
                }
                if (portraits.count) {
                    NSMutableDictionary *merged = [strongSelf->_cached.artistPortraitsByURI mutableCopy] ?: [NSMutableDictionary dictionary];
                    [merged addEntriesFromDictionary:portraits];
                    strongSelf->_cached.artistPortraitsByURI = merged;
                }
                if (releaseOwners.count) {
                    NSMutableDictionary *merged = [strongSelf->_cached.artistURIsByReleaseURI mutableCopy] ?: [NSMutableDictionary dictionary];
                    [merged addEntriesFromDictionary:releaseOwners];
                    strongSelf->_cached.artistURIsByReleaseURI = merged;
                }
                [strongSelf markFetchCompleteIfReadyForAccount:account];
                [strongSelf applyCurrentSnapshot];
                [strongSelf scheduleCommitLayout];
            });
        });
        if (cancel) [_cancelArtistMetaBatches addObject:cancel];
    }
}

- (void)fetchMissingTrackCoversForSnapshot:(SGRExploreSnapshot *)snapshot {
    if (![self isActiveForWork] || _cancelTrackMeta || !SGAccountScope.current) return;
    NSMutableOrderedSet<NSString *> *wanted = [NSMutableOrderedSet orderedSet];
    for (SGRExploreCardItem *item in snapshot.hotItems) {
        NSString *uri = canonicalTrackURI(item.uri);
        if (uri && !item.imageURL && !_cached.trackCoversByURI[uri]) [wanted addObject:uri];
        if (wanted.count >= 12) break;
    }
    if (!wanted.count) return;
    NSArray<NSString *> *batch = wanted.array;
    NSUInteger gen = _generation;
    __weak typeof(self) weakSelf = self;
    _cancelTrackMeta = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath,
                                                SGSpotifyExtensionRequest(batch, @[@(SGSpotifyTrackV4)]),
                                                ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary<NSString *, NSURL *> *found = [NSMutableDictionary dictionary];
        if (!error && status == 200) {
            SGSpotifyVisitEntityPage(data, [NSSet setWithArray:batch], SGSpotifyTrackV4, @"Track", YES, ^BOOL(NSString *uri, NSArray<SGPBField *> *track) {
                NSString *pic = SGTrackCoverIn(track);
                if (pic.length) {
                    NSURL *url = SGSongCoverURL(pic);
                    if (url) found[uri] = url;
                }
                return NO;
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_generation != gen) return;
            strongSelf->_cancelTrackMeta = nil;
            if (![strongSelf isActiveForWork] || !found.count) return;
            if (!strongSelf->_cached) strongSelf->_cached = [SGRExploreCachedData new];
            NSMutableDictionary *merged = [strongSelf->_cached.trackCoversByURI mutableCopy] ?: [NSMutableDictionary dictionary];
            [merged addEntriesFromDictionary:found];
            strongSelf->_cached.trackCoversByURI = merged;
            for (NSString *uri in found) {
                [strongSelf loadImageURL:found[uri] forURI:uri];
            }
        });
    });
}

- (void)fetchMissingImagesForSnapshot:(SGRExploreSnapshot *)snapshot {
    if (![self isActiveForWork]) return;
    for (SGRExploreCardItem *item in snapshot.carouselItems) {
        [self loadImageURL:item.imageURL forURI:item.uri];
    }
    for (SGRExploreCardItem *item in snapshot.hotItems) {
        [self loadImageURL:item.imageURL forURI:item.uri];
    }
    for (SGRExploreArtistItem *artist in snapshot.topArtists) {
        [self loadImageURL:artist.imageURL forURI:artist.uri];
    }
}

- (void)loadImageURL:(NSURL *)url forURI:(NSString *)uri {
    if (![self isActiveForWork] || !url || !uri.length) return;
    UIImage *cached = [sg_imageCache() objectForKey:url.absoluteString];
    if (cached) {
        [_experienceView setImage:cached forURI:uri];
        return;
    }
    NSString *urlKey = url.absoluteString;
    if (_inFlightImageTasks[urlKey]) return;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReturnCacheDataElseLoad
                                                   timeoutInterval:15.0];
    req.allowsConstrainedNetworkAccess = NO;
    NSUInteger gen = _generation;
    __weak typeof(self) weakSelf = self;
    NSString *targetURI = [uri copy];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        UIImage *image = (!error && status == 200 && data.length) ? [UIImage imageWithData:data] : nil;
        if (image) image = image.imageByPreparingForDisplay ?: image;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf->_inFlightImageTasks removeObjectForKey:urlKey];
            if (strongSelf->_generation != gen || ![strongSelf isActiveForWork] || !image) return;
            [sg_imageCache() setObject:image forKey:urlKey];
            [strongSelf->_experienceView setImage:image forURI:targetURI];
        });
    }];
    _inFlightImageTasks[urlKey] = task;
    [task resume];
}

#pragma mark - Browse CollectionView Inset & Layout Integration

- (void)scheduleCommitLayout {
    if (_commitScheduled) return;
    _commitScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_commitScheduled = NO;
        [strongSelf commitLayoutNow];
    });
}

- (void)commitLayoutNow {
    UICollectionView *list = _list;
    if (!list) return;

    BOOL want = [self isActiveForWork];
    CGFloat width = list.bounds.size.width;
    if (!want || width <= 0 || !_experienceView.snapshot || _experienceView.snapshot.isEmpty) {
        SGRExploreReleaseListInset(list, _experienceView);
        return;
    }

    BOOL showCategoriesHeader = [self listHasCategoryCards];
    if (_experienceView.showsBrowseCategoriesHeader != showCategoriesHeader) {
        _experienceView.showsBrowseCategoriesHeader = showCategoriesHeader;
        _snapshotVersion++;
    }
    if (_measuredSnapshotVersion != _snapshotVersion || fabs(_measuredWidth - width) >= 0.5) {
        _cachedPreferredHeight = [_experienceView preferredHeightForWidth:width];
        _measuredWidth = width;
        _measuredSnapshotVersion = _snapshotVersion;
    }
    SGRExploreApplyListInset(list, _experienceView, _cachedPreferredHeight);
}

@end
