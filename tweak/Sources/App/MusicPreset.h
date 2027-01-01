#import <Foundation/Foundation.h>

#define SGKeyMusicPresetSnapshot @"spotifyglass.musicPreset.previous"

typedef NS_ENUM(NSInteger, SGMusicPresetState) {
    SGMusicPresetOff, SGMusicPresetOn, SGMusicPresetCustomized
};

SGMusicPresetState SGMusicPresetStatus(void);
BOOL SGMusicPresetMatches(NSString *key);
BOOL SGMusicPresetNeedsWarning(BOOL restoring);
BOOL SGChangeMusicPreset(BOOL restoring, BOOL acceptedWarning);

@class SGModRow;
SGModRow *SGMusicPresetRow(void);
