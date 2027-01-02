#import "Core/SGPowerMode.h"
#import <math.h>

typedef NS_ENUM(NSInteger, SGRMixAction) {
    SGRMixPause, SGRMixResume, SGRMixStart
};

static inline SGRMixAction SGRMixNextAction(BOOL playing, BOOL paused, BOOL track) {
    if (playing && !paused) return SGRMixPause;
    return track ? SGRMixResume : SGRMixStart;
}

static inline BOOL SGRMixMotionHeld(BOOL reduced, BOOL lowPower, NSProcessInfoThermalState thermal) {
    return reduced || SGMotionHeldFor(lowPower, thermal) || thermal >= NSProcessInfoThermalStateSerious;
}

static inline double SGRMixEnergy(const float *samples, NSUInteger count) {
    double sum = 0;
    for (NSUInteger i = 0; i < count; ++i) sum += samples[i] * samples[i];
    const double fullScaleRMS = 0.32;
    return fmin(1, sqrt(sum / count) / fullScaleRMS);
}

static inline double SGRMixEnvelope(double level, double target, double seconds) {
    const double attack = 0.06, release = 0.24;
    return target + (level - target) * exp(-seconds / (target > level ? attack : release));
}

static inline double SGRMixRibbon(double x, double phase, double level) {
    double taper = sin(M_PI * x);
    return taper * level * (0.72 * sin(4 * M_PI * x - phase) + 0.28 * sin(6 * M_PI * x + phase));
}
