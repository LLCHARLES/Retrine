#import <UIKit/UIKit.h>

void SGObserveArtistImages(void (^update)(UIImageView *, NSString *));

static inline NSString *SGArtistPortraitKey(NSString *identifier) {
    if (identifier.length != 40 || ![identifier hasPrefix:@"ab676161"]) return nil;
    for (NSUInteger i = 8; i < identifier.length; i++) {
        unichar c = [identifier characterAtIndex:i];
        if (!(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f')) return nil;
    }
    return [identifier substringFromIndex:16];
}
