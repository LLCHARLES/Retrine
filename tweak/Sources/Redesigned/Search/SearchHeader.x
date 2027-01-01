#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRPass.h"

// Before iOS 26 Spotify sizes both boxes to their text: the field is its lines and kFieldInset above and below them, and
// Cancel is as tall as one line of it and exactly as wide as its word. The header follows the field's height.
static const CGFloat kFieldHeight = 40, kFieldInset = 5, kCancelPad = 12;

// The placeholder gives the field its least height, and Cancel and the clear button their height and line. The query and
// the library suffix are views of their own laid over it, so all three take the same room.
static void roomField(UIView *container, UIView *cancel) {
    static char keys[3];
    NSArray<NSString *> *identifiers = @[@"SearchBarSearch.Placeholder", @"SearchBarSearch.TextField", @"SearchBarSearch.Suffix"];
    CGFloat pad = 0;
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        UITextView *text = (UITextView *)SGRFindByIdentifier(container, identifiers[i], &keys[i]);
        if (![text isKindOfClass:UITextView.class]) {
            if (!i) break;
            continue;
        }
        UIEdgeInsets inset = text.textContainerInset;
        if (!i) {
            CGFloat line = [text sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].height - inset.top - inset.bottom;
            pad = MAX(kFieldInset, (kFieldHeight - line) / 2);
        }
        // The measured line is rounded to the pixel, so the pad it gives moves by less than one.
        if (fabs(inset.top - pad) < 0.5 && fabs(inset.bottom - pad) < 0.5) continue;
        inset.top = inset.bottom = pad;
        text.textContainerInset = inset;
        [text invalidateIntrinsicContentSize];
        [text setNeedsLayout];
    }
    if (![cancel isKindOfClass:UIButton.class]) return;
    UIButton *button = (UIButton *)cancel;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    // A plain UIButton here, with no configuration to pad.
    UIEdgeInsets sides = UIEdgeInsetsMake(0, kCancelPad, 0, kCancelPad);
    if (!UIEdgeInsetsEqualToEdgeInsets(button.contentEdgeInsets, sides)) button.contentEdgeInsets = sides;
#pragma clang diagnostic pop
}

static void placeCancel(UIView *container, UIView *cancel) {
    if (!cancel) return;
    CGFloat over = 0;
    for (NSLayoutConstraint *c in cancel.constraints) {
        if (c.secondItem == cancel && c.firstAttribute == NSLayoutAttributeTrailing) over = MIN(over, -c.constant);
    }
    for (NSLayoutConstraint *edge in cancel.superview.constraints) {
        if (edge.firstItem == cancel && edge.secondItem == cancel.superview && edge.firstAttribute == NSLayoutAttributeTrailing &&
            edge.constant != over) edge.constant = over;
    }
    // Cancel stays on the first line when the field wraps.
    CGFloat off = CGRectGetMidY(container.bounds) - [cancel.superview convertPoint:cancel.center toView:container].y;
    CGAffineTransform moved = cancel.transform;
    moved.ty = fabs(off) < 4 ? off : 0;
    if (!CGAffineTransformEqualToTransform(cancel.transform, moved)) cancel.transform = moved;
}

static void dressField(UIView *container) {
    if (!container.window) return;
    static char kCancel;
    UIView *cancel = SGRFindByIdentifier(container, @"SearchBarSearch.CancelButton", &kCancel);
    if (SGBelowiOS26()) roomField(container, cancel);
    placeCancel(container, cancel);
    if (!SGBelowiOS26()) return;
    for (UIView *wrapper in container.subviews) {
        for (UIView *fill in wrapper.subviews) {
            if (![fill isMemberOfClass:UIView.class] || fill.bounds.size.width < 100 || fill.layer.cornerRadius <= 0) continue;
            SGRGlassFlatBox(fill, YES);
            if (cancel) SGRGlassFlatBox(cancel, YES);
            return;
        }
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGBelowiOS26()) SGRPassController(NSClassFromString(@"_TtC18Search_FeatureImpl20HeaderViewController"), ^(UIViewController *page) {
        static char field;
        UIView *root = page.viewIfLoaded;
        if (!root.window) return;
        root.opaque = NO;
        root.backgroundColor = UIColor.clearColor;
        dressField(SGRFindByIdentifier(root, @"SearchBarSearch", &field));
    });
    SGRPassView(NSClassFromString(@"_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer"), ^(UIView *v) {
        if ([v.accessibilityIdentifier isEqual:@"SearchBarSearch"]) dressField(v);
    });
}
