// Traditional Chinese song and artist names shown in Simplified Chinese (Shared/ChineseText): the
// redesign's player and mini player, and the system's now playing for the lock screen. The
// conversion is display only; Spotify's own metadata is never rewritten.
#import <Foundation/Foundation.h>

@class SGModRow;

// On until switched off, in the Player settings and on the Lock screen page.
#define SGKeyTitlesSimplifyChinese @"spotifyglass.titles.simplifyChinese"
extern NSNotificationName const SGSimplifyChineseTitlesDidChangeNotification;
BOOL SGSimplifyChineseTitlesOn(void);

// The lyrics sources' own switch (Spicy Lyrics and BiniLyrics), on until switched off in Lyrics
// settings. Posted when it flips, so kept answers made under the old setting are dropped.
#define SGKeyLyricsSimplifyChinese @"spotifyglass.lyrics.spicy.simplifyChinese"
extern NSNotificationName const SGSimplifyChineseLyricsDidChangeNotification;
BOOL SGSimplifyChineseLyricsOn(void);

// The text with Traditional Chinese characters converted to Simplified by the system's own
// transform, or the text itself where it holds no Han characters or no transform works.
// Safe on any thread; answers are kept per text.
NSString *SGSimplifiedChineseText(NSString *text);

// The switch above, applying at once.
SGModRow *SGSimplifyChineseTitlesRow(void);
