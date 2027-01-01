#pragma once
#include "SGAutoMixPlan.h"

enum { echoCapacity = SGAutoMixMaxRate };
typedef struct {
    float low[2], body[2], sweep;
} Filters;
static float delayLine[2][echoCapacity];
static Filters filters[2];

static inline float ramp(float x) {
    x = fminf(1, fmaxf(0, x));
    return x * x * (3 - 2 * x);
}

static inline float pole(float *state, float sample, float coefficient) {
    *state += (sample - *state) * coefficient;
    return *state;
}

static inline float tap(int lane, unsigned at, unsigned delay) {
    return at >= delay ? delayLine[lane][(at - delay) % echoCapacity] : 0;
}

static inline float mixFX(SGAutoMixBlendPlan *plan, int lane, float old, float fresh,
                          unsigned at, unsigned length, double rate) {
    if (at + 1 >= length) return fresh;
    Filters *f = &filters[lane];
    if (!at) *f = (Filters){0};
    float t = (float)at / (length - 1);
    float change = plan->handoff ? ramp(.5f + (t - .5f) * length / (.065f * rate)) : t;
    float outgoing = cosf(change * (float)M_PI_2), incoming = sinf(change * (float)M_PI_2);
    float sample = old * outgoing + fresh * incoming;
    float wet = 4 * t * (1 - t);
    switch (plan->technique) {
        case SGAutoMixBass:
        case SGAutoMixEQ: {
            float swap = ramp((t - .42f) / .16f);
            float high = ramp(t / .7f), mid = ramp((t - .3f) / .7f);
            for (int i = 0; i < 2; i++) {
                float x = i ? fresh : old, gain = i ? incoming : outgoing;
                float bass = pole(&f->low[i], x, 1257 / (rate + 1257));
                sample += bass * ((i ? swap : 1 - swap) - gain);
                if (plan->technique == SGAutoMixEQ) {
                    float body = pole(&f->body[i], x, 15708 / (rate + 15708));
                    sample += (body - bass) * ((i ? mid : 1 - mid) - gain)
                            + (x - body) * ((i ? high : 1 - high) - gain);
                }
            }
            break;
        }
        case SGAutoMixHighPass:
        case SGAutoMixBuild:
        case SGAutoMixLowPass: {
            bool lowPass = plan->technique == SGAutoMixLowPass;
            float x = lowPass ? 1 - t : t;
            float omega = 2 * M_PI * (60 + 8000 * x * x * x);
            float low = pole(&f->sweep, old, omega / (rate + omega));
            sample -= outgoing * ramp(t * 3) * (lowPass ? old - low : low);
            break;
        }
        case SGAutoMixWash:
        case SGAutoMixEcho: {
            float delayed;
            if (plan->technique == SGAutoMixEcho) {
                unsigned beat = fmax(1, fmin(echoCapacity, round(plan->beatSeconds * rate * .5)));
                delayed = tap(lane, at, beat);
            } else {
                delayed = .25f * (tap(lane, at, 1 + (unsigned)(rate * .029))
                                + tap(lane, at, 1 + (unsigned)(rate * .037))
                                + tap(lane, at, 1 + (unsigned)(rate * .043))
                                + tap(lane, at, 1 + (unsigned)(rate * .053)));
            }
            delayLine[lane][at % echoCapacity] = old * outgoing * ramp(at / (.01 * rate)) + .62f * delayed;
            sample = sample * (1 - .15f * wet) + .32f * wet * delayed;
            break;
        }
        default: break;
    }
    return fminf(1, fmaxf(-1, sample));
}
