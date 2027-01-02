#import <UIKit/UIKit.h>

static NSNotificationName const SGSavedBadgeRequested = @"spotifyglass.appearance.requestSavedBadge";
static const CGFloat SGStatusBadgeSize = 16, SGStatusBadgePitch = 24;

static inline UIImageView *SGStatusBadge(NSString *symbol) {
    UIImageView *badge = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    badge.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:SGStatusBadgeSize weight:UIImageSymbolWeightMedium];
    return badge;
}

static inline UIImageView *SGSavedBadge(void) {
    UIImageView *badge = SGStatusBadge(@"checkmark.circle.fill");
    [NSNotificationCenter.defaultCenter postNotificationName:SGSavedBadgeRequested object:badge];
    return badge;
}
