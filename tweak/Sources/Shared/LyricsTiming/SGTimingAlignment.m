#import "SGTimingEngine.h"
#import "Core/SGFileHash.h"
#import <unistd.h>

@implementation SGTimingText
- (instancetype)initWithLines:(NSArray<SGKaraokeLine *> *)lines {
    if (!(self = [super init])) return nil;
    NSMutableString *text = [NSMutableString string];
    NSMutableArray *runs = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) {
        NSString *row = [SGKaraokeSourceText(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [text appendFormat:@"%@\n", row.precomposedStringWithCanonicalMapping];
        NSMutableArray *run = [NSMutableArray array];
        for (SGKaraokeWord *word in line.words) {
            if (!word.joined && run.count) {
                [runs addObject:[run copy]];
                [run removeAllObjects];
            }
            [run addObject:[word.text copy] ?: @""];
        }
        if (run.count) [runs addObject:[run copy]];
    }
    _runs = [runs copy];
    _digest = SGDataSHA256([text dataUsingEncoding:NSUTF8StringEncoding]);
    return self;
}
@end

static NSArray *timedWords(NSArray<SGKaraokeWord *> *words, const SGTimingClock *clocks) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:words.count];
    for (SGKaraokeWord *word in words) {
        SGKaraokeWord *copy = [SGKaraokeWord new];
        copy.text = word.text;
        copy.joined = word.joined;
        copy.start = clocks->start;
        copy.end = clocks->end;
        [result addObject:copy];
        clocks++;
    }
    return result;
}

NSArray<SGKaraokeLine *> *SGTimingApply(NSArray<SGKaraokeLine *> *lines, NSData *clocks, NSInteger duration) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:lines.count];
    const SGTimingClock *clock = clocks.bytes;
    NSUInteger remaining = clocks.length / sizeof(*clock);
    NSInteger last = 0;
    for (SGKaraokeLine *source in lines) {
        NSUInteger count = source.words.count;
        if (!count || count > remaining) return nil;
        for (NSUInteger i = 0; i < count; i++) {
            if (clock[i].start < last || clock[i].end <= clock[i].start || clock[i].end > duration) return nil;
            last = clock[i].end;
        }
        SGKaraokeLine *line = [source copy];
        line.timing = SGKaraokeTimingWords;
        line.start = clock->start;
        line.end = last;
        line.words = timedWords(source.words, clock);
        if (source.sourceWords.count == count)
            line.sourceWords = source.sourceWords == source.words ? line.words : timedWords(source.sourceWords, clock);
        if (source.filledWords.count == count)
            line.filledWords = source.filledWords == source.words ? line.words : timedWords(source.filledWords, clock);
        if (source.pronunciation.words.count == count) {
            line.pronunciation = [source.pronunciation copy];
            line.pronunciation.start = line.start;
            line.pronunciation.end = line.end;
            line.pronunciation.timing = line.timing;
            line.pronunciation.words = timedWords(source.pronunciation.words, clock);
        }
        [result addObject:line];
        clock += count;
        remaining -= count;
    }
    return !remaining && result.count && SGKaraokeRepairClocks(result, duration) ? result : nil;
}

static NSString *normalize(NSString *word, NSDictionary *kana) {
    NSString *plain = word.precomposedStringWithCanonicalMapping;
    if (!kana) return plain;
    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = 0; i < plain.length;) {
        NSString *pair = i + 1 < plain.length ? kana[@"halfkana"][[plain substringWithRange:NSMakeRange(i, 2)]] : nil;
        NSString *c = [plain substringWithRange:NSMakeRange(i, 1)];
        [result appendString:pair ?: kana[@"halfkana"][c] ?: kana[@"itaiji"][@([plain characterAtIndex:i]).stringValue] ?: c];
        i += pair ? 2 : 1;
    }
    return result;
}

