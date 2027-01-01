#import "Shared/AutoMix/SGAutoMixOrder.h"
#import "Shared/AutoMix/SGAutoMixAttributes.h"
#import "Shared/AdBlock/Protobuf.h"
#import "../harness-fail.h"
#import <UIKit/UIKit.h>

static dispatch_block_t deadline;
#define dispatch_after(when, queue, callback) (deadline = [callback copy])
#import "Shared/AutoMix/AutoMixBestMix.m"
#undef dispatch_after

@implementation SPTPlayerTrack
- (instancetype)initWithSong:(NSString *)song artist:(NSString *)artist source:(NSString *)source {
    if (!(self = [super init])) return nil;
    _URI = song ? [@"spotify:track:" stringByAppendingString:song] : @"spotify:delimiter";
    _UID = NSUUID.UUID.UUIDString;
    _artistURI = artist;
    _provider = source;
    return self;
}
@end

static SPTPlayerTrack *song(NSString *name, NSString *artist) {
    return [[SPTPlayerTrack alloc] initWithSong:name artist:artist source:@"context"];
}

static NSData *attributes(double bpm, NSString *key) {
    SGPBField *tempo = SGPBBytes(1, [NSData dataWithBytes:&bpm length:sizeof bpm]);
    tempo.wire = 1;
    NSData *camelot = SGPBSerialize(@[SGPBString(1, key)]);
    return SGPBSerialize(@[tempo, SGPBBytes(2, SGPBSerialize(@[SGPBBytes(3, camelot)]))]);
}

static SGPBField *group(int kind, NSString *uri, NSData *value) {
    NSData *any = SGPBSerialize(@[SGPBBytes(2, value)]);
    NSData *entry = SGPBSerialize(@[SGPBString(2, uri), SGPBBytes(3, any)]);
    return SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, kind), SGPBBytes(3, entry)]));
}

static void decode(void) {
    NSData *tempo = attributes(123.5, @"12A"), *other = attributes(110, @"5B");
    NSString *a = @"spotify:track:a", *b = @"spotify:track:b";
    NSData *reply = SGPBSerialize(@[group(222, a, tempo), group(222, b, other), group(10, a, other)]);
    NSDictionary *values = SGAutoMixMetadataValues(reply);
    HARNESS_CHECK([values[a][@10] isEqual:other] && [values[b][@222] isEqual:other]);
    SGAutoMixAttributes parsed = SGAutoMixDecodeAttributes(values[a][@222]);
    HARNESS_CHECK(parsed.bpm == 123.5 && parsed.camelot == 12 && parsed.minor);
    SGAutoMixAttributes invalid = SGAutoMixDecodeAttributes(attributes(NAN, @"13A"));
    HARNESS_CHECK(!invalid.bpm && !invalid.camelot && SGAutoMixDiscord(parsed, invalid, 0) == 0.3);
    HARNESS_CHECK(!SGAutoMixDecodeAttributes([tempo subdataWithRange:NSMakeRange(0, 8)]).bpm);
    HARNESS_CHECK(SGAutoMixDiscord(parsed, SGAutoMixDecodeAttributes(other), 1) == 0);
}

static void arrange(void) {
    SPTPlayerTrack *playing = song(@"now", @"a");
    SPTPlayerTrack *hand = [[SPTPlayerTrack alloc] initWithSong:@"hand" artist:@"b" source:@"queue"];
    SPTPlayerTrack *autoPlay = [[SPTPlayerTrack alloc] initWithSong:@"auto" artist:@"c" source:@"autoplay"];
    SPTPlayerTrack *marker = [[SPTPlayerTrack alloc] initWithSong:@"marker" artist:nil source:@"delimiter"];
    NSArray *tracks = @[song(@"slow", @"c"), marker, hand, song(@"near", @"d"), song(@"slow", @"c"),
                        song(@"match", @"b"), song(@"unknown", @"e"), autoPlay, song(nil, nil), song(@"near", @"d")];
    SGAutoMixOrder *order = [[SGAutoMixOrder alloc] initWithCurrent:playing upcoming:tracks];
    NSDictionary *values = @{playing.URI:attributes(90, @"1A"), hand.URI:attributes(120, @"8A"),
        @"spotify:track:slow":attributes(90, @"1A"), @"spotify:track:near":attributes(121, @"8A"),
        @"spotify:track:match":attributes(120, @"8A")};
    NSArray *expected = @[@2, @1, @3, @5, @0, @6, @4, @7, @8, @9];
    HARNESS_CHECK([[order positionsWithValues:values] isEqual:expected]);
    HARNESS_CHECK([[order positionsWithValues:values] isEqual:expected]);
    HARNESS_CHECK(![order positionsWithValues:@{hand.URI:values[hand.URI]}]);
    SGAutoMixOrder *shortList = [[SGAutoMixOrder alloc] initWithCurrent:playing upcoming:@[tracks[0]]];
    HARNESS_CHECK(![shortList positionsWithValues:values]);
}

