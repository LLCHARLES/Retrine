#import "Shared/LyricsTiming/SGLyricsTiming.h"
NSNotificationName const SGLyricsTimingChanged = @"harness.lyricsTiming";
BOOL SGLyricsTimingSupported(void) { return NO; }
NSString *SGLyricsTimingTitle(void) { return @"AI lyrics sync"; }
BOOL SGLyricsTimingCanStart(NSString *track) { return NO; }
SGLyricsTimingState SGLyricsTimingStatus(NSString *track, double *progress, NSInteger *part) { return SGTimingIdle; }
void SGLyricsTimingStart(NSString *track) {}
void SGLyricsTimingCancel(void) {}
void SGLyricsTimingRemove(NSString *track) {}
