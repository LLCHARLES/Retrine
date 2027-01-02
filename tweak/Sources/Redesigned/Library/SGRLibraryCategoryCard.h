// Grouped translucent glass category card and Recently added section header for the root Library list.
// Owned by LibraryCategoryCard.m and placed in YourLibraryCollectionView's top inset band by LibraryHeader.x.
#import <UIKit/UIKit.h>
#import "SGRLibraryHelpers.h"

@interface SGRLibraryCategoryHeaderView : UIView
@property (nonatomic, weak) UIView *page;
@property (nonatomic, readonly) UIView *cardView;
@property (nonatomic, readonly) UILabel *sectionTitleLabel;
@property (nonatomic, readonly) UIButton *singlesButton;
@property (nonatomic, readonly) UIButton *clearFilterButton;
@property (nonatomic, readonly) NSArray<UIControl *> *categoryRows;
@property (nonatomic) NSInteger activeCategory;
@property (nonatomic, copy) NSString *activeFilterTitle;
@property (nonatomic, readonly) BOOL singlesAvailable;
@property (nonatomic, readonly) BOOL singlesActive;

- (void)applyThemeAndAccessibility;
- (CGFloat)layoutForWidth:(CGFloat)width safeInsets:(UIEdgeInsets)safeInsets;
- (void)syncActiveCategory:(NSInteger)category filterTitle:(NSString *)filterTitle;
- (void)syncActiveCategory:(NSInteger)category
               filterTitle:(NSString *)filterTitle
          singlesAvailable:(BOOL)singlesAvailable
             singlesActive:(BOOL)singlesActive;
@end

SGRLibraryCategoryHeaderView *SGRLibraryCategoryHeaderIn(UIScrollView *list, UIView *page, BOOL create);
void SGRLibraryRemoveCategoryHeaderFrom(UIScrollView *list);
