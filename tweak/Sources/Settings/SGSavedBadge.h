#import <UIKit/UIKit.h>

static NSNotificationName const SGSavedBadgeRequested = @"spotifyglass.appearance.requestSavedBadge";

static inline UIImageView *SGSavedBadge(void) {
    UIImageView *badge = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    [NSNotificationCenter.defaultCenter postNotificationName:SGSavedBadgeRequested object:badge];
    return badge;
}
