#import <UIKit/UIKit.h>
#import "Shared/ArtistProfile/SGReleaseDetails.h"

#define SGRKeyFeaturedReleases @"spotifyglass.redesign.artist.featuredReleases"
#define SGRKeyArtistHideLinkAlbums @"spotifyglass.redesign.artist.hide.linkAlbums"
#define SGRKeyReleaseLayout @"spotifyglass.redesign.artist.releaseLayout"

typedef NS_ENUM(NSInteger, SGRReleaseLayout) {
    SGRReleaseStandard, SGRReleaseCompactSelecting, SGRReleaseCompact
};
#define SGRReleaseChipsID @"Components.UI.FilterChips"
#define SGRReleaseChipClass @"EncoreConsumerMobile_BaseKit.FilterChipView"

UIView *SGRArtistReleasesOrigin(UIViewController *controller);
NSNumber *SGRArtistReleaseFilter(UIView *chips);

@interface SGRArtistReleaseRow : NSObject
+ (id)rowOf:(UIView *)content;
+ (NSString *)shapeOf:(UIView *)content;
+ (NSDictionary<NSIndexPath *, id> *)rowsIn:(UICollectionView *)list controller:(UIViewController *)controller;
@end

@interface SGRArtistDiscography : UIView
@property (nonatomic, readonly) NSString *artist;
@property (nonatomic, readonly) NSSet<NSString *> *required;
@property (nonatomic, readonly) NSSet<NSString *> *albums;
@property (nonatomic, copy) BOOL (^activateNative)(void);
@property (nonatomic, copy) dispatch_block_t heightChanged;
@property (nonatomic, readonly) CGFloat height;
@property (nonatomic, readonly) BOOL includesFeatured;
@property (nonatomic, readonly) BOOL showsLatest;
@property (nonatomic) BOOL belowNativeLatest;
+ (void)editNativeRelease:(NSString *)uri title:(NSString *)title artist:(NSString *)artist
                   onPage:(UIView *)page allowMoves:(BOOL)allowMoves anchor:(UIView *)anchor;
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished;
+ (void)layoutReleases:(UICollectionView *)list controller:(UIViewController *)controller;
- (void)filterHidden:(NSDictionary *)hidden latest:(NSString *)latest;
- (NSDictionary *)editForAlbum:(NSString *)uri;
- (BOOL)hidesNativeLatest;
- (void)invalidate;
@end
