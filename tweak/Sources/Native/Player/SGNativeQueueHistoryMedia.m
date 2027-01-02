// Artwork and extended-metadata loader/cache for Native Queue History rows.
// Main thread only for public API; image decoding, framing, and network I/O run off-main.
#import "SGNativeQueueHistoryPrivate.h"
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/Player/TrackArtists.h"
#import "Shared/SpotifyMetadata/SGShowCover.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static const NSUInteger kMaxCoverCacheEntries = 32;
static const NSUInteger kMaxCoverCacheBytes = 4 * 1024 * 1024;
static const NSUInteger kMaxCoverResponseBytes = 4 * 1024 * 1024;
static const NSUInteger kMaxMetadataEntries = 64;
static const NSUInteger kMaxFailedMetaEntries = 128;
static const NSTimeInterval kFailedMetaTTLSeconds = 300.0;
static NSString *const kAccountDidChangeNotification = @"SGAccountDidChange";

typedef CGImageSourceRef (*SGIOCreateWithDataFn)(CFDataRef, CFDictionaryRef);
typedef CGImageSourceRef (*SGIOCreateWithURLFn)(CFURLRef, CFDictionaryRef);
typedef size_t (*SGIOGetCountFn)(CGImageSourceRef);
typedef CGImageRef (*SGIOCreateThumbnailFn)(CGImageSourceRef, size_t, CFDictionaryRef);

typedef struct {
    SGIOCreateWithDataFn createWithData;
    SGIOCreateWithURLFn createWithURL;
    SGIOGetCountFn getCount;
    SGIOCreateThumbnailFn createThumbnail;
    CFStringRef kCreateFromImageAlways;
    CFStringRef kCreateWithTransform;
    CFStringRef kMaxPixelSize;
    CFStringRef kShouldCacheImmediately;
    CFStringRef kShouldCache;
    BOOL ready;
} SGNativeQueueImageIO;

static const SGNativeQueueImageIO *queueImageIO(void) {
    static SGNativeQueueImageIO io;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Resolve dynamically so Mac Catalyst host harnesses without -framework ImageIO still link.
        void *handle = dlopen("/System/Library/Frameworks/ImageIO.framework/ImageIO", RTLD_LAZY) ?: RTLD_DEFAULT;
        io.createWithData = (SGIOCreateWithDataFn)dlsym(handle, "CGImageSourceCreateWithData");
        io.createWithURL = (SGIOCreateWithURLFn)dlsym(handle, "CGImageSourceCreateWithURL");
        io.getCount = (SGIOGetCountFn)dlsym(handle, "CGImageSourceGetCount");
        io.createThumbnail = (SGIOCreateThumbnailFn)dlsym(handle, "CGImageSourceCreateThumbnailAtIndex");
        CFStringRef *pAlways = (CFStringRef *)dlsym(handle, "kCGImageSourceCreateThumbnailFromImageAlways");
        CFStringRef *pTransform = (CFStringRef *)dlsym(handle, "kCGImageSourceCreateThumbnailWithTransform");
        CFStringRef *pMax = (CFStringRef *)dlsym(handle, "kCGImageSourceThumbnailMaxPixelSize");
        CFStringRef *pCacheNow = (CFStringRef *)dlsym(handle, "kCGImageSourceShouldCacheImmediately");
        CFStringRef *pCache = (CFStringRef *)dlsym(handle, "kCGImageSourceShouldCache");
        if (pAlways) io.kCreateFromImageAlways = *pAlways;
        if (pTransform) io.kCreateWithTransform = *pTransform;
        if (pMax) io.kMaxPixelSize = *pMax;
        if (pCacheNow) io.kShouldCacheImmediately = *pCacheNow;
        if (pCache) io.kShouldCache = *pCache;
        io.ready = io.createWithData && io.createWithURL && io.getCount && io.createThumbnail &&
            io.kCreateFromImageAlways && io.kCreateWithTransform && io.kMaxPixelSize &&
            io.kShouldCacheImmediately && io.kShouldCache;
    });
    return &io;
}

static UIImage * _Nullable downsampleFromImageSource(CGImageSourceRef _Nullable source, NSInteger roundedSide) {
    if (!source) return nil;
    const SGNativeQueueImageIO *io = queueImageIO();
    if (!io->ready || io->getCount(source) == 0) {
        CFRelease(source);
        return nil;
    }
    NSDictionary *options = @{
        (__bridge id)io->kCreateFromImageAlways: @YES,
        (__bridge id)io->kCreateWithTransform: @YES,
        (__bridge id)io->kMaxPixelSize: @(MAX(1, roundedSide)),
        (__bridge id)io->kShouldCacheImmediately: @YES,
        (__bridge id)io->kShouldCache: @NO,
    };
    CGImageRef cg = io->createThumbnail(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!cg) return nil;
    UIImage *image = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return image;
}

static UIImage * _Nullable downsampleImageData(NSData * _Nullable data, NSInteger roundedSide) {
    if (!data.length || data.length > kMaxCoverResponseBytes) return nil;
    const SGNativeQueueImageIO *io = queueImageIO();
    if (!io->ready) return nil;
    NSDictionary *sourceOpts = @{(__bridge id)io->kShouldCache: @NO};
    CGImageSourceRef source = io->createWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)sourceOpts);
    return downsampleFromImageSource(source, roundedSide);
}

static UIImage * _Nullable downsampleImageFileURL(NSURL * _Nullable url, NSInteger roundedSide) {
    if (!url.isFileURL || !url.path.length) return nil;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
    unsigned long long fileSize = [attrs fileSize];
    if (fileSize == 0 || fileSize > kMaxCoverResponseBytes) return nil;
    const SGNativeQueueImageIO *io = queueImageIO();
    if (!io->ready) return nil;
    NSDictionary *sourceOpts = @{(__bridge id)io->kShouldCache: @NO};
    CGImageSourceRef source = io->createWithURL((__bridge CFURLRef)url, (__bridge CFDictionaryRef)sourceOpts);
    return downsampleFromImageSource(source, roundedSide);
}

