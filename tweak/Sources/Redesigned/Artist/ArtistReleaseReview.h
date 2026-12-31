#import "ReleaseCard.h"

@interface SGRArtistReleaseReview : UIViewController
- (instancetype)initWithArtist:(NSString *)artist name:(NSString *)name releases:(NSArray *)items
                         types:(NSDictionary *)types current:(BOOL (^)(void))current;
- (void)close;
@end
