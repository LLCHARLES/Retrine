#import "Headers/SPTPlayer.h"

@interface SGAutoMixOrder : NSObject
- (instancetype)initWithCurrent:(SPTPlayerTrack *)current upcoming:(NSArray<SPTPlayerTrack *> *)upcoming;
@property (nonatomic, readonly) NSArray<NSString *> *requestedURIs;
// The original positions in playback order, or nil without enough songs with tempo data.
- (NSArray<NSNumber *> *)positionsWithValues:(NSDictionary<NSString *, NSData *> *)values;
@end
