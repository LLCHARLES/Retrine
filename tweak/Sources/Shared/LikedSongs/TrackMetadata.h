#import <Foundation/Foundation.h>

typedef NSDictionary<NSString *, NSArray<NSString *> *> SGTrackMetadata;
typedef NS_ENUM(NSInteger, SGMetadataBatch) { SGMetadataComplete, SGMetadataPartial, SGMetadataFailed };
typedef void (^SGMetadataReceiver)(SGTrackMetadata *loaded, SGMetadataBatch status, BOOL finished);

dispatch_block_t SGLoadTrackMetadata(NSArray<NSString *> *missing, BOOL includesAlbum,
                                    SGMetadataReceiver receive);