static NSDictionary *readings(NSString *kanwa, NSSet *initials, NSUInteger *longest) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    __block NSUInteger maxLength = 0;
    [kanwa enumerateLinesUsingBlock:^(NSString *row, BOOL *stop) {
        @autoreleasepool {
            if (!row.length || ![initials containsObject:@([row characterAtIndex:0])]) return;
            NSRange tab = [row rangeOfString:@"\t"];
            if (!tab.location || tab.location == NSNotFound || NSMaxRange(tab) == row.length) return;
            NSString *key = [row substringToIndex:tab.location];
            if (!result[key]) result[key] = [row substringFromIndex:NSMaxRange(tab)];
            maxLength = MAX(maxLength, key.length);
        }
    }];
    *longest = maxLength;
    return result;
}

typedef struct {
    int column, word, lastWord;
    BOOL boundary;
    float shift;
} SGTimingToken;

@implementation SGTimingTranscript {
    NSData *_sequence;
    NSInteger _words, _smooth;
    double _hopMs;
    float _star;
}
- (instancetype)initWithTables:(NSData *)json text:(SGTimingText *)snapshot language:(NSString *)language {
    if (!(self = [super init]) || !json.length || !snapshot.runs.count) return nil;
    NSDictionary *tables = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
    if (![tables isKindOfClass:NSDictionary.class] || ![tables[@"format"] isEqual:@1]) return nil;
    NSArray *vocab = tables[@"vocab"];
    NSDictionary *config = tables[@"config"];
    if (![vocab isKindOfClass:NSArray.class] || vocab.count <= 4 || ![tables[@"blank"] isEqual:@0] ||
        ![tables[@"delim"] isEqual:@4] || ![config isKindOfClass:NSDictionary.class] ||
        ![tables[@"lower"] isKindOfClass:NSArray.class] || ![tables[@"ps"] isKindOfClass:NSArray.class]) return nil;
    _hopMs = [tables[@"hop"] doubleValue] * 1000;
    _star = [config[@"star"] floatValue];
    _smooth = [config[@"smooth_k"] integerValue];
    if (_hopMs != SGTimingHop * 1000 / SGTimingHz || !(_star < 0) || _smooth < 1 || _smooth > SGTimingFrames) return nil;
    _vocabulary = vocab.count;
    _lower = tables[@"lower"];
    NSMutableDictionary *ids = [NSMutableDictionary dictionaryWithCapacity:vocab.count];
    NSSet *punctuation = [NSSet setWithArray:tables[@"ps"]];
    for (NSUInteger i = 5; i < vocab.count; i++) {
        if (![vocab[i] isKindOfClass:NSString.class]) return nil;
        if (![punctuation containsObject:@(i)]) ids[vocab[i]] = @(i);
    }
    for (NSArray *pair in _lower) {
        if (![pair isKindOfClass:NSArray.class] || pair.count != 2 ||
            [pair[0] unsignedIntegerValue] >= vocab.count || [pair[1] unsignedIntegerValue] >= vocab.count) return nil;
        ids[vocab[[pair[0] unsignedIntegerValue]]] = pair[1];
    }
    NSMutableCharacterSet *ignore = [NSMutableCharacterSet new];
    for (NSArray *range in tables[@"unicode"][@"ps"]) {
        if (range.count != 2) return nil;
        NSUInteger a = [range[0] unsignedIntegerValue], b = [range[1] unsignedIntegerValue];
        if (b < a || b > 0x10ffff) return nil;
        [ignore addCharactersInRange:NSMakeRange(a, b - a + 1)];
    }
    NSDictionary *kana = [language isEqual:@"ja"] ? tables[@"kakasi"] : nil;
    NSMutableArray<NSString *> *normalized = [NSMutableArray array];
    NSMutableSet *initials = [NSMutableSet set];
    for (NSArray<NSString *> *run in snapshot.runs) {
        for (NSString *word in run) {
            NSString *text = normalize(word, kana);
            if (!text) return nil;
            [normalized addObject:text];
            if (kana) for (NSUInteger i = 0; i < text.length; i++) [initials addObject:@([text characterAtIndex:i])];
        }
    }
    _words = normalized.count;
    NSUInteger longest = 0;
    NSDictionary *kanwa = kana ? readings(kana[@"kanwa"], initials, &longest) : nil;
    NSDictionary *shifts = tables[@"class_shift"];
    NSString *vowels = tables[@"class_vowels"][@"lat"];
    NSMutableOrderedSet *columns = [NSMutableOrderedSet orderedSetWithArray:@[@0, @4]];
    NSMutableArray *tokens = [NSMutableArray array];
    NSMutableData *sequence = [NSMutableData data];
    NSUInteger firstWord = 0;
    for (NSArray *run in snapshot.runs) @autoreleasepool {
        NSMutableString *text = [NSMutableString string];
        NSMutableData *indices = [NSMutableData data];
        for (NSUInteger w = firstWord; w < firstWord + run.count; w++) {
            [text appendString:normalized[w]];
            NSUInteger start = indices.length / sizeof(int);
            [indices setLength:text.length * sizeof(int)];
            int *owners = indices.mutableBytes;
            for (NSUInteger k = start; k < text.length; k++) owners[k] = (int)w;
        }
        firstWord += run.count;
        const int *owners = indices.bytes;
        int previous = -1;
        for (NSUInteger i = 0; i < text.length;) {
            NSString *glyph = nil;
            NSUInteger n = MIN(longest, text.length - i);
            for (; n; n--) {
                glyph = kanwa[[text substringWithRange:NSMakeRange(i, n)]];
                if (glyph) break;
            }
            if (!glyph) {
                NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:i];
                glyph = [text substringWithRange:range];
                n = range.length;
            }
            // A dictionary reading can span several joined display words. Partition the
            // matched source span across its kana without allowing a break inside the reading.
            BOOL first = owners[i] != previous;
            for (NSUInteger j = 0; j < glyph.length; j++) {
                unichar c = [glyph characterAtIndex:j];
                if ([ignore characterIsMember:c]) continue;
                NSString *letter = [glyph substringWithRange:NSMakeRange(j, 1)];
                NSNumber *token = ids[letter] ?: ids[letter.lowercaseString];
                if (!token) continue;
                [columns addObject:token];
                NSString *kind = [vowels containsString:letter.lowercaseString] ? @"/V" : @"/C";
                NSNumber *shift = shifts[[language ?: @"*" stringByAppendingString:kind]] ?: shifts[[@"*" stringByAppendingString:kind]];
                NSUInteger from = j * n / glyph.length, to = (j + 1) * n / glyph.length;
                int word = owners[i + from], lastWord = owners[i + MAX(from + 1, to) - 1];
                SGTimingToken entry = {(int)[columns indexOfObject:token], word, lastWord, first,
                    shift.floatValue * 1000 + [config[@"shift_ms"] floatValue]};
                [sequence appendBytes:&entry length:sizeof(entry)];
                [tokens addObject:token];
                first = NO;
                previous = lastWord;
            }
            i += n;
        }
    }
    if (!tokens.count) return nil;
    _sequence = sequence;
    _tokens = tokens;
    _columns = columns.array;
    return self;
}

