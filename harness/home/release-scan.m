#import "../harness-fail.h"
#import "Shared/SpotifyMetadata/SGReleaseScan.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"

static NSUInteger requests, active, peak;
static BOOL split, fail, limited, large, hold, cancelled;
static SGSpotifyMetadataReply held;
static NSDictionary<NSNumber *, NSArray *> *albums;
static NSDictionary<NSString *, NSNumber *> *statuses;
static NSDictionary<NSNumber *, NSArray *> *versions;

static NSData *gid(unsigned number) {
    uint32_t words[] = {0, 0, 0, CFSwapInt32HostToBig(number)};
    return [NSData dataWithBytes:words length:sizeof words];
}
static unsigned numberOf(NSString *uri) {
    unsigned value = 0;
    for (NSUInteger i = uri.length - 22; i < uri.length; i++)
        value = value * 62 + [SGSpotifyBase62 rangeOfString:[uri substringWithRange:NSMakeRange(i, 1)]].location;
    return value;
}
static SGPBField *message(unsigned field, NSArray *parts) { return SGPBBytes(field, SGPBSerialize(parts)); }
static SGSpotifyRelease *release(unsigned number, NSString *date, BOOL featured, BOOL compilation) {
    SGSpotifyRelease *item = [SGSpotifyRelease new];
    item.uri = SGMetadataURI(@"album", gid(number));
    item.date = date;
    item.featured = featured;
    item.kind = compilation ? SGCompilations : SGAlbums;
    return item;
}
static NSArray *album(unsigned number) {
    NSMutableArray *disc = [NSMutableArray array];
    if (large) {
        unsigned count = number == 2001 ? 10100 : 30;
        for (unsigned i = 0; i < count; i++)
            [disc addObject:message(3, @[SGPBBytes(1, gid(number * 30 + i))])];
    } else for (NSNumber *track in albums[@(number)]) {
        [disc addObject:message(3, track.intValue ? @[SGPBBytes(1, gid(track.intValue))] : @[])];
    }
    return @[SGPBBytes(1, gid(number)), message(11, disc)];
}
static NSArray *track(unsigned n) {
    NSArray *version = versions[@(n)];
    if (version) return @[SGPBBytes(1, gid(n)), SGPBString(2, version[0]), message(4, @[SGPBBytes(1, gid(1))]),
        SGPBVarint(7, [version[1] unsignedIntValue] * 2000)];
    NSString *title = large ? @(n).stringValue : n == 2 ? @"B" : n == 4 ? @"A (Live)" :
        n == 8 ? @"Only here" : n == 9 ? @"Hidden" : n == 10 ? @"Guest" : n == 11 ? @"Elsewhere" :
        n == 12 ? @"Remix" : n == 13 ? @"Remaster" : @"A";
    unsigned ms = !large && n == 6 ? 207000 : !large && n == 3 ? 201900 : 200000;
    NSMutableArray *fields = [@[SGPBBytes(1, gid(n)), SGPBString(2, title),
        message(4, @[SGPBBytes(1, gid(!large && n == 10 ? 2 : 1))]), SGPBVarint(7, ms * 2),
        SGPBVarint(9, !large && n == 5)] mutableCopy];
    if (!large && n != 2 && n != 7) {
        NSString *code = n == 3 ? @"USABC0000003" : n == 6 ? @"USABC0000006" :
            n == 8 ? @"USABC0000008" : n == 9 || n == 11 ? @"USABC0000009" : @"USABC0000001";
        [fields addObject:message(10, @[SGPBString(1, @"isrc"), SGPBString(2, code)])];
    }
    return fields;
}
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    NSArray *entries = SGPBParse(body);
    unsigned kind = SGPBFirst(SGTrackMessage(SGPBParse(((SGPBField *)entries.firstObject).payload), 2), 1).varint;
    HARNESS_CHECK((kind == 9 && entries.count <= 10) || (kind == 10 && entries.count <= 100));
    dispatch_async(dispatch_get_main_queue(), ^{
        requests++;
        active++;
        peak = MAX(peak, active);
        HARNESS_CHECK(active <= 3);
        if (hold) { held = done; return; }
        dispatch_async(dispatch_get_main_queue(), ^{
            active--;
            if (limited) { done(nil, 429, nil); return; }
            if (split && entries.count > 1) {
                split = NO;
                done(nil, 0, [NSError errorWithDomain:@"Retrine.SpotifyMetadata" code:4 userInfo:nil]);
                return;
            }
            NSMutableArray *array = [NSMutableArray arrayWithObject:SGPBVarint(2, kind)];
            for (SGPBField *entry in entries) {
                NSString *uri = SGPBText(SGPBFirst(SGPBParse(entry.payload), 1));
                unsigned n = numberOf(uri);
                if (statuses[uri]) {
                    [array addObject:message(3, @[message(1, @[SGPBVarint(1, statuses[uri].unsignedIntValue)]), SGPBString(2, uri)])];
                    continue;
                }
                if (!large && kind == 10 && n == 99) continue;
                if (fail && kind == 9 && n == 1) { done(nil, 503, nil); return; }
                NSString *type = kind == 9 ? @"type.googleapis.com/spotify.metadata.Album" : @"type.googleapis.com/spotify.metadata.Track";
                [array addObject:message(3, @[message(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
                    message(3, @[SGPBString(1, type), message(2, kind == 9 ? album(n) : track(n))])])];
            }
            done(SGPBSerialize(@[message(2, array)]), 200, nil);
        });
    });
    return ^{ dispatch_async(dispatch_get_main_queue(), ^{ active--; cancelled = YES; }); };
}

