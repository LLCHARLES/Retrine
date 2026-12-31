// Real service installer with Objective-C runtime doubles at Spotify's boundary.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "AdBlock.h"
#include <stdlib.h>

BOOL SGEnabled(NSString *key) {
    const char *value = getenv([key isEqualToString:SGKeyFakePremium] ? "FAKE_PREMIUM" :
                               [key isEqualToString:SGKeyHideAds] ? "HIDE_ADS" : "HIDE_UPSELLS");
    return !value || atoi(value);
}
void SGAdBlockCountOne(NSString *label) {}
@implementation UIView
- (void)removeFromSuperview { self.superview = nil; }
- (void)didMoveToSuperview {}
@end
static int deliveries;
static void deliver(id self, SEL selector) { deliveries++; }
static void registerProvider(id self, SEL selector, id registry) { deliveries++; }
static int wrongReturn(id self, SEL selector) { deliveries++; return 7; }
static const char *baseService(void) {
    return getenv("SPOTIFY_920")
        ? "_TtC23AdsPlatform_AdsBaseImpl18AdsBaseServiceImpl"
        : "_TtC28AdsPlatform_AdsBaseSwiftImpl23AdsBaseSwiftServiceImpl";
}
static BOOL absentBase(const char *name) {
    return (strcmp(name, "_TtC23AdsPlatform_AdsBaseImpl18AdsBaseServiceImpl") == 0 ||
            strcmp(name, "_TtC28AdsPlatform_AdsBaseSwiftImpl23AdsBaseSwiftServiceImpl") == 0) &&
        strcmp(name, baseService()) != 0;
}

#include "AdServices.m"

@interface ServiceParent : NSObject
- (void)load;
@end
@implementation ServiceParent
- (void)load { deliveries++; }
@end

static const char *providerName = "_TtC40PremiumUpsell_PremiumDestinationPageImpl28PDPFeatureFlagSignalProvider";
static const char *signalSelectorName = "featureFlagSignal:hasAssumedState:";

// Spotify's provider writes one of the three flags from the matching signal, only when state is 2.
static void originalSignal(id self, SEL selector, id signal, NSInteger state) {
    Class cls = object_getClass(self);
    uint8_t *bytes = (__bridge void *)self;
    void *value = (__bridge void *)signal;
    static const struct { const char *signalName, *flagName; } pairs[] = {
        {"accountTrialEnabledSignal", "isAccountTrial"},
        {"$__lazy_storage_$_isEmployeeSignal", "isEmployee"},
        {"$__lazy_storage_$_isPremiumSignal", "isPremium"},
    };
    for (size_t i = 0; i < sizeof(pairs) / sizeof(pairs[0]); i++) {
        Ivar signalIvar = class_getInstanceVariable(cls, pairs[i].signalName);
        Ivar flagIvar = class_getInstanceVariable(cls, pairs[i].flagName);
        if (!signalIvar || !flagIvar) continue;
        if (*(void **)(bytes + ivar_getOffset(signalIvar)) == value) {
            bytes[ivar_getOffset(flagIvar)] = state == 2 ? 1 : 0;
            return;
        }
    }
}

static void addProviderIvars(Class cls, unsigned count) {
    static const char *const names[] = {
        "featureFlagFactory", "accountTrialEnabledSignal", "$__lazy_storage_$_isPremiumSignal",
        "$__lazy_storage_$_isEmployeeSignal", "isEmployee", "isPremium", "isAccountTrial"
    };
    for (unsigned i = 0; i < count; i++)
        class_addIvar(cls, names[i], i < 4 ? sizeof(id) : sizeof(uint8_t), i < 4 ? 3 : 0, "");
}

static const char *providerMode(void) {
    const char *mode = getenv("DEST");
    return mode ? mode : "";
}

static void installProviderFixture(void) {
    const char *mode = providerMode();
    if (strcmp(mode, "missing") == 0) return;
    Class cls = objc_allocateClassPair(strcmp(mode, "abi") == 0 ? ServiceParent.class : NSObject.class, providerName, 0);
    if (strcmp(mode, "layout") == 0) addProviderIvars(cls, 6);
    else addProviderIvars(cls, 7);
    const char *encoding = strcmp(mode, "abi") == 0 ? "v32@0:8@16@24" : "v32@0:8@16q24";
    class_addMethod(cls, sel_registerName(signalSelectorName), (IMP)originalSignal, encoding);
    objc_registerClassPair(cls);
}

static BOOL pageRegistered(id provider) {
    Class cls = object_getClass(provider);
    uint8_t *bytes = (__bridge void *)provider;
    Ivar employee = class_getInstanceVariable(cls, "isEmployee");
    Ivar premium = class_getInstanceVariable(cls, "isPremium");
    Ivar trial = class_getInstanceVariable(cls, "isAccountTrial");
    if (!employee || !premium || !trial) return NO;
    return !bytes[ivar_getOffset(premium)] || bytes[ivar_getOffset(employee)] || bytes[ivar_getOffset(trial)];
}

static void setSignal(Class cls, id provider, const char *ivarName, id signal) {
    Ivar ivar = class_getInstanceVariable(cls, ivarName);
    *(void **)((uint8_t *)(__bridge void *)provider + ivar_getOffset(ivar)) = (__bridge void *)signal;
}

static void sendSignal(id provider, id signal, NSInteger state) {
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(provider, sel_registerName(signalSelectorName), signal, state);
}

