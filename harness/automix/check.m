#import <Foundation/Foundation.h>
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixPairs.h"
#import "Shared/AutoMix/SGAutoMixStructure.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "Shared/AutoMix/SGAutoMixPlanner.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/AutoMix/AutoMixPreview.h"
#import "Shared/AutoMix/SGTransitionFactsInternal.h"
#import "Shared/AutoMix/SGTransitionCommands.h"
#import "Shared/AutoMix/SGTransitionActivity.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/PlayerState.h"

// Real facts and local driver, with Spotify reports and command delivery supplied by the fixture.
@interface SPTPlayerTrack ()
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic, strong) id URI;
@property (nonatomic, copy) NSString *UID;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@implementation SPTPlayerTrack
@end
@interface SPTPlayerOptions ()
@property (nonatomic) BOOL repeatingTrack;
@end
@implementation SPTPlayerOptions
@end
@interface SPTPlayerRestrictions ()
@property (nonatomic) BOOL disallowSkippingNext;
@end
@implementation SPTPlayerRestrictions @end
@interface SPTPlayerState ()
@property (nonatomic) double duration;
@property (nonatomic) double position;
@property (nonatomic) double positionAsOfTimestamp, playbackSpeed;
@property (nonatomic, strong) NSDate *timestamp;
@property (nonatomic, strong) SPTPlayerRestrictions *restrictions;
@property (nonatomic) BOOL isPlaying, isPaused, isLoading;
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, strong) id contextURI;
@property (nonatomic, strong) SPTPlayerOptions *options;
@property (nonatomic, copy) NSArray *future;
@end
@implementation SPTPlayerState
@end

static SPTPlayerState *state;
static SGTransitionSettings settings;
static BOOL local = YES, settingsKnown = YES;
static id<SGPlayerStateObserver> observer;
static SGPlayerMixStage mixer;
static SGTransitionFacts *active;
static SGPlayerOutputWatcher outputWatcher;
static BOOL running;
static double wall = 1000;
double fixtureTime(void) { return wall; }
static double seek;
static SPTPlayerTrack *skipped;
static BOOL refuse;
@interface SPTEsperantoPlayer : NSObject
@end
@implementation SPTEsperantoPlayer
- (SPTPlayerState *)state { return state; }
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    seek = position;
    return nil;
}
- (void)seekTo:(double)seconds { [self seekTo:seconds relative:0 options:nil creatorTimestampPositionMs:0]; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    skipped = track;
    return refuse ? self : nil;
}
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue {
    callback([NSError errorWithDomain:@"player" code:1 userInfo:nil]);
    return self;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params { return nil; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track { return [self skipToNextTrackWithOptions:options track:track loggingParams:nil]; }
- (id)resume:(id)options {
    running = YES;
    state.isPaused = NO;
    outputWatcher(SGPlayerMusicOutput());
    return nil;
}
@end
static SPTEsperantoPlayer *player;
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
double SGPlayerSpeed(void) { return 1; }
BOOL SGPlayerWatchMusicOutput(SGPlayerOutputWatcher watcher) { outputWatcher = watcher; return YES; }
AudioUnit SGPlayerMusicOutput(void) { return (AudioUnit)(uintptr_t)1; }
BOOL SGPlayerMusicOutputRunning(void) { return running; }
BOOL SGPlayerMusicOutputRestarting(void) { return running; }
static double heldLead;
double SGSingHeldLead(void) { return heldLead; }
void SGSingAfterMixPull(void (*finish)(uint64_t)) { finish(llround(heldLead * 48000)); }
double SGSingSourceAsOf(SPTPlayerState *s) { return s.positionAsOfTimestamp; }
void SGSingPerformMixCommand(NSString *destination, dispatch_block_t command) { command(); }
void SGSingEndMix(void) {}
BOOL SGPlayerStageFormat(AudioStreamBasicDescription *format) {
    *format = (AudioStreamBasicDescription){48000, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked |
        kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32, 0};
    return YES;
}
void SGPlayerSetMixStage(SGPlayerMixStage stage) { mixer = stage; }
void SGAutoMixSetLocalActivity(SGTransitionFacts *plan, double (*progress)(void)) { active = plan; }
NSNotificationName const SGAutoMixPlayerOptionsDidChangeNotification = @"options";
UIViewController *SGTopController(void) { return nil; }
NSString *SGL(NSString *key, NSString *fallback) { return fallback; }
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {}
@end
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"local";
NSNotificationName const SGTransitionSettingsDidChangeNotification = @"settings";
static BOOL aware = YES;
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGKeyAutoMixSongAware]) return aware;
    return [key isEqual:SGKeyAutoMix];
}
@interface TimedLine : NSObject
@property NSInteger start, end;
@end
@implementation TimedLine
- (NSUInteger)timing { return 1; }
- (NSArray *)words { return @[@"voice"]; }
@end
static NSDictionary *installed;
NSArray *SGKaraokeInstalledLines(NSString *track) { return installed[track]; }
NSNotificationName const SGKaraokeLinesKeptNotification = @"mix.lyrics";
SGAutoMixStyle SGAutoMixCurrentStyle(void) { return SGAutoMixLocal; }
BOOL SGPlayerPlaybackIsLocal(void) { return local; }
BOOL SGTransitionSettingsRead(SGTransitionSettings *out) { *out = settings; return settingsKnown; }
SPTPlayerState *SGPlayerState(void) { return state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> value) { observer = value; }
NSString *SGURIString(id value) {
    return [value isKindOfClass:NSString.class] ? value :
        [value isKindOfClass:NSURL.class] ? [value absoluteString] : nil;
}

