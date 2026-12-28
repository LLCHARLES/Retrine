#include <sys/stat.h>
#include "build/settings/Sing.m"
#import "Shared/ModelDownload/SGModelStore.h"
#import "../harness-fail.h"

@interface SPTPlayerTrack ()
@property (nonatomic, copy) id URI;
@end
@implementation SPTPlayerTrack
@synthesize URI;
@dynamic artistURI, artistName, trackTitle, metadata, provider, UID;
@end

@interface SongOptions : NSObject
@property (nonatomic) BOOL repeatingTrack, repeatingContext;
@end
@implementation SongOptions
@end

@interface SongState : NSObject
@property (nonatomic, strong) NSArray *future;
@property (nonatomic, strong) SongOptions *options;
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic) double position, duration, playbackSpeed;
@property (nonatomic, strong) NSDate *timestamp;
@property (nonatomic) BOOL isPaused, isPlaying, isLoading;
@end
@implementation SongState
- (double)positionAsOfTimestamp { return self.position; }
@end

static SongState *sg_state;
SPTPlayerState *SGPlayerState(void) { return (id)sg_state; }

static SPTPlayerTrack *trackNamed(NSString *name) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    track.URI = name;
    return track;
}

static void plays(NSString *name, double at, NSString *next) {
    sg_state = [SongState new];
    sg_state.track = trackNamed(name);
    sg_state.future = next ? @[trackNamed(next)] : @[];
    sg_state.options = [SongOptions new];
    sg_state.duration = 180;
    sg_state.isPaused = YES;
    sg_state.playbackSpeed = 1;
    sg_state.position = at;
    sg_state.timestamp = NSDate.date;
}

static void waitUntil(BOOL (^done)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done() && deadline.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
    HARNESS_CHECK(done());
}

static BOOL needs(void) {
    updateSongs();
    waitUntil(^BOOL { return !sg_opening.count; });
    updateSongs();
    return modelNeeded();
}

static void keep(NSString *name, double to) {
    __block BOOL done = NO;
    SGSingCacheOpen(name, SGSingModelIdentity(SGSingModelURLs()), 1, ^(SGSingSong *song) {
        static uint8_t prints[kSGSingMostRecordFrames * kSGSingPrintBytes], masks[kSGSingMostRecordFrames * kSGSingMaskBands * 2];
        int segment = [song addSegmentAt:0], frames = (int)(to * kSGSingRate / kSGSingMaskHop);
        for (int at = 0; at < frames; at += kSGSingMostRecordFrames)
            [song addFrames:MIN(kSGSingMostRecordFrames, frames - at) from:at to:segment prints:prints masks:masks];
        [song flush];
        done = YES;
    });
    waitUntil(^BOOL { return done; });
}

