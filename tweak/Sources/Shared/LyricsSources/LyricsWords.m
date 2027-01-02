#import "Core/SGCore.h"
#import "LyricsWords.h"
#import "LyricsWalk.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LocalFiles/LocalLyrics.h"

// The walk owns the winning sheet. A fill may only replace words in that exact answer.
@interface SGWordFill : NSObject
@property (nonatomic, copy) NSString *track, *pending;
@property (nonatomic, strong) SGLyricsResult *result;
@property (nonatomic, strong) SGLyricsQuery *query;
@property (nonatomic, strong) SGLyricsWalk *walk;
@property (nonatomic, strong) SGLyricsPinStamp *generation;
@property (nonatomic, strong) SGLyricsRequestContext *request;
@property (nonatomic, copy) NSArray<NSString *> *order;
@property (nonatomic) NSUInteger index;
@property (nonatomic) BOOL unsure;
@property (nonatomic) BOOL clean;   // from Spotify's words alone (SGLyricsSpotifyCleanWords)
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *waiting;
@end

@implementation SGWordFill
@end

static NSMutableDictionary<NSString *, SGWordFill *> *sg_fills;

void SGLyricsUseWords(NSString *track, SGLyricsResult *result) {
    BOOL on = SGFlag(SGKeyLyricsFillWords, YES);
    NSArray *before = result.karaokeLines;
    NSArray *lines = SGLyricsSelectWords(before, on);
    if (lines != before) {
        result.karaokeLines = lines;
        // Disk records store a single sheet; its page is always derived from those lines.
        if (!result.sourceTexts && result.texts.count && ![result.pageSource isEqual:SGImportedLRCKey]) {
            NSArray *starts, *texts;
            SGLyricsPageLines(lines, &starts, &texts);
            result.sourceTexts = on ? result.texts : texts;
            result.filledTexts = on ? texts : result.texts;
        }
    }
    if (result.sourceTexts) result.texts = on ? result.filledTexts : result.sourceTexts;
    if (before != lines) SGKaraokeTakeWords(track, before, result, NO);
}

static void endFill(SGWordFill *fill) {
    if (sg_fills[fill.track] != fill) return;
    [sg_fills removeObjectForKey:fill.track];
    [fill.request cancelRequests];
    SGLyricsWalk *walk = fill.walk;
    if (walk.finished && walk.settled && walk.inFlight.count && !walk.recoveryInFlight)
        SGLyricsCancelInvocations(walk);
    // A pin change retires the walk before advancing its delivery generation.
    for (dispatch_block_t done in fill.waiting) dispatch_async(dispatch_get_main_queue(), done);
    [fill.waiting removeAllObjects];
}

void SGLyricsCancelWords(NSString *track) {
    SGWordFill *fill = sg_fills[track];
    if (fill) endFill(fill);
}

static BOOL wanted(SGWordFill *fill) {
    return sg_fills[fill.track] == fill && SGLyricsKeptAnswer(fill.track) == fill.result &&
        [fill.generation isEqual:SGLyricsPinGeneration(fill.track)] && SGFlag(SGKeyLyricsFillWords, YES) &&
        SGLyricsEnabled() && (fill.clean || [fill.order isEqual:SGLyricsOrder()]) && !SGLyricsRemotePathBlocked() && SGLyricsMayStartRequest();
}

static void finishFill(SGWordFill *fill) {
    static const NSTimeInterval retrySeconds = 24 * 60 * 60;
    fill.result.starsAskAgain = [NSDate dateWithTimeIntervalSinceNow:fill.unsure ? retrySeconds : SGLyricsRefreshSeconds];
    SGKaraokeTakeWords(fill.track, fill.result.karaokeLines, fill.result, YES);
    endFill(fill);
}

static void nextSource(SGWordFill *fill);