static int checkPremiumDestination(void) {
    const char *mode = providerMode();
    Class cls = objc_getClass(providerName);
    if (!cls) return strcmp(mode, "missing") == 0 ? 0 : -1;
    SEL selector = sel_registerName(signalSelectorName);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return -1;
    BOOL hooked = (IMP)method_getImplementation(method) != (IMP)originalSignal;
    BOOL expectedHook = SGEnabled(SGKeyFakePremium) && mode[0] == '\0';
    if (hooked != expectedHook) {
        NSLog(@"FAIL Premium destination hook installed=%d expected=%d mode=%s", hooked, expectedHook, mode);
        return -1;
    }
    id provider = [cls new];
    setSignal(cls, provider, "accountTrialEnabledSignal", @"trial");
    setSignal(cls, provider, "$__lazy_storage_$_isEmployeeSignal", @"employee");
    setSignal(cls, provider, "$__lazy_storage_$_isPremiumSignal", @"premium");
    // A free account has every flag off; becoming premium clears the page unless the hook keeps it.
    sendSignal(provider, @"premium", 2);
    BOOL registered = pageRegistered(provider);
    BOOL expectedRegistered = hooked ? YES : NO;
    if (registered != expectedRegistered) {
        NSLog(@"FAIL Premium destination registered=%d expected=%d spoof=%d mode=%s",
              registered, expectedRegistered, SGEnabled(SGKeyFakePremium), mode);
        return -1;
    }
    if (hooked) {
        // A later employee update that clears the flag must not drop the page either.
        sendSignal(provider, @"employee", 1);
        if (!pageRegistered(provider)) {
            NSLog(@"FAIL Premium destination lost after employee update");
            return -1;
        }
    }
    return 0;
}

// Fixtures include an absent class, an absent selector, wrong ABI and inherited load.
__attribute__((constructor(101))) static void installSpotifyDoubles(void) {
    installProviderFixture();
    Class base = objc_allocateClassPair(NSObject.class, baseService(), 0);
    class_addMethod(base, @selector(load), (IMP)deliver, "v16@0:8");
    objc_registerClassPair(base);
    for (size_t i = 0; i < sizeof(serviceTargets) / sizeof(serviceTargets[0]); i++) {
        if (i == 0) continue;
        const SGServiceTarget *target = &serviceTargets[i];
        if (absentBase(target->className)) continue;
        if (strcmp(target->className, baseService()) == 0) continue;
        Class cls = objc_allocateClassPair(i == 4 ? ServiceParent.class : NSObject.class, target->className, 0);
        if (i != 1 && i != 4) {
            BOOL scroll = strcmp(target->selector, "registerScrollProviderIn:") == 0;
            IMP imp = i == 2 ? (IMP)wrongReturn : (scroll ? (IMP)registerProvider : (IMP)deliver);
            class_addMethod(cls, sel_registerName(target->selector), imp, i == 2 ? "i@:" : (scroll ? "v@:@" : "v@:"));
        }
        objc_registerClassPair(cls);
    }
}

int main(void) {
    @autoreleasepool {
        int failures = 0;
        if (checkPremiumDestination() != 0) failures++;
        Class base = objc_getClass(baseService());
        if (!base) {
            NSLog(@"FAIL missing base ad service fixture");
            return EXIT_FAILURE;
        }
        int baseBefore = deliveries;
        ((void (*)(id, SEL))objc_msgSend)([base new], @selector(load));
        if (deliveries - baseBefore != (SGEnabled(SGKeyHideAds) ? 0 : 1)) {
            NSLog(@"FAIL base ad service did not obey Hide ads");
            failures++;
        }
        // This fixture is a public switch contract, not generated from serviceTargets.
        NSData *gateData = [NSData dataWithContentsOfFile:@"service-gates.json"];
        NSDictionary *expectedGates = gateData ? [NSJSONSerialization JSONObjectWithData:gateData options:0 error:nil] : nil;
        if (![expectedGates isKindOfClass:NSDictionary.class]) {
            NSLog(@"FAIL missing independent service gate expectations");
            return EXIT_FAILURE;
        }
        for (size_t i = 0; i < sizeof(serviceTargets) / sizeof(serviceTargets[0]); i++) {
            const SGServiceTarget *target = &serviceTargets[i];
            if (absentBase(target->className)) continue;
            Class cls = objc_getClass(target->className);
            SEL selector = sel_registerName(target->selector);
            if (i == 0 || i == 1) {
                if (cls && class_getInstanceMethod(cls, selector)) failures++;
                continue;
            }
            id service = [cls new];
            int before = deliveries;
            if (i == 2) {
                if (((int (*)(id, SEL))objc_msgSend)(service, selector) != 7) failures++;
            } else if (selector == @selector(registerScrollProviderIn:)) {
                ((void (*)(id, SEL, id))objc_msgSend)(service, selector, [NSObject new]);
            } else {
                ((void (*)(id, SEL))objc_msgSend)(service, selector);
            }
            NSString *gate = expectedGates[@(target->className)];
            if (![gate isEqualToString:@"ads"] && ![gate isEqualToString:@"upsells"]) {
                NSLog(@"FAIL missing gate expectation for %s", target->className);
                failures++;
                continue;
            }
            BOOL blocked = i != 2 && SGEnabled([gate isEqualToString:@"upsells"] ? SGKeyHideUpsells : SGKeyHideAds);
            if (deliveries - before != (blocked ? 0 : 1)) {
                NSLog(@"FAIL service %s did not obey its gate", target->className);
                failures++;
            }
        }
        int before = deliveries;
        [[ServiceParent new] load];
        if (deliveries != before + 1) failures++;
        printf("services: Hide ads=%d Hide upsells=%d failures=%d\n",
               SGEnabled(SGKeyHideAds), SGEnabled(SGKeyHideUpsells), failures);
        return failures ? EXIT_FAILURE : EXIT_SUCCESS;
    }
}