@interface SPTPlayerState ()
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, strong) id contextURI;
@property (nonatomic, strong) SPTPlayerOptions *options;
@end
@implementation SPTPlayerState @end
@interface SPTPlayerOptions ()
@property (nonatomic, copy) NSDictionary *modes;
@end
@implementation SPTPlayerOptions @end

@interface SPTPlayerQueueImplementation : NSObject <SGMixQueue>
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, strong) NSString *revision;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@implementation SPTPlayerQueueImplementation
- (id)copyWithZone:(NSZone *)zone {
    SPTPlayerQueueImplementation *copy = [SPTPlayerQueueImplementation new];
    copy.track = self.track;
    copy.revision = self.revision;
    copy.nextTracks = self.nextTracks;
    return copy;
}
@end

@interface SPTCommandOptions : NSObject
@property (nonatomic) BOOL overrideRestrictions;
@end
@implementation SPTCommandOptions @end

static BOOL rejectWrite;
@interface SPTask : NSObject <SGMixTask> @end
@implementation SPTask
- (id)addCallback:(void (^)(id))callback {
    if (!rejectWrite) callback(nil);
    return self;
}
- (id)addErrorCallback:(void (^)(NSError *))callback {
    if (rejectWrite) callback([NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
    return self;
}
@end

@interface Player : NSObject
@property (nonatomic, strong) SPTPlayerState *state;
@property (nonatomic, strong) SPTPlayerQueueImplementation *snapshot, *written;
@property (nonatomic) NSUInteger writes;
@property (nonatomic) BOOL missingWrite, unanswered;
@end
@implementation Player
- (BOOL)respondsToSelector:(SEL)selector {
    if (self.missingWrite && selector == @selector(setQueue:options:)) return NO;
    return [super respondsToSelector:selector];
}
- (void)fetchQueue:(void (^)(id<SGMixQueue>))callback on:(dispatch_queue_t)queue {
    if (!self.unanswered) callback(self.snapshot);
}
- (SPTask *)setQueue:(SPTPlayerQueueImplementation *)queue options:(SPTCommandOptions *)options {
    HARNESS_CHECK(NSThread.isMainThread && options.overrideRestrictions);
    self.writes++;
    self.written = queue;
    return [SPTask new];
}
@end

static Player *player;
static SGAccountScope *account;
static BOOL remote;
static NSString *result;
static NSMutableSet *requested;
static dispatch_block_t duringFetch;
static BOOL noData;

@implementation SGAccountScope
+ (instancetype)current { return account; }
@end
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    HARNESS_CHECK(NSThread.isMainThread && !result);
    result = detail;
}
@end
UIViewController *SGTopController(void) { return nil; }
NSString *SGL(NSString *key, NSString *fallback) { return key; }
BOOL SGHidden(NSString *key) { return [key isEqual:SGKeyAutoMix]; }
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
BOOL SGPlayerVoice(void) { return NO; }
BOOL SGPlayerPlaybackIsLocal(void) { return !remote; }
NSString *SGURIString(id uri) { return uri; }

void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done) {
    NSArray *entities = SGPBParse(body);
    HARNESS_CHECK(entities.count && entities.count <= 100);
    NSMutableArray *groups = [NSMutableArray array];
    for (SGPBField *entity in entities) {
        NSArray *fields = SGPBParse(entity.payload);
        NSString *uri = SGPBText(SGPBFirst(fields, 1));
        HARNESS_CHECK(entity.number == 2 && uri && ![requested containsObject:uri]);
        HARNESS_CHECK(SGPBFirst(SGPBParse(SGPBFirst(fields, 2).payload), 1).varint == 222);
        [requested addObject:uri];
        double bpm = [uri isEqual:@"spotify:track:slow"] ? 90 : 120;
        if (!noData) [groups addObject:group(222, uri, attributes(bpm, @"8A"))];
    }
    if (duringFetch) duringFetch();
    done(SGPBSerialize(groups), 200, nil);
}

