#import <UIKit/UIKit.h>

void SGRAlbumRecommendationsUpdate(UIView *page, NSString *uri);
void SGRAlbumFooterChanged(UIView *page, CGFloat (^shelfHeight)(CGFloat width));
CGFloat SGRAlbumRecommendationsHeight(UICollectionViewCell *cell, CGFloat width);
void SGRAlbumRecommendationsLayout(UICollectionViewCell *cell);
void SGRAlbumRecommendationsForget(UICollectionViewCell *cell);

@interface SGRAlbumFooterPlugin : NSObject
+ (BOOL)isRecommendation:(NSInteger)section inList:(UICollectionView *)list;
@end
