#import "ChineseText.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import <MediaPlayer/MediaPlayer.h>

NSNotificationName const SGSimplifyChineseTitlesDidChangeNotification = @"spotifyglass.titles.simplifyChineseDidChange";
NSNotificationName const SGSimplifyChineseLyricsDidChangeNotification = @"spotifyglass.lyrics.spicy.simplifyChineseDidChange";

BOOL SGSimplifyChineseTitlesOn(void) {
    return SGFlag(SGKeyTitlesSimplifyChinese, YES);
}

BOOL SGSimplifyChineseLyricsOn(void) {
    return SGFlag(SGKeyLyricsSimplifyChinese, YES);
}

static BOOL hasHan(NSString *text) {
    static NSCharacterSet *han;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x3400, 0xA000 - 0x3400)];
        [set addCharactersInRange:NSMakeRange(0xF900, 0xFB00 - 0xF900)];
        han = set;
    });
    return [text rangeOfCharacterFromSet:han].location != NSNotFound;
}

// The transform's name is not the same on every system version, so it is settled once, by the name
// that actually turns 轉 into 转; no working name, no conversion.
static NSString *simplifyTransformName(void) {
    static NSString *name;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *candidate in @[@"Hant-Hans", @"Han-Simplified", @"Traditional-Simplified"]) {
            NSMutableString *probe = [@"轉" mutableCopy];
            if (CFStringTransform((__bridge CFMutableStringRef)probe, NULL, (__bridge CFStringRef)candidate, false)
                && [probe isEqualToString:@"转"]) { name = candidate; break; }
        }
        if (!name) SGLog(@"chinese text: this system has no Traditional to Simplified transform");
    });
    return name;
}

NSString *SGSimplifiedChineseText(NSString *text) {
    if (!text.length || !hasHan(text)) return text;
    static NSCache<NSString *, NSString *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kept = [NSCache new];
        kept.countLimit = 512;
    });
    NSString *cached = [kept objectForKey:text];
    if (cached) return cached;
    NSString *name = simplifyTransformName();
    NSString *shown = text;
    if (name) {
        NSMutableString *copy = [text mutableCopy];
        if (CFStringTransform((__bridge CFMutableStringRef)copy, NULL, (__bridge CFStringRef)name, false)) shown = copy;
    }
    [kept setObject:shown forKey:text];
    return shown;
}

SGModRow *SGSimplifyChineseTitlesRow(void) {
    SGModRow *row = SGSwitchRow(@"Interface text in Simplified Chinese",
                               @"Song and artist names in your library, search, the player and the lock screen",
                               SGKeyTitlesSimplifyChinese);
    row.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGSimplifyChineseTitlesDidChangeNotification object:nil];
        // The lock screen reads the now playing info again, converted or not as the switch now says
        // (NowPlayingChinese.x keeps Spotify's own dictionary behind the getter).
        MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
        center.nowPlayingInfo = center.nowPlayingInfo;
    };
    return SGAppliesAtOnce(row);
}
