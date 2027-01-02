#import "SGAutoMixStructure.h"
#import "SGAutoMixPlanner.h"
#import "AutoMix.h"
#import "Core/SGPrefs.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSourceState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#if SG_DRIVER
#import "Core/SGLog.h"
#endif

static double value(id number) {
    return [number isKindOfClass:NSNumber.class] ? [number doubleValue] : NAN;
}

@implementation SGAutoMixSongMap {
    double _tempo, _entry, _exit;
    NSArray<NSNumber *> *_bars;
}

+ (instancetype)read:(id)analysis {
    if (![analysis isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *track = analysis[@"track"];
    NSArray *bars = analysis[@"bars"], *sections = analysis[@"sections"];
    if (![track isKindOfClass:NSDictionary.class] || ![bars isKindOfClass:NSArray.class] ||
        ![sections isKindOfClass:NSArray.class]) return nil;
    double duration = value(track[@"duration"]), tempo = value(track[@"tempo"]);
    if (!(isfinite(duration) && duration > 0 && isfinite(tempo) && tempo > 0)) return nil;
    NSMutableArray *grid = [NSMutableArray array];
    for (NSDictionary *bar in bars) {
        if (![bar isKindOfClass:NSDictionary.class]) continue;
        double start = value(bar[@"start"]);
        if (start >= 0 && start < duration && (!grid.count || start > [grid.lastObject doubleValue])) [grid addObject:@(start)];
    }
    if (!grid.count) return nil;
    SGAutoMixSongMap *map = [self new];
    map->_duration = duration;
    map->_tempo = tempo;
    map->_bars = grid;
    double loudest = -INFINITY, previous = -1;
    for (NSDictionary *section in sections) {
        if (![section isKindOfClass:NSDictionary.class]) return nil;
        double start = value(section[@"start"]), level = value(section[@"loudness"]);
        if (!isfinite(level) || !(start >= 0 && start > previous && start < duration)) return nil;
        previous = start;
        loudest = fmax(loudest, level);
    }
    for (NSUInteger i = 0; i < sections.count; ++i) {
        double start = value(sections[i][@"start"]), level = value(sections[i][@"loudness"]);
        if (level >= loudest - 3)
            map->_exit = i + 1 < sections.count ? value(sections[i + 1][@"start"]) : duration;
        if (!map->_entry && i && start >= 8 && start < duration / 2 && level >= loudest - 2)
            map->_entry = start;
    }
    return map;
}

- (double)snap:(double)time minimum:(double)minimum maximum:(double)maximum {
    double nearest = time, distance = INFINITY;
    if (time == minimum || time == maximum) return time;
    for (NSNumber *bar in _bars) {
        double start = bar.doubleValue;
        if (start > maximum) break;
        if (start >= minimum && fabs(start - time) < distance) {
            nearest = start;
            distance = fabs(start - time);
        }
    }
    return nearest;
}

- (SGAutoMixStructure)structureForExit:(BOOL)exit seconds:(double)seconds {
    double end = _duration - seconds;
    double cue = exit ? (_exit >= _duration / 2 && _exit < end - 1 ? _exit : end) : _entry;
    return (SGAutoMixStructure){_duration, [self snap:cue minimum:exit ? seconds : 0 maximum:end], _tempo};
}
@end

@interface SGAutoMixTrack : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) SGAutoMixSongMap *map;
@property (nonatomic) SGAutoMixGrid *grid;
@property (nonatomic) BOOL requested;
@end
@implementation SGAutoMixTrack @end

static NSMutableDictionary<NSString *, SGAutoMixTrack *> *maps;
static NSArray *plannedInputs;
static SGAutoMixPlan cached;

SGAutoMixSongMap *SGAutoMixMap(NSString *uri) {
    return uri ? maps[uri].map : nil;
}

#if SG_DRIVER
BOOL SGAutoMixHasGrid(NSString *uri) {
    return uri && maps[uri].grid;
}
#endif

static NSData *sung(NSArray *lines) {
    NSMutableData *ranges = [NSMutableData data];
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone || !line.words.count || line.end <= line.start) continue;
        SGAutoMixSung range = {line.start / 1000., line.end / 1000.};
        [ranges appendBytes:&range length:sizeof range];
    }
    return ranges;
}

