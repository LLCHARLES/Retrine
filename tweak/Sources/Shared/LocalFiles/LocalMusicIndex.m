#import "LocalMusicIndex.h"
#import "LocalFiles.h"
#import "LocalReleaseStore.h"

static NSString *text(id value) {
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

@interface SGLocalMusicSong ()
@property (nonatomic, readwrite, strong) SGLocalMusicArtworkReference *artwork;
@property (nonatomic, readwrite, copy) NSArray<NSDictionary *> *credits;
@property (nonatomic, readwrite, copy) NSString *performer;
@end
@implementation SGLocalMusicSong
- (instancetype)initWithName:(NSString *)name metadataURI:(NSString *)uri tags:(NSDictionary *)tags edit:(NSDictionary *)edit artwork:(SGLocalMusicArtworkReference *)artwork {
    if (!(self = [super init])) return nil;
    _name = [name copy];
    _metadataURI = [uri copy];
    NSDictionary *fallback = SGLocalFileTags(uri);
    NSMutableDictionary *values = [(tags.count ? tags : fallback ?: @{}) mutableCopy];
    for (NSString *field in @[@"title", @"artist", @"album", @"albumArtist"]) {
        if (text(edit[field]).length) values[field] = edit[field];
    }
    _title = text(values[@"title"]);
    if (!_title.length) _title = name.lastPathComponent.stringByDeletingPathExtension;
    _performer = text(edit[@"artist"]);
    if (!_performer.length) _performer = text(tags[@"performer"]);
    if (!_performer.length) _performer = text(values[@"artist"]);
    if (!_performer.length) _performer = text(fallback[@"artist"]);
    _artist = text(values[@"albumArtist"]);
    if (!_artist.length) _artist = text(values[@"artist"]);
    if (!_performer.length) _performer = _artist;
    _album = text(values[@"album"]);
    _folder = [name stringByDeletingLastPathComponent];
    if ([_folder isEqual:@"."]) _folder = @"";
    _disc = [values[@"disc"] integerValue];
    _track = [values[@"track"] integerValue];
    _seconds = MAX(0, [values[@"seconds"] integerValue]);
    NSDictionary *record = SGLocalTrack(uri);
    _explicitSong = [record[@"explicit"] boolValue];
    NSMutableArray *people = [NSMutableArray array];
    if (!edit[@"artist"]) for (NSString *name in tags[@"performers"]) [people addObject:@{@"name":name}];
    if (!people.count && _performer.length) [people addObject:@{@"name":_performer}];
    _tagPerformers = [people copy];
    _credits = record[@"artists"] ?: _tagPerformers;
    _artwork = artwork;
    return self;
}
@end

@interface SGLocalMusicGroup ()
@property (nonatomic, readwrite, copy) NSArray<NSString *> *key;
@property (nonatomic, readwrite, copy) NSString *name, *artist;
@property (nonatomic, readwrite, copy) NSString *tagName, *tagArtist, *releaseID, *releaseType, *releaseDate;
@property (nonatomic, readwrite, copy) NSArray<NSDictionary *> *legacyArtists;
@property (nonatomic, readwrite, copy) NSArray<SGLocalMusicSong *> *songs;
@property (nonatomic, readwrite, strong) SGLocalMusicArtworkReference *artwork;
@end
@implementation SGLocalMusicGroup
@end

static NSArray<SGLocalMusicGroup *> *groups(NSArray<SGLocalMusicSong *> *songs, NSString *kind) {
    NSDictionary *legacy = [kind isEqual:@"album"] ? SGLocalLegacyReleaseDetails() : nil;
    NSMutableDictionary<NSArray *, NSMutableArray *> *buckets = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSArray *, NSArray *> *labels = [NSMutableDictionary dictionary];
    for (SGLocalMusicSong *song in songs) {
        NSString *name = [kind isEqual:@"artist"] ? song.artist : [kind isEqual:@"album"] ? song.album : song.folder;
        NSArray *key = [kind isEqual:@"album"] ? @[name.lowercaseString, song.artist.lowercaseString] : @[name.lowercaseString];
        if (!buckets[key]) { buckets[key] = [NSMutableArray array]; labels[key] = @[name, song.artist]; }
        [buckets[key] addObject:song];
    }
    NSMutableArray *result = [NSMutableArray array];
    for (NSArray *key in buckets) {
        SGLocalMusicGroup *group = [SGLocalMusicGroup new];
        group.key = key;
        group.name = labels[key][0];
        group.artist = labels[key][1];
        BOOL album = [kind isEqual:@"album"];
        group.releaseID = album ? SGRLocalAlbumID(key) : nil;
        NSDictionary *release = SGLocalRelease(group.releaseID);
        NSMutableDictionary *ranks = [NSMutableDictionary dictionary];
        for (NSString *file in release[@"order"]) ranks[file] = @(ranks.count);
        group.songs = [buckets[key] sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicSong *a, SGLocalMusicSong *b) {
            if (album) {
                if (ranks[a.name] || ranks[b.name]) {
                    if (!ranks[a.name]) return NSOrderedDescending;
                    if (!ranks[b.name]) return NSOrderedAscending;
                    return [ranks[a.name] compare:ranks[b.name]];
                }
                if (a.disc != b.disc) return a.disc < b.disc ? NSOrderedAscending : NSOrderedDescending;
                if (a.track != b.track) return a.track < b.track ? NSOrderedAscending : NSOrderedDescending;
            }
            NSComparisonResult order = [a.title localizedStandardCompare:b.title];
            return order == NSOrderedSame ? [a.name compare:b.name] : order;
        }];
        if (album) {
            group.tagName = group.name;
            group.tagArtist = group.artist;
            NSDictionary *prior = group.releaseID ? legacy[group.releaseID] : nil;
            group.releaseType = release[@"type"] ?: prior[@"type"] ?: (group.songs.count == 1 ? @"single" : @"album");
            group.releaseDate = release[@"date"] ?: prior[@"date"];
            group.name = SGLocalReleaseTitle(group, group.releaseType);
            group.legacyArtists = SGLocalLegacyArtists(prior, group.tagArtist);
            NSArray *people = release[@"artists"] ?: group.legacyArtists;
            if (people.count) group.artist = [[people valueForKey:@"name"] componentsJoinedByString:@", "];
            NSString *cover = SGLocalFileCoverPath(release);
            if (cover) {
                NSURL *url = [NSURL fileURLWithPath:cover];
                NSArray *identity = SGLocalMusicFileIdentity(url);
                if (identity) group.artwork = [[SGLocalMusicArtworkReference alloc] initWithURL:url identity:identity format:nil item:0 edited:YES];
            }
            for (SGLocalMusicSong *song in group.songs) {
                song.credits = SGLocalSongArtists(SGLocalTrack(song.metadataURI)[@"artists"] ?: song.tagPerformers, group.tagArtist, people);
                if (song.credits.count) song.performer = [[song.credits valueForKey:@"name"] componentsJoinedByString:@", "];
                if (group.artwork && !song.artwork.edited) song.artwork = group.artwork;
            }
        }
        if (!group.artwork) for (SGLocalMusicSong *song in group.songs) if (song.artwork) { group.artwork = song.artwork; break; }
        [result addObject:group];
    }
    return [result sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicGroup *a, SGLocalMusicGroup *b) {
        NSComparisonResult order = [a.name localizedStandardCompare:b.name];
        return order == NSOrderedSame ? [a.artist localizedStandardCompare:b.artist] : order;
    }];
}

