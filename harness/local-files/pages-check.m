#import "Shared/LocalFiles/LocalMusicIndex.h"
#import "Shared/LocalFiles/LocalMusicPlayback.h"
#import "Shared/LocalFiles/LocalReleaseStore.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalCreditSearch.h"
#import "Shared/AdBlock/Protobuf.h"
#import "load.h"
#import <objc/runtime.h>
#import "../harness-fail.h"

static SGLocalMusicSong *song(NSString *name, NSDictionary *tags, NSDictionary *edit) {
    return [[SGLocalMusicSong alloc] initWithName:name metadataURI:nil tags:tags edit:edit artwork:nil];
}

@interface ObservationStateWithoutLoading : NSObject
@property (nonatomic, strong) id track, playbackId;
@property (nonatomic) BOOL isPlaying;
@property (nonatomic) double position;
@end
@implementation ObservationStateWithoutLoading
@end
@interface ObservationState : ObservationStateWithoutLoading
@property (nonatomic) BOOL isLoading;
@end
@implementation ObservationState
@end
@interface ObservationTrack : NSObject
@property (nonatomic, strong) id URI, metadata;
@end
@implementation ObservationTrack
@end

static void checkDuplicateMembership(void) {
    NSString *live = @"spotify:local:Duo:Beta:Live:10", *assigned = @"spotify:local:Duo:Beta:Live:11";
    NSString *cold = @"spotify:local:Duo:Alpha:Cold:40", *other = @"spotify:local:Duo:Alpha:Cold:41";
    NSString *guest = @"spotify:artist:0000000000000000000017";
    NSString *alpha = @"local:alpha\nduo", *beta = @"local:beta\nduo";
    [NSUserDefaults.standardUserDefaults setObject:@{
        alpha:@{@"members":@[live, cold, assigned], @"title":@"First"},
        beta:@{@"members":@[live, cold], @"title":@"Second"},
        live:@{@"artists":@[@{@"name":@"Guest", @"uri":guest}]}
    } forKey:SGKeyLocalReleases];
    SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:@"live.m4a" metadataURI:live tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[song]];
    SGLocalPublishAlbums(index.albums);
    BOOL changed;
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(@{live:assigned, cold:other}, SGLocalProtectedDataGeneration(), &changed) && changed);
    SGLocalPublishAlbums(@[]);
    HARNESS_CHECK([SGLocalRelease(alpha)[@"members"] isEqual:@[other]]);
    HARNESS_CHECK([SGLocalRelease(beta)[@"members"] isEqual:@[assigned]]);
    HARNESS_CHECK([SGLocalArtistReleases(guest) isEqual:@[beta]]);
    HARNESS_CHECK([SGLocalTrackMetadata(nil, assigned, NO)[@"album_title"] isEqual:@"Second"]);
}

static void checkRegrouping(BOOL persistViaTrack) {
    NSString *source = persistViaTrack ? @"spotify:local:Band:A:Track:30" : @"spotify:local:Band:A:Album:30";
    NSString *assigned = persistViaTrack ? @"spotify:local:Band:A:Track:31" : @"spotify:local:Band:A:Album:31";
    NSString *guest = persistViaTrack ? @"spotify:artist:0000000000000000000018" : @"spotify:artist:0000000000000000000019";
    NSArray *credits = @[@{@"name":@"Guest", @"uri":guest}];
    SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:@"take.mp3" metadataURI:source tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[song]];
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK(SGLocalUpdateTrack(source, @"artists", credits));
    HARNESS_CHECK([SGLocalArtistReleases(guest) isEqual:@[@"local:a\nband"]]);
    HARNESS_CHECK(saveAndWait(source, @{@"album":@"B"}, nil, YES));
    song = [[SGLocalMusicSong alloc] initWithName:@"take.mp3" metadataURI:source tags:nil edit:SGLocalFileEditFor(source) artwork:nil];
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[song]];
    SGLocalPublishAlbums(index.albums);
    if (persistViaTrack) HARNESS_CHECK(SGLocalUpdateTrack(source, @"artists", credits));
    else HARNESS_CHECK(SGLocalUpdateRelease(index.albums.firstObject, @"title", @"Session B"));
    HARNESS_CHECK([SGLocalRelease(@"local:a\nband")[@"members"] isEqual:@[]]);
    HARNESS_CHECK([SGLocalArtistReleases(guest) isEqual:@[@"local:b\nband"]]);
    BOOL changed;
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(@{source:assigned}, SGLocalProtectedDataGeneration(), &changed) && changed);
    SGLocalPublishAlbums(@[]);
    HARNESS_CHECK([SGLocalRelease(@"local:a\nband")[@"members"] isEqual:@[]]);
    HARNESS_CHECK([SGLocalRelease(@"local:b\nband")[@"members"] isEqual:@[assigned]]);
    HARNESS_CHECK([SGLocalArtistReleases(guest) isEqual:@[@"local:b\nband"]]);
    HARNESS_CHECK(saveAndWait(assigned, @{}, nil, NO));
}

