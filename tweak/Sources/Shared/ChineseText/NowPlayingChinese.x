// The lock screen's half of Shared/ChineseText: the system's now playing info goes out with its
// title, artist and album in Simplified Chinese, while the getter keeps giving back Spotify's own
// dictionary, so every reader in the app still compares against the names Spotify sent. This file
// sorts before Shared/LockScreenLyrics and Shared/Player, so its hook is the innermost of the
// setter's: the extras and the lock screen's lyric line are already on the dictionary it receives,
// and the lock screen lyrics hook above it keeps the unconverted dictionary behind its getter.
#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"
#import "Shared/ChineseText/ChineseText.h"

static NSDictionary *sg_original;
static NSObject *sg_lock;

%hook MPNowPlayingInfoCenter
- (void)setNowPlayingInfo:(NSDictionary *)info {
    @synchronized (sg_lock) { sg_original = [info copy]; }
    if (!info || !SGSimplifyChineseTitlesOn()) {
        %orig;
        return;
    }
    NSMutableDictionary *shown = nil;
    for (NSString *key in @[MPMediaItemPropertyTitle, MPMediaItemPropertyArtist, MPMediaItemPropertyAlbumTitle]) {
        id value = info[key];
        if (![value isKindOfClass:NSString.class]) continue;
        NSString *converted = SGSimplifiedChineseText(value);
        if ([converted isEqualToString:value]) continue;
        if (!shown) shown = [info mutableCopy];
        shown[key] = converted;
    }
    %orig(shown ?: info);
}

- (NSDictionary *)nowPlayingInfo {
    NSDictionary *info;
    @synchronized (sg_lock) { info = sg_original; }
    return info ?: %orig;
}
%end

%ctor {
    sg_lock = [NSObject new];
    %init;
}