static BOOL isAllowedCoverHost(NSString * _Nullable host) {
    if (!host.length) return NO;
    NSString *lower = host.lowercaseString;
    if ([lower hasSuffix:@"."]) return NO;
    if ([lower isEqualToString:@"i.scdn.co"] ||
        [lower isEqualToString:@"mosaic.scdn.co"] ||
        [lower isEqualToString:@"image-cdn-ak.spotifycdn.com"] ||
        [lower isEqualToString:@"image-cdn-fa.spotifycdn.com"]) {
        return YES;
    }
    if ([lower hasSuffix:@".scdn.co"] && lower.length > @".scdn.co".length) return YES;
    if ([lower hasSuffix:@".spotifycdn.com"] && lower.length > @".spotifycdn.com".length) return YES;
    return NO;
}

static BOOL isAllowedRemoteCoverURL(NSURL * _Nullable url) {
    if (!url) return NO;
    if (![url.scheme.lowercaseString isEqualToString:@"https"]) return NO;
    if (url.user.length || url.password.length) return NO;
    if (url.port && url.port.integerValue != 443) return NO;
    return isAllowedCoverHost(url.host);
}

NSString * _Nullable SGNativeQueueHistoryRawTitle(SPTPlayerTrack *track) {
    if (![track respondsToSelector:@selector(trackTitle)]) return nil;
    id value = track.trackTitle;
    return [value isKindOfClass:NSString.class] && [(NSString *)value length] ? value : nil;
}

NSString * _Nullable SGNativeQueueHistoryRawArtist(SPTPlayerTrack *track) {
    if (![track respondsToSelector:@selector(artistName)]) return nil;
    id value = SGTrackArtists(track, [track respondsToSelector:@selector(metadata)] ? track.metadata : nil);
    return [value isKindOfClass:NSString.class] && [(NSString *)value length] ? value : nil;
}

static NSString * _Nullable imageIDInMetadataValue(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSString *string = value;
    if ([string hasPrefix:@"spotify:image:"]) {
        NSString *ident = [string substringFromIndex:@"spotify:image:".length];
        return ident.length ? ident : nil;
    }
    if ([string hasPrefix:@"https://"]) {
        NSString *last = string.lastPathComponent;
        return last.length ? last : nil;
    }
    return nil;
}

static NSUInteger imageByteCost(UIImage * _Nullable image) {
    CGImageRef cg = image.CGImage;
    return cg ? CGImageGetBytesPerRow(cg) * CGImageGetHeight(cg) : 0;
}

static NSValue *tokenKeyFor(id _Nullable token) {
    return [NSValue valueWithNonretainedObject:token ?: NSNull.null];
}

static NSArray *coverCacheKey(NSString *urlString, NSInteger roundedSide, NSString * _Nullable albumURI, BOOL stored, NSUInteger revision) {
    return @[urlString, @(roundedSide), albumURI ?: @"", @(stored), @(revision)];
}

@implementation SGNativeQueueHistoryMeta
@end

enum {
    kNQTrackName = 2,
    kNQTrackAlbum = 3,
    kNQTrackArtist = 4,
    kNQID = 1,
    kNQArtistName = 2,
    kNQEpisodeName = 2,
    kNQEpisodeShow = 71,
    kNQShowName = 2,
};

static SGNativeQueueHistoryMeta *parseSongMeta(NSArray<SGPBField *> *track) {
    SGNativeQueueHistoryMeta *meta = [SGNativeQueueHistoryMeta new];
    meta.title = SGPBText(SGPBFirst(track, kNQTrackName));
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    for (SGPBField *field in track) {
        NSString *name = field.number == kNQTrackArtist ? SGPBText(SGPBFirst(SGPBParse(field.payload), kNQArtistName)) : nil;
        if (name.length) [artists addObject:name];
    }
    meta.artist = [artists componentsJoinedByString:@", "];
    meta.artistURI = SGMetadataURI(@"artist", SGPBFirst(SGPBParse(SGPBFirst(track, kNQTrackArtist).payload), kNQID).payload);
    meta.albumURI = SGMetadataURI(@"album", SGPBFirst(SGPBParse(SGPBFirst(track, kNQTrackAlbum).payload), kNQID).payload);
    NSString *cover = SGTrackCoverIn(track);
    NSURL *coverURL = cover.length ? [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:cover]] : nil;
    meta.coverURL = isAllowedRemoteCoverURL(coverURL) ? coverURL : nil;
    return meta;
}

static SGNativeQueueHistoryMeta *parseEpisodeMeta(NSArray<SGPBField *> *episode) {
    SGNativeQueueHistoryMeta *meta = [SGNativeQueueHistoryMeta new];
    NSArray<SGPBField *> *show = SGPBParse(SGPBFirst(episode, kNQEpisodeShow).payload);
    meta.title = SGPBText(SGPBFirst(episode, kNQEpisodeName));
    meta.artist = SGPBText(SGPBFirst(show, kNQShowName));
    meta.showURI = SGMetadataURI(@"show", SGPBFirst(show, kNQID).payload);
    NSString *cover = SGEpisodeCoverIn(episode);
    NSURL *coverURL = cover.length ? [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:cover]] : nil;
    meta.coverURL = isAllowedRemoteCoverURL(coverURL) ? coverURL : nil;
    return meta;
}

#pragma mark - Internal load records

@interface SGNativeQueueCoverCallback : NSObject
@property (nonatomic, copy) void (^block)(UIImage * _Nullable image);
@property (nonatomic, strong) NSValue *tokenKey;
@property (nonatomic) BOOL hasToken;
@property (nonatomic, weak, nullable) id tokenRef;
@property (nonatomic, copy) NSString *albumURI;
@property (nonatomic) BOOL isStoredCover;
@property (nonatomic) BOOL needsFraming;
@property (nonatomic) SGImageFraming framing;
@property (nonatomic) BOOL cancelled;
@end

@implementation SGNativeQueueCoverCallback
@end

@interface SGNativeQueueCoverLoad : NSObject
@property (nonatomic, strong) NSArray *key;
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic) NSInteger roundedSide;
@property (nonatomic) NSUInteger framingRevision;
@property (nonatomic, strong, nullable) NSURLSessionDataTask *task;
@property (nonatomic, strong) NSMutableArray<SGNativeQueueCoverCallback *> *callbacks;
- (BOOL)isCancelled;
- (void)markCancelled;
@end

@implementation SGNativeQueueCoverLoad {
    atomic_bool _cancelled;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    atomic_init(&_cancelled, false);
    _callbacks = [NSMutableArray array];
    return self;
}

