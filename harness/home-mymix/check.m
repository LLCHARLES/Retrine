#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/HomeMyMixWave.h"

static void check(BOOL pass, const char *message) {
    if (pass) return;
    fprintf(stderr, "FAIL My Mix: %s\n", message);
    exit(1);
}

int main(void) {
    @autoreleasepool {
        check(!SGRHomeStoredMyMixHero(), "absent preference must be off");
        SGSetEnabled(@"spotifyglass.redesign.home.myMixHero", YES);
        check(SGRHomeStoredMyMixHero(), "opt-in key");
        check(SGRMixNextAction(YES, NO, YES) == SGRMixPause, "pause");
        check(SGRMixNextAction(YES, YES, YES) == SGRMixResume, "resume restored song");
        check(SGRMixNextAction(NO, NO, NO) == SGRMixStart, "idle");
        SGSetEnabled(SGKeyOptimizeLowPower, NO);
        check(SGRMixMotionHeld(YES, NO, NSProcessInfoThermalStateNominal), "reduced motion");
        check(SGRMixMotionHeld(NO, YES, NSProcessInfoThermalStateNominal), "low power");
        check(SGRMixMotionHeld(NO, NO, NSProcessInfoThermalStateSerious), "serious even without optimization");
        check(SGRMixMotionHeld(NO, NO, NSProcessInfoThermalStateCritical), "critical");
        check(!SGRMixMotionHeld(NO, NO, NSProcessInfoThermalStateFair), "cooled down");
        float silence[] = {0, 0}, quiet[] = {0.16f, -0.16f}, loud[] = {1, -1};
        check(SGRMixEnergy(silence, 2) == 0 && fabs(SGRMixEnergy(quiet, 2) - 0.5) < 1e-6 &&
              SGRMixEnergy(loud, 2) == 1, "RMS response");
        double peak = SGRMixEnvelope(0, 1, 0.06);
        double decay = SGRMixEnvelope(peak, 0, 0.06);
        check(peak > 0.6 && peak < 0.7 && decay > 0.45 && decay < peak, "attack and slower decay");
        check(SGRMixRibbon(0, 1, 1) == 0 && fabs(SGRMixRibbon(1, 1, 1)) < 1e-12, "tapered ends");
        check(SGRMixRibbon(0.5, 1, 0) == 0 && SGRMixRibbon(0.5, 1, 1) < -0.8, "resting and active ribbon");
        puts("PASS Home My Mix preferences, controls, motion and waveform");
    }
    return 0;
}
