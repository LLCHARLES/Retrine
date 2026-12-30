#import "Shared/ImageFraming/SGImageFraming.h"

static UIImage *splitCover(void) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill];
            UIRectFill(CGRectMake(0, 0, 16, 32));
            [UIColor.blueColor setFill];
            UIRectFill(CGRectMake(16, 0, 16, 32));
        }];
}

static BOOL coverSides(UIImageView *view, BOOL redLeft, BOOL redRight) {
    if (CGRectIsEmpty(view.bounds)) return NO;
    uint8_t pixels[32 * 32 * 4] = {};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 32, 32, 8, 128, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGContextScaleCTM(context, 32 / view.bounds.size.width, 32 / view.bounds.size.height);
    [view.layer renderInContext:context];
    CGContextRelease(context);
    return pixels[(16 * 32 + 8) * 4 + (redLeft ? 0 : 2)] > 220 &&
           pixels[(16 * 32 + 24) * 4 + (redRight ? 0 : 2)] > 220;
}
