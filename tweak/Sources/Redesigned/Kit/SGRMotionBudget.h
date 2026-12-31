#import "Core/SGPowerMode.h"

static inline BOOL SGRMotionHeldForPowerOrHeat(void) {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    return SGMotionHeldFor(info.lowPowerModeEnabled, info.thermalState);
}
