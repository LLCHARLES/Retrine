#import "Core/SGCore.h"
#import "SGRChips.h"
#import "SGRGlass.h"
#import "SGRPass.h"
#import "SGRRestyle.h"
#import "SGRTokens.h"

const CGFloat SGRBackCircleInset = 10;

static char kCapsule, kDiscKey;

// As a header collapses, Spotify takes away the 8pt translation its disc (HeaderToolbarActionBackgroundView) carries at
// the top of the page, so the glyph ends on the page margin once the disc has faded. The 44pt circle does not fade and
// would end 2pt from the edge of the screen. So the disc is held where it is at the top; Spotify writes the transform
// from its collapse progress, not only from a layout pass, hence the observer.
@interface SGRBackDisc : NSObject
@property (nonatomic, weak) UIView *button, *disc;
- (void)hold;
@end

@implementation SGRBackDisc
- (void)hold {
    UIView *button = _button, *disc = _disc;
    if (![disc isDescendantOfView:button]) return;
    CGFloat middle = SGRBackCircleInset + SGRGlassCircleSize / 2;
    if (SGRRightToLeft(button)) middle = button.bounds.size.width - middle;
    CGAffineTransform held = disc.transform;
    held.tx = middle - [disc.superview convertPoint:disc.center toView:button].x;
    if (!CGAffineTransformEqualToTransform(disc.transform, held)) disc.transform = held;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kDiscKey) [self hold];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}
@end

static void holdDisc(UIView *button, UIView *disc) {
    SGRBackDisc *held = objc_getAssociatedObject(disc, &kDiscKey);
    if (!held) {
        held = [SGRBackDisc new];
        held.disc = disc;
        objc_setAssociatedObject(disc, &kDiscKey, held, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [disc addObserver:held forKeyPath:@"transform" options:0 context:&kDiscKey];
    }
    held.button = button;
    [held hold];
}

void SGRGlassFlatBox(UIView *view, BOOL prominent) {
    if (!view.window || CGRectIsEmpty(view.bounds)) return;
    if (view.layer.backgroundColor) view.backgroundColor = UIColor.clearColor;
    view.opaque = NO;
    SGRGlassCapsuleInside(view, &kCapsule, view.bounds.size, prominent);
}

static void scanBackButton(UIView *parent, BOOL visible, UIView **glyph, UIView **disc) {
    for (UIView *v in parent.subviews) {
        if (SGRIsGlassShape(v)) continue;
        if (v.layer.backgroundColor && CGColorGetAlpha(v.layer.backgroundColor) > 0) {
            v.backgroundColor = UIColor.clearColor;
            v.opaque = NO;
        }
        BOOL shown = visible && !v.hidden && v.alpha > 0;
        if (shown && !CGRectIsEmpty(v.bounds)) {
            if (!*glyph && ([v isKindOfClass:UIImageView.class] || [v isKindOfClass:NSClassFromString(@"SPTEncoreIconView")]))
                *glyph = v;
            if (!*disc && v.layer.cornerRadius > 0 && fabs(v.bounds.size.width - v.bounds.size.height) <= 1)
                *disc = v;
        }
        scanBackButton(v, shown, glyph, disc);
    }
}

void SGRGlassBackButton(UIView *button, BOOL overPhoto) {
    if (!button.window || CGRectIsEmpty(button.bounds)) return;
    button.backgroundColor = UIColor.clearColor;
    button.opaque = NO;
    button.clipsToBounds = NO;
    UIView *glyph = nil, *disc = nil;
    scanBackButton(button, YES, &glyph, &disc);
    UIView *host = disc ?: button;
    host.clipsToBounds = NO;
    if (disc) {
        holdDisc(button, disc);
        UIView *old = objc_getAssociatedObject(button, &kCapsule);
        if (old) {
            [old removeFromSuperview];
            objc_setAssociatedObject(button, &kCapsule, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    UIView *anchor = glyph ?: host;
    CGPoint middle = CGPointMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds));
    UIView *glass = SGRGlassInsideAt(host, &kCapsule, SGRGlassCircleSize, [anchor convertPoint:middle toView:host],
                                     overPhoto && SGRReduceTransparency());
    if (![button isKindOfClass:UIControl.class]) return;
    if (host != button) SGRGlassBacks(glass, (UIControl *)button);
    __weak UIControl *weakControl = (id)button;
    __weak UIView *weakGlass = glass;
    SGRFilterHitTest(button, ^UIView *(UIView *hit, CGPoint point) {
        UIControl *control = weakControl;
        UIView *circle = weakGlass;
        if (hit || !control.enabled || control.hidden || !control.userInteractionEnabled || control.alpha <= 0.01 ||
            CGRectContainsPoint(control.bounds, point) || ![circle isDescendantOfView:control]) return hit;
        CGPoint local = [circle convertPoint:point fromView:control];
        return hypot(local.x - CGRectGetMidX(circle.bounds), local.y - CGRectGetMidY(circle.bounds)) <= SGRGlassCircleSize / 2 ? control : nil;
    });
}

void SGRGlassEncoreChip(UIView *chip) {
    UIView *fill = SGRChildOfClass(chip, SGClassOnce(NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView")));
    if (!fill) return;
    UIColor *color = fill.backgroundColor;
    if (color && CGColorGetAlpha(color.CGColor) >= 0.95) fill.backgroundColor = [color colorWithAlphaComponent:0.62];
    else if (color && CGColorGetAlpha(color.CGColor) < 0.3) fill.backgroundColor = nil;
    SGRGlassFlatBox(chip, NO);
}

void SGRGlassIdentifiedControls(UIView *root, NSArray<NSString *> *identifiers) {
    if (!root.window) return;
    SGForEachView(root, ^(UIView *view) {
        if (view.accessibilityIdentifier && [identifiers containsObject:view.accessibilityIdentifier]) SGRGlassFlatBox(view, NO);
    });
}
