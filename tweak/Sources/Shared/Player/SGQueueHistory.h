// Shared Queue History state machine for Spotify's queue screens (Redesigned and Native).
// Tracks Spotify's reported past tracks, hidden tracks (skipped or cleared), and carried history
// across queue picks, history replays, context switches (e.g. autoplay), and external rewinds.
// Main thread only; no UIKit view dependencies.
#import <Foundation/Foundation.h>
#import "Headers/SPTPlayer.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

// Maximum number of history rows kept in the displayed window (oldest to newest).
static const NSUInteger SGQueueHistoryMaxRows = 10;

// The player can return an SPTask before rejecting a queue command.
static inline void SGQueueHistoryObserveFailure(id _Nullable task, dispatch_block_t failed) {
    SEL queued = NSSelectorFromString(@"addErrorCallback:on:");
    SEL direct = NSSelectorFromString(@"addErrorCallback:");
    void (^reject)(NSError *) = ^(NSError *error) {
        if (NSThread.isMainThread) failed();
        else dispatch_async(dispatch_get_main_queue(), failed);
    };
    if (SGWGMethodMatches(class_getInstanceMethod(object_getClass(task), queued), "@", @[@"@?", @"@"])) {
        ((id (*)(id, SEL, id, dispatch_queue_t))objc_msgSend)(task, queued, reject, dispatch_get_main_queue());
    } else if (SGWGMethodMatches(class_getInstanceMethod(object_getClass(task), direct), "@", @[@"@?"])) {
        ((id (*)(id, SEL, id))objc_msgSend)(task, direct, reject);
    }
}

// Returns the track's non-empty URI string, or nil when unavailable.
NSString * _Nullable SGURIString(id _Nullable uri);
static inline NSString * _Nullable SGQueueHistoryTrackURI(SPTPlayerTrack * _Nullable track) {
    if (!track || ![track respondsToSelector:@selector(URI)]) return nil;
    NSString *uri = SGURIString(track.URI);
    return uri.length ? uri : nil;
}

// Stable queue-occurrence key ("<uri>\t<uid>", empty uid when unavailable); nil without a URI.
NSString * _Nullable SGQueueHistoryTrackKey(SPTPlayerTrack * _Nullable track);

// Two reports of one song: pointer equality, matching URI and UID when both have non-empty UIDs,
// or matching URI when at least one track lacks a UID.
BOOL SGQueueHistorySameSong(SPTPlayerTrack * _Nullable a, SPTPlayerTrack * _Nullable b);

// Last index of `track` in `tracks`: by queue identity, falling back to URI when no identity matches.
NSUInteger SGQueueHistoryLastIndexOf(NSArray<SPTPlayerTrack *> * _Nullable tracks, SPTPlayerTrack * _Nullable track);

// Filters raw Spotify track arrays to valid SPTPlayerTrack entries up to `limit`.
// When `historyOnly` is YES, only addressable tracks (spotify:track: or spotify:episode:) qualify.
NSArray<SPTPlayerTrack *> *SGQueueHistoryFilterTracks(NSArray * _Nullable tracks, NSUInteger limit, BOOL historyOnly);

// Spotify's chronological past list from player state (`state.reverse`), ending with the nearest past track.
NSArray *SGQueueHistoryStatePast(SPTPlayerState * _Nullable state);

// YES when `player` and runtime `SPTSkipPrevOptions` support replaying a past track with restrictions overridden.
BOOL SGQueueHistoryCanReplay(id _Nullable player);

// Replays a past track via `skipToPreviousTrackWithOptions:track:` with `SPTSkipPrevOptions.overrideRestrictions = YES`.
// Object-returning players must acknowledge dispatch with a non-nil command.
BOOL SGQueueHistoryReplayTrack(id _Nullable player, SPTPlayerTrack * _Nullable track, id _Nullable * _Nullable command);

// Stateful queue history window, hidden-track filter, and carry state machine. Main thread only.
@interface SGQueueHistoryTracker : NSObject