static void checkVerification(void) {
    NSString *generated = @"spotify:local:Artist:Original:Take:119";
    NSString *assigned = @"spotify:local:Artist:Original:Take:120";
    NSString *lead = @"spotify:artist:0000000000000000000001";
    NSString *guest = @"spotify:artist:0000000000000000000002";
    SGLocalMusicSong *take = [[SGLocalMusicSong alloc] initWithName:@"take.m4a" metadataURI:generated tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[take]];
    SGLocalPublishAlbums(index.albums);
    SGLocalMusicGroup *album = index.albums.firstObject;
    NSData *oldCover = [@"old artwork" dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK(saveAndWait(assigned, @{@"title":@"Old Take", @"artist":@"Original Artist", @"album":@"Old Album"}, oldCover, YES));
    HARNESS_CHECK(SGLocalUpdateTrack(assigned, @"explicit", @NO));
    HARNESS_CHECK(SGLocalUpdateTrack(assigned, @"written", @[@{@"name":@"Old Writer"}]));
    HARNESS_CHECK(SGLocalUpdateTrack(assigned, @"produced", @[@{@"name":@"Original Producer"}]));
    NSArray *features = @[@{@"name":@"Artist"}, @{@"name":@"Guest", @"uri":guest}];
    HARNESS_CHECK(SGLocalUpdateTrack(generated, @"artists", features));
    HARNESS_CHECK(SGLocalUpdateTrack(generated, @"explicit", @YES));
    HARNESS_CHECK(SGLocalUpdateTrack(generated, @"written", @[@{@"name":@"Writer"}]));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", @[@{@"name":@"Lead", @"uri":lead}]));
    HARNESS_CHECK(([[SGLocalArtists(generated) valueForKey:@"uri"] isEqual:@[lead, guest]]));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"title", @"Edited Release"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"mixtape"}));
    NSData *cover = [@"cover bytes" dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK(saveAndWait(generated, @{@"title":@"Edited Take"}, cover, YES));
    BOOL changed;
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(@{generated:assigned}, SGLocalProtectedDataGeneration(), &changed) && changed);
    SGLocalMusicSong *verified = [[SGLocalMusicSong alloc] initWithName:@"take.m4a" metadataURI:assigned tags:nil
        edit:SGLocalFileEditFor(assigned) artwork:nil];
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[verified]];
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(@{generated:assigned}, SGLocalProtectedDataGeneration(), &changed) && !changed);
    SGLocalMusicGroup *rescanned = index.albums.firstObject;
    HARNESS_CHECK([rescanned.releaseID isEqual:@"local:original\nartist"] && [rescanned.name isEqual:@"Edited Release"]);
    HARNESS_CHECK([verified.performer isEqual:@"Lead, Guest"] && [SGLocalShelf(rescanned.releaseID, guest) isEqual:@"mixtape"]);
    NSDictionary *metadata = SGLocalTrackMetadata(nil, assigned, YES);
    HARNESS_CHECK([metadata[@"title"] isEqual:@"Edited Take"] && [metadata[@"album_title"] isEqual:@"Edited Release"]);
    HARNESS_CHECK([metadata[@"artist_uri"] isEqual:lead] && [metadata[@"artist_uri:1"] isEqual:guest]);
    HARNESS_CHECK([metadata[@"is_explicit"] isEqual:@"true"] && [SGLocalTrack(assigned)[@"written"][0][@"name"] isEqual:@"Writer"]);
    HARNESS_CHECK([[NSData dataWithContentsOfFile:SGLocalTrackCoverPath(assigned)] isEqual:cover]);
    HARNESS_CHECK([SGLocalTrack(assigned)[@"produced"][0][@"name"] isEqual:@"Original Producer"]);
    HARNESS_CHECK([NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLocalReleases][assigned][@"explicit"] != nil);
    HARNESS_CHECK(SGLocalUpdateTrack(assigned, @"artists", @[@{@"name":@"Guest", @"uri":guest}]));
    HARNESS_CHECK(([[SGLocalArtists(assigned) valueForKey:@"uri"] isEqual:@[lead, guest]]));
    HARNESS_CHECK(saveAndWait(assigned, @{}, nil, NO));
}

