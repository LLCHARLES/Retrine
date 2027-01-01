#import "Core/SGCore.h"
#import "AutoMix.h"
#import "AutoMixPreview.h"
#import "SGTransitionFactsInternal.h"
#import "SGTransitionActivity.h"
#import "SGAutoMixPairs.h"
#import "SGAutoMixStructure.h"
#import "SGAutoMixEngine.h"
#import "SGTransitionCommands.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Settings/SGPageStyle.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import <stdatomic.h>

static _Atomic uint64_t restartSerial;

static double outputRate(void) {
    AudioStreamBasicDescription f;
    if (!SGPlayerStageFormat(&f) || f.mFormatID != kAudioFormatLinearPCM || f.mChannelsPerFrame != 2 ||
        f.mBitsPerChannel != 32 || f.mBytesPerFrame != sizeof(float) || !(f.mFormatFlags & kAudioFormatFlagIsFloat) ||
        !(f.mFormatFlags & kAudioFormatFlagIsNonInterleaved) || f.mFormatFlags & kAudioFormatFlagIsBigEndian ||
        !(f.mSampleRate > 0 && f.mSampleRate <= SGAutoMixMaxRate)) return 0;
    return f.mSampleRate;
}

static BOOL eligible(SPTPlayerState *state, BOOL arriving) {
    return SGFlag(SGKeyAutoMix, NO) && SGAutoMixCurrentStyle() == SGAutoMixLocal && SGPlayerPlaybackIsLocal() &&
        !state.options.repeatingTrack && fabs(SGPlayerSpeed() - 1) < .001 && SGPublishedPlayer() &&
        (arriving || !SGPlayerRestricted(state, @"disallowSkippingNext")) && !SGPlayerRestricted(state, @"disallowSeeking");
}

@interface SGAutoMixDriver : NSObject <SGPlayerStateObserver>
- (void)updateFromReport:(BOOL)report;
- (void)reset;
- (BOOL)preview:(NSString *)key pair:(SGAutoMixPair)pair;
@end

static SGAutoMixDriver *driver;
static void *phaseSignal;
static BOOL issuing;

static void commandIssued(uint64_t serial) {
    if (issuing) atomic_store(&restartSerial, serial);
    else [driver reset];
}

static void finishMix(uint64_t bufferedFrames) {
    if (SGAutoMixEngineFinish(bufferedFrames))
        dispatch_source_merge_data((__bridge dispatch_source_t)phaseSignal, 1);
}

// SpeedPitch's release/acquire handoff publishes the process-lifetime source before the first pull.
static OSStatus mixStage(UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGPlayerPull pull, void *context) {
    SGAutoMixPhase before = SGAutoMixEnginePhase();
    OSStatus status = SGAutoMixEngineStage(frames, data, sounding, pull, context);
    SGAutoMixPhase after = SGAutoMixEnginePhase();
    if (after == SGAutoMixMixing) SGSingAfterMixPull(finishMix);
    else if (before != after) dispatch_source_merge_data((__bridge dispatch_source_t)phaseSignal, 1);
    return status;
}

@implementation SGAutoMixDriver {
    NSString *_key, *_source, *_destination, *_sourceUID, *_destinationUID;
    SGAutoMixPlan _plan;
    BOOL _preview, _awaitingLanding, _skipped, _seeking, _announced;
    double _previewTarget, _previewIssuedAt;
    double _scheduledAt, _scheduledPosition;
    uint64_t _intent, _recent;
    double _rate;
    SGTransitionFacts *_facts;
}

#if SG_DRIVER
- (NSDictionary *)diagnostics {
    SPTPlayerState *state = SGPlayerState();
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    return @{
        @"phase": @[@"Idle", @"Scheduled", @"Gathering", @"Ready", @"Mixing", @"Draining"][phase],
        @"progress": @(phase == SGAutoMixMixing ? SGAutoMixEngineProgress() : -1),
        @"technique": _key ? @[@"Fixed", @"Smooth", @"Bass", @"EQ", @"HighPass", @"LowPass", @"Wash", @"Build", @"Echo"][_plan.blend.technique] : @"none",
        @"exit": @(_key ? _plan.pair.exit : 0), @"entry": @(_key ? _plan.pair.entry : 0),
        @"length": @(_key ? _plan.seconds : 0), @"source": @(_key ? _plan.blend.sourceSeconds : 0),
        @"aware": @(SGFlag(SGKeyAutoMixSongAware, YES)),
        @"grid": @(SGAutoMixHasGrid(SGURIString(state.track.URI))),
        @"nextGrid": @(SGAutoMixHasGrid(SGURIString(SGTransitionNext(state).URI))),
        @"position": @(state.position), @"duration": @(state.duration), @"nextDuration": @(SGAutoMixNextDuration(state)),
        @"rate": @(outputRate()), @"speed": @(SGPlayerSpeed()), @"player": @(SGPublishedPlayer() != nil),
        @"repeat": @(state.options.repeatingTrack), @"paused": @(state.isPaused), @"loading": @(state.isLoading),
        @"noSkip": @(SGPlayerRestricted(state, @"disallowSkippingNext")), @"noSeek": @(SGPlayerRestricted(state, @"disallowSeeking")),
    };
}