static void takeReply(SGWordFill *fill, SGLyricsResult *reply, BOOL failed) {
    if (!wanted(fill)) { endFill(fill); return; }
    fill.unsure |= failed;
    NSArray *from = reply.karaokeLines;
    if (!from.count && reply.texts.count)
        from = reply.synced ? SGKaraokeEstimatedLines(reply.starts, reply.texts) : SGKaraokeStaticLines(reply.texts);
    if (!from.count || reply.doubtful) { nextSource(fill); return; }
    SGLyricsResult *result = fill.result;
    NSArray *lines = result.karaokeLines, *texts = result.texts, *starts = result.starts;
    BOOL ownPage = [result.pageSource isEqual:SGImportedLRCKey];
    SGLyricsMatchWords(lines, from, ownPage ? nil : texts, starts, ^(NSArray *full, NSArray *page) {
        if (!wanted(fill)) { endFill(fill); return; }
        // Their lost spaces were put back meanwhile.
        if (result.karaokeLines != lines) { takeReply(fill, reply, failed); return; }
        if (!ownPage && (page != texts || (full != lines && texts))) {
            if (!result.sourceTexts) result.sourceTexts = texts;
            result.texts = result.filledTexts = page;
        }
        if (full != lines) {
            result.karaokeLines = full;
            SGKaraokeTakeWords(fill.track, lines, result, NO);
            if (!wanted(fill)) { endFill(fill); return; }
        }
        if (SGLyricsStarred(full, page)) nextSource(fill);
        else finishFill(fill);
    });
}

void SGLyricsWordReply(NSString *track, NSString *key, SGLyricsResult *reply, BOOL failed) {
    SGWordFill *fill = sg_fills[track];
    if (![fill.pending isEqual:key]) return;
    fill.pending = nil;
    takeReply(fill, reply, failed);
}

static void nextSource(SGWordFill *fill) {
    if (!wanted(fill)) { endFill(fill); return; }
    SGLyricsWalk *walk = fill.walk;
    while (fill.index < fill.order.count) {
        NSString *key = fill.order[fill.index++];
        SGLyricsProvider *provider = SGLyricsProviderFor(key);
        if ([key isEqual:SGImportedLRCKey]) continue;
        BOOL own = [key isEqual:fill.result.lineSource] || [key isEqual:fill.result.sourceChoice] ||
            [provider.name isEqual:fill.result.provider] ||
            [fill.result.provider hasSuffix:[@" + " stringByAppendingString:provider.name ?: @""]];
        if (own) {
            if (![key isEqual:@"lrclib"]) continue;
            provider = SGLyricsProvider.new;
            provider.key = key;
            provider.needsName = YES;
            provider.ask = SGLrcLibCopiesAsk;
        }
        BOOL pending = NO;
        id known = own ? nil : walk.answers[key] ?: SGLyricsWordOffer(fill.track, key, &pending);
        if (known) {
            if (known == NSNull.null) continue;
            takeReply(fill, known, NO);
            return;
        }
        if (!own && (pending || [walk.inFlight containsObject:key])) {
            fill.pending = key;
            return;
        }
        if (!own && ([walk.confirmedMisses containsObject:key] || walk.doubtfulReplies[key])) continue;
        if ([walk.failures containsObject:key] || (provider.needsName && !(fill.query.title.length && fill.query.artist.length))) {
            fill.unsure = YES;
            continue;
        }
        // A cached adapter may answer inline, advancing the fill before invoke returns.
        __block BOOL completed = NO;
        SGLyricsRequestContext *request = SGLyricsInvoke(provider, fill.query, ^BOOL { return wanted(fill); },
            ^(SGLyricsResult *answer, BOOL failed) {
                completed = YES;
                fill.request = nil;
                takeReply(fill, answer, failed);
            });
        if (!completed) fill.request = request;
        return;
    }
    finishFill(fill);
}

BOOL SGLyricsNeedsWords(SGLyricsResult *result) {
    return result && !result.instrumental && !result.karaokeLines.firstObject.fileOwned &&
        ![result.lineSource isEqual:SGImportedLRCKey] && ![result.sourceChoice isEqual:SGImportedLRCKey] &&
        result.starsAskAgain.timeIntervalSinceNow <= 0 && SGFlag(SGKeyLyricsFillWords, YES) &&
        SGLyricsStarred(result.karaokeLines, [result.pageSource isEqual:SGImportedLRCKey] ? nil : result.texts);
}

