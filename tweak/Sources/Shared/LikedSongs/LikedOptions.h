#import <Foundation/Foundation.h>

#define SGKeyLikedIndex @"spotifyglass.likedSongs.index"
#define SGKeyPlaylistIndex @"spotifyglass.playlist.index"
#define SGKeyLikedFilters @"spotifyglass.likedSongs.filters"
#define SGKeyLikedFilterNames @"spotifyglass.likedSongs.filterNames"
#define SGKeyLikedFilterService @"spotifyglass.likedSongs.filterService"

enum { SGFilterLimit = 12, SGFilterNameLength = 40 };

static inline BOOL SGLikedNamesValid(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count] > SGFilterLimit) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *name in value) {
        if (![name isKindOfClass:NSString.class] || !name.length || name.length > SGFilterNameLength ||
            ![name isEqual:[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
            [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length || [seen containsObject:name.lowercaseString]) return NO;
        [seen addObject:name.lowercaseString];
    }
    return YES;
}

static inline NSArray<NSString *> *SGLikedNames(void) {
    NSArray *names = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyLikedFilterNames];
    return SGLikedNamesValid(names) ? names : @[];
}
