// Accepted reports establish occurrences on main. A queued skip still needs a matching live
// occurrence on the publishing player; a list edit can reconsider it, but never resend a command.
#import "Core/SGCore.h"
#import "ArtistBlock.h"
#import "Shared/ArtistProfile/SGArtistAIBadge.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"
#import "Headers/SPTNowPlayingPlaybackController.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <os/lock.h>

static NSMapTable<id, SPTNowPlayingPlaybackControllerImplementation *> *controllers;
static os_unfair_lock controllerLock = OS_UNFAIR_LOCK_INIT;
static const NSUInteger kMaxSkips = 5;
static const NSTimeInterval kSkipWindowSeconds = 10;

NSArray<NSDictionary *> *SGPlayingArtists(void) {
    return SGArtistsOfTrack(SGPlayerState().track);
}

static NSSet<NSString *> *eligibleCredits(SPTPlayerTrack *track) {
    if (!SGFlag(SGKeyArtistBlock, NO)) return [NSSet set];
    NSMutableSet *credits = [NSMutableSet set];
    BOOL featured = SGFlag(SGKeyArtistBlockFeatured, NO);
    for (NSDictionary *artist in SGArtistsOfTrack(track)) {
        [credits addObject:artist[SGArtistURI]];
        if (!featured) break;
    }
    return credits;
}

static BOOL blocked(SPTPlayerTrack *track, NSString *songEdit, NSString *artistEdit) {
    NSString *uri = SGURIString(track.URI);
    if (!uri.length) return NO;
    if (songEdit) return [songEdit isEqual:SGSongMenuCanonicalURI(uri)] && SGSongBlocked(uri);
    if (!artistEdit && SGSongBlocked(uri)) return YES;
    for (NSString *credit in eligibleCredits(track)) {
        if ((!artistEdit || [artistEdit isEqual:credit]) && SGArtistBlocked(credit)) return YES;
    }
    return NO;
}

static NSString *mainArtist(SPTPlayerTrack *track) {
    if (!SGSpotifyValidURI(SGSongMenuCanonicalURI(SGURIString(track.URI)), @"track") || ![track respondsToSelector:@selector(artistURI)]) return nil;
    NSString *uri = SGURIString(track.artistURI);
    if (!uri && [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class])
        uri = SGURIString(track.metadata[@"artist_uri"]);
    return SGSpotifyValidURI(uri, @"artist") ? uri : nil;
}

static NSNumber *artistDecision(NSString *uri) {
    NSDictionary *overrides = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyArtistAIOverrides];
    NSNumber *answer = SGArtistAIAnswer(uri);
    if (!answer && !SGArtistAIOverrideValid(uri, overrides[uri])) return nil;
    return @(SGArtistIsAI(uri, overrides, NO, answer.boolValue));
}

typedef NS_ENUM(NSInteger, SGPersona) { personaNone, personaConfirmed, personaLikely };

static BOOL readPersona(NSArray<SGPBField *> *fields, SGPersona *persona) {
    enum { kFacts = 2, kAIPersona = 7 };
    for (SGPBField *field in fields) {
        if (field.number != kFacts) continue;
        NSArray *fact = SGPBParse(field.payload);
        if (field.wire != 2 || !fact) return NO;
        SGPBField *marker = SGPBFirst(fact, kAIPersona);
        if (!marker) continue;
        NSArray<SGPBField *> *choice = SGPBParse(marker.payload);
        if (marker.wire != 2 || !choice) return NO;
        if (!choice.count) continue;
        SGPBField *value = choice.firstObject;
        if (choice.count != 1 || value.wire != 2 || value.payload.length) return NO;
        if (value.number == personaConfirmed) *persona = personaConfirmed;
        else if (value.number == personaLikely && *persona == personaNone) *persona = personaLikely;
    }
    return YES;
}

