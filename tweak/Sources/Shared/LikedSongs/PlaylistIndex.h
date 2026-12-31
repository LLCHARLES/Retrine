#import "LikedMarks.h"
#import "TrackMetadata.h"

@interface SGTitleSections : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *titles;
- (instancetype)initWithRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata;
- (NSIndexPath *)target:(NSInteger)section;
@end

@interface SGPlaylistIndex : UIView
- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list;
- (void)changed;
- (void)willDisplay:(NSIndexPath *)path;
- (void)visibleRowsChanged;
- (void)setCovered:(BOOL)covered;
- (void)detach;
@end
