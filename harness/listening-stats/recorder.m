// The production Logos recorder with fake player reports and an injected continuous clock.
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/ListeningStats/OtherDevices.h"
#import "../harness-fail.h"
#import "Core/SGPrefs.h"
#import <mach/mach_time.h>
#import <objc/runtime.h>
#include <errno.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAILED recorder line %d: %s\n", __LINE__, #c); exit(1); } } while (0)

static id<SGPlayerStateObserver> observer;
static BOOL remote;
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"SGPlayerPlaybackLocationDidChangeNotification";
NSNotificationName const SGAccountDidChange = @"Harness.account";
@implementation SGAccountScope
+ (instancetype)current {
    static SGAccountScope *account;
    if (!account) account = [SGAccountScope new];
    return account;
}
- (NSString *)key { return @"test"; }
@end
static SGSpotifyMetadataReply reply;
void SGSpotifyRecentPlays(SGSpotifyMetadataReply done) { CHECK(!reply); reply = [done copy]; }
void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected track metadata request for empty recents");
}
static uint64_t ticks;
uint64_t mach_continuous_time(void) { return ticks; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> value) { observer = value; }
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSString.class] ? uri : [uri absoluteString]; }

@interface RecorderTrack : NSObject
@property(nonatomic, copy) NSString *URI, *trackTitle, *artistName;
@property(nonatomic, copy) NSDictionary *metadata;
@end
@implementation RecorderTrack @end
@interface RecorderState : NSObject
@property(nonatomic, strong) RecorderTrack *track;
@property(nonatomic, copy) NSString *playbackId;
@property(nonatomic) BOOL isPlaying, isPaused, isLoading, isBuffering;
@property(nonatomic) double duration, playbackSpeed;
@end
@implementation RecorderState @end

static SPTPlayerState *state(NSString *uri, NSString *title, NSString *artist) {
    RecorderTrack *track = [RecorderTrack new];
    track.URI = uri; track.trackTitle = title; track.artistName = artist;
    track.metadata = artist ? @{@"artist_name": artist, @"album_title": @"Late album"} : @{};
    RecorderState *state = [RecorderState new];
    state.track = track; state.isPlaying = YES; state.duration = 200;
    return (SPTPlayerState *)state;
}
static SPTPlayerState *stateWithID(NSString *uri, NSString *playbackID) {
    RecorderState *result = (RecorderState *)state(uri, uri, @"Artist");
    result.playbackId = playbackID;
    return (SPTPlayerState *)result;
}
static void setElapsed(uint64_t seconds) {
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    ticks = seconds * NSEC_PER_SEC * timebase.denom / timebase.numer;
}

static void recording(BOOL enabled) {
    SGSetEnabled(SGKeyListeningStats, enabled);
    // Deliver the defaults contract deterministically, including on a worker.
    // An automatic duplicate notification must not reset an enabled interval.
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
}

static NSError *writeError(SGPlayLog *log) {
    __block BOOL done = NO;
    __block NSError *failure;
    [log finishPendingWritesWithCompletion:^(NSError *error) {
        failure = error; done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!done && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(done);
    return failure;
}

static NSArray<SGPlay *> *recordedIn(SGPlayLog *log) {
    CHECK(!writeError(log));
    return log.plays;
}

static NSArray<SGPlay *> *recordedPlays(void) { return recordedIn(SGListeningLog()); }

static void drainMain(void) {
    __block BOOL applied = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ applied = YES; });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!applied && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(applied);
}