static NSNumber *artistVerdict(NSData *data, NSString *artist, NSInteger status) {
    NSSet *wanted = [NSSet setWithObject:artist];
    __block BOOL biography = NO, disclosed = NO, facts = NO, validFacts = NO, notFound = NO;
    __block NSUInteger length = 0;
    __block SGPersona persona = personaNone;
    NSString *bioError = SGSpotifyVisitEntities(data, wanted, SGSpotifyArtistV4, @"Artist",
        ^BOOL(NSString *uri, NSArray *fields) {
            enum { kArtistBiography = 12, kBiographyText = 1 };
            biography = YES;
            for (SGPBField *bio in fields) {
                if (bio.number != kArtistBiography) continue;
                NSArray *message = SGPBParse(bio.payload);
                SGPBField *field = SGPBFirst(message, kBiographyText);
                NSString *text = SGPBText(field);
                if (bio.wire != 2 || !message || (field && !text)) { biography = NO; break; }
                length += text.length;
                disclosed |= SGArtistAIDisclosed(text);
            }
            return YES;
        });
    NSString *factsError = SGSpotifyVisitEntityStatuses(data, wanted, SGSpotifyCreatorArtistFacts, @"GetArtistFactsResponse", YES,
        ^(NSString *uri, uint64_t code) { notFound = uri && code == 404; },
        ^BOOL(NSString *uri, NSArray *fields) {
            facts = YES;
            validFacts = readPersona(fields, &persona);
            if (!validFacts) persona = personaNone;
            return YES;
        });
    BOOL positive = SGArtistIsAI(artist, nil, persona == personaConfirmed || persona == personaLikely, disclosed);
    BOOL absent = [factsError isEqual:SGSpotifyNoMatchingEntries] || (!factsError && notFound);
    BOOL negative = !bioError && biography && (absent || (!factsError && validFacts));
    SGLog(@"AI skip: http=%ld artist=%d facts=%d persona=%@ bioLength=%lu verdict=%@",
          (long)status, biography, facts, persona == personaConfirmed ? @"confirmed" : persona == personaLikely ? @"likely" : @"none",
          (unsigned long)length, positive ? @"yes" : negative ? @"no" : @"unknown");
    return positive || negative ? @(positive) : nil;
}

static NSString *instanceID(id object, NSString *name) {
    if (!SGWGMethodMatches(class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)), "@", @[])) return nil;
    id value = [object valueForKey:name];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static BOOL differs(NSString *a, NSString *b) { return a && b && ![a isEqual:b]; }

enum { confirmURI = 1, confirmPlayback = 2, confirmUID = 4 };

typedef NS_ENUM(NSInteger, SGSkipReason) { skipNone, skipBlock, skipAI };

@interface SGSkipObserver : NSObject <SGPlayerStateObserver>
@end

@implementation SGSkipObserver {
    __weak id<SPTPlayer> _source;
    NSString *_uri, *_playback, *_uid;
    uint64_t _serial;
    BOOL _sent, _sentWithAI, _hasBlocks, _skipAI;
    NSString *_mainArtist;
    dispatch_block_t _cancelLookup;
    unsigned _needsConfirmation;
    NSSet<NSString *> *_credits;
    NSMutableArray<NSNumber *> *_times;
}

- (SGSkipReason)shouldSkip:(SPTPlayerTrack *)track song:(NSString *)song artist:(NSString *)artist {
    if (_hasBlocks && blocked(track, song, artist)) return skipBlock;
    return _skipAI && !song && !artist && _mainArtist && [_mainArtist isEqual:mainArtist(track)] && artistDecision(_mainArtist).boolValue ? skipAI : skipNone;
}

