#import "SoundStyle.h"
#import "SpeedPitch.h"
#import "SpeedPitchSongs.h"

static const float kSlowedRate = 0.85f, kNightcoreRate = 1.25f, kRoomPercent = 40;

SGSoundStyle SGCurrentSoundStyle(void) {
    float rate = SGPlayerSpeed();
    BOOL wet = SGPlayerReverb() > 0;
    if (rate == 1 && !SGPlayerPitch() && !wet) return SGSoundStyleNormal;
    if (SGPlayerPitchFollowsSpeed()) {
        if (rate == kSlowedRate) return wet ? SGSoundStyleSlowedReverb : SGSoundStyleSlowed;
        if (rate == kNightcoreRate && !wet) return SGSoundStyleNightcore;
    }
    return SGSoundStyleCustom;
}

void SGApplySoundStyle(SGSoundStyle style) {
    if (style == SGSoundStyleCustom || !SGPlayerSpeedAllowed()) return;
    SGPlayerBeginSoundStyle();
    if (style != SGSoundStyleNormal && !SGSetPlayerPitchFollowsSpeed(YES)) return;
    float rate = style == SGSoundStyleNormal ? 1 : style == SGSoundStyleNightcore ? kNightcoreRate : kSlowedRate;
    SGPlayerEditSpeed(rate);
    if ((float)SGPlayerSpeed() != rate) return;
    SGPlayerEditPitch(0);
    SGPlayerSetReverb(style == SGSoundStyleSlowedReverb ? SGPlayerReverb() ?: kRoomPercent : 0);
}
