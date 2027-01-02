#import <Foundation/Foundation.h>

@class SGModSection, SGModelStore, SGKaraokeLine;
#define SGKeyLyricsTimingAutomatic @"spotifyglass.lyricsTiming.automatic"
BOOL SGLyricsTimingSupported(void);
SGModelStore *SGLyricsTimingModels(void);
SGModSection *SGLyricsTimingSection(void);
void SGLyricsTimingCacheSize(BOOL clear, void (^done)(long long bytes));
void SGLyricsTimingAutomaticChanged(BOOL enabled);
NSString *SGLyricsTimingTitle(void);
NSString *SGLyricsTimingDownloadMessage(void);

// Main-thread presentation only: the keeper retains the unmodified provider answer.
NSArray *SGLyricsTimingDisplay(NSString *track, NSArray<SGKaraokeLine *> *source, BOOL pinned);
void SGLyricsTimingPlaying(NSString *track);
extern NSNotificationName const SGLyricsTimingChanged;
typedef NS_ENUM(NSInteger, SGLyricsTimingState) {
    SGTimingIdle, SGTimingDownloading, SGTimingCapturing, SGTimingAligning, SGTimingSynced, SGTimingFailed
};
SGLyricsTimingState SGLyricsTimingStatus(NSString *track, double *progress, NSInteger *part);
BOOL SGLyricsTimingCanStart(NSString *track);
void SGLyricsTimingStart(NSString *track);
void SGLyricsTimingCancel(void);
void SGLyricsTimingPrepareRemoval(dispatch_block_t remove);
void SGLyricsTimingRemove(NSString *track);
