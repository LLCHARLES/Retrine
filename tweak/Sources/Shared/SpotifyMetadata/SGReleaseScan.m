#import "SGReleaseScan.h"
#import "SGSpotifyDiscography.h"
#import "Shared/Haptics/SGHapticTrack.h"
#import "Shared/LikedSongs/ArtistList.h"

static const NSUInteger durationSlackMS = 2000;
static const NSUInteger releasesPerChunk = 100, requestsPerPass = 100, simultaneousRequests = 3;
static const NSUInteger tracksPerRequest = 100;

@interface SGScanSong ()
@property (nonatomic, copy) NSString *name;
@end
@implementation SGScanSong @end
@implementation SGScanGroup @end
@implementation SGScanResult @end

static SGScanSong *readSong(NSString *uri, NSArray *fields, NSString *artist) {
    NSString *title = SGPBText(SGPBFirst(fields, 2));
    uint64_t duration = SGPBFirst(fields, 7).varint;
    NSString *name = SGLikedNormalized(title);
    if (!name.length || !duration || duration & 1 || duration > UINT32_MAX) return nil;
    SGScanSong *song = [SGScanSong new];
    SGPBField *rating = nil;
    BOOL credited = NO;
    for (SGPBField *field in fields) {
        if (field.number == 9) {
            if (field.wire || field.varint > 1 || (rating && rating.varint != field.varint)) return nil;
            rating = field;
        } else if (field.number == 4) {
            NSString *credit = SGSpotifyEntityURI(SGPBParse(field.payload), @"artist");
            if (!credit) return nil;
            if ([credit isEqual:artist]) song.credited = YES;
            credited = YES;
        }
    }
    if (!credited) return nil;
    song.title = title;
    song.name = name;
    song.milliseconds = duration / 2;
    song.explicitLyrics = rating.varint;
    song.recording = SGHapticISRCInTrack(fields) ?: uri;
    return song;
}

static NSComparisonResult preference(SGSpotifyRelease *a, SGSpotifyRelease *b) {
    if (a.featured != b.featured) return a.featured ? NSOrderedDescending : NSOrderedAscending;
    return [(a.date.length ? a.date : @"~") compare:b.date.length ? b.date : @"~"];
}

static void addGroup(NSMutableArray *groups, NSArray *items, BOOL similar) {
    if (items.count < 2) return;
    SGScanGroup *group = [SGScanGroup new];
    group.similar = similar;
    group.members = items;
    [groups addObject:group];
}

// NSArray hashes by count. Use length-prefixed keys so same-size albums don't all collide.
static NSString *signature(NSArray *parts) {
    NSMutableString *key = [NSMutableString string];
    for (NSString *part in parts) [key appendFormat:@"%lu:%@", (unsigned long)part.length, part];
    return key;
}

@interface SGScanFingerprint : NSObject
@property (nonatomic, copy) NSString *recordings, *titles;
@property (nonatomic, copy) NSArray<SGScanSong *> *vector;
@end

@implementation SGScanFingerprint
- (instancetype)initWithSongs:(NSArray *)songs {
    if (!(self = [super init])) return nil;
    NSMutableArray *codes = [NSMutableArray array];
    for (SGScanSong *song in songs)
        [codes addObject:[NSString stringWithFormat:@"%@:%d:%@", song.recording, song.explicitLyrics, song.name]];
    [codes sortUsingSelector:@selector(compare:)];
    _recordings = signature(codes);
    _vector = [songs sortedArrayUsingComparator:^NSComparisonResult(SGScanSong *a, SGScanSong *b) {
        NSComparisonResult order = [a.name compare:b.name];
        if (order) return order;
        if (a.explicitLyrics != b.explicitLyrics) return a.explicitLyrics ? NSOrderedDescending : NSOrderedAscending;
        return [@(a.milliseconds) compare:@(b.milliseconds)];
    }];
    NSMutableArray *names = [NSMutableArray array];
    for (SGScanSong *song in _vector) [names addObject:[NSString stringWithFormat:@"%d:%@", song.explicitLyrics, song.name]];
    _titles = signature(names);
    return self;
}
@end

// A duration box can be rejected on any track. Split its widest axis to keep
// unrelated versions out of a search even when their opening tracks match.
@interface SGDurationBox : NSObject
- (instancetype)initWithRanks:(NSArray<NSNumber *> *)ranks vectors:(NSArray<NSArray<SGScanSong *> *> *)vectors;
- (NSNumber *)match:(NSArray<SGScanSong *> *)vector excluding:(NSNumber *)rank;
@end

