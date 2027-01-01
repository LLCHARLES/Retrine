#import "SGAutoMixAttributes.h"
#import "SGAutoMixPlan.h"

enum { SGAutoMixGridKind = 217, SGAutoMixWaveKind = 237 };
typedef struct { float bass, mids, highs; } SGAutoMixBands;
typedef struct { double start, end; } SGAutoMixSung;

@interface SGAutoMixGrid : NSObject
+ (instancetype)decode:(NSDictionary<NSNumber *, NSData *> *)values;
@property (nonatomic, readonly) SGAutoMixAttributes attributes;
@property (nonatomic, readonly) NSUInteger meter;
@property (nonatomic, readonly) NSData *beats, *wave;
@end

typedef struct {
    SGAutoMixGrid *grid;
    double duration;
    NSData *sung;
} SGAutoMixSong;

BOOL SGAutoMixChoose(SGAutoMixSong from, SGAutoMixSong to, uint64_t recent, SGAutoMixPlan *plan);