// The Redesigned list displays repeated occurrences in raw history and follows autoplay across UID changes.
- (instancetype)initForRedesignedQueue;

// Displayed history rows, oldest first, capped at SGQueueHistoryMaxRows.
@property (nonatomic, copy, readonly) NSArray<SPTPlayerTrack *> *tracks;

// Raw past snapshot last reported by Spotify (oldest first, before filtering, hiding, or carry).
@property (nonatomic, copy, readonly) NSArray *rawPast;

// Carried history snapshot active across a pick or replay; nil when no carry is active.
@property (nonatomic, copy, readonly, nullable) NSArray<SPTPlayerTrack *> *carry;

// YES while a carry snapshot is active (`carry != nil`).
@property (nonatomic, readonly, getter=isCarrying) BOOL carrying;

// Follows song changes on every player report (shown or hidden): unhides the playing song,
// advances the carry phase (0 -> 1 -> 2) and base, and drops the carry on external rewind or
// once Spotify has recorded SGQueueHistoryMaxRows new history entries since the pick.
// Callers may pass `tracker.carrying ? SGQueueHistoryStatePast(state) : nil` to avoid reading
// `state.reverse` when no carry is active.
- (void)notePast:(nullable NSArray *)past
         current:(nullable SPTPlayerTrack *)current
   authoritative:(BOOL)authoritative;

// Convenience forwarding to `notePast:current:authoritative:NO`.
- (void)notePast:(nullable NSArray *)past current:(nullable SPTPlayerTrack *)current;

// Updates `rawPast` and recomputes `tracks` (oldest to newest, capped at SGQueueHistoryMaxRows),
// applying hidden keys and carry deduplication. Native also excludes `current` outside carry.
// When `holdEmpty` is YES and `past` is empty, holds displayed rows (Native also retains `rawPast`).
- (NSArray<SPTPlayerTrack *> *)updateWithPast:(nullable NSArray *)past
                                      current:(nullable SPTPlayerTrack *)current
                                    holdEmpty:(BOOL)holdEmpty;

// Snapshots displayed history minus `replayed` plus `current` as carried history until Spotify
// has recorded enough of its own after `target` plays.
- (void)carryTo:(nullable SPTPlayerTrack *)target
      replaying:(nullable SPTPlayerTrack *)replayed
        current:(nullable SPTPlayerTrack *)current;

// Marks tracks (e.g. skipped upcoming tracks or cleared history) as hidden from the history window.
- (void)hideTracks:(nullable NSArray<SPTPlayerTrack *> *)tracks;

// Hides currently displayed history rows and trims any active carry safely, preserving `carryFrom`
// while carryPhase == 0 so a song still playing when cleared joins History once the picked song starts.
- (void)clear;

// Drops any active carry state immediately.
- (void)resetCarry;

// Clears all displayed rows, raw/filtered past caches, hidden keys, and active carry state (e.g. on account switch).
- (void)reset;

// Resolves a tapped history track to the live Spotify track to play:
// - Returns a track from `rawPast` with `*back = YES` when Spotify holds it in its past.
// - Returns a track from `upcoming` with `*back = NO` when only carried locally and present in `upcoming`
//   (requires `player` to respond to `skipToNextTrackWithOptions:track:`).
// - Returns nil with `*back = NO` when Spotify holds the track in neither.
- (nullable SPTPlayerTrack *)replayableTrackFor:(nullable SPTPlayerTrack *)track
                                       upcoming:(nullable NSArray<SPTPlayerTrack *> *)upcoming
                                         player:(nullable id)player
                                           back:(BOOL * _Nullable)back;

// Convenience overload using `SGPlayerInstance()`.
- (nullable SPTPlayerTrack *)replayableTrackFor:(nullable SPTPlayerTrack *)track
                                       upcoming:(nullable NSArray<SPTPlayerTrack *> *)upcoming
                                           back:(BOOL * _Nullable)back;

@end

NS_ASSUME_NONNULL_END
