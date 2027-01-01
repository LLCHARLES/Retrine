#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

enum { SGAutoMixMaxSeconds = 12, SGAutoMixMaxRate = 96000, SGAutoMixSongSeconds = 24,
       SGAutoMixMaxBars = 16, SGAutoMixMaxMeter = 12, SGAutoMixHistory = 5 };
typedef struct { double exit, entry; } SGAutoMixPair;
typedef struct { double duration, cue, tempo; } SGAutoMixStructure;
typedef enum {
    SGAutoMixFixed, SGAutoMixSmooth, SGAutoMixBass, SGAutoMixEQ, SGAutoMixHighPass,
    SGAutoMixLowPass, SGAutoMixWash, SGAutoMixBuild, SGAutoMixEcho, SGAutoMixTechniqueCount
} SGAutoMixTechnique;
typedef struct { float source, destination; } SGAutoMixBeat;
typedef struct {
    SGAutoMixTechnique technique;
    unsigned pulses, perBar;
    bool handoff;
    double sourceSeconds, beatSeconds;
    SGAutoMixBeat beats[SGAutoMixMaxBars * SGAutoMixMaxMeter + 1];
} SGAutoMixBlendPlan;
typedef struct { SGAutoMixPair pair; double seconds; SGAutoMixBlendPlan blend; } SGAutoMixPlan;

static inline bool SGAutoMixPlanFor(SGAutoMixStructure a, SGAutoMixStructure b, double seconds,
                                     const SGAutoMixPair *manual, SGAutoMixPlan *result) {
    if (!(seconds > 0 && seconds <= SGAutoMixMaxSeconds && isfinite(a.duration) && isfinite(b.duration)
        && a.duration > 3 * seconds && b.duration > seconds)) return false;
    double latestExit = a.duration - seconds;
    double lastEntry = b.duration - seconds;
    SGAutoMixPair pair = {latestExit, 0};
    if (manual) {
        pair = *manual;
        if (!(pair.exit > 0 && pair.entry >= 0 && pair.entry < b.duration && pair.exit < a.duration)) return false;
        // A later change of the global blend length cannot move a saved cue.
        seconds = fmin(fmin(seconds, pair.exit), fmin(a.duration - pair.exit, b.duration - pair.entry));
    } else if (a.tempo > 0 && b.tempo > 0 && fabs(a.tempo - b.tempo) < 0.01 && a.cue > 0 && b.cue >= 0) {
        double bar = 240 / a.tempo;
        double before = floor(.5 * seconds / bar) * bar;
        if (a.cue - before >= seconds && a.cue - before <= latestExit &&
            b.cue - before >= 0 && b.cue - before <= lastEntry)
            pair = (SGAutoMixPair){a.cue - before, b.cue - before};
    }
    *result = (SGAutoMixPlan){.pair = pair, .seconds = seconds};
    return true;
}

static inline float SGAutoMixBlend(float old, float fresh, float progress) {
    float angle = progress * (float)M_PI_2;
    float sample = old * cosf(angle) + fresh * sinf(angle);
    return fminf(1, fmaxf(-1, sample));
}