static void standInModel(void) {
    NSURL *folder = [SGSingModels().folder URLByAppendingPathComponent:@"separator-light.mlmodelc"];
    NSDictionary *sizes = @{@"metadata.json": @2383, @"coremldata.bin": @484, @"analytics/coremldata.bin": @243, @"model.mil": @715945, @"weights/weight.bin": @30040968};
    for (NSString *name in sizes) {
        NSURL *file = [folder URLByAppendingPathComponent:name];
        [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        HARNESS_CHECK([NSData.data writeToURL:file atomically:YES]);
        HARNESS_CHECK(!truncate(file.fileSystemRepresentation, [sizes[name] longLongValue]));
    }
}

int main(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSString *key in defaults.dictionaryRepresentation.allKeys)
            if ([key hasPrefix:@"spotifyglass.sing"] || [key hasPrefix:@"retrine.sing"] || [key hasPrefix:@"spotifyglass.stage"]) [defaults removeObjectForKey:key];
        SGPrefsChanged();
        standInModel();
        [defaults setObject:@(SGSingModelLight) forKey:SGKeySingModel];
        SGPrefsChanged();
        HARNESS_CHECK(SGSingModelCurrentState() == SGSingModelReady && SGSingModelIdentity(SGSingModelURLs()).length == 5 * 16);
        NSString *whole = @"spotify:track:whole", *other = @"spotify:track:other", *part = @"spotify:track:part", *fresh = @"spotify:track:new";
        keep(whole, 179);
        keep(other, 179);
        keep(part, 100);
        atomic_store(&sg_engine, SGSingEngineCreate());
        SGSetEnabled(SGKeySing, YES);
        sg_active = YES;

        plays(whole, 10, nil);
        updateSongs();
        HARNESS_CHECK(!modelNeeded() && !needs());
        plays(part, 10, nil);
        HARNESS_CHECK(!needs());
        plays(part, 80, nil);
        HARNESS_CHECK(needs());
        plays(part, 120, nil);
        HARNESS_CHECK(needs());
        plays(fresh, 0, nil);
        HARNESS_CHECK(needs());
        plays(whole, 100, fresh);
        HARNESS_CHECK(!needs());
        plays(whole, 130, fresh);
        HARNESS_CHECK(!needs());
        plays(whole, 160, fresh);
        HARNESS_CHECK(needs());
        plays(whole, 130, fresh);
        HARNESS_CHECK(needs());
        plays(whole, 160, other);
        HARNESS_CHECK(!needs());
        plays(whole, 20, fresh);
        needs();
        sg_leaving = YES;
        HARNESS_CHECK(modelNeeded());
        plays(whole, 20, nil);
        HARNESS_CHECK(!needs());
        sg_leaving = NO;

        plays(whole, 170, other);
        needs();
        unsigned was = sg_playing.serial, next = sg_following.serial;
        plays(other, 0, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial == next && sg_before.serial == was && [sg_before.track isEqualToString:whole]);
        plays(other, 60, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial != next && !sg_before.track);
        was = sg_playing.serial;
        plays(other, 60.8, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial == was);
        plays(whole, 170, nil);
        sg_state.options.repeatingTrack = YES;
        needs();
        was = sg_playing.serial;
        next = sg_following.serial;
        plays(whole, 0, nil);
        sg_state.options.repeatingTrack = YES;
        HARNESS_CHECK(!needs() && sg_playing.serial == next && sg_before.serial == was && sg_songs.count == 1);
        SGSingCommandBegin(NULL, whole, 0, CFAbsoluteTimeGetCurrent());
        plays(part, 150, nil);
        updateSongs();
        HARNESS_CHECK(!modelNeeded() && [sg_playing.track isEqualToString:whole]);
        SGSingCommandFinish(SGSingCommandRead());
        HARNESS_CHECK(needs());
        plays(whole, 20, nil);
        needs();
        [defaults setObject:@(SGSingModelFull) forKey:SGKeySingModel];
        SGPrefsChanged();
        updateSongs();
        HARNESS_CHECK(!sg_songsModel && !sg_songs.count && modelNeeded());
        [defaults setObject:@(SGSingModelLight) forKey:SGKeySingModel];
        SGPrefsChanged();
        HARNESS_CHECK(!needs());
        was = sg_playing.serial;
        SGSingForgetSongs();
        HARNESS_CHECK(sg_playing.serial != was && [sg_playing.track isEqualToString:whole]);
        HARNESS_CHECK(needs() && !SGSingCacheSummary());
        SGSingSong *current = sg_songs[whole];
        uint8_t print[kSGSingPrintBytes] = {0}, mask[kSGSingMaskBands * 2 * kSGSingMostStems] = {0};
        [current addFrames:1 from:0 to:[current addSegmentAt:0] prints:print masks:mask];
        SGRestartPrepareExit();
        HARNESS_CHECK(SGSingCacheSummary().length);

        // Manifest persistence, metadata, reconciliation, single-entry delete, Save/Use toggles, storage limit.
        SGSingForgetSongs();
        SGSingCacheWait();
        HARNESS_CHECK(SGSingCacheEntries().count == 0);
        __block BOOL openedMeta = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:meta1", @"Song One", @"Artist A", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[kSGSingMostRecordFrames * kSGSingPrintBytes], m[kSGSingMostRecordFrames * kSGSingMaskBands * 2];
            int seg = [song addSegmentAt:0];
            [song addFrames:64 from:0 to:seg prints:p masks:m];
            [song flush];
            openedMeta = YES;
        });
        waitUntil(^BOOL { return openedMeta; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *entries = SGSingCacheEntries();
        HARNESS_CHECK(entries.count == 1 && [entries[0].title isEqualToString:@"Song One"] && [entries[0].artist isEqualToString:@"Artist A"] && entries[0].bytes > 0);
        NSString *firstFile = entries[0].filename;
        // Single-entry delete removes only that entry.
        __block BOOL deletedOne = NO;
        SGSingForgetSong(firstFile, ^{ deletedOne = YES; });
        waitUntil(^BOOL { return deletedOne; });
        HARNESS_CHECK(SGSingCacheEntries().count == 0);

        // Save/Use toggles.
        keep(whole, 179);
        SGSingCacheWait();
        SGSetEnabled(SGKeySingMasksUse, NO);
        SGSingMasksSettingsChanged();
        plays(whole, 10, nil);
        HARNESS_CHECK(needs());
        SGSetEnabled(SGKeySingMasksUse, YES);
        SGSetEnabled(SGKeySingMasksSave, NO);
        SGSingMasksSettingsChanged();
        plays(whole, 10, nil);
        HARNESS_CHECK(!needs());
        SGSetEnabled(SGKeySingMasksSave, YES);
        SGSingMasksSettingsChanged();

        // 6-stem Mute/Solo/Reset & Stage Spread/Seat presets.
        SGSetSingStemMuted(SGSingStemGuitar, YES);
        HARNESS_CHECK(SGSingStemMuted(SGSingStemGuitar));
        SGSetSingSoloStem(SGSingStemPiano);
        HARNESS_CHECK(SGSingSoloStem() == SGSingStemPiano);
        SGSingResetMixer();
        HARNESS_CHECK(!SGSingStemMuted(SGSingStemGuitar) && SGSingSoloStem() == -1 && fabsf(SGSingLevel() - 1.0f) < 0.001f);

        SGSetStageSpread(SGStageVoice, 1.5f);
        HARNESS_CHECK(fabsf(SGStageSpreadOf(SGStageVoice) - 1.5f) < 0.001f && SGStageSeatNow() == SGStageSeatCustom);
        SGApplyStageSeat(SGStageSeatFrontRow);
        HARNESS_CHECK(SGStageSeatNow() == SGStageSeatFrontRow && SGStageVenueNow() == SGStageVenueClub);
        SGStageResetAll();
        HARNESS_CHECK(SGStageSeatNow() == SGStageSeatCustom && SGStageVenueNow() == SGStageVenueOff && fabsf(SGStageSpreadOf(SGStageVoice) - 1.0f) < 0.001f);

        // B4: Atomic replacement write (failed replacement preserves prior file & manifest; successful updates both).
        NSURL *atomicDir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        __block BOOL wroteOrig = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Original Title", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[64 * kSGSingPrintBytes], m[64 * kSGSingMaskBands * 2];
            memset(p, 0x11, sizeof p);
            memset(m, 0x22, sizeof m);
            [song addFrames:64 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            wroteOrig = YES;
        });
        waitUntil(^BOOL { return wroteOrig; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *origEntries = SGSingCacheEntries();
        HARNESS_CHECK(origEntries.count == 1 && [origEntries[0].title isEqualToString:@"Original Title"] && origEntries[0].bytes > 0);
        long long origBytes = origEntries[0].bytes;
        // Make cache dir read-only so sibling temp file creation fails; prior .sing & manifest must survive intact.
        HARNESS_CHECK(chmod(atomicDir.fileSystemRepresentation, 0500) == 0);
        __block SGSingSong *replaceSong = nil;
        __block BOOL triedReplace = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Failed Replace", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, NO, YES, ^(SGSingSong *song) {
            static uint8_t p[16 * kSGSingPrintBytes], m[16 * kSGSingMaskBands * 2];
            replaceSong = song;
            [song addFrames:16 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            triedReplace = YES;
        });
        waitUntil(^BOOL { return triedReplace; });
        SGSingCacheWait();
        // Second flush on the same SGSingSong while still read-only must ALSO fail atomically without appending.
        {
            static uint8_t p2[8 * kSGSingPrintBytes], m2[8 * kSGSingMaskBands * 2];
            [replaceSong addFrames:8 from:16 to:0 prints:p2 masks:m2];
            [replaceSong flush];
        }
        SGSingCacheWait();
        HARNESS_CHECK(chmod(atomicDir.fileSystemRepresentation, 0700) == 0);
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        NSArray<SGSingMaskManifestEntry *> *afterFail = SGSingCacheEntries();
        HARNESS_CHECK(afterFail.count == 1 && [afterFail[0].title isEqualToString:@"Original Title"] && afterFail[0].bytes == origBytes);
        // Once writable again, a subsequent flush on the SAME SGSingSong must still atomically replace (not append).
        {
            static uint8_t p3[8 * kSGSingPrintBytes], m3[8 * kSGSingMaskBands * 2];
            [replaceSong addFrames:8 from:24 to:0 prints:p3 masks:m3];
            [replaceSong flush];
        }
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *afterSameSong = SGSingCacheEntries();
        HARNESS_CHECK(afterSameSong.count == 1 && [afterSameSong[0].title isEqualToString:@"Failed Replace"]
                      && afterSameSong[0].bytes > 0 && afterSameSong[0].bytes < origBytes);
        replaceSong = nil;
        // Now succeed replacement on a fresh open when writable.
        __block BOOL okReplace = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Updated Title", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, NO, YES, ^(SGSingSong *song) {
            static uint8_t p[32 * kSGSingPrintBytes], m[32 * kSGSingMaskBands * 2];
            [song addFrames:32 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            okReplace = YES;
        });
        waitUntil(^BOOL { return okReplace; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *afterOk = SGSingCacheEntries();
        HARNESS_CHECK(afterOk.count == 1 && [afterOk[0].title isEqualToString:@"Updated Title"] && afterOk[0].bytes > 0);

        // B5: Corrupt manifest.json ("bytes": null, mismatched embedded "filename") reconciles safely and deletes only true disk key.
        __block BOOL wroteSecond = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic2", @"Second Track", @"Artist 2", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[32 * kSGSingPrintBytes], m[32 * kSGSingMaskBands * 2];
            [song addFrames:32 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            wroteSecond = YES;
        });
        waitUntil(^BOOL { return wroteSecond; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *both = SGSingCacheEntries();
        HARNESS_CHECK(both.count == 2);
        NSString *fileA = both[0].filename, *fileB = both[1].filename;
        NSDictionary *corrupt = @{
            @"version": @1,
            @"entries": @{
                fileA: @{@"filename": fileB, @"bytes": NSNull.null, @"stems": @"bad", @"savedSeconds": NSNull.null, @"title": @123},
                fileB: @{@"filename": fileB, @"bytes": @(both[1].bytes), @"title": @"Second Track"},
            },
        };
        NSData *corruptJSON = [NSJSONSerialization dataWithJSONObject:corrupt options:0 error:nil];
        HARNESS_CHECK([corruptJSON writeToURL:[atomicDir URLByAppendingPathComponent:@"manifest.json"] atomically:YES]);
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        NSArray<SGSingMaskManifestEntry *> *reconciled = SGSingCacheEntries();
        HARNESS_CHECK(reconciled.count == 2);
        SGSingMaskManifestEntry *entryA = nil, *entryB = nil;
        for (SGSingMaskManifestEntry *e in reconciled) {
            if ([e.filename isEqualToString:fileA]) entryA = e;
            if ([e.filename isEqualToString:fileB]) entryB = e;
        }
        HARNESS_CHECK(entryA && entryB && entryA.bytes > 0 && entryA.stems >= 1 && entryA.title == nil);
        __block BOOL deletedA = NO;
        SGSingForgetSong(entryA.filename, ^{ deletedA = YES; });
        waitUntil(^BOOL { return deletedA; });
        NSArray<SGSingMaskManifestEntry *> *remaining = SGSingCacheEntries();
        HARNESS_CHECK(remaining.count == 1 && [remaining[0].filename isEqualToString:fileB]);
        [NSFileManager.defaultManager removeItemAtURL:atomicDir error:nil];

        puts("PASS saved Karaoke: load demand, repeat, skip, model change, deletion, manifest, toggles, mixer mute/solo, stage spread/seat, atomic replace, corrupt manifest");
        fflush(stdout);
        _exit(0);
    }
}