@implementation SGDurationBox {
    NSArray<SGScanSong *> *_low, *_high;
    SGDurationBox *_left, *_right;
    NSNumber *_rank;
}
- (instancetype)initWithRanks:(NSArray<NSNumber *> *)ranks vectors:(NSArray<NSArray<SGScanSong *> *> *)vectors {
    if (!(self = [super init])) return nil;
    if (ranks.count == 1) {
        _rank = ranks.firstObject;
        _low = _high = vectors[_rank.unsignedIntegerValue];
        return self;
    }
    NSMutableArray<SGScanSong *> *low = [vectors[ranks.firstObject.unsignedIntegerValue] mutableCopy];
    NSMutableArray<SGScanSong *> *high = low.mutableCopy;
    NSUInteger axis = 0, widest = 0;
    for (NSNumber *rank in ranks) {
        NSArray<SGScanSong *> *vector = vectors[rank.unsignedIntegerValue];
        for (NSUInteger i = 0; i < vector.count; i++) {
            if (vector[i].milliseconds < low[i].milliseconds) low[i] = vector[i];
            if (vector[i].milliseconds > high[i].milliseconds) high[i] = vector[i];
            NSUInteger span = high[i].milliseconds - low[i].milliseconds;
            if (span > widest) { widest = span; axis = i; }
        }
    }
    _low = low;
    _high = high;
    NSArray *sorted = [ranks sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [@(vectors[a.unsignedIntegerValue][axis].milliseconds) compare:@(vectors[b.unsignedIntegerValue][axis].milliseconds)];
    }];
    NSUInteger mid = sorted.count / 2;
    _left = [[SGDurationBox alloc] initWithRanks:[sorted subarrayWithRange:NSMakeRange(0, mid)] vectors:vectors];
    _right = [[SGDurationBox alloc] initWithRanks:[sorted subarrayWithRange:NSMakeRange(mid, sorted.count - mid)] vectors:vectors];
    return self;
}
- (NSNumber *)match:(NSArray<SGScanSong *> *)vector excluding:(NSNumber *)rank {
    for (NSUInteger i = 0; i < vector.count; i++) {
        NSUInteger ms = vector[i].milliseconds;
        if (ms > _high[i].milliseconds + durationSlackMS || ms + durationSlackMS < _low[i].milliseconds) return nil;
    }
    if (_rank) return [_rank isEqual:rank] ? nil : _rank;
    return [_left match:vector excluding:rank] ?: [_right match:vector excluding:rank];
}
@end

