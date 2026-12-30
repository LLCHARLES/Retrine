#import <Foundation/Foundation.h>

@protocol SGRCollectionState <NSObject>
+ (id)saved;
- (NSInteger)rawValue;
@end

static inline NSInteger SGCollectionSavedMask(void) {
    Class stateClass = NSClassFromString(@"SPTCollectionPlatformState");
    if (![stateClass respondsToSelector:@selector(saved)]) return 0;
    id<SGRCollectionState> saved = [(Class<SGRCollectionState>)stateClass saved];
    return [saved respondsToSelector:@selector(rawValue)] ? saved.rawValue : 0;
}