- (BOOL)isCancelled {
    return atomic_load_explicit(&_cancelled, memory_order_acquire);
}

- (void)markCancelled {
    atomic_store_explicit(&_cancelled, true, memory_order_release);
}

@end

@interface SGNativeQueueTaskState : NSObject
@property (nonatomic, strong) SGNativeQueueCoverLoad *load;
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic) BOOL rejected;
@end

@implementation SGNativeQueueTaskState
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _data = [NSMutableData data];
    return self;
}
@end

@interface SGNativeQueueMetaWaiter : NSObject
@property (nonatomic, copy) void (^block)(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched);
@property (nonatomic, strong) NSValue *tokenKey;
@property (nonatomic) BOOL hasToken;
@property (nonatomic, weak, nullable) id tokenRef;
@property (nonatomic, strong) NSMutableSet<NSString *> *pendingURIs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGNativeQueueHistoryMeta *> *results;
@property (nonatomic) BOOL cancelled;
@end

@implementation SGNativeQueueMetaWaiter
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _pendingURIs = [NSMutableSet set];
    _results = [NSMutableDictionary dictionary];
    return self;
}
@end

@interface SGNativeQueueMetaBatch : NSObject
@property (nonatomic, strong) NSMutableSet<NSString *> *uris;
@property (nonatomic, copy, nullable) dispatch_block_t cancelBlock;
@property (nonatomic) BOOL cancelled;
@end

@implementation SGNativeQueueMetaBatch
@end

@interface SGNativeQueueMediaSessionDelegate : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, weak, nullable) SGNativeQueueHistoryMediaStore *store;
@end

@interface SGNativeQueueHistoryMediaStore ()
- (void)session:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler;
- (void)session:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler;
- (void)session:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data;
- (void)session:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(nullable NSError *)error;
@end

