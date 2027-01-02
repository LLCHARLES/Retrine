#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"

@class SGLocalMusicGroup, SGLocalMusicSong;

#define SGKeyLocalReleases @"spotifyglass.localFiles.releases"
#define SGRKeyArtistReleaseOverrides @"spotifyglass.redesign.artist.releaseOverrides"

static inline NSArray<NSString *> *SGRReleaseTypes(void) {
    return @[@"album", @"single", @"ep", @"compilation", @"mixtape"];
}

static inline BOOL SGRReleaseDateValid(NSString *date) {
    if (![date isKindOfClass:NSString.class] || (date.length != 4 && date.length != 10)) return NO;
    for (NSUInteger i = 0; i < date.length; i++) {
        unichar c = [date characterAtIndex:i];
        if (i == 4 || i == 7 ? c != '-' : (c < '0' || c > '9')) return NO;
    }
    NSInteger year = [date substringToIndex:4].integerValue;
    if (!year || date.length == 4) return year != 0;
    NSInteger month = [date substringWithRange:NSMakeRange(5, 2)].integerValue;
    NSInteger day = [date substringFromIndex:8].integerValue;
    return SGSpotifyReleaseDayValid(year, month, day);
}

static const NSUInteger SGRLocalAlbumTagLimit = 512;
static NSString *const SGRLocalAlbumPrefix = @"local:";

static inline NSString *SGRLocalAlbumID(NSArray<NSString *> *key) {
    if (key.count != 2) return nil;
    for (NSString *tag in key)
        if (![tag isKindOfClass:NSString.class] || tag.length > SGRLocalAlbumTagLimit || ![tag isEqual:tag.lowercaseString] ||
            ![tag isEqual:[tag stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
            [tag rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    return [SGRLocalAlbumPrefix stringByAppendingString:[key componentsJoinedByString:@"\n"]];
}

static inline NSArray<NSString *> *SGRLocalAlbumKey(NSString *uri) {
    if (![uri isKindOfClass:NSString.class] || uri.length > SGRLocalAlbumPrefix.length + 2 * SGRLocalAlbumTagLimit + 1 ||
        ![uri hasPrefix:SGRLocalAlbumPrefix]) return nil;
    NSArray *key = [[uri substringFromIndex:SGRLocalAlbumPrefix.length] componentsSeparatedByString:@"\n"];
    return SGRLocalAlbumID(key) ? key : nil;
}

NSArray<NSString *> *SGLocalCreditRoles(void);
NSArray<NSString *> *SGLocalShelves(void);
NSDictionary *SGLocalRelease(NSString *identifier);
NSDictionary *SGLocalLegacyReleaseDetails(void);
NSArray<NSDictionary *> *SGLocalLegacyArtists(NSDictionary *details, NSString *tagArtist);
NSDictionary *SGLocalTrack(NSString *uri);
NSArray<NSDictionary *> *SGLocalArtists(NSString *uri);
NSArray<NSDictionary *> *SGLocalAlbumArtists(SGLocalMusicGroup *album);
NSArray<NSDictionary *> *SGLocalSongArtists(NSArray *performers, NSString *tagArtist, NSArray *releaseArtists);
NSString *SGLocalReleaseTitle(SGLocalMusicGroup *album, NSString *type);
NSString *SGLocalShelf(NSString *identifier, NSString *artist);
NSArray<NSString *> *SGLocalArtistReleases(NSString *artist);
BOOL SGLocalSetArtistLinks(NSString *artist, NSArray<NSString *> *albums, BOOL linked, BOOL *changed);
BOOL SGLocalUpdateRelease(SGLocalMusicGroup *album, NSString *key, id value);
BOOL SGLocalUpdateTrack(NSString *uri, NSString *key, id value);
void SGLocalSetReleaseCover(SGLocalMusicGroup *album, NSData *cover, void (^done)(BOOL));
void SGLocalPublishAlbums(NSArray<SGLocalMusicGroup *> *albums);
BOOL SGLocalAdoptVerifiedURIs(NSDictionary<NSString *, NSString *> *verified, NSUInteger generation, BOOL *changed);
NSDictionary *SGLocalTrackMetadata(NSDictionary *original, NSString *uri, BOOL covers);
NSString *SGLocalTrackCoverPath(NSString *uri);
BOOL SGLocalSongMatches(SGLocalMusicSong *song, NSString *query);