static NSArray *duplicateGroups(NSArray *visible, NSDictionary<NSString *, SGScanFingerprint *> *fingerprints) {
    NSMutableDictionary *exact = [NSMutableDictionary dictionary], *titles = [NSMutableDictionary dictionary];
    NSMutableArray *sets = [NSMutableArray array], *buckets = [NSMutableArray array], *groups = [NSMutableArray array];
    NSArray *ordered = [visible sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a, id b) {
        return preference(a, b);
    }];
    for (SGSpotifyRelease *item in ordered) {
        SGScanFingerprint *fingerprint = fingerprints[item.uri];
        if (!fingerprint) continue;
        NSString *codes = fingerprint.recordings;
        if (exact[codes]) {
            [exact[codes] addObject:item];
            continue;
        }
        exact[codes] = [NSMutableArray arrayWithObject:item];
        [sets addObject:exact[codes]];
        NSString *names = fingerprint.titles;
        if (!titles[names]) {
            titles[names] = [NSMutableArray array];
            [buckets addObject:titles[names]];
        }
        [titles[names] addObject:item];
    }
    for (NSArray *set in sets) addGroup(groups, set, NO);
    // Compare representatives, not every pair of editions. Bound the entire span, not just adjacent durations.
    for (NSMutableArray *bucket in buckets) {
        if (bucket.count < 2) continue;
        [bucket sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGSpotifyRelease *a, SGSpotifyRelease *b) {
            NSArray<SGScanSong *> *left = fingerprints[a.uri].vector, *right = fingerprints[b.uri].vector;
            for (NSUInteger i = 0; i < left.count; i++) {
                NSComparisonResult order = [@(left[i].milliseconds) compare:@(right[i].milliseconds)];
                if (order) return order;
            }
            return NSOrderedSame;
        }];
        NSMutableArray *run = [NSMutableArray array];
        NSMutableIndexSet *singletons = [NSMutableIndexSet indexSet];
        NSMutableArray<SGScanSong *> *low = nil, *high = nil;
        for (NSUInteger j = 0; j < bucket.count; j++) {
            SGSpotifyRelease *item = bucket[j];
            NSArray<SGScanSong *> *vector = fingerprints[item.uri].vector;
            for (NSUInteger i = 0; i < low.count; i++) {
                NSUInteger ms = vector[i].milliseconds;
                if (ms > low[i].milliseconds + durationSlackMS || ms + durationSlackMS < high[i].milliseconds) {
                    if (run.count == 1) [singletons addIndex:j - 1];
                    else addGroup(groups, run, YES);
                    [run removeAllObjects];
                    break;
                }
                if (ms < low[i].milliseconds) low[i] = vector[i];
                if (ms > high[i].milliseconds) high[i] = vector[i];
            }
            if (!run.count) { low = vector.mutableCopy; high = vector.mutableCopy; }
            [run addObject:item];
        }
        if (run.count == 1) [singletons addIndex:bucket.count - 1];
        else addGroup(groups, run, YES);
        if (!singletons.count) continue;
        NSMutableArray *vectors = [NSMutableArray array], *ranks = [NSMutableArray array];
        for (SGSpotifyRelease *item in bucket) {
            [ranks addObject:@(vectors.count)];
            [vectors addObject:fingerprints[item.uri].vector];
        }
        SGDurationBox *index = [[SGDurationBox alloc] initWithRanks:ranks vectors:vectors];
        // Tolerance is not transitive. A singleton may need a partner already in a bounded group.
        while (singletons.count) {
            NSUInteger i = singletons.firstIndex;
            [singletons removeIndex:i];
            NSNumber *partner = [index match:vectors[i] excluding:@(i)];
            if (!partner) continue;
            [singletons removeIndex:partner.unsignedIntegerValue];
            addGroup(groups, @[bucket[i], bucket[partner.unsignedIntegerValue]], YES);
        }
    }
    // Restore catalogue tie order after sorting by duration.
    NSMutableDictionary *rank = [NSMutableDictionary dictionary];
    NSUInteger index = 0;
    for (SGSpotifyRelease *item in ordered) rank[item.uri] = @(index++);
    for (SGScanGroup *group in groups) if (group.similar)
        group.members = [group.members sortedArrayUsingComparator:^NSComparisonResult(SGSpotifyRelease *a, SGSpotifyRelease *b) {
            return [rank[a.uri] compare:rank[b.uri]];
        }];
    return groups;
}

@interface SGScanChunk : NSObject
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, strong) NSMutableArray *pending;
@property (nonatomic) NSUInteger kind;
@end
@implementation SGScanChunk @end

@interface SGReleaseScan ()
@property (atomic) BOOL cancelled;
@end

@implementation SGReleaseScan {
    dispatch_queue_t _queue;
    NSString *_artist;
    NSArray *_references, *_compilations;
    NSSet *_hidden;
    NSMutableDictionary<NSString *, NSArray *> *_ids, *_songs;
    NSMutableDictionary<NSString *, SGScanSong *> *_tracks;
    NSMutableSet *_gone, *_malformed, *_retryable, *_remaining, *_listed;
    NSMutableDictionary *_fingerprints;
    NSMutableDictionary<NSArray *, dispatch_block_t> *_active;
    NSMutableArray<SGScanChunk *> *_chunks;
    NSUInteger _requests;
    BOOL _limited;
    NSUInteger _retryChunks;
    void (^_progress)(NSUInteger);
    void (^_finished)(SGScanResult *);
}

- (instancetype)initWithArtist:(NSString *)artist releases:(NSArray *)items hidden:(NSSet *)hidden {
    if (!(self = [super init])) return nil;
    _queue = dispatch_queue_create("app.retrine.release-scan", DISPATCH_QUEUE_SERIAL);
    _artist = artist;
    _hidden = hidden;
    NSMutableArray *references = [NSMutableArray array], *compilations = [NSMutableArray array];
    for (SGSpotifyRelease *item in items) {
        if (item.kind != SGCompilations) [references addObject:item];
        else if (![item hiddenBy:hidden]) [compilations addObject:item];
    }
    _references = references;
    _compilations = compilations;
    _ids = [NSMutableDictionary dictionary];
    _tracks = [NSMutableDictionary dictionary];
    _gone = [NSMutableSet set];
    _malformed = [NSMutableSet set];
    _retryable = [NSMutableSet set];
    _listed = [NSMutableSet set];
    _remaining = [NSMutableSet setWithArray:references];
    [_remaining addObjectsFromArray:compilations];
    _chunks = [NSMutableArray array];
    [self enqueue:references];
    [self enqueue:compilations];
    _fingerprints = [NSMutableDictionary dictionary];
    _songs = [NSMutableDictionary dictionary];
    _active = [NSMutableDictionary dictionary];
    return self;
}