@implementation SGNativeQueueMediaSessionDelegate

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    SGNativeQueueHistoryMediaStore *store = self.store;
    if (store) [store session:session task:task willPerformHTTPRedirection:response newRequest:request completionHandler:completionHandler];
    else completionHandler(nil);
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    SGNativeQueueHistoryMediaStore *store = self.store;
    if (store) [store session:session dataTask:dataTask didReceiveResponse:response completionHandler:completionHandler];
    else completionHandler(NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
    didReceiveData:(NSData *)data {
    [self.store session:session dataTask:dataTask didReceiveData:data];
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(nullable NSError *)error {
    [self.store session:session task:task didCompleteWithError:error];
}

@end

@implementation SGNativeQueueHistoryMediaStore {
    NSCache<NSArray *, UIImage *> *_covers;
    NSMutableDictionary<NSArray *, SGNativeQueueCoverLoad *> *_inFlightCovers;
    NSMutableDictionary<NSNumber *, SGNativeQueueTaskState *> *_taskStates; // _delegateQueue only
    NSMutableDictionary<NSString *, SGNativeQueueHistoryMeta *> *_meta;
    NSMutableOrderedSet<NSString *> *_metaOrder;
    NSMutableDictionary<NSString *, NSDate *> *_failedMetaURIs;
    // Also track framing-only jobs by token so cancelLoadsForToken: stops pending deliveries.
    NSMutableDictionary<NSArray *, NSMutableArray<SGNativeQueueCoverCallback *> *> *_inFlightFrames;
    NSMutableDictionary<NSString *, NSMutableArray<SGNativeQueueMetaWaiter *> *> *_inFlightMetaWaiters;
    NSMutableDictionary<NSString *, SGNativeQueueMetaBatch *> *_inFlightMetaBatchByURI;
    NSURLCache *_urlCache;
    NSURLSession *_session;
    SGNativeQueueMediaSessionDelegate *_sessionDelegate;
    NSOperationQueue *_delegateQueue;
    dispatch_queue_t _decodeQueue;
    BOOL _hasAlbumFrames;
    NSUInteger _framingRevision;
}

+ (instancetype)sharedStore {
    static SGNativeQueueHistoryMediaStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [self new];
    });
    return store;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _covers = [NSCache new];
    _covers.countLimit = kMaxCoverCacheEntries;
    _covers.totalCostLimit = kMaxCoverCacheBytes;
    _inFlightCovers = [NSMutableDictionary dictionary];
    _inFlightFrames = [NSMutableDictionary dictionary];
    _taskStates = [NSMutableDictionary dictionary];
    _meta = [NSMutableDictionary dictionary];
    _metaOrder = [NSMutableOrderedSet orderedSet];
    _failedMetaURIs = [NSMutableDictionary dictionary];
    _inFlightMetaWaiters = [NSMutableDictionary dictionary];
    _inFlightMetaBatchByURI = [NSMutableDictionary dictionary];
    _hasAlbumFrames = SGImageFramingHasAlbums();
    _framingRevision = 0;

    _decodeQueue = dispatch_queue_create("app.retrine.native-queue.decode", DISPATCH_QUEUE_CONCURRENT);
    _delegateQueue = [NSOperationQueue new];
    _delegateQueue.maxConcurrentOperationCount = 1;
    _delegateQueue.name = @"app.retrine.native-queue.urlsession";

    NSURLSessionConfiguration *config = NSURLSessionConfiguration.defaultSessionConfiguration;
    config.HTTPCookieStorage = nil;
    config.URLCredentialStorage = nil;
    config.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
    config.HTTPShouldSetCookies = NO;
    config.HTTPShouldUsePipelining = NO;
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    if (caches) {
        _urlCache = [[NSURLCache alloc] initWithMemoryCapacity:0
                                                  diskCapacity:8 * 1024 * 1024
                                                  directoryURL:[caches URLByAppendingPathComponent:@"spotifyglass-native-queue-covers"]];
        config.URLCache = _urlCache;
    }
    config.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
    config.timeoutIntervalForRequest = 15;

    _sessionDelegate = [SGNativeQueueMediaSessionDelegate new];
    _sessionDelegate.store = self;
    _session = [NSURLSession sessionWithConfiguration:config delegate:_sessionDelegate delegateQueue:_delegateQueue];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(handleTrimNotification:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(handleTrimNotification:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [center addObserver:self selector:@selector(handleFramingDidChange:) name:SGImageFramingDidChange object:nil];
    [center addObserver:self selector:@selector(handleAlbumCoverDidChange:) name:SGAlbumCoverChanged object:nil];
    [center addObserver:self selector:@selector(handleAccountDidChange:) name:kAccountDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    _sessionDelegate.store = nil;
    [_session invalidateAndCancel];
    if (NSThread.isMainThread) {
        [self cancelPendingLoads];
    }
}

- (void)runOnMain:(dispatch_block_t)block {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

- (void)handleTrimNotification:(NSNotification *)note {
    (void)note;
    [self runOnMain:^{ [self trimCache]; }];
}

- (void)handleFramingDidChange:(NSNotification *)note {
    (void)note;
    [self runOnMain:^{
        self->_hasAlbumFrames = SGImageFramingHasAlbums();
        self->_framingRevision++;
        [self->_covers removeAllObjects];
    }];
}

- (void)handleAlbumCoverDidChange:(NSNotification *)note {
    if ([note.userInfo[SGAlbumCoverChangeKindKey] isEqual:SGAlbumCoverChangeKeys]) return;
    [self runOnMain:^{
        self->_framingRevision++;
        [self->_covers removeAllObjects];
    }];
}

- (void)handleAccountDidChange:(NSNotification *)note {
    (void)note;
    [self runOnMain:^{ [self clearHistoryCache]; }];
}

- (void)trimCache {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    [_covers removeAllObjects];
}

- (void)clearHistoryCache {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    [self cancelPendingLoads];
    [_covers removeAllObjects];
    [_meta removeAllObjects];
    [_metaOrder removeAllObjects];
    [_failedMetaURIs removeAllObjects];
    [_urlCache removeAllCachedResponses];
}

- (void)cancelLoadsForToken:(nullable id)token {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    NSValue *targetKey = tokenKeyFor(token);

    for (NSArray *key in _inFlightCovers.allKeys) {
        SGNativeQueueCoverLoad *load = _inFlightCovers[key];
        NSMutableArray<SGNativeQueueCoverCallback *> *removed = [NSMutableArray array];
        for (SGNativeQueueCoverCallback *cb in load.callbacks) {
            BOOL matchesToken = [cb.tokenKey isEqualToValue:targetKey];
            BOOL ownerGone = cb.hasToken && !cb.tokenRef;
            if (matchesToken || ownerGone) {
                cb.cancelled = YES;
                cb.block = ^(UIImage * _Nullable image) { (void)image; };
                [removed addObject:cb];
            }
        }
        if (removed.count) {
            [load.callbacks removeObjectsInArray:removed];
        }
        if (!load.callbacks.count) {
            [load markCancelled];
            [_inFlightCovers removeObjectForKey:key];
            [load.task cancel];
            load.task = nil;
        }
        // Release removed callback blocks/captures explicitly on the main thread.
        [removed removeAllObjects];
    }

    for (NSArray *key in _inFlightFrames.allKeys) {
        NSMutableArray<SGNativeQueueCoverCallback *> *callbacks = _inFlightFrames[key];
        NSMutableArray<SGNativeQueueCoverCallback *> *removed = [NSMutableArray array];
        for (SGNativeQueueCoverCallback *cb in callbacks) {
            BOOL matchesToken = [cb.tokenKey isEqualToValue:targetKey];
            BOOL ownerGone = cb.hasToken && !cb.tokenRef;
            if (matchesToken || ownerGone) {
                cb.cancelled = YES;
                cb.block = ^(UIImage * _Nullable image) { (void)image; };
                [removed addObject:cb];
            }
        }
        if (removed.count) {
            [callbacks removeObjectsInArray:removed];
        }
        if (!callbacks.count) {
            [_inFlightFrames removeObjectForKey:key];
        }
        [removed removeAllObjects];
    }

    NSMutableSet<SGNativeQueueMetaBatch *> *candidateBatches = [NSMutableSet set];
    for (NSString *uri in _inFlightMetaWaiters.allKeys) {
        NSMutableArray<SGNativeQueueMetaWaiter *> *waiters = _inFlightMetaWaiters[uri];
        NSMutableArray<SGNativeQueueMetaWaiter *> *removed = [NSMutableArray array];
        for (SGNativeQueueMetaWaiter *waiter in waiters) {
            BOOL matchesToken = [waiter.tokenKey isEqualToValue:targetKey];
            BOOL ownerGone = waiter.hasToken && !waiter.tokenRef;
            if (matchesToken || ownerGone) {
                waiter.cancelled = YES;
                waiter.block = ^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) { (void)fetched; };
                [waiter.pendingURIs removeAllObjects];
                [waiter.results removeAllObjects];
                [removed addObject:waiter];
            }
        }
        if (removed.count) {
            [waiters removeObjectsInArray:removed];
        }
        if (!waiters.count) {
            [_inFlightMetaWaiters removeObjectForKey:uri];
            SGNativeQueueMetaBatch *batch = _inFlightMetaBatchByURI[uri];
            if (batch) [candidateBatches addObject:batch];
        }
        [removed removeAllObjects];
    }

    for (SGNativeQueueMetaBatch *batch in candidateBatches) {
        BOOL anyActive = NO;
        for (NSString *uri in batch.uris) {
            if (_inFlightMetaWaiters[uri].count) {
                anyActive = YES;
                break;
            }
        }
        if (!anyActive) {
            batch.cancelled = YES;
            for (NSString *uri in batch.uris) {
                if (_inFlightMetaBatchByURI[uri] == batch) {
                    [_inFlightMetaBatchByURI removeObjectForKey:uri];
                }
            }
            dispatch_block_t cancel = batch.cancelBlock;
            batch.cancelBlock = nil;
            if (cancel) cancel();
        }
    }
}

- (void)cancelPendingLoads {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    NSArray<SGNativeQueueCoverLoad *> *loads = _inFlightCovers.allValues;
    [_inFlightCovers removeAllObjects];
    for (SGNativeQueueCoverLoad *load in loads) {
        [load markCancelled];
        // Drop callbacks on main BEFORE cancelling the task so captures never dealloc off-main.
        for (SGNativeQueueCoverCallback *cb in load.callbacks) {
            cb.cancelled = YES;
            cb.block = ^(UIImage * _Nullable image) { (void)image; };
        }
        [load.callbacks removeAllObjects];
        [load.task cancel];
        load.task = nil;
    }

    for (NSMutableArray<SGNativeQueueCoverCallback *> *callbacks in _inFlightFrames.allValues) {
        for (SGNativeQueueCoverCallback *cb in callbacks) {
            cb.cancelled = YES;
            cb.block = ^(UIImage * _Nullable image) { (void)image; };
        }
        [callbacks removeAllObjects];
    }
    [_inFlightFrames removeAllObjects];

    NSMutableSet<SGNativeQueueMetaBatch *> *batches = [NSMutableSet setWithArray:_inFlightMetaBatchByURI.allValues];
    for (NSMutableArray<SGNativeQueueMetaWaiter *> *waiters in _inFlightMetaWaiters.allValues) {
        for (SGNativeQueueMetaWaiter *waiter in waiters) {
            waiter.cancelled = YES;
            waiter.block = ^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) { (void)fetched; };
            [waiter.pendingURIs removeAllObjects];
            [waiter.results removeAllObjects];
        }
    }
    [_inFlightMetaWaiters removeAllObjects];
    [_inFlightMetaBatchByURI removeAllObjects];
    for (SGNativeQueueMetaBatch *batch in batches) {
        batch.cancelled = YES;
        dispatch_block_t cancel = batch.cancelBlock;
        batch.cancelBlock = nil;
        if (cancel) cancel();
    }
}

- (void)resetForTesting {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    [self clearHistoryCache];
    _hasAlbumFrames = SGImageFramingHasAlbums();
    _framingRevision = 0;
}

#pragma mark - Metadata (batched + negative cache)

- (nullable SGNativeQueueHistoryMeta *)cachedMetadataForURI:(nullable NSString *)uri {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    if (!uri.length) return nil;
    return _meta[uri];
}

- (void)storeMetadata:(SGNativeQueueHistoryMeta *)meta forURI:(NSString *)uri {
    if (!uri.length || !meta) return;
    [_failedMetaURIs removeObjectForKey:uri];
    _meta[uri] = meta;
    [_metaOrder removeObject:uri];
    [_metaOrder addObject:uri];
    while (_metaOrder.count > kMaxMetadataEntries) {
        NSString *evicted = _metaOrder.firstObject;
        [_metaOrder removeObjectAtIndex:0];
        if (evicted) [_meta removeObjectForKey:evicted];
    }
}

- (BOOL)isNegativelyCachedURI:(NSString *)uri now:(NSDate *)now {
    NSDate *failedAt = _failedMetaURIs[uri];
    if (!failedAt) return NO;
    if ([now timeIntervalSinceDate:failedAt] < kFailedMetaTTLSeconds) return YES;
    [_failedMetaURIs removeObjectForKey:uri];
    return NO;
}

- (void)recordFailedMetadataURI:(NSString *)uri now:(NSDate *)now {
    if (!uri.length) return;
    if (_failedMetaURIs.count >= kMaxFailedMetaEntries) {
        for (NSString *key in _failedMetaURIs.allKeys) {
            if ([now timeIntervalSinceDate:_failedMetaURIs[key]] >= kFailedMetaTTLSeconds) {
                [_failedMetaURIs removeObjectForKey:key];
            }
        }
        if (_failedMetaURIs.count >= kMaxFailedMetaEntries) {
            NSString *first = _failedMetaURIs.allKeys.firstObject;
            if (first) [_failedMetaURIs removeObjectForKey:first];
        }
    }
    _failedMetaURIs[uri] = now;
}

- (void)requestMetadataIfNeededForTrack:(SPTPlayerTrack *)track
                             completion:(void (^)(NSString *uri, SGNativeQueueHistoryMeta *meta))completion {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    if (!track) return;
    NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString(track.URI) : nil;
    if (!uri.length) return;
    [self requestMetadataIfNeededForTracks:@[track]
                         includeMenuFields:YES
                                     token:nil
                                completion:^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) {
        SGNativeQueueHistoryMeta *found = fetched[uri];
        if (found && completion) completion(uri, found);
    }];
}

- (void)requestMetadataIfNeededForTracks:(NSArray<SPTPlayerTrack *> *)tracks
                       includeMenuFields:(BOOL)includeMenuFields
                                   token:(nullable id)token
                              completion:(void (^)(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched))completion {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    if (!tracks.count) return;

    NSDate *now = [NSDate date];
    NSMutableOrderedSet<NSString *> *wantedURIs = [NSMutableOrderedSet orderedSet];
    NSMutableArray<NSString *> *newSongURIs = [NSMutableArray array];
    NSMutableArray<NSString *> *newEpisodeURIs = [NSMutableArray array];

    for (SPTPlayerTrack *track in tracks) {
        NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString(track.URI) : nil;
        if (!uri.length || [wantedURIs containsObject:uri]) continue;
        if (_meta[uri]) continue;
        if ([self isNegativelyCachedURI:uri now:now]) continue;

        BOOL isSong = [uri hasPrefix:@"spotify:track:"];
        BOOL isEpisode = SGNativeQueueHistoryIsEpisodeURI(uri);
        if (!isSong && !isEpisode) continue;

        NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class]
            ? track.metadata : nil;
        NSURL *existingCover = [self coverURLForTrack:track isStoredCover:NULL];
        NSString *title = SGNativeQueueHistoryRawTitle(track);
        NSString *artist = SGNativeQueueHistoryRawArtist(track);

        BOOL needs = !title.length || !existingCover;
        if (isSong) {
            needs = needs || !artist.length;
            if (includeMenuFields) {
                needs = needs || !SGURIString(metadata[@"album_uri"]).length || !SGURIString(metadata[@"artist_uri"]).length;
            }
        } else {
            needs = needs || (!artist.length && !SGNativeQueueHistoryEpisodeShowName(track).length);
            if (includeMenuFields) {
                needs = needs || !SGNativeQueueHistoryEpisodeShowURI(track).length;
            }
        }
        if (!needs) continue;

        [wantedURIs addObject:uri];
        if (!_inFlightMetaBatchByURI[uri]) {
            if (isEpisode) [newEpisodeURIs addObject:uri];
            else [newSongURIs addObject:uri];
        }
    }

    if (!wantedURIs.count) return;

    SGNativeQueueMetaWaiter *waiter = nil;
    if (completion) {
        waiter = [SGNativeQueueMetaWaiter new];
        waiter.block = completion;
        waiter.tokenKey = tokenKeyFor(token);
        waiter.hasToken = (token != nil);
        waiter.tokenRef = token;
        [waiter.pendingURIs addObjectsFromArray:wantedURIs.array];
        for (NSString *uri in wantedURIs) {
            NSMutableArray<SGNativeQueueMetaWaiter *> *list = _inFlightMetaWaiters[uri];
            if (!list) {
                list = [NSMutableArray array];
                _inFlightMetaWaiters[uri] = list;
            }
            [list addObject:waiter];
        }
    }

    if (newSongURIs.count) {
        [self startMetadataBatchForURIs:newSongURIs isEpisode:NO];
    }
    if (newEpisodeURIs.count) {
        [self startMetadataBatchForURIs:newEpisodeURIs isEpisode:YES];
    }
}

