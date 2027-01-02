// Complete redesigned Explore / Discover surface composed from real Spotify data:
// ambient palette backdrop, stacked album carousel, What's hot filterable shelf,
// Top artists circular portrait shelf, and Moods & genres graphic tile section.
#import <UIKit/UIKit.h>
#import "ExploreCarouselView.h"
#import "ExploreModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SGRExploreExperienceView : UIView

@property (nonatomic, strong, nullable) SGRExploreSnapshot *snapshot;
@property (nonatomic, copy, readonly, nullable) NSString *selectedHotCategory;
@property (nonatomic) BOOL showsBrowseCategoriesHeader;
@property (nonatomic, strong, nullable) NSDate *referenceDate;
@property (nonatomic, strong, nullable) NSCalendar *calendar;
@property (nonatomic, copy, nullable) NSString *playingURI;
@property (nonatomic, copy, nullable) NSSet<NSString *> *playingURIs;
@property (nonatomic, readonly) NSUInteger retainedImageCount;
@property (nonatomic, strong, readonly, nullable) UIColor *ambientColor;

@property (nonatomic, readonly) SGRExploreCarouselView *carouselView;
@property (nonatomic, readonly) UIView *whatsHotSectionView;
@property (nonatomic, readonly) UIButton *whatsHotPlayButton;
@property (nonatomic, readonly) UIButton *whatsHotShuffleButton;
@property (nonatomic, readonly) NSArray<UIButton *> *hotChipButtons;
@property (nonatomic, readonly) NSArray<UIView *> *hotRowViews;
@property (nonatomic, readonly) NSArray<SGRExploreCardItem *> *visibleHotItems;
@property (nonatomic, readonly) UIView *topArtistsSectionView;
@property (nonatomic, readonly) NSArray<UIView *> *artistCardViews;
@property (nonatomic, readonly) NSArray<UIImageView *> *artistPortraitViews;
@property (nonatomic, readonly) UIView *moodsSectionView;
@property (nonatomic, readonly) NSArray<UIView *> *moodTileViews;

@property (nonatomic, copy, nullable) void (^onPlayCard)(SGRExploreCardItem *item);
@property (nonatomic, copy, nullable) void (^onMoreCard)(SGRExploreCardItem *item, UIView *sourceView);
@property (nonatomic, copy, nullable) void (^onSelectCard)(SGRExploreCardItem *item);
@property (nonatomic, copy, nullable) void (^onPlayHotList)(NSArray<SGRExploreCardItem *> *items, BOOL shuffled);
@property (nonatomic, copy, nullable) void (^onOpenWhatsHot)(NSString * _Nullable category);
@property (nonatomic, copy, nullable) void (^onSelectArtist)(SGRExploreArtistItem *artist);
@property (nonatomic, copy, nullable) void (^onSelectMoodTile)(SGRExploreMoodTile *tile);
@property (nonatomic, copy, nullable) void (^onHeightDidChange)(CGFloat height);

- (void)selectHotCategory:(nullable NSString *)category;
- (void)setImage:(nullable UIImage *)image forURI:(NSString *)uri;
- (void)purgeImages;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;

@end

@interface SGRExploreExperienceView (InsetInterception)
// Intercepts -[UICollectionView setContentInset:] for owned Explore lists.
// Updates *inset to preserve (baseTop + committedHeight) on top while keeping left/bottom/right.
// Returns YES to short-circuit before %orig when the effective inset is already applied.
+ (BOOL)interceptContentInset:(UIEdgeInsets *)inset forList:(UICollectionView *)list;
@end

// Returns YES only when `list` contains at least one visible, non-collapsed Spotify CategoryCardBrowse cell
// and Browse categories are not hidden by user preferences.
BOOL SGRExploreListHasVisibleCategoryCards(UICollectionView * _Nullable list, BOOL hidesGenres);

// Commits `desiredHeight` top inset ownership on `list` and frames `experienceView` at y = -effectiveHeight.
// Defers height changes during active scrolling (reconciling via pan/runloop idle observer, no NSTimer).
// Returns YES if `list.contentInset` was updated immediately.
BOOL SGRExploreApplyListInset(UICollectionView * _Nullable list,
                              UIView * _Nullable experienceView,
                              CGFloat desiredHeight);

// Releases Explore inset ownership on `list`, cancels any pending settle observer, detaches
// `experienceView`, and restores Spotify's raw baseline top inset B once.
BOOL SGRExploreReleaseListInset(UICollectionView * _Nullable list,
                                UIView * _Nullable experienceView);

// Cancels any pending scroll-settle reconciliation observer associated with `list`.
void SGRExploreCancelDeferredInset(UICollectionView * _Nullable list);

// YES while a deferred height update is waiting for `list` to finish scrolling.
BOOL SGRExploreHasDeferredInset(UICollectionView * _Nullable list);

// YES while `list` currently has active Explore inset ownership at `committedHeight` (if non-NULL).
BOOL SGRExploreIsListInsetOwned(UICollectionView * _Nullable list, CGFloat * _Nullable committedHeight);

NS_ASSUME_NONNULL_END
