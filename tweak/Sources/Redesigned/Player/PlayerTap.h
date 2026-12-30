#import "Shared/Navigation/TabItems.h"
#import <objc/message.h>

static inline BOOL fireTapRecognizers(UIView *view) {
    Ivar targetsIvar = class_getInstanceVariable(UIGestureRecognizer.class, "_targets");
    if (!targetsIvar || *ivar_getTypeEncoding(targetsIvar) != '@') return NO;
    for (UITapGestureRecognizer *recognizer in view.gestureRecognizers) {
        if (![recognizer isKindOfClass:UITapGestureRecognizer.class] || !recognizer.enabled ||
            recognizer.numberOfTapsRequired != 1 || recognizer.numberOfTouchesRequired != 1) continue;
        id pairs = object_getIvar(recognizer, targetsIvar);
        if (![pairs isKindOfClass:NSArray.class]) continue;
        for (id pair in pairs) {
            Class pairClass = object_getClass(pair);
            Ivar targetIvar = class_getInstanceVariable(pairClass, "_target");
            Ivar actionIvar = class_getInstanceVariable(pairClass, "_action");
            if (!targetIvar || !actionIvar || *ivar_getTypeEncoding(targetIvar) != '@' ||
                strcmp(ivar_getTypeEncoding(actionIvar), @encode(SEL)) || !SGIvarFitsWord(pair, actionIvar)) continue;
            id target = object_getIvar(pair, targetIvar);
            SEL action;
            memcpy(&action, (char *)(__bridge void *)pair + ivar_getOffset(actionIvar), sizeof(action));
            if (!target || !action) continue;
            // Swift root objects need not implement NSObject's signature queries.
            Method method = class_getInstanceMethod(object_getClass(target), action);
            if (!method) continue;
            char result[2] = {};
            method_getReturnType(method, result, sizeof(result));
            if (result[0] != 'v') continue;
            unsigned count = method_getNumberOfArguments(method);
            if (count == 2) {
                ((void (*)(id, SEL))objc_msgSend)(target, action);
            } else if (count == 3) {
                char argument[3] = {};
                method_getArgumentType(method, 2, argument, sizeof(argument));
                if (argument[0] != '@' || argument[1] == '?') continue;
                ((void (*)(id, SEL, id))objc_msgSend)(target, action, recognizer);
            } else continue;
            return YES;
        }
    }
    return NO;
}