void SGLyricsFillWords(NSString *track, SGLyricsResult *result, SGLyricsWalk *walk) {
    if ((result.provisional && !walk.finished) || sg_fills[track].result == result || !SGLyricsNeedsWords(result) ||
        !SGLyricsEnabled() || !SGLyricsMayStartRequest() || SGLyricsRemotePathBlocked()) return;
    SGLyricsCancelWords(track);
    SGWordFill *fill = SGWordFill.new;
    fill.track = track;
    fill.result = result;
    fill.walk = walk;
    fill.query = SGLyricsQueryFor(track);
    if (!fill.query.title.length) fill.query.title = walk.query.title;
    if (!fill.query.artist.length) fill.query.artist = walk.query.artist;
    if (!fill.query.album.length) fill.query.album = walk.query.album;
    if (!fill.query.seconds) fill.query.seconds = walk.query.seconds;
    fill.order = SGLyricsOrder();
    fill.generation = SGLyricsPinGeneration(track);
    fill.waiting = [NSMutableArray array];
    if (!sg_fills) sg_fills = [NSMutableDictionary dictionary];
    sg_fills[track] = fill;
    SGLyricsResult *spotify = SGLyricsSpotifyCleanWords(track);
    if (spotify) {
        fill.order = @[];
        fill.clean = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ takeReply(fill, spotify, NO); });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ nextSource(fill); });
}

BOOL SGLyricsTakeClean(NSString *trackID, SGLyricsResult *result) {
    SGLyricsResult *clean = result.clean;
    NSArray<SGKaraokeLine *> *shown = result.karaokeLines;
    NSArray<SGKaraokeLine *> *given = SGLyricsSelectWords(shown, NO);
    NSArray<SGKaraokeLine *> *filled = SGLyricsSelectWords(shown, YES);
    NSArray<NSString *> *texts = result.sourceTexts ?: result.texts;
    SGWordFill *fill = sg_fills[trackID];
    BOOL filling = fill.result == result && !fill.clean;   // from the other sources, which can have the strong word
    BOOL hasFilled = filled != given || result.filledTexts != nil;
    BOOL refill = !clean && (filling || hasFilled) && SGLyricsSpotifyCleanWords(trackID)
        && (filling || SGLyricsStrongWords(SGLyricsTextsOf(filled)) > SGLyricsStrongWords(SGLyricsTextsOf(given))
            || SGLyricsStrongWords(result.filledTexts) > SGLyricsStrongWords(texts));
    if (!clean && !refill) return NO;
    result.karaokeLines = clean ? clean.karaokeLines : given;
    result.texts = clean ? clean.texts : texts;
    if (clean) {
        result.starts = clean.starts;
        result.wordSets = clean.wordSets;
    }
    result.clean = nil;
    result.sourceTexts = result.filledTexts = nil;
    result.starsAskAgain = nil;
    if (result.karaokeLines != shown) SGKaraokeTakeWords(trackID, shown, result, NO);
    SGKaraokeTakeWords(trackID, result.karaokeLines, result, YES);
    if (fill.result == result) endFill(fill);
    return YES;
}

void SGLyricsWaitForWords(NSString *track, SGLyricsResult *result, NSTimeInterval seconds, dispatch_block_t done) {
    SGWordFill *fill = sg_fills[track];
    if (!result || fill.result != result || result.offlineCopy || seconds <= 0 ||
        !SGLyricsMaskedWords(result.texts) || !wanted(fill)) {
        done();
        return;
    }
    __block dispatch_block_t waiting = done;
    dispatch_block_t once = ^{
        dispatch_block_t deliver = waiting;
        waiting = nil;
        if (deliver) deliver();
    };
    [fill.waiting addObject:once];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), once);
}

// Cross-source translation fill: a sheet with no (or too little) Chinese translation borrows
// one from Luoyue, NetEase, QQ Music and KuGou, in that order, each filling what the ones
// before it left. The sheet shows first; borrowed lines replace it in place as they land.
// Donors are asked in preference order rather than raced, so a faster low-preference source
// never beats a better one to the sheet; a donor already answered by the walk is reused.