- (void)startMetadataBatchForURIs:(NSArray<NSString *> *)uris isEpisode:(BOOL)isEpisode {
    SGNativeQueueMetaBatch *batch = [SGNativeQueueMetaBatch new];
    batch.uris = [NSMutableSet setWithArray:uris];
    for (NSString *uri in uris) {
        _inFlightMetaBatchByURI[uri] = batch;
    }

    uint64_t kind = isEpisode ? SGMetadataEpisode : SGSpotifyTrackV4;
    NSString *type = isEpisode ? @"Episode" : @"Track";
    NSSet<NSString *> *wantedSet = [NSSet setWithArray:uris];
    __weak typeof(self) weakSelf = self;

    dispatch_block_t cancel = SGSpotifyMetadataRequest(
        SGSpotifyExtendedMetadataPath,
        SGSpotifyExtensionRequest(uris, @[@(kind)]),
        ^(NSData *data, NSInteger status, NSError *error) {
            NSMutableDictionary<NSString *, SGNativeQueueHistoryMeta *> *found = [NSMutableDictionary dictionary];
            if (!error && status == 200 && data.length) {
                SGSpotifyVisitEntities(data, wantedSet, kind, type,
                                       ^BOOL(NSString *entityURI, NSArray<SGPBField *> *message) {
                    SGNativeQueueHistoryMeta *parsed = isEpisode ? parseEpisodeMeta(message) : parseSongMeta(message);
                    if (entityURI.length && parsed) found[entityURI] = parsed;
                    return NO;
                });
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                [strongSelf finishMetadataBatch:batch found:found];
            });
        });

    if (cancel && !batch.cancelled) {
        batch.cancelBlock = [cancel copy];
    }
}

