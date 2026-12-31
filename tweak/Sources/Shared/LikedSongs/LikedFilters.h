#import <UIKit/UIKit.h>

@class SGLikedSelection, SGModRow;

SGModRow *SGLikedFiltersRow(void);
SGModRow *SGTitleIndexRow(BOOL liked);
void SGEditLikedFilter(UIViewController *page, NSString *previous, void (^saved)(NSString *name));
void SGRemoveLikedFilter(NSString *name);

@interface SGLikedFilters : NSObject
@property (nonatomic, readonly) UIBarButtonItem *button;
@property (nonatomic, copy) dispatch_block_t rowChanged;
@property (nonatomic, copy) dispatch_block_t settingsClosed;
@property (nonatomic, readonly) BOOL hasRow;
- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list selection:(SGLikedSelection *)selection;
- (void)update;
- (void)detach;
@end