@interface SGTranslationFill : NSObject
@property (nonatomic, copy) NSString *track;
@property (nonatomic, strong) SGLyricsResult *result;
@property (nonatomic, strong) SGLyricsQuery *query;
@property (nonatomic, strong) SGLyricsWalk *walk;
@property (nonatomic, strong) SGLyricsPinStamp *generation;
@property (nonatomic, strong) SGLyricsRequestContext *request;
@property (nonatomic, copy) NSArray<NSString *> *order;
@property (nonatomic) NSUInteger index, waits;
@property (nonatomic, copy) NSString *waitingKey;
@property (nonatomic) BOOL unsure, applied;
@end

@implementation SGTranslationFill
@end

static NSMutableDictionary<NSString *, SGTranslationFill *> *sg_translationFills;
static NSArray<NSString *> *const kTranslationDonors = @[@"luoyue", @"netease", @"qqmusic", @"kugou"];

static NSArray<NSString *> *validatedDonorOrder(id raw) {
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    if ([raw isKindOfClass:NSArray.class]) for (id value in raw) {
        if ([value isKindOfClass:NSString.class] && [kTranslationDonors containsObject:value] &&
            ![order containsObject:value]) [order addObject:value];
    }
    for (NSString *key in kTranslationDonors) if (![order containsObject:key]) [order addObject:key];
    return order;
}

NSArray<NSString *> *SGLyricsTranslationDonorOrder(void) {
    return validatedDonorOrder([NSUserDefaults.standardUserDefaults objectForKey:SGKeyLyricsFillTranslationOrder]);
}

void SGLyricsSetTranslationDonorOrder(NSArray<NSString *> *order) {
    [NSUserDefaults.standardUserDefaults setObject:validatedDonorOrder(order) forKey:SGKeyLyricsFillTranslationOrder];
}

static BOOL chineseWanted(void) {
    NSString *language = SGLyricsTranslationLanguage();
    return !language.length || [language hasPrefix:@"zh"];
}

static BOOL vocalLine(SGKaraokeLine *line) {
    NSString *text = SGKaraokeLineText(line);
    return text.length && ![text isEqualToString:@"♪"];
}

// Share of sung lines carrying a translation the current language choice keeps.
static double translationCoverage(NSArray<SGKaraokeLine *> *lines) {
    NSUInteger sung = 0, translated = 0;
    for (SGKaraokeLine *line in lines) {
        if (!vocalLine(line)) continue;
        sung++;
        if (line.translation.length && !line.translationMade) translated++;
    }
    return sung ? (double)translated / sung : 1;
}

BOOL SGLyricsNeedsTranslation(SGLyricsResult *result) {
    return result && !result.instrumental && result.karaokeLines.count &&
        !result.karaokeLines.firstObject.fileOwned &&
        ![result.lineSource isEqual:SGImportedLRCKey] && ![result.sourceChoice isEqual:SGImportedLRCKey] &&
        result.translationAskAgain.timeIntervalSinceNow <= 0 && chineseWanted() &&
        translationCoverage(result.karaokeLines) < 0.5;
}

static BOOL translationWanted(SGTranslationFill *fill) {
    return sg_translationFills[fill.track] == fill && SGLyricsKeptAnswer(fill.track) == fill.result &&
        [fill.generation isEqual:SGLyricsPinGeneration(fill.track)] && chineseWanted() &&
        SGFlag(SGKeyLyricsFillTranslation, YES) && [fill.order isEqual:SGLyricsTranslationDonorOrder()] &&
        SGLyricsEnabled() && !SGLyricsRemotePathBlocked() && SGLyricsMayStartRequest();
}

static void endTranslationFill(SGTranslationFill *fill) {
    if (sg_translationFills[fill.track] != fill) return;
    [sg_translationFills removeObjectForKey:fill.track];
    [fill.request cancelRequests];
    // Borrowed lines are already on the sheet; this only writes them to the store, and
    // holds off asking again for a sheet no donor could translate.
    fill.result.translationAskAgain = [NSDate dateWithTimeIntervalSinceNow:
        fill.applied || !fill.unsure ? SGLyricsRefreshSeconds : 24 * 60 * 60];
    SGKaraokeTakeTranslations(fill.track, fill.result.karaokeLines, fill.result, YES);
}

void SGLyricsCancelTranslationFill(NSString *track) {
    SGTranslationFill *fill = sg_translationFills[track];
    if (fill) endTranslationFill(fill);
}

