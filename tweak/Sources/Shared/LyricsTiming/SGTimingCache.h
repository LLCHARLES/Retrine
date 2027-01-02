#import <Foundation/Foundation.h>

@interface SGTimingCache : NSObject
- (instancetype)initWithDirectory:(NSURL *)directory byteLimit:(long long)limit;
- (NSData *)load:(NSString *)track digest:(NSString *)digest;
- (BOOL)save:(NSString *)track digest:(NSString *)digest clocks:(NSData *)data;
- (BOOL)remove:(NSString *)track digest:(NSString *)digest;
- (long long)bytesClearing:(BOOL)clear;
@end
