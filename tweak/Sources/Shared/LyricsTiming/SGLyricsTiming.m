#import "SGLyricsTiming.h"
#import "SGTimingCache.h"
#import "SGTimingEngine.h"
#import "Core/SGCore.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/Lossless/SGLosslessStore.h"
#import "Shared/LyricsSources/LyricsSourceState.h"
#import "Shared/ModelDownload/SGModelPicker.h"
#import "Shared/Player/PlayerState.h"

NSNotificationName const SGLyricsTimingChanged = @"spotifyglass.lyricsTiming.changed";

@interface SGTimingJob : NSObject
@property (nonatomic, copy) NSString *track;
@property (nonatomic, strong) NSArray<SGKaraokeLine *> *source, *aligned;
@property (nonatomic, strong) SGTimingText *snapshot;
@property (nonatomic, copy) NSData *clocks;
@property (nonatomic, strong) NSURL *folder;
@property (atomic) BOOL cancelled;
@property (nonatomic) BOOL automatic, suppressed, draining;
@property (nonatomic, strong) NSData *pendingPCM;
@property (nonatomic) SGLyricsTimingState state;
@property (nonatomic) NSInteger part;
@property (nonatomic) double progress, duration;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) SGTimingCapture *capture;
@end
@implementation SGTimingJob
@end

static SGTimingJob *current, *running;
static dispatch_block_t pendingRemoval;
static SGTimingCache *cache;
static dispatch_queue_t cacheQueue, audioQueue, inferenceQueue;
static NSHashTable<SGTimingJob *> *jobs;
static void begin(SGTimingJob *job, BOOL automatic);

static BOOL eligible(NSString *track, NSArray<SGKaraokeLine *> *lines) {
    return track.length && lines.count && !lines.firstObject.fileOwned && !SGLyricsPinnedID(track) &&
        !SGLyricsChosenSource(track) && SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone;
}

static void notify(SGTimingJob *job, BOOL publish) {
    if (publish) [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:job.track];
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsTimingChanged object:job.track];
}

static void untap(SGTimingJob *job) {
    if (job.timer) {
        [job.timer invalidate];
        job.timer = nil;
        SGAudioSetLyricsTap(NULL);
    }
    job.capture = nil;
}

static void stop(SGTimingJob *job) {
    job.cancelled = YES;
    job.pendingPCM = nil;
    untap(job);
}

static void setup(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[SGTimingCache alloc] initWithDirectory:[SGLyricsTimingModels().folder URLByAppendingPathComponent:@"Cache"]
                                              byteLimit:16 * 1024 * 1024];
        cacheQueue = dispatch_queue_create("spotifyglass.lyricsTiming.cache", DISPATCH_QUEUE_SERIAL);
        audioQueue = dispatch_queue_create("spotifyglass.lyricsTiming.capture",
            dispatch_queue_attr_make_with_autorelease_frequency(DISPATCH_QUEUE_SERIAL, DISPATCH_AUTORELEASE_FREQUENCY_WORK_ITEM));
        inferenceQueue = dispatch_queue_create("spotifyglass.lyricsTiming.infer", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        jobs = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:SGLyricsTimingModels().notification object:nil queue:nil usingBlock:^(NSNotification *note) {
            SGModelStore *store = SGLyricsTimingModels();
            if (current.state == SGTimingDownloading && !store.downloading) {
                if (store.url) begin(current, NO);
                else current.state = store.error ? SGTimingFailed : SGTimingIdle;
            } else if (current && current.state == SGTimingIdle && store.url && !current.suppressed &&
                       SGFlag(SGKeyLyricsTimingAutomatic, NO)) {
                begin(current, YES);
            }
            notify(current, NO);
        }];
        for (NSString *name in @[SGLyricsPinDidChangeNotification, SGLyricsDidReloadNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                SGLyricsTimingPlaying(SGKaraokePlayingTrack());
            }];
        }
    });
}

