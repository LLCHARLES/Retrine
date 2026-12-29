#import "SGPlaybackTransitions.h"
#import "PlayerState.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <MediaPlayer/MediaPlayer.h>
#import <time.h>

typedef NS_ENUM(uint8_t, Transport) { Play, Pause, Toggle, Next, Previous, Seek, CommandCount };
static NSString *const names[] = {@"play", @"pause", @"toggle", @"next", @"previous", @"seek"};
static NSString *const methods[] = {
    @"resume:", @"pause:", nil, @"skipToNextTrackWithOptions:track:loggingParams:",
    @"skipToPreviousTrackWithOptions:track:loggingParams:", @"seekTo:relative:options:creatorTimestampPositionMs:"
};
static NSString *const reasons[] = {
    @"already_paused", @"not_paused", @"no_prev_track", @"no_next_track", @"mft_disallow", @"mft_plus_disallow",
    @"ad_disallow", @"mftplus_pick_and_shuffle_capped", @"disallowed_by_user_setting", @"jam_is_active"
};
static NSString *const reasonGetters[] = {
    @"disallowResumingReasons", @"disallowPausingReasons", nil, @"disallowSkippingToNextTrackReasons",
    @"disallowSkippingToPreviousTrackReasons", @"disallowSeekingReasons"
};
enum { ReasonCount = sizeof(reasons) / sizeof(*reasons), Capacity = 32 };
_Static_assert(ReasonCount <= 16, "reason bit set");

typedef struct {
    uint64_t policyUpdates, added[CommandCount], removed[CommandCount];
} Counts;

typedef struct {
    uint64_t timeNS, sequence;
    Counts counts;
    Transport command, method;
    BOOL enabled, returned, failed, hasRestrictions;
    NSInteger status, error;
    UIApplicationState state;
    uint16_t known[CommandCount];
    NSUInteger other[CommandCount];
} Record;

static NSObject *monitor;
static Record history[Capacity];
static uint64_t sequence;
static Counts totals;
static uint64_t lastAddedNS[CommandCount];
static __weak id targets[CommandCount];
static __weak MPRemoteCommand *registered[CommandCount];
// Spotify installs its blocks synchronously during policy updates. Other sessions and
// unrelated handlers on the same shared commands must not be counted as Spotify's.
static _Thread_local BOOL updatingPolicy;
static _Thread_local uint64_t handling;

static MPRemoteCommand *commandFor(Transport kind) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    switch (kind) {
        case Play: return center.playCommand;
        case Pause: return center.pauseCommand;
        case Toggle: return center.togglePlayPauseCommand;
        case Next: return center.nextTrackCommand;
        case Previous: return center.previousTrackCommand;
        case Seek: return center.changePlaybackPositionCommand;
        case CommandCount: return nil;
    }
}

static void captureReasons(Record *row) {
    SPTPlayerRestrictions *limits = SGPlayerState().restrictions;
    if (!limits) return;
    row->hasRestrictions = YES;
    for (Transport i = Play; i < CommandCount; i++) {
        if (!reasonGetters[i]) continue;
        NSSet *set = ((id (*)(id, SEL))objc_msgSend)(limits, NSSelectorFromString(reasonGetters[i]));
        for (id value in set) {
            unsigned j = 0;
            while (j < ReasonCount && ![reasons[j] isEqual:value]) j++;
            if (j == ReasonCount) row->other[i]++;
            else row->known[i] |= 1u << j;
        }
    }
}

typedef MPRemoteCommandHandlerStatus (^Handler)(MPRemoteCommandEvent *);
static MPRemoteCommandHandlerStatus invoke(Transport kind, Handler handler, MPRemoteCommandEvent *event) {
    Record row = {.timeNS = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), .command = kind, .method = CommandCount,
                  .enabled = event.command.enabled,
                  .state = NSThread.isMainThread ? UIApplication.sharedApplication.applicationState : (UIApplicationState)-1};
    captureReasons(&row);
    @synchronized (monitor) {
        row.sequence = ++sequence;
        row.counts = totals;
        history[sequence % Capacity] = row;
    }
    uint64_t outer = handling;
    handling = row.sequence;
    @try {
        MPRemoteCommandHandlerStatus status = handler(event);
        @synchronized (monitor) {
            Record *entry = &history[row.sequence % Capacity];
            if (entry->sequence == row.sequence) {
                entry->returned = YES;
                entry->status = status;
            }
        }
        return status;
    } @finally { handling = outer; }
}

@protocol SGTransportTask <NSObject>
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue;
@end