// Letters and digits alone, lowercased: punctuation, spacing and case never decide a match.
static NSString *bareText(NSString *text) {
    NSMutableString *bare = [NSMutableString stringWithCapacity:text.length];
    NSCharacterSet *keep = NSCharacterSet.alphanumericCharacterSet;
    NSString *lower = text.lowercaseString;
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar c = [lower characterAtIndex:i];
        if ([keep characterIsMember:c]) [bare appendFormat:@"%C", c];
    }
    return bare;
}

// Longest-common-subsequence share of the longer text; line texts are short.
static double textSimilarity(NSString *a, NSString *b) {
    if (!a.length || !b.length) return 0;
    if ([a isEqualToString:b]) return 1;
    NSUInteger n = a.length, m = b.length;
    if (n > 400 || m > 400) return [a containsString:b] || [b containsString:a] ? 0.8 : 0;
    NSMutableData *rows = [NSMutableData dataWithLength:(m + 1) * sizeof(NSUInteger) * 2];
    NSUInteger *above = rows.mutableBytes, *here = above + m + 1;
    for (NSUInteger i = 1; i <= n; i++) {
        here[0] = 0;
        unichar ca = [a characterAtIndex:i - 1];
        for (NSUInteger j = 1; j <= m; j++)
            here[j] = ca == [b characterAtIndex:j - 1] ? above[j - 1] + 1 : MAX(above[j], here[j - 1]);
        NSUInteger *swap = above; above = here; here = swap;
    }
    return (double)above[m] / MAX(n, m);
}

// How well donor lines [j, j+donorCount) say recipient lines [i, i+oursCount), or -1 for no
// match: the words must mostly agree, and lines far apart in time only match word for word.
static double groupScore(NSArray<NSString *> *ours, NSArray<NSNumber *> *ourStarts,
                         NSArray<NSString *> *theirs, NSArray<NSNumber *> *theirStarts,
                         NSUInteger i, NSUInteger oursCount, NSUInteger j, NSUInteger donorCount) {
    NSMutableString *a = [NSMutableString string], *b = [NSMutableString string];
    for (NSUInteger k = 0; k < oursCount; k++) [a appendString:ours[i + k]];
    for (NSUInteger k = 0; k < donorCount; k++) [b appendString:theirs[j + k]];
    double similarity = textSimilarity(a, b);
    if (similarity < 0.6) return -1;
    NSInteger drift = labs(ourStarts[i].integerValue - theirStarts[j].integerValue);
    if (drift > 2500 && similarity < 0.95) return -1;
    return similarity - MIN(drift, 10000) / 20000.0;
}

static NSString *joinedTexts(NSArray<NSString *> *texts) {
    NSMutableString *joined = [NSMutableString string];
    for (NSString *text in texts) {
        if (!text.length) continue;
        if (joined.length) {
            unichar last = [joined characterAtIndex:joined.length - 1];
            unichar first = [text characterAtIndex:0];
            BOOL flush = (last >= 0x2E80 && last <= 0x9FFF) || (first >= 0x2E80 && first <= 0x9FFF);
            if (!flush) [joined appendString:@" "];
        }
        [joined appendString:text];
    }
    return joined.length ? joined : nil;
}

