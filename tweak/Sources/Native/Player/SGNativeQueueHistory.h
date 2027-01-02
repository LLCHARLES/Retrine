// Native Queue History: pull-above-Now-Playing recently played songs inside Spotify's native
// _TtC14Queue_ViewImpl19QueueViewController, backed by Shared/Player/SGQueueHistory.
// Main thread only.
#import <UIKit/UIKit.h>
#import "Shared/Player/SGQueueHistory.h"

NS_ASSUME_NONNULL_BEGIN

// Layout and scroll physics constants matching Spotify's native queue rows and Redesign's snap feel.
extern const CGFloat SGNativeQueueHistoryRowHeight;
extern const CGFloat SGNativeQueueHistoryHeaderHeight;
extern const CGFloat SGNativeQueueHistoryDividerHeight;
extern const CGFloat SGNativeQueueHistorySnapDistance;
extern const CGFloat SGNativeQueueHistoryPinFade;

// Starts global player-state tracking and live preference observation for Native Queue History.
// Safe to call multiple times; no-op after the first call.
void SGNativeQueueHistoryStart(void);

// Resets global state; intended for host harnesses running multiple isolated scenarios.
void SGNativeQueueHistoryResetForTesting(void);

// Global shared history tracker observed from launch while SGNativeUI() is active.
SGQueueHistoryTracker *SGNativeQueueHistorySharedTracker(void);

@class SGNativeQueueHistorySession;

// Returns the session attached to `controller` (creating and attaching it lazily when `create` is YES).
SGNativeQueueHistorySession * _Nullable SGNativeQueueHistorySessionForController(UIViewController * _Nullable controller, BOOL create);

// Returns the session associated with a tagged queue UITableView, or nil for any other table view.
SGNativeQueueHistorySession * _Nullable SGNativeQueueHistorySessionForTable(UITableView * _Nullable tableView);

// Returns the session associated with a tagged queue header UIStackView, or nil for any other stack view.
SGNativeQueueHistorySession * _Nullable SGNativeQueueHistorySessionForStack(UIStackView * _Nullable stackView);

@interface SGNativeQueueHistorySession : NSObject

@property (nonatomic, readonly, getter=isActive) BOOL active;
@property (nonatomic, readonly) CGFloat historyHeight;
@property (nonatomic, readonly) CGFloat nowPlayingSlotHeight;
@property (nonatomic, readonly) CGFloat restOffset;
@property (nonatomic, readonly) CGFloat historyOpenOffset;
@property (nonatomic, readonly, getter=isReturning) BOOL returning;
@property (nonatomic, readonly, getter=isReordering) BOOL reordering;
@property (nonatomic, weak, readonly, nullable) UITableView *tableView;
@property (nonatomic, weak, readonly, nullable) UIView *queueHeaderView;
@property (nonatomic, weak, readonly, nullable) UIView *currentTrackContainerView;
@property (nonatomic, readonly, nullable) UIView *pinnedHeaderView;

// QueueViewController lifecycle & delegate hooks forwarded from QueueHistory.x.
- (void)controllerDidLoad;
- (void)controllerWillAppear:(BOOL)animated;
- (void)controllerDidAppear:(BOOL)animated;
- (void)controllerDidLayoutSubviews;
- (void)controllerWillDisappear:(BOOL)animated;
- (void)controllerDidDisappear:(BOOL)animated;

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView;
- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView
                     withVelocity:(CGPoint)velocity
              targetContentOffset:(inout CGPoint *)targetContentOffset;
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView;
- (void)tableWillBeginReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath;
- (void)tableDidEndReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath;
- (void)tableDidCancelReorderingRowAtIndexPath:(nullable NSIndexPath *)indexPath;

// Capture the displayed selection before Spotify can synchronously publish its landing.
- (void)prepareUpcomingSelectionInTable:(UITableView *)tableView atIndexPath:(NSIndexPath *)indexPath;

// Called from scoped UITableView hooks.
- (CGPoint)remappedContentOffsetForTable:(UITableView *)tableView
                         requestedOffset:(CGPoint)offset
                                animated:(BOOL)animated;
- (void)tableDidChangeHidden:(BOOL)hidden;
- (void)tableDidLayoutSubviews;

// Called from scoped UIStackView hitTest:withEvent: hook to keep translated Now Playing tappable
// inside the visible band while passing empty space through to tableView and clipping outside.
- (nullable UIView *)hitTestStackView:(UIStackView *)stackView
                                point:(CGPoint)point
                            withEvent:(nullable UIEvent *)event
                           defaultHit:(nullable UIView *)defaultHit;

// Triggers a fresh state & queue sync (and UI refresh).
- (void)refreshNow;

// Programmatic actions (also exercised directly by the Catalyst host harness).
- (void)handleTapTrack:(SPTPlayerTrack *)track;
- (void)confirmClearHistoryFrom:(nullable UIView *)sourceView;
- (void)clearHistory;
- (void)returnToRest;
- (void)deactivateRestoringOffset:(BOOL)restoreOffset;

@end

NS_ASSUME_NONNULL_END