static BOOL valid(SGTimingJob *job) {
    return !job.cancelled && job == current && [job.track isEqual:SGKaraokePlayingTrack()] &&
        job.source == SGKaraokeInstalledLines(job.track) && eligible(job.track, job.source);
}

static BOOL project(SGTimingJob *job, NSData *clocks) {
    if (!clocks) return NO;
    NSArray *lines = SGTimingApply(job.source, clocks, llround(job.duration * 1000));
    if (!lines) return NO;
    job.aligned = lines;
    job.clocks = clocks;
    return YES;
}

static void finish(SGTimingJob *job, NSData *clocks) {
    if (!valid(job)) return;
    BOOL applied = project(job, clocks);
    job.state = job.aligned ? SGTimingSynced : SGTimingFailed;
    job.progress = job.aligned ? 1 : 0;
    notify(job, applied);
}

// Only the running job retains PCM on the worker. The current track owns the sole waiting buffer.
static void runPending(void) {
    if (running) return;
    if (pendingRemoval) {
        pendingRemoval();
        pendingRemoval = nil;
        return;
    }
    if (!current.pendingPCM || !valid(current)) return;
    SGTimingJob *job = running = current;
    NSData *pcm = job.pendingPCM;
    job.pendingPCM = nil;
    NSString *language = SGLanguageBase(SGLyricsSongLanguage(job.track, job.source));
    dispatch_async(inferenceQueue, ^{
        @autoreleasepool {
            NSData *result = SGTimingInfer(job.folder, pcm, job.snapshot, language, ^BOOL{ return job.cancelled; },
                ^(NSInteger stage, double progress) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (job.cancelled || job != current) return;
                        job.part = stage;
                        job.progress = progress;
                        notify(job, NO);
                    });
                });
            dispatch_async(cacheQueue, ^{
                if (job.cancelled) return;
                BOOL saved = result && [cache save:job.track digest:job.snapshot.digest clocks:result];
                dispatch_async(dispatch_get_main_queue(), ^{ finish(job, saved ? result : nil); });
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            running = nil;
            runPending();
        });
    });
}

static void infer(SGTimingJob *job, NSData *pcm) {
    untap(job);
    if (!valid(job)) return;
    job.state = SGTimingAligning;
    job.part = 1;
    job.progress = 0;
    job.pendingPCM = pcm;
    runPending();
    notify(job, NO);
}

static void tick(SGTimingJob *job) {
    if (!valid(job)) { stop(job); return; }
    if (job.draining) return;
    job.draining = YES;
    SPTPlayerState *state = SGPlayerState();
    BOOL playing = state.isPlaying && !state.isPaused && !state.isLoading && SGPlayerPlaybackIsLocal() &&
        fabs(state.playbackSpeed - 1) <= 0.001 && (![state respondsToSelector:@selector(isBuffering)] || !state.isBuffering);
    double position = state.position;
    uint64_t write = SGTimingWritePosition();
    SGTimingCapture *capture = job.capture;
    dispatch_async(audioQueue, ^{
        if (job.cancelled) return;
        [capture drainTo:write seconds:position playing:playing];
        double coverage = capture.coverage;
        NSData *pcm = capture.completedPCM;
        dispatch_sync(dispatch_get_main_queue(), ^{
            job.draining = NO;
            if (job.cancelled || job.capture != capture) return;
            if (pcm) infer(job, pcm);
            else if (job.progress != coverage) {
                job.progress = coverage;
                notify(job, NO);
            }
        });
    });
}

