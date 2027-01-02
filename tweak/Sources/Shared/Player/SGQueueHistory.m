#import "SGQueueHistory.h"
#import "Shared/Player/PlayerState.h"
#import <objc/message.h>
#import <objc/runtime.h>

// Bound for tracked hidden keys: one full history window plus one full upcoming window.
static const NSUInteger kMaxHiddenKeys = SGQueueHistoryMaxRows + 50;

static inline BOOL sgStringsEqual(NSString *a, NSString *b) {
    return a == b || (a && b && [a isEqualToString:b]);
}

static inline Class sgTrackClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"SPTPlayerTrack"); });
    return cls;
}

static inline Class sgSkipPrevOptionsClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"SPTSkipPrevOptions"); });
    return cls;
}

static inline SEL sgSkipPrevSel(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"skipToPreviousTrackWithOptions:track:"); });
    return sel;
}

static inline SEL sgSkipNextSel(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"skipToNextTrackWithOptions:track:"); });
    return sel;
}

static inline SEL sgSetOverrideRestrictionsSel(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"setOverrideRestrictions:"); });
    return sel;
}

static inline BOOL sgSameTrackIdentity(NSString *uriA, NSString *uidA, NSString *uriB, NSString *uidB) {
    return uriA.length && uriB.length && sgStringsEqual(uriA, uriB) && sgStringsEqual(uidA ?: @"", uidB ?: @"");
}

static inline BOOL sgSameURI(SPTPlayerTrack *a, SPTPlayerTrack *b) {
    if (!a || !b) return NO;
    if (a == b) return YES;
    NSString *uriA = SGQueueHistoryTrackURI(a);
    NSString *uriB = SGQueueHistoryTrackURI(b);
    return uriA.length && uriB.length && sgStringsEqual(uriA, uriB);
}

static BOOL sgMethodMatchesOverrideRestrictions(Class cls, SEL sel, char *argTypeOut) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 3) return NO;
    char ret[16] = {0}, arg[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    method_getArgumentType(m, 2, arg, sizeof(arg));
    if (ret[0] != 'v' || (arg[0] != 'B' && arg[0] != 'c')) return NO;
    if (argTypeOut) *argTypeOut = arg[0];
    return YES;
}

static BOOL sgMethodMatchesSkipPrev(Class cls, SEL sel, char *retTypeOut) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 4) return NO;
    char ret[16] = {0}, arg2[16] = {0}, arg3[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    method_getArgumentType(m, 2, arg2, sizeof(arg2));
    method_getArgumentType(m, 3, arg3, sizeof(arg3));
    if ((ret[0] != '@' && ret[0] != 'v') || arg2[0] != '@' || arg3[0] != '@') return NO;
    if (retTypeOut) *retTypeOut = ret[0];
    return YES;
}

NSString *SGQueueHistoryTrackKey(SPTPlayerTrack *track) {
    NSString *uri = SGQueueHistoryTrackURI(track);
    if (!uri.length) return nil;
    NSString *uid = SGTrackUID(track);
    return [NSString stringWithFormat:@"%@\t%@", uri, uid ?: @""];
}

BOOL SGQueueHistorySameSong(SPTPlayerTrack *a, SPTPlayerTrack *b) {
    if (!a || !b) return NO;
    if (a == b) return YES;
    NSString *uriA = SGQueueHistoryTrackURI(a);
    NSString *uriB = SGQueueHistoryTrackURI(b);
    if (!uriA.length || !uriB.length || !sgStringsEqual(uriA, uriB)) return NO;
    NSString *uidA = SGTrackUID(a);
    NSString *uidB = SGTrackUID(b);
    if (uidA.length && uidB.length) return sgStringsEqual(uidA, uidB);
    return YES;
}

