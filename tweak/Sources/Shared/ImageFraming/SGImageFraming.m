#import "SGImageFraming.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import <objc/runtime.h>

static const NSUInteger maximumFrames = 4096;
static NSString *const digestKey = @"app.retrine.local.framedAlbums";
static BOOL (*writeAlbum)(NSString *, SGImageFraming);

void SGImageFramingSetAlbumWriter(BOOL (*writer)(NSString *, SGImageFraming)) {
    writeAlbum = writer;
}
static NSString *accountKey(void) {
    SGAccountScope *scope = [NSClassFromString(@"SGAccountScope") current];
    return scope.key;
}
static NSString *artistPrefix(NSString *account) {
    return account.length ? [NSString stringWithFormat:@"artist/%@/", account] : nil;
}

static NSString *name(SGImageFramingKind kind) {
    return kind == SGImageFramingArtist ? @"artist" : @"album";
}
static NSString *keyFor(SGImageFramingKind kind, NSString *uri) {
    if (kind == SGImageFramingArtist) return [artistPrefix(accountKey()) stringByAppendingString:uri];
    return [name(kind) stringByAppendingFormat:@"/%@", uri];
}
static BOOL number(id value, CGFloat low, CGFloat high) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID() &&
        [value doubleValue] >= low && [value doubleValue] <= high;
}
static BOOL validFrame(NSDictionary *row) {
    return [row isKindOfClass:NSDictionary.class] && row.count == 3 &&
        number(row[@"x"], 0, 1) && number(row[@"y"], 0, 1) &&
        number(row[@"scale"], SGImageFramingMinScale, SGImageFramingMaxScale);
}
BOOL SGImageFramingValid(id map) {
    if (![map isKindOfClass:NSDictionary.class] || [map count] > maximumFrames) return NO;
    for (NSString *key in map) {
        if (![key isKindOfClass:NSString.class] || !validFrame(map[key])) return NO;
        NSArray<NSString *> *parts = [key componentsSeparatedByString:@"/"];
        if ([parts.firstObject isEqual:@"artist"]) {
            if (parts.count != 3 || parts[1].length != 64 ||
                [parts[1] rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location != NSNotFound) return NO;
        } else if (![parts.firstObject isEqual:@"album"] || parts.count != 2) return NO;
        if (!SGSpotifyValidURI(parts.lastObject, parts.firstObject)) return NO;
    }
    return YES;
}
static NSDictionary *frames(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyImageFraming] ?: @{};
}
static NSDictionary *visible(NSDictionary *map, NSString *prefix) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *key in map)
        if ([key hasPrefix:@"album/"] || (prefix && [key hasPrefix:prefix])) result[key] = map[key];
    return result;
}
NSDictionary *SGImageFramingExport(NSDictionary *map) {
    return SGImageFramingValid(map) ? visible(map, artistPrefix(accountKey())) : nil;
}
BOOL SGImageFramingRestore(NSUserDefaults *store, NSDictionary *map) {
    if (!SGImageFramingValid(map)) return NO;
    NSString *prefix = artistPrefix(accountKey());
    NSDictionary *previous = [store dictionaryForKey:SGKeyImageFraming] ?: @{};
    NSDictionary *current = visible(previous, prefix), *incoming = visible(map, prefix);
    NSMutableDictionary *next = previous.mutableCopy;
    [next removeObjectsForKeys:current.allKeys];
    [next addEntriesFromDictionary:incoming];
    if (!SGImageFramingValid(next)) return NO;
    NSMutableSet *uris = [NSMutableSet set];
    for (NSString *key in [current.allKeys arrayByAddingObjectsFromArray:incoming.allKeys])
        if (![current[key] isEqual:incoming[key]]) [uris addObject:key.lastPathComponent];
    [store setObject:next forKey:SGKeyImageFraming];
    [NSNotificationCenter.defaultCenter postNotificationName:SGImageFramingDidChange object:nil userInfo:@{@"uris":uris.allObjects}];
    return YES;
}
BOOL SGImageFramingHas(SGImageFramingKind kind, NSString *uri) {
    NSString *key = uri ? keyFor(kind, uri) : nil;
    return key && validFrame(frames()[key]);
}
BOOL SGImageFramingHasAlbums(void) {
    for (NSString *key in frames()) if ([key hasPrefix:@"album/"]) return YES;
    return NO;
}
SGImageFraming SGImageFramingGet(SGImageFramingKind kind, NSString *uri) {
    NSString *key = uri ? keyFor(kind, uri) : nil;
    NSDictionary *row = key ? frames()[key] : nil;
    return validFrame(row) ? (SGImageFraming){[row[@"x"] doubleValue], [row[@"y"] doubleValue], [row[@"scale"] doubleValue]}
                           : SGImageFramingDefault;
}
NSArray<NSString *> *SGImageFramingArtists(void) {
    NSMutableArray *artists = [NSMutableArray array];
    NSString *prefix = artistPrefix(accountKey());
    if (prefix) for (NSString *key in frames()) if ([key hasPrefix:prefix]) [artists addObject:key.lastPathComponent];
    return artists;
}
void SGImageFramingBindAlbum(NSString *uri, NSString *digest) {
    if (!digest.length || !SGImageFramingHas(SGImageFramingAlbum, uri)) return;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *bindings = [[store dictionaryForKey:digestKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (bindings[digest]) return;
    [bindings removeObjectsForKeys:[bindings allKeysForObject:uri]];
    bindings[digest] = uri;
    [store setObject:bindings forKey:digestKey];
    [NSNotificationCenter.defaultCenter postNotificationName:SGImageFramingDidChange object:uri];
}
NSString *SGImageFramingAlbumForDigest(NSString *digest) {
    return digest ? [NSUserDefaults.standardUserDefaults dictionaryForKey:digestKey][digest] : nil;
}
static void clearFrames(NSString *prefix, NSArray<NSString *> *uris) {
    if (!prefix) return;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *map = frames().mutableCopy;
    NSUInteger before = map.count;
    for (NSString *uri in uris) [map removeObjectForKey:[prefix stringByAppendingString:uri]];
    if (before == map.count) return;
    [store setObject:map forKey:SGKeyImageFraming];
    if ([prefix isEqual:@"album/"]) {
        NSMutableDictionary *bindings = [[store dictionaryForKey:digestKey] mutableCopy];
        for (NSString *digest in bindings.allKeys)
            if (!map[keyFor(SGImageFramingAlbum, bindings[digest])]) [bindings removeObjectForKey:digest];
        [store setObject:bindings forKey:digestKey];
    } else if (![prefix isEqual:artistPrefix(accountKey())]) return;
    [NSNotificationCenter.defaultCenter postNotificationName:SGImageFramingDidChange object:uris.count == 1 ? uris.firstObject : nil
        userInfo:@{@"uris":uris}];
}
void SGImageFramingClearArtists(NSString *account, NSArray<NSString *> *uris) {
    clearFrames(artistPrefix(account), uris);
}
void SGImageFramingClear(SGImageFramingKind kind, NSArray<NSString *> *uris) {
    clearFrames(keyFor(kind, @""), uris);
}
BOOL SGImageFramingSave(SGImageFramingKind kind, NSString *uri, SGImageFraming f) {
    if (!SGSpotifyValidURI(uri, name(kind))) return NO;
    NSString *key = keyFor(kind, uri);
    if (!key) return NO;
    NSMutableDictionary *map = frames().mutableCopy;
    BOOL reset = f.x == 0.5 && f.y == 0.5 && f.scale == 1;
    map[key] = reset ? nil : @{@"x":@(f.x), @"y":@(f.y), @"scale":@(f.scale)};
    if (!SGImageFramingValid(map)) return NO;
    if (kind == SGImageFramingAlbum && writeAlbum && !writeAlbum(uri, f)) return NO;
    if (reset) {
        clearFrames([key substringToIndex:key.length - uri.length], @[uri]);
        return YES;
    }
    [NSUserDefaults.standardUserDefaults setObject:map forKey:SGKeyImageFraming];
    [NSNotificationCenter.defaultCenter postNotificationName:SGImageFramingDidChange object:uri];
    return YES;
}

static CGFloat origin(CGFloat side, CGFloat drawn, CGFloat focus) {
    CGFloat gap = side - drawn;
    return MIN(MAX(0, gap), MAX(MIN(0, gap), side / 2 - focus * drawn));
}
CGRect SGImageFramingRect(CGSize image, CGSize container, SGImageFraming f) {
    if (image.width <= 0 || image.height <= 0 || container.width <= 0 || container.height <= 0) return CGRectZero;
    CGFloat ratio = MAX(container.width / image.width, container.height / image.height) * f.scale;
    CGFloat w = image.width * ratio, h = image.height * ratio;
    return CGRectMake(origin(container.width, w, f.x), origin(container.height, h, f.y), w, h);
}
CGFloat SGImageFramingFitScale(CGSize image, CGSize container) {
    if (image.width <= 0 || image.height <= 0 || container.width <= 0 || container.height <= 0) return 1;
    CGFloat w = container.width / image.width, h = container.height / image.height;
    return MAX(SGImageFramingMinScale, MIN(w,h) / MAX(w,h));
}
void SGImageFramingPlace(CALayer *layer, CGSize image, CGSize container, SGImageFraming f) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.frame = SGImageFramingRect(image, container, f);
    [CATransaction commit];
}
static UIImage *bitmap(CGSize size, void (^draw)(void)) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blackColor setFill];
        UIRectFill((CGRect){CGPointZero, size});
        draw();
    }];
}
void SGImageFramingDraw(UIImage *image, CGSize size, SGImageFraming f) {
    if (f.scale < 1) {
        CGSize small = CGSizeMake(16,16);
        UIImage *back = bitmap(small, ^{ [image drawInRect:SGImageFramingRect(image.size, small, SGImageFramingDefault)]; });
        CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
        [back drawInRect:(CGRect){CGPointZero, size} blendMode:kCGBlendModeNormal alpha:0.45];
    }
    [image drawInRect:SGImageFramingRect(image.size, size, f)];
}
UIImage *SGImageFramingRender(UIImage *image, SGImageFraming f, CGSize target) {
    if (!image || target.width <= 0 || target.height <= 0) return nil;
    return bitmap(target, ^{ SGImageFramingDraw(image, target, f); });
}
@implementation SGImageFramingOverlay {
    UIImage *_image;
    SGImageFraming _framing;
}
static char stockArtistKey;
+ (void)watchStockArtist:(UIImageView *)host uri:(NSString *)uri {
    if (!host) return;
    NSString *previous = objc_getAssociatedObject(host, &stockArtistKey);
    if (![previous isEqual:uri] && previous != uri)
        objc_setAssociatedObject(host, &stockArtistKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self applyTo:host image:host.image kind:SGImageFramingArtist uri:uri];
}
+ (void)stockImageChanged:(UIImageView *)host {
    NSString *uri = objc_getAssociatedObject(host, &stockArtistKey);
    if (!uri) return;
    if (NSThread.isMainThread) [self applyTo:host image:host.image kind:SGImageFramingArtist uri:uri];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self stockImageChanged:host]; });
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.contentMode = UIViewContentModeRedraw;
        self.backgroundColor = UIColor.blackColor;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}
- (void)showImage:(UIImage *)image framing:(SGImageFraming)f {
    if (image == _image && f.x == _framing.x && f.y == _framing.y && f.scale == _framing.scale) return;
    _image = image;
    _framing = f;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    [UIColor.blackColor setFill];
    UIRectFill(rect);
    SGImageFramingDraw(_image, self.bounds.size, _framing);
}
+ (void)applyTo:(UIImageView *)host image:(UIImage *)image kind:(SGImageFramingKind)kind uri:(NSString *)uri {
    static char key;
    SGImageFramingOverlay *overlay = objc_getAssociatedObject(host, &key);
    if (!image || !SGImageFramingHas(kind, uri)) {
        [overlay removeFromSuperview];
        if (overlay) objc_setAssociatedObject(host, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!overlay) {
        overlay = [[self alloc] initWithFrame:host.bounds];
        objc_setAssociatedObject(host, &key, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host insertSubview:overlay atIndex:0];
    }
    overlay.frame = host.bounds;
    [overlay showImage:image framing:SGImageFramingGet(kind, uri)];
}
@end