static void require(BOOL ok, NSString *message) {
    if (!ok) { NSLog(@"FAIL: %@", message); exit(1); }
}

static NSDictionary *metadataForBeats(double bpm, NSString *key, BOOL calm, int count) {
    NSMutableArray *beats = [NSMutableArray arrayWithObject:SGPBVarint(1, 4)];
    NSMutableData *lows = [NSMutableData data], *mids = [NSMutableData data];
    for (int i = 0; i <= count; ++i) {
        float at = i * 60 / bpm;
        NSMutableArray *beat = [NSMutableArray array];
        if (i) {
            SGPBField *time = SGPBBytes(1, [NSData dataWithBytes:&at length:4]);
            time.wire = 5;
            [beat addObject:time];
        }
        if (!(i % 4)) [beat addObject:SGPBVarint(3, 1)];
        [beats addObject:SGPBBytes(2, SGPBSerialize(beat))];
        if (i < count) for (int j = 0; j < 4; ++j) {
            SGPBAppendVarint(lows, calm || j < 2 ? 256 : 0);
            SGPBAppendVarint(mids, 128);
        }
    }
    SGPBField *tempo = SGPBBytes(1, [NSData dataWithBytes:&bpm length:8]);
    tempo.wire = 1;
    NSData *camelot = SGPBSerialize(@[SGPBBytes(3, SGPBSerialize(@[SGPBString(1, key)]))]);
    return @{@217: SGPBSerialize(beats), @222: SGPBSerialize(@[tempo, SGPBBytes(2, camelot)]),
             @237: SGPBSerialize(@[SGPBBytes(3, lows), SGPBBytes(4, mids), SGPBBytes(5, mids)])};
}

static NSDictionary *metadataFor(double bpm, NSString *key, BOOL calm) {
    return metadataForBeats(bpm, key, calm, 128);
}

