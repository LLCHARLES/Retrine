// Internal interfaces shared across SGNativeQueueHistory*.m.
#import "SGNativeQueueHistory.h"

NS_ASSUME_NONNULL_BEGIN

BOOL SGNativeQueueHistoryInstall(Class _Nullable controller);
BOOL SGNativeQueueHistoryInstallViewHooks(void);
NSString * _Nullable SGNativeQueueHistoryRawTitle(SPTPlayerTrack *track);
NSString * _Nullable SGNativeQueueHistoryRawArtist(SPTPlayerTrack *track);

typedef NS_ENUM(NSInteger, SGNativeQueueExplicitKind) {
    SGNativeQueueExplicitNone = 0,
    SGNativeQueueExplicitE = 1,
    SGNativeQueueExplicit19 = 2,
};

@interface SGNativeQueueHistoryMeta : NSObject
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *artist;
@property (nonatomic, copy, nullable) NSString *albumURI;
@property (nonatomic, copy, nullable) NSString *artistURI;
@property (nonatomic, copy, nullable) NSString *showURI;
@property (nonatomic, strong, nullable) NSURL *coverURL;
@end

@interface SGNativeQueueHistoryMediaStore : NSObject
+ (instancetype)sharedStore;
- (nullable SGNativeQueueHistoryMeta *)cachedMetadataForURI:(nullable NSString *)uri;
- (void)requestMetadataIfNeededForTrack:(SPTPlayerTrack *)track
                             completion:(void (^)(NSString *uri, SGNativeQueueHistoryMeta *meta))completion;
- (void)requestMetadataIfNeededForTracks:(NSArray<SPTPlayerTrack *> *)tracks
                       includeMenuFields:(BOOL)includeMenuFields
                                   token:(nullable id)token
                              completion:(void (^)(NSDictionary<NSString *, SGNativeQueueHistoryMeta *> *fetched))completion;
- (nullable UIImage *)cachedCoverForTrack:(SPTPlayerTrack *)track
                                 sideInPx:(CGFloat)sideInPx;
- (void)loadCoverForTrack:(SPTPlayerTrack *)track
                 sideInPx:(CGFloat)sideInPx
               completion:(void (^)(UIImage * _Nullable image))completion;
- (void)loadCoverForTrack:(SPTPlayerTrack *)track
                 sideInPx:(CGFloat)sideInPx
                    token:(nullable id)token
               completion:(void (^)(UIImage * _Nullable image))completion;
- (void)cancelLoadsForToken:(nullable id)token;
- (void)cancelPendingLoads;
- (void)trimCache;
- (void)clearHistoryCache;
- (void)resetForTesting;
@end

@interface SGNativeQueueHistoryCutMask : CAGradientLayer
@property (nonatomic) BOOL hasCut;
@property (nonatomic) CGFloat cutStart;
@property (nonatomic) CGFloat cutEnd;
@end

BOOL SGNativeQueueHistoryApplyCutMaskReturningMasked(UIView *view, UITableView *tableView, CGFloat cutInViewport);
void SGNativeQueueHistoryApplyCutMask(UIView *view, UITableView *tableView, CGFloat cutInViewport);
void SGNativeQueueHistoryClearCutMask(UIView *view);

@interface SGNativeQueueHistoryHeaderView : UIView
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UIButton *clearButton;
@property (nonatomic, copy, nullable) void (^onClear)(UIButton *button);
- (CGFloat)preferredHeight;
- (void)refreshForContentSizeCategory;
@end

@interface SGNativeQueueHistoryRowView : UIControl <UIContextMenuInteractionDelegate>
@property (nonatomic, strong, nullable) SPTPlayerTrack *track;
@property (nonatomic, readonly) UIImageView *coverView;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *artistLabel;
@property (nonatomic, readonly) UIView *explicitBadgeView;
@property (nonatomic, readonly) BOOL usesPlaceholder;
@property (nonatomic, copy, nullable) void (^onTap)(SPTPlayerTrack *track);
@property (nonatomic, copy, nullable) NSArray<NSArray<UIAction *> *> * _Nullable (^menuProvider)(SGNativeQueueHistoryRowView *row);

+ (CGFloat)preferredRowHeight;
+ (CGFloat)preferredRowHeightForTraitCollection:(nullable UITraitCollection *)traits;
- (CGFloat)preferredRowHeight;
- (void)refreshForContentSizeCategory;
- (void)configureWithTrack:(SPTPlayerTrack *)track
                     title:(nullable NSString *)title
                    artist:(nullable NSString *)artist
              explicitKind:(SGNativeQueueExplicitKind)explicitKind
                  playable:(BOOL)playable
                     cover:(nullable UIImage *)cover;
- (void)setCoverImage:(nullable UIImage *)image;
- (void)refreshExplicitVisibility;
@end

@interface SGNativeQueueHistoryContainerView : UIView
@property (nonatomic, readonly) SGNativeQueueHistoryHeaderView *inlineHeader;
@property (nonatomic, readonly) NSArray<SGNativeQueueHistoryRowView *> *rowViews;
@property (nonatomic, readonly) UIView *dividerView;
@property (nonatomic, readonly) CGFloat rowHeight;
@property (nonatomic, readonly) CGFloat historyHeight;
@property (nonatomic, readonly) CGFloat nowPlayingSlotHeight;
@property (nonatomic, readonly) CGFloat totalHeight;

- (void)refreshForContentSizeCategory;
- (void)configureWithRowCount:(NSUInteger)rowCount
         nowPlayingSlotHeight:(CGFloat)slotHeight
                        width:(CGFloat)width;
@end

// Utility helpers shared between views & session.
SGNativeQueueExplicitKind SGNativeQueueHistoryExplicitKindForTrack(SPTPlayerTrack *track);
BOOL SGNativeQueueHistoryIsEpisodeURI(NSString * _Nullable uri);
NSString * _Nullable SGNativeQueueHistoryEpisodeShowURI(SPTPlayerTrack *track);
NSString * _Nullable SGNativeQueueHistoryEpisodeShowName(SPTPlayerTrack *track);
UIImage *SGNativeQueueHistoryPlaceholderCover(void);

NS_ASSUME_NONNULL_END