static void checkReleaseOnlyVerification(void) {
    NSString *generated = @"spotify:local:Band:Session:First:80";
    NSString *assigned = @"spotify:local:Band:Session:First:81";
    NSDictionary *mapping = @{generated:assigned};
    NSString *lead = @"spotify:artist:0000000000000000000011", *guest = @"spotify:artist:0000000000000000000012";
    NSData *cover = [@"preserved artwork" dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK(saveAndWait(assigned, @{@"artist":@"Former", @"album":@"Previous"}, cover, YES));
    NSString *lyrics = SGLocalFileLyricsKey(assigned);
    HARNESS_CHECK(![lyrics isEqual:assigned]);
    SGLocalMusicSong *previous = [[SGLocalMusicSong alloc] initWithName:@"first.m4a" metadataURI:assigned tags:nil
        edit:SGLocalFileEditFor(assigned) artwork:nil];
    SGLocalMusicIndex *old = [[SGLocalMusicIndex alloc] initWithSongs:@[previous]];
    HARNESS_CHECK(SGLocalUpdateRelease(old.albums.firstObject, @"title", @"Obsolete"));

    SGLocalMusicSong *source = [[SGLocalMusicSong alloc] initWithName:@"first.m4a" metadataURI:generated tags:nil edit:nil artwork:nil];
    SGLocalMusicSong *duplicate = [[SGLocalMusicSong alloc] initWithName:@"copy.m4a" metadataURI:assigned tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[source, duplicate]];
    SGLocalMusicGroup *album = index.albums.firstObject;
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"title", @"Sessions"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", @[@{@"name":@"Band", @"uri":lead}, @{@"name":@"Guest", @"uri":guest}]));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"compilation"}));
    HARNESS_CHECK(!SGLocalFileEditFor(generated) && !SGLocalTrack(generated));
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *before = [defaults dictionaryForKey:SGKeyLocalReleases];
    Method persist = class_getInstanceMethod(defaults.class, @selector(setObject:forKey:));
    IMP original = method_getImplementation(persist);
    IMP reject = imp_implementationWithBlock(^(NSUserDefaults *store, id value, NSString *key) {
        if (![key isEqual:SGKeyLocalFileEdits])
            ((void (*)(id, SEL, id, id))original)(store, @selector(setObject:forKey:), value, key);
    });
    BOOL changed;
    method_setImplementation(persist, reject);
    BOOL adopted = SGLocalAdoptVerifiedURIs(mapping, SGLocalProtectedDataGeneration(), &changed);
    method_setImplementation(persist, original);
    imp_removeBlock(reject);
    HARNESS_CHECK(!adopted && !changed && [before isEqual:[defaults dictionaryForKey:SGKeyLocalReleases]]);
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(mapping, SGLocalProtectedDataGeneration(), &changed) && changed);
    SGLocalMusicSong *verified = [[SGLocalMusicSong alloc] initWithName:@"first.m4a" metadataURI:assigned tags:nil
        edit:SGLocalFileEditFor(assigned) artwork:nil];
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[verified]];
    SGLocalPublishAlbums(index.albums);
    SGLocalMusicGroup *rescanned = index.albums.firstObject;
    HARNESS_CHECK([rescanned.releaseID isEqual:@"local:session\nband"] && [rescanned.name isEqual:@"Sessions"]);
    HARNESS_CHECK(([[SGLocalArtists(assigned) valueForKey:@"uri"] isEqual:@[lead, guest]]));
    HARNESS_CHECK([SGLocalShelf(rescanned.releaseID, guest) isEqual:@"compilation"]);
    HARNESS_CHECK([SGLocalFileLyricsKey(assigned) isEqual:lyrics] && [[NSData dataWithContentsOfFile:SGLocalTrackCoverPath(assigned)] isEqual:cover]);
    HARNESS_CHECK([SGLocalRelease(@"local:session\nband")[@"members"] isEqual:@[assigned]]);
    HARNESS_CHECK([SGLocalRelease(@"local:previous\nformer")[@"members"] isEqual:@[]]);
    HARNESS_CHECK(saveAndWait(assigned, @{@"album":@"Intentional"}, nil, YES));
    HARNESS_CHECK(SGLocalAdoptVerifiedURIs(mapping, SGLocalProtectedDataGeneration(), &changed) && !changed);
    HARNESS_CHECK([SGLocalFileEditFor(assigned)[@"album"] isEqual:@"Intentional"]);
    HARNESS_CHECK(saveAndWait(assigned, @{}, nil, NO));
}