NSDictionary *SGAutoMixDriverDiagnostics(void) { return [driver diagnostics]; }
#endif

- (void)reset {
    _key = _source = _destination = _sourceUID = _destinationUID = nil;
    atomic_store(&restartSerial, 0);
    _preview = _awaitingLanding = _skipped = _seeking = _announced = NO;
    _facts = nil;
    SGAutoMixSetLocalActivity(nil, NULL);
    SGAutoMixSetLocalPlan(nil, NULL);
    SGTransitionTrackLocalCommands(NULL);
    SGSingEndMix();
    SGAutoMixEngineCancel(true);
    SGPlayerSetMixStage(NULL);
}

- (void)capturePair:(NSString *)key state:(SPTPlayerState *)state {
    SPTPlayerTrack *next = SGTransitionNext(state);
    _key = key;
    _source = SGURIString(state.track.URI);
    _sourceUID = SGTrackUID(state.track);
    _destination = SGURIString(next.URI);
    _destinationUID = SGTrackUID(next);
}

- (BOOL)matchesPair:(SPTPlayerState *)state key:(NSString *)key {
    return [_key isEqual:key] && SGTransitionMatches(state.track, _source, _sourceUID) &&
        SGTransitionMatches(SGTransitionNext(state), _destination, _destinationUID);
}

- (void)issue:(dispatch_block_t)command {
    issuing = YES;
    if (_destination && !_awaitingLanding) SGSingPerformMixCommand(_destination, command);
    else command();
    _intent = SGTransitionLatestCommand();
    issuing = NO;
}

- (void)present:(SPTPlayerState *)state {
    if (SGAutoMixEngineProgress() < 0) return;
    SGAutoMixSetLocalActivity(_facts, SGAutoMixEngineProgress);
    if (_announced) return;
    _announced = YES;
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive)
        [SGGlassNotice showIn:SGTopController().view.window title:SGL(@"settings.automix.title", @"AutoMix")
            detail:state.track.trackTitle symbol:@"arrow.triangle.merge"];
}

