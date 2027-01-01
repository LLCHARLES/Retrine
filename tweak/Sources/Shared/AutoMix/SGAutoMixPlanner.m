#import "SGAutoMixPlanner.h"
#import "Shared/AdBlock/Protobuf.h"

// Spotify grid and band formats adapted from Oxify.
static NSData *band(NSData *packed) {
    const uint8_t *bytes = packed.bytes;
    NSMutableData *samples = [NSMutableData dataWithLength:packed.length * sizeof(float)];
    float *levels = samples.mutableBytes;
    NSUInteger count = 0;
    float peak = 0;
    for (NSUInteger i = 0; i < packed.length;) {
        uint64_t value = 0;
        for (unsigned shift = 0;; shift += 7) {
            if (i == packed.length || (shift == 63 && bytes[i] > 1)) return nil;
            uint8_t byte = bytes[i++];
            value |= (uint64_t)(byte & 127) << shift;
            if (!(byte & 128)) break;
        }
        levels[count++] = value;
        peak = fmaxf(peak, value);
    }
    if (peak) for (NSUInteger i = 0; i < count; ++i) levels[i] /= peak;
    samples.length = count * sizeof(float);
    return samples;
}

static NSData *waveform(NSData *data) {
    NSArray *fields = SGPBParse(data);
    NSData *low = band(SGPBFirst(fields, 3).payload);
    NSData *mid = band(SGPBFirst(fields, 4).payload);
    NSData *high = band(SGPBFirst(fields, 5).payload);
    if (!low || !mid || !high) return nil;
    NSUInteger count = MAX(MAX(low.length, mid.length), high.length) / sizeof(float);
    NSMutableData *wave = [NSMutableData dataWithLength:count * sizeof(SGAutoMixBands)];
    SGAutoMixBands *bins = wave.mutableBytes;
    BOOL audible = NO;
    for (NSUInteger i = 0; i < count; i++) {
        if (i < low.length / sizeof(float)) bins[i].bass = ((const float *)low.bytes)[i];
        if (i < mid.length / sizeof(float)) bins[i].mids = ((const float *)mid.bytes)[i];
        if (i < high.length / sizeof(float)) bins[i].highs = ((const float *)high.bytes)[i];
        if (bins[i].bass || bins[i].mids || bins[i].highs) audible = YES;
    }
    return audible ? wave : nil;
}

@implementation SGAutoMixGrid
+ (instancetype)decode:(NSDictionary<NSNumber *, NSData *> *)values {
    SGAutoMixGrid *grid = [self new];
    grid->_attributes = SGAutoMixDecodeAttributes(values[@(SGAutoMixAttributesKind)]);
    if (!grid->_attributes.bpm) return nil;
    NSArray *fields = SGPBParse(values[@(SGAutoMixGridKind)]);
    NSUInteger meter = SGPBFirst(fields, 1).varint ?: 4;
    if (meter < 2 || meter > SGAutoMixMaxMeter) return nil;
    NSMutableData *times = [NSMutableData data];
    NSUInteger phase = NSNotFound, count = 0;
    float previous = -1;
    for (SGPBField *field in fields) if (field.number == 2 && field.wire == 2) @autoreleasepool {
        NSArray *beat = SGPBParse(field.payload);
        SGPBField *position = SGPBFirst(beat, 1);
        if (!beat || (position && position.wire != 5)) return nil;
        float time = 0;
        [position.payload getBytes:&time length:sizeof time];
        if (!isfinite(time) || time < 0 || time <= previous) return nil;
        previous = time;
        if (SGPBFirst(beat, 3).varint == 1) {
            if (phase != NSNotFound && phase != count % meter) return nil;
            phase = count % meter;
        }
        [times appendBytes:&time length:sizeof time];
        count++;
    }
    if (phase == NSNotFound) phase = 0;
    if (count <= 2 * meter + phase) return nil;
    if (phase) [times replaceBytesInRange:NSMakeRange(0, phase * sizeof(float)) withBytes:NULL length:0];
    grid->_meter = meter;
    grid->_beats = times;
    grid->_wave = waveform(values[@(SGAutoMixWaveKind)]);
    return grid->_wave ? grid : nil;
}
@end

typedef struct {
    double at, missed;
    float lows, mids, level, voice, drive;
} Bar;