- (void)cancel {
    self.cancelled = YES;
    dispatch_async(_queue, ^{
        for (dispatch_block_t cancel in self->_active.allValues) cancel();
        [self->_active removeAllObjects];
        self->_finished = nil;
        self->_progress = nil;
    });
}

- (SGScanResult *)result {
    SGScanResult *result = [SGScanResult new];
    result.songs = _songs;
    result.limited = _limited;
    NSMutableArray *checked = [NSMutableArray array];
    for (SGSpotifyRelease *item in _compilations) if ([_listed containsObject:item]) [checked addObject:item];
    result.compilations = checked;
    result.remaining = _remaining.count;
    result.unchecked = _references.count + _compilations.count - _remaining.count - _fingerprints.count;
    result.retryable = _retryable.count;
    NSMutableArray *visible = [NSMutableArray array];
    NSMutableSet *recordings = [NSMutableSet set];
    NSMutableDictionary<NSString *, NSMutableIndexSet *> *durations = [NSMutableDictionary dictionary];
    BOOL complete = YES;
    for (SGSpotifyRelease *item in _references) {
        if ([_remaining containsObject:item] || [_retryable containsObject:item]) complete = NO;
        if (![item hiddenBy:_hidden]) [visible addObject:item];
        for (SGScanSong *song in _songs[item.uri]) {
            [recordings addObject:song.recording];
            if (!song.credited) continue;
            if (!durations[song.name]) durations[song.name] = [NSMutableIndexSet indexSet];
            [durations[song.name] addIndex:song.milliseconds];
        }
    }
    [visible addObjectsFromArray:result.compilations];
    result.groups = duplicateGroups(visible, _fingerprints);
    NSMutableDictionary *exclusive = [NSMutableDictionary dictionary];
    for (SGSpotifyRelease *item in result.compilations) {
        if (!_fingerprints[item.uri]) continue;
        NSMutableSet *unique = [NSMutableSet set];
        for (SGScanSong *song in _songs[item.uri]) {
            if (!song.credited || [recordings containsObject:song.recording]) continue;
            NSUInteger ms = song.milliseconds, start = ms - MIN(ms, durationSlackMS);
            if (![durations[song.name] intersectsIndexesInRange:NSMakeRange(start, ms + durationSlackMS - start + 1)])
                [unique addObject:song];
        }
        if (complete || !unique.count) exclusive[item.uri] = unique;
    }
    result.exclusive = exclusive;
    return result;
}

- (void)publish {
    SGScanResult *result = [self result];
    void (^done)(SGScanResult *) = _finished;
    _finished = nil;
    _progress = nil;
    dispatch_async(dispatch_get_main_queue(), ^{ if (!self.cancelled) done(result); });
}

- (void)readNextRetrying:(BOOL)retry progress:(void (^)(NSUInteger))progress finished:(void (^)(SGScanResult *))finished {
    dispatch_async(_queue, ^{
        if (self.cancelled || self->_finished) return;
        self->_progress = progress;
        self->_finished = finished;
        self->_limited = NO;
        self->_requests = 0;
        self->_retryChunks = 0;
        if (retry) {
            NSMutableArray *next = self->_chunks;
            self->_chunks = [NSMutableArray array];
            for (NSArray *source in @[self->_references, self->_compilations]) {
                NSMutableArray *failed = [NSMutableArray array];
                for (SGSpotifyRelease *item in source)
                    if ([self->_retryable containsObject:item]) [failed addObject:item];
                [self enqueue:failed];
            }
            [self->_remaining unionSet:self->_retryable];
            [self->_retryable removeAllObjects];
            self->_retryChunks = self->_chunks.count;
            [self->_chunks addObjectsFromArray:next];
        }
        [self advance];
    });
}

- (void)enqueue:(NSArray *)items {
    for (NSArray *batch in SGSpotifyReleaseBatches(items, releasesPerChunk)) {
        SGScanChunk *chunk = [SGScanChunk new];
        chunk.items = batch;
        [_chunks addObject:chunk];
    }
}

- (void)prepare:(SGScanChunk *)chunk {
    NSMutableArray *missing = [NSMutableArray array];
    for (SGSpotifyRelease *item in chunk.items)
        if (!_ids[item.uri] || [_malformed containsObject:item.uri]) [missing addObject:item.uri];
    chunk.kind = SGSpotifyAlbumV4;
    chunk.pending = SGSpotifyReleaseBatches(missing, SGSpotifyAlbumBatchSize);
}

