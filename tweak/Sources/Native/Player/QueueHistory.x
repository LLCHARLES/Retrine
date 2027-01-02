// Logos hooks wiring Native Queue History into Spotify's _TtC14Queue_ViewImpl19QueueViewController.
// Strictly inactive unless SGNativeUI() is YES.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Native/Player/SGNativeQueueHistoryPrivate.h"
#import "Shared/WireGuard/SGWGABI.h"

#pragma mark - Dynamic scroll & reorder delegate installation

typedef void (*SGWillEndDraggingIMP)(id, SEL, UIScrollView *, CGPoint, CGPoint *);
typedef void (*SGDidEndScrollAnimIMP)(id, SEL, UIScrollView *);
typedef void (*SGReorderRowIMP)(id, SEL, UITableView *, NSIndexPath *);

static SGWillEndDraggingIMP sOrigWillEndDragging = NULL;
static SGDidEndScrollAnimIMP sOrigDidEndScrollAnim = NULL;
static SGReorderRowIMP sOrigWillBeginReorder = NULL;
static SGReorderRowIMP sOrigDidEndReorder = NULL;
static SGReorderRowIMP sOrigDidCancelReorder = NULL;

static BOOL sg_mismatch(Class cls, SEL sel) {
    SGLog(@"native queue history: disabled, missing or incompatible -[%s %s]", class_getName(cls), sel_getName(sel));
    return NO;
}

static BOOL sg_required(Class cls, SEL sel, const char *result, NSArray<NSString *> *args) {
    return SGWGMethodMatches(class_getInstanceMethod(cls, sel), result, args) || sg_mismatch(cls, sel);
}

static BOOL sg_delegate(Class cls, SEL sel, Protocol *proto, NSArray<NSString *> *args, const char **types) {
    Method method = class_getInstanceMethod(cls, sel);
    BOOL drag = sel == @selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:);
    if (method) {
        *types = method_getTypeEncoding(method);
        if (SGWGMethodMatches(method, "v", args)) return YES;
        // Objective-C's inout qualifier is not emitted by Swift.
        if (drag && SGWGMethodMatches(method, "v", @[@"@", @(@encode(CGPoint)), @"N^{CGPoint=dd}"])) return YES;
        return sg_mismatch(cls, sel);
    }
    *types = protocol_getMethodDescription(proto, sel, NO, YES).types;
    if (!*types && !drag && proto == @protocol(UITableViewDelegate)) *types = "v@:@@";
    if (!*types) return sg_mismatch(cls, sel);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:*types];
    if (signature.numberOfArguments != args.count + 2 || strcmp(signature.methodReturnType, "v")) return sg_mismatch(cls, sel);
    for (NSUInteger i = 0; i < signature.numberOfArguments; ++i) {
        const char *type = [signature getArgumentTypeAtIndex:i];
        if (drag && i == 4 && *type == 'N') ++type;
        if (strcmp(type, i == 0 ? "@" : i == 1 ? ":" : args[i - 2].UTF8String)) return sg_mismatch(cls, sel);
    }
    return YES;
}

static IMP sg_installDelegateHook(Class cls, SEL sel, IMP replacement, const char *types) {
    Method existing = class_getInstanceMethod(cls, sel);
    IMP original = existing ? method_getImplementation(existing) : NULL;
    class_replaceMethod(cls, sel, replacement, types);
    return original;
}

static void sg_queueWillEndDragging(id self,
                                    SEL _cmd,
                                    UIScrollView *scrollView,
                                    CGPoint velocity,
                                    CGPoint *targetContentOffset) {
    if (sOrigWillEndDragging) {
        sOrigWillEndDragging(self, _cmd, scrollView, velocity, targetContentOffset);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session scrollViewWillEndDragging:scrollView withVelocity:velocity targetContentOffset:targetContentOffset];
    }
}

static void sg_queueDidEndScrollingAnimation(id self, SEL _cmd, UIScrollView *scrollView) {
    if (sOrigDidEndScrollAnim) {
        sOrigDidEndScrollAnim(self, _cmd, scrollView);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session scrollViewDidEndScrollingAnimation:scrollView];
    }
}

static void sg_queueWillBeginReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableWillBeginReorderingRowAtIndexPath:indexPath];
    }
    if (sOrigWillBeginReorder) {
        sOrigWillBeginReorder(self, _cmd, tableView, indexPath);
    }
}

static void sg_queueDidEndReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (sOrigDidEndReorder) {
        sOrigDidEndReorder(self, _cmd, tableView, indexPath);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableDidEndReorderingRowAtIndexPath:indexPath];
    }
}

static void sg_queueDidCancelReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (sOrigDidCancelReorder) {
        sOrigDidCancelReorder(self, _cmd, tableView, indexPath);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableDidCancelReorderingRowAtIndexPath:indexPath];
    }
}

#pragma mark - QueueViewController hooks

%group SGNativeQueueHistoryHooks

%hook SGNQQueueViewController

- (void)viewDidLoad {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidLoad];
}

- (void)viewWillAppear:(BOOL)animated {
    [SGNativeQueueHistorySessionForController(self, YES) controllerWillAppear:animated];
    %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidAppear:animated];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidLayoutSubviews];
}