static void begin(SGTimingJob *job, BOOL automatic) {
    if (pendingRemoval || !valid(job) || !SGLyricsTimingModels().url) return;
    SPTPlayerState *state = SGPlayerState();
    job.automatic = automatic;
    job.folder = SGLyricsTimingModels().url;
    job.state = SGTimingCapturing;
    job.progress = 0;
    job.duration = state.duration;
    if (!(job.duration > 0 && job.duration <= SGTimingMaxSeconds)) { finish(job, nil); return; }
    NSString *uri = SGURIString(state.track.URI), *title = state.track.trackTitle ?: @"";
    id local = state.track.metadata[@"local_file_path"];
    NSString *path = [local isKindOfClass:NSString.class] ? local : nil;
    SGLocalMusicSong *match = nil;
    if ([uri hasPrefix:@"spotify:local:"]) {
        for (SGLocalMusicSong *song in SGLocalMusicStore.sharedStore.index.songs) {
            if ([song.playbackURI isEqual:uri]) { match = song; break; }
        }
    }
    notify(job, NO);
    dispatch_async(audioQueue, ^{
        if (job.cancelled) return;
        SGTimingCancelled cancelled = ^BOOL{ return job.cancelled; };
        NSData *pcm = path.length ? SGTimingDecode([NSURL fileURLWithPath:path], cancelled) : nil;
        if (!pcm && match && !job.cancelled) {
            NSURL *url = [SGLocalAudioFolder() URLByAppendingPathComponent:match.name];
            if ([match.fileIdentity isEqual:SGLocalMusicFileIdentity(url)]) pcm = SGTimingDecode(url, cancelled);
        }
        if (!pcm && uri && !job.cancelled) {
            NSString *file = SGLosslessAudioPath(uri, title, job.duration);
            if (file) pcm = SGTimingDecode([NSURL fileURLWithPath:file], cancelled);
        }
        if (job.cancelled) return;
        SGTimingCapture *capture = pcm ? nil : [[SGTimingCapture alloc] initWithDuration:job.duration];
        // Finish the handoff before the serial producer can decode another recording.
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (!valid(job)) return;
            if (pcm) { infer(job, pcm); return; }
            if (!capture) { finish(job, nil); return; }
            job.capture = capture;
            SGAudioSetLyricsTap(SGTimingPush);
            tick(job);
            job.timer = [NSTimer timerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) { tick(job); }];
            [NSRunLoop.mainRunLoop addTimer:job.timer forMode:NSRunLoopCommonModes];
        });
    });
}

static SGTimingJob *newJob(NSString *track, NSArray *source, SGTimingText *snapshot) {
    SGTimingJob *job = [SGTimingJob new];
    job.track = track;
    job.source = source;
    job.snapshot = snapshot;
    job.duration = SGPlayerState().duration;
    [jobs addObject:job];
    return job;
}

void SGLyricsTimingPlaying(NSString *track) {
    if (!SGLyricsTimingSupported()) return;
    NSArray *source = SGKaraokeInstalledLines(track);
    BOOL same = [track isEqual:current.track];
    BOOL allowed = eligible(track, source);
    if (same && current.source == source && allowed && !current.cancelled) return;
    SGTimingText *snapshot = allowed ? [[SGTimingText alloc] initWithLines:source] : nil;
    if (same && !current.cancelled && [snapshot.digest isEqual:current.snapshot.digest]) {
        current.source = source;
        if (current.clocks && !project(current, current.clocks)) {
            current.aligned = nil;
            current.clocks = nil;
            if (current.state == SGTimingSynced) current.state = SGTimingIdle;
        }
        return;
    }
    if (current && (same || current.state != SGTimingAligning || current.pendingPCM)) stop(current);
    current = nil;
    if (!allowed) return;
    setup();
    for (SGTimingJob *old in jobs) if ([old.track isEqual:track]) stop(old);
    SGTimingJob *job = current = newJob(track, source, snapshot);
    dispatch_async(cacheQueue, ^{
        NSData *clocks = [cache load:track digest:snapshot.digest];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!valid(job) || job.state != SGTimingIdle) return;
            if (project(job, clocks)) {
                job.state = SGTimingSynced;
                job.progress = 1;
                notify(job, YES);
            } else if (SGFlag(SGKeyLyricsTimingAutomatic, NO) && SGLyricsTimingModels().url) begin(job, YES);
            else notify(job, NO);
        });
    });
}