- (void)parse:(NSData *)data batch:(NSArray *)batch {
    NSUInteger kind = _chunks.firstObject.kind;
    BOOL albums = kind == SGSpotifyAlbumV4;
    SGSpotifyVisitEntityStatuses(data, [NSSet setWithArray:batch], kind, albums ? @"Album" : @"Track", YES,
        ^(NSString *uri, uint64_t code) {
            if (code == 429) self->_limited = YES;
            if (uri && (code == 404 || code == 410)) [self->_gone addObject:uri];
        },
        ^BOOL(NSString *uri, NSArray *fields) {
            if (albums) {
                if (![SGSpotifyEntityURI(fields, @"album") isEqual:uri]) return NO;
                BOOL incomplete;
                NSArray *ids = SGSpotifyReleaseTrackIDs(fields, &incomplete);
                if (incomplete) [self->_malformed addObject:uri];
                else [self->_malformed removeObject:uri];
                if (ids.count) self->_ids[uri] = ids;
            } else {
                SGScanSong *song = readSong(uri, fields, self->_artist);
                if (song) self->_tracks[uri] = song;
            }
            return NO;
        });
}

- (void)request:(NSArray *)batch {
    __weak typeof(self) weakSelf = self;
    dispatch_queue_t queue = _queue;
    _requests++;
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(_chunks.firstObject.kind)]);
    _active[batch] = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body,
        ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(queue, ^{
                SGReleaseScan *scan = weakSelf;
                if (!scan || scan.cancelled) return;
                [scan->_active removeObjectForKey:batch];
                if (status == 429) scan->_limited = YES;
                else if (!error && status == 200) [scan parse:data batch:batch];
                else SGSpotifySplitReleaseBatch(scan->_chunks.firstObject.pending, batch, error);
                void (^progress)(NSUInteger) = scan->_progress;
                NSUInteger completed = scan->_requests - scan->_active.count;
                dispatch_async(dispatch_get_main_queue(), ^{ if (!scan.cancelled) progress(completed); });
                [scan advance];
            });
        });
}

- (void)collect:(SGScanChunk *)chunk {
    NSMutableSet *pending = [NSMutableSet set];
    if (!_limited) for (NSArray *batch in chunk.pending) [pending addObjectsFromArray:batch];
    NSMutableArray *unfinished = [NSMutableArray array];
    for (SGSpotifyRelease *item in chunk.items) {
        NSString *album = item.uri;
        BOOL waiting = [pending containsObject:album];
        BOOL failed = !_ids[album] || [_malformed containsObject:album];
        NSMutableArray *songs = [NSMutableArray array];
        for (NSString *uri in _ids[album]) {
            if (_tracks[uri]) [songs addObject:_tracks[uri]];
            else if (![_gone containsObject:uri]) {
                if (!_limited && (chunk.kind == SGSpotifyAlbumV4 || [pending containsObject:uri])) waiting = YES;
                else failed = YES;
            }
        }
        if (songs.count) _songs[album] = songs;
        if (waiting) {
            [unfinished addObject:item];
            continue;
        }
        [_remaining removeObject:item];
        if (item.kind == SGCompilations) [_listed addObject:item];
        if (failed && ![_gone containsObject:album]) {
            [_retryable addObject:item];
            continue;
        }
        if (!failed && songs.count == _ids[album].count)
            _fingerprints[album] = [[SGScanFingerprint alloc] initWithSongs:songs];
        [_ids removeObjectForKey:album];
    }
    chunk.items = unfinished;
}

- (void)advance {
    if (self.cancelled) return;
    while (_chunks.count) {
        SGScanChunk *chunk = _chunks.firstObject;
        if (!chunk.pending) [self prepare:chunk];
        while (!_limited && chunk.pending.count && _requests < requestsPerPass && _active.count < simultaneousRequests) {
            NSArray *batch = chunk.pending.firstObject;
            [chunk.pending removeObjectAtIndex:0];
            [self request:batch];
        }
        if (_active.count) return;
        if (!_limited && !chunk.pending.count && chunk.kind == SGSpotifyAlbumV4) {
            NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
            for (SGSpotifyRelease *item in chunk.items)
                for (NSString *uri in _ids[item.uri])
                    if (!_tracks[uri] && ![_gone containsObject:uri]) [missing addObject:uri];
            chunk.pending = SGSpotifyReleaseBatches(missing.array, tracksPerRequest);
            chunk.kind = SGSpotifyTrackV4;
            continue;
        }
        [self collect:chunk];
        if (!chunk.items.count) {
            [_chunks removeObjectAtIndex:0];
            if (_retryChunks && !--_retryChunks) break;
        }
        if (_limited || _requests == requestsPerPass) break;
    }
    [self publish];
}
@end
