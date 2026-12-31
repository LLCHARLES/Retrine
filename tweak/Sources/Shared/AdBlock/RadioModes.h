#import <Foundation/Foundation.h>

// Spotify rejects autoplay changes even with an override. Keep any set containing
// autoplay restricted so the controls don't offer changes the core won't accept.
static inline BOOL SGRadioModeReasonsOnly(NSSet *reasons) {
    if (![reasons isKindOfClass:NSSet.class] || !reasons.count) return NO;
    for (id reason in reasons) {
        if (![reason isKindOfClass:NSString.class] ||
            (![(NSString *)reason isEqualToString:@"radio"] &&
             ![(NSString *)reason isEqualToString:@"endless_context"])) return NO;
    }
    return YES;
}
