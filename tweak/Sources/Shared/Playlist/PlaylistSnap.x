#import "Core/SGRuntime.h"
#import "Shared/WireGuard/SGWGABI.h"

@protocol SGPlaylistSnapHeader <NSObject>
@property(nonatomic, readonly) UIScrollView *parentScrollView;
@property(nonatomic, readonly) CGPoint snapOffset;
@end

@protocol SGPlaylistEntityHeader <NSObject>
@property(nonatomic, readonly) id<SGPlaylistSnapHeader> contentViewController;
@end

@interface SGStoredField : NSObject
+ (BOOL)supportsField:(NSString *)name on:(id)object ofClass:(Class)expected;
+ (NSInteger)playlistSnapOffsetOn:(UIViewController *)page;
@end

@interface SGPlaylistRest : NSObject
@property(nonatomic) CGFloat y, inset, boundary;
@end
@implementation SGPlaylistRest
@end

static Class headerClass, entityClass;

@interface SGPlaylistFields : NSObject
@property(nonatomic) Ivar entity, list;
@property(nonatomic) NSInteger offset;
@end
@implementation SGPlaylistFields
@end

static SGPlaylistFields *fieldsFor(UIViewController *page) {
    static char key;
    Class cls = object_getClass(page);
    SGPlaylistFields *fields = objc_getAssociatedObject(cls, &key);
    if (fields) return fields;
    // FTP stores its header as a protocol composition. The entity owns the same
    // header and has a concrete class we can validate before reading its ivar.
    fields = [SGPlaylistFields new];
    if ([SGStoredField supportsField:@"entityHeaderViewController" on:page ofClass:entityClass] &&
        [SGStoredField supportsField:@"listView" on:page ofClass:UIScrollView.class]) {
        fields.entity = class_getInstanceVariable(cls, "entityHeaderViewController");
        fields.list = class_getInstanceVariable(cls, "listView");
        fields.offset = [SGStoredField playlistSnapOffsetOn:page];
    }
    objc_setAssociatedObject(cls, &key, fields, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return fields;
}

static SGPlaylistRest *prepareSnap(UIViewController *page, id<SGPlaylistSnapHeader> *following) {
    SGPlaylistFields *fields = fieldsFor(page);
    if (!fields.offset) return nil;
    id<SGPlaylistEntityHeader> entity = object_getIvar(page, fields.entity);
    id<SGPlaylistSnapHeader> header = entity.contentViewController;
    if (![header isKindOfClass:headerClass]) return nil;
    CGPoint *cached = (CGPoint *)((char *)(__bridge void *)page + fields.offset);
    UIScrollView *list = header.parentScrollView;
    if (!list || list != object_getIvar(page, fields.list)) return nil;

    static char key;
    SGPlaylistRest *rest = objc_getAssociatedObject(list, &key);
    if (!rest) {
        rest = [SGPlaylistRest new];
        rest.boundary = rest.y = cached->y;
        rest.inset = list.adjustedContentInset.top;
        objc_setAssociatedObject(list, &key, rest, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGPoint snap = header.snapOffset;
    BOOL changed = !CGPointEqualToPoint(*cached, snap);
    BOOL crossed = rest.boundary < rest.y;
    if (!changed && !crossed) return nil;
    CGFloat y = list.contentOffset.y;
    BOOL idle = !list.tracking && !list.decelerating;
    if (crossed && (y <= rest.boundary + 0.5 || (idle && fabs(y - rest.y) <= 0.5))) {
        rest.boundary = rest.y;
        crossed = NO;
    }
    if (!changed) return nil;
    CGFloat inset = list.adjustedContentInset.top;
    // A moving list can pass through the new rest. Only an idle list may
    // already have followed the changed inset before FTP sees it.
    BOOL followed = idle &&
        (fabs((y + inset) - (rest.y + rest.inset)) <= 0.5 || fabs(y - snap.y) <= 0.5);
    if (rest.boundary < 0 && y > rest.boundary + 0.5 && !followed) {
        // Only a header that passed the user leaves the earlier rest in play.
        rest.boundary = crossed || y <= snap.y + 0.5 ? MIN(rest.boundary, snap.y) : snap.y;
        rest.y = snap.y;
        rest.inset = inset;
        *cached = snap;
        return nil;
    }
    *following = header;
    return rest;
}

%hook SGPlaylistPage
- (void)viewWillLayoutSubviews {
    id<SGPlaylistSnapHeader> header = nil;
    SGPlaylistRest *rest = prepareSnap((UIViewController *)self, &header);
    %orig;
    if (rest) {
        // FTP caches before forcing layout, but follows the resulting measurement.
        rest.boundary = rest.y = header.snapOffset.y;
        rest.inset = header.parentScrollView.adjustedContentInset.top;
    }
}
%end

%ctor {
    Class page = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController");
    headerClass = NSClassFromString(@"SPTFreeTierPlaylistEncoreHeaderViewController");
    entityClass = NSClassFromString(@"SPTEntityHeaderViewController");
    if (!page || !headerClass || !entityClass ||
        !SGWGMethodMatches(SGOwnMethod(page, @selector(viewWillLayoutSubviews)), "v", @[]) ||
        !SGWGMethodMatches(class_getInstanceMethod(entityClass, @selector(contentViewController)), "@", @[]) ||
        !SGWGMethodMatches(class_getInstanceMethod(headerClass, @selector(parentScrollView)), "@", @[]) ||
        !SGWGMethodMatches(class_getInstanceMethod(headerClass, @selector(snapOffset)), @encode(CGPoint), @[])) return;
    %init(SGPlaylistPage = page);
}
