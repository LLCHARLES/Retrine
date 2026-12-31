// Pure protobuf helpers for hiding built-in items (Liked Songs, Your Episodes, Local Files)
// from Spotify's YourLibraryService.StreamAll responses without breaking pagination or pin order.
#import <Foundation/Foundation.h>

// Canonical key identifying a YourLibraryRequest stream, ignoring pagination skip/length.
NSData *SGRLibraryFilterListKey(NSData *request);
// Pagination skip offset from YourLibraryRequestHeader (field 11).
uint64_t SGRLibraryRequestSkip(NSData *request);
// Shifts a non-zero pagination skip offset forward by `delta` so later pages stay aligned after removals.
NSData *SGRLibraryShiftRequestSkip(NSData *request, uint64_t delta);
@interface SGRLibraryRemovals : NSObject
- (uint64_t)beforeSkip:(uint64_t)skip list:(NSData *)key;
- (void)record:(NSUInteger)count atSkip:(uint64_t)skip priorRemoved:(uint64_t)prior list:(NSData *)key;
@end
// Removes matching built-in entities from field 2 (entity) and field 3 (pinned_entity) and adjusts
// header counts (field 17 total_count, field 18 pinned_count). Returns nil when unchanged.
NSData *SGRLibraryFilterAnswer(NSData *answer,
                               BOOL hideLikedSongs,
                               BOOL hideYourEpisodes,
                               BOOL hideLocalFiles,
                               uint64_t priorRemovedMain,
                               NSUInteger *removedMain,
                               NSUInteger *removedPins);

// The part of a list a request asked for, and whether it asked how much is left after it. No length is all of it.
typedef struct {
    uint64_t skip, length;
    BOOL remaining;
} SGRLibraryWindow;
// The library page's Downloaded + Albums request asking for the whole list instead, `window` holding the part it
// asked for; nil for any other request. Most albums are dropped, so a page of the answer says nothing about which
// singles belong on it: the singles are counted over the whole list and the window is cut from them.
NSData *SGRLibrarySinglesRequest(NSData *request, SGRLibraryWindow *window);
// The singles in `window` out of that request's whole answer, its counts those of the singles; a total of 1 stands
// for none, so that the page keeps the filter, unless nothing is downloaded at all. Only what names itself a single is one: an album's type is 0, which proto3 leaves out, and an item without album details says nothing.
// `typed` is NO when the answer has items and none of them names a type. nil when the answer does not parse.
NSData *SGRLibrarySinglesAnswer(NSData *answer, SGRLibraryWindow window, BOOL *typed);
