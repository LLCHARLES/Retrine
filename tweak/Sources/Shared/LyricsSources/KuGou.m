// KuGou, word timing for the Mandarin, Cantonese and other Asian songs the rest only time by the line
// or not at all. Its KRC is NetEase's yrc in all but brackets and clock (SGLyricsPieceLines), packed:
// base64 of "krc1", then the zlib of the text XORed with a key KuGou's clients all carry. Searched by
// artist, title and length; the user uploads are left out, and a recording is only taken when its
// title, singer and length agree with the track's.
#import <zlib.h>
#import "Core/SGCore.h"
#import "LyricsSources.h"

static NSString *const kSearch = @"https://krcs.kugou.com/search";
static NSString *const kDownload = @"https://lyrics.kugou.com/download";
static const NSInteger kLengthSlackMs = 8000;
static const NSUInteger kTriedSongs = 3;
// Lyrics take a few kilobytes; anything that unpacks past this is not lyrics, and is refused.
static const NSUInteger kMostBytes = 1 << 20;
static const uint8_t kKey[16] = {64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105};

// A download's content unpacked to its KRC text, nil for anything that is not KRC.
static NSString *krcText(NSString *content) {
    if (![content isKindOfClass:NSString.class] || content.length > 4 * ((kMostBytes + 2) / 3)) return nil;
    NSData *packed = [[NSData alloc] initWithBase64EncodedString:content options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (packed.length <= 4 || packed.length > kMostBytes || memcmp(packed.bytes, "krc1", 4) != 0) return nil;
    NSMutableData *zipped = [[packed subdataWithRange:NSMakeRange(4, packed.length - 4)] mutableCopy];
    uint8_t *bytes = zipped.mutableBytes;
    for (NSUInteger i = 0; i < zipped.length; i++) bytes[i] ^= kKey[i % sizeof kKey];
    NSMutableData *text = [NSMutableData dataWithLength:kMostBytes];
    uLongf length = kMostBytes;
    if (uncompress(text.mutableBytes, &length, bytes, zipped.length) != Z_OK) return nil;
    text.length = length;
    return [[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding];
}

NSArray<SGKaraokeLine *> *SGKuGouLines(NSString *content) {
    NSString *krc = krcText(content);
    return krc ? SGLyricsPieceLines(krc, YES) : nil;
}

// A KRC may carry a [language:…] tag: base64 JSON whose content entries hold one lyricContent row
// per timed line of the KRC, credits and all — type 1 the Chinese translation, type 0 how the line
// sounds (romanisation, or a Chinese spelling of a Korean line), each row in fragments that join
// into the row's text. "//" and an empty row mark a line with none. The rows are lined up with
// every timed row first, so a credit or a row with no sung pieces cannot shift the rest, and only
// then are those rows dropped, as SGLyricsPieceLines drops them. An entry whose rows do not count
// the KRC's timed lines is not trusted to line up and is left off.
static NSArray<SGKaraokeLine *> *linesWithLanguage(NSString *content) {
    NSString *krc = krcText(content);
    NSArray<SGKaraokeLine *> *lines = krc ? SGLyricsPieceLines(krc, YES) : nil;
    if (!lines) return nil;
    static NSRegularExpression *header;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:@"^\\[(-?\\d+),(-?\\d+)\\]" options:0 error:nil];
    });
    NSMutableArray *aligned = [NSMutableArray array];   // a line per timed row, NSNull where it sings nothing
    NSString *language = nil;
    for (NSString *row in [krc componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if ([row hasPrefix:@"[language:"] && [row hasSuffix:@"]"])
            language = [row substringWithRange:NSMakeRange(10, row.length - 11)];
        else if ([header firstMatchInString:row options:0 range:NSMakeRange(0, row.length)])
            [aligned addObject:SGLyricsPieceLines(row, YES).firstObject ?: NSNull.null];
    }
    NSMutableArray<SGKaraokeLine *> *kept = [NSMutableArray array];
    for (id line in aligned) if (line != NSNull.null) [kept addObject:line];
    if (!language.length || kept.count != lines.count) return lines;
    NSData *json = [[NSData alloc] initWithBase64EncodedString:language options:NSDataBase64DecodingIgnoreUnknownCharacters];
    id root = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    id entries = [root isKindOfClass:NSDictionary.class] ? root[@"content"] : nil;
    if (![entries isKindOfClass:NSArray.class]) return lines;
    // The translation KuGou ships is Chinese, so it is hung only when Chinese (or Any) is asked
    // for, and tagged with what was asked, as Luoyue tags its own. How a line sounds hangs either
    // way; it shows only with the Pronunciation switch on.
    NSString *lang = SGLyricsTranslationLanguage();
    NSString *tag = !lang.length || [lang hasPrefix:@"zh"] ? (lang.length ? lang : @"zh") : nil;
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        id type = entry[@"type"];
        NSArray *rows = entry[@"lyricContent"];
        if (![type isKindOfClass:NSNumber.class] || ![rows isKindOfClass:NSArray.class]) continue;
        if (rows.count != aligned.count) continue;
        BOOL spoken = [type integerValue] == 0;
        if (!spoken && [type integerValue] != 1) continue;
        if (!spoken && !tag) continue;
        for (NSUInteger i = 0; i < rows.count; i++) {
            if (aligned[i] == NSNull.null || ![rows[i] isKindOfClass:NSArray.class]) continue;
            NSMutableString *joined = [NSMutableString string];
            for (id fragment in rows[i]) if ([fragment isKindOfClass:NSString.class]) [joined appendString:fragment];
            NSString *text = [joined stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!text.length || [text isEqualToString:@"//"]) continue;
            // A copyright notice over the translation is not a sung line.
            if ([text containsString:@"文曲大模型"] || [text containsString:@"享有本翻译作品的著作权"]) continue;
            SGKaraokeLine *line = aligned[i];
            if (spoken) {
                SGKaraokeLine *pronunciation = SGLyricsPronunciation(nil, text, line);
                if (pronunciation) line.pronunciation = pronunciation;
            } else if (![text isEqualToString:SGKaraokeLineText(line)]) {
                line.translation = text;
                line.translationLanguage = tag;
            }
        }
    }
    return kept;
}

