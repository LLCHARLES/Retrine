// The lyricists a song credits, as the lyrics view shows them at the end of the lines. The names
// come from Spotify's track credits first, then from the lyrics sheet itself. Main queue, except
// the pure parsers.
#import <Foundation/Foundation.h>

enum { SGLyricsMaxWriters = 32, SGLyricsMaxWriterLength = 160 };

static inline NSString *SGLyricsWriterName(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *name = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length || name.length > SGLyricsMaxWriterLength ||
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    static NSSet *missing;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        missing = [NSSet setWithArray:@[@"n/a", @"n.a.", @"unknown", @"unknown lyricist", @"not available",
            @"not applicable", @"not credited", @"uncredited", @"none", @"null", @"nil", @"-", @"--", @"—", @"–",
            @"?", @"未知", @"无", @"無", @"暂无", @"暫無", @"不明", @"미상", @"없음"]];
    });
    return [missing containsObject:name.lowercaseString] ? nil : name;
}

// Free text uses list separators. Exact lists may contain a name with a slash of its own.
NSArray<NSString *> *SGLyricsWriterNames(id value);
NSArray<NSString *> *SGLyricsWriterNamesExact(id value);
NSArray<NSString *> *SGLyricsMetadataWriters(id metadata);
// Apple Music's closing style: English uses comma-separated names ("A, B, C"); Chinese uses the
// enumeration comma ("A、B、C"). A single name is returned unchanged.
NSString *SGLyricsWritersJoined(NSArray<NSString *> *names, NSString *language);
// Lyricist metadata a lyrics service answered with: LRC's [lr:] and the opening credit rows of
// QRC, NetEase or any other sheet ("作词: …", "Lyrics by: …"). [au:] and "Written by: …" mix in
// the composer and are not read.
NSArray<NSString *> *SGLyricsWritersFromLRC(NSString *lrc);
NSArray<NSString *> *SGLyricsWritersFromLines(NSArray *lines);
NSArray<NSString *> *SGLyricsWritersFromCredits(NSArray<NSString *> *rows, NSRange sung);
@class SGKaraokeLine;
typedef NS_OPTIONS(NSUInteger, SGTTMLOptions) {
    SGTTMLImport = 1 << 0,
    SGTTMLCleanBacking = 1 << 1,
};
NSArray<SGKaraokeLine *> *SGTTMLDocument(NSString *xml, SGTTMLOptions options, NSArray **lyricists, NSArray **songwriters);
// Standalone TTML readers don't need the provider credit parser.
static inline NSArray<SGKaraokeLine *> *SGTTMLRead(NSString *xml, SGTTMLOptions options, id metadata, NSArray<NSString *> **writers) {
    NSArray *explicitNames = nil, *songwriters = nil;
    NSArray *lines = SGTTMLDocument(xml, options, &explicitNames, &songwriters);
    if (!lines) { *writers = nil; return nil; }
    NSArray *names = explicitNames.count ? explicitNames : SGLyricsMetadataWriters(metadata);
    if (!names.count) names = SGLyricsWritersFromLines(lines);
    *writers = names.count ? names : songwriters;
    return lines;
}
// Spotify's track-credits-view reply. Only roles or artist subroles naming the lyricist count;
// the broad "Writers" group also holds composers, so it is filtered per artist by its subroles.
NSArray<NSString *> *SGLyricsWritersFromSpotifyCredits(id root);

// Main queue. The names resolved for a track, in the order they should be shown; nil until then.
NSArray<NSString *> *SGLyricsWritersFor(NSString *trackID);
// Empty names clear only the sheet's credit, never Spotify's own.
void SGLyricsNoteWriters(NSString *trackID, NSArray<NSString *> *names);
@class SGLyricsResult;
void SGLyricsInstallSheetWriters(NSString *trackID, SGLyricsResult *sheet);
// Main queue. A failed request can be tried again on the next visit.
void SGLyricsRequestWriters(NSString *trackID);

// Main queue, object is the track ID, after the names shown for it changed.
extern NSNotificationName const SGLyricsWritersDidChangeNotification;
