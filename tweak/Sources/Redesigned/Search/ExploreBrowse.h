// Live Browse page controller bridge for the redesigned Explore / Discover experience.
// Invoked from SearchPage.x without introducing additional %hook classes.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SGRExploreController : NSObject
+ (void)layoutForController:(UIViewController *)controller list:(UICollectionView *)list headerRow:(UIView *)row;
+ (void)layoutUnavailableForController:(UIViewController *)controller;
+ (void)didAppearForController:(UIViewController *)controller;
+ (void)willDisappearForController:(UIViewController *)controller;
+ (void)preferencesDidChange;
@end

NS_ASSUME_NONNULL_END