static void fixture(void) {
    account = [SGAccountScope new];
    player = [Player new];
    player.state = [SPTPlayerState new];
    player.state.track = song(@"now", @"a");
    player.state.contextURI = @"spotify:playlist:one";
    player.state.options = [SPTPlayerOptions new];
    player.snapshot = [SPTPlayerQueueImplementation new];
    player.snapshot.track = player.state.track;
    player.snapshot.revision = @"first";
    player.snapshot.nextTracks = @[song(@"slow", @"b"), song(@"match", @"c")];
    requested = [NSMutableSet set];
    result = nil;
    deadline = nil;
    duringFetch = nil;
    remote = rejectWrite = noData = NO;
}

static void run(NSString *notice, NSUInteger writes) {
    SGAutoMixBestMix();
    if (player.unanswered) {
        HARNESS_CHECK(!result && deadline);
        deadline();
    }
    CFAbsoluteTime limit = CFAbsoluteTimeGetCurrent() + 30;
    while (!result && CFAbsoluteTimeGetCurrent() < limit)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, limit - CFAbsoluteTimeGetCurrent(), true);
    if (![result isEqual:notice] || player.writes != writes)
        HARNESS_FAIL(@"Expected %@ and %lu writes; got %@ and %lu", notice, (unsigned long)writes, result, (unsigned long)player.writes);
}

static void success(void) {
    fixture();
    NSArray *original = player.snapshot.nextTracks;
    duringFetch = ^{ SGAutoMixBestMix(); };
    run(@"settings.automix.reordered", 1);
    SPTPlayerQueueImplementation *written = player.written;
    HARNESS_CHECK(written != player.snapshot && [written.revision isEqual:@"first"]);
    HARNESS_CHECK(written.track == player.state.track && [player.snapshot.nextTracks isEqual:original]);
    HARNESS_CHECK(written.nextTracks.count == 2 && written.nextTracks[0] == original[1] && written.nextTracks[1] == original[0]);
}

static void queueChecks(void) {
    success();
    fixture();
    rejectWrite = YES;
    run(@"settings.automix.failed", 1);
    success();
    fixture();
    player.unanswered = YES;
    run(@"settings.automix.failed", 0);
    success();

    NSString *unavailable = @"settings.automix.unavailable";
    fixture();
    duringFetch = ^{ player.snapshot.track = player.state.track = song(@"now", @"a"); };
    run(unavailable, 0);
    fixture();
    duringFetch = ^{ player.state.contextURI = @"spotify:album:two"; };
    run(unavailable, 0);
    fixture();
    duringFetch = ^{ account = [SGAccountScope new]; };
    run(unavailable, 0);
    fixture();
    duringFetch = ^{ player.snapshot.revision = @"second"; };
    run(@"settings.automix.failed", 0);

    for (NSString *context in @[SGDJContextURI, @"spotify:internal:vitrine-dj:test"]) {
        fixture();
        player.state.contextURI = context;
        run(unavailable, 0);
    }
    fixture();
    player.state.options.modes = @{@"jam":@"on"};
    run(unavailable, 0);
    fixture();
    remote = YES;
    run(unavailable, 0);
    fixture();
    player.missingWrite = YES;
    run(@"settings.automix.unsupported", 0);
    fixture();
    noData = YES;
    run(@"settings.automix.insufficient", 0);

    fixture();
    NSMutableArray *tracks = player.snapshot.nextTracks.mutableCopy;
    for (int i = 0; i < 100; i++) [tracks addObject:song(@(i).stringValue, nil)];
    player.snapshot.nextTracks = tracks;
    run(@"settings.automix.reordered", 1);
    HARNESS_CHECK(requested.count == 103 && player.written.nextTracks.count == 102);
}

int main(void) {
    @autoreleasepool {
        decode();
        arrange();
        queueChecks();
    }
}