- (void)updateFromReport:(BOOL)report {
    if (issuing && _awaitingLanding) return;
    SPTPlayerState *state = SGPlayerState();
    id<SPTPlayer> player = SGPublishedPlayer();
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (_key && _intent != SGTransitionLatestCommand()) {
        [self reset];
        return;
    }
    if (phase == SGAutoMixIdle && _destination && !_awaitingLanding) {
        if (_skipped && [self matchesPair:state key:SGAutoMixPairKey(state)]) {
            // The decoder stayed on the source. Do not re-arm from a stale clock after draining.
            atomic_store(&restartSerial, 0);
            SGPlayerSetMixStage(NULL);
            SGAutoMixSetLocalPlan(nil, NULL);
            SGSingEndMix();
            return;
        }
        [self reset];
    }
    if (phase == SGAutoMixDraining) return;
    BOOL arriving = !_awaitingLanding && phase != SGAutoMixScheduled &&
        SGTransitionMatches(state.track, _destination, _destinationUID);
#if SG_DRIVER
    static SGAutoMixPhase lastPhase;
    if (phase != lastPhase) {
        lastPhase = phase;
        NSDictionary *d = [self diagnostics];
        SGLog(@"automix probe: phase %@ %@ exit %.2f entry %.2f length %.2f source %.2f eligible %d position %.2f",
              d[@"phase"], d[@"technique"], _plan.pair.exit, _plan.pair.entry, _plan.seconds,
              _plan.blend.sourceSeconds, eligible(state, arriving), state.position);
    }
#endif
    if (!eligible(state, arriving)) {
        SGAutoMixAskStructure(nil, nil);
        if ((phase == SGAutoMixGathering || phase == SGAutoMixReady) && SGPlayerPlaybackIsLocal()) {
            SGAutoMixEngineCancel(false);
        } else if (_key) [self reset];
        else SGAutoMixSetLocalPlan(nil, NULL);
        return;
    }
    if (state.isPaused || !state.isPlaying || state.isLoading) {
        SGAutoMixSetLocalActivity(nil, NULL);
        return;
    }
    if (phase == SGAutoMixMixing) {
        if (report && SGSingSourceAsOf(state) > 0) atomic_store(&restartSerial, 0);
        if (!arriving) [self reset];
        else [self present:state];
        return;
    }
    if (arriving) {
        _skipped = YES;
        if (!_seeking && _plan.pair.entry > 0) {
            _seeking = YES;
            SGTransitionObserveActivityClock(state);
            [self issue:^{ [player seekTo:self->_plan.pair.entry]; }];
        } else if (!_seeking || SGTransitionCommandConfirmed(_intent, state, SGSingSourceAsOf(state), state.duration)) {
            // A skip to zero can announce its start after Begin, before the incoming clock advances.
            if (_seeking || SGSingSourceAsOf(state) > 0) atomic_store(&restartSerial, 0);
            SGAutoMixEngineBegin(_rate, _plan.blend.technique || SGSingHeldLead() > 0);
            if (SGAutoMixEnginePhase() == SGAutoMixMixing) [self present:state];
        }
        return;
    }
    NSString *key = SGAutoMixPairKey(state);
    if (_key && ![self matchesPair:state key:key]) {
        if (phase == SGAutoMixScheduled && SGAutoMixEngineUnschedule()) phase = SGAutoMixIdle;
        if (phase != SGAutoMixIdle) {
            SGAutoMixEngineCancel(!SGTransitionMatches(state.track, _source, _sourceUID));
            if (SGAutoMixEnginePhase() == SGAutoMixIdle) [self reset];
            return;
        }
        [self reset];
    }
    if (phase == SGAutoMixReady) {
        if (!_skipped) {
            SPTPlayerState *live = player.state;
            if (![self matchesPair:live key:SGAutoMixPairKey(live)]) {
                SGAutoMixEngineCancel(!SGTransitionMatches(live.track, _source, _sourceUID));
                return;
            }
            _skipped = YES;
            if (![player respondsToSelector:@selector(skipToNextTrackWithOptions:track:)]) {
                SGAutoMixEngineCancel(false);
                return;
            }
            // Read-ahead can reach EOF before Spotify receives the command. A relative skip would pass the destination.
            SPTPlayerTrack *next = SGTransitionNext(live);
            __block id<SGPlaybackCommand> task;
            [self issue:^{ task = [player skipToNextTrackWithOptions:nil track:next]; }];
            if ([task respondsToSelector:@selector(addErrorCallback:on:)]) {
                uint64_t serial = _intent;
                [task addErrorCallback:^(NSError *error) {
                    if (self->_intent == serial && serial == SGTransitionLatestCommand() && SGAutoMixEnginePhase() == SGAutoMixReady) {
                        atomic_store(&restartSerial, 0);
                        SGAutoMixEngineCancel(false);
                    }
                } on:dispatch_get_main_queue()];
            }
        }
        return;
    }
    if (phase == SGAutoMixGathering) return;
    double stamp = state.timestamp.timeIntervalSinceReferenceDate;
    double sourcePosition = SGSingSourceAsOf(state);
    if (_awaitingLanding) {
        // A paused seek has no running command clock. Its resumed report does.
        double elapsed = stamp - _previewIssuedAt;
        if (!report || !state.timestamp || elapsed <= 0 ||
            !SGTransitionSeekMatches(_previewTarget, sourcePosition, elapsed * state.playbackSpeed)) return;
        _awaitingLanding = NO;
    }
    if (_preview && sourcePosition > _previewTarget) atomic_store(&restartSerial, 0);
    if (key) SGAutoMixAskStructure(SGURIString(state.track.URI), SGURIString(SGTransitionNext(state).URI));
    if (!_key) _recent = SGAutoMixEngineRecent();
    double position = state.position + SGSingHeldLead();
    SGAutoMixPlan plan = _plan;
    BOOL planned = key && (_preview || SGAutoMixPlaybackPlan(state, position, _recent, &plan));
    double rate = outputRate();
    if (phase == SGAutoMixScheduled) {
        BOOL fresh = report && (stamp > _scheduledAt || (stamp == _scheduledAt && sourcePosition != _scheduledPosition));
        BOOL sameClock = fabs((stamp - _scheduledAt) - (sourcePosition - _scheduledPosition)) <= .020;
        if ((!fresh || (plan.blend.technique && sameClock)) && planned && _rate == rate &&
            plan.pair.exit == _plan.pair.exit && plan.pair.entry == _plan.pair.entry && plan.seconds == _plan.seconds &&
            plan.blend.technique == _plan.blend.technique && plan.blend.handoff == _plan.blend.handoff) return;
        if (!SGAutoMixEngineUnschedule()) return;
    }
    double until = planned ? plan.pair.exit - position : 0;
    if (!isfinite(until) || !rate || until * rate < 1) {
        if (_key) [self reset];
        else SGAutoMixSetLocalPlan(nil, NULL);
        return;
    }
    _plan = plan;
    SGAutoMixSetLocalPlan(state, &_plan);
    [self capturePair:key state:state];
    _rate = rate;
    _scheduledAt = stamp;
    _scheduledPosition = sourcePosition;
    _facts = SGAutoMixCurrentTransition();
    if (phase != SGAutoMixScheduled && !_preview) {
        SGTransitionTrackLocalCommands(commandIssued);
        _intent = SGTransitionLatestCommand();
    }
    // Count upstream pulls: Sing can start reading ahead without another player report.
    uint64_t toExit = llround(until * rate);
    UInt32 overlap = (UInt32)llround(fmin(until, _plan.seconds) * rate);
    UInt32 reserve = 0;
    if (plan.blend.technique) {
        overlap = llround(plan.blend.sourceSeconds * rate);
        // At 2x, each frame of runway needs one frame to gather and another to play.
        reserve = MIN((toExit - overlap) / 2, llround(fmin(1, plan.blend.beatSeconds) * rate));
    }
    SGAutoMixEngineGather(overlap + reserve, toExit - overlap - 2 * reserve, &plan, rate);
    SGPlayerSetMixStage(mixStage);
}

