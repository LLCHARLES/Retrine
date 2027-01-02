#import "../harness-wait.h"

static void checkMirrorAddresses(void) {
    CHECK([SGLrcLibNormalizeBase(@"  HTTPS://Lyrics.Example:8443/Mirror/Sub/// ") isEqual:@"https://lyrics.example:8443/Mirror/Sub"]);
    CHECK([SGLrcLibNormalizeBase(@"https://LRCLIB.NET:443/") isEqual:@"https://lrclib.net"]);
    for (NSString *base in @[@"https://public.example", @"https://8.8.8.8:1", @"https://[2001:db8::1]:65535",
                             @"http://localhost", @"http://lyrics-2.home.local:8080/lrc", @"http://127.255.255.255",
                             @"http://10.0.0.1", @"http://172.16.0.0", @"http://172.31.255.255", @"http://192.168.5.6",
                             @"http://100.64.0.0", @"http://100.127.255.255", @"http://[::1]:9000", @"http://[fc00::1]",
                             @"http://[fdff::1]", @"http://[::ffff:127.0.0.1]", @"http://[::ffff:192.168.1.2]",
                             @"http://[::ffff:100.65.1.2]"])
        CHECK([SGLrcLibNormalizeBase(base) isEqual:base]);
    for (id invalid in @[NSNull.null, @42, @"", @"   ", @"http://", @"http://.local", @"http://-box.local",
                         @"http://a..local", @"http://localhost.example", @"http://lrclib.net", @"http://10.1.2.3.example",
                         @"http://169.254.169.254", @"http://0.0.0.0", @"http://[::]", @"http://[fe80::1]",
                         @"http://[2001:db8::1]", @"http://[::ffff:8.8.8.8]", @"http://8.8.8.8", @"http://172.15.255.255",
                         @"http://172.32.0.0", @"http://100.63.255.255", @"http://100.128.0.0", @"http://192.169.0.1",
                         @"ftp://localhost", @"https:///foo", @"https://a:0", @"https://a:65536", @"https://a:",
                         @"https://a:-1", @"https://a:port", @"https://user@a", @"https://user:pw@a", @"https://a?",
                         @"https://a#fragment", @"https://a?key=value", @"https://a/a b", @"https://a/a\nb", @"https://a/a\\b",
                         @"https://a/a/./b", @"https://a/..", @"https://a/x//y", @"https://a/%2E%2e/b", @"https://a/%2f",
                         @"https://a/foo%5Cbar", @"https://a/%252f", @"https://a/%00",
                         [@"https://a/" stringByPaddingToLength:2049 withString:@"x" startingAtIndex:0]])
        CHECK(!SGLrcLibNormalizeBase(invalid));
}

static void checkMirrorCancellation(void) {
    holdAllTasks = YES;
    reply = ^NSData *(NSURLRequest *request) { return json(@[]); };
    for (NSUInteger stage = 1; stage <= 2; stage++) {
        heldTokenTasks = [NSMutableArray array];
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        SGLrcLibGetIDIn(context, @42, ^(SGLyricsResult *value) { HARNESS_FAIL(@"cancelled pin delivered"); });
        CHECK(heldTokenTasks.count == 1);
        if (stage == 2) {
            completeHeldTaskAndDrain(heldTokenTasks.firstObject);
            HARNESS_AWAIT(heldTokenTasks.count == 2);
        }
        TransportTask *task = heldTokenTasks.lastObject;
        CHECK([task.originalRequest.URL.host isEqual:stage == 1 ? @"box.local" : @"lrclib.net"]);
        [context cancelRequests];
        CHECK(task.cancelled);
        completeHeldTaskAndDrain(task);
        CHECK(heldTokenTasks.count == stage);
    }
    holdAllTasks = NO;
    heldTokenTasks = nil;
}

