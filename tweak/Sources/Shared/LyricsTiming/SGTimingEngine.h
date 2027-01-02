#import "SGTimingAudio.h"
#import "Shared/Lyrics/Lyrics.h"
#import <CoreML/CoreML.h>

enum { SGTimingFrames = 1200, SGTimingHop = 320, SGTimingStride = 1000, SGTimingStages = 5 };
NSRange SGTimingFrameRange(NSInteger chunk, NSInteger totalFrames);
FILE *SGTimingScratch(void);
MLMultiArray *SGTimingRows(const float *pcm, NSInteger count);
typedef struct { int32_t start, end; } SGTimingClock;
NSArray<SGKaraokeLine *> *SGTimingApply(NSArray<SGKaraokeLine *> *lines, NSData *clocks, NSInteger duration);

// Main-thread snapshot. Each run holds the original display words joined without spaces.
@interface SGTimingText : NSObject
- (instancetype)initWithLines:(NSArray<SGKaraokeLine *> *)lines;
@property (nonatomic, readonly) NSArray<NSArray<NSString *> *> *runs;
@property (nonatomic, readonly) NSString *digest;
@end

@interface SGTimingTranscript : NSObject
- (instancetype)initWithTables:(NSData *)json text:(SGTimingText *)snapshot language:(NSString *)language;
@property (nonatomic, readonly) NSArray<NSNumber *> *tokens, *columns;
@property (nonatomic, readonly) NSArray<NSArray<NSNumber *> *> *lower;
@property (nonatomic, readonly) NSInteger vocabulary;
- (NSData *)align:(NSData *)logProbs durationMs:(NSInteger)duration cancelled:(SGTimingCancelled)cancelled;
@end

NSData *SGTimingInfer(NSURL *folder, NSData *pcm, SGTimingText *snapshot, NSString *language,
                      SGTimingCancelled cancelled, void (^progress)(NSInteger stage, double fraction));
