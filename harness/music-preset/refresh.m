#import "Redesigned/Player/Player.h"
#import "Core/SGUIMode.h"
#import "../harness-fail.h"

void SGRRefreshExplicitBadges(void) { HARNESS_CHECK(SGRedesignedUI()); }
void SGRPlayerBackgroundStoredChange(SGRPlayerBackgroundKind old) { HARNESS_CHECK(SGRedesignedUI()); }
void SGRPlayerSkinFollowStyle(void) { HARNESS_CHECK(SGRedesignedUI()); }
void SGRPlayerLookChanged(void) { HARNESS_CHECK(SGRedesignedUI()); }
void SGRPlayerMusicIconsChanged(void) { HARNESS_CHECK(SGRedesignedUI()); }
void SGRPlayerRefreshCoverScale(void) { HARNESS_CHECK(SGRedesignedUI()); }
