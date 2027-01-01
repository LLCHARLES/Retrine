#import "Pages.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import <objc/runtime.h>

@interface SGRPageBarPlates : NSObject
@property (nonatomic, strong) NSMutableArray<UIView *> *plates;
@property (nonatomic, strong) NSMapTable<UIView *, CALayer *> *masked;
@property (nonatomic, strong) NSMapTable<UIView *, NSNumber *> *shifted;
@property (nonatomic, weak) UIView *back, *backPlate;
@property (nonatomic) UIUserInterfaceStyle priorStyle;
@end
@implementation SGRPageBarPlates
@end

static char kBar, kGlass;
static const CGFloat kTitlePad = 12;

static void conceal(SGRPageBarPlates *state, UIView *background) {
    if (!background || [state.masked objectForKey:background]) return;
    if (background.layer.mask) return;
    CALayer *mask = [CALayer layer];
    [state.masked setObject:mask forKey:background];
    background.layer.mask = mask;
}

static BOOL shown(UIView *view) {
    return !view.hidden && view.alpha > 0 && !CGRectIsEmpty(view.bounds);
}

static CGRect frameOf(UIView *view, UIView *content) {
    return [view convertRect:view.bounds toView:content];
}

// UIKit's own Back stands alone in the bar; a page's replacement for it is the one item of the leading stack.
static UIView *backIn(UIView *content) {
    BOOL rtl = SGRRightToLeft(content);
    CGFloat middle = CGRectGetMidX(content.bounds);
    UIView *item = nil;
    for (UIView *sub in content.subviews) {
        if (!shown(sub) || (CGRectGetMidX(frameOf(sub, content)) > middle) != rtl) continue;
        if ([sub isKindOfClass:NSClassFromString(@"_UIButtonBarButton")]) return sub;
        if (![sub isKindOfClass:NSClassFromString(@"_UIButtonBarStackView")]) continue;
        NSUInteger buttons = 0;
        UIView *only = nil;
        for (UIView *button in sub.subviews) if (shown(button)) { buttons++; only = button; }
        item = buttons == 1 ? only : nil;
    }
    return item;
}

static UIView *movedFor(UIView *back) {
    return [back.superview isKindOfClass:NSClassFromString(@"_UIButtonBarStackView")] ? back.superview : back;
}

// Puts back what placeBack moved, but for `kept`. In the bar or out of it: a navigation item keeps its button and brings
// it back later.
static void unshift(SGRPageBarPlates *state, UIView *kept) {
    for (UIView *view in state.shifted.keyEnumerator.allObjects) {
        if (view == kept) continue;
        CGAffineTransform ours = CGAffineTransformMakeTranslation([state.shifted objectForKey:view].doubleValue, 0);
        if (CGAffineTransformEqualToTransform(view.transform, ours)) view.transform = CGAffineTransformIdentity;
        [state.shifted removeObjectForKey:view];
    }
}

// Moves Back so that its circle stands where a Spotify header's does, and answers the circle. UIKit draws the chevron at
// the leading end of its button, so a lone chevron is centered by its image. By a transform, the one placement UIKit's
// layout leaves alone; where UIKit is moving the button by a transform of its own, it keeps it.
static CGRect placeBack(SGRPageBarPlates *state, UIView *content, UIView *back) {
    BOOL rtl = SGRRightToLeft(content);
    CGRect control = frameOf(back, content);
    CGFloat middle = CGRectGetMidX(control), width = MAX(SGRGlassCircleSize, control.size.width);
    if (control.size.width <= SGRGlassCircleSize) {
        UIView *glyph = SGFirstView(back, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && shown(v);
        });
        if (glyph) middle = CGRectGetMidX(frameOf(glyph, content));
    }
    UIEdgeInsets safe = content.safeAreaInsets;
    CGFloat target = rtl ? CGRectGetMaxX(content.bounds) - safe.right - SGRBackCircleInset - width / 2
                         : CGRectGetMinX(content.bounds) + safe.left + SGRBackCircleInset + width / 2;
    UIView *moved = movedFor(back);
    CGFloat before = [state.shifted objectForKey:moved].doubleValue;
    if (CGAffineTransformEqualToTransform(moved.transform, CGAffineTransformMakeTranslation(before, 0)) || CGAffineTransformIsIdentity(moved.transform)) {
        CGFloat shift = moved.transform.tx + target - middle;
        if (fabs(moved.transform.tx - shift) > 0.01) {
            moved.transform = CGAffineTransformMakeTranslation(shift, 0);
            [state.shifted setObject:@(shift) forKey:moved];
        }
        middle = target;
    }
    return CGRectMake(middle - width / 2, CGRectGetMidY(control) - SGRGlassCircleSize / 2, width, SGRGlassCircleSize);
}

