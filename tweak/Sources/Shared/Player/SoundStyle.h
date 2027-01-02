#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGSoundStyle) {
    SGSoundStyleCustom = -1,
    SGSoundStyleNormal,
    SGSoundStyleSlowed,
    SGSoundStyleSlowedReverb,
    SGSoundStyleNightcore
};

SGSoundStyle SGCurrentSoundStyle(void);
void SGApplySoundStyle(SGSoundStyle style);