static id reached(Transport method, id<SGTransportTask> task) {
    uint64_t ticket = handling;
    if (!ticket) return task;
    @synchronized (monitor) {
        Record *entry = &history[ticket % Capacity];
        if (entry->sequence != ticket || entry->method != CommandCount) return task;
        entry->method = method;
    }
    if ([task respondsToSelector:@selector(addErrorCallback:on:)]) {
        [task addErrorCallback:^(NSError *error) {
            @synchronized (monitor) {
                Record *entry = &history[ticket % Capacity];
                if (entry->sequence != ticket) return;
                entry->failed = YES;
                entry->error = error.code;
            }
        } on:dispatch_get_main_queue()];
    }
    return task;
}

static void hookPlayer(Class cls, Transport kind) {
    SEL sel = NSSelectorFromString(methods[kind]);
    Method m = class_getInstanceMethod(cls, sel);
    IMP original = method_getImplementation(m), replacement;
    if (kind == Next || kind == Previous) {
        replacement = imp_implementationWithBlock(^id(id player, id options, id track, id logging) {
            return reached(kind, ((id (*)(id,SEL,id,id,id))original)(player,sel,options,track,logging));
        });
    } else if (kind == Seek) {
        replacement = imp_implementationWithBlock(^id(id player, double seconds, long long relative, id options, double creator) {
            return reached(kind, ((id (*)(id,SEL,double,long long,id,double))original)(player,sel,seconds,relative,options,creator));
        });
    } else {
        replacement = imp_implementationWithBlock(^id(id player, id options) {
            return reached(kind, ((id (*)(id,SEL,id))original)(player,sel,options));
        });
    }
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
}

__attribute__((constructor)) static void installTransport(void) {
    Class player = objc_lookUpClass("SPTEsperantoPlayer");
    Class limits = objc_lookUpClass("SPTPlayerRestrictions");
    Class controller = objc_lookUpClass("_TtC25LockScreen_LockScreenImpl52LockScreenRemoteControlEventControllerImplementation");
    SEL update = sel_registerName("updateRemoteControlCenterWithPolicy:");
    SEL add = @selector(addTargetWithHandler:), remove = @selector(removeTarget:);
    Method policy = class_getInstanceMethod(controller, update);
    Method registration = class_getInstanceMethod(MPRemoteCommand.class, add);
    Method removal = class_getInstanceMethod(MPRemoteCommand.class, remove);
    if (!SGWGMethodMatches(policy, "v", @[@"@"]) || !SGWGMethodMatches(registration, "@", @[@"@?"]) ||
        !SGWGMethodMatches(removal, "v", @[@"@"]) ||
        !SGWGMethodMatches(class_getInstanceMethod(objc_lookUpClass("SPTask"), @selector(addErrorCallback:on:)), "@", @[@"@?", @"@"]) ||
        !SGWGMethodMatches(class_getInstanceMethod(objc_lookUpClass("SPTPlayerState"), @selector(restrictions)), "@", @[])) return;
    for (Transport i = Play; i < CommandCount; i++) {
        if (!methods[i]) continue;
        NSArray *args = i == Seek ? @[@"d",@"q",@"@",@"d"] : i == Next || i == Previous ? @[@"@",@"@",@"@"] : @[@"@"];
        if (!SGWGMethodMatches(class_getInstanceMethod(player, NSSelectorFromString(methods[i])), "@", args) ||
            !SGWGMethodMatches(class_getInstanceMethod(limits, NSSelectorFromString(reasonGetters[i])), "@", @[])) return;
    }
    monitor = [NSObject new];
    for (Transport i = Play; i < CommandCount; i++) if (methods[i]) hookPlayer(player, i);
    void (*apply)(id, SEL, id) = (void *)method_getImplementation(policy);
    class_replaceMethod(controller, update, imp_implementationWithBlock(^(id receiver, id value) {
        @synchronized (monitor) { totals.policyUpdates++; }
        BOOL outer = updatingPolicy;
        updatingPolicy = YES;
        @try { apply(receiver, update, value); }
        @finally { updatingPolicy = outer; }
    }), method_getTypeEncoding(policy));
    id (*install)(id, SEL, Handler) = (void *)method_getImplementation(registration);
    class_replaceMethod(MPRemoteCommand.class, add, imp_implementationWithBlock(^id(MPRemoteCommand *command, Handler block) {
        if (updatingPolicy && block) {
            for (Transport i = Play; i < CommandCount; i++) {
                if (command != commandFor(i)) continue;
                id target = install(command, add, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
                    return invoke(i, block, event);
                });
                if (!target) return nil;
                @synchronized (monitor) {
                    totals.added[i]++;
                    lastAddedNS[i] = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
                    registered[i] = command;
                    targets[i] = target;
                }
                return target;
            }
        }
        return install(command, add, block);
    }), method_getTypeEncoding(registration));
    void (*uninstall)(id, SEL, id) = (void *)method_getImplementation(removal);
    class_replaceMethod(MPRemoteCommand.class, remove, imp_implementationWithBlock(^(MPRemoteCommand *command, id target) {
        // Removing all targets can release the last owner of the weak token.
        @synchronized (monitor) {
            for (Transport i = Play; i < CommandCount; i++) {
                if (registered[i] != command || !targets[i] || (target && targets[i] != target)) continue;
                totals.removed[i]++;
                targets[i] = nil;
            }
        }
        uninstall(command, remove, target);
    }), method_getTypeEncoding(removal));
}

