#import "Shared/ImageFraming/SGImageFramingEditor.h"
#import "Shared/ImageFraming/SGAlbumFraming.h"
#import "../harness-wait.h"

NSString *SGL(NSString *key, NSString *english) { return english; }
void SGPresentDark(UIViewController *controller) { controller.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }

@interface FramingPan : UIPanGestureRecognizer
@end
@implementation FramingPan {
    CGPoint _delta;
}
- (CGPoint)translationInView:(UIView *)view { return _delta; }
- (void)setTranslation:(CGPoint)translation inView:(UIView *)view { _delta = translation; }
@end

static NSData *masterFrame;
NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) { return @{@"kind":@"photo", @"revision":@"fixture"}; }
NSURL *SGAlbumCoverPinImport(NSString *uri) { return [NSURL fileURLWithPath:@"/fixture/master.mp4"]; }
NSURL *SGAlbumCoverStillURL(NSString *uri) { return [NSURL fileURLWithPath:@"/fixture/square.still.jpg"]; }
NSString *SGAlbumCoverDigest(UIImage *image) { return nil; }
NSData *SGCoverProfileStill(NSURL *picture, NSURL *movie, NSError **error) {
    HARNESS_CHECK([movie.lastPathComponent isEqual:@"master.mp4"]);
    return masterFrame;
}

static UIView *framingControl(UIView *root, Class cls, NSInteger tag) {
    if ([root isKindOfClass:cls] && root.tag == tag) return root;
    for (UIView *part in root.subviews) {
        UIView *control = framingControl(part, cls, tag);
        if (control) return control;
    }
    return nil;
}

static void framingPixel(UIImage *image, NSInteger x, NSInteger y, BOOL red, BOOL dim) {
    uint8_t pixel[4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx, CGRectMake(-x, -y, 100, 100), image.CGImage);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    int value = pixel[red ? 0 : 2];
    HARNESS_CHECK((dim ? value > 50 && value < 180 : value > 230) && pixel[red ? 2 : 0] < 20);
}