- (void)finishMetadataBatch:(SGNativeQueueMetaBatch *)batch
                      found:(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *)found {
    NSDate *now = [NSDate date];
    NSMutableSet<SGNativeQueueMetaWaiter *> *readyWaiters = [NSMutableSet set];

    for (NSString *uri in batch.uris) {
        if (_inFlightMetaBatchByURI[uri] == batch) {
            [_inFlightMetaBatchByURI removeObjectForKey:uri];
        }
        if (batch.cancelled) continue;
        SGNativeQueueHistoryMeta *meta = found[uri];
        if (meta) {
            [self storeMetadata:meta forURI:uri];
        } else {
            [self recordFailedMetadataURI:uri now:now];
        }
        NSArray<SGNativeQueueMetaWaiter *> *waiters = [_inFlightMetaWaiters[uri] copy];
        [_inFlightMetaWaiters removeObjectForKey:uri];
        for (SGNativeQueueMetaWaiter *waiter in waiters) {
            if (waiter.cancelled || (waiter.hasToken && !waiter.tokenRef)) continue;
            [waiter.pendingURIs removeObject:uri];
            if (meta) waiter.results[uri] = meta;
            if (!waiter.pendingURIs.count) {
                [readyWaiters addObject:waiter];
            }
        }
    }

    batch.cancelBlock = nil;
    for (SGNativeQueueMetaWaiter *waiter in readyWaiters) {
        if (waiter.cancelled || (waiter.hasToken && !waiter.tokenRef)) continue;
        NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *results = [waiter.results copy];
        void (^cb)(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *) = waiter.block;
        waiter.block = ^(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched) { (void)fetched; };
        [waiter.results removeAllObjects];
        if (results.count && cb) cb(results);
    }
}

#pragma mark - Artwork URL & framing

- (nullable NSString *)albumURIForTrack:(SPTPlayerTrack *)track {
    NSString *album = SGTrackAlbumURI(track);
    if (album.length) return album;
    NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString(track.URI) : nil;
    return uri.length ? _meta[uri].albumURI : nil;
}

- (nullable NSURL *)coverURLForTrack:(SPTPlayerTrack *)track isStoredCover:(BOOL * _Nullable)isStoredCover {
    if (isStoredCover) *isStoredCover = NO;
    NSURL *sourceURL = nil;
    NSString *source = SGPlayingArtworkSource(track, &sourceURL);
    if (sourceURL && [source hasPrefix:@"choice:"]) {
        if (isStoredCover) *isStoredCover = YES;
        return sourceURL;
    }
    if (sourceURL && sourceURL.isFileURL) {
        return sourceURL;
    }

    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class]
        ? track.metadata : nil;
    if (metadata) {
        // Prefer 300x300 image_url before 640x640 large/xlarge for 48pt list thumbnails.
        for (NSString *field in @[@"image_url", @"image_large_url", @"image_xlarge_url", @"image_small_url"]) {
            id value = metadata[field];
            NSString *identifier = imageIDInMetadataValue(value);
            if (!identifier) continue;
            NSURL *remote = [value hasPrefix:@"https://"] ? [NSURL URLWithString:value]
                : [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:identifier]];
            if (isAllowedRemoteCoverURL(remote)) return remote;
        }
    }

    if (sourceURL && isAllowedRemoteCoverURL(sourceURL)) {
        return sourceURL;
    }
    NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString(track.URI) : nil;
    NSURL *metaURL = uri.length ? _meta[uri].coverURL : nil;
    return isAllowedRemoteCoverURL(metaURL) ? metaURL : nil;
}

