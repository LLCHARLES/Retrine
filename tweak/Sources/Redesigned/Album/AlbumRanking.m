#import "AlbumRadio.h"
#import "Shared/ListeningStats/SGTopCharts.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"

extern NSString *SGMotionSearchName(NSString *name);

NSArray<NSString *> *SGRRadioAlbums(NSData *data, NSArray<NSString *> *tracks) {
    NSMutableDictionary *byTrack = [NSMutableDictionary dictionary];
    SGSpotifyVisitTracks(data, [NSSet setWithArray:tracks], ^BOOL(NSString *uri, NSArray *fields) {
        byTrack[uri] = SGSpotifyEntityURI(SGTrackMessage(fields, 3), @"album");
        return NO;
    });
    NSMutableOrderedSet *albums = [NSMutableOrderedSet orderedSet];
    for (NSString *track in tracks) if (byTrack[track]) [albums addObject:byTrack[track]];
    return albums.array;
}

static NSSet *releaseKeys(SGSpotifyRelease *item) {
    NSMutableSet *keys = [NSMutableSet setWithObject:item.uri];
    if (item.upc.length) [keys addObject:item.upc];
    if (item.editions) [keys unionSet:item.editions];
    NSString *base = SGMotionSearchName(item.title).lowercaseString;
    if (base.length) for (NSString *artist in item.artistIDs)
        [keys addObject:[artist stringByAppendingFormat:@"\n%@", base]];
    return keys;
}

NSArray<SGSpotifyRelease *> *SGRRankAlbums(SGSpotifyRelease *open, NSArray<SGSpotifyRelease *> *radio,
                                          NSArray<SGPlay *> *plays) {
    if (!open.uri || !open.artistIDs.count) return @[];
    NSMutableSet *seen = [releaseKeys(open) mutableCopy];
    NSMutableArray *eligible = [NSMutableArray array];
    NSMutableDictionary *artistKeys = [NSMutableDictionary dictionary];
    NSMutableSet *artists = [NSMutableSet set];
    for (SGSpotifyRelease *item in radio) {
        if (!(item.kind == SGAlbums || item.ep) || !item.uri || !item.image || !item.title.length ||
            !item.artists.length || !item.artistIDs.count || [open.artistIDs intersectsSet:item.artistIDs]) continue;
        NSSet *keys = releaseKeys(item);
        if ([seen intersectsSet:keys]) continue;
        [seen unionSet:keys];
        [eligible addObject:item];
        SGPlay *credit = [SGPlay new];
        NSMutableSet *names = [NSMutableSet setWithObject:item.artists];
        if (item.artistIDs.count > 1) [names addObjectsFromArray:[item.artists componentsSeparatedByString:@", "]];
        NSMutableSet *aliases = [NSMutableSet set];
        for (NSString *name in names) {
            credit.artist = name;
            NSString *key = SGChartKey(credit, SGChartKindArtists);
            if (key) [aliases addObject:key];
        }
        artistKeys[item.uri] = aliases;
        [artists unionSet:aliases];
    }
    NSCountedSet *counts = [NSCountedSet set];
    NSMutableSet *heard = [NSMutableSet set];
    NSMutableSet *unplayedTracks = [NSMutableSet set];
    for (SGSpotifyRelease *item in eligible) if (item.tracks.count) [unplayedTracks addObjectsFromArray:item.tracks];
    for (SGPlay *play in plays) @autoreleasepool {
        if (!SGPlayIsMusic(play)) continue;
        if (play.uri.length) [unplayedTracks removeObject:play.uri];
        NSString *artist = SGChartKey(play, SGChartKindArtists);
        if (!artist || ![artists containsObject:artist]) continue;
        [counts addObject:artist];
        if (play.album.length) [heard addObject:@[artist, SGMotionSearchName(play.album).lowercaseString]];
    }
    NSMutableDictionary *scores = [NSMutableDictionary dictionary];
    for (SGSpotifyRelease *item in eligible) {
        BOOL played = NO;
        NSUInteger score = 0;
        for (NSString *artist in artistKeys[item.uri]) {
            score = MAX(score, [counts countForObject:artist]);
            if ([heard containsObject:@[artist, SGMotionSearchName(item.title).lowercaseString]]) played = YES;
        }
        for (NSString *track in item.tracks) if (![unplayedTracks containsObject:track]) { played = YES; break; }
        if (!played) scores[item.uri] = @(score);
    }
    [eligible sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGSpotifyRelease *a, SGSpotifyRelease *b) {
        return [(scores[b.uri] ?: @0) compare:(scores[a.uri] ?: @0)];
    }];
    NSMutableArray *result = [NSMutableArray array], *repeats = [NSMutableArray array];
    NSMutableSet *selected = [NSMutableSet set];
    for (SGSpotifyRelease *item in eligible) {
        if (!scores[item.uri]) continue;
        if ([selected intersectsSet:item.artistIDs]) [repeats addObject:item];
        else {
            [result addObject:item];
            [selected unionSet:item.artistIDs];
            if (result.count == SGReleaseShelfLimit) break;
        }
    }
    for (SGSpotifyRelease *item in repeats) {
        if (result.count == SGReleaseShelfLimit) break;
        [result addObject:item];
    }
    return result.count >= 3 ? result : @[];
}