@implementation SGLocalMusicIndex
- (instancetype)initWithSongs:(NSArray<SGLocalMusicSong *> *)songs {
    if (!(self = [super init])) return nil;
    _songs = [songs copy];
    _albums = groups(songs, @"album");
    for (SGLocalMusicGroup *album in _albums) {
        if (!album.tagName.length) continue;
        SGLocalMusicArtworkReference *shared;
        for (SGLocalMusicSong *song in album.songs) if (song.artwork && !song.artwork.edited) { shared = song.artwork; break; }
        for (SGLocalMusicSong *song in album.songs) if (!song.artwork.edited) song.artwork = shared;
    }
    _artists = groups(songs, @"artist");
    _folders = groups(songs, @"folder");
    return self;
}
- (SGLocalMusicGroup *)artistNamed:(NSString *)name {
    if (!name.length) return nil;
    for (SGLocalMusicGroup *artist in self.artists)
        if ([artist.name caseInsensitiveCompare:name] == NSOrderedSame) return artist;
    return nil;
}
- (NSArray<SGLocalMusicGroup *> *)albumsForArtist:(SGLocalMusicGroup *)artist {
    if (!artist) return @[];
    NSPredicate *match = [NSPredicate predicateWithBlock:^BOOL(SGLocalMusicGroup *album, NSDictionary *bindings) {
        return [album.tagArtist caseInsensitiveCompare:artist.name] == NSOrderedSame;
    }];
    return [self.albums filteredArrayUsingPredicate:match];
}
@end