// The circle reaches past UIKit's narrower button, and over the start of a long title's control.
static void answerBack(SGRPageBarPlates *state, UIView *content) {
    __weak SGRPageBarPlates *weakState = state;
    __weak UIView *weakContent = content;
    SGRFilterHitTest(content, ^UIView *(UIView *hit, CGPoint point) {
        UIView *back = weakState.back, *plate = weakState.backPlate, *bar = weakContent;
        UIView *part = hit;
        while (part && part != bar && part.superview != bar) part = part.superview;
        BOOL taken = part && part != bar && ![part isKindOfClass:NSClassFromString(@"_UINavigationBarTitleControl")];
        if (taken || ![back isDescendantOfView:bar] || plate.superview != bar || !CGRectContainsPoint(plate.frame, point)) return hit;
        return [back hitTest:CGPointMake(CGRectGetMidX(back.bounds), CGRectGetMidY(back.bounds)) withEvent:nil] ?: hit;
    });
}

// The title's capsule: around the title as UIKit placed it, narrowed on both sides alike to clear the bar's buttons, with
// the title cut to it. Null for a title over the buttons, as one that UIKit is sliding in or out can be.
static CGRect placeTitle(UIView *content, UIView *title, CGFloat start, CGFloat end) {
    CGRect control = frameOf(title, content);
    CGFloat middle = CGRectGetMidX(control);
    CGFloat width = MIN(control.size.width + 2 * kTitlePad, content.bounds.size.width);
    CGFloat room = 2 * MIN(middle - start, end - middle);
    if (room < width) {
        if (room < SGRGlassCircleSize) return CGRectNull;
        width = room;
        UILabel *text = (UILabel *)SGFirstView(title, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
        CGRect line = text.frame, fitted = [text.superview convertRect:CGRectMake(middle - width / 2 + kTitlePad, 0, width - 2 * kTitlePad, 1) fromView:content];
        if (line.size.width > fitted.size.width) {
            line.origin.x = fitted.origin.x;
            line.size.width = fitted.size.width;
            text.lineBreakMode = NSLineBreakByTruncatingTail;
            text.frame = line;
        }
    }
    return CGRectMake(middle - width / 2, CGRectGetMidY(control) - SGRGlassCircleSize / 2, width, SGRGlassCircleSize);
}

static UIView *place(SGRPageBarPlates *state, NSUInteger index, UIView *content, CGRect plate) {
    if (index == state.plates.count) {
        UIView *holder = [UIView new];
        holder.userInteractionEnabled = NO;
        holder.accessibilityElementsHidden = YES;
        holder.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        [state.plates addObject:holder];
    }
    UIView *holder = state.plates[index];
    if (holder.superview != content || content.subviews[index] != holder)
        [content insertSubview:holder atIndex:index];
    CGRect frame = CGRectMake(round(plate.origin.x), round(plate.origin.y), plate.size.width, plate.size.height);
    if (!CGRectEqualToRect(holder.frame, frame)) holder.frame = frame;
    SGRGlassCapsuleInside(holder, &kGlass, plate.size, NO);
    return holder;
}

void SGRLayoutPageBar(UINavigationBar *bar) {
    UINavigationController *nav = nil;
    for (UIResponder *r = bar.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:UINavigationController.class]) { nav = (id)r; break; }
    }
    SGRPageBarPlates *state = objc_getAssociatedObject(bar, &kBar);
    if (!bar.window || nav.navigationBar != bar || !SGRPageWantsBar(nav.topViewController)) {
        for (UIView *plate in state.plates) [plate removeFromSuperview];
        unshift(state, nil);
        for (UIView *v in state.masked)
            if (v.layer.mask == [state.masked objectForKey:v]) v.layer.mask = nil;
        if (state) {
            if (bar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark) bar.overrideUserInterfaceStyle = state.priorStyle;
            objc_setAssociatedObject(bar, &kBar, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!state) {
        state = [SGRPageBarPlates new];
        state.priorStyle = bar.overrideUserInterfaceStyle;
        state.plates = [NSMutableArray array];
        state.masked = [NSMapTable weakToStrongObjectsMapTable];
        state.shifted = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(bar, &kBar, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (bar.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIView *content = nil, *background = nil;
    for (UIView *sub in bar.subviews) {
        if ([sub isKindOfClass:NSClassFromString(@"_UINavigationBarContentView")]) content = sub;
        else if ([sub isKindOfClass:NSClassFromString(@"_UIBarBackground")]) background = sub;
    }
    // The buttons' plates and then the titles', which clear them. Through a transition two titles share the bar.
    UIView *back = backIn(content);
    unshift(state, movedFor(back));
    NSMutableArray<NSValue *> *plates = [NSMutableArray array];
    NSMutableArray<UIView *> *titles = [NSMutableArray array];
    NSUInteger backAt = NSNotFound;
    CGFloat middle = CGRectGetMidX(content.bounds), start = CGRectGetMinX(content.bounds), end = CGRectGetMaxX(content.bounds);
    for (UIView *sub in content.subviews) {
        if (!shown(sub)) continue;
        NSArray<UIView *> *buttons = @[];
        if ([sub isKindOfClass:NSClassFromString(@"_UINavigationBarTitleControl")] && bar.topItem.title.length) {
            [titles addObject:sub];
        } else if ([sub isKindOfClass:NSClassFromString(@"_UIButtonBarButton")]) buttons = @[sub];
        else if ([sub isKindOfClass:NSClassFromString(@"_UIButtonBarStackView")]) buttons = sub.subviews;
        for (UIView *button in buttons) {
            if (!shown(button)) continue;
            CGRect plate;
            if (button == back) {
                plate = placeBack(state, content, back);
                backAt = plates.count;
            } else {
                CGRect control = frameOf(button, content);
                CGFloat width = MAX(SGRGlassCircleSize, control.size.width);
                plate = CGRectMake(CGRectGetMidX(control) - width / 2, CGRectGetMidY(control) - SGRGlassCircleSize / 2, width, SGRGlassCircleSize);
            }
            if (CGRectGetMidX(plate) < middle) start = MAX(start, CGRectGetMaxX(plate) + SGRGrid);
            else end = MIN(end, CGRectGetMinX(plate) - SGRGrid);
            [plates addObject:[NSValue valueWithCGRect:plate]];
        }
    }
    for (UIView *title in titles) {
        CGRect plate = placeTitle(content, title, start, end);
        if (!CGRectIsNull(plate)) [plates addObject:[NSValue valueWithCGRect:plate]];
    }
    NSUInteger used = 0;
    state.back = back;
    state.backPlate = nil;
    for (NSValue *plate in plates) {
        UIView *holder = place(state, used, content, plate.CGRectValue);
        if (used++ == backAt) state.backPlate = holder;
    }
    if (back) answerBack(state, content);
    while (state.plates.count > used) {
        [state.plates.lastObject removeFromSuperview];
        [state.plates removeLastObject];
    }
    if (!used) {
        for (UIView *v in state.masked)
            if (v.layer.mask == [state.masked objectForKey:v]) v.layer.mask = nil;
        [state.masked removeAllObjects];
        return;
    }
    conceal(state, background);
    for (UIView *sub in nav.viewIfLoaded.subviews) {
        CGRect navigationBand = [bar convertRect:bar.bounds toView:nav.viewIfLoaded];
        if (![sub isMemberOfClass:UIView.class] || CGRectGetMaxY(sub.frame) > CGRectGetMaxY(navigationBand) + 1 ||
            !CGRectIntersectsRect(sub.frame, navigationBand)) continue;
        for (UIView *child in sub.subviews)
            if ([child isKindOfClass:UIVisualEffectView.class]) conceal(state, sub);
    }
}