static SGPlayLog *loadedLog(SGPlayLog *log) {
    __block BOOL loaded = NO;
    [log loadWithCompletion:^{ loaded = YES; }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!loaded && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(loaded && !log.loadError);
    return log;
}

static NSURL *recorderRoot(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Retrine" isDirectory:YES];
}

static SGPlayLog *reopen(void) {
    return loadedLog([[SGPlayLog alloc] initWithPath:[recorderRoot() URLByAppendingPathComponent:@"Listening.tsv"].path]);
}

static void denyChosenErase(SGPlayLog *log, NSString *chosen) {
    Method method = class_getInstanceMethod(NSFileManager.class, @selector(removeItemAtPath:error:));
    IMP original = method_getImplementation(method);
    IMP deny = imp_implementationWithBlock(^BOOL(NSFileManager *files, NSString *path, NSError **error) {
        if ([path isEqual:chosen]) {
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EACCES userInfo:nil];
            return NO;
        }
        BOOL (*remove)(id, SEL, NSString *, NSError **) = (void *)original;
        return remove(files, @selector(removeItemAtPath:error:), path, error);
    });
    method_setImplementation(method, deny);
    @try {
        [log erase];
        CHECK(writeError(log).code == EACCES && ![log drainForTermination]);
        CHECK(log.loadError.code == EACCES && log.chosenLog.loadError.code == EACCES);
    } @finally {
        method_setImplementation(method, original);
        imp_removeBlock(deny);
    }
}

static void pausedRecovery(NSData *checkpoint) {
    NSURL *root = [recorderRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSFileManager *files = NSFileManager.defaultManager;
    CHECK([files createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil]);
    NSURL *paused = [root URLByAppendingPathComponent:@"ListeningPaused.plist"];
    NSString *history = [root URLByAppendingPathComponent:@"Listening.tsv"].path;
    NSString *chosen = [root URLByAppendingPathComponent:@"Chosen.tsv"].path;
    SGPlayLog *(^openPair)(BOOL (^)(void)) = ^SGPlayLog *(BOOL (^enabled)(void)) {
        return [[SGPlayLog alloc] initWithPath:history chosenPath:chosen pausedURL:paused recoverIf:enabled];
    };
    BOOL (^enabled)(void) = ^BOOL{ return YES; };
    CHECK([checkpoint writeToURL:paused atomically:YES]);
    SGPlayLog *log = loadedLog(openPair(enabled));
    CHECK(log.plays.count == 1 && log.plays.firstObject.ms == 50000);
    CHECK(log.chosenLog.plays.count == 1 && [log.chosenLog.plays.firstObject.uri isEqual:@"spotify:track:held"]);
    CHECK(![files fileExistsAtPath:paused.path]);

    // Simulate death between the two fsyncs, then between the second fsync and unlink.
    SGPlay *next = [SGPlay new];
    next.title = @"Next"; next.artist = @"Artist"; next.uri = @"spotify:track:next";
    next.end = 1700000000; next.ms = 41000;
    NSUUID *identifier = NSUUID.UUID;
    [log keepPaused:next identifier:identifier chosen:YES];
    CHECK(!writeError(log));
    NSData *pending = [NSData dataWithContentsOfURL:paused];
    NSString *obstruction = [chosen stringByAppendingString:@".journal"];
    CHECK([files createDirectoryAtPath:obstruction withIntermediateDirectories:NO attributes:nil error:nil]);
    [log record:next identifier:identifier chosen:YES];
    CHECK(writeError(log) && log.plays.count == 2 && log.chosenLog.plays.count == 1);
    CHECK([[NSData dataWithContentsOfURL:paused] isEqual:pending]);
    CHECK([files removeItemAtPath:obstruction error:nil]);
    log = loadedLog(openPair(enabled));
    CHECK(log.plays.count == 2 && log.chosenLog.plays.count == 2 && log.chosenLog.plays.lastObject.ms == 41000);
    CHECK([pending writeToURL:paused atomically:YES]);
    log = loadedLog(openPair(enabled));
    CHECK(log.plays.count == 2 && log.chosenLog.plays.count == 2 && ![files fileExistsAtPath:paused.path]);
    puts("recorder: restart fills only missing journal rows, including after a canonical fold");

    denyChosenErase(log, chosen);
    CHECK(![files fileExistsAtPath:history] && [files fileExistsAtPath:chosen]);
    [log erase];
    CHECK(!writeError(log) && [log drainForTermination] && !log.loadError && !log.chosenLog.loadError);
    log = loadedLog(openPair(enabled));
    CHECK(!log.plays.count && !log.chosenLog.plays.count);
    puts("recorder: a chosen-only deletion failure reaches both acknowledgements until paired erase succeeds");

    NSMutableDictionary *mixed = [NSPropertyListSerialization propertyListWithData:checkpoint
        options:NSPropertyListMutableContainers format:nil error:nil];
    mixed[NSUUID.UUID.UUIDString] = @{@"title":@"Missing fields"};
    NSData *mixedBytes = [NSPropertyListSerialization dataWithPropertyList:mixed format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    NSData *arrayBytes = [NSPropertyListSerialization dataWithPropertyList:@[] format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    for (NSData *bytes in @[[@"{broken" dataUsingEncoding:NSUTF8StringEncoding], arrayBytes, mixedBytes]) {
        CHECK([bytes writeToURL:paused atomically:YES]);
        log = loadedLog(openPair(enabled));
        NSUInteger recovered = bytes == mixedBytes ? 1 : 0;
        CHECK(!writeError(log) && ![files fileExistsAtPath:paused.path]);
        CHECK(log.plays.count == recovered && log.chosenLog.plays.count == recovered);
        if (recovered) CHECK([log.plays.firstObject.uri isEqual:@"spotify:track:held"]);
        [log keepPaused:next identifier:NSUUID.UUID chosen:NO];
        CHECK(!writeError(log));
        log = loadedLog(openPair(enabled));
        CHECK(log.plays.count == recovered + 1 && [log.plays.lastObject.uri isEqual:@"spotify:track:next"]);
        CHECK(![files fileExistsAtPath:paused.path]);
        [log erase];
        CHECK(!writeError(log));
    }
    puts("recorder: corrupt checkpoints do not block valid entries or the next launch's pause");

    CHECK([checkpoint writeToURL:paused atomically:YES]);
    log = loadedLog(openPair(^BOOL{ return NO; }));
    CHECK(!log.plays.count && !log.chosenLog.plays.count && ![files fileExistsAtPath:paused.path]);

    dispatch_semaphore_t entered = dispatch_semaphore_create(0), resume = dispatch_semaphore_create(0);
    CHECK([checkpoint writeToURL:paused atomically:YES]);
    log = openPair(^BOOL{
        dispatch_semaphore_signal(entered);
        CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)));
        return YES;
    });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)));
    [log erase];
    [log keepPaused:next identifier:NSUUID.UUID chosen:NO];
    dispatch_semaphore_signal(resume);
    CHECK(!writeError(log) && !loadedLog(log).plays.count && !log.chosenLog.plays.count);
    log = loadedLog(openPair(enabled));
    CHECK(log.plays.count == 1 && [log.plays.firstObject.uri isEqual:next.uri] && !log.chosenLog.plays.count);
    CHECK(![files fileExistsAtPath:paused.path]);
    CHECK([files removeItemAtURL:root error:nil]);
    puts("recorder: disabled recovery and erase discard old checkpoints without deleting a new pause");
}

