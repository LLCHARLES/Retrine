#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "SGRKit.h"
#import "SGRLeadingStar.h"

static const CGFloat kStarSide = 10, kStarCenter = 8, kRankGap = 1;
static char kStarOwner, kHiddenControl, kStarVisibility;
static char kRowVisibility;

BOOL SGRLeadingStarFits(UIView *row, UIView *rank) {
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    // A chart's rank label extends outside its leading element, into the margin.
    return !SGFirstView(rank, ^BOOL(UIView *v) {
        if (CGRectIsEmpty(v.bounds)) return NO;
        for (UIView *part = v; part && part != row; part = part.superview)
            if (part.hidden || part.alpha <= .01) return NO;
        CGRect box = [v convertRect:v.bounds toView:row];
        CGFloat inset = rtl ? CGRectGetMaxX(row.bounds) - CGRectGetMaxX(box) : CGRectGetMinX(box) - CGRectGetMinX(row.bounds);
        return inset < kStarCenter + kStarSide / 2 + kRankGap;
    });
}

BOOL SGRSavedControl(UIView *view, BOOL includeAdded) {
    NSString *key = view.accessibilityIdentifier;
    return [key hasPrefix:@"Components.UI.AddToButton"] || (includeAdded && [key isEqual:@"Components.UI.AddedToButton"]) ||
           [key isEqual:@"Components.UI.CurationButton"] || [key isEqual:@"Components.UI.CurateUndoButton"];
}

@interface SGRHiddenControl : NSObject
@property(nonatomic) BOOL interactive, accessible;
@property(nonatomic, strong) CALayer *original, *blank;
@end
@implementation SGRHiddenControl @end

BOOL SGRLeadingStarSuppresses(UIView *control) {
    return objc_getAssociatedObject(control, &kHiddenControl) != nil;
}

