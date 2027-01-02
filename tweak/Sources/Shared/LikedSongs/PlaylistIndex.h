#import "LikedMarks.h"
#import "TrackMetadata.h"

@interface SGTitleSections : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *titles;
- (instancetype)initWithRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata;
// The same in steps, for a library too large to sort in one go: YES once every row is in.
- (instancetype)initForRows:(SGLikedRows *)rows metadata:(SGTrackMetadata *)metadata;
- (BOOL)addRows:(NSUInteger)count;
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
