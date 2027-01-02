#import "LyricsSources.h"
#import "LyricsWriters.h"

// Keep the provider adapter separate from the standalone TTML parser.
SGLyricsResult *SGTTMLResult(NSString *xml, BOOL wordTimed, id metadata) {
    NSArray<NSString *> *lyricists = nil;
    NSArray<SGKaraokeLine *> *lines = SGTTMLRead(xml, NO, metadata, &lyricists);
    if (!lines) return nil;
    SGLyricsResult *result = [SGLyricsResult new];
    result.synced = SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    result.wordTimed = result.synced && wordTimed;
    result.karaokeLines = lines;
    NSArray<NSNumber *> *starts;
    NSArray<NSString *> *texts;
    SGLyricsPageLines(lines, &starts, &texts);
    result.starts = starts;
    result.texts = texts;
    result.lyricists = lyricists;
    return result;
}
