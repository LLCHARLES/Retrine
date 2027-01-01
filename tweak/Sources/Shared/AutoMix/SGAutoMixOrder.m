#import "SGAutoMixOrder.h"
#import "SGAutoMixAttributes.h"
#import "Shared/Player/SGQueueEdit.h"

static NSString *text(id value) {
    return [value isKindOfClass:NSURL.class] ? [value absoluteString] : [value isKindOfClass:NSString.class] ? value : nil;
}

static NSString *artist(SPTPlayerTrack *track) {
    return text(track.artistURI) ?: text(track.artistName).lowercaseString ?: @"";
}

typedef struct {
    SGAutoMixAttributes attributes;
    double pitch;
    NSUInteger artist;
    BOOL used;
} Song;

// As in Oxify, matching at half or double speed leaves the beats aligned but changes the feel.
static double cost(Song a, Song b) {
    if (!b.attributes.bpm) return INFINITY;
    if (!a.attributes.bpm) return 0;
    double difference = a.pitch - b.pitch;
    BOOL folded = fabs(difference) > 6;
    if (folded) difference -= copysign(12, difference);
    double distance = fabs(difference);
    double key = SGAutoMixDiscord(a.attributes, b.attributes, distance <= 1 ? difference : 0);
    return (folded ? 0.25 : 0) + (distance <= 1 ? 0.4 * distance + key : 1.6 + 0.25 * (distance - 1) + 0.3 * key);
}

@implementation SGAutoMixOrder {
    NSArray<NSNumber *> *_slots, *_queued, *_context;
    NSArray<NSString *> *_uris, *_artists;
    NSUInteger _count;
}

- (instancetype)initWithCurrent:(SPTPlayerTrack *)current upcoming:(NSArray<SPTPlayerTrack *> *)upcoming {
    if (!(self = [super init])) return nil;
    NSMutableArray *slots = [NSMutableArray array], *queued = [NSMutableArray array], *context = [NSMutableArray array];
    SPTPlayerTrack *previous = current;
    _count = upcoming.count;
    NSArray<SGQueueEntry *> *entries = SGQueueEntries(upcoming);
    for (NSUInteger i = 0; i < _count; i++) {
        SGQueueEntry *entry = entries[i];
        SPTPlayerTrack *track = entry.track;
        NSString *uri = text(track.URI);
        if (![uri hasPrefix:@"spotify:track:"] || track.metadata[@"segment"]) continue;
        if (entry.part == SGQueuePartQueued) {
            [queued addObject:@(i)];
            previous = track;
        } else if (entry.part == SGQueuePartComing && (!track.provider.length || [track.provider isEqual:@"context"])) {
            [context addObject:@(i)];
        } else continue;
        [slots addObject:@(i)];
    }
    _slots = slots;
    _queued = queued;
    _context = context;
    NSMutableArray *uris = [NSMutableArray arrayWithObject:text(previous.URI) ?: @""];
    NSMutableArray *artists = [NSMutableArray arrayWithObject:artist(previous)];
    for (NSNumber *index in context) {
        SPTPlayerTrack *track = upcoming[index.unsignedIntegerValue];
        [uris addObject:text(track.URI)];
        [artists addObject:artist(track)];
    }
    _uris = uris;
    _artists = artists;
    if (context.count >= 2) _requestedURIs = [NSOrderedSet orderedSetWithArray:uris].array;
    return self;
}

- (NSArray<NSNumber *> *)positionsWithValues:(NSDictionary<NSString *, NSData *> *)values {
    NSUInteger count = _context.count;
    if (count < 2 || !values.count) return nil;
    NSMutableDictionary *groups = [NSMutableDictionary dictionary], *first = [NSMutableDictionary dictionary];
    Song *songs = calloc(count + 1, sizeof(Song));
    NSUInteger *frequency = calloc(count + 1, sizeof(NSUInteger));
    if (!songs || !frequency) { free(songs); free(frequency); return nil; }
    NSUInteger known = 0;
    for (NSUInteger i = 0; i <= count; i++) {
        NSString *uri = _uris[i], *name = _artists[i];
        if (first[uri]) songs[i].attributes = songs[[first[uri] unsignedIntegerValue]].attributes;
        else {
            songs[i].attributes = SGAutoMixDecodeAttributes(values[uri]);
            first[uri] = @(i);
        }
        if (songs[i].attributes.bpm) {
            songs[i].pitch = 12 * log2(songs[i].attributes.bpm);
            known++;
        }
        if (name.length) {
            if (!groups[name]) groups[name] = @(i);
            songs[i].artist = [groups[name] unsignedIntegerValue];
        } else songs[i].artist = i;
        if (i) frequency[songs[i].artist]++;
    }
    if (known < 2) { free(songs); free(frequency); return nil; }
    NSMutableArray *order = [_queued mutableCopy];
    NSUInteger last = 0;
    for (NSUInteger left = count; left; left--) {
        // If an artist owns more than half the remaining slots, we need one now to fit the rest.
        NSUInteger best = 0;
        int bestRank = INT_MAX;
        double lowest = INFINITY;
        for (NSUInteger i = 1; i <= count; i++) {
            if (songs[i].used) continue;
            NSUInteger group = songs[i].artist;
            BOOL repeat = group == songs[last].artist;
            BOOL forced = frequency[group] > left / 2;
            int rank = repeat ? 2 : forced ? 0 : 1;
            if (rank > bestRank) continue;
            double score = cost(songs[last], songs[i]);
            if (rank == bestRank && score >= lowest) continue;
            bestRank = rank;
            lowest = score;
            best = i;
        }
        songs[best].used = YES;
        frequency[songs[best].artist]--;
        [order addObject:_context[best - 1]];
        last = best;
    }
    free(songs);
    free(frequency);
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:_count];
    for (NSUInteger i = 0; i < _count; i++) [result addObject:@(i)];
    for (NSUInteger i = 0; i < _slots.count; i++) result[_slots[i].unsignedIntegerValue] = order[i];
    return result;
}
@end
