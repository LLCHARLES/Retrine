#pragma once
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "../tabbar/tint-pixel.h"

// The pixels of `shot`, row by row from its top left.
static inline NSData *shotPixels(UIImage *shot) {
    size_t width = CGImageGetWidth(shot.CGImage), rows = CGImageGetHeight(shot.CGImage);
    NSMutableData *data = [NSMutableData dataWithLength:width * rows * sizeof(BarPixel)];
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(data.mutableBytes, width, rows, 8, width * sizeof(BarPixel), color,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, width, rows), shot.CGImage);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(color);
    return data;
}

// How far in from the side of a capsule `height` high its outline runs, `depth` from its top or bottom edge.
static inline CGFloat capsuleInset(CGFloat height, CGFloat depth) {
    return height / 2 - sqrt(depth * (height - depth));
}

// The part of `row` that is lit, in px, or none.
static inline NSRange litSpan(NSData *data, int width, int row) {
    const BarPixel *pixels = (const BarPixel *)data.bytes + row * width;
    int first = -1, last = -1;
    for (int x = 0; x < width; x++) {
        if (MIN(pixels[x].r, MIN(pixels[x].g, pixels[x].b)) <= 127) continue;
        if (first < 0) first = x;
        last = x;
    }
    return first < 0 ? NSMakeRange(NSNotFound, 0) : NSMakeRange(first, last - first + 1);
}

// `area` of `view` at 3x. A shot is taken at the screen's scale and pixel grid (1x or 2x on a Mac) and only then resized,
// which moves soft edges by several px: two are compared only as shots of the same area of the same view.
static inline UIImage *shotOf(UIView *view, CGRect area) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 3;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:area.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        HARNESS_CHECK([view drawViewHierarchyInRect:CGRectOffset(view.bounds, -area.origin.x, -area.origin.y) afterScreenUpdates:YES]);
    }];
}

// The line as it should be over `area` of `view`: a white 1 pt stripe on black along the bottom of `glass` (in the area's
// points), masked by UIKit's own capsule, the shape UIGlassEffect takes on iOS 26.
static inline UIImage *capsuleLineShot(UIView *view, CGRect area, CGRect glass) {
    UIView *ground = [[UIView alloc] initWithFrame:area];
    ground.backgroundColor = UIColor.blackColor;
    UIView *stripe = [[UIView alloc] initWithFrame:CGRectMake(CGRectGetMinX(glass), CGRectGetMaxY(glass) - 1, glass.size.width, 1)];
    stripe.backgroundColor = UIColor.whiteColor;
    UIView *capsule = [[UIView alloc] initWithFrame:CGRectMake(0, 1 - glass.size.height, glass.size.width, glass.size.height)];
    capsule.backgroundColor = UIColor.blackColor;
    if (@available(iOS 26.0, *)) capsule.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
    else HARNESS_FAIL(@"progress line: UIKit draws no glass capsule before iOS 26");
    stripe.maskView = capsule;
    [ground addSubview:stripe];
    [view addSubview:ground];
    UIImage *shot = shotOf(view, area);
    [ground removeFromSuperview];
    return shot;
}

// Only `masked`, the line or its slot, is cut along the glass's own outline. What holds it below `host` has a circle's
// corners: the same soft edge drawn twice fades the line's ends, by less than a resized shot always shows.
static inline void expectOneOutline(UIView *masked, UIView *host) {
    HARNESS_CHECK([masked.maskView.layer.cornerCurve isEqual:kCACornerCurveContinuous]);
    for (UIView *view = masked.superview; view != host; view = view.superview) {
        HARNESS_CHECK(view);
        HARNESS_CHECK(!view.maskView || [view.maskView.layer.cornerCurve isEqual:kCACornerCurveCircular]);
        HARNESS_CHECK(!view.layer.cornerRadius || [view.layer.cornerCurve isEqual:kCACornerCurveCircular]);
    }
}

// A white 1 pt line on black, `shot` of `area` of `view`: it lights the last point of the capsule `glass` (in the shot's
// points), each row from the glass's outline on one side to its outline on the other, and nothing in the rows beside it,
// those from `above` points over the glass's bottom edge down to the shot's end.
static inline void expectProgressLine(UIImage *shot, UIView *view, CGRect area, CGRect glass, CGFloat above) {
    // A circle's last row starts 12 px or more before the glass's at every height the bar has.
    const int scale = 3, slack = 2;
    CGFloat height = glass.size.height;
    HARNESS_CHECK(shot.scale == scale);
    int width = (int)CGImageGetWidth(shot.CGImage), rows = (int)CGImageGetHeight(shot.CGImage);
    int bottom = (int)round(CGRectGetMaxY(glass) * scale);
    HARNESS_CHECK(bottom <= rows && CGRectGetMinX(glass) >= 0 && round(CGRectGetMaxX(glass) * scale) <= width);
    UIImage *wanted = capsuleLineShot(view, area, glass);
    HARNESS_CHECK(CGImageGetWidth(wanted.CGImage) == width && CGImageGetHeight(wanted.CGImage) == rows);
    NSData *data = shotPixels(shot), *outline = shotPixels(wanted);
    for (int y = MAX(0, bottom - (int)(above * scale)); y < rows; y++) {
        NSRange lit = litSpan(data, width, y), span = litSpan(outline, width, y);
        int up = bottom - y;
        if (up < 1 || up > scale) {
            if (lit.length) HARNESS_FAIL(@"progress line, %.0f pt glass: lit %d px above its bottom edge", height, up);
            continue;
        }
        HARNESS_CHECK(span.length);
        if (!lit.length) HARNESS_FAIL(@"progress line, %.0f pt glass, row %d: not drawn", height, up);
        if (labs((long)lit.location - (long)span.location) > slack || labs((long)NSMaxRange(lit) - (long)NSMaxRange(span)) > slack)
            HARNESS_FAIL(@"progress line, %.0f pt glass, row %d: lit from %lu to %lu px, the glass's outline from %lu to %lu", height, up,
                         (unsigned long)lit.location, (unsigned long)NSMaxRange(lit), (unsigned long)span.location, (unsigned long)NSMaxRange(span));
    }
}