- (BOOL)preview:(NSString *)key pair:(SGAutoMixPair)pair {
    SPTPlayerState *state = SGPlayerState();
    double rate = outputRate();
    SGAutoMixPlan draft;
    if (!eligible(state, NO) || !rate || ![key isEqual:SGAutoMixPairKey(state)] ||
        !SGAutoMixPlanCurrent(state, &pair, &draft) ||
        (SGAutoMixEnginePhase() != SGAutoMixIdle && !SGAutoMixEngineUnschedule())) return NO;
    [self reset];
    _plan = draft;
    _preview = YES;
    [self capturePair:key state:state];
    SGTransitionTrackLocalCommands(commandIssued);
    id<SPTPlayer> player = SGPublishedPlayer();
    _awaitingLanding = YES;
    _previewTarget = fmax(0, pair.exit - 2 * _plan.seconds);
    _previewIssuedAt = SG_WALL_CLOCK();
    uint64_t before = SGTransitionLatestCommand();
    [self issue:^{ [player seekTo:self->_previewTarget]; }];
    if (_intent == before) {
        [self reset];
        return NO;
    }
    if (state.isPaused) [player resume:nil];
    return YES;
}

- (void)playerStateDidReport:(SPTPlayerState *)state { [self updateFromReport:YES]; }
- (void)playerStateDidChange:(SPTPlayerState *)state {}
@end

BOOL SGAutoMixPlayTransition(NSString *key, SGAutoMixPair pair) {
    return [driver preview:key pair:pair];
}

static void outputChanged(AudioUnit unit) {
    uint64_t serial = atomic_exchange(&restartSerial, 0);
    if (unit && serial && serial == SGTransitionLatestCommand() && SGPlayerMusicOutputRestarting()) return;
    SGAutoMixEngineCancel(true);
    dispatch_async(dispatch_get_main_queue(), ^{
        [driver reset];
        [driver updateFromReport:NO];
    });
}

void SGAutoMixStartDriver(void) {
    if (!SGPlayerWatchMusicOutput(outputChanged)) return;
    dispatch_source_t updates = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(updates, ^{ [driver updateFromReport:NO]; });
    dispatch_resume(updates);
    phaseSignal = (__bridge_retained void *)updates;
    driver = [SGAutoMixDriver new];
    SGAddPlayerStateObserver(driver);
    for (NSString *name in @[SGTransitionSettingsDidChangeNotification, SGPlayerPlaybackLocationDidChangeNotification,
                              SGAutoMixPlayerOptionsDidChangeNotification, SGKaraokeLinesKeptNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            [driver updateFromReport:NO];
        }];
    [driver updateFromReport:NO];
}
