// For the player's audio quality badge (Shared/Player/AudioQuality.x), beside Sing.h, which many files read.
#import <Foundation/Foundation.h>

// Whether the stage itself changes the song, or will once it plays: on, able to run, and something on it moved, whatever
// Karaoke does. Playback is not asked for, as SGStageSounds does. Main thread; SGSingChangedNotification follows a change.
BOOL SGStageReady(void);