- (void)considerSong:(NSString *)song artist:(NSString *)artist {
    if (_sent || !_uri || ![self shouldSkip:SGPlayerState().track song:song artist:artist]) return;
    uint64_t serial = _serial;
    dispatch_async(dispatch_get_main_queue(), ^{
        id<SPTPlayer> player = self->_source;
        if (serial != self->_serial || self->_sent || !player || player != SGPublishedPlayer()
            || ![self shouldSkip:SGPlayerState().track song:song artist:artist]) return;
        os_unfair_lock_lock(&controllerLock);
        SPTNowPlayingPlaybackControllerImplementation *controller = [controllers objectForKey:player];
        os_unfair_lock_unlock(&controllerLock);
        Class cls = object_getClass(player);
        dispatch_block_t command = nil;
        if (controller) {
            if (controller.canSkipNext) command = ^{ [controller skipToNextWhileDragging:NO]; };
        } else if (SGWGMethodMatches(class_getInstanceMethod(cls, @selector(skipToNextTrackWithOptions:)), "@", @[@"@"])) {
            command = ^{ [player skipToNextTrackWithOptions:nil]; };
        } else if (SGWGMethodMatches(class_getInstanceMethod(cls, @selector(skipToNextTrack)), "v", @[])) {
            command = ^{ [player skipToNextTrack]; };
        }
        if (![player respondsToSelector:@selector(state)]) return;
        SPTPlayerState *live = player.state;
        if (serial != self->_serial) return;
        if (![self->_uri isEqual:SGURIString(live.track.URI)]) {
            self->_needsConfirmation |= confirmURI;
            return;
        }
        self->_needsConfirmation &= ~confirmURI;
        NSString *playback = instanceID(live, @"playbackId"), *uid = instanceID(live.track, @"UID");
        if (differs(playback, self->_playback)) self->_needsConfirmation |= confirmPlayback;
        else if ([playback isEqual:self->_playback]) self->_needsConfirmation &= ~confirmPlayback;
        if (differs(uid, self->_uid)) self->_needsConfirmation |= confirmUID;
        else if ([uid isEqual:self->_uid]) self->_needsConfirmation &= ~confirmUID;
        if (self->_needsConfirmation) return;
        if (!command) return;
        SGSkipReason reason = [self shouldSkip:live.track song:song artist:artist];
        if (!reason) return;
        if (serial != self->_serial || self->_sent) return;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (!self->_times) self->_times = [NSMutableArray array];
        while (self->_times.count && now - self->_times.firstObject.doubleValue >= kSkipWindowSeconds)
            [self->_times removeObjectAtIndex:0];
        if (self->_times.count >= kMaxSkips) return;
        self->_sent = YES;
        self->_sentWithAI = self->_skipAI;
        [self->_times addObject:@(now)];
        command();
        if (reason == skipAI) SGLog(@"AI skip: sent");
    });
}

- (void)lookupArtist:(NSString *)artist {
    if (_cancelLookup) _cancelLookup();
    _cancelLookup = nil;
    if (!artist || artistDecision(artist)) return;
    uint64_t serial = _serial;
    NSData *body = SGSpotifyExtensionRequest(@[artist], @[@(SGSpotifyArtistV4), @(SGSpotifyCreatorArtistFacts)]);
    _cancelLookup = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSNumber *answer = artistVerdict(!error && status == 200 ? data : nil, artist, status);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self->_skipAI || serial != self->_serial || ![self->_mainArtist isEqual:artist]) return;
            self->_cancelLookup = nil;
            if (!answer) return;
            SGArtistRememberAI(artist, answer.boolValue);
            if (answer.boolValue) [self considerSong:nil artist:nil];
        });
    });
}

- (void)aiChanged:(NSString *)artist {
    _skipAI = SGFlag(SGKeyArtistAISkip, NO);
    if (!_skipAI) {
        if (_mainArtist) [self lookupArtist:nil];
        _mainArtist = nil;
        return;
    }
    if (!artist) {
        _mainArtist = nil;
        [self playerStateDidReport:SGPlayerState()];
    }
    else if ([artist isEqual:_mainArtist]) [self considerSong:nil artist:nil];
}

