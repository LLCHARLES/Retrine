#import "Shared/LyricsTiming/SGLyricsTimingModel.m"
#import "Shared/LyricsTiming/SGTimingEngine.h"
#import "Shared/LyricsTiming/SGTimingCache.h"

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void models(NSString *base) {
    CHECK(sizeof(files) / sizeof(*files) == 27);
    NSMutableSet *paths = [NSMutableSet set];
    long long sizes[] = {163,243,391,1873,31581,243,389,1904,103017,243,389,2015,114093,
                         243,389,1989,125172,243,71361,93580,130284,7140535,9868032,56800192,56800192,56800192,64726496};
    for (NSUInteger i = 0; i < sizeof(files) / sizeof(*files); i++) {
        [paths addObject:files[i].path];
        CHECK(i < sizeof(sizes) / sizeof(*sizes) && files[i].size == sizes[i]);
        CHECK([@(files[i].sha256) rangeOfString:@"^[0-9a-f]{64}$" options:NSRegularExpressionSearch].location == 0);
    }
    CHECK(paths.count == 27 && SGLyricsTimingModels().count == 1);
    if (@available(macCatalyst 17.0, *)) CHECK(SGLyricsTimingSupported());
    else CHECK(!SGLyricsTimingSupported());
    static const SGModelFile file = {@"tables.json", 3, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"};
    static const SGModelFiles model = {.folder=@"model", .staging=@"stage", .pausedKey=@"test.paused", .files=&file, .count=1};
    for (NSString *kind in @[@"bad", @"good"]) {
        SGModelStore *store = [[SGModelStore alloc] initWithModels:&model count:1 repo:[base stringByAppendingFormat:@"%@/", kind]
            folder:kind key:@"test.model"];
        store.notification = @"test.changed";
        store.owner = @"test";
        [store downloadOverCellular];
        CHECK(store.downloading);
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:30];
        while (store.downloading && limit.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
        CHECK(!store.downloading);
        if ([kind isEqual:@"good"]) CHECK(store.state == SGModelReady && [store isComplete:0]);
        else CHECK([store.error containsString:@"checksum"] && !store.url);
        [store remove];
        CHECK(![store isComplete:0] && !store.url);
    }
}

static SGTimingTranscript *transcript(NSArray *lines, NSString *language) {
    NSDictionary *tables = @{
        @"format":@1, @"hop":@0.02, @"blank":@0, @"delim":@4, @"lower":@[@[@6,@5]], @"ps":@[@7],
        @"vocab":@[@"<s>",@"<pad>",@"</s>",@"<unk>",@" ",@"a",@"A",@"!",@"한",@"ひ",@"你",@"가",@"Г",@"か",@"ガ",@"き",@"ょ",@"う",@"い",@"ま"],
        @"unicode":@{@"ps":@[@[@33,@47]]}, @"class_vowels":@{@"lat":@"aeiou"}, @"class_shift":@{@"*/V":@(-0.02)},
        @"config":@{@"star":@(-1),@"smooth_k":@3},
        @"kakasi":@{@"kanwa":@"今\tいま\n今日\tきょう\n日\tひ\n",@"halfkana":@{@"ｶﾞ":@"ガ"},@"itaiji":@{@"26352":@"日"}}
    };
    return [[SGTimingTranscript alloc] initWithTables:[NSJSONSerialization dataWithJSONObject:tables options:0 error:nil]
        text:[[SGTimingText alloc] initWithLines:lines] language:language];
}

static void japaneseCompounds(void) {
    NSArray<SGKaraokeLine *> *lines = SGKaraokeStaticLines(@[@"今日"]);
    SGTimingTranscript *text = transcript(lines, @"ja");
    CHECK([text.tokens isEqual:@[@15,@16,@17]]);
    CHECK([transcript(SGKaraokeStaticLines(@[@"今 日"]), @"ja").tokens isEqual:@[@18,@19,@9]]);
    CHECK([transcript(SGKaraokeStaticLines(@[@"今",@"日"]), @"ja").tokens isEqual:@[@18,@19,@9]]);
    float emissions[50][5];
    for (int t = 0; t < 50; t++) {
        int column = t == 10 ? 2 : t == 15 ? 3 : t == 20 ? 4 : 0;
        for (int k = 0; k < 5; k++) emissions[t][k] = k == column ? 0 : -15;
    }
    NSData *scores = [NSData dataWithBytes:emissions length:sizeof(emissions)];
    NSData *clocks = [text align:scores durationMs:1000 cancelled:^BOOL{ return NO; }];
    SGKaraokeLine *line = SGTimingApply(lines, clocks, 1000).firstObject;
    CHECK(line.words.count == 2 && [SGKaraokeLineText(line) isEqual:@"今日"]);
    CHECK(line.words.firstObject.start == 200 && line.words.firstObject.end == 320);
    CHECK(line.words.lastObject.start == 400 && line.words.lastObject.end == 420 && line.words.lastObject.joined);
}

static void alignment(void) {
    CHECK([transcript(SGKaraokeStaticLines(@[@"A! 🤖 한가 Г"]), @"ko").tokens isEqual:@[@5,@8,@11,@12]]);
    CHECK([transcript(SGKaraokeStaticLines(@[@"曰かｶﾞ"]), @"ja").tokens isEqual:@[@9,@13,@14]]);
    CHECK(!transcript(SGKaraokeStaticLines(@[@"🛸"]), @"en"));
    for (NSArray *fixture in @[@[@"en",@"A",@5],@[@"ko",@"한",@8],@[@"ja",@"日",@9],@[@"zh",@"你",@10]]) {
        NSArray<SGKaraokeLine *> *lines = SGKaraokeStaticLines(@[fixture[1],fixture[1]]);
        SGTimingTranscript *text = transcript(lines, fixture[0]);
        CHECK([text.columns isEqual:@[@0,@4,fixture[2]]]);
        float emissions[200][3];
        for (int t = 0; t < 200; t++) {
            BOOL onset = t == 20 || t == 170;
            emissions[t][0] = onset || (t > 30 && t < 160) ? -15 : 0;
            emissions[t][1] = -15;
            emissions[t][2] = onset ? 0 : -15;
        }
        NSData *data = [NSData dataWithBytes:emissions length:sizeof(emissions)];
        NSData *clocks = [text align:data durationMs:4000 cancelled:^BOOL{ return NO; }];
        NSArray<SGKaraokeLine *> *refresh = SGKaraokeStaticLines(@[fixture[1],fixture[1]]);
        refresh.firstObject.translation = @"note";
        NSArray<SGKaraokeLine *> *result = SGTimingApply(refresh, clocks, 4000);
        CHECK(result.count == 2 && result.firstObject.timing == SGKaraokeTimingWords);
        CHECK(result.firstObject.start == ([fixture[0] isEqual:@"en"] ? 380 : 400));
        CHECK(result.firstObject.end <= 440 && result.lastObject.start >= 3380 && result.lastObject.end <= 4000);
        CHECK([result.firstObject.translation isEqual:@"note"] && lines.firstObject.start == 0);
        for (int t = 0; t < 200; t++) emissions[t][2] = -15;
        CHECK(![text align:[NSData dataWithBytes:emissions length:sizeof(emissions)] durationMs:4000 cancelled:^BOOL{ return NO; }]);
        CHECK(![text align:[NSMutableData dataWithLength:sizeof(emissions)] durationMs:4000 cancelled:^BOOL{ return NO; }]);
    }
}

static void framing(void) {
    NSMutableData *audio = [NSMutableData dataWithLength:384080 * sizeof(float)];
    float *pcm = audio.mutableBytes;
    for (int i = 0; i < 384080; i++) pcm[i] = i % 2 ? 5 : 1;
    MLMultiArray *rows = SGTimingRows(pcm, 384080);
    CHECK([rows.shape isEqual:@[@1,@5,@24,@3216]]);
    CHECK([rows[@[@0,@0,@0,@0]] floatValue] == -1 && [rows[@[@0,@4,@23,@3215]] floatValue] == 1);
    CHECK([rows[@[@0,@3,@1,@1]] floatValue] == -1);
    CHECK(NSEqualRanges(SGTimingFrameRange(0, 2500), NSMakeRange(0,1100)));
    CHECK(NSEqualRanges(SGTimingFrameRange(1, 2500), NSMakeRange(100,1000)));
    CHECK(NSEqualRanges(SGTimingFrameRange(2, 2500), NSMakeRange(100,400)));
}

static void caching(void) {
    NSURL *folder = [SGLyricsTimingModels().folder URLByAppendingPathComponent:@"Cache"];
    SGTimingCache *cache = [[SGTimingCache alloc] initWithDirectory:folder byteLimit:16];
    NSArray *source = SGKaraokeStaticLines(@[@"a"]);
    NSString *digest = [[SGTimingText alloc] initWithLines:source].digest;
    NSString *changed = [[SGTimingText alloc] initWithLines:SGKaraokeStaticLines(@[@"b"])].digest;
    SGTimingClock clock = {100,230};
    NSData *clocks = [NSData dataWithBytes:&clock length:sizeof(clock)];
    CHECK([cache save:@"a" digest:digest clocks:clocks]);
    CHECK(![cache load:@"a" digest:changed]);
    CHECK([cache save:@"b" digest:digest clocks:clocks]);
    SGKaraokeLine *line = SGTimingApply(source, [cache load:@"a" digest:digest], 500).firstObject;
    CHECK(line.start == 100 && line.words.firstObject.end == 230);
    CHECK([cache save:@"c" digest:digest clocks:clocks]);
    CHECK([cache load:@"a" digest:digest] && ![cache load:@"b" digest:digest]);
    CHECK([cache bytesClearing:YES] == 0 && ![cache load:@"c" digest:digest]);
}

static void capture(void) {
    float samples[9600];
    for (int i = 0; i < 9600; i++) samples[i] = 0.5;
    for (NSNumber *rate in @[@44100,@48000,@88200,@96000]) {
        SGTimingCapture *song = [[SGTimingCapture alloc] initWithDuration:1];
        CHECK(song.coverage == 0);
        [song drainTo:SGTimingWritePosition() seconds:0 playing:YES];
        for (int i = 1; i <= 10; i++) {
            SGTimingPush(samples, rate.intValue / 10, rate.intValue);
            [song drainTo:SGTimingWritePosition() seconds:i / 10.0 playing:YES];
        }
        NSData *pcm = song.completedPCM;
        CHECK(pcm.length == 64000 && fabs(((float *)pcm.bytes)[15999] - 0.5) < 0.001);
    }
    SGTimingCapture *song = [[SGTimingCapture alloc] initWithDuration:30];
    [song drainTo:SGTimingWritePosition() seconds:0 playing:YES];
    SGTimingPush(samples, 4800, 48000);
    [song drainTo:SGTimingWritePosition() seconds:12 playing:YES];
    CHECK(song.coverage == 0);
    SGTimingPush(samples, 4800, 48000);
    [song drainTo:SGTimingWritePosition() seconds:12.1 playing:NO];
    CHECK(song.coverage == 0 && !song.completedPCM);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2 || !getenv("CFFIXED_USER_HOME")) return 2;
        models(@(argv[1]));
        alignment();
        japaneseCompounds();
        framing();
        caching();
        capture();
        if (!failures) puts("PASS AI lyrics timing");
        return failures ? 1 : 0;
    }
}