- (void)viewWillDisappear:(BOOL)animated {
    [SGNativeQueueHistorySessionForController(self, NO) controllerWillDisappear:animated];
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    [SGNativeQueueHistorySessionForController(self, NO) controllerDidDisappear:animated];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [SGNativeQueueHistorySessionForController(self, NO) scrollViewWillBeginDragging:scrollView];
    %orig;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;
    [SGNativeQueueHistorySessionForController(self, NO) scrollViewDidScroll:scrollView];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    [session prepareUpcomingSelectionInTable:tableView atIndexPath:indexPath];
    %orig;
}

%end

%end

#pragma mark - Scoped UITableView & UIStackView hooks

%group SGNativeQueueHistoryViewHooks
%hook UITableView

- (void)setContentOffset:(CGPoint)contentOffset {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:NO];
    }
    %orig(contentOffset);
}

- (void)setContentOffset:(CGPoint)contentOffset animated:(BOOL)animated {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:animated];
    }
    %orig(contentOffset, animated);
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    [SGNativeQueueHistorySessionForTable(self) tableDidChangeHidden:hidden];
}

- (void)layoutSubviews {
    %orig;
    [SGNativeQueueHistorySessionForTable(self) tableDidLayoutSubviews];
}

%end
%hook UIStackView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForStack(self);
    if (session) {
        return [session hitTestStackView:self point:point withEvent:event defaultHit:hit];
    }
    return hit;
}

%end
%end

static BOOL sg_validateViews(Class table, Class stack) {
    return sg_required(table, @selector(setContentOffset:), "v", @[@(@encode(CGPoint))]) &&
           sg_required(table, @selector(setContentOffset:animated:), "v", @[@(@encode(CGPoint)), @(@encode(BOOL))]) &&
           sg_required(table, @selector(setHidden:), "v", @[@(@encode(BOOL))]) &&
           sg_required(table, @selector(layoutSubviews), "v", @[]) &&
           sg_required(stack, @selector(hitTest:withEvent:), "@", @[@(@encode(CGPoint)), @"@"]);
}

BOOL SGNativeQueueHistoryInstallViewHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    if (!sg_validateViews(UITableView.class, UIStackView.class)) return NO;
    %init(SGNativeQueueHistoryViewHooks);
    installed = YES;
    return YES;
}

BOOL SGNativeQueueHistoryInstall(Class queueClass) {
    if (!queueClass || ![queueClass isSubclassOfClass:UIViewController.class]) {
        SGLog(@"native queue history: missing or incompatible QueueViewController");
        return NO;
    }
    SEL drag = @selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:);
    SEL animation = @selector(scrollViewDidEndScrollingAnimation:);
    SEL begin = NSSelectorFromString(@"tableView:willBeginReorderingRowAtIndexPath:");
    SEL end = NSSelectorFromString(@"tableView:didEndReorderingRowAtIndexPath:");
    SEL cancel = NSSelectorFromString(@"tableView:didCancelReorderingRowAtIndexPath:");
    const char *dragTypes, *animationTypes, *beginTypes, *endTypes, *cancelTypes;
    NSArray *animated = @[@(@encode(BOOL))], *row = @[@"@", @"@"];
    if (!sg_required(queueClass, @selector(viewDidLoad), "v", @[]) ||
        !sg_required(queueClass, @selector(viewWillAppear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidAppear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidLayoutSubviews), "v", @[]) ||
        !sg_required(queueClass, @selector(viewWillDisappear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidDisappear:), "v", animated) ||
        !sg_required(queueClass, @selector(scrollViewWillBeginDragging:), "v", @[@"@"]) ||
        !sg_required(queueClass, @selector(scrollViewDidScroll:), "v", @[@"@"]) ||
        !sg_required(queueClass, @selector(tableView:didSelectRowAtIndexPath:), "v", row) ||
        !sg_delegate(queueClass, drag, @protocol(UIScrollViewDelegate), @[@"@", @(@encode(CGPoint)), @(@encode(CGPoint *))], &dragTypes) ||
        !sg_delegate(queueClass, animation, @protocol(UIScrollViewDelegate), @[@"@"], &animationTypes) ||
        !sg_delegate(queueClass, begin, @protocol(UITableViewDelegate), row, &beginTypes) ||
        !sg_delegate(queueClass, end, @protocol(UITableViewDelegate), row, &endTypes) ||
        !sg_delegate(queueClass, cancel, @protocol(UITableViewDelegate), row, &cancelTypes) ||
        !sg_validateViews(UITableView.class, UIStackView.class)) return NO;
    sOrigWillEndDragging = (SGWillEndDraggingIMP)sg_installDelegateHook(queueClass, drag, (IMP)sg_queueWillEndDragging, dragTypes);
    sOrigDidEndScrollAnim = (SGDidEndScrollAnimIMP)sg_installDelegateHook(queueClass, animation, (IMP)sg_queueDidEndScrollingAnimation, animationTypes);
    sOrigWillBeginReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, begin, (IMP)sg_queueWillBeginReordering, beginTypes);
    sOrigDidEndReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, end, (IMP)sg_queueDidEndReordering, endTypes);
    sOrigDidCancelReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, cancel, (IMP)sg_queueDidCancelReordering, cancelTypes);
    %init(SGNativeQueueHistoryHooks, SGNQQueueViewController = queueClass);
    SGNativeQueueHistoryStart();
    SGLog(@"native queue history: hooks installed on %@", NSStringFromClass(queueClass));
    return YES;
}

%ctor {
    if (!SGNativeUI()) return;
    SGNativeQueueHistoryInstall(objc_getClass("_TtC14Queue_ViewImpl19QueueViewController"));
}