static void checkFraming(UIWindowScene *scene) {
    CGSize wide = CGSizeMake(200,100), box = CGSizeMake(100,100);
    HARNESS_CHECK(CGRectEqualToRect(SGImageFramingRect(wide, box, SGImageFramingDefault), CGRectMake(-50,0,200,100)));
    HARNESS_CHECK(CGRectEqualToRect(SGImageFramingRect(wide, box, (SGImageFraming){1,0,2}), CGRectMake(-300,0,400,200)));
    HARNESS_CHECK(SGImageFramingFitScale(wide, box) == 0.5);
    HARNESS_CHECK(SGImageFramingFitScale(CGSizeMake(100,500), box) == 0.35);
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:wide format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0,0,100,100));
        [UIColor.blueColor setFill]; UIRectFill(CGRectMake(100,0,100,100));
    }];
    framingPixel(SGImageFramingRender(image, (SGImageFraming){0,0.5,1}, box), 80, 50, YES, NO);
    framingPixel(SGImageFramingRender(image, (SGImageFraming){0.75,0.5,2}, box), 10, 50, NO, NO);
    UIImage *fit = SGImageFramingRender(image, (SGImageFraming){0.5,0.5,0.5}, box);
    framingPixel(fit, 10, 5, YES, YES);
    framingPixel(fit, 90, 50, NO, NO);

    NSString *uri = @"spotify:album:0000000000000000000001";
    NSString *key = @"album/spotify:album:0000000000000000000001";
    NSDictionary *row = @{@"x":@0.75, @"y":@0.5, @"scale":@2};
    NSDictionary *map = @{key:row};
    HARNESS_CHECK(SGImageFramingValid(map));
    for (id bad in @[@[], @{@"artist/spotify:album:0000000000000000000001":row}, @{@"album/spotify:album:x":row}, @{key:@[]}])
        HARNESS_CHECK(!SGImageFramingValid(bad));
    for (NSDictionary *invalid in @[@{@"scale":@YES}, @{@"scale":@0.34}, @{@"scale":@4.01}, @{@"x":@(-1)},
                                    @{@"x":@(NAN)}, @{@"y":@(INFINITY)}, @{@"y":@1.2}, @{@"unknown":@1}]) {
        NSMutableDictionary *bad = row.mutableCopy;
        [bad addEntriesFromDictionary:invalid];
        HARNESS_CHECK(!SGImageFramingValid(@{key:bad}));
    }
    NSMutableDictionary *many = [NSMutableDictionary dictionary];
    for (int i = 0; i < 4097; i++) many[[NSString stringWithFormat:@"album/spotify:album:%022d", i]] = row;
    HARNESS_CHECK(!SGImageFramingValid(many));

    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id previous = [store objectForKey:SGKeyImageFraming];
    [store removeObjectForKey:SGKeyImageFraming];
    HARNESS_CHECK(SGImageFramingSave(SGImageFramingAlbum, uri, (SGImageFraming){0.75,0.5,2}));
    HARNESS_CHECK([[store dictionaryForKey:SGKeyImageFraming] isEqual:map]);

    SGImageFramingEditor *editor = [[SGImageFramingEditor alloc] initWithImage:image kind:SGImageFramingAlbum uri:uri];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.frame = CGRectMake(0, 0, 390, 844);
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:editor];
    editor.traitOverrides.displayScale = 2;
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    [window.rootViewController.view layoutIfNeeded];
    [editor.view layoutIfNeeded];
    HARNESS_CHECK(!CGRectIsEmpty(editor.canvas.bounds));
    UISlider *zoom = (id)framingControl(editor.view, UISlider.class, 0);
    HARNESS_CHECK(zoom.value == 2);
    BOOL pan = NO, pinch = NO, doubleTap = NO;
    for (UIGestureRecognizer *gesture in editor.canvas.gestureRecognizers) {
        if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) pan = YES;
        if ([gesture isKindOfClass:UIPinchGestureRecognizer.class]) pinch = YES;
        if ([gesture isKindOfClass:UITapGestureRecognizer.class] &&
            ((UITapGestureRecognizer *)gesture).numberOfTapsRequired == 2) doubleTap = YES;
    }
    HARNESS_CHECK(pan && pinch && doubleTap);
    FramingPan *fakePan = [FramingPan new];
    [fakePan setTranslation:CGPointMake(32, 0) inView:editor.canvas];
    [UIApplication.sharedApplication sendAction:@selector(move:) to:editor.canvas from:fakePan forEvent:nil];
    HARNESS_CHECK(editor.canvas.framing.x < 0.75);
    zoom.value = 3;
    [zoom sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(editor.canvas.framing.scale == 3);
    UIButton *fitButton = (id)framingControl(editor.view, UIButton.class, 0);
    [fitButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(zoom.value == 0.5);
    UIButton *reset = (id)framingControl(editor.view, UIButton.class, 2);
    [reset sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(zoom.value == 1 && editor.canvas.framing.x == 0.5);
    UIBarButtonItem *save = editor.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:save.action to:save.target from:save forEvent:nil];
    HARNESS_CHECK(!SGImageFramingHas(SGImageFramingAlbum, uri));
    [store setObject:previous forKey:SGKeyImageFraming];
    masterFrame = UIImagePNGRepresentation(image);
    UIViewController *presenter = [UIViewController new];
    window.rootViewController = presenter;
    SGAlbumFramingEdit(presenter, uri, nil);
    HarnessWhen(@"album crop opened", ^BOOL{ return presenter.presentedViewController != nil; }, ^{
        SGImageFramingEditor *albumEditor = (id)[(UINavigationController *)presenter.presentedViewController topViewController];
        HARNESS_CHECK(CGSizeEqualToSize(albumEditor.canvas.image.size, wide));
        window.hidden = YES;
        puts("PASS framing: geometry, pixels, validation, persistence and editor");
        exit(0);
    });
}

@interface FramingScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation FramingScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    checkFraming((UIWindowScene *)scene);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
