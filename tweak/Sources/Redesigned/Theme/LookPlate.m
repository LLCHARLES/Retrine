// The look's plate in the now playing card's pane and its transition stand-ins.
#import <objc/runtime.h>
#import "Core/SGViewTree.h"
#import "AppLook.h"
#import "LookKit.h"

// Deep enough for a square plate's pixel frame.
static const CGFloat kSquareEndPt = 8;

static char kPlateKey, kCarriedKey;

@interface SGRLookCardPlate : UIImageView
@property (nonatomic) CGFloat radius;
@end
@implementation SGRLookCardPlate
@end

@interface SGRLookCarriedPlate : UIView
@property (nonatomic) CGFloat imageScale, radius;
@property (nonatomic) BOOL square;
@end
@implementation SGRLookCarriedPlate
@end

void SGRLookPlateCard(UIView *glass, CGFloat radius) {
    UIView *content = SGRLookRoom(glass);
    SGRLookCardPlate *plate = objc_getAssociatedObject(glass, &kPlateKey);
    if (!plate) {
        plate = [SGRLookCardPlate new];
        plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(glass, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [content insertSubview:plate atIndex:0];
    }
    plate.frame = content.bounds;
    plate.radius = radius;
    plate.image = SGRLookPlate(glass.bounds.size, radius);
}

UIVisualEffectView *SGRLookCarryPlate(UIView *glass) {
    SGRLookCardPlate *source = objc_getAssociatedObject(glass, &kPlateKey);
    UIImage *image = source.image;
    if (!image) return nil;
    UIVisualEffectView *copy = [[UIVisualEffectView alloc] initWithFrame:glass.bounds];
    copy.userInteractionEnabled = NO;
    CGSize size = image.size;
    SGRLookCarriedPlate *plate = [[SGRLookCarriedPlate alloc] initWithFrame:copy.contentView.bounds];
    plate.square = SGRLookNow().square;
    plate.imageScale = image.scale;
    plate.radius = MIN(source.radius, size.height / 2);
    plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    plate.userInteractionEnabled = NO;
    // The drawing's own ends are kept and its middle stretched, so the picture made for the bar serves every size.
    CGFloat across = MIN(plate.square ? kSquareEndPt : size.height, size.width / 2);
    CGFloat down = plate.square ? MIN(kSquareEndPt, size.height / 2) : plate.radius;
    plate.layer.contents = (__bridge id)image.CGImage;
    plate.layer.contentsCenter = CGRectMake(across / size.width, down / size.height,
                                            1 - 2 * across / size.width, 1 - 2 * down / size.height);
    plate.layer.contentsScale = image.scale;
    plate.layer.cornerCurve = kCACornerCurveContinuous;
    plate.clipsToBounds = plate.square;
    objc_setAssociatedObject(copy, &kCarriedKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [copy.contentView insertSubview:plate atIndex:0];
    SGRLookShapePlate(copy, source.radius);
    return copy;
}

// renderInContext: leaves out the filter that inks a glyph, so the ink is multiplied into the picture here.
void SGRLookDrawCard(UIView *card, UIGraphicsImageRendererContext *picture) {
    CGContextRef context = picture.CGContext;
    [card.layer renderInContext:context];
    UIImage *plain = nil;
    for (NSString *identifier in @[SGRLookDeviceGlyph, SGRLookAddGlyph, SGRLookPlayGlyph]) {
        UIView *glyph = SGFirstView(card, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqualToString:identifier]; });
        UIColor *ink = glyph ? objc_getAssociatedObject(glyph, SGRLookInkKey()) : nil;
        if (!ink || !SGShownUnder(glyph, card)) continue;
        if (!plain) plain = picture.currentImage;
        CGContextSaveGState(context);
        // A soft clip would leave a faint frame of ink around the glyph.
        CGContextSetShouldAntialias(context, false);
        CGContextClipToRect(context, [glyph convertRect:glyph.bounds toView:card]);
        [ink setFill];
        UIRectFillUsingBlendMode(CGContextGetClipBoundingBox(context), kCGBlendModeMultiply);
        // The fill covers what was clear too: take the transparency from the picture as it was.
        [plain drawAtPoint:picture.format.bounds.origin blendMode:kCGBlendModeDestinationIn alpha:1];
        CGContextRestoreGState(context);
    }
}

void SGRLookShapePlate(UIView *copy, CGFloat radius) {
    SGRLookCarriedPlate *plate = objc_getAssociatedObject(copy, &kCarriedKey);
    if (!plate) return;
    // The ends are drawn at the picture's pixels over this scale, which makes their round the pane's own.
    if (!plate.square) plate.layer.contentsScale = plate.imageScale * plate.radius / radius;
    else plate.layer.cornerRadius = radius;
}