static void checkLegacyPlacement(void) {
    NSString *lead = @"spotify:artist:0000000000000000000006";
    NSString *guest = @"spotify:artist:0000000000000000000007";
    NSString *key = @"local:archive\nband";
    NSString *uri = @"spotify:local:Band:Archive:Overture:140";
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@{guest:@{@"local":@[key]}, lead:@{@"local":@[key]}} forKey:SGRKeyArtistReleaseOverrides];
    HARNESS_CHECK(([[SGLocalArtists(uri) valueForKey:@"uri"] isEqual:@[lead, guest]]));
    SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:@"overture.mp3" metadataURI:uri tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[song]];
    SGLocalMusicGroup *album = index.albums.firstObject;
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK(([[song.credits valueForKey:@"uri"] isEqual:@[lead, guest]]));
    HARNESS_CHECK([SGLocalShelf(key, guest) isEqual:@"appears"]);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"mixtape"}));
    HARNESS_CHECK([SGLocalShelf(key, guest) isEqual:@"mixtape"] && [SGLocalArtistReleases(guest) containsObject:key]);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"hidden"}));
    HARNESS_CHECK(![SGLocalArtistReleases(guest) containsObject:key] && [SGLocalArtistReleases(lead) containsObject:key]);
    SGLocalPublishAlbums(@[]);
    NSDictionary *stored = [defaults dictionaryForKey:SGKeyLocalReleases][key];
    HARNESS_CHECK([stored[@"shelves"][guest] isEqual:@"hidden"] && [stored[@"artists"][1][@"uri"] isEqual:guest]);
    HARNESS_CHECK(([[SGLocalArtists(uri) valueForKey:@"uri"] isEqual:@[lead, guest]]));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", nil));
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[song]];
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK(!song.credits.firstObject[@"uri"] && !SGLocalArtists(uri).firstObject[@"uri"]);
    HARNESS_CHECK(!SGLocalShelf(key, lead) && ![SGLocalArtistReleases(lead) containsObject:key]);
    [defaults removeObjectForKey:SGRKeyArtistReleaseOverrides];
}