static void checkMirrorDeadline(NSDictionary *hit) {
    stalledHost = @"box.local";
    reply = ^NSData *(NSURLRequest *request) {
        CHECK([request.URL.host isEqual:@"lrclib.net"]);
        return json(hit);
    };
    for (NSNumber *pin in @[@YES, @NO]) {
        SGLyricsResetHostRateLimits();
        SGLyricsQuery *query = SGLyricsQuery.new;
        query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
        __block BOOL finished = NO;
        SGLyricsProviderReply receive = ^(SGLyricsResult *result, BOOL failed, BOOL confirmed) {
            CHECK(!failed && confirmed && [result.texts.firstObject isEqual:@"Line"]);
            finished = YES;
        };
        if (pin.boolValue) SGLyricsInvokePin(@42, NO, query, nil, receive);
        else {
            SGLyricsProvider *provider = SGLyricsProvider.new;
            provider.key = @"lrclib";
            provider.ask = SGLrcLibAsk;
            SGLyricsInvokeWalk(provider, query, nil, receive);
        }
        waitFor(&finished);
        CHECK(SGLyricsHostHealth(@"box.local") == SGLyricsHostDegraded);
    }
    stalledHost = nil;
    SGLyricsResetHostRateLimits();
}

static void checkMirrorHedge(NSDictionary *hit) {
    holdAllTasks = YES;
    heldTokenTasks = NSMutableArray.array;
    reply = ^NSData *(NSURLRequest *request) {
        CHECK([request.URL.host isEqual:@"box.local"]);
        return [request.URL.path hasSuffix:@"/search"] ? json(@[hit]) : nil;
    };
    SGLyricsQuery *query = SGLyricsQuery.new;
    query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
    query.requestContext = SGLyricsRequestContext.new;
    __block NSUInteger deliveries = 0;
    SGLrcLibAsk(query, ^(SGLyricsResult *result) {
        CHECK([result.texts.firstObject isEqual:@"Line"]);
        [query.requestContext finishRequests];
        deliveries++;
    });
    HARNESS_AWAIT(heldTokenTasks.count == 2);
    TransportTask *loser = heldTokenTasks.firstObject;
    completeHeldTaskAndDrain(heldTokenTasks.lastObject);
    HARNESS_AWAIT(deliveries);
    CHECK(loser.cancelled);
    completeHeldTaskAndDrain(loser);
    CHECK(deliveries == 1 && heldTokenTasks.count == 2);
    heldTokenTasks = nil;
    holdAllTasks = NO;
}

