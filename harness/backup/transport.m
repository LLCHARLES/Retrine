#import "../harness-fail.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <MediaPlayer/MediaPlayer.h>

@class Command;
@interface Event : NSObject
@property Command *command;
@end
@implementation Event
@end

typedef MPRemoteCommandHandlerStatus (^FixtureHandler)(Event *);
@interface Command : NSObject
@property (getter=isEnabled) BOOL enabled;
@property (copy) FixtureHandler handler;
@property id target;
@end
@implementation Command
- (id)addTargetWithHandler:(FixtureHandler)handler {
    self.handler = handler;
    return self.target = [NSObject new];
}
- (void)removeTarget:(id)target {
    if (!target || target == self.target) {
        self.handler = nil;
        self.target = nil;
    }
}
@end

@interface Center : NSObject
@property Command *playCommand, *pauseCommand, *togglePlayPauseCommand, *nextTrackCommand, *previousTrackCommand;
@property Command *changePlaybackPositionCommand;
@end
@implementation Center
+ (instancetype)sharedCommandCenter {
    static Center *shared;
    if (!shared) {
        shared = [Center new];
        shared.playCommand = [Command new];
        shared.pauseCommand = [Command new];
        shared.togglePlayPauseCommand = [Command new];
        shared.nextTrackCommand = [Command new];
        shared.previousTrackCommand = [Command new];
        shared.changePlaybackPositionCommand = [Command new];
    }
    return shared;
}
@end

@interface PolicyController : NSObject
@end
@implementation PolicyController
- (void)updateRemoteControlCenterWithPolicy:(id)policy {
    ((void (^)(void))policy)();
}
@end

@interface Limits : NSObject
@end
@implementation Limits
- (id)disallowSkippingToNextTrackReasons { return [NSSet setWithObjects:@"mft_disallow", @"private marker", @"spotify:track:unknown", nil]; }
- (id)disallowSkippingToPreviousTrackReasons { return [NSSet setWithObject:@"no_prev_track"]; }
- (id)disallowSeekingReasons { return [NSSet set]; }
- (id)disallowPausingReasons { return [NSSet setWithObject:@"already_paused"]; }
- (id)disallowResumingReasons { return [NSSet set]; }
@end

@interface Task : NSObject
@property (copy) void (^failure)(NSError *);
@end
@implementation Task
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue {
    self.failure = callback;
    return self;
}
@end

@interface Player : NSObject
@property Task *task;
@property id options, track, logging;
@end
@implementation Player
- (id)resume:(id)options { return self.task; }
- (id)pause:(id)options { return self.task; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)logging {
    self.options = options;
    self.track = track;
    self.logging = logging;
    return self.task;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)logging { return self.task; }
- (id)seekTo:(double)seconds relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    HARNESS_CHECK(seconds == 22.5 && relative == -1 && options == self.options && creator == 125);
    return self.task;
}
@end

static BOOL supported;
static uint64_t now;
static Class lookup(const char *name) {
    if (!strcmp(name, "SPTEsperantoPlayer")) return Player.class;
    if (!strcmp(name, "SPTPlayerRestrictions")) return Limits.class;
    if (!strcmp(name, "SPTPlayerState")) return NSClassFromString(@"DiagnosticState");
    if (!strcmp(name, "SPTask")) return Task.class;
    if (!strcmp(name, "_TtC25LockScreen_LockScreenImpl52LockScreenRemoteControlEventControllerImplementation"))
        return supported ? PolicyController.class : Nil;
    return Nil;
}

#define clock_gettime_nsec_np(clock) now
#define objc_lookUpClass lookup
#define MPRemoteCommand Command
#define MPRemoteCommandCenter Center
#define MPRemoteCommandEvent Event
#import "Shared/Player/SGTransportDiagnostics.m"

