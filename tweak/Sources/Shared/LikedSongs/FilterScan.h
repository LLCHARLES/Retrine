#import "TrackMetadata.h"

NSString *SGLikedService(void);
NSString *SGLikedServiceName(NSString *service);
NSString *SGLikedServiceProblem(NSString *service);
void SGLikedForgetFilter(NSString *name);

@interface SGFilterScan : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSArray<NSString *> *pending;
@property (nonatomic, readonly) SGTrackMetadata *metadata;
@property (nonatomic, copy) void (^progress)(NSUInteger examined, NSUInteger total);
@property (nonatomic, copy) void (^finished)(NSString *problem);
- (instancetype)initWithName:(NSString *)name;
- (void)prepare:(NSArray<NSString *> *)tracks rescan:(BOOL)rescan ready:(dispatch_block_t)ready;
- (NSArray<NSString *> *)matchesIn:(NSArray<NSString *> *)tracks;
- (void)resolveMetadata:(SGTrackMetadata *)metadata ready:(void (^)(NSString *problem))ready;
- (void)start:(NSString *)service;
- (void)cancel;
@end