static NSString *first = @"spotify:track:0000000000000000000001", *second = @"spotify:track:0000000000000000000002";
static int batches;
static dispatch_block_t retry;
#define dispatch_time(now, delta) ((uint64_t)(delta))
#define dispatch_after(delay, queue, block) do { \
    require(!retry && (delay) == 15 * NSEC_PER_SEC && (queue) == dispatch_get_main_queue(), @"one grid cooldown on main"); \
    retry = (block); \
} while (0)
#import "Shared/AutoMix/SGAutoMixStructure.m"
#undef dispatch_after
#undef dispatch_time
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    require([path isEqual:SGSpotifyExtendedMetadataPath] &&
            [body isEqual:SGSpotifyExtensionRequest(@[first, second], @[@217, @222, @237])],
            @"one extended request for beats, key and waveform of both tracks");
    ++batches;
    if (batches <= 2) {
        done(nil, batches == 1 ? 503 : 200, batches == 1 ? nil : [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
        return ^{};
    }
    NSMutableArray *groups = [NSMutableArray array];
    NSDictionary *values = metadataFor(120, @"5A", NO);
    for (NSNumber *kind in values) {
        NSMutableArray *group = [NSMutableArray arrayWithObject:SGPBVarint(2, kind.intValue)];
        NSData *value = SGPBSerialize(@[SGPBBytes(2, values[kind])]);
        for (NSString *uri in @[second, first])
            [group addObject:SGPBBytes(3, SGPBSerialize(@[SGPBString(2, uri), SGPBBytes(3, value)]))];
        [groups addObject:SGPBBytes(2, SGPBSerialize(group))];
    }
    done(SGPBSerialize(groups), 200, nil);
    return ^{};
}

static void checkSongs(void) {
    NSMutableDictionary *values = [metadataFor(120, @"5A", NO) mutableCopy];
    SGAutoMixSong a = {[SGAutoMixGrid decode:values], 64, nil}, b = a;
    const float *beats = a.grid.beats.bytes;
    const SGAutoMixBands *wave = a.grid.wave.bytes;
    require(beats && beats[0] == 0 && beats[4] == 2 && wave && wave[0].bass == 1 && wave[2].bass == 0 &&
            wave[2].mids == 1 && wave[2].highs == 1, @"omitted zero beat and multibyte packed bands");
    values[@237] = SGPBSerialize(@[SGPBBytes(4, [NSData dataWithBytes:"\x80" length:1])]);
    require(![SGAutoMixGrid decode:values], @"broken packed band is not a plan");
    values[@237] = metadataFor(120, @"5A", NO)[@237];
    [values removeObjectForKey:@217];
    require(![SGAutoMixGrid decode:values], @"missing beats retain fixed fallback");
    SGAutoMixPlan plan, next;
    require(SGAutoMixChoose(a, b, 0, &plan) && plan.pair.exit == 48 && !plan.pair.entry &&
            plan.seconds == 16 && plan.blend.pulses == 32, @"full eight-bar phrase");
    require(SGAutoMixChoose(a, b, plan.blend.technique, &next) && next.blend.technique != plan.blend.technique,
            @"performed technique makes room for another");
    require(SGAutoMixChoose(a, b, 0, &next) && next.blend.technique == plan.blend.technique &&
            next.pair.exit == plan.pair.exit && next.seconds == plan.seconds, @"same inputs arm the same plan");
    b.grid = [SGAutoMixGrid decode:metadataFor(120, @"11A", NO)];
    require(SGAutoMixChoose(a, b, 0, &next) && next.blend.handoff && next.seconds < 16, @"key clash limits melodic overlap");
    b.grid = [SGAutoMixGrid decode:metadataFor(120, @"5A", YES)];
    require(SGAutoMixChoose(a, b, 0, &next) && (next.blend.technique == SGAutoMixSmooth || next.blend.technique == SGAutoMixWash),
            @"weak beat keeps effects gentle");
    b = (SGAutoMixSong){[SGAutoMixGrid decode:metadataFor(60, @"5A", NO)], 128, nil};
    require(SGAutoMixChoose(a, b, 0, &next) && next.blend.pulses && next.blend.beats[1].source == 1 &&
            next.blend.beats[1].destination == 1, @"double time");
    require(SGAutoMixChoose(b, a, 0, &next) && next.blend.pulses && next.blend.beats[1].source == 1 &&
            next.blend.beats[1].destination == 1, @"half time");
    b = (SGAutoMixSong){[SGAutoMixGrid decode:metadataFor(96, @"5A", NO)], 80, nil};
    require(SGAutoMixChoose(a, b, 0, &next) && !next.blend.pulses && next.blend.handoff && next.seconds == 5,
            @"unmatched beats get a short handoff");
    SGAutoMixSong middle = {[SGAutoMixGrid decode:metadataForBeats(120, @"5A", NO, 36)], 18, nil};
    require(SGAutoMixChoose(a, middle, 0, &plan) && SGAutoMixChoose(middle, a, 0, &next) &&
            plan.seconds == 4 && next.seconds == 4 &&
            plan.pair.entry + plan.seconds < next.pair.exit - next.blend.sourceSeconds,
            @"an 18-second middle song finishes its intro before its own gathering countdown");
    middle = (SGAutoMixSong){[SGAutoMixGrid decode:metadataForBeats(120, @"5A", NO, 20)], 10, nil};
    require(!SGAutoMixChoose(a, middle, 0, &plan), @"no space for two bars plus gather and outro leaves fixed fallback");
}
void SGSpotifyJSON(NSString *path, void (^done)(id, NSInteger)) {
    if ([path isEqual:@"audio-attributes/v1/audio-analysis/0000000000000000000002?format=json"]) {
        done(nil, 404);
        return;
    }
    require([path isEqual:@"audio-attributes/v1/audio-analysis/0000000000000000000001?format=json"], @"only the track ID in the analysis request");
    done(@{@"track": @{@"duration": @200, @"tempo": @120},
           @"bars": @[@{@"start": @0}, @{@"start": @12}, @{@"start": @160}],
           @"sections": @[@{@"start": @0, @"loudness": @-12}, @{@"start": @11.8, @"loudness": @-5},
                           @{@"start": @161, @"loudness": @-14}]}, 200);
}
static SPTPlayerTrack *track(NSString *URI, NSString *UID, NSDictionary *metadata) {
    SPTPlayerTrack *t = [SPTPlayerTrack new];
    t.URI = URI; t.UID = UID; t.metadata = metadata;
    return t;
}
static void report(void) {
    state.timestamp = [NSDate dateWithTimeIntervalSinceReferenceDate:wall];
    state.positionAsOfTimestamp = state.position;
    [observer playerStateDidReport:state];
}
static void fixture(void) {
    state = [SPTPlayerState new];
    state.duration = 200;
    state.playbackSpeed = 1;
    state.restrictions = [SPTPlayerRestrictions new];
    state.track = track(@"spotify:track:a", @"a1", @{@"duration": @"200000"});
    state.future = @[track(@"spotify:track:b", @"b1", @{@"duration": @"180000"})];
    state.contextURI = @"spotify:playlist:test";
    state.options = [SPTPlayerOptions new];
    settings = (SGTransitionSettings){NO, YES, 5000};
    local = settingsKnown = YES;
    report();
}
static OSStatus pullTrack(void *context, UInt32 count, AudioBufferList *data, UInt32 *sounding) {
    for (int c = 0; c < 2; ++c) for (UInt32 i = 0; i < count; ++i)
        ((float *)data->mBuffers[c].mData)[i] = skipped && !refuse ? .5f : .25f;
    *sounding = count;
    return noErr;
}

static float renderSlices(int count) {
    float l[480], r[480];
    struct { AudioBufferList list; AudioBuffer more; } buffers = {{2, {{1, sizeof l, l}}}, {1, sizeof r, r}};
    for (int i = 0; i < count; ++i) require(mixer && !mixer(480, &buffers.list, NULL, pullTrack, NULL), @"render transition audio");
    return r[479];
}

static void checkRefusal(void) {
    refuse = YES;
    [player seekTo:29];
    state.position = 29;
    wall += .05;
    report();
    renderSlices(1600);
    report();
    require(skipped == state.future.firstObject && SGAutoMixEnginePhase() == SGAutoMixDraining,
            @"rejected song-aware skip drains the outgoing song");
    skipped = nil;
    renderSlices(1599);
    float l[512], r[512];
    struct { AudioBufferList list; AudioBuffer more; } buffers = {{2, {{1, sizeof l, l}}}, {1, sizeof r, r}};
    UInt32 got = 0;
    require(mixer && !mixer(512, &buffers.list, &got, pullTrack, NULL) && got == 512,
            @"fill the slice after the last 480 buffered frames");
    for (int i = 0; i < 512; i++)
        require(l[i] == .25f && r[i] == .25f, @"no fade or silence at a refused skip");
    report();
    require(!skipped && !mixer, @"a stale report cannot arm a second skip");
    refuse = NO;
    [player seekTo:0];
}

static void checkFollowingPair(void) {
    fixture();
    state.duration = 64;
    state.track = track(first, @"q1", @{});
    SPTPlayerTrack *middle = track(second, @"q2", @{@"duration": @64000});
    SPTPlayerTrack *third = track(@"spotify:track:c", @"q3", @{@"duration": @64000});
    SPTPlayerTrack *other = track(@"spotify:track:d", @"q4", @{@"duration": @64000});
    NSString *key = @"0000000000000000000002>c";
    state.future = @[middle, third];
    settings = (SGTransitionSettings){NO, NO, 1000};
    state.isPlaying = YES;
    heldLead = 3;
    SGAutoMixPairSave(key, &(SGAutoMixPair){30, 1});
    player = [SPTEsperantoPlayer new];
    SGAutoMixStartDriver();
    require(SGAutoMixCurrentTransition().outStart == 63 && SGAutoMixCurrentTransition().inEnd == 1,
            @"gathering at 29 s requires the former one-second fallback");
    SGAutoMixPairSave(key, &(SGAutoMixPair){31, 1});
    require(SGAutoMixCurrentTransition().inEnd == 16, @"gathering at 30 s leaves the song-aware plan");
    SGAutoMixPairSave(key, &(SGAutoMixPair){10, 1});
    require(SGAutoMixCurrentTransition().inEnd == 1, @"editing the saved exit restores fallback");
    state.future = @[middle, other, third];
    report();
    require(SGAutoMixCurrentTransition().inEnd == 16, @"replacing third song removes its saved deadline");
    state.future = @[middle, third];
    report();
    require(SGAutoMixCurrentTransition().inEnd == 1, @"returning third song restores fallback");
    SGAutoMixPairSave(key, NULL);
    require(SGAutoMixCurrentTransition().inEnd == 16, @"removing saved pair restores song-aware mixing");
    checkRefusal();
    SGAutoMixPairSave(key, &(SGAutoMixPair){10, 1});
    state.position = 57;
    wall += 57;
    report();
    renderSlices(50);
    state.future = @[middle, third, other];
    report();
    renderSlices(150);
    require(SGAutoMixEnginePhase() == SGAutoMixGathering, @"an unrelated queue edit preserves the armed countdown");
    renderSlices(100);
    wall += 3;
    state.position = 60;
    report();
    require(skipped == middle, @"fallback targets the queued occurrence even if the decoder reaches EOF during the skip");
    running = YES;
    state.track = middle;
    state.future = @[third];
    state.position = 0;
    report();
    outputWatcher(SGPlayerMusicOutput());
    require(renderSlices(50) > .5f, @"same-output restart after skip retains the outgoing deck");
    renderSlices(350);
    running = NO;
    wall += 4;
    state.position = 1;
    report();
    require(SGAutoMixEnginePhase() == SGAutoMixScheduled && SGAutoMixCurrentTransition().outStart == 10,
            @"saved exit arms with three seconds held after the audible blend");
    renderSlices(499);
    require(SGAutoMixEnginePhase() == SGAutoMixScheduled, @"not gathering before source position 9");
    renderSlices(1);
    require(SGAutoMixEnginePhase() == SGAutoMixGathering, @"saved transition gathers at source position 9");
    renderSlices(100);
    require(SGAutoMixEnginePhase() == SGAutoMixReady, @"saved transition ready at exit 10");
    [player seekTo:40];
    state.isPlaying = NO;
    heldLead = 0;
    SGAutoMixPairSave(key, NULL);
}

static void checkPreview(BOOL paused, BOOL duplicate) {
    fixture();
    NSString *key = duplicate ? @"a>a" : @"a>b";
    if (duplicate) state.future = @[track(@"spotify:track:a", @"a2", @{@"duration": @"200000"})];
    settings = (SGTransitionSettings){NO, NO, 1000};
    state.isPlaying = YES;
    state.isPaused = paused;
    skipped = nil;
    SGAutoMixPairSave(key, &(SGAutoMixPair){175, 20});
    state.restrictions.disallowSkippingNext = YES;
    require(!SGAutoMixPlayTransition(key, (SGAutoMixPair){150, 12}), @"cannot skip a restricted outgoing song");
    state.restrictions.disallowSkippingNext = NO;
    SGTransitionObserveActivityClock(state);
    require(SGAutoMixPlayTransition(key, (SGAutoMixPair){150, 12}) && seek == 148, @"preview seeks into outgoing song");
    if (paused) {
        require(running && !state.isPaused, @"resume starts the connected output");
        __block BOOL started = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!started && deadline.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
        require(started, @"output watcher delivered before the next report");
        wall += 1;
        state.position = 149;
        report();
    } else {
        state.position = 148;
        report();
        require(!mixer, @"a target stamped before the seek landed is not confirmation");
        wall += .05;
        state.position = 20;
        report();
        require(!mixer && SGAutoMixEnginePhase() == SGAutoMixIdle, @"stale outgoing report cannot arm preview");
        wall += .05;
        state.position = 148;
        report();
        require(SGAutoMixEnginePhase() == SGAutoMixScheduled, @"preview lands two seconds before the chosen exit");
        renderSlices(25);
        wall += .25;
        state.position = 148.25;
        report();
        renderSlices(75);
        wall += .75;
    }
    require(mixer && SGAutoMixEnginePhase() == SGAutoMixGathering, @"preview gathers at 149 seconds");
    renderSlices(100);
    require(SGAutoMixEnginePhase() == SGAutoMixReady && !skipped, @"full overlap is buffered at 150 seconds");
    state.position = 150;
    wall += 1;
    report();
    require(skipped == state.future.firstObject, @"skip only after buffering the exit");
    if (duplicate) {
        report();
        require(seek == 148 && !active && SGAutoMixEnginePhase() == SGAutoMixReady,
                @"outgoing occurrence after skip cannot start incoming seek or blend");
    }
    state.track = state.future.firstObject;
    state.future = @[];
    state.position = 0;
    state.restrictions.disallowSkippingNext = YES;
    report();
    require(seek == 12 && !active, @"wait for the incoming seek");
    outputWatcher(SGPlayerMusicOutput());
    wall += .05;
    state.position = 12.05;
    report();
    require(SGAutoMixEnginePhase() == SGAutoMixMixing, @"advancing seek starts blend into a final track without visual observers");
    require(active && [active.toURI isEqual:duplicate ? @"spotify:track:a" : @"spotify:track:b"] &&
            [active.toUID isEqual:duplicate ? @"a2" : @"b1"], @"publish the arriving occurrence");
    if (duplicate) {
        renderSlices(10);
        outputWatcher(SGPlayerMusicOutput());
        require(SGAutoMixEnginePhase() == SGAutoMixIdle, @"a later same-output announcement cancels after landing");
    } else require(fabsf(renderSlices(100) - .5f) < .0001f, @"incoming audio takes over");
    report();
    require(!active && !mixer, @"the local blend releases the player");
    SGAutoMixPair saved;
    require(SGAutoMixPairStored(key, &saved) && saved.exit == 175 && saved.entry == 20, @"resumed preview never replaces saved cues");
    SGAutoMixPairSave(key, NULL);
    puts(paused ? "PASS paused preview resumes 148 -> 149 and blends without saving" :
                  "PASS stale 20 s report rejected; preview lands at 148 s and blends at 150 s");
}

static void checkOffMainSeek(void) {
    fixture();
    settings = (SGTransitionSettings){NO, NO, 1000};
    state.isPlaying = YES;
    state.position = 198;
    skipped = nil;
    report();
    renderSlices(100);
    report();
    require(skipped && SGAutoMixEnginePhase() == SGAutoMixReady, @"targeted skip awaiting its restart");
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [player seekTo:32];
        outputWatcher(SGPlayerMusicOutput());
    });
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
    require(SGAutoMixEnginePhase() == SGAutoMixIdle, @"a newer off-main command revokes restart before main resets");
}

