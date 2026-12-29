#import <UIKit/UIKit.h>
#import "../harness-wait.h"

__attribute__((objc_runtime_name("NowPlaying_ViewPageImpl.NowPlayingOverlayContainer")))
@interface PlayerOverlay : UIViewController @end
@implementation PlayerOverlay @end

__attribute__((objc_runtime_name("TrackCredits_CreditsPageImpl.CreditsViewController")))
@interface Credits : UIViewController @end
@implementation Credits @end

__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface Sheet : UIViewController @end
@implementation Sheet @end

@interface SPTUBINavigationReason : NSObject @end
@implementation SPTUBINavigationReason
- (instancetype)initWithSourceApplication:(id)source interactionID:(id)interaction { return [super init]; }
@end

@interface SPTLinkDispatcherImplementation : NSObject
@property(nonatomic, copy) void (^onQueue)(long long, id);
@end
@implementation SPTLinkDispatcherImplementation
- (void)setMainUILoaded:(BOOL)loaded {}
- (void)navigateToURI:(NSURL *)uri options:(long long)options reason:(id)reason
    completionHandler:(dispatch_block_t)completion resultHandler:(void (^)(NSURL *, long long, id))result {
    if ([uri.absoluteString isEqual:@"spotify:now-playing:queue"]) self.onQueue(options, reason);
    if (result) result(uri, options, reason);
    if (completion) completion();
}
@end

static void presentSheet(UIViewController *owner, UIViewController *content, void (^ready)(Sheet *)) {
    Sheet *sheet = [Sheet new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    [sheet addChildViewController:content];
    content.view.frame = sheet.view.bounds;
    content.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [sheet.view addSubview:content.view];
    [content didMoveToParentViewController:sheet];
    [owner presentViewController:sheet animated:NO completion:^{ ready(sheet); }];
}

static void checkUnchanged(SPTLinkDispatcherImplementation *dispatcher, Sheet *sheet, NSURL *uri, long long options) {
    __block BOOL routed = NO;
    [dispatcher navigateToURI:uri options:options reason:[SPTUBINavigationReason new]
            completionHandler:nil resultHandler:^(NSURL *url, long long received, id reason) {
                routed = received == options;
            }];
    HARNESS_CHECK(routed && sheet.presentingViewController && !sheet.isBeingDismissed);
}

static void checkQueueDispatch(PlayerOverlay *player, SPTLinkDispatcherImplementation *dispatcher) {
    NSURL *queue = [NSURL URLWithString:@"spotify:now-playing:queue"];
    SPTUBINavigationReason *reason = [SPTUBINavigationReason new];
    __block NSUInteger opened = 0;
    __weak SPTLinkDispatcherImplementation *weakDispatcher = dispatcher;
    dispatcher.onQueue = ^(long long options, id received) {
        HARNESS_CHECK(options == 2 && received == reason);
        HARNESS_CHECK(!player.presentedViewController && !player.isBeingDismissed);
        opened++;
        presentSheet(player, [UIViewController new], ^(Sheet *sheet) {
            if (opened == 1) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [player dismissViewControllerAnimated:YES completion:nil];
                    HARNESS_CHECK(sheet.isBeingDismissed && sheet.transitionCoordinator && !sheet.transitionCoordinator.isInteractive);
                    [weakDispatcher navigateToURI:queue options:2 reason:reason completionHandler:nil resultHandler:nil];
                    HARNESS_CHECK(opened == 1);
                });
            }
        });
    };
    [dispatcher navigateToURI:queue options:2 reason:reason completionHandler:nil resultHandler:nil];
    HarnessWhen(@"the second queue sheet", ^BOOL {
        return opened >= 2 && player.presentedViewController && !player.presentedViewController.isBeingPresented;
    }, ^{
        HARNESS_CHECK(opened == 2);
        dispatcher.onQueue = nil;
        puts("[harness] PASS credits artist dispatch and queue reopen");
        exit(0);
    });
}

void SGCheckCredits(UIViewController *root) {
    SPTLinkDispatcherImplementation *dispatcher = [SPTLinkDispatcherImplementation new];
    SPTUBINavigationReason *reason = [SPTUBINavigationReason new];
    NSURL *artist = [NSURL URLWithString:@"spotify:artist:0000000000000000000001"];
    presentSheet(root, [Credits new], ^(Sheet *standalone) {
        checkUnchanged(dispatcher, standalone, artist, 5);
        [root dismissViewControllerAnimated:NO completion:^{
            PlayerOverlay *player = [PlayerOverlay new];
            player.modalPresentationStyle = UIModalPresentationOverFullScreen;
            [root presentViewController:player animated:NO completion:^{
                presentSheet(player, [UIViewController new], ^(Sheet *other) {
                    checkUnchanged(dispatcher, other, artist, 5);
                    [player dismissViewControllerAnimated:NO completion:^{
                        presentSheet(player, [Credits new], ^(Sheet *credits) {
                            checkUnchanged(dispatcher, credits, [NSURL URLWithString:@"spotify:album:0000000000000000000002"], 5);
                            checkUnchanged(dispatcher, credits, artist, 1);
                            __block BOOL routed = NO, completed = NO;
                            [dispatcher navigateToURI:artist options:5 reason:reason completionHandler:^{
                                completed = YES;
                            } resultHandler:^(NSURL *uri, long long options, id received) {
                                HARNESS_CHECK(player.presentedViewController == credits && !credits.isBeingDismissed);
                                HARNESS_CHECK(root.presentedViewController == player && !player.isBeingDismissed);
                                HARNESS_CHECK([uri isEqual:artist] && options == 2 && received == reason);
                                routed = YES;
                            }];
                            HARNESS_CHECK(routed && completed);
                            [player dismissViewControllerAnimated:NO completion:^{ checkQueueDispatch(player, dispatcher); }];
                        });
                    }];
                });
            }];
        }];
    });
}