static NSData *barsFor(SGAutoMixSong song) {
    double duration = song.duration;
    SGAutoMixGrid *grid = song.grid;
    NSUInteger meter = grid.meter, samples = grid.wave.length / sizeof(SGAutoMixBands);
    if (!meter || !samples || !(duration > 0 && isfinite(duration))) return nil;
    const float *beats = grid.beats.bytes;
    NSUInteger count = grid.beats.length / sizeof(float);
    const SGAutoMixBands *wave = grid.wave.bytes;
    NSUInteger bars = (count - 1) / meter;
    if (beats[count - 1] > duration + .001 || samples < bars) return nil;
    NSMutableData *storage = [NSMutableData dataWithLength:(bars + 1) * sizeof(Bar)];
    Bar *result = storage.mutableBytes;
    const SGAutoMixSung *sung = song.sung.bytes;
    NSUInteger lines = song.sung.length / sizeof(*sung), line = 0;
    double missed = 0;
    for (NSUInteger i = 0; i < bars; ++i) {
        double start = beats[i * meter], end = beats[(i + 1) * meter];
        Bar bar = {.at = start, .missed = missed};
        NSUInteger total = 0;
        for (NSUInteger j = i * meter; j < (i + 1) * meter; ++j) {
            double span = (beats[j + 1] - beats[j]) * grid.attributes.bpm / 60;
            if (span < .5 || span > 1.5) return nil;
            NSUInteger first = beats[j] / duration * samples;
            NSUInteger last = MIN(samples, (NSUInteger)(beats[j + 1] / duration * samples));
            float bottom = 1, peak = 0;
            for (NSUInteger k = first; k < last; ++k) {
                SGAutoMixBands bin = wave[k];
                bottom = fminf(bottom, bin.bass);
                peak = fmaxf(peak, bin.bass);
                bar.lows += bin.bass;
                bar.mids += bin.mids;
                bar.level += .45f * bin.bass * bin.bass + .35f * bin.mids * bin.mids + .2f * bin.highs * bin.highs;
                total++;
            }
            if (last >= first + 3) bar.drive += (peak - bottom) / meter;
        }
        if (!total) return nil;
        bar.lows /= total;
        bar.mids /= total;
        bar.level = sqrtf(bar.level / total);
        while (line < lines && sung[line].end <= start) line++;
        double through = start;
        for (NSUInteger j = line; j < lines && sung[j].start < end; j++) {
            double stop = fmin(end, sung[j].end);
            bar.voice += fmax(0, stop - fmax(through, sung[j].start)) / (end - start);
            through = fmax(through, stop);
        }
        missed += (bar.level + 2 * bar.voice) * (end - start);
        result[i] = bar;
    }
    result[bars] = (Bar){.at = beats[bars * meter], .missed = missed};
    return storage;
}

static double phrase(NSUInteger bar) {
    return !(bar % 8) ? 1 : !(bar % 4) ? .5 : 0;
}

static SGAutoMixTechnique technique(double drive, double lows, double rise, double clash,
                                    BOOL matched, BOOL handoff, uint64_t recent) {
    BOOL gentle = drive < .25;
    double scores[SGAutoMixTechniqueCount] = {
        [SGAutoMixSmooth] = 1 - drive - clash,
        [SGAutoMixBass] = 2 * lows + drive,
        [SGAutoMixEQ] = .5 + clash + lows,
        [SGAutoMixHighPass] = drive + rise + lows,
        [SGAutoMixLowPass] = drive - rise + clash,
        [SGAutoMixWash] = .65 + clash + fabs(rise) - .5 * drive,
        [SGAutoMixBuild] = drive + 2 * rise - clash,
        [SGAutoMixEcho] = (handoff ? 1.25 : .3) + drive - clash,
    };
    for (unsigned i = 0; i < SGAutoMixHistory; ++i, recent >>= 8)
        scores[recent & 255] -= (SGAutoMixHistory - i) * .45;
    SGAutoMixTechnique best = SGAutoMixSmooth;
    for (int i = SGAutoMixBass; i < SGAutoMixTechniqueCount; ++i) {
        if (gentle && i != SGAutoMixWash) continue;
        if ((!matched || handoff) && i != SGAutoMixWash && i != SGAutoMixEcho) continue;
        if (scores[i] > scores[best]) best = i;
    }
    return best;
}

