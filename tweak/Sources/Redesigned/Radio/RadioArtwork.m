#import "RadioArtwork.h"
#import "RadioDirectory.h"
#import <ImageIO/ImageIO.h>

NSArray *SGRRadioPalette(SGRStation *station) {
    UIColor *bright = [UIColor colorWithHue:station.hue saturation:.75 brightness:.86 alpha:1];
    UIColor *deep = [UIColor colorWithHue:fmod(station.hue + .12, 1) saturation:.89 brightness:.21 alpha:1];
    return @[(id)bright.CGColor, (id)deep.CGColor];
}

static const CGFloat coverPixels = 1024;

static UIImage *cover(SGRStation *station, CGFloat side) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)SGRRadioPalette(station), NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointMake(side, 0), CGPointMake(0, side), 0);
        CGGradientRelease(gradient);
        UIImage *symbol = [[UIImage systemImageNamed:station.symbol] imageWithTintColor:UIColor.whiteColor];
        CGFloat scale = side * .5 / MAX(symbol.size.width, symbol.size.height);
        CGSize size = CGSizeMake(symbol.size.width * scale, symbol.size.height * scale);
        [symbol drawInRect:CGRectMake((side-size.width)/2, (side-size.height)/2, size.width, size.height)];
    }];
}

static UIImage *decode(NSData *data, CGFloat side) {
    CGImageSourceRef source = data.length ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceThumbnailMaxPixelSize:@(side), (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (id)kCGImageSourceShouldCacheImmediately:@YES};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}

@interface SGRRadioLogoRequest : NSObject
@property (nonatomic, strong) NSData *data;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSMutableArray *> *callbacks;
@end
@implementation SGRRadioLogoRequest
@end

static NSCache *cache;
static NSMutableDictionary<NSURL *, SGRRadioLogoRequest *> *pending;

static void prepareLogo(NSURL *url, SGRRadioLogoRequest *request, NSNumber *size) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIImage *image = decode(request.data, size.doubleValue);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *callbacks = request.callbacks[size];
            [request.callbacks removeObjectForKey:size];
            if (!request.callbacks.count) [pending removeObjectForKey:url];
            if (!image) return;
            [cache setObject:request.data forKey:url cost:request.data.length];
            [cache setObject:image forKey:@[url, size] cost:image.size.width * image.size.height * 4];
            for (void (^callback)(UIImage *) in callbacks) callback(image);
        });
    });
}

void SGRRadioArtwork(SGRStation *station, BOOL thumbnail, void (^display)(UIImage *)) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.totalCostLimit = 32 * 1024 * 1024;
        pending = [NSMutableDictionary dictionary];
    });
    NSURL *url = station.artworkURL;
    CGFloat side = thumbnail ? 192 : coverPixels;
    NSNumber *size = @(side);
    UIImage *logo = url ? [cache objectForKey:@[url, size]] : nil;
    if (logo) { display(logo); return; }
    NSString *key = [NSString stringWithFormat:@"%@-%@-%g", station.stationID, station.symbol, side];
    UIImage *fallback = [cache objectForKey:key];
    if (!fallback) {
        fallback = cover(station, side);
        [cache setObject:fallback forKey:key cost:side * side * 4];
    }
    display(fallback);
    if (!url) return;
    SGRRadioLogoRequest *request = pending[url];
    if (request) {
        if (request.callbacks[size]) [request.callbacks[size] addObject:[display copy]];
        else {
            request.callbacks[size] = [NSMutableArray arrayWithObject:[display copy]];
            if (request.data) prepareLogo(url, request, size);
        }
        return;
    }
    request = [SGRRadioLogoRequest new];
    request.callbacks = [NSMutableDictionary dictionaryWithObject:[NSMutableArray arrayWithObject:[display copy]] forKey:size];
    pending[url] = request;
    request.data = [cache objectForKey:url];
    if (request.data) {
        prepareLogo(url, request, size);
        return;
    }
    SGRRadioDownload(url, ^(NSData *data) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!data.length) { [pending removeObjectForKey:url]; return; }
            request.data = data;
            for (NSNumber *requested in request.callbacks) prepareLogo(url, request, requested);
        });
    });
}