int main(void) { @autoreleasepool {
    CHECK(observer && [observer respondsToSelector:@selector(playerStateDidReport:)]);
    // The switch persists in this process's defaults and the last run leaves it off.
    recording(YES);
    setElapsed(100);
    [observer playerStateDidChange:state(@"spotify:track:first", nil, nil)];
    setElapsed(120);
    [observer playerStateDidReport:state(@"spotify:track:unrelated", @"Wrong title", @"Wrong artist")];
    [observer playerStateDidReport:state(@"spotify:track:first", @"Late title", @"Late artist")];
    setElapsed(140);
    SPTPlayerState *next = state(@"spotify:track:second", @"Next title", @"Next artist");
    [observer playerStateDidReport:next]; // PlayerState reports before announcing the transition
    [observer playerStateDidChange:next];
    NSArray<SGPlay *> *plays = recordedPlays();
    CHECK(plays.count == 1);
    SGPlay *play = plays.firstObject;
    CHECK(play.ms == 40000 && [play.uri isEqual:@"spotify:track:first"]);
    CHECK([play.title isEqual:@"Late title"] && [play.artist isEqual:@"Late artist"] && [play.album isEqual:@"Late album"]);
    puts("recorder: metadata-only reports enrich exactly one forty-second play; unrelated reports do not overwrite it");

    // MEDIA-01: off -> play forty seconds -> pause -> on -> skip saves nothing.
    recording(NO);
    [observer playerStateDidChange:state(@"spotify:track:disabled", @"Disabled", @"Artist")];
    setElapsed(180);
    RecorderState *paused = (RecorderState *)state(@"spotify:track:disabled", @"Disabled", @"Artist");
    paused.isPaused = YES;
    [observer playerStateDidChange:(SPTPlayerState *)paused];
    recording(YES);
    [observer playerStateDidChange:state(@"spotify:track:enabled", @"Enabled", @"Artist")];
    CHECK(recordedPlays().count == 1);
    puts("recorder: disabled listening is not saved by enabling while paused");

    setElapsed(220);
    [observer playerStateDidChange:state(@"spotify:track:waiting", @"Waiting", @"Artist")];
    plays = recordedPlays();
    CHECK(plays.count == 2 && plays.lastObject.ms == 40000 &&
          [plays.lastObject.uri isEqual:@"spotify:track:enabled"]);
    puts("recorder: a qualifying play after enabling still records");

    // Enabling while already playing must not wait for another player callback.
    SGListeningSetDJChoice(^BOOL(SPTPlayerTrack *track, NSString *uri) {
        return [uri isEqual:@"spotify:track:in-progress"] || [uri isEqual:@"spotify:track:worker"];
    });
    recording(NO);
    [observer playerStateDidChange:state(@"spotify:track:in-progress", @"In progress", @"Artist")];
    setElapsed(260);
    recording(YES);
    setElapsed(280);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"harness.unrelated"];
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
    setElapsed(300);
    [observer playerStateDidChange:state(@"spotify:track:before-off", @"Before off", @"Artist")];
    plays = recordedPlays();
    CHECK(plays.count == 3 && plays.lastObject.ms == 40000 &&
          [plays.lastObject.uri isEqual:@"spotify:track:in-progress"]);
    puts("recorder: enabling mid-play starts at the boundary; unrelated preferences do not split it");

    setElapsed(340);
    recording(NO);
    plays = recordedPlays();
    CHECK(plays.count == 4 && plays.lastObject.ms == 40000 &&
          [plays.lastObject.uri isEqual:@"spotify:track:before-off"]);
    setElapsed(400);
    recording(YES);
    setElapsed(410);
    [observer playerStateDidChange:state(@"spotify:track:worker", @"Worker", @"Artist")];
    CHECK(recordedPlays().count == 4);
    puts("recorder: disabling finishes enabled time; re-enabling resets the threshold");

    // Main is busy for a worker's off/on pair. Neither notification may wait
    // for main, and the captured values/times must retain the disabled gap.
    dispatch_semaphore_t posted = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        setElapsed(420);
        recording(NO);
        setElapsed(460);
        recording(YES);
        dispatch_semaphore_signal(posted);
    });
    CHECK(dispatch_semaphore_wait(posted, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
    drainMain();
    setElapsed(500);
    [observer playerStateDidChange:state(@"spotify:track:last", @"Last", @"Artist")];
    plays = recordedPlays();
    CHECK(plays.count == 5 && plays.lastObject.ms == 40000 &&
          [plays.lastObject.uri isEqual:@"spotify:track:worker"]);
    puts("recorder: worker-thread off/on notifications preserve the gap without blocking on main");
    NSArray<SGPlay *> *choices = recordedIn(SGListeningChosenLog());
    CHECK(choices.count == 2 && choices.firstObject.ms == 40000 && choices.lastObject.ms == 40000);
    CHECK([choices.firstObject.uri isEqual:@"spotify:track:in-progress"] && choices.firstObject.end == plays[2].end);
    CHECK([choices.lastObject.uri isEqual:@"spotify:track:worker"] && choices.lastObject.end == plays.lastObject.end);

    // A worker captures YES while main is busy. Main then switches recording
    // off synchronously, before draining that older YES from the main queue.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
        dispatch_semaphore_signal(posted);
    });
    CHECK(dispatch_semaphore_wait(posted, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
    setElapsed(510);
    recording(NO);
    drainMain();
    setElapsed(550);
    [observer playerStateDidChange:state(@"spotify:track:still-off", @"Still off", @"Artist")];
    CHECK(recordedPlays().count == 5);
    puts("recorder: an older queued YES cannot override a synchronous NO or save disabled listening");

    // The same URI again is told apart by the state's playbackId, which no announced flag follows, so these
    // arrive as reports only. Time moves only through setElapsed, from a recording start with no play.
    setElapsed(600);
    recording(YES);
    NSUInteger base = recordedPlays().count;
    NSString *repeated = @"spotify:track:repeated";
    [observer playerStateDidChange:stateWithID(repeated, @"a0301e2f")];
    setElapsed(640);
    [observer playerStateDidReport:stateWithID(repeated, @"3f073725")]; // first wrap
    setElapsed(690);
    [observer playerStateDidReport:stateWithID(repeated, @"9df725c3")]; // second wrap
    setElapsed(725);
    [observer playerStateDidReport:stateWithID(repeated, @"16c4b020")]; // third wrap
    setElapsed(735); // the fourth lap is stopped after 10 s, too short to count
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-repeat", @"5a5a5a5a")];
    plays = recordedPlays();
    CHECK(plays.count == base + 3);
    CHECK(plays[base].ms == 40000 && plays[base + 1].ms == 50000 && plays[base + 2].ms == 35000);
    for (NSUInteger i = base; i < base + 3; i++) CHECK([plays[i].uri isEqual:repeated]);
    puts("recorder: three repeat-one wraps of one URI record three plays with their own durations");

    // A seek to 0 is a report with the same playbackId: one play of 20 s + 20 s.
    setElapsed(800);
    [observer playerStateDidReport:stateWithID(@"spotify:track:after-repeat", @"5a5a5a5a")];
    [observer playerStateDidChange:stateWithID(@"spotify:track:seeked", @"7b7b7b7b")];
    setElapsed(820);
    [observer playerStateDidReport:stateWithID(@"spotify:track:seeked", @"7b7b7b7b")];
    setElapsed(840);
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-seek", @"8c8c8c8c")];
    plays = recordedPlays();
    CHECK(plays.count == base + 5 && plays.lastObject.ms == 40000 && [plays.lastObject.uri isEqual:@"spotify:track:seeked"]);
    puts("recorder: a seek to 0 keeps the playbackId and the play whole");

    // Without a playbackId the URI alone decides, as before.
    setElapsed(900);
    [observer playerStateDidChange:stateWithID(@"spotify:track:no-id", nil)];
    setElapsed(920);
    [observer playerStateDidReport:stateWithID(@"spotify:track:no-id", nil)];
    setElapsed(940);
    [observer playerStateDidReport:stateWithID(@"spotify:track:no-id", @"")];
    setElapsed(960);
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-no-id", nil)];
    plays = recordedPlays();
    CHECK(plays.count == base + 7 && plays.lastObject.ms == 60000 && [plays.lastObject.uri isEqual:@"spotify:track:no-id"]);
    puts("recorder: a missing or empty playbackId leaves one play per URI");

    // The same track queued twice: the second item's report carries a new playbackId, then the flags may follow.
    setElapsed(1000);
    [observer playerStateDidChange:stateWithID(@"spotify:track:twice", @"d1d1d1d1")];
    setElapsed(1040);
    SPTPlayerState *second = stateWithID(@"spotify:track:twice", @"d2d2d2d2");
    [observer playerStateDidReport:second];
    [observer playerStateDidChange:second];
    setElapsed(1075);
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-twice", @"d3d3d3d3")];
    plays = recordedPlays();
    CHECK(plays.count == base + 10);
    CHECK(plays[base + 8].ms == 40000 && plays[base + 9].ms == 35000);
    CHECK([plays[base + 8].uri isEqual:@"spotify:track:twice"] && [plays[base + 9].uri isEqual:@"spotify:track:twice"]);
    puts("recorder: the same track queued twice in a row records two plays");

    // The playbackId first appears in a report, with no change callback after it: later wraps still split.
    setElapsed(1100);
    [observer playerStateDidChange:stateWithID(@"spotify:track:late-id", nil)];
    base = recordedPlays().count;
    setElapsed(1120);
    [observer playerStateDidReport:stateWithID(@"spotify:track:late-id", @"e1e1e1e1")];
    setElapsed(1140);
    [observer playerStateDidReport:stateWithID(@"spotify:track:late-id", @"e2e2e2e2")]; // wrap
    setElapsed(1175);
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-late-id", @"e3e3e3e3")];
    plays = recordedPlays();
    CHECK(plays.count == base + 2 && plays[base].ms == 40000 && plays[base + 1].ms == 35000);
    puts("recorder: a playbackId first seen in a report is adopted, so the next wrap records a second play");

    // Reports can arrive out of order: B, then an older A, then B again is one wrap, not three.
    setElapsed(1200);
    [observer playerStateDidChange:stateWithID(@"spotify:track:reordered", @"f1f1f1f1")];
    base = recordedPlays().count;
    setElapsed(1240);
    [observer playerStateDidReport:stateWithID(@"spotify:track:reordered", @"f2f2f2f2")]; // B
    setElapsed(1250);
    [observer playerStateDidReport:stateWithID(@"spotify:track:reordered", @"f1f1f1f1")]; // late A
    setElapsed(1260);
    [observer playerStateDidReport:stateWithID(@"spotify:track:reordered", @"f2f2f2f2")]; // B
    setElapsed(1290);
    [observer playerStateDidChange:stateWithID(@"spotify:track:after-reordered", @"f3f3f3f3")];
    plays = recordedPlays();
    CHECK(plays.count == base + 2 && plays[base].ms == 40000 && plays[base + 1].ms == 50000);
    CHECK([plays[base].uri isEqual:@"spotify:track:reordered"] && [plays[base + 1].uri isEqual:@"spotify:track:reordered"]);
    puts("recorder: a late report of the finished playbackId neither splits the play nor loses its time");

    // A deliberate restart exits without UIApplicationWillTerminateNotification: the step before its exit(0)
    // must write the 40 s play in progress, which a log opened afresh then holds exactly once.
    setElapsed(1300);
    [observer playerStateDidChange:stateWithID(@"spotify:track:restarting", @"a1a1a1a1")];
    NSUInteger beforeRestart = recordedPlays().count;
    setElapsed(1340);
    SGRestartPrepareExit();
    SGPlayLog *reopened = reopen();
    NSUInteger restarted = 0;
    for (SGPlay *reopenedPlay in reopened.plays)
        if ([reopenedPlay.uri isEqual:@"spotify:track:restarting"]) {
            restarted++;
            CHECK(reopenedPlay.ms == 40000);
        }
    CHECK(restarted == 1 && reopened.plays.count == beforeRestart + 1);
    puts("recorder: a restart's pre-exit step writes the 40 s play in progress, once");
    SGListeningSetDJChoice(^BOOL(SPTPlayerTrack *track, NSString *uri) { return [uri isEqual:repeated]; });
    setElapsed(1400);
    [observer playerStateDidChange:stateWithID(repeated, @"A")];
    setElapsed(1440);
    [SGListeningLog() erase];
    setElapsed(1445);
    [observer playerStateDidReport:stateWithID(repeated, @"B")];
    CHECK(!recordedPlays().count);
    setElapsed(1485);
    [SGListeningLog() erase];
    setElapsed(1495);
    [observer playerStateDidReport:stateWithID(repeated, @"A")];
    setElapsed(1520);
    [observer playerStateDidReport:stateWithID(repeated, @"C")];
    plays = recordedPlays();
    CHECK(plays.count == 1 && plays.firstObject.ms == 35000 && [plays.firstObject.uri isEqual:repeated]);
    choices = recordedIn(SGListeningChosenLog());
    CHECK(choices.count == 1 && choices.firstObject.ms == 35000 && choices.firstObject.end == plays.firstObject.end);
    puts("recorder: erase discards 40 s, rejects 5 s, and saves only 35 s across same-URI replay and late reports");
    setElapsed(1560);
    RecorderState *waiting = (RecorderState *)stateWithID(repeated, @"C");
    waiting.isPaused = YES;
    [observer playerStateDidChange:(SPTPlayerState *)waiting];
    [SGListeningLog() erase];
    setElapsed(1600);
    waiting.isPaused = NO;
    waiting.isLoading = YES;
    [observer playerStateDidChange:(SPTPlayerState *)waiting];
    [SGListeningLog() erase];
    setElapsed(1640);
    [observer playerStateDidChange:stateWithID(repeated, @"D")];
    CHECK(!recordedPlays().count);
    recording(NO);
    [SGListeningLog() erase];
    setElapsed(1680);
    [observer playerStateDidChange:stateWithID(repeated, @"E")];
    CHECK(!recordedPlays().count);
    puts("recorder: paused, loading and disabled time stay excluded after erase");
    recording(YES);
    setElapsed(1720);
    [SGListeningLog() erase];
    SGRestartPrepareExit();
    CHECK(!reopen().plays.count);
    puts("recorder: erase before restart leaves no saved interval on disk");
    setElapsed(1800);
    RecorderState *stall = (RecorderState *)stateWithID(@"spotify:track:buffering", @"unavailable");
    stall.isBuffering = YES;
    [observer playerStateDidChange:(SPTPlayerState *)stall];
    setElapsed(1880);
    RecorderState *resumed = (RecorderState *)stateWithID(@"spotify:track:partial", @"partial");
    [observer playerStateDidChange:(SPTPlayerState *)resumed];
    setElapsed(1900);
    resumed.isBuffering = YES;
    [observer playerStateDidReport:(SPTPlayerState *)resumed];
    setElapsed(1960);
    resumed.isBuffering = NO;
    [observer playerStateDidReport:(SPTPlayerState *)resumed];
    setElapsed(1975);
    [observer playerStateDidChange:nil];
    plays = recordedPlays();
    CHECK(plays.count == 1 && plays.firstObject.ms == 35000 && [plays.firstObject.uri isEqual:@"spotify:track:partial"]);
    remote = YES;
    [observer playerStateDidChange:stateWithID(@"spotify:track:remote", @"elsewhere")];
    setElapsed(2040);
    [observer playerStateDidChange:nil];
    remote = NO;
    CHECK(recordedPlays().count == 1);
    [observer playerStateDidChange:stateWithID(@"spotify:track:outgoing", @"outgoing")];
    setElapsed(2080);
    remote = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    setElapsed(2145);
    [observer playerStateDidChange:stateWithID(@"spotify:track:incoming", @"incoming")];
    plays = recordedPlays();
    CHECK(plays.count == 2 && plays.lastObject.ms == 40000 && [plays.lastObject.uri isEqual:@"spotify:track:outgoing"]);
    setElapsed(2210);
    remote = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    setElapsed(2245);
    [observer playerStateDidChange:stateWithID(@"spotify:track:next", @"next")];
    plays = recordedPlays();
    CHECK(plays.count == 3 && plays.lastObject.ms == 35000 && [plays.lastObject.uri isEqual:@"spotify:track:incoming"]);
    puts("recorder: same-song Connect handoffs stop and resume local time without another state report");
    RecorderState *slow = (RecorderState *)stateWithID(@"spotify:track:slow", @"slow");
    slow.playbackSpeed = 0.5;
    [observer playerStateDidChange:(SPTPlayerState *)slow];
    setElapsed(2285);
    [observer playerStateDidReport:(SPTPlayerState *)slow];
    setElapsed(9485);
    [observer playerStateDidChange:nil];
    CHECK(recordedPlays().lastObject.ms == 440000);
    SGListeningAskOthers();
    CHECK(!reply);
    SGSetEnabled(SGKeyOtherPlays, YES);
    SGListeningAskOthers();
    CHECK(reply);
    SGListeningAskOthers();
    reply(nil, 200, nil);
    reply = nil;
    drainMain();
    SGListeningAskOthers();
    CHECK(!reply);
    puts("recorder: report-only buffering excluded; recents opt-in and hourly limit");
    // Quality-only replay preserves one listening interval in BOTH callback orderings; genuine repeats still count separately.
    NSUInteger beforeReplay = recordedPlays().count;
    NSString *upgraded = @"spotify:track:upgraded";
    setElapsed(9500);
    [observer playerStateDidChange:stateWithID(upgraded, @"q1")];
    setElapsed(9520);
    // Ordering A: SGListeningReplayed fires before new playbackId report.
    SGListeningReplayPending(YES);
    SGListeningReplayed(9520);
    [observer playerStateDidChange:stateWithID(upgraded, @"q2")];
    setElapsed(9540);
    // Ordering B: new playbackId report arrives after Pending(YES) but BEFORE SGListeningReplayed fires.
    SGListeningReplayPending(YES);
    [observer playerStateDidChange:stateWithID(upgraded, @"q3")];
    SGListeningReplayed(9540);
    setElapsed(9560);
    // Genuine repeat of the same song after the quality reloads must start a second interval.
    [observer playerStateDidChange:stateWithID(upgraded, @"q4")];
    setElapsed(9595);
    [observer playerStateDidChange:nil];
    plays = recordedPlays();
    CHECK(plays.count == beforeReplay + 2);
    CHECK([plays[beforeReplay].uri isEqual:upgraded] && plays[beforeReplay].ms == 60000);
    CHECK([plays[beforeReplay + 1].uri isEqual:upgraded] && plays[beforeReplay + 1].ms == 35000);
    puts("recorder: quality replay keeps one interval in both orderings while genuine repeat counts separately");
    SGListeningSetDJChoice(^BOOL(SPTPlayerTrack *track, NSString *uri) { return [uri isEqual:@"spotify:track:held"]; });
    NSURL *pausedURL = [recorderRoot() URLByAppendingPathComponent:@"ListeningPaused.plist"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSUInteger beforePause = recordedPlays().count;
    RecorderState *held = (RecorderState *)state(@"spotify:track:held", @"Held", @"Artist");
    setElapsed(9600);
    [observer playerStateDidChange:(SPTPlayerState *)held];
    setElapsed(9640);
    held.isPaused = YES;
    CHECK([files createDirectoryAtURL:pausedURL withIntermediateDirectories:NO attributes:nil error:nil]);
    [observer playerStateDidChange:(SPTPlayerState *)held];
    CHECK(writeError(SGListeningLog()));
    CHECK([files removeItemAtURL:pausedURL error:nil]);
    [observer playerStateDidReport:(SPTPlayerState *)held];
    CHECK(recordedPlays().count == beforePause && [files fileExistsAtPath:pausedURL.path]);
    held.isPaused = NO;
    [observer playerStateDidChange:(SPTPlayerState *)held];
    CHECK(recordedPlays().count == beforePause && ![files fileExistsAtPath:pausedURL.path]);
    setElapsed(9650);
    held.isPaused = YES;
    [observer playerStateDidChange:(SPTPlayerState *)held];
    CHECK(recordedPlays().count == beforePause);
    NSData *checkpoint = [NSData dataWithContentsOfURL:pausedURL];
    CHECK(checkpoint);
    [observer playerStateDidChange:nil];
    plays = recordedPlays();
    CHECK(plays.count == beforePause + 1 && plays.lastObject.ms == 50000 && ![files fileExistsAtPath:pausedURL.path]);
    CHECK(recordedIn(SGListeningChosenLog()).lastObject.ms == 50000);
    puts("recorder: pause retries a failed save, resumes and finishes exactly once");
    pausedRecovery(checkpoint);
    return 0;
} }
