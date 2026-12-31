#import <Foundation/Foundation.h>
#import <dlfcn.h>

#ifdef SG_SIGNING_HARNESS
NSString *SGSigningAppIdentifier(void);
#else
static inline NSString *SGSigningAppIdentifier(void) {
    static NSString *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
        if (!security) return;
        CFTypeRef (*create)(CFAllocatorRef) = dlsym(security, "SecTaskCreateFromSelf");
        CFTypeRef (*copy)(CFTypeRef, CFStringRef, CFErrorRef *) = dlsym(security, "SecTaskCopyValueForEntitlement");
        if (!create || !copy) return;
        CFTypeRef task = create(NULL);
        if (!task) return;
        id value = CFBridgingRelease(copy(task, CFSTR("application-identifier"), NULL));
        CFRelease(task);
        if (![value isKindOfClass:NSString.class]) return;
        NSString *identifier = value;
        NSRange dot = [identifier rangeOfString:@"."];
        cached = dot.location == NSNotFound ? identifier : [identifier substringFromIndex:NSMaxRange(dot)];
    });
    return cached;
}
#endif

static inline BOOL SGSigningMismatch(NSString *appID, NSString *bundleID) {
    return appID.length && bundleID.length && ![appID hasSuffix:@"*"] && ![appID isEqualToString:bundleID];
}
