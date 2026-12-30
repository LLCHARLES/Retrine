#import "Core/SGUIMode.h"
#import "Native/Player/FrontCover.h"
#import <objc/runtime.h>

static char observerKey;
void SGNativeObserveCoverHolder(UIView *holder, id<SGNativeCoverObserver> observer) {
    objc_setAssociatedObject(holder, &observerKey, observer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook UIView
- (void)didAddSubview:(UIView *)view {
    SGNativeForgetCover(self);
    %orig;
    [objc_getAssociatedObject(self, &observerKey) coverChildrenChangedRemoving:nil];
}
- (void)willRemoveSubview:(UIView *)view {
    SGNativeForgetCover(self);
    [objc_getAssociatedObject(self, &observerKey) coverChildrenChangedRemoving:view];
    [objc_getAssociatedObject(view, &observerKey) coverChildrenChangedRemoving:view];
    %orig;
}
// Reordering siblings does not necessarily send attachment callbacks.
- (void)bringSubviewToFront:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
- (void)sendSubviewToBack:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
- (void)exchangeSubviewAtIndex:(NSInteger)first withSubviewAtIndex:(NSInteger)second {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view aboveSubview:(UIView *)sibling {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view belowSubview:(UIView *)sibling {
    %orig;
    SGNativeForgetCover(self);
}
- (void)addSubview:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
}