static NSString *relativeTime(uint64_t timeNS, uint64_t originNS) {
    return [NSString stringWithFormat:@"%+lldms", ((int64_t)timeNS - (int64_t)originNS) / (int64_t)NSEC_PER_MSEC];
}

NSString *SGTransportDiagnostics(void) {
    NSCAssert(NSThread.isMainThread, @"Transport diagnostics require the main thread");
    if (!monitor) return @"(unavailable)\n";
    NSMutableString *text = [NSMutableString string];
    Record snapshot[Capacity];
    Counts current;
    uint64_t last[CommandCount];
    BOOL installed[CommandCount];
    MPRemoteCommand *commands[CommandCount];
    for (Transport i = Play; i < CommandCount; i++) commands[i] = commandFor(i);
    NSUInteger count;
    @synchronized (monitor) {
        current = totals;
        for (Transport i = Play; i < CommandCount; i++) {
            installed[i] = commands[i] == registered[i] && targets[i] != nil;
            last[i] = lastAddedNS[i];
        }
        count = MIN(sequence, Capacity);
        for (NSUInteger i = 0; i < count; i++) snapshot[i] = history[(sequence - count + 1 + i) % Capacity];
    }
    uint64_t origin = SGPlaybackTransitionOriginNS();
    [text appendFormat:@"policyUpdates=%llu; ms from %@\n", current.policyUpdates,
        origin ? @"first playback transition" : count ? @"first handler" : @"export"];
    if (!origin) origin = count ? snapshot[0].timeNS : clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
    for (Transport i = Play; i < CommandCount; i++) {
        [text appendFormat:@"%@ registered=%d enabled=%d added=%llu removed=%llu lastAdded=%@\n",
            names[i], installed[i], commands[i].enabled, current.added[i], current.removed[i],
            current.added[i] ? relativeTime(last[i], origin) : @"-"];
    }
    if (!count) return [text stringByAppendingString:@"(no handler calls)\n"];
    for (NSUInteger j = 0; j < count; j++) {
        Record row = snapshot[j];
        NSString *state = row.state == UIApplicationStateActive ? @"active" : row.state == UIApplicationStateInactive ?
            @"inactive" : row.state == UIApplicationStateBackground ? @"background" : @"off-main";
        [text appendFormat:@"%@ %@ app=%@ enabled=%d handler=%@ player=%@",
            relativeTime(row.timeNS, origin), names[row.command], state,
            row.enabled, row.returned ? @(row.status) : @"pending", row.method == CommandCount ? @"-" : methods[row.method]];
        if (row.failed) [text appendFormat:@" error=%ld", (long)row.error];
        [text appendFormat:@" policyUpdates=%llu added/removed:", row.counts.policyUpdates];
        for (Transport i = Play; i < CommandCount; i++)
            [text appendFormat:@" %@=%llu/%llu", names[i], row.counts.added[i], row.counts.removed[i]];
        [text appendString:@" restrictions:"];
        if (!row.hasRestrictions) [text appendString:@" restrictions=unknown"];
        else for (Transport i = Play; i < CommandCount; i++) {
            if (!reasonGetters[i]) continue;
            NSMutableArray *items = [NSMutableArray array];
            for (unsigned k = 0; k < ReasonCount; k++) if (row.known[i] & (1u << k)) [items addObject:reasons[k]];
            if (row.other[i]) [items addObject:[NSString stringWithFormat:@"other:%lu", (unsigned long)row.other[i]]];
            [text appendFormat:@" %@=%@", i == Play ? @"resume" : names[i], items.count ? [items componentsJoinedByString:@","] : @"-"];
        }
        [text appendString:@"\n"];
    }
    return text;
}