- (void)listsChangedForSong:(NSString *)song artist:(NSString *)artist {
    _hasBlocks = SGBlockedSongs().count || SGBlockedArtists().count;
    if (!_hasBlocks) return;
    if (!_uri || _sentWithAI) [self playerStateDidReport:SGPlayerState()];
    else [self considerSong:song artist:artist];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!_hasBlocks && !_skipAI) {
        if (_sentWithAI) return;
        if (_uri) {
            ++_serial;
            _uri = nil;
        }
        return;
    }
    id<SPTPlayer> source;
    if (!SGCurrentPlayerPublication(state, &source)) return;
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    NSString *playback = instanceID(state, @"playbackId"), *uid = instanceID(track, @"UID");
    BOOL boundary = source != _source || !(uri == _uri || [uri isEqual:_uri]) || differs(playback, _playback) || differs(uid, _uid);
    if (boundary) {
        ++_serial;
        _source = source;
        _uri = [uri copy];
        _uid = _playback = nil;
        _sent = _sentWithAI = _needsConfirmation = NO;
    }
    if (!_uri.length) {
        if (_mainArtist) [self lookupArtist:nil];
        _mainArtist = nil;
        return;
    }
    if (playback) _playback = [playback copy];
    if (uid) _uid = [uid copy];
    if (_sent) return;
    NSSet *credits = eligibleCredits(track);
    BOOL changed = ![credits isEqual:_credits];
    _credits = credits;
    if (_skipAI) {
        NSString *main = mainArtist(track);
        BOOL newArtist = main != _mainArtist && ![main isEqual:_mainArtist];
        _mainArtist = [main copy];
        if (boundary || newArtist) [self lookupArtist:main];
        changed |= newArtist;
    }
    if (boundary || changed || _needsConfirmation) {
        _needsConfirmation &= ~confirmURI;
        if (playback) _needsConfirmation &= ~confirmPlayback;
        if (uid) _needsConfirmation &= ~confirmUID;
        [self considerSong:nil artist:nil];
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {}
@end

static void onMain(dispatch_block_t work) {
    if (NSThread.isMainThread) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

%group SkipController
%hook SPTNowPlayingPlaybackControllerImplementation
- (id)initWithPlayer:(id)player testManager:(id)manager inStreamClient:(id)client {
    id controller = %orig;
    if (player && controller) {
        os_unfair_lock_lock(&controllerLock);
        if (!controllers) controllers = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                                              valueOptions:NSPointerFunctionsWeakMemory];
        [controllers setObject:controller forKey:player];
        os_unfair_lock_unlock(&controllerLock);
    }
    return controller;
}
%end
%end

%ctor {
    Class cls = NSClassFromString(@"SPTNowPlayingPlaybackControllerImplementation");
    if (SGWGMethodMatches(class_getInstanceMethod(cls, @selector(initWithPlayer:testManager:inStreamClient:)), "@", @[@"@", @"@", @"@"])
        && SGWGMethodMatches(class_getInstanceMethod(cls, @selector(canSkipNext)), @encode(BOOL), @[])
        && SGWGMethodMatches(class_getInstanceMethod(cls, @selector(skipToNextWhileDragging:)), "v", @[@(@encode(BOOL))])) {
        %init(SkipController);
    }
    onMain(^{
        static SGSkipObserver *observer;
        observer = [SGSkipObserver new];
        SGAddPlayerStateObserver(observer);
        [observer listsChangedForSong:nil artist:nil];
        [observer aiChanged:nil];
        [NSNotificationCenter.defaultCenter addObserverForName:SGArtistAIChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
            onMain(^{ [observer aiChanged:note.object]; });
        }];
        for (NSString *name in @[SGBlockedSongsDidChangeNotification, SGBlockedArtistsDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                NSString *edit = [note.object copy];
                if (!edit.length) return;
                BOOL song = [name isEqual:SGBlockedSongsDidChangeNotification];
                onMain(^{ [observer listsChangedForSong:song ? edit : nil artist:song ? nil : edit]; });
            }];
        }
    });
}
