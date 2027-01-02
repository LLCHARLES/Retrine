// UI harnesses that link the real LyricsWriters.m have no Spotify metadata transport: a song's lyricists
// come only from SGLyricsNoteWriters, which is all the view needs.
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

void SGSpotifyJSON(NSString *path, void (^done)(id json, NSInteger status)) {
    if (done) done(nil, 0);
}