// KuGou writes its ids as strings and its lengths as numbers, but either may come as the other.
static NSString *stringIn(id value) {
    return [value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
}

static double msIn(NSDictionary *candidate) {
    if (!candidate[@"duration"]) return 0;   // unknown, not a malformed supplied duration
    double duration;
    return SGLyricsNumber(candidate[@"duration"], &duration) ? duration : -1;
}

static NSDictionary<NSString *, NSString *> *headers(void) {
    return @{@"User-Agent": SGLyricsBrowserAgent};
}

static void tryLyrics(SGLyricsRequestContext *context, NSArray *candidates, NSUInteger index, void (^done)(NSArray<SGKaraokeLine *> *)) {
    if (index >= candidates.count || index >= kTriedSongs) {
        done(nil);
        return;
    }
    NSDictionary *candidate = candidates[index];
    NSURL *url = SGLyricsURL(kDownload, @{@"ver": @"1", @"client": @"pc", @"id": stringIn(candidate[@"id"]),
                                          @"accesskey": stringIn(candidate[@"accesskey"]), @"fmt": @"krc", @"charset": @"utf8"});
    SGLyricsGetJSONTransformIn(context, url, headers(), ^id(id root) {
        id status = [root isKindOfClass:NSDictionary.class] ? root[@"status"] : nil;
        if (![status isEqual:@200]) return root && ![status isEqual:@404] ? NSNull.null : nil;
        id payload = root[@"content"];
        NSArray *lines = linesWithLanguage(payload);
        if (payload && payload != NSNull.null && ![payload isEqual:@""] && !lines) return NSNull.null;
        return lines;
    }, ^(id parsed) {
        if (parsed == NSNull.null) [context noteFailure:YES];
        NSArray<SGKaraokeLine *> *lines = parsed == NSNull.null ? nil : parsed;
        if (lines) {
            SGLog(@"kugou: %lu word timed lines", (unsigned long)lines.count);
            done(lines);
        } else {
            tryLyrics(context, candidates, index + 1, done);
        }
    });
}

static void search(SGLyricsRequestContext *context, NSString *keyword, NSString *title, NSString *lead, NSInteger ms,
                   void (^done)(NSArray *, BOOL, BOOL)) {
    NSMutableDictionary<NSString *, NSString *> *search = [@{@"ver": @"1", @"man": @"yes", @"client": @"mobi", @"hash": @"",
        @"album_audio_id": @"", @"keyword": [NSString stringWithFormat:@"%@ - %@", lead, keyword]} mutableCopy];
    if (ms > 0) search[@"duration"] = @(ms).stringValue;
    SGLyricsGetJSONTransformIn(context, SGLyricsURL(kSearch, search), headers(), ^id(id root) {
        id candidates = [root isKindOfClass:NSDictionary.class] ? root[@"candidates"] : nil;
        if (![candidates isKindOfClass:NSArray.class])
            return root && ![SGLyricsField(root, @"status") isEqual:@404] ? NSNull.null : nil;
        if (![candidates count]) return @{@"empty": @YES};
        __block BOOL unreadable = NO;
        NSArray *fitting = SGLyricsBestFirst(candidates, SGLyricsFitRead, ^SGLyricsFit(NSDictionary *candidate) {
            if (![candidate isKindOfClass:NSDictionary.class]) { unreadable = YES; return SGLyricsFitNone; }
            double duration = msIn(candidate);
            if ([candidate[@"product_from"] isEqual:@"ugc"] ||
                (ms > 0 && duration > 0 && fabs(duration - ms) > kLengthSlackMs)) return SGLyricsFitNone;
            NSString *song = stringIn(candidate[@"song"]), *singer = stringIn(candidate[@"singer"]);
            if (!stringIn(candidate[@"id"]).length || !stringIn(candidate[@"accesskey"]).length || duration < 0 ||
                !song.length || !singer.length) {
                unreadable = YES;
                return SGLyricsFitNone;
            }
            return SGLyricsRecordFit(@[song], @[singer], title, lead);
        }, ^NSInteger(NSDictionary *candidate) { return (NSInteger)llround(fabs(msIn(candidate) - ms)); });
        if (unreadable && !fitting.count) return nil;
        return @{@"fitting": fitting};
    }, ^(id parsed) {
        if (parsed == NSNull.null) [context noteFailure:YES];
        NSArray *fitting = SGLyricsField(parsed, @"fitting");
        done(fitting, [SGLyricsField(parsed, @"empty") boolValue], fitting != nil && !fitting.count);
    });
}

SGLyricsAsk SGKuGouAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGKuGouAsk(query, done); }); return; }
    NSString *title = [query.title copy], *lead = [SGLyricsLeadArtist(query.artist) copy];
    NSInteger ms = SGLyricsSecondsToMs(@(query.seconds));
    if (!SGLyricsBareTitle(query.title).length || !SGLyricsMatchKey(lead).length || ms < 0) { done(nil); return; }
    void (^use)(NSArray *, BOOL, BOOL) = ^(NSArray *fitting, BOOL empty, BOOL miss) {
        if (empty) query.requestContext.emptyNameSearch = SGKuGouAsk;
        if (miss && !query.requestContext.failed) query.requestContext.definiteMiss = YES;
        if (!fitting.count) SGLog(@"kugou: no matching recording");
        tryLyrics(query.requestContext, fitting, 0, ^(NSArray<SGKaraokeLine *> *lines) {
            if (!lines.count) {
                done(nil);
                return;
            }
            SGLyricsResult *result = [SGLyricsResult new];
            result.wordTimed = result.synced = YES;
            result.karaokeLines = lines;
            NSArray<NSNumber *> *starts;
            NSArray<NSString *> *texts;
            SGLyricsPageLines(lines, &starts, &texts);
            result.starts = starts;
            result.texts = texts;
            done(SGLyricsWithoutCredits(result, query.title, query.artist, NULL));
        });
    };
    search(query.requestContext, title, title, lead, ms, ^(NSArray *songs, BOOL empty, BOOL miss) {
        NSString *simplified = songs.count || query.requestContext.failed || query.requestContext.cancelled
            ? title : SGLyricsHansTitle(title);
        if ([simplified isEqual:title]) use(songs, empty, miss);
        else search(query.requestContext, simplified, title, lead, ms, ^(NSArray *retry, BOOL retryEmpty, BOOL retryMiss) {
            use(retry, empty && retryEmpty, (retryMiss && (empty || miss)) || (miss && retryEmpty));
        });
    });
};
