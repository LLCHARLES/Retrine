#import <Foundation/Foundation.h>

enum { SGTimingHz = 16000, SGTimingMaxSeconds = 20 * 60 };
typedef BOOL (^SGTimingCancelled)(void);
NSData *SGTimingDecode(NSURL *file, SGTimingCancelled cancelled);

// A single render producer. Consumer operations run in order on one serial queue.
void SGTimingPush(const float *samples, uint32_t count, double rate);
uint64_t SGTimingWritePosition(void);
@interface SGTimingCapture : NSObject
- (instancetype)initWithDuration:(double)duration;
- (void)drainTo:(uint64_t)writePosition seconds:(double)seconds playing:(BOOL)playing;
@property (nonatomic, readonly) double coverage;
@property (nonatomic, readonly) NSData *completedPCM;
@end