static void suppress(UIView *control, BOOL saved) {
    SGRHiddenControl *state = objc_getAssociatedObject(control, &kHiddenControl);
    if (saved) {
        if (!state) {
            state = [SGRHiddenControl new];
            state.interactive = control.userInteractionEnabled;
            state.accessible = control.isAccessibilityElement;
            state.blank = [CALayer layer];
            objc_setAssociatedObject(control, &kHiddenControl, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // Mask both the native animation and its replacement without changing Spotify's hidden/alpha signals.
        if (control.layer.mask != state.blank) {
            state.original = control.layer.mask;
            control.layer.mask = state.blank;
        }
        if (control.userInteractionEnabled) control.userInteractionEnabled = NO;
        if (control.isAccessibilityElement) control.isAccessibilityElement = NO;
    } else if (state) {
        if (control.layer.mask == state.blank) control.layer.mask = state.original;
        control.userInteractionEnabled = state.interactive;
        control.isAccessibilityElement = state.accessible;
        objc_setAssociatedObject(control, &kHiddenControl, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

@interface SGRStarRow : NSObject
@property(nonatomic, weak) UIView *row, *cell;
@property(nonatomic, strong) NSHashTable<UIView *> *controls;
@property(nonatomic, strong) UIImageView *star;
@property(nonatomic) BOOL liked, conceal, saved;
- (void)watch:(UIView *)control;
- (void)update;
- (void)refresh;
- (void)detach;
@end

@implementation SGRStarRow
- (void)watch:(UIView *)control {
    if ([_controls containsObject:control]) return;
    [_controls addObject:control];
    if (_conceal) {
        [control addObserver:self forKeyPath:@"accessibilityIdentifier" options:0 context:&kStarVisibility];
        if ([control isKindOfClass:UIControl.class])
            [control addObserver:self forKeyPath:@"selected" options:0 context:&kStarVisibility];
    }
    __weak typeof(self) weak = self;
    SGRObserveVisibilityForKey(control, &kStarVisibility, ^{ [weak refresh]; });
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kStarVisibility) [self refresh];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}
- (void)unwatch:(UIView *)control {
    if (_conceal) {
        [control removeObserver:self forKeyPath:@"accessibilityIdentifier" context:&kStarVisibility];
        if ([control isKindOfClass:UIControl.class])
            [control removeObserver:self forKeyPath:@"selected" context:&kStarVisibility];
    }
    SGRObserveVisibilityForKey(control, &kStarVisibility, nil);
    suppress(control, NO);
}
- (void)detach {
    UIView *row = _row;
    _row = nil;
    if (row) {
        SGRObserveVisibilityForKey(row, &kRowVisibility, nil);
        objc_setAssociatedObject(row, &kStarOwner, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *control in _controls) [self unwatch:control];
    [_controls removeAllObjects];
    [_star removeFromSuperview];
}
- (void)dealloc { [self detach]; }
- (void)refresh {
    if (!_cell || ![_row isDescendantOfView:_cell]) {
        [self detach];
        return;
    }
    BOOL saved = _saved;
    [self update];
    if (saved != _saved) [_cell setNeedsLayout];
}
- (void)update {
    UIView *row = _row;
    BOOL shown = _liked;
    for (UIView *control in _controls.allObjects) {
        BOOL unnamed = _conceal && [control isKindOfClass:UIControl.class] && !control.accessibilityIdentifier.length;
        if (![control isDescendantOfView:row] || (!unnamed && !SGRSavedControl(control, YES))) {
            [self unwatch:control];
            [_controls removeObject:control];
            continue;
        }
        BOOL saved = !unnamed;
        for (UIView *part = control; part != row; part = part.superview) {
            if (part.hidden || part.alpha <= .01) { saved = NO; break; }
        }
        if ([control.accessibilityIdentifier hasPrefix:@"Components.UI.AddToButton"])
            saved = saved && [control isKindOfClass:UIControl.class] && [(UIControl *)control isSelected];
        saved = saved && SGRCanMoveSavedControl(control);
        if (_conceal && SGRLeadingStarSuppresses(control) != saved) [_cell setNeedsLayout];
        suppress(control, saved);
        shown |= saved;
    }
    _saved = shown;
    if (!shown || _conceal) {
        [_star removeFromSuperview];
        return;
    }
    if (!_star) {
        _star = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"star.fill"]];
        _star.contentMode = UIViewContentModeScaleAspectFit;
        _star.userInteractionEnabled = NO;
        _star.isAccessibilityElement = NO;
        _star.accessibilityIdentifier = SGRPlainCheckIdentifier;
    }
    UIColor *accent = SGRAccent();
    if (![_star.tintColor isEqual:accent]) _star.tintColor = accent;
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat scale = row.traitCollection.displayScale ?: UIScreen.mainScreen.scale;
    CGFloat x = (rtl ? CGRectGetMaxX(row.bounds) - kStarCenter : CGRectGetMinX(row.bounds) + kStarCenter) - kStarSide / 2;
    CGFloat y = CGRectGetMidY(row.bounds) - kStarSide / 2;
    CGRect frame = CGRectMake(round(x * scale) / scale, round(y * scale) / scale, kStarSide, kStarSide);
    if (!CGRectEqualToRect(_star.frame, frame)) _star.frame = frame;
    if (_star.superview != row) [row addSubview:_star];
}
@end

void SGRForgetLeadingStar(UIView *cell, const void *key) {
    SGRStarRow *state = objc_getAssociatedObject(cell, key);
    if (!state) return;
    [state detach];
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL setSavedMark(UIView *cell, const void *key, UIView *row, BOOL liked, BOOL conceal) {
    SGRStarRow *state = objc_getAssociatedObject(cell, key);
    if (state && (!row || state.row != row || state.conceal != conceal)) {
        SGRForgetLeadingStar(cell, key);
        state = nil;
    }
    if (!row) return NO;
    if (!state) {
        state = [SGRStarRow new];
        state.controls = [NSHashTable weakObjectsHashTable];
        state.cell = cell;
        state.row = row;
        state.conceal = conceal;
        objc_setAssociatedObject(cell, key, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak SGRStarRow *weak = state;
        objc_setAssociatedObject(row, &kStarOwner, ^{ return weak; }, OBJC_ASSOCIATION_COPY_NONATOMIC);
        SGRObserveVisibilityForKey(row, &kRowVisibility, ^{ [weak refresh]; });
    }
    state.liked = liked;
    SGForEachView(row, ^(UIView *v) {
        if (SGRSavedControl(v, YES) || (conceal && [v isKindOfClass:UIControl.class] && !v.accessibilityIdentifier.length))
            [state watch:v];
    });
    [state update];
    return state.saved;
}

BOOL SGRSetLeadingStar(UIView *cell, const void *key, UIView *row, BOOL liked) {
    return setSavedMark(cell, key, row, liked, NO);
}

BOOL SGRConcealSavedMark(UIView *cell, const void *key, UIView *row) {
    return setSavedMark(cell, key, row, NO, YES);
}

BOOL SGRSavedControlChanged(UIView *control) {
    for (UIView *part = control.superview; part; part = part.superview) {
        SGRStarRow *(^owner)(void) = objc_getAssociatedObject(part, &kStarOwner);
        SGRStarRow *state = owner ? owner() : nil;
        if (!state) continue;
        if (!state.conceal && !control.accessibilityIdentifier.length) return NO;
        [state watch:control];
        [state refresh];
        return YES;
    }
    return NO;
}
