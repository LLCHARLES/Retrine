#import "LyricsWriters.h"
#import "LyricsSources.h"
#import "LyricsCache.h"
#import "Core/SGPrefs.h"
#import <CommonCrypto/CommonDigest.h>
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

NSNotificationName const SGLyricsWritersDidChangeNotification = @"spotifyglass.lyrics.writersDidChange";

enum { kSGMaxSavedWriters = 512 };
static NSMutableDictionary<NSString *, NSDictionary *> *sgWriters;
static SGLyricsRecency sgWriterOrder = {.limit = kSGMaxSavedWriters};
// Misses are session-only. Eviction of an answer must never retire a live request.
static SGLyricsRecency sgWriterMisses = {.limit = kSGMaxSavedWriters};
static NSMutableSet<NSString *> *sgFetchingWriters;

static void sgSaveWriters(void) {
    NSArray *entries = [sgWriters objectsForKeys:sgWriterOrder.keys.array notFoundMarker:@{}];
    [NSUserDefaults.standardUserDefaults setObject:entries forKey:SGKeyLyricsLyricists];
}

static NSDictionary *sgWriterEntry(NSString *track) {
    if (!sgWriters) {
        sgWriters = [NSMutableDictionary dictionary];
        sgFetchingWriters = [NSMutableSet set];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSDictionary *item in [defaults arrayForKey:SGKeyLyricsLyricists]) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSString *key = item[@"track"], *source = item[@"source"];
            if (![key isKindOfClass:NSString.class] || !key.length ||
                (![source isEqual:@"spotify"] && ![source isEqual:@"lyrics"])) continue;
            NSArray *names = SGLyricsWriterNamesExact(item[@"names"]);
            if (!names.count) continue;
            NSMutableDictionary *answer = [@{@"track": key, @"source": source, @"names": names} mutableCopy];
            if ([item[@"sheet"] isKindOfClass:NSData.class] && [item[@"sheet"] length] == CC_SHA256_DIGEST_LENGTH)
                answer[@"sheet"] = item[@"sheet"];
            SGLyricsCachePut(sgWriters, &sgWriterOrder, key, answer);
        }
    }
    if (sgWriters[track] && ![sgWriterOrder.keys.lastObject isEqual:track]) {
        SGLyricsCacheTouch(&sgWriterOrder, track);
        sgSaveWriters();
    }
    return sgWriters[track];
}

// A disk copy has no lyricist field. Identify its original words, not translations or filled variants.
static NSData *sgWriterSheetID(SGLyricsResult *sheet) {
    __block CC_SHA256_CTX hash;
    CC_SHA256_Init(&hash);
    void (^append)(NSString *) = ^(NSString *text) {
        const char *bytes = text.UTF8String ?: "";
        CC_SHA256_Update(&hash, bytes, (CC_LONG)strlen(bytes) + 1);
    };
    append(sheet.provider);
    append(sheet.recordID.stringValue);
    append(sheet.sourceChoice);
    for (SGKaraokeLine *line in sheet.karaokeLines) {
        append(SGKaraokeSourceText(line));
        append(line.backing ? SGKaraokeSourceText(line.backing) : nil);
    }
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &hash);
    return [NSData dataWithBytes:digest length:sizeof digest];
}

static void sgApplyWriters(NSString *track, NSArray *names, NSString *source, SGLyricsResult *sheet) {
    NSDictionary *entry = sgWriterEntry(track);
    if ([entry[@"source"] isEqual:@"spotify"]) return;
    if (!names.count && !entry) return;
    BOOL changed = ![entry[@"names"] isEqual:names];
    if (names.count) {
        NSMutableDictionary *answer = [@{@"track": track, @"names": names, @"source": source} mutableCopy];
        if (sheet) answer[@"sheet"] = sgWriterSheetID(sheet);
        if ([entry isEqual:answer]) return;
        SGLyricsCachePut(sgWriters, &sgWriterOrder, track, answer);
    } else {
        if (sheet.offlineCopy && [entry[@"sheet"] isEqual:sgWriterSheetID(sheet)]) {
            sheet.lyricists = entry[@"names"];
            return;
        }
        SGLyricsCacheRemove(sgWriters, &sgWriterOrder, track);
    }
    sgSaveWriters();
    if (changed) [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsWritersDidChangeNotification object:track];
}

NSArray<NSString *> *SGLyricsWritersFor(NSString *trackID) {
    return trackID.length ? sgWriterEntry(trackID)[@"names"] : nil;
}

void SGLyricsNoteWriters(NSString *trackID, NSArray<NSString *> *names) {
    if (!trackID.length) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGLyricsNoteWriters(trackID, names); });
        return;
    }
    sgApplyWriters(trackID, SGLyricsWriterNamesExact(names), @"lyrics", nil);
}

void SGLyricsInstallSheetWriters(NSString *trackID, SGLyricsResult *sheet) {
    sgApplyWriters(trackID, SGLyricsWriterNamesExact(sheet.lyricists), @"lyrics", sheet);
}

static void sgFetchSpotifyWriters(NSString *track, BOOL experimental) {
    NSString *path = [NSString stringWithFormat:@"track-credits-view/v0/%@/%@/credits",
                      experimental ? @"experimental" : @"track", track];
    SGSpotifyJSON(path, ^(id json, NSInteger status) {
        BOOL refused = status >= 400 && status < 500 && status != 401 && status != 408 && status != 425 && status != 429;
        BOOL answered = refused || status == 204 || (status == 200 && [json isKindOfClass:NSDictionary.class]);
        NSArray *names = status == 200 ? SGLyricsWritersFromSpotifyCredits(json) : nil;
        if (answered && !names.count && experimental) {
            sgFetchSpotifyWriters(track, NO);
            return;
        }
        [sgFetchingWriters removeObject:track];
        if (names.count) sgApplyWriters(track, names, @"spotify", nil);
        else if (answered) SGLyricsCacheAdmit(&sgWriterMisses, track);
    });
}

void SGLyricsRequestWriters(NSString *trackID) {
    if (!SGLyricsIsSpotifyTrackID(trackID)) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGLyricsRequestWriters(trackID); });
        return;
    }
    if ([sgWriterEntry(trackID)[@"source"] isEqual:@"spotify"] || [sgFetchingWriters containsObject:trackID]) return;
    if ([sgWriterMisses.keys containsObject:trackID]) {
        SGLyricsCacheTouch(&sgWriterMisses, trackID);
        return;
    }
    [sgFetchingWriters addObject:trackID];
    sgFetchSpotifyWriters(trackID, YES);
}