// Graft one donor sheet's translations (and pronunciations, where ours has none) onto copies
// of our lines. The two sheets are aligned by their own words and times with a small DP that
// allows one donor line over two of ours (its translation rides the first) and two donor
// lines over one of ours (their translations join); unmatched lines stay untranslated.
static NSArray<SGKaraokeLine *> *graftedLines(NSArray<SGKaraokeLine *> *lines, NSArray<SGKaraokeLine *> *donor) {
    NSMutableArray<NSNumber *> *ourIndex = [NSMutableArray array], *donorIndex = [NSMutableArray array];
    NSMutableArray<NSString *> *ours = [NSMutableArray array], *theirs = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ourStarts = [NSMutableArray array], *theirStarts = [NSMutableArray array];
    for (NSUInteger i = 0; i < lines.count; i++) {
        if (!vocalLine(lines[i])) continue;
        [ourIndex addObject:@(i)];
        [ours addObject:bareText(SGKaraokeLineText(lines[i]))];
        [ourStarts addObject:@(lines[i].start)];
    }
    for (NSUInteger j = 0; j < donor.count; j++) {
        if (!vocalLine(donor[j]) || (!donor[j].translation.length && !donor[j].pronunciation)) continue;
        [donorIndex addObject:@(j)];
        [theirs addObject:bareText(SGKaraokeLineText(donor[j]))];
        [theirStarts addObject:@(donor[j].start)];
    }
    NSUInteger n = ours.count, m = theirs.count;
    if (!n || !m) return lines;
    // score[i][j]: best total aligning ours[i:] with theirs[j:]; step records the move taken.
    NSMutableData *scores = [NSMutableData dataWithLength:(n + 1) * (m + 1) * sizeof(double)];
    NSMutableData *steps = [NSMutableData dataWithLength:(n + 1) * (m + 1)];
    double *score = scores.mutableBytes;
    uint8_t *step = steps.mutableBytes;
    for (NSInteger i = (NSInteger)n; i >= 0; i--) {
        for (NSInteger j = (NSInteger)m; j >= 0; j--) {
            if (i == (NSInteger)n && j == (NSInteger)m) continue;
            double best = -1e9;
            uint8_t move = 0;
            if (i < (NSInteger)n) {   // our line goes untranslated
                double value = score[(i + 1) * (m + 1) + j] - 0.01;
                if (value > best) { best = value; move = 1; }
            }
            if (j < (NSInteger)m) {   // donor line unused
                double value = score[i * (m + 1) + j + 1] - 0.01;
                if (value > best) { best = value; move = 2; }
            }
            const struct { NSUInteger ours, theirs; uint8_t move; } groups[] = {{1, 1, 3}, {2, 1, 4}, {1, 2, 5}};
            for (NSUInteger g = 0; g < 3; g++) {
                NSUInteger oc = groups[g].ours, dc = groups[g].theirs;
                if (i + (NSInteger)oc > (NSInteger)n || j + (NSInteger)dc > (NSInteger)m) continue;
                double match = groupScore(ours, ourStarts, theirs, theirStarts, i, oc, j, dc);
                if (match < 0) continue;
                double value = match + score[(i + oc) * (m + 1) + j + dc];
                if (value > best) { best = value; move = groups[g].move; }
            }
            score[i * (m + 1) + j] = best;
            step[i * (m + 1) + j] = move;
        }
    }
    NSMutableArray *grafted = nil;
    NSUInteger i = 0, j = 0;
    while (i < n || j < m) {
        uint8_t move = step[i * (m + 1) + j];
        if (move == 1) { i++; continue; }
        if (move == 2 || !move) { j++; continue; }
        NSUInteger oc = move == 4 ? 2 : 1, dc = move == 5 ? 2 : 1;
        NSUInteger at = ourIndex[i].unsignedIntegerValue;
        SGKaraokeLine *line = (grafted ?: lines)[at];
        if (!line.translation.length) {
            NSMutableArray<NSString *> *translations = [NSMutableArray array];
            NSMutableArray<NSString *> *spoken = [NSMutableArray array];
            NSString *tag = nil;
            for (NSUInteger k = 0; k < dc; k++) {
                SGKaraokeLine *from = donor[donorIndex[j + k].unsignedIntegerValue];
                if (from.translation.length) {
                    [translations addObject:from.translation];
                    tag = tag ?: from.translationLanguage;
                }
                if (from.pronunciation) [spoken addObject:SGKaraokeLineText(from.pronunciation)];
            }
            NSString *translation = joinedTexts(translations);
            NSString *pronunciation = line.pronunciation ? nil : joinedTexts(spoken);
            if (translation || pronunciation) {
                if (!grafted) grafted = [lines mutableCopy];
                SGKaraokeLine *copy = [line copy];
                if (translation) {
                    copy.translation = translation;
                    copy.translationLanguage = tag ?: @"zh";
                    copy.translationMade = NO;
                }
                if (pronunciation) copy.pronunciation = SGLyricsPronunciation(nil, pronunciation, copy) ?: copy.pronunciation;
                grafted[at] = copy;
            }
        }
        i += oc;
        j += dc;
    }
    return grafted ? [grafted copy] : lines;
}

static void nextDonor(SGTranslationFill *fill);