static void checkLegacyLink(void) {
    NSString *artist = @"spotify:artist:0000000000000000000008";
    NSString *guest = @"spotify:artist:0000000000000000000009";
    NSString *key = @"local:older\nband";
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@{artist:@{@"local":@[key]}} forKey:SGRKeyArtistReleaseOverrides];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[
        song(@"first.mp3", @{@"album":@"Older", @"artist":@"Band"}, nil)]];
    SGLocalMusicGroup *album = index.albums.firstObject;
    NSArray *artists = [SGLocalAlbumArtists(album) arrayByAddingObject:@{@"name":@"Guest", @"uri":guest}];
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", artists));
    HARNESS_CHECK([SGLocalShelf(key, artist) isEqual:@"primary"] && [SGLocalShelf(key, guest) isEqual:@"appears"]);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", nil));
    HARNESS_CHECK(!SGLocalAlbumArtists(album).firstObject[@"uri"] && !SGLocalArtistReleases(artist).count);
    [defaults removeObjectForKey:SGRKeyArtistReleaseOverrides];
}

static void checkReleases(void) {
    NSString *lead = @"spotify:artist:0000000000000000000001";
    NSString *guest = @"spotify:artist:0000000000000000000002";
    NSString *track = @"spotify:track:0000000000000000000003";
    NSString *uri = @"spotify:local:Lead:Session:Night:121";
    NSData *artist = SGPBSerialize(@[SGPBString(1, guest), SGPBString(2, @"Guest")]);
    NSData *sample = SGPBSerialize(@[SGPBString(1, track), SGPBString(2, @"Day"),
        SGPBBytes(5, SGPBSerialize(@[SGPBBytes(4, artist)]))]);
    NSData *response = SGPBSerialize(@[SGPBBytes(1, artist), SGPBBytes(1, sample), SGPBBytes(1, NSData.data)]);
    HARNESS_CHECK(([SGLocalSearchCredits(response, @"artist") isEqual:@[@{@"uri":guest, @"name":@"Guest"}]]));
    NSArray *samples = SGLocalSearchCredits(response, @"track");
    HARNESS_CHECK(([samples isEqual:@[@{@"uri":track, @"name":@"Day · Guest"}]]));
    SGLocalMusicSong *night = [[SGLocalMusicSong alloc] initWithName:@"night.m4a" metadataURI:uri tags:nil edit:nil artwork:nil];
    SGLocalMusicSong *morning = [[SGLocalMusicSong alloc] initWithName:@"morning.m4a"
        metadataURI:@"spotify:local:Lead:Session:Morning:90" tags:nil edit:nil artwork:nil];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[night]];
    SGLocalMusicGroup *album = index.albums.firstObject;
    HARNESS_CHECK([album.name isEqual:@"Night"] && night.seconds == 121 && !night.playbackURI);
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK([SGLocalTrackMetadata(nil, uri, YES)[@"album_title"] isEqual:@"Night"]);
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[morning, night]];
    album = index.albums.firstObject;
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"type", @"single"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"order", @[@"night.m4a", @"morning.m4a"]));
    HARNESS_CHECK(!SGLocalUpdateRelease(album, @"date", @"2023-02-29"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"date", @"2024-02-29"));
    HARNESS_CHECK(!SGLocalUpdateRelease(album, @"cover", @"../outside.jpg"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"cover", @"wash.jpg"));
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"artists", @[@{@"name":@"Lead", @"uri":lead}, @{@"name":@"Guest", @"uri":guest}]));
    HARNESS_CHECK([SGLocalArtistReleases(lead) isEqual:@[@"local:session\nlead"]]);
    HARNESS_CHECK([SGLocalShelf(album.releaseID, guest) isEqual:@"appears"]);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"mixtape"}));
    HARNESS_CHECK([SGLocalShelf(album.releaseID, guest) isEqual:@"mixtape"]);
    HARNESS_CHECK(SGLocalUpdateRelease(album, @"shelves", @{guest:@"hidden"}));
    HARNESS_CHECK(!SGLocalArtistReleases(guest).count && SGLocalArtistReleases(lead).count == 1);
    HARNESS_CHECK(SGLocalUpdateTrack(uri, @"explicit", @YES));
    HARNESS_CHECK(SGLocalUpdateTrack(uri, @"written", @[@{@"name":@"Writer"}]));
    HARNESS_CHECK(SGLocalUpdateTrack(uri, @"samples", samples));
    HARNESS_CHECK(!SGLocalUpdateTrack(uri, @"artists", samples));
    SGLocalMusicSong *updated = [[SGLocalMusicSong alloc] initWithName:@"night.m4a" metadataURI:uri tags:nil edit:nil artwork:nil];
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[morning, updated]];
    SGLocalPublishAlbums(index.albums);
    HARNESS_CHECK([index.albums.firstObject.name isEqual:@"Night"]);
    HARNESS_CHECK(([index.albums.firstObject.songs isEqual:@[updated, morning]]));
    HARNESS_CHECK(updated.explicitSong && SGLocalSongMatches(updated, @"writer") && SGLocalSongMatches(updated, @"DAY") &&
                  SGLocalSongMatches(updated, @"Guest") && !SGLocalSongMatches(updated, @"Absent"));
    HARNESS_CHECK(SGLocalUpdateRelease(index.albums.firstObject, @"title", @"Dusk"));
    __block NSDictionary *meta;
    dispatch_sync(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        meta = SGLocalTrackMetadata(@{@"artist_name:2":@"Stale", @"artist_uri:2":guest}, uri, YES);
    });
    HARNESS_CHECK([meta[@"album_title"] isEqual:@"Dusk"] && [meta[@"is_explicit"] isEqual:@"true"]);
    HARNESS_CHECK([meta[@"artist_uri"] isEqual:lead] && [meta[@"artist_name:1"] isEqual:@"Guest"] &&
        [meta[@"artist_uri:1"] isEqual:guest] && !meta[@"artist_name:2"] && !meta[@"artist_uri:2"]);
    HARNESS_CHECK([SGLocalFileCoverInURL(meta[@"image_url"]).lastPathComponent isEqual:@"wash.jpg"]);
    HARNESS_CHECK(!SGLocalTrackMetadata(nil, uri, NO)[@"image_url"]);
    HARNESS_CHECK([NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLocalReleases][album.releaseID][@"date"] != nil);
}

