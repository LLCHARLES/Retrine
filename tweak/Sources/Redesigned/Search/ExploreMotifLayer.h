// Geometric dot-matrix / halftone graphic overlay for Moods & genres category tiles.
// Shared between live Spotify CategoryCardBrowse tiles (SearchCards.x) and ExploreExperienceView.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SGRExploreMotifLayer : CALayer
- (void)configureWithTitle:(nullable NSString *)title tintColor:(nullable UIColor *)color rtl:(BOOL)rtl;
@end

NS_ASSUME_NONNULL_END