NSUInteger SGQueueHistoryLastIndexOf(NSArray<SPTPlayerTrack *> *tracks, SPTPlayerTrack *track) {
    if (!track || !tracks.count) return NSNotFound;
    NSString *uri = SGQueueHistoryTrackURI(track);
    NSString *uid = uri.length ? SGTrackUID(track) : nil;
    NSUInteger byURI = NSNotFound;
    for (NSUInteger i = tracks.count; i-- > 0;) {
        SPTPlayerTrack *candidate = tracks[i];
        if (candidate == track) return i;
        if (!uri.length) continue;
        NSString *candidateURI = SGQueueHistoryTrackURI(candidate);
        if (!sgStringsEqual(candidateURI, uri)) continue;
        NSString *candidateUID = SGTrackUID(candidate);
        if (sgStringsEqual(candidateUID ?: @"", uid ?: @"")) return i;
        if (byURI == NSNotFound) byURI = i;
    }
    return byURI;
}

NSArray<SPTPlayerTrack *> *SGQueueHistoryFilterTracks(NSArray *tracks, NSUInteger limit, BOOL historyOnly) {
    NSMutableArray<SPTPlayerTrack *> *songs = [NSMutableArray new];
    if (![tracks isKindOfClass:NSArray.class] || limit == 0) return songs;
    Class trackClass = sgTrackClass();
    if (!trackClass) return songs;
    for (SPTPlayerTrack *track in tracks) {
        if (![track isKindOfClass:trackClass]) continue;
        NSString *uri = SGQueueHistoryTrackURI(track);
        if (!uri.length) continue;
        BOOL addressable = [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:episode:"];
        if (historyOnly && !addressable) continue;
        id title = [track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil;
        BOOL hasTitle = [title isKindOfClass:NSString.class] && [title length] > 0;
        if (!hasTitle && !addressable) continue;
        [songs addObject:track];
        if (songs.count == limit) break;
    }
    return songs;
}

NSArray *SGQueueHistoryStatePast(SPTPlayerState *state) {
    NSArray *past = [state respondsToSelector:@selector(reverse)] ? state.reverse : nil;
    return [past isKindOfClass:NSArray.class] ? past : @[];
}

BOOL SGQueueHistoryCanReplay(id player) {
    if (!player) return NO;
    SEL skip = sgSkipPrevSel();
    Class optionsClass = sgSkipPrevOptionsClass();
    SEL overrideSel = sgSetOverrideRestrictionsSel();
    return [player respondsToSelector:skip] &&
        [optionsClass instancesRespondToSelector:overrideSel] &&
        sgMethodMatchesSkipPrev(object_getClass(player), skip, NULL) &&
        sgMethodMatchesOverrideRestrictions(optionsClass, overrideSel, NULL);
}

// A song of History played again, the way Spotify's previous button goes back to one (-[SPTEsperantoPlayer
// skipToPreviousTrackWithOptions:track:], 9.2.0): with its restrictions overridden, as Spotify's own skip to a song in
// the queue sends them (skipToNextTrackWithOptions:track:loggingParams: sets overrideRestrictions), and no seek.
// Spotify rewinds its History to the song, the songs after it going back to come; the page's History keeps them
// (carryTo:replaying:current:).
BOOL SGQueueHistoryReplayTrack(id player, SPTPlayerTrack *track, id *command) {
    if (!track || !player) return NO;
    SEL skip = sgSkipPrevSel();
    SEL overrideSel = sgSetOverrideRestrictionsSel();
    Class optionsClass = sgSkipPrevOptionsClass();
    char skipRet = 0, overrideArg = 0;
    if (![player respondsToSelector:skip] ||
        ![optionsClass instancesRespondToSelector:overrideSel] ||
        !sgMethodMatchesSkipPrev(object_getClass(player), skip, &skipRet)) {
        return NO;
    }
    id options = [optionsClass new];
    if (!options || !sgMethodMatchesOverrideRestrictions(object_getClass(options), overrideSel, &overrideArg)) {
        return NO;
    }
    if (overrideArg == 'B') ((void (*)(id, SEL, bool))objc_msgSend)(options, overrideSel, true);
    else ((void (*)(id, SEL, signed char))objc_msgSend)(options, overrideSel, 1);
    if (skipRet == '@') {
        id task = ((id (*)(id, SEL, id, id))objc_msgSend)(player, skip, options, track);
        if (command) *command = task;
        return task != nil;
    }
    ((void (*)(id, SEL, id, id))objc_msgSend)(player, skip, options, track);
    return YES;
}

@implementation SGQueueHistoryTracker {
    BOOL _redesigned;
    NSArray<SPTPlayerTrack *> *_tracks;
    NSArray *_rawPast;
    NSArray<SPTPlayerTrack *> *_filteredPast;
    NSMutableOrderedSet<NSString *> *_hiddenKeys;
    // A song picked on the queue (one to come, or one of History played again). Spotify keeps no record the page can
    // show for either: a song of History goes back to it by rewinding its History (the songs after it go back to come),
    // and a song of another context (autoplay's) starts a History of its own. So History as the page showed it, with
    // the song that was playing, is carried on (_carry) ahead of what Spotify records once the song picked is playing.
    // _carryTarget is the song picked; _carryPhase 0 until it plays, 1 while it plays (_carryBase follows the newest song
    // Spotify records meanwhile, all of which the carry already stands for), 2 once it has moved on (Spotify's songs
    // after _carryBase follow the carry). Let go once Spotify has recorded a whole History's worth since.
    NSArray<SPTPlayerTrack *> *_carry;
    SPTPlayerTrack *_carryTarget, *_carryFrom, *_carryBase;
    NSInteger _carryPhase;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _tracks = @[];
    _rawPast = @[];
    _hiddenKeys = [NSMutableOrderedSet orderedSet];
    return self;
}

- (instancetype)initForRedesignedQueue {
    if ((self = [self init])) _redesigned = YES;
    return self;
}

- (NSArray<SPTPlayerTrack *> *)tracks { return _tracks; }
- (NSArray *)rawPast { return _rawPast; }
- (NSArray<SPTPlayerTrack *> *)carry { return _carry; }
- (BOOL)isCarrying { return _carry != nil; }

- (NSArray<SPTPlayerTrack *> *)filteredPast {
    if (!_filteredPast) _filteredPast = SGQueueHistoryFilterTracks(_rawPast, NSUIntegerMax, YES);
    return _filteredPast;
}

// The songs Spotify recorded after the carry's base: everything it has when there was none (its History began anew),
// nothing when the base has left it (Spotify went back past it, from the lock screen or another device: the carry is
// let go in notePast:current:authoritative:).
- (NSArray<SPTPlayerTrack *> *)carriedOn:(NSArray<SPTPlayerTrack *> *)history {
    if (!_carryBase) return history;
    NSUInteger at = SGQueueHistoryLastIndexOf(history, _carryBase);
    return at == NSNotFound ? @[] : [history subarrayWithRange:NSMakeRange(at + 1, history.count - at - 1)];
}

- (void)notePast:(NSArray *)past current:(SPTPlayerTrack *)current {
    [self notePast:past current:current authoritative:NO];
}

- (void)notePast:(NSArray *)past
         current:(SPTPlayerTrack *)current
   authoritative:(BOOL)authoritative {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    if (!current) return;
    NSString *key = SGQueueHistoryTrackKey(current);
    if (key) [_hiddenKeys removeObject:key];
    if (!_carry) return;
    BOOL hasPast = [past isKindOfClass:NSArray.class] && [past count] > 0;
    BOOL isTarget = _redesigned ? sgSameURI(current, _carryTarget) : SGQueueHistorySameSong(current, _carryTarget);
    BOOL isTargetReassigned = !isTarget && _carryPhase == 0 && _carryTarget &&
        !SGQueueHistorySameSong(current, _carryFrom) && sgSameURI(current, _carryTarget);
    if (!authoritative && !hasPast) {
        if (_carryPhase < 2 && (isTarget || isTargetReassigned)) {
            _carryPhase = 1;
            if (isTargetReassigned) _carryTarget = current;
            return;
        }
        if (_carryPhase == 0) {
            if (!SGQueueHistorySameSong(current, _carryFrom)) [self resetCarry];
            return;
        }
        _carryPhase = 2;
        return;
    }
    NSArray<SPTPlayerTrack *> *history = hasPast ? SGQueueHistoryFilterTracks(past, NSUIntegerMax, YES) : @[];
    if (_carryPhase < 2 && (isTarget || isTargetReassigned)) {
        _carryPhase = 1;
        if (isTargetReassigned) _carryTarget = current;
        if (authoritative || history.count > 0) _carryBase = history.lastObject;
        return;
    }
    if (_carryPhase == 0) {
        // Not yet the song picked. Anything but the song that was playing means the pick did not take.
        if (!(_redesigned ? sgSameURI(current, _carryFrom) : SGQueueHistorySameSong(current, _carryFrom))) [self resetCarry];
        return;
    }
    _carryPhase = 2;
    // Spotify's History no longer holds the newest song it had while the song picked played: it went back past it
    // (the lock screen, another device), and what it holds now is History again.
    if (_carryBase) {
        NSUInteger at = SGQueueHistoryLastIndexOf(history, _carryBase);
        if (at == NSNotFound) {
            if (authoritative || history.count > 0) [self resetCarry];
            return;
        }
        if (history.count - at - 1 >= SGQueueHistoryMaxRows) [self resetCarry];
    } else if (history.count >= SGQueueHistoryMaxRows) {
        [self resetCarry];
    }
}

- (NSArray<SPTPlayerTrack *> *)updateWithPast:(NSArray *)past
                                      current:(SPTPlayerTrack *)current
                                    holdEmpty:(BOOL)holdEmpty {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    BOOL hasPast = [past isKindOfClass:NSArray.class] && [past count] > 0;
    BOOL hold = holdEmpty && !hasPast;
    if (!hold || _redesigned) {
        _rawPast = [past isKindOfClass:NSArray.class] ? [past copy] : @[];
        _filteredPast = nil;
    }
    BOOL carried = _carry != nil && !hold;
    NSArray<SPTPlayerTrack *> *history;
    if (hold) {
        history = _tracks;
    } else if (carried) {
        history = _carryPhase < 2 ? @[] : [self carriedOn:[self filteredPast]];
    } else {
        history = [self filteredPast];
    }
    if (!hold && history.count > SGQueueHistoryMaxRows) {
        history = [history subarrayWithRange:NSMakeRange(history.count - SGQueueHistoryMaxRows, SGQueueHistoryMaxRows)];
    }
    NSMutableArray<SPTPlayerTrack *> *reversed = [NSMutableArray arrayWithCapacity:SGQueueHistoryMaxRows];
    NSMutableSet<NSString *> *seen = carried ? [NSMutableSet setWithCapacity:SGQueueHistoryMaxRows] : nil;
    BOOL hasHidden = _hiddenKeys.count > 0;
    for (NSInteger pass = 0; pass < (carried ? 2 : 1) && reversed.count < SGQueueHistoryMaxRows; pass++) {
        NSArray<SPTPlayerTrack *> *source = (pass == 0) ? history : _carry;
        for (NSUInteger i = source.count; i-- > 0;) {
            SPTPlayerTrack *track = source[i];
            NSString *key = (hasHidden || seen) ? SGQueueHistoryTrackKey(track) : nil;
            BOOL filterHidden = hasHidden && (!_redesigned || pass == 0);
            if (key && ((filterHidden && [_hiddenKeys containsObject:key]) || (seen && [seen containsObject:key]))) continue;
            if (_redesigned ? (carried && sgSameURI(track, current)) : SGQueueHistorySameSong(track, current)) continue;
            if (seen && key) [seen addObject:key];
            [reversed addObject:track];
            if (reversed.count == SGQueueHistoryMaxRows) break;
        }
    }
    _tracks = reversed.count ? [[reversed reverseObjectEnumerator] allObjects] : @[];
    return _tracks;
}

- (void)carryTo:(SPTPlayerTrack *)target
      replaying:(SPTPlayerTrack *)replayed
        current:(SPTPlayerTrack *)current {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    if (!target) return;
    NSMutableArray<SPTPlayerTrack *> *carry = [_tracks mutableCopy];
    if (replayed) {
        NSUInteger at = [carry indexOfObjectIdenticalTo:replayed];
        if (at == NSNotFound) at = SGQueueHistoryLastIndexOf(carry, replayed);
        if (at != NSNotFound) [carry removeObjectAtIndex:at];
    }
    [carry addObjectsFromArray:SGQueueHistoryFilterTracks(current ? @[current] : @[], 1, YES)];
    _carry = [carry copy];
    _carryTarget = target;
    _carryFrom = current;
    _carryBase = nil;
    _carryPhase = 0;
}

- (void)hideTracks:(NSArray<SPTPlayerTrack *> *)tracks {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    for (SPTPlayerTrack *track in tracks) {
        NSString *key = SGQueueHistoryTrackKey(track);
        if (!key) continue;
        [_hiddenKeys removeObject:key];
        [_hiddenKeys addObject:key];
    }
    while (_hiddenKeys.count > kMaxHiddenKeys) [_hiddenKeys removeObjectAtIndex:0];
}

// Filter the displayed history window; do not backfill it with older tracks or submit a queue to Spotify.
- (void)clear {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    [self hideTracks:_tracks];
    // Before the song picked plays, the song still playing has not reached History yet: it is kept for when it does.
    if (_carry) _carry = _carryPhase == 0 ? [SGQueueHistoryFilterTracks(_carryFrom ? @[_carryFrom] : @[], 1, YES) copy] : @[];
    _tracks = @[];
    _rawPast = @[];
    _filteredPast = nil;
}

- (void)resetCarry {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    _carry = nil;
    _carryTarget = _carryFrom = _carryBase = nil;
    _carryPhase = 0;
}

- (void)reset {
    NSCAssert(NSThread.isMainThread, @"SGQueueHistoryTracker must be used on the main thread");
    _tracks = @[];
    _rawPast = @[];
    _filteredPast = nil;
    [_hiddenKeys removeAllObjects];
    [self resetCarry];
}

// What Spotify can play for a row of History, as Spotify reported it: the song in its own History, gone back to
// (`back`), or, for a row only the page keeps (a carry, see _carry), the song among those to come, skipped ahead to.
// Nil when Spotify has the song in neither: the row then plays nothing.
- (SPTPlayerTrack *)replayableTrackFor:(SPTPlayerTrack *)track
                              upcoming:(NSArray<SPTPlayerTrack *> *)upcoming
                                player:(id)player
                                  back:(BOOL *)back {
    if (back) *back = NO;
    if (!track) return nil;
    NSArray<SPTPlayerTrack *> *past = [self filteredPast];
    NSUInteger at = [past indexOfObjectIdenticalTo:track];
    if (at == NSNotFound) at = SGQueueHistoryLastIndexOf(past, track);
    NSString *uri = SGQueueHistoryTrackURI(track);
    NSString *uid = uri.length ? SGTrackUID(track) : nil;
    if (at != NSNotFound) {
        SPTPlayerTrack *pastTrack = past[at];
        if (pastTrack == track || sgSameTrackIdentity(SGQueueHistoryTrackURI(pastTrack), SGTrackUID(pastTrack), uri, uid)) {
            if (back) *back = YES;
            return pastTrack;
        }
    }
    BOOL canSkip = [player respondsToSelector:sgSkipNextSel()];
    if (canSkip || _redesigned) {
        NSUInteger byURI = NSNotFound;
        for (NSUInteger i = 0; i < upcoming.count; i++) {
            SPTPlayerTrack *candidate = upcoming[i];
            if (candidate == track) return canSkip ? candidate : nil;
            if (!uri.length) continue;
            NSString *candidateURI = SGQueueHistoryTrackURI(candidate);
            if (!sgStringsEqual(candidateURI, uri)) continue;
            NSString *candidateUID = SGTrackUID(candidate);
            if (sgStringsEqual(candidateUID ?: @"", uid ?: @"")) return canSkip ? candidate : nil;
            if (byURI == NSNotFound) byURI = i;
        }
        if (at != NSNotFound) {
            if (back) *back = YES;
            return past[at];
        }
        return canSkip && byURI != NSNotFound ? upcoming[byURI] : nil;
    }
    if (at != NSNotFound) {
        if (back) *back = YES;
        return past[at];
    }
    return nil;
}

- (SPTPlayerTrack *)replayableTrackFor:(SPTPlayerTrack *)track
                              upcoming:(NSArray<SPTPlayerTrack *> *)upcoming
                                  back:(BOOL *)back {
    return [self replayableTrackFor:track upcoming:upcoming player:SGPlayerInstance() back:back];
}

@end