static void until(BOOL (^ready)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:90];
    while (!ready()) {
        HARNESS_CHECK(deadline.timeIntervalSinceNow > 0);
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    }
}
static SGScanResult *readPass(SGReleaseScan *scan, BOOL retry) {
    __block SGScanResult *answer;
    __block NSUInteger progress = 0;
    [scan readNextRetrying:retry progress:^(NSUInteger count) { progress = count; }
        finished:^(SGScanResult *result) { answer = result; }];
    until(^BOOL{ return answer != nil; });
    HARNESS_CHECK(progress && progress <= 100 && !active);
    return answer;
}
static SGReleaseScan *scanItems(NSArray *items, NSArray *hidden) {
    return [[SGReleaseScan alloc] initWithArtist:SGMetadataURI(@"artist", gid(1)) releases:items hidden:[NSSet setWithArray:hidden]];
}
static void groups(void) {
    albums = @{@1:@[@1,@2], @2:@[@2,@14], @3:@[@2,@1], @4:@[@1,@2], @5:@[@1], @6:@[@3],
        @7:@[@4], @8:@[@5], @9:@[@6], @10:@[@1,@2,@2], @11:@[@1,@99], @12:@[@1,@0], @13:@[@12], @14:@[@13],
        @15:@[@7,@7], @16:@[@7,@7], @17:@[@9], @18:@[@11,@3,@8,@10], @19:@[@3,@11], @20:@[@1]};
    NSMutableArray *items = [NSMutableArray array];
    for (unsigned i = 1; i <= 20; i++)
        [items addObject:release(i, i == 1 ? @"1998" : i == 2 ? @"2022" : @"2010", i == 1 || i == 17 || i == 19, i >= 18)];
    split = YES;
    SGScanResult *r = readPass(scanItems(items, @[ [items[16] uri], [items[19] uri] ]), NO);
    HARNESS_CHECK(!split && r.unchecked == 2 && r.groups.count == 3);
    BOOL exact = NO, fallback = NO, similar = NO;
    for (SGScanGroup *g in r.groups) {
        if (g.similar) similar = [g.members isEqual:@[items[4],items[5]]];
        else if (g.members.count == 4) exact = [g.members isEqual:@[items[2],items[3],items[1],items[0]]];
        else fallback = [g.members isEqual:@[items[14],items[15]]];
    }
    HARNESS_CHECK(exact && fallback && similar && r.exclusive.count == 1);
    HARNESS_CHECK([r.exclusive[SGMetadataURI(@"album", gid(19))] isEqual:[NSSet set]]);
    [items removeObjectsInRange:NSMakeRange(10, 2)];
    r = readPass(scanItems(items, @[SGMetadataURI(@"album", gid(17)), SGMetadataURI(@"album", gid(20))]), NO);
    HARNESS_CHECK(!r.unchecked && r.compilations.count == 2 && r.exclusive.count == 2);
    NSSet *unique = r.exclusive[SGMetadataURI(@"album", gid(18))];
    HARNESS_CHECK(unique.count == 1 && [[unique.anyObject title] isEqual:@"Only here"]);
    HARNESS_CHECK(!r.exclusive[SGMetadataURI(@"album", gid(19))].count);
}
static void failures(void) {
    NSArray *items = @[release(1, nil, NO, NO), release(18, nil, YES, YES)];
    SGReleaseScan *scan = scanItems(items, @[]);
    fail = YES;
    SGScanResult *r = readPass(scan, NO);
    HARNESS_CHECK(r.unchecked == 1 && !r.exclusive.count && r.compilations.count == 1);
    fail = NO;
    r = readPass(scan, YES);
    HARNESS_CHECK(!r.unchecked && r.exclusive.count == 1);
    NSMutableArray *many = [NSMutableArray array];
    for (unsigned i = 1; i <= 60; i++) [many addObject:release(i, nil, NO, NO)];
    limited = YES;
    requests = 0;
    r = readPass(scanItems(many, @[]), NO);
    HARNESS_CHECK(r.limited && r.unchecked == 60 && requests <= 3);
    limited = NO;
    hold = YES;
    scan = scanItems(@[items.firstObject], @[]);
    [scan readNextRetrying:NO progress:^(NSUInteger n) { HARNESS_FAIL(@"late progress"); }
        finished:^(SGScanResult *result) { HARNESS_FAIL(@"late result"); }];
    until(^BOOL{ return held != nil; });
    [scan cancel];
    until(^BOOL{ return cancelled; });
    hold = NO;
    held(nil, 503, nil);
    held = nil;
}
static void partialReferences(void) {
    SGSpotifyRelease *reference = release(21, nil, YES, NO), *missing = release(22, nil, NO, NO);
    SGSpotifyRelease *known = release(23, nil, YES, YES), *unknown = release(24, nil, NO, YES);
    SGSpotifyRelease *incomplete = release(25, nil, NO, YES);
    albums = @{@21:@[@9,@98], @23:@[@11], @24:@[@8], @25:@[@11,@97]};
    statuses = @{missing.uri:@404, SGMetadataURI(@"track", gid(98)):@503, SGMetadataURI(@"track", gid(97)):@410};
    SGReleaseScan *scan = scanItems(@[reference, missing, known, unknown, incomplete], @[]);
    SGScanResult *r = readPass(scan, NO);
    HARNESS_CHECK(r.unchecked == 3 && r.retryable == 1 && !r.groups.count);
    HARNESS_CHECK([r.exclusive[known.uri] isEqual:[NSSet set]]);
    HARNESS_CHECK(!r.exclusive[unknown.uri] && !r.exclusive[incomplete.uri]);
    statuses = @{SGMetadataURI(@"track", gid(98)):@410};
    requests = 0;
    r = readPass(scan, YES);
    HARNESS_CHECK(requests == 1 && !r.remaining && !r.retryable && r.unchecked == 3);
    HARNESS_CHECK(r.exclusive[unknown.uri].count == 1 && !r.exclusive[incomplete.uri] && !r.groups.count);
    statuses = nil;
}
static void similarity(void) {
    albums = @{@1:@[@1,@2], @2:@[@3,@4], @3:@[@5,@6], @4:@[@7,@8]};
    versions = @{@1:@[@"A",@180], @2:@[@"B",@200], @3:@[@"A",@181], @4:@[@"B",@240],
                 @5:@[@"A",@182], @6:@[@"B",@201], @7:@[@"A",@184], @8:@[@"B",@202]};
    NSArray *items = @[release(1, nil, NO, NO), release(2, nil, NO, NO),
                       release(3, nil, NO, NO), release(4, nil, NO, NO)];
    SGScanResult *r = readPass(scanItems(items, @[]), NO);
    HARNESS_CHECK(r.groups.count == 2);
    NSMutableSet *pairs = [NSMutableSet set];
    for (SGScanGroup *group in r.groups) {
        HARNESS_CHECK(group.similar && group.members.count == 2);
        [pairs addObject:group.members];
    }
    HARNESS_CHECK(([pairs containsObject:@[items[0], items[2]]] && [pairs containsObject:@[items[2], items[3]]]));
    versions = nil;
}
static void budgets(void) {
    NSMutableArray *items = [NSMutableArray array];
    NSMutableDictionary *shortAlbums = [NSMutableDictionary dictionary];
    for (unsigned i = 1; i <= 301; i++) {
        [items addObject:release(i, nil, NO, i == 301)];
        shortAlbums[@(i)] = @[@1];
    }
    albums = shortAlbums;
    SGScanResult *r = readPass(scanItems(items, @[]), NO);
    HARNESS_CHECK(!r.remaining && !r.unchecked && r.compilations.count == 1 && r.songs.count == 301);
    large = YES;
    requests = 0;
    SGSpotifyRelease *big = release(2001, nil, NO, YES);
    SGReleaseScan *scan = scanItems(@[release(1, nil, NO, NO), big], @[]);
    r = readPass(scan, NO);
    HARNESS_CHECK(requests == 100 && !r.unchecked && !r.retryable && r.remaining == 1);
    r = readPass(scan, NO);
    HARNESS_CHECK(requests == 104 && !r.remaining && !r.unchecked && r.songs[big.uri].count == 10100);
}
static void catalogue(void) {
    large = YES;
    requests = peak = 0;
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    NSMutableArray *items = [NSMutableArray array];
    for (unsigned i = 1; i <= 2000; i++) [items addObject:release(i, nil, NO, i > 500)];
    SGReleaseScan *scan = scanItems(items, @[]);
    SGScanResult *result;
    do {
        @autoreleasepool {
            NSUInteger before = requests;
            result = readPass(scan, NO);
            HARNESS_CHECK(!result.unchecked && requests <= 800);
            HARNESS_CHECK(requests - before == 100);
            if (result.songs.count < 500) HARNESS_CHECK(!result.compilations.count);
        }
    } while (result.remaining);
    HARNESS_CHECK(result.songs.count == 2000 && result.compilations.count == 1500 && !result.groups.count);
    HARNESS_CHECK(peak <= 3 && NSProcessInfo.processInfo.systemUptime - start < 90);
}
int main(void) {
    @autoreleasepool {
        groups();
        failures();
        partialReferences();
        similarity();
        budgets();
        catalogue();
        puts("PASS artist release scan");
    }
    return 0;
}