- (void)snapshotFramingForAlbum:(NSString * _Nullable)albumURI
                  isStoredCover:(BOOL)isStoredCover
                   needsFraming:(BOOL *)outNeedsFraming
                        framing:(SGImageFraming *)outFraming {
    *outNeedsFraming = NO;
    *outFraming = SGImageFramingDefault;
    if (!_hasAlbumFrames || !albumURI.length) return;
    if (!SGImageFramingHas(SGImageFramingAlbum, albumURI)) return;
    if (isStoredCover && [SGAlbumCoverPeekRecord(albumURI)[@"kind"] isEqual:@"photo"]) return;
    *outNeedsFraming = YES;
    *outFraming = SGImageFramingGet(SGImageFramingAlbum, albumURI);
}

- (nullable UIImage *)cachedCoverForTrack:(SPTPlayerTrack *)track sideInPx:(CGFloat)sideInPx {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    BOOL stored = NO;
    NSURL *url = [self coverURLForTrack:track isStoredCover:&stored];
    if (!url.absoluteString.length) return nil;
    NSInteger roundedSide = MAX(1, (NSInteger)ceil(sideInPx));
    NSString *album = [self albumURIForTrack:track] ?: @"";
    BOOL needsFraming = NO;
    SGImageFraming framing = SGImageFramingDefault;
    [self snapshotFramingForAlbum:album isStoredCover:stored needsFraming:&needsFraming framing:&framing];
    if (needsFraming) {
        NSArray *framedKey = coverCacheKey(url.absoluteString, roundedSide, album, stored, _framingRevision);
        return [_covers objectForKey:framedKey];
    }
    NSArray *plainKey = coverCacheKey(url.absoluteString, roundedSide, @"", NO, _framingRevision);
    return [_covers objectForKey:plainKey];
}

- (void)loadCoverForTrack:(SPTPlayerTrack *)track
                 sideInPx:(CGFloat)sideInPx
               completion:(void (^)(UIImage * _Nullable image))completion {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    [self loadCoverForTrack:track sideInPx:sideInPx token:nil completion:completion];
}

- (void)loadCoverForTrack:(SPTPlayerTrack *)track
                 sideInPx:(CGFloat)sideInPx
                    token:(nullable id)token
               completion:(void (^)(UIImage * _Nullable image))completion {
    NSCAssert(NSThread.isMainThread, @"SGNativeQueueHistoryMediaStore must be accessed on the main thread");
    if (!completion) return;

    BOOL stored = NO;
    NSURL *url = [self coverURLForTrack:track isStoredCover:&stored];
    if (!url.absoluteString.length) {
        completion(nil);
        return;
    }

    NSInteger roundedSide = MAX(1, (NSInteger)ceil(sideInPx));
    NSString *album = [self albumURIForTrack:track] ?: @"";
    BOOL needsFraming = NO;
    SGImageFraming framing = SGImageFramingDefault;
    [self snapshotFramingForAlbum:album isStoredCover:stored needsFraming:&needsFraming framing:&framing];
    NSArray *cacheKey = coverCacheKey(url.absoluteString, roundedSide, needsFraming ? album : @"", needsFraming ? stored : NO, _framingRevision);
    UIImage *cached = [_covers objectForKey:cacheKey];
    if (cached) {
        completion(cached);
        return;
    }

    SGNativeQueueCoverCallback *callback = [SGNativeQueueCoverCallback new];
    callback.block = completion;
    callback.tokenKey = tokenKeyFor(token);
    callback.hasToken = (token != nil);
    callback.tokenRef = token;
    callback.albumURI = needsFraming ? album : @"";
    callback.isStoredCover = needsFraming ? stored : NO;
    callback.needsFraming = needsFraming;
    callback.framing = framing;

    NSArray *inFlightKey = @[url.absoluteString, @(roundedSide)];
    if (needsFraming) {
        NSArray *plainKey = coverCacheKey(url.absoluteString, roundedSide, @"", NO, _framingRevision);
        UIImage *plainCached = [_covers objectForKey:plainKey];
        if (plainCached) {
            [self renderFramingForImage:plainCached
                              urlString:url.absoluteString
                            roundedSide:roundedSide
                        framingRevision:_framingRevision
                              frameKey:inFlightKey
                              callbacks:@[callback]];
            return;
        }
    }

    SGNativeQueueCoverLoad *existing = _inFlightCovers[inFlightKey];
    if (existing) {
        [existing.callbacks addObject:callback];
        return;
    }

    SGNativeQueueCoverLoad *load = [SGNativeQueueCoverLoad new];
    load.key = inFlightKey;
    load.urlString = url.absoluteString;
    load.roundedSide = roundedSide;
    load.framingRevision = _framingRevision;
    [load.callbacks addObject:callback];
    _inFlightCovers[inFlightKey] = load;

    __weak typeof(self) weakSelf = self;
    if (url.isFileURL) {
        dispatch_async(_decodeQueue, ^{
            UIImage *decoded = [load isCancelled] ? nil : downsampleImageFileURL(url, roundedSide);
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf handleDecodedCover:decoded forLoad:load];
            });
        });
        return;
    }

    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReturnCacheDataElseLoad
                                         timeoutInterval:15.0];
    NSURLSessionDataTask *task = [_session dataTaskWithRequest:request];
    load.task = task;
    SGNativeQueueTaskState *state = [SGNativeQueueTaskState new];
    state.load = load;
    NSNumber *taskID = @(task.taskIdentifier);
    [_delegateQueue addOperationWithBlock:^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || [load isCancelled]) {
            [task cancel];
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf handleDecodedCover:nil forLoad:load];
            });
            return;
        }
        strongSelf->_taskStates[taskID] = state;
        [task resume];
    }];
}

- (void)handleDecodedCover:(UIImage * _Nullable)decoded forLoad:(SGNativeQueueCoverLoad *)load {
    NSCAssert(NSThread.isMainThread, @"handleDecodedCover must run on main thread");
    if (_inFlightCovers[load.key] == load) {
        [_inFlightCovers removeObjectForKey:load.key];
    }
    load.task = nil;
    NSArray<SGNativeQueueCoverCallback *> *callbacks = [load.callbacks copy];
    [load.callbacks removeAllObjects];

    if ([load isCancelled] || !callbacks.count) {
        return;
    }

    NSUInteger rev = load.framingRevision;
    BOOL canStore = decoded && rev == _framingRevision;
    if (canStore) {
        NSArray *plainKey = coverCacheKey(load.urlString, load.roundedSide, @"", NO, rev);
        [_covers setObject:decoded forKey:plainKey cost:imageByteCost(decoded)];
    }

    // Separate unframed callbacks (deliver immediately) from framed callbacks (render off-main).
    NSMutableArray<SGNativeQueueCoverCallback *> *framedCallbacks = [NSMutableArray array];
    for (SGNativeQueueCoverCallback *cb in callbacks) {
        if (cb.cancelled || (cb.hasToken && !cb.tokenRef)) continue;
        if (decoded && cb.needsFraming) {
            [framedCallbacks addObject:cb];
        } else {
            cb.block(decoded);
        }
    }

    if (!framedCallbacks.count || !decoded) return;

    [self renderFramingForImage:decoded
                      urlString:load.urlString
                    roundedSide:load.roundedSide
                framingRevision:rev
                      frameKey:load.key
                      callbacks:framedCallbacks];
}

