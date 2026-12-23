#import <UIKit/UIKit.h>

#define SGRKeyFeaturedReleases @"spotifyglass.redesign.artist.featuredReleases"

@interface SGRArtistDiscography : UIView
@property (nonatomic, readonly) NSString *artist;
@property (nonatomic, readonly) NSSet<NSString *> *required;
@property (nonatomic, readonly) NSSet<NSString *> *albums;
@property (nonatomic, copy) BOOL (^activateNative)(void);
@property (nonatomic, copy) dispatch_block_t heightChanged;
@property (nonatomic, readonly) CGFloat height;
@property (nonatomic, readonly) BOOL includesFeatured;
@property (nonatomic, readonly) BOOL showsLatest;
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished;
- (void)filterHidden:(NSDictionary *)hidden;
- (void)invalidate;
@end