static void takeDonor(SGTranslationFill *fill, SGLyricsResult *reply, BOOL failed) {
    if (!translationWanted(fill)) { endTranslationFill(fill); return; }
    fill.unsure |= failed;
    NSArray *from = reply.karaokeLines;
    if (!from.count && reply.texts.count)
        from = reply.synced ? SGKaraokeEstimatedLines(reply.starts, reply.texts) : SGKaraokeStaticLines(reply.texts);
    if (from.count && !reply.doubtful) {
        NSArray *before = fill.result.karaokeLines;
        NSArray *grafted = graftedLines(before, from);
        if (grafted != before) {
            fill.result.karaokeLines = grafted;
            fill.applied = YES;
            SGKaraokeTakeTranslations(fill.track, before, fill.result, NO);
            if (!translationWanted(fill)) { endTranslationFill(fill); return; }
        }
    }
    if (translationCoverage(fill.result.karaokeLines) >= 0.8) { endTranslationFill(fill); return; }
    nextDonor(fill);
}

static void nextDonor(SGTranslationFill *fill) {
    if (!translationWanted(fill)) { endTranslationFill(fill); return; }
    SGLyricsWalk *walk = fill.walk;
    while (fill.index < fill.order.count) {
        NSString *key = fill.order[fill.index++];
        if (![fill.waitingKey isEqual:key]) { fill.waitingKey = key; fill.waits = 0; }
        BOOL own = [key isEqual:fill.result.lineSource] || [key isEqual:fill.result.sourceChoice];
        if (own) continue;
        id known = walk.answers[key];
        if (!known) {
            BOOL pending = NO;
            known = SGLyricsWordOffer(fill.track, key, &pending);
            if (!known && (pending || [walk.inFlight containsObject:key])) {
                // The walk is already asking this donor; wait for its answer instead of
                // asking twice, then fall through to asking ourselves.
                fill.index--;
                if (++fill.waits > 10) { fill.index++; continue; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ nextDonor(fill); });
                return;
            }
        }
        if (known) {
            if (known == NSNull.null) continue;
            takeDonor(fill, known, NO);
            return;
        }
        if ([walk.confirmedMisses containsObject:key] || walk.doubtfulReplies[key]) continue;
        SGLyricsProvider *provider = SGLyricsProviderFor(key);
        if (!provider || (provider.needsName && !(fill.query.title.length && fill.query.artist.length))) {
            fill.unsure = YES;
            continue;
        }
        __block BOOL completed = NO;
        SGLyricsRequestContext *request = SGLyricsInvoke(provider, fill.query, ^BOOL { return translationWanted(fill); },
            ^(SGLyricsResult *answer, BOOL failed) {
                completed = YES;
                fill.request = nil;
                takeDonor(fill, answer, failed);
            });
        if (!completed) fill.request = request;
        return;
    }
    endTranslationFill(fill);
}

void SGLyricsFillTranslation(NSString *track, SGLyricsResult *result, SGLyricsWalk *walk) {
    if ((result.provisional && walk && !walk.finished) || sg_translationFills[track].result == result ||
        !SGFlag(SGKeyLyricsFillTranslation, YES) || !SGLyricsNeedsTranslation(result) ||
        !SGLyricsEnabled() || !SGLyricsMayStartRequest() ||
        SGLyricsRemotePathBlocked()) return;
    SGLyricsCancelTranslationFill(track);
    SGTranslationFill *fill = SGTranslationFill.new;
    fill.track = track;
    fill.result = result;
    fill.walk = walk;
    fill.query = SGLyricsQueryFor(track);
    if (!fill.query.title.length) fill.query.title = walk.query.title;
    if (!fill.query.artist.length) fill.query.artist = walk.query.artist;
    if (!fill.query.album.length) fill.query.album = walk.query.album;
    if (!fill.query.seconds) fill.query.seconds = walk.query.seconds;
    fill.generation = SGLyricsPinGeneration(track);
    fill.order = SGLyricsTranslationDonorOrder();
    if (!sg_translationFills) sg_translationFills = [NSMutableDictionary dictionary];
    sg_translationFills[track] = fill;
    dispatch_async(dispatch_get_main_queue(), ^{ nextDonor(fill); });
}