int main(void) {
    @autoreleasepool {
        checkDuplicateMembership();
        SGLocalMusicSong *a = song(@"Live/A.flac", @{@"title": @"A", @"artist": @"Guest", @"albumArtist": @"Ensemble", @"album": @"Night", @"disc": @2, @"track": @1}, @{});
        SGLocalMusicSong *b = song(@"Live/B.m4a", @{@"title": @"B", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @2}, @{});
        SGLocalMusicSong *c = song(@"C.mp3", @{@"title": @"C", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @1}, @{});
        SGLocalMusicSong *d = song(@"Live/D.flac", @{@"title": @"D", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @2}, @{});
        SGLocalMusicSong *missing = song(@"unlabelled.flac", @{}, @{});
        SGLocalMusicSong *other = song(@"Other.mp3", @{@"artist": @"Other", @"album": @"Night"}, @{});
        SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[a, b, c, d, missing, other]];
        HARNESS_CHECK([index artistNamed:@"Ensemble"].songs.count == 4);
        HARNESS_CHECK([a.performer isEqual:@"Guest"] && [a.artist isEqual:@"Ensemble"]);
        HARNESS_CHECK(index.albums.count == 3);
        SGLocalMusicGroup *album = [index albumsForArtist:[index artistNamed:@"Ensemble"]].firstObject;
        HARNESS_CHECK(([[album.songs valueForKey:@"title"] isEqual:@[@"C", @"B", @"D", @"A"]]));
        HARNESS_CHECK(index.artists.firstObject.name.length == 0 && index.artists.firstObject.songs.count == 1);
        HARNESS_CHECK([[index.albums valueForKey:@"name"] containsObject:@"unlabelled"]);
        HARNESS_CHECK(([[index.folders valueForKey:@"name"] isEqual:@[@"", @"Live"]]));
        HARNESS_CHECK(index.folders.lastObject.songs.count == 3);
        HARNESS_CHECK([[index artistNamed:@"eNsEmBlE"].name isEqual:@"Ensemble"]);
        HARNESS_CHECK([index artistNamed:@"Absent"] == nil && [index artistNamed:@""] == nil);
        SGLocalMusicSong *edited = song(@"edited.mp3", @{@"title": @"Original", @"album": @"Old", @"artist": @"Old Artist"},
            @{@"title": @"My Title", @"artist": @"My Artist", @"album": @"My Album"});
        HARNESS_CHECK([edited.title isEqual:@"My Title"] && [edited.artist isEqual:@"My Artist"] && [edited.album isEqual:@"My Album"]);
        SGLocalMusicSong *credit = song(@"live.mp3", @{@"performer": @"Lead, Guest", @"albumArtist": @"Ensemble"},
            @{@"artist": @"New Credit"});
        HARNESS_CHECK([credit.performer isEqual:@"New Credit"] && [credit.artist isEqual:@"Ensemble"]);
        NSDictionary *partialTags = @{@"albumArtist": @"Ensemble", @"title": @"Live"};
        SGLocalMusicSong *intro = song(@"intro.m4a", @{@"artist": @"Ensemble"}, nil);
        SGLocalMusicIndex *before = [[SGLocalMusicIndex alloc] initWithSongs:@[intro, song(@"live.m4a", partialTags, nil)]];
        SGLocalMusicSong *partial = [[SGLocalMusicSong alloc] initWithName:@"live.m4a"
            metadataURI:@"spotify:local:Lead+%26+Guest:Night:Song:120" tags:partialTags edit:nil artwork:nil];
        SGLocalMusicIndex *after = [[SGLocalMusicIndex alloc] initWithSongs:@[intro, partial]];
        HARNESS_CHECK(([before.albums.firstObject.key isEqual:@[@"", @"ensemble"]]));
        HARNESS_CHECK([after.albums.firstObject.key isEqual:before.albums.firstObject.key]);
        HARNESS_CHECK(([after.albums.firstObject.songs isEqual:@[intro, partial]]));
        HARNESS_CHECK([partial.performer isEqual:@"Lead & Guest"] && [partial.artist isEqual:@"Ensemble"]);
        HARNESS_CHECK(SGLocalMusicSupportsVersion(@"9.1.90") && SGLocalMusicSupportsVersion(@"9.2.0"));
        HARNESS_CHECK(SGLocalMusicSupportsVersion(@"9.2.6") && SGLocalMusicSupportsVersion(@"9.2.10"));
        HARNESS_CHECK(!SGLocalMusicSupportsVersion(@"9.2.1"));
        HARNESS_CHECK(!SGLocalMusicSupportsVersion(@"9.1.78") && !SGLocalMusicSupportsVersion(@"9.1.88"));
        NSError *free = [NSError errorWithDomain:@"com.spotify.SPTPlayer" code:101
            userInfo:@{@"kSPTPlayerErrorDisallowReasonsKey": [NSSet setWithObject:@"mft_disallow"]}];
        HARNESS_CHECK([SGLocalMusicFailureMessage(free) isEqual:@"Spotify Free limits playing chosen songs. Spoof Premium in Retrine Settings lifts this limit."]);
        NSError *conflict = [NSError errorWithDomain:@"com.spotify.SPTPlayer" code:100 userInfo:nil];
        HARNESS_CHECK([SGLocalMusicFailureMessage(conflict) isEqual:@"Spotify could not play this."]);
        SGLocalMusicObservations *observations = [SGLocalMusicObservations new];
        NSArray *originalIdentity = @[@1, @10, @100, @42, @0, @42, @0];
        NSArray *replacementIdentity = @[@1, @11, @100, @42, @0, @42, @0];
        NSDictionary *pending = [observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"first"
            readIdentity:^{ return originalIdentity; }];
        HARNESS_CHECK([observations verifiedObservation:pending currentIdentity:replacementIdentity] == nil);
        HARNESS_CHECK([observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"first"
            readIdentity:^{ HARNESS_FAIL(@"Position report reread a replaced file"); return replacementIdentity; }] == nil);
        NSDictionary *replayed = [observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"second"
            readIdentity:^{ return replacementIdentity; }];
        HARNESS_CHECK(([[observations verifiedObservation:replayed currentIdentity:replacementIdentity]
            isEqual:@{@"uri": @"spotify:local:::same:180", @"identity": @[@1, @11, @100, @42, @0, @42, @0]}]));
        HARNESS_CHECK(!SGLocalMusicObservationContract(ObservationStateWithoutLoading.class, ObservationTrack.class));
        HARNESS_CHECK(!SGLocalMusicObservationContract(ObservationState.class, NSObject.class));
        HARNESS_CHECK(SGLocalMusicObservationContract(ObservationState.class, ObservationTrack.class));
        SGLocalMusicFileCache *files = [SGLocalMusicFileCache new];
        __block NSArray *identity = @[@1, @10, @100, @42, @0, @42, @0];
        [files entryForName:@"same.m4a" identity:^{ return identity; } read:^{ return @{@"title": @"Old"}; }];
        identity = @[@1, @11, @100, @42, @0, @42, @0];
        NSDictionary *fresh = [files entryForName:@"same.m4a" identity:^{ return identity; } read:^{ return @{@"title": @"Fresh"}; }];
        HARNESS_CHECK([fresh[@"metadata"][@"title"] isEqual:@"Fresh"]);
        identity = @[@1, @12, @100, @42, @0, @42, @0];
        HARNESS_CHECK(([files entryForName:@"same.m4a" identity:^{ return identity; } read:^{
            identity = @[@1, @13, @100, @42, @0, @42, @0];
            return @{@"title": @"Superseded"};
        }] == nil));
        SGLocalMusicArtworkReference *first = [[SGLocalMusicArtworkReference alloc] initWithURL:[NSURL fileURLWithPath:@"/one"]
            identity:@[@1] format:@"fixture" item:0 edited:NO];
        SGLocalMusicArtworkReference *second = [[SGLocalMusicArtworkReference alloc] initWithURL:[NSURL fileURLWithPath:@"/two"]
            identity:@[@2] format:@"fixture" item:0 edited:NO];
        SGLocalMusicSong *one = [[SGLocalMusicSong alloc] initWithName:@"one" metadataURI:nil tags:@{@"artist": @"Artist", @"album": @"Album"} edit:@{} artwork:first];
        SGLocalMusicSong *two = [[SGLocalMusicSong alloc] initWithName:@"two" metadataURI:nil tags:@{@"artist": @"Artist", @"album": @"Album"} edit:@{} artwork:second];
        __unused SGLocalMusicIndex *sharedAlbum = [[SGLocalMusicIndex alloc] initWithSongs:@[one, two]];
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        UIImage *red = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2, 2) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 2, 2));
        }];
        SGLocalMusicArtworkCache *artwork = [SGLocalMusicArtworkCache new];
        [artwork imageForReference:one.artwork pixelSize:2 decode:^{ return red; }];
        HARNESS_CHECK([artwork imageForReference:two.artwork pixelSize:2 decode:^{ return (UIImage *)nil; }] == red);
        checkReleases();
        checkVerification();
        checkRegrouping(NO);
        checkRegrouping(YES);
        checkReleaseOnlyVerification();
        checkLegacyPlacement();
        checkLegacyLink();
        NSLog(@"[harness] PASS local pages: grouping, ordering, edit overlay, artist lookup, build gating and Spotify refusal messages");
        NSLog(@"[harness] PASS reimport identity/pending replacement and shared album artwork cache entry");
        NSLog(@"[harness] PASS stale playback observation rejection, fresh-load verification and missing-selector gating");
    }
    return 0;
}