BOOL SGAutoMixSongPlan(NSString *from, NSString *to, double duration, double nextDuration,
                       uint64_t recent, SGAutoMixPlan *result) {
    SGAutoMixGrid *a = maps[from].grid, *b = maps[to].grid;
    if (!a || !b || !(duration > 0 && nextDuration > 0)) return NO;
    NSArray *lyricsA = SGKaraokeInstalledLines(maps[from].identifier);
    NSArray *lyricsB = SGKaraokeInstalledLines(maps[to].identifier);
    NSArray *inputs = @[a, b, @(duration), @(nextDuration), lyricsA ?: NSNull.null, lyricsB ?: NSNull.null, @(recent)];
    if (![inputs isEqual:plannedInputs]) {
        plannedInputs = inputs;
        NSData *left = sung(lyricsA), *right = sung(lyricsB);
        if (!SGAutoMixChoose((SGAutoMixSong){a, duration, left}, (SGAutoMixSong){b, nextDuration, right}, recent, &cached))
            cached = (SGAutoMixPlan){0};
    }
    if (!cached.seconds) return NO;
    *result = cached;
    return YES;
}

static void requestGrids(NSArray<NSString *> *uris) {
    NSDictionary *pending = maps.copy;
    NSData *body = SGSpotifyExtensionRequest(uris, @[@(SGAutoMixGridKind), @(SGAutoMixAttributesKind), @(SGAutoMixWaveKind)]);
    SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
#if SG_DRIVER
        if (error || status != 200) SGLog(@"automix probe: metadata HTTP %ld error %ld", (long)status, (long)error.code);
#endif
        if (error || status != 200) {
            // The next report asks again, but not at once: offline, each of them would send another request.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                for (NSString *uri in uris) if (maps[uri] == pending[uri]) maps[uri].requested = NO;
            });
            return;
        }
        NSDictionary *values = SGAutoMixMetadataValues(data);
        NSMutableDictionary *grids = [NSMutableDictionary dictionary];
        for (NSString *uri in uris) {
            grids[uri] = [SGAutoMixGrid decode:values[uri]];
#if SG_DRIVER
            NSDictionary<NSNumber *, NSData *> *fields = values[uri];
            SGLog(@"automix probe: metadata %@ 217=%lu 222=%lu 237=%lu grid=%d", uri,
                  (unsigned long)fields[@(SGAutoMixGridKind)].length, (unsigned long)fields[@(SGAutoMixAttributesKind)].length,
                  (unsigned long)fields[@(SGAutoMixWaveKind)].length, grids[uri] != nil);
#endif
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL changed = NO;
            for (NSString *uri in grids) if (maps[uri] == pending[uri]) {
                maps[uri].grid = grids[uri];
                changed = YES;
            }
            if (changed) [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
        });
    });
}

void SGAutoMixAskStructure(NSString *from, NSString *to) {
    if (!from || !to) {
        maps = nil;
        plannedInputs = nil;
        return;
    }
    if (!maps) maps = [NSMutableDictionary dictionary];
    for (NSString *uri in maps.allKeys)
        if (![uri isEqual:from] && ![uri isEqual:to]) {
            [maps removeObjectForKey:uri];
            plannedInputs = nil;
        }
    BOOL aware = SGFlag(SGKeyAutoMixSongAware, YES);
    NSMutableArray *needed = [NSMutableArray array];
    for (NSString *uri in @[from, to]) {
        SGAutoMixTrack *track = maps[uri];
        if (!track && !SGSpotifyValidURI(uri, @"track")) continue;
        if (!track) track = [SGAutoMixTrack new];
        if (aware && !track.requested) {
            [needed addObject:uri];
            track.requested = YES;
        }
        if (maps[uri]) continue;
        maps[uri] = track;
        track.identifier = [uri substringFromIndex:@"spotify:track:".length];
        NSString *path = [NSString stringWithFormat:@"audio-attributes/v1/audio-analysis/%@?format=json", track.identifier];
        SGSpotifyJSON(path, ^(id json, NSInteger status) {
            if (maps[uri] != track || status != 200) return;
            SGAutoMixSongMap *map = [SGAutoMixSongMap read:json];
            if (!map) return;
            track.map = map;
            [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
        });
    }
    if (needed.count) requestGrids(needed);
}