- (void)renderFramingForImage:(UIImage *)decoded
                    urlString:(NSString *)urlString
                  roundedSide:(NSInteger)roundedSide
              framingRevision:(NSUInteger)rev
                     frameKey:(NSArray *)frameKey
                    callbacks:(NSArray<SGNativeQueueCoverCallback *> *)framedCallbacks {
    NSMutableArray<SGNativeQueueCoverCallback *> *tracked = _inFlightFrames[frameKey];
    if (!tracked) {
        tracked = [NSMutableArray array];
        _inFlightFrames[frameKey] = tracked;
    }
    [tracked addObjectsFromArray:framedCallbacks];

    // Render unique album framings off-main on _decodeQueue.
    NSMutableDictionary<NSArray *, NSValue *> *framingByKey = [NSMutableDictionary dictionary];
    for (SGNativeQueueCoverCallback *cb in framedCallbacks) {
        NSArray *fKey = coverCacheKey(urlString, roundedSide, cb.albumURI, cb.isStoredCover, rev);
        if (!framingByKey[fKey]) {
            SGImageFraming f = cb.framing;
            framingByKey[fKey] = [NSValue valueWithBytes:&f objCType:@encode(SGImageFraming)];
        }
    }

    CGFloat side = decoded.size.width * decoded.scale;
    CGSize target = CGSizeMake(side, side);
    __weak typeof(self) weakSelf = self;
    dispatch_async(_decodeQueue, ^{
        NSMutableDictionary<NSArray *, UIImage *> *rendered = [NSMutableDictionary dictionaryWithCapacity:framingByKey.count];
        for (NSArray *fKey in framingByKey) {
            SGImageFraming f = SGImageFramingDefault;
            [framingByKey[fKey] getValue:&f];
            UIImage *img = SGImageFramingRender(decoded, f, target);
            if (img) rendered[fKey] = img;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSMutableArray<SGNativeQueueCoverCallback *> *active = strongSelf->_inFlightFrames[frameKey];
            [active removeObjectsInArray:framedCallbacks];
            if (active && !active.count) {
                [strongSelf->_inFlightFrames removeObjectForKey:frameKey];
            }
            if (rev == strongSelf->_framingRevision) {
                for (NSArray *fKey in rendered) {
                    UIImage *img = rendered[fKey];
                    [strongSelf->_covers setObject:img forKey:fKey cost:imageByteCost(img)];
                }
            }
            for (SGNativeQueueCoverCallback *cb in framedCallbacks) {
                if (cb.cancelled || (cb.hasToken && !cb.tokenRef)) continue;
                NSArray *fKey = coverCacheKey(urlString, roundedSide, cb.albumURI, cb.isStoredCover, rev);
                cb.block(rendered[fKey] ?: decoded);
            }
        });
    });
}

#pragma mark - NSURLSessionDataDelegate (_delegateQueue)

- (void)session:(NSURLSession *)session
           task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
     newRequest:(NSURLRequest *)request
completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    (void)session;
    (void)task;
    (void)response;
    (void)request;
    // Reject HTTP redirects from allowlisted cover CDNs to prevent redirect hopping.
    completionHandler(nil);
}

- (void)session:(NSURLSession *)session
       dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    (void)session;
    SGNativeQueueTaskState *state = _taskStates[@(dataTask.taskIdentifier)];
    if (!state || [state.load isCancelled]) {
        if (state) state.rejected = YES;
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    if (![response isKindOfClass:NSHTTPURLResponse.class]) {
        state.rejected = YES;
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
    if (http.statusCode != 200 || !isAllowedRemoteCoverURL(http.URL)) {
        state.rejected = YES;
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    NSString *contentType = http.MIMEType.lowercaseString;
    if (![contentType hasPrefix:@"image/"] || [contentType isEqualToString:@"image/svg+xml"]) {
        state.rejected = YES;
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    long long expected = http.expectedContentLength;
    if (expected > (long long)kMaxCoverResponseBytes) {
        state.rejected = YES;
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)session:(NSURLSession *)session
       dataTask:(NSURLSessionDataTask *)dataTask
 didReceiveData:(NSData *)data {
    (void)session;
    SGNativeQueueTaskState *state = _taskStates[@(dataTask.taskIdentifier)];
    if (!state || state.rejected || [state.load isCancelled]) {
        [dataTask cancel];
        return;
    }
    if (state.data.length + data.length > kMaxCoverResponseBytes) {
        state.rejected = YES;
        [state.data setLength:0];
        [dataTask cancel];
        return;
    }
    [state.data appendData:data];
}

- (void)session:(NSURLSession *)session
           task:(NSURLSessionTask *)task
didCompleteWithError:(nullable NSError *)error {
    (void)session;
    NSNumber *taskID = @(task.taskIdentifier);
    SGNativeQueueTaskState *state = _taskStates[taskID];
    [_taskStates removeObjectForKey:taskID];
    if (!state) return;

    SGNativeQueueCoverLoad *load = state.load;
    BOOL failed = error != nil || state.rejected || [load isCancelled] || !state.data.length;
    NSData *payload = failed ? nil : state.data;
    __weak typeof(self) weakSelf = self;
    if (!payload) {
        // Always dispatch back to main so _inFlightCovers[key] is evicted even on NSURLErrorCancelled.
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf handleDecodedCover:nil forLoad:load];
        });
        return;
    }
    dispatch_async(_decodeQueue, ^{
        UIImage *decoded = [load isCancelled] ? nil : downsampleImageData(payload, load.roundedSide);
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf handleDecodedCover:decoded forLoad:load];
        });
    });
}

@end
