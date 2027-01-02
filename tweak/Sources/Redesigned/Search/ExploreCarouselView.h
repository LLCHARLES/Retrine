// Swipeable stacked album cover carousel for the redesigned Explore / Discover experience.
// Shows the active rounded-square album cover at the leading edge with up to 2 staggered, scaled,
// dimmed peeking covers behind it on the trailing side, followed by capsule+dots indicators,
// real metadata pills (omitted when absent), bold title/subtitle, and white Play + translucent More controls.
#import <UIKit/UIKit.h>
#import "ExploreModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SGRExploreCarouselView : UIView

@property (nonatomic, copy) NSArray<SGRExploreCardItem *> *items;
@property (nonatomic, readonly) NSUInteger currentIndex;
@property (nonatomic, strong, nullable) NSDate *referenceDate;
@property (nonatomic, strong, nullable) NSCalendar *calendar;
@property (nonatomic, copy, nullable) NSString *playingURI;
@property (nonatomic, copy, nullable) NSSet<NSString *> *playingURIs;
@property (nonatomic, readonly) NSUInteger retainedImageCount;

@property (nonatomic, copy, nullable) void (^onPlayItem)(SGRExploreCardItem *item);
@property (nonatomic, copy, nullable) void (^onMoreItem)(SGRExploreCardItem *item, UIView *sourceView);
@property (nonatomic, copy, nullable) void (^onSelectItem)(SGRExploreCardItem *item);
@property (nonatomic, copy, nullable) void (^onCurrentItemChanged)(SGRExploreCardItem *item, NSUInteger index, UIImage * _Nullable image);

@property (nonatomic, readonly) UIView *cardStackView;
@property (nonatomic, readonly) UIView *frontCardView;
@property (nonatomic, readonly) NSArray<UIView *> *peekingCardViews;
@property (nonatomic, readonly) NSArray<UIView *> *pageDotViews;
@property (nonatomic, readonly) NSArray<UIView *> *metadataPillViews;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *subtitleLabel;
@property (nonatomic, readonly) UIButton *playButton;
@property (nonatomic, readonly) UIButton *moreButton;

- (void)setCurrentIndex:(NSUInteger)index animated:(BOOL)animated;
- (void)setImage:(nullable UIImage *)image forItemURI:(NSString *)uri;
- (void)purgeImages;
- (nullable UIImage *)currentCoverImage;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