static void checkLrcLibMirror(void) {
    checkMirrorAddresses();
    [probeDefaults setObject:@"http://box.local:8080/prefix/" forKey:SGKeyLrcLibBaseURL];
    CHECK([SGLyricsHostsForProvider(@"lrclib") containsObject:@"box.local"]);
    CHECK(![SGLyricsProviderHosts() containsObject:@"box.local"]);
    for (NSString *address in @[@"http://box.local/prefix/api/get", @"http://box.local:8080/api/get",
                                @"http://box.local:8080/prefix/api/post", @"http://box.local:8080/prefix/api/get/42/../admin",
                                @"https://box.local:8080/prefix/api/get", @"http://other.local:8080/prefix/api/get"])
        CHECK(!SGLyricsProviderURLAllowed([NSURL URLWithString:address]));

    NSDictionary *hit = @{@"id":@42, @"trackName":@"Fixture", @"artistName":@"Singer", @"duration":@200,
                          @"syncedLyrics":@"[00:01.00]Line", @"plainLyrics":@"Line"};
    NSDictionary *missing = @{@"name":@"TrackNotFound", @"code":@404};
    for (NSString *route in @[@"get", @"get-cached", @"search", @"get/42"]) {
        BOOL search = [route isEqual:@"search"], pin = [route isEqual:@"get/42"];
        SGLyricsAsk ask = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
            if (pin) SGLrcLibGetIDIn(query.requestContext, @42, done);
            else if (search) { query.seconds = 0; SGLrcLibAsk(query, done); }
            else if ([route isEqual:@"get"]) SGLrcLibAsk(query, done);
            else SGLrcLibExactIn(query.requestContext, @{@"track_name":@"Fixture", @"artist_name":@"Singer"}, 200, YES, done);
        };
        for (NSString *scenario in @[@"hit", @"503", @"network", @"broken", @"oversize", @"404", @"unusable", @"cooling"]) {
            SGLyricsResetHostRateLimits();
            BOOL cooling = [scenario isEqual:@"cooling"];
            if (cooling) SGLyricsPauseHost(@"box.local", 60, 60);
            NSMutableArray *hosts = [NSMutableArray array];
            reply = ^NSData *(NSURLRequest *request) {
                NSURL *url = request.URL;
                BOOL custom = [url.host isEqual:@"box.local"];
                [hosts addObject:url.host];
                CHECK([url.path isEqual:[(custom ? @"/prefix/api/" : @"/api/") stringByAppendingString:route]]);
                CHECK(!custom || ([url.port isEqual:@8080] && [url.scheme isEqual:@"http"] && SGLyricsRequestIsMarked(request)));
                CHECK(pin || [queryFields(url)[@"track_name"] isEqual:@"Fixture"]);
                replyStatus = 200;
                replyError = nil;
                if (custom) {
                    if ([scenario isEqual:@"503"]) { replyStatus = 503; return nil; }
                    if ([scenario isEqual:@"404"]) { replyStatus = 404; return json(missing); }
                    if ([scenario isEqual:@"network"]) {
                        replyError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:nil];
                        return nil;
                    }
                    if ([scenario isEqual:@"broken"]) return [@"{" dataUsingEncoding:NSUTF8StringEncoding];
                    if ([scenario isEqual:@"oversize"]) return [NSMutableData dataWithLength:2 * 1024 * 1024 + 1];
                    if ([scenario isEqual:@"unusable"]) return search ? json(@[]) : json(@{@"id":@42});
                }
                return search ? json(@[hit]) : json(hit);
            };
            SGLyricsRequestContext *context = SGLyricsRequestContext.new;
            SGLyricsResult *value = probeAnswer(ask, context);
            CHECK([value.texts.firstObject isEqual:@"Line"] && !context.failed && !context.definiteMiss && !context.rateLimitUntil);
            NSArray *expected = cooling ? @[@"lrclib.net"] : [scenario isEqual:@"hit"] ? @[@"box.local"] : @[@"box.local", @"lrclib.net"];
            CHECK([hosts isEqual:expected]);
            if ([scenario isEqual:@"503"]) CHECK(SGLyricsHostHealth(@"box.local") == SGLyricsHostCooling);
            if ([scenario isEqual:@"network"]) CHECK(SGLyricsHostHealth(@"box.local") == SGLyricsHostDegraded);
        }
    }
    SGLyricsResetHostRateLimits();
    CHECK(SGLyricsHostHealth(@"box.local") == SGLyricsHostHealthy);
    for (NSNumber *failure in @[@YES, @NO]) {
        replyStatus = failure.boolValue ? 500 : 404;
        reply = ^NSData *(NSURLRequest *request) { return json(missing); };
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        CHECK(!probeAnswer(^(SGLyricsQuery *q, void (^done)(SGLyricsResult *)) {
            SGLrcLibGetIDIn(q.requestContext, @42, done);
        }, context));
        CHECK(context.failed == failure.boolValue && context.definiteMiss != failure.boolValue);
        SGLyricsResetHostRateLimits();
    }
    replyStatus = 200;
    checkMirrorDeadline(hit);
    checkMirrorHedge(hit);
    checkMirrorCancellation();
    for (NSString *base in @[@"", @"https://LRCLIB.NET:443/", @"http://public.example"]) {
        [probeDefaults setObject:base forKey:SGKeyLrcLibBaseURL];
        __block NSUInteger attempts = 0;
        reply = ^NSData *(NSURLRequest *request) {
            CHECK([request.URL.host isEqual:@"lrclib.net"]);
            attempts++;
            return json(@[]);
        };
        __block BOOL received = NO;
        SGLrcLibSearch(@"Fixture", @"Singer", 200, ^(NSArray *records) { received = records && !records.count; });
        waitFor(&received);
        CHECK(attempts == 1);
    }
    [probeDefaults removeObjectForKey:SGKeyLrcLibBaseURL];
    puts("LRCLIB mirror: address policy, bounded failover, cooldowns, cancellation and default routing passed");
}