void checkTransport(uint64_t nowNS) {
    now = nowNS;
    HARNESS_CHECK([SGTransportDiagnostics() isEqual:@"(unavailable)\n"]);
    supported = YES;
    installTransport();
    [SGPlayerState() setValue:[Limits new] forKey:@"restrictions"];
    Center *center = Center.sharedCommandCenter;
    Command *next = center.nextTrackCommand, *radio = [Command new];
    PolicyController *controller = [PolicyController new];
    Player *player = [Player new];
    Task *rejected = [Task new];
    player.task = rejected;
    NSObject *options = [NSObject new], *track = [NSObject new], *logging = [NSObject new];
    Event *event = [Event new];
    event.command = next;
    next.enabled = YES;
    __block id token;
    __weak NSObject *lifetime;
    @autoreleasepool {
        NSObject *capture = [NSObject new];
        lifetime = capture;
        [controller updateRemoteControlCenterWithPolicy:^{
            token = [next addTargetWithHandler:^MPRemoteCommandHandlerStatus(Event *value) {
                HARNESS_CHECK(value == event && capture && NSThread.isMainThread);
                HARNESS_CHECK([player skipToNextTrackWithOptions:options track:track loggingParams:logging] == rejected);
                return MPRemoteCommandHandlerStatusCommandFailed;
            }];
        }];
    }
    @autoreleasepool {
        HARNESS_CHECK(lifetime && token == next.target && next.enabled);
        HARNESS_CHECK(next.handler(event) == MPRemoteCommandHandlerStatusCommandFailed);
    }
    HARNESS_CHECK(player.options == options && player.track == track && player.logging == logging);
    HARNESS_CHECK(rejected.failure);
    rejected.failure([NSError errorWithDomain:@"private marker" code:101 userInfo:nil]);
    [next removeTarget:[NSObject new]];
    NSString *trace = SGTransportDiagnostics();
    HARNESS_CHECK([trace containsString:@"next registered=1 enabled=1 added=1 removed=0 lastAdded=+37ms"]);
    HARNESS_CHECK([trace containsString:@"+37ms next app="]);
    HARNESS_CHECK([trace containsString:@"enabled=1 handler=200 player=skipToNextTrackWithOptions:track:loggingParams: error=101"]);
    HARNESS_CHECK([trace containsString:@"resume=- pause=already_paused next=mft_disallow,other:2 previous=no_prev_track seek=-"]);
    HARNESS_CHECK(![trace containsString:@"private marker"] && ![trace containsString:@"spotify:track:"]);
    [next removeTarget:token];
    next.enabled = NO;
    HARNESS_CHECK(!next.handler && !lifetime && [SGTransportDiagnostics() containsString:@"next registered=0 enabled=0"]);
    FixtureHandler unrelated = ^MPRemoteCommandHandlerStatus(Event *value) { return MPRemoteCommandHandlerStatusSuccess; };
    [controller updateRemoteControlCenterWithPolicy:^{ [radio addTargetWithHandler:unrelated]; }];
    [center.playCommand addTargetWithHandler:unrelated];
    HARNESS_CHECK(radio.handler == unrelated && center.playCommand.handler == unrelated);
    now += 8 * NSEC_PER_MSEC;
    [controller updateRemoteControlCenterWithPolicy:^{ [next addTargetWithHandler:unrelated]; }];
    [next removeTarget:token];
    HARNESS_CHECK(next.handler(event) == MPRemoteCommandHandlerStatusSuccess);
    [next removeTarget:nil];
    [next removeTarget:nil];
    trace = SGTransportDiagnostics();
    HARNESS_CHECK([trace containsString:@"policyUpdates=3; ms from first playback transition"]);
    HARNESS_CHECK([trace containsString:@"next registered=0 enabled=0 added=2 removed=2 lastAdded=+45ms"]);
    HARNESS_CHECK([trace containsString:@"policyUpdates=1 added/removed: play=0/0 pause=0/0 toggle=0/0 next=1/0"]);
    HARNESS_CHECK([trace containsString:@"policyUpdates=3 added/removed: play=0/0 pause=0/0 toggle=0/0 next=2/1"]);
    Command *toggle = center.togglePlayPauseCommand;
    event.command = toggle;
    [controller updateRemoteControlCenterWithPolicy:^{ [toggle addTargetWithHandler:unrelated]; }];
    HARNESS_CHECK(toggle.handler(event) == MPRemoteCommandHandlerStatusSuccess);
    HARNESS_CHECK([SGTransportDiagnostics() containsString:@"enabled=0 handler=0 player=-"]);
    [toggle removeTarget:nil];
    player.task = [Task new];
    Command *seek = center.changePlaybackPositionCommand;
    event.command = seek;
    [controller updateRemoteControlCenterWithPolicy:^{
        [seek addTargetWithHandler:^MPRemoteCommandHandlerStatus(Event *value) {
            HARNESS_CHECK([player seekTo:22.5 relative:-1 options:options creatorTimestampPositionMs:125] == player.task);
            return MPRemoteCommandHandlerStatusSuccess;
        }];
    }];
    for (int i = 0; i < 32; i++) HARNESS_CHECK(seek.handler(event) == MPRemoteCommandHandlerStatusSuccess);
    rejected.failure([NSError errorWithDomain:@"late" code:999 userInfo:nil]);
    [seek removeTarget:nil];
    trace = SGTransportDiagnostics();
    HARNESS_CHECK([trace containsString:@"seek registered=0 enabled=0"]);
    HARNESS_CHECK([trace componentsSeparatedByString:@"handler=0 player=seekTo:"].count == 33);
    HARNESS_CHECK(![trace containsString:@"handler=200"] && ![trace containsString:@"error="]);
}
