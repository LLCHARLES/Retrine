#import "ArtistStatusInk.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

static const size_t kSamplesAcross = 64, kMostSamplesDown = 256;
// Large, bold glyphs.
static const CGFloat kInkContrast = 3;
// A shade grows in steps, so a scroll does not draw it anew for every change too small to see.
static const NSInteger kShareSteps = 32;

@implementation SGRArtistStatusPicture {
    NSData *_pixels;
    size_t _wide, _high;
}

- (instancetype)initWithImage:(UIImage *)image box:(CGSize)box framing:(SGImageFraming)framing {
    if (!(self = [super init])) return nil;
    _wide = kSamplesAcross;
    _high = MIN(kMostSamplesDown, MAX(1, (size_t)lround(kSamplesAcross * box.height / box.width)));
    NSMutableData *pixels = [NSMutableData dataWithLength:_wide * _high * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, _wide, _high, 8, _wide * 4, space,
                                                 kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextSetGrayFillColor(context, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, _wide, _high));
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextTranslateCTM(context, 0, _high);
    CGContextScaleCTM(context, 1, -1);
    UIGraphicsPushContext(context);
    SGImageFramingDraw(image, CGSizeMake(_wide, _high), framing);
    UIGraphicsPopContext();
    CGContextRelease(context);
    _pixels = pixels;
    return self;
}

- (NSInteger)rgbAt:(CGPoint)place {
    size_t x = MIN(_wide - 1, (size_t)MAX(0, place.x * _wide)), y = MIN(_high - 1, (size_t)MAX(0, place.y * _high));
    const uint8_t *pixel = (const uint8_t *)_pixels.bytes + (y * _wide + x) * 4;
    return (pixel[0] << 16) | (pixel[1] << 8) | pixel[2];
}

@end

void SGRArtistStatusPictureRead(UIImage *image, CGSize box, SGImageFraming framing, void (^done)(SGRArtistStatusPicture *)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGRArtistStatusPicture *picture = nil;
        @autoreleasepool { picture = [[SGRArtistStatusPicture alloc] initWithImage:image box:box framing:framing]; }
        dispatch_async(dispatch_get_main_queue(), ^{ done(picture); });
    });
}

CGFloat SGRArtistGradientAlpha(CAGradientLayer *layer, CGFloat y) {
    CGRect frame = layer.frame;
    NSArray *colors = layer.colors;
    NSArray<NSNumber *> *stops = layer.locations;
    if (layer.hidden || !colors.count || colors.count != stops.count || y < CGRectGetMinY(frame) || y > CGRectGetMaxY(frame)) return 0;
    CGFloat from = layer.startPoint.y, at = ((y - CGRectGetMinY(frame)) / frame.size.height - from) / (layer.endPoint.y - from);
    CGFloat (^alpha)(NSUInteger) = ^CGFloat(NSUInteger i) { return CGColorGetAlpha((__bridge CGColorRef)colors[i]); };
    NSUInteger next = 0;
    while (next < stops.count && stops[next].doubleValue < at) next++;
    if (next == 0) return alpha(0);
    if (next == stops.count) return alpha(next - 1);
    CGFloat before = stops[next - 1].doubleValue, span = stops[next].doubleValue - before;
    return alpha(next - 1) + (alpha(next) - alpha(next - 1)) * (at - before) / span;
}

static BOOL reads(const SGRArtistStatusArea *areas, NSUInteger count, BOOL dark, NSInteger steps) {
    for (NSUInteger i = 0; i < count; i++) {
        CGFloat luminance = 0;
        for (NSUInteger n = 0; n < SGRArtistStatusSamples; n++)
            luminance += SGLuminanceRGB(SGMixRGB(areas[i].rgb[n], dark ? 0xFFFFFF : 0, (CGFloat)steps / kShareSteps));
        luminance = luminance / SGRArtistStatusSamples + 0.05;
        if ((dark ? luminance / 0.05 : 1.05 / luminance) < kInkContrast) return NO;
    }
    return YES;
}

static NSInteger stepsFor(const SGRArtistStatusArea *areas, NSUInteger count, BOOL dark) {
    if (reads(areas, count, dark, 0)) return 0;
    NSInteger low = 0, high = kShareSteps;
    while (low + 1 < high) {
        NSInteger mid = (low + high) / 2;
        if (reads(areas, count, dark, mid)) high = mid;
        else low = mid;
    }
    return high;
}

SGRArtistStatusInk SGRArtistStatusInkOver(const SGRArtistStatusArea *areas, NSUInteger count, BOOL dark) {
    NSInteger steps = stepsFor(areas, count, dark);
    if (steps) {
        NSInteger other = stepsFor(areas, count, !dark);
        // Two inks a step apart look the same: changing between them on a scroll would only flicker.
        if (!other || other + 1 < steps) {
            dark = !dark;
            steps = other;
        }
    }
    return (SGRArtistStatusInk){dark, (CGFloat)steps / kShareSteps};
}
