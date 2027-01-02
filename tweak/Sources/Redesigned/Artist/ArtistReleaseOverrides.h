#import <Foundation/Foundation.h>
#import "Shared/LocalFiles/LocalReleaseStore.h"

static inline BOOL SGRArtistReleaseOverridesValid(NSDictionary *value) {
    const NSUInteger maxArtists = 2000, maxEntries = 20000;
    if (![value isKindOfClass:NSDictionary.class] || !value.count || value.count > maxArtists) return NO;
    NSUInteger entries = 0;
    for (NSString *artist in value) {
        NSDictionary *page = value[artist];
        if (!SGSpotifyValidURI(artist, @"artist") || ![page isKindOfClass:NSDictionary.class] || !page.count) return NO;
        NSArray *order = page[@"order"];
        NSDictionary *releases = page[@"releases"];
        NSArray *local = page[@"local"];
        if (page.count != !!order + !!releases + !!local ||
            (local && (![local isKindOfClass:NSArray.class] || !local.count)) ||
            (order && (![order isKindOfClass:NSArray.class] || !order.count)) ||
            (releases && (![releases isKindOfClass:NSDictionary.class] || !releases.count))) return NO;
        entries += order.count + releases.count + local.count;
        if (entries > maxEntries) return NO;
        for (NSString *uri in local) if (!SGRLocalAlbumKey(uri)) return NO;
        NSSet *links = local ? [NSSet setWithArray:local] : nil;
        if (links.count != local.count) return NO;
        for (NSString *uri in order) if (!SGSpotifyValidURI(uri, @"album") && ![links containsObject:uri]) return NO;
        if (order && [NSSet setWithArray:order].count != order.count) return NO;
        for (NSString *uri in releases) {
            NSDictionary *edit = releases[uri];
            if ((!SGSpotifyValidURI(uri, @"album") && ![links containsObject:uri]) ||
                ![edit isKindOfClass:NSDictionary.class] || !edit.count) return NO;
            NSString *type = edit[@"type"], *date = edit[@"date"];
            if (edit.count != !!type + !!date || (date && !SGRReleaseDateValid(date)) ||
                (type && (![type isKindOfClass:NSString.class] || ![SGRReleaseTypes() containsObject:type]))) return NO;
        }
    }
    return YES;
}

extern NSNotificationName const SGRArtistReleaseOverridesDidChange;
NSDictionary *SGRArtistReleaseOverrides(NSString *artist);
NSDictionary *SGRAlbumReleaseOverride(NSString *album);
NSString *SGRReleaseEditKey(SGSpotifyRelease *item, NSDictionary *edits);
NSDictionary *SGRReleaseTypeLabels(void);
NSArray<NSString *> *SGRReleaseMetadata(NSArray<NSString *> *parts, NSDictionary *edit);
void SGRArtistSetLocalAlbums(NSString *artist, NSArray<NSString *> *albums, BOOL linked);
// Pass nil for both fields to restore the original release, or nil order to restore Spotify order.
void SGRArtistSetRelease(NSString *artist, NSString *album, NSString *date, NSString *type);
void SGRArtistSetReleaseOrder(NSString *artist, NSArray<NSString *> *order);
void SGRArtistResetReleases(NSString *artist);