BOOL SGAutoMixChoose(SGAutoMixSong from, SGAutoMixSong to, uint64_t recent, SGAutoMixPlan *plan) {
    NSData *left = barsFor(from), *right = barsFor(to);
    if (!left || !right) return NO;
    const Bar *a = left.bytes, *b = right.bytes;
    NSUInteger na = left.length / sizeof(Bar) - 1, nb = right.length / sizeof(Bar) - 1;
    SGAutoMixAttributes old = from.grid.attributes, fresh = to.grid.attributes;
    double ratio = fresh.bpm / old.bpm;
    unsigned stepA = ratio < .75 ? 2 : 1, stepB = ratio > 1.5 ? 2 : 1;
    double pitch = 12 * log2(ratio * stepA / stepB);
    BOOL matched = fabs(pitch) <= 1 && from.grid.meter == to.grid.meter;
    double discord = SGAutoMixDiscord(fresh, old, matched ? pitch : 0);
    double best = -INFINITY;
    NSUInteger bestA = 0, bestB = 0;
    SGAutoMixBlendPlan blend = {0};
    // Search one phrase either side of the first/last possible downbeat.
    const NSUInteger phraseBars = 8;
    for (unsigned n = 2; n <= SGAutoMixMaxBars; n *= 2) {
        unsigned outBars = matched ? n * stepA : n, inBars = matched ? n * stepB : n;
        if (outBars > SGAutoMixMaxBars || inBars > SGAutoMixMaxBars || outBars > na || inBars > nb) break;
        for (NSUInteger j = 0; j <= phraseBars && j + inBars <= nb; ++j) {
            double seconds = b[j + inBars].at - b[j].at;
            // Across consecutive pairs the intro, 2x gather and outro each need a turn.
            if (seconds > SGAutoMixSongSeconds || b[j + inBars].at >= to.duration / 3) continue;
            for (NSUInteger skip = 0; skip <= phraseBars && skip + outBars <= na; ++skip) {
                NSUInteger i = na - outBars - skip;
                double source = matched ? a[i + outBars].at - a[i].at : seconds;
                if (source > SGAutoMixSongSeconds || a[i].at - source < from.duration / 3 ||
                    a[i].at + source > from.duration) continue;
                if (matched && fabs(12 * log2(source / seconds)) > 1.01) continue;
                double vocals = 0, tonal = 0, bass = 0, hole = 0, driveA = 0, driveB = 0, rise = 0;
                unsigned parts = MAX(outBars, inBars);
                for (unsigned k = 0; k < parts; k++) {
                    Bar x = a[i + k * outBars / parts], y = b[j + k * inBars / parts];
                    double t = (k + .5) / parts;
                    vocals += x.voice * y.voice;
                    tonal += x.mids * y.mids;
                    bass += fmin(x.lows, y.lows);
                    hole += fmax(0, .5 - sqrt((1 - t) * x.level * x.level + t * y.level * y.level));
                    driveA += x.drive;
                    driveB += y.drive;
                    rise += y.level - x.level;
                }
                double drive = fmin(driveA, driveB) / parts, clash = discord * tonal / parts;
                double lost = a[na].missed - a[i + outBars].missed + b[j].missed;
                double score = phrase(i) + phrase(j) + .4 * log2(n) + drive - .15 * lost
                    - (4 * vocals + 3 * hole) / parts - seconds * (.35 * clash + .6 * vocals / parts)
                    - 2 * (1 - a[i].level) - 2 * (1 - b[j + inBars - 1].level);
                if (score <= best) continue;
                best = score;
                bestA = i * from.grid.meter;
                bestB = j * to.grid.meter;
                blend.sourceSeconds = source;
                blend.beatSeconds = seconds / (inBars * to.grid.meter);
                blend.perBar = matched ? (unsigned)from.grid.meter : 0;
                blend.pulses = n * blend.perBar;
                blend.handoff = !matched || vocals / parts > .15 || clash > .4;
                blend.technique = technique(drive, bass / parts, rise / parts, clash, matched, blend.handoff, recent);
                plan->pair = (SGAutoMixPair){a[i].at, b[j].at};
                plan->seconds = seconds;
            }
        }
        if (!matched) break;
    }
    if (!isfinite(best)) return NO;
    const float *x = from.grid.beats.bytes, *y = to.grid.beats.bytes;
    for (unsigned k = 1; k <= blend.pulses; k++)
        blend.beats[k] = (SGAutoMixBeat){x[bestA + k * stepA] - x[bestA], y[bestB + k * stepB] - y[bestB]};
    plan->blend = blend;
    return YES;
}
