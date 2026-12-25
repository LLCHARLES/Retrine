// The label layer of Shared/ChineseText: every UILabel in the app shows Traditional Chinese
// text in Simplified Chinese, so library, search, playlist, artist, album and home rows read
// the same as the player already does. Display only; Spotify's own metadata is never
// rewritten, and turning the titles switch off restores the original text everywhere. Long
// text (artist bios, playlist descriptions) is left alone. Text fields are not UILabels and
// are never touched, so what the user types stays as typed.
#import <UIKit/UIKit.h>
#import "Shared/ChineseText/ChineseText.h"

// Cached so the hot path never reads preferences; kept current by the switch's notification.
static volatile BOOL sg_labelChineseOn;
static const NSUInteger sg_labelChineseMaxLength = 200;

// Japanese titles mix kanji that look Traditional (愛, 車) with kana; any kana in the string
// means it is Japanese, so the whole string is left alone. A kanji-only Japanese title can
// still be converted, an accepted trade-off.
static BOOL sg_hasKana(NSString *text) {
    static NSCharacterSet *kana;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kana = [NSCharacterSet characterSetWithRange:NSMakeRange(0x3040, 0x3100 - 0x3040)];
    });
    return [text rangeOfCharacterFromSet:kana].location != NSNotFound;
}

%hook UILabel
- (void)setText:(NSString *)text {
    if (!sg_labelChineseOn || !text.length || text.length > sg_labelChineseMaxLength || sg_hasKana(text)) {
        %orig;
        return;
    }
    %orig(SGSimplifiedChineseText(text));
}

- (void)setAttributedText:(NSAttributedString *)text {
    if (!sg_labelChineseOn || !text.length || text.length > sg_labelChineseMaxLength) {
        %orig;
        return;
    }
    NSString *plain = text.string;
    if (sg_hasKana(plain) || [SGSimplifiedChineseText(plain) isEqualToString:plain]) {
        %orig;
        return;
    }
    NSMutableAttributedString *shown = [NSMutableAttributedString new];
    [text enumerateAttributesInRange:NSMakeRange(0, text.length) options:0
                          usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attrs, NSRange range, BOOL *stop) {
        NSString *segment = [plain substringWithRange:range];
        [shown appendAttributedString:[[NSAttributedString alloc]
            initWithString:SGSimplifiedChineseText(segment) attributes:attrs]];
    }];
    %orig(shown);
}
%end

%ctor {
    sg_labelChineseOn = SGSimplifyChineseTitlesOn();
    [NSNotificationCenter.defaultCenter addObserverForName:SGSimplifyChineseTitlesDidChangeNotification
                                                    object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        sg_labelChineseOn = SGSimplifyChineseTitlesOn();
    }];
    %init;
}