// Even states are gaps. A space or an untranscribed passage can occupy a word boundary,
// but a repeated letter still needs a real CTC blank before its second occurrence.
- (NSData *)align:(NSData *)logProbs durationMs:(NSInteger)duration cancelled:(SGTimingCancelled)cancelled {
    NSInteger width = _columns.count, frames = logProbs.length / (sizeof(float) * width);
    NSInteger count = _tokens.count, states = count * 2 + 1, stride = (states + 3) / 4;
    if (frames < count || _words > duration || duration <= 0 || frames > SGTimingMaxSeconds * SGTimingHz / SGTimingHop ||
        frames * width * sizeof(float) != logProbs.length) return nil;
    const SGTimingToken *tokens = _sequence.bytes;
    const float *scores = logProbs.bytes;
    NSMutableData *work = [NSMutableData dataWithLength:(states * 2 + 2 * width) * sizeof(float) + stride];
    float *prev = work.mutableBytes, *next = prev + states, *smooth = next + states;
    float *mass = smooth + width;
    uint8_t *steps = (uint8_t *)(mass + width);
    for (NSInteger s = 1; s < states; s++) prev[s] = -INFINITY;
    FILE *trace = SGTimingScratch();
    if (!trace) return nil;
    BOOL valid = YES;
    for (NSInteger t = 0; t < frames; t++) {
        if (cancelled()) { valid = NO; break; }
        const float *row = scores + t * width;
        NSInteger left = MAX(0, t - _smooth / 2), right = MIN(frames, t + (_smooth + 1) / 2);
        for (NSInteger k = 0; k < width; k++) {
            float p = 0;
            for (NSInteger j = left; j < right; j++) p += expf(scores[j * width + k]);
            float probability = expf(row[k]);
            mass[k] += probability;
            smooth[k] = logf(fmaxf(FLT_MIN, (probability + p / (right - left)) * 0.5f));
        }
        memset(steps, 0, stride);
        for (NSInteger s = 0; s < states; s++) {
            NSInteger i = s / 2;
            int delta = 0;
            if (s && prev[s - 1] > prev[s]) delta = 1;
            if ((s & 1) && i && tokens[i].column != tokens[i - 1].column && prev[s - 2] > prev[s - delta]) delta = 2;
            float value = (s & 1) ? smooth[tokens[i].column] :
                (i == count || tokens[i].boundary) ? fmaxf(_star, fmaxf(smooth[0], smooth[1])) : smooth[0];
            next[s] = prev[s - delta] + value;
            steps[s / 4] |= delta << (2 * (s % 4));
        }
        if (fwrite(steps, 1, stride, trace) != (size_t)stride) { valid = NO; break; }
        float *swap = next; next = prev; prev = swap;
    }
    NSInteger state = states - 1;
    if (prev[state - 1] > prev[state]) state--;
    valid = valid && isfinite(prev[state]) && fflush(trace) == 0;
    NSMutableData *data = [NSMutableData dataWithLength:_words * sizeof(SGTimingClock)];
    SGTimingClock *clocks = data.mutableBytes;
    NSInteger supported = 0;
    float peak = -INFINITY;
    for (NSInteger t = frames - 1; valid && t >= 0; t--) {
        if (cancelled() || pread(fileno(trace), steps, stride, t * stride) != stride) { valid = NO; break; }
        int delta = (steps[state / 4] >> (2 * (state % 4))) & 3;
        if (state & 1) {
            SGTimingToken token = tokens[state / 2];
            SGTimingClock *clock = clocks + token.word;
            clock->start = (int32_t)llround(t * _hopMs + token.shift);
            if (!clock->end) clock->end = (int32_t)llround((t + 1) * _hopMs);
            peak = fmaxf(peak, scores[t * width + token.column]);
            if (delta) {
                if (token.lastWord > token.word) {
                    int span = token.lastWord - token.word + 1;
                    int32_t start = clock->start, length = clock->end - start;
                    for (int k = 0; k < span; k++) {
                        clock[k].start = start + (int64_t)length * k / span;
                        clock[k].end = start + (int64_t)length * (k + 1) / span;
                    }
                }
                // A plausible spike must rise above both chance and the track's own background.
                float floor = fmaxf(1.0f / _vocabulary, 0.01f);
                if (expf(peak) > fmaxf(floor, 2 * mass[token.column] / frames)) supported++;
                peak = -INFINITY;
            }
        }
        state -= delta;
    }
    fclose(trace);
    if (!valid || state || supported * 4 < count) return nil;
    // Reserve a positive interval even for punctuation-only or out-of-vocabulary words.
    NSInteger last = 0;
    for (NSInteger w = 0; w < _words; w++) {
        SGTimingClock *clock = clocks + w;
        NSInteger limit = duration - (_words - w - 1);
        if (!clock->end) {
            NSInteger nextWord = w + 1;
            while (nextWord < _words && !clocks[nextWord].end) nextWord++;
            NSInteger until = nextWord < _words ? clocks[nextWord].start : duration;
            clock->start = (int32_t)last;
            clock->end = (int32_t)(last + (until - last) / (nextWord - w));
        }
        clock->start = (int32_t)MIN(limit - 1, MAX(last, clock->start));
        clock->end = (int32_t)MIN(limit, MAX(clock->start + 1, clock->end));
        last = clock->end;
    }
    return [data copy];
}
@end
