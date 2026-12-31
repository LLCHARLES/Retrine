#import "SGPrefs.h"

// Follow iOS by default. A saved opt-out or a reset to stock still wins.
// Never write over individual style preferences as power conditions change.
#define SGKeyOptimizeLowPower @"spotifyglass.optimizeLowPower"
#define SGOptimizedModeDidChange @"spotifyglass.optimizedModeChanged"

static inline BOOL SGOptimizedModeFor(BOOL lowPower, NSProcessInfoThermalState thermal) {
    return (lowPower || thermal >= NSProcessInfoThermalStateSerious) && SGEnabled(SGKeyOptimizeLowPower);
}

static inline BOOL SGMotionHeldFor(BOOL lowPower, NSProcessInfoThermalState thermal) {
    return lowPower || thermal >= NSProcessInfoThermalStateCritical || SGOptimizedModeFor(NO, thermal);
}

static inline BOOL SGOptimizedModeActive(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return SGOptimizedModeFor(process.lowPowerModeEnabled, process.thermalState);
}