static void checkScheduledJump(double from, double to, int slices) {
    fixture();
    settings = (SGTransitionSettings){NO, NO, 1000};
    skipped = nil;
    SGAutoMixPairSave(@"a>b", &(SGAutoMixPair){175, 20});
    state.isPlaying = YES;
    state.position = from;
    wall += 1;
    report();
    require(SGAutoMixEnginePhase() == SGAutoMixScheduled, @"initial countdown is armed");
    renderSlices(10);
    wall += .1;
    state.position = to;
    report();
    renderSlices(slices - 1);
    require(SGAutoMixEnginePhase() == SGAutoMixScheduled, @"jump must not cause an early gather");
    report();
    renderSlices(1);
    require(SGAutoMixEnginePhase() == SGAutoMixGathering, @"fresh jump reanchors once, duplicate report preserves countdown");
    [player seekTo:40];
    require(!mixer && !skipped, @"external seek cancels the previous transition");
    SGAutoMixPairSave(@"a>b", NULL);
    printf("PASS scheduled jump %.0f -> %.0f gathers at 174 s\n", from, to);
}
int main(void) {
    @autoreleasepool {
        __block NSUInteger changes = 0;
        [NSNotificationCenter.defaultCenter addObserverForName:SGAutoMixTransitionDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                require(NSThread.isMainThread, @"notification on main");
                changes++;
            }];
        SGAutoMixStartTransitionObserver();
        checkSongs();
        SGAutoMixAskStructure(first, second);
        dispatch_block_t evicted = retry;
        retry = nil;
        SGAutoMixAskStructure(nil, nil);
        SGAutoMixAskStructure(first, second);
        require(evicted && retry, @"both HTTP and transport failures schedule a cooldown");
        evicted();
        SGAutoMixAskStructure(first, second);
        require(batches == 2, @"evicted failure cannot reopen a replacement pair");
        retry();
        retry = nil;
        require(batches == 2, @"cooldown alone does not send another request");
        SGAutoMixAskStructure(first, second);
        SGAutoMixSongMap *map = SGAutoMixMap(first);
        require([map structureForExit:YES seconds:5].cue == 160 && [map structureForExit:NO seconds:5].cue == 12,
                @"align the first and last loud sections to bars");
        require(![SGAutoMixSongMap read:@{@"track": NSNull.null}], @"invalid analysis leaves manual points available");
        fixture();
        state.duration = 64;
        state.contextURI = nil;
        state.track = track(first, @"q1", @{});
        state.future = @[track(second, @"q2", @{@"duration": @64000})];
        settings = (SGTransitionSettings){NO, NO, 5000};
        SGAutoMixPlan autoPlan;
        require(SGAutoMixPlaybackPlan(state, 0, 0, &autoPlan) && autoPlan.seconds == 5, @"pending data keeps fixed fallback");
        __block BOOL arrived = NO;
        id notice = [NSNotificationCenter.defaultCenter addObserverForName:SGTransitionSettingsDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) { arrived = YES; }];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!arrived && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
        [NSNotificationCenter.defaultCenter removeObserver:notice];
        SGAutoMixAskStructure(first, second);
        require(arrived && batches == 3 && SGAutoMixPlaybackPlan(state, 0, 0, &autoPlan) && autoPlan.seconds == 16,
                @"cached arrival updates a pair without playlist context");
        TimedLine *verse = [TimedLine new], *intro = [TimedLine new];
        verse.start = 48000;
        verse.end = 56000;
        intro.end = 8000;
        installed = @{@"0000000000000000000001": @[verse], @"0000000000000000000002": @[intro]};
        require(SGAutoMixPlaybackPlan(state, 0, 0, &autoPlan) && autoPlan.pair.exit >= 56 && !autoPlan.pair.entry,
                @"newly installed lyrics on both tracks avoid dueling vocals without cutting a line");
        installed = nil;
        require(SGAutoMixPlaybackPlan(state, 40, 0, &autoPlan) && autoPlan.seconds == 5, @"too late to gather leaves original transition");
        aware = NO;
        require(SGAutoMixPlaybackPlan(state, 0, 0, &autoPlan) && autoPlan.seconds == 5, @"switch off restores slider length");
        aware = YES;
        SGAutoMixPairSave(SGAutoMixPairKey(state), &(SGAutoMixPair){52, 3});
        require(SGAutoMixPlaybackPlan(state, 0, 0, &autoPlan) && autoPlan.pair.exit == 52 && autoPlan.pair.entry == 3 &&
                autoPlan.seconds == 5 && !autoPlan.blend.technique, @"saved pair wins over grids");
        SGAutoMixPairSave(SGAutoMixPairKey(state), NULL);
        changes = 0;
        fixture();
        NSString *key = SGAutoMixPairKey(state);
        require([key isEqual:@"a>b"], @"a transition is ordered");
        SGAutoMixPairSave(key, &(SGAutoMixPair){150.5, 12});
        SGAutoMixPlan plan;
        settings = (SGTransitionSettings){NO, NO, 5000};
        require(SGAutoMixPlanCurrent(state, NULL, &plan) && plan.pair.exit == 150.5 && plan.pair.entry == 12,
                @"saved cues play in another occurrence");
        SGAutoMixSetLocalPlan(state, &plan);
        require(SGAutoMixCurrentTransition().outEnd == 155.5 && SGAutoMixCurrentTransition().inEnd == 17, @"local transition windows");
        require(SGAutoMixPlanCurrent(state, &(SGAutoMixPair){100, 0}, &plan) && plan.pair.exit == 100,
                @"preview overrides the saved transition");
        SGAutoMixPair original;
        require(!SGAutoMixPairStored(@"b>a", &original), @"reverse order stays automatic");
        require(SGAutoMixPairStored(key, &original) && original.exit == 150.5, @"preview does not persist");
        SGAutoMixPairSave(key, NULL);
        require(!SGAutoMixPairStored(key, &original), @"reset restores automatic");
        SGAutoMixSetLocalPlan(nil, NULL);
        changes = 0;
        fixture();
        SGTransitionFacts *facts = SGAutoMixCurrentTransition();
        require(facts.kind == SGTransitionKindCrossfade && facts.timesKnown &&
                facts.outStart == 195 && facts.outEnd == 200 && facts.inStart == 0 && facts.inEnd == 5,
                @"5000 milliseconds crossfade -> literal seconds");
        NSUInteger before = changes;
        report();
        require(SGAutoMixCurrentTransition() == facts && changes == before,
                @"identical report preserves cached object without notification");
        state.track.metadata = @{@"duration": @"200000", @"position": @"198000", @"image_url": @"changed"};
        report();
        require(SGAutoMixCurrentTransition() == facts && changes == before,
                @"seek across window and unrelated metadata are not facts changes");
        ((SPTPlayerTrack *)state.future[0]).UID = @"b2";
        report();
        require([SGAutoMixCurrentTransition().toUID isEqual:@"b2"] && changes == before + 1,
                @"queue UID change notifies once");
        local = NO;
        report();
        require(SGAutoMixCurrentTransition() == nil && changes == before + 2,
                @"remote device must not advertise local blending");
        report();
        require(changes == before + 2, @"repeated absence does not notify");
        fixture();
        state.future = @[];
        report();
        require(!SGAutoMixCurrentTransition(), @"last song has no transition");
        fixture();
        state.contextURI = @"spotify:album:test";
        report();
        require(!SGAutoMixCurrentTransition(), @"ordered album gapless despite crossfade setting");
        fixture();
        settings = (SGTransitionSettings){NO, NO, 5000};
        report();
        require(!SGAutoMixCurrentTransition(), @"both styles off");
        fixture();
        settingsKnown = NO;
        report();
        require(!SGAutoMixCurrentTransition(), @"unloaded preferences are unknown");
        fixture();
        settings.automix = YES;
        report();
        require(SGAutoMixCurrentTransition().kind == SGTransitionKindCrossfade,
                @"no Automix metadata falls back to configured Crossfade");
        state.track.metadata = @{@"duration": @"188357",
            @"automix.fade_out_cuepoint.position": @"159403", @"automix.fade_out_cuepoint.tempo": @"140"};
        ((SPTPlayerTrack *)state.future[0]).metadata = @{@"duration": @"232500",
            @"automix.fade_in_cuepoint.position": @"0", @"automix.fade_in_cuepoint.tempo": @"142"};
        report();
        require(!SGAutoMixCurrentTransition(), @"Automix cue/tempo without mode must not invent Crossfade");
        state.track.metadata = @{@"duration": @"188357", @"automix.mode": @"default",
            @"automix.fade_out_cuepoint.position": @"159403", @"automix.fade_out_cuepoint.tempo": @"140"};
        ((SPTPlayerTrack *)state.future[0]).metadata = @{@"duration": @"232500", @"automix.mode": @"default",
            @"automix.fade_in_cuepoint.position": @"0", @"automix.fade_in_cuepoint.tempo": @"142"};
        report();
        facts = SGAutoMixCurrentTransition();
        require(facts.kind == SGTransitionKindSpotifyAutomix && !facts.timesKnown &&
                facts.outStart == 0 && facts.outEnd == 0 && facts.inStart == 0 && facts.inEnd == 0,
                @"real cue points alone do not expose fade windows (159.403 s is not the boundary)");
        ((SPTPlayerTrack *)state.future[0]).metadata = @{@"duration": @"232500", @"automix.mode": @"default",
            @"automix.fade_in_cuepoint.position": @"NaN", @"automix.fade_in_cuepoint.tempo": @"142"};
        report();
        require(!SGAutoMixCurrentTransition(), @"malformed pair metadata fails closed, not Crossfade");
        fixture();
        ((SPTPlayerTrack *)state.future[0]).URI = @"spotify:track:a";
        report();
        require([SGAutoMixCurrentTransition().fromUID isEqual:@"a1"] &&
                [SGAutoMixCurrentTransition().toUID isEqual:@"b1"],
                @"repeated URI with a different queue UID remains a pair");
        SPTPlayerTrack *duplicate = state.future.firstObject;
        duplicate.UID = @"a1";
        report();
        require(!SGAutoMixCurrentTransition(), @"identical queue occurrence is not a transition");
        settings = (SGTransitionSettings){NO, NO, 5000};
        require(!SGAutoMixPlanCurrent(state, NULL, &plan), @"equal UIDs cannot form a local repeat pair");
        duplicate.UID = nil;
        require(!SGAutoMixPlanCurrent(state, NULL, &plan), @"repeat needs an incoming UID");
        duplicate.UID = @"a2";
        state.track.UID = nil;
        require(!SGAutoMixPlanCurrent(state, NULL, &plan), @"repeat needs an outgoing UID");
        fixture();
        state.track.metadata = @{@"duration": @"3000"};
        ((SPTPlayerTrack *)state.future[0]).metadata = @{@"duration": @"2000"};
        report();
        facts = SGAutoMixCurrentTransition();
        require(facts.timesKnown && facts.outStart == 0 && facts.outEnd == 3 && facts.inEnd == 2,
                @"clamp each crossfade window to its own song");
        fixture();
        ((SPTPlayerTrack *)state.future[0]).metadata = @{};
        report();
        require(!SGAutoMixCurrentTransition().timesKnown, @"missing duration never invents times");
        state.track.metadata = @{@"duration": @"-1000"};
        report();
        require(!SGAutoMixCurrentTransition().timesKnown, @"inverted duration cannot form a window");
        fixture();
        state.options.repeatingTrack = YES;
        report();
        require(!SGAutoMixCurrentTransition(), @"repeating current does not blend to future");
        checkFollowingPair();
        checkPreview(YES, NO);
        checkPreview(NO, NO);
        checkPreview(NO, YES);
        checkScheduledJump(20, 173, 100);
        checkScheduledJump(173, 172, 200);
        checkOffMainSeek();
        NSLog(@"PASS: AutoMix transition facts");
    }
    return 0;
}