NSArray *SGLyricsTimingDisplay(NSString *track, NSArray<SGKaraokeLine *> *source, BOOL pinned) {
    if (!pinned && current.source == source && [track isEqual:current.track]) return current.aligned ?: source;
    return source;
}

BOOL SGLyricsTimingCanStart(NSString *track) {
    return SGLyricsTimingSupported() && [track isEqual:SGKaraokePlayingTrack()] && eligible(track, SGKaraokeInstalledLines(track));
}

SGLyricsTimingState SGLyricsTimingStatus(NSString *track, double *progress, NSInteger *part) {
    BOOL active = [track isEqual:current.track];
    SGModelStore *store = SGLyricsTimingModels();
    if (progress) *progress = store.downloading ? store.progress : active ? current.progress : 0;
    if (part) *part = active ? current.part : 0;
    if (store.downloading && active) return SGTimingDownloading;
    return active ? current.state : SGTimingIdle;
}

void SGLyricsTimingStart(NSString *track) {
    if (!SGLyricsTimingCanStart(track)) return;
    SGLyricsTimingPlaying(track);
    SGTimingJob *job = current;
    if (job.state == SGTimingCapturing || job.state == SGTimingAligning || job.state == SGTimingDownloading) return;
    SGModelStore *store = SGLyricsTimingModels();
    if (store.url) { begin(job, NO); return; }
    SGModelAsk(SGLyricsTimingTitle(), SGLyricsTimingDownloadMessage(), SGL(@"settings.dj.model.download", @"Download"), NO, ^{
        if (!valid(job)) return;
        if (store.url) { begin(job, NO); return; }
        job.state = SGTimingDownloading;
        [store download];
        notify(job, NO);
    });
}

void SGLyricsTimingCancel(void) {
    SGTimingJob *job = current;
    if (!job) return;
    stop(job);
    current = newJob(job.track, job.source, job.snapshot);
    current.aligned = job.aligned;
    current.clocks = job.clocks;
    current.state = job.aligned ? SGTimingSynced : SGTimingIdle;
    current.suppressed = YES;
    if (SGLyricsTimingModels().downloading) [SGLyricsTimingModels() cancel];
    notify(current, NO);
}

void SGLyricsTimingPrepareRemoval(dispatch_block_t remove) {
    if (pendingRemoval) return;
    pendingRemoval = remove;
    for (SGTimingJob *job in jobs) if (job != current) stop(job);
    SGLyricsTimingCancel();
    runPending();
}

void SGLyricsTimingRemove(NSString *track) {
    if (![track isEqual:current.track] || !current.aligned) return;
    SGLyricsTimingCancel();
    SGTimingJob *job = current;
    dispatch_async(cacheQueue, ^{
        if (![cache remove:track digest:job.snapshot.digest]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (job != current) return;
            job.aligned = nil;
            job.clocks = nil;
            job.state = SGTimingIdle;
            notify(job, YES);
        });
    });
}

void SGLyricsTimingCacheSize(BOOL clear, void (^done)(long long)) {
    setup();
    if (clear) {
        for (SGTimingJob *job in jobs) stop(job);
        if (current) {
            current = newJob(current.track, current.source, current.snapshot);
            current.suppressed = YES;
            notify(current, YES);
        }
    }
    dispatch_async(cacheQueue, ^{
        long long bytes = [cache bytesClearing:clear];
        dispatch_async(dispatch_get_main_queue(), ^{ done(bytes); });
    });
}

void SGLyricsTimingAutomaticChanged(BOOL enabled) {
    if (!enabled) {
        if (current.automatic && (current.state == SGTimingCapturing || current.state == SGTimingAligning)) SGLyricsTimingCancel();
    } else if (current && current.state == SGTimingIdle) {
        current.suppressed = NO;
        if (SGLyricsTimingModels().url) begin(current, YES);
    }
}
