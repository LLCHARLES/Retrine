#import <Foundation/Foundation.h>
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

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
    BOOL leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    NSInteger days[] = {31, 28 + leap, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    return month >= 1 && month <= 12 && day >= 1 && day <= days[month - 1];
}

static inline BOOL SGRArtistReleaseOverridesValid(NSDictionary *value) {
    const NSUInteger maxArtists = 2000, maxEntries = 20000;
    if (![value isKindOfClass:NSDictionary.class] || !value.count || value.count > maxArtists) return NO;
    NSUInteger entries = 0;
    for (NSString *artist in value) {
        NSDictionary *page = value[artist];
        if (!SGSpotifyValidURI(artist, @"artist") || ![page isKindOfClass:NSDictionary.class] || !page.count) return NO;
        NSArray *order = page[@"order"];
        NSDictionary *releases = page[@"releases"];
        if (page.count != !!order + !!releases ||
            (order && (![order isKindOfClass:NSArray.class] || !order.count)) ||
            (releases && (![releases isKindOfClass:NSDictionary.class] || !releases.count))) return NO;
        entries += order.count + releases.count;
        if (entries > maxEntries) return NO;
        for (NSString *uri in order) if (!SGSpotifyValidURI(uri, @"album")) return NO;
        if (order && [NSSet setWithArray:order].count != order.count) return NO;
        for (NSString *uri in releases) {
            NSDictionary *edit = releases[uri];
            if (!SGSpotifyValidURI(uri, @"album") || ![edit isKindOfClass:NSDictionary.class] || !edit.count) return NO;
            NSString *type = edit[@"type"], *date = edit[@"date"];
            if (edit.count != !!type + !!date || (date && !SGRReleaseDateValid(date)) ||
                (type && (![type isKindOfClass:NSString.class] || ![SGRReleaseTypes() containsObject:type]))) return NO;
        }
    }
    return YES;
}

extern NSNotificationName const SGRArtistReleaseOverridesDidChange;
NSDictionary *SGRArtistReleaseOverrides(NSString *artist);
// Pass nil for both fields to restore the original release, or nil order to restore Spotify order.
void SGRArtistSetRelease(NSString *artist, NSString *album, NSString *date, NSString *type);
void SGRArtistSetReleaseOrder(NSString *artist, NSArray<NSString *> *order);
void SGRArtistResetReleases(NSString *artist);
