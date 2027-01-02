#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicPlayback.h"
#import "Shared/LocalFiles/LocalReleaseStore.h"
#import "Core/SGViewTree.h"
#import "../../harness-wait.h"
#import "Shared/LocalFiles/LocalReleaseEditor.h"

@protocol SPTPageController <NSObject>
@end
@interface LocalPageProtocol : NSObject <SPTPageController>
@end
@implementation LocalPageProtocol
@end

static NSUInteger imports;
static NSURL *opened;
void SGLocalAudioPresentPicker(UIViewController *presenter) { ++imports; }
NSNotificationName const SGLocalMusicPlaybackDidChangeNotification = @"fixture.playback";
static NSArray *played;
BOOL SGLocalMusicPlaybackAvailable(void) { return YES; }
NSString *SGLocalMusicVerifiedURI(NSString *name, NSArray *identity) { return nil; }
BOOL SGLocalMusicCanPlaySongs(NSArray *songs) {
    for (SGLocalMusicSong *song in songs) if (!song.playbackURI) return NO;
    return songs.count != 0;
}
void SGLocalMusicPlay(NSArray *songs, BOOL shuffle, void (^done)(NSError *)) { played = songs; done(nil); }
void SGLocalMusicQueue(NSArray *songs, BOOL next, void (^done)(NSError *)) { HARNESS_FAIL(@"Unexpected queue"); }
void SGLocalFilePresentEditor(UIViewController *host, NSString *uri) { HARNESS_FAIL(@"Unexpected tag editor"); }
void SGSpotifySearch(NSString *kind, NSString *text, void (^done)(NSData *)) { done(nil); }
BOOL SGOpenSpotifyURI(NSURL *url) { opened = url; return YES; }
id SGTrackCollectionProvider(void) { return nil; }
BOOL SGAddLikedTracks(NSArray *tracks, void (^done)(BOOL)) { return NO; }
BOOL SGRemoveLikedTracks(NSArray *tracks, void (^done)(BOOL)) { return NO; }

static UIButton *button(UIView *view, NSString *title) {
    return (id)SGFirstView(view, ^BOOL(UIView *part) {
        return [part isKindOfClass:UIButton.class] && [part.accessibilityLabel isEqual:title];
    });
}

@interface CreditAsset : NSObject
@end
@implementation CreditAsset
- (CMTime)duration { return kCMTimeZero; }
- (NSArray *)availableMetadataFormats { return @[AVMetadataFormatID3Metadata]; }
- (NSArray *)metadataForFormat:(NSString *)format {
    AVMutableMetadataItem *band = [AVMutableMetadataItem metadataItem];
    band.identifier = AVMetadataIdentifierID3MetadataBand;
    band.value = @"Mira & The Coast";
    AVMutableMetadataItem *lead = [AVMutableMetadataItem metadataItem];
    lead.identifier = AVMetadataIdentifierID3MetadataLeadPerformer;
    lead.value = @"Mira & The Coast\0June";
    AVMutableMetadataItem *guest = [AVMutableMetadataItem metadataItem];
    guest.identifier = AVMetadataIdentifierID3MetadataLeadPerformer;
    guest.value = @"Luna";
    return @[band, lead, guest, guest];
}
@end

@interface PagesApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@property (nonatomic, strong) SGLocalMusicIndex *index;
@property (nonatomic) NSUInteger step;
- (void)advance;
@end

static UIImage *cover(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(160, 160) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithRed:0.13 green:0.27 blue:0.34 alpha:1] setFill];
        UIRectFill(CGRectMake(0, 0, 160, 160));
        [[UIColor colorWithRed:0.88 green:0.60 blue:0.34 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(48, 32, 64, 64)] fill];
        [@"NIGHT\nSESSIONS" drawInRect:CGRectMake(16, 108, 144, 48) withAttributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightBold],
            NSForegroundColorAttributeName: UIColor.whiteColor}];
    }];
}
static void advance(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [(__bridge PagesApp *)observer advance]; });
    CFRunLoopWakeUp(CFRunLoopGetMain());
}
static UICollectionView *albumCollection(UIView *view) {
    if ([view isKindOfClass:UICollectionView.class]) return (UICollectionView *)view;
    for (UIView *child in view.subviews) {
        UICollectionView *collection = albumCollection(child);
        if (collection) return collection;
    }
    return nil;
}

@implementation PagesApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    [UIView setAnimationsEnabled:NO];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLocalReleases];
    SGRegisterPages();
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    NSArray *titles = @[@"First Light", @"Blue Hour", @"Open Water", @"Slow Motion", @"Northern Lights", @"Home Again", @"Afterglow"];
    NSMutableArray *songs = [NSMutableArray array];
    NSURL *coverURL = [SGLocalAudioFolder() URLByAppendingPathComponent:@"fixture-cover.png"];
    HARNESS_CHECK([UIImagePNGRepresentation(cover()) writeToURL:coverURL atomically:YES]);
    SGLocalMusicArtworkReference *art = [[SGLocalMusicArtworkReference alloc] initWithURL:coverURL
        identity:SGLocalMusicFileIdentity(coverURL) format:nil item:0 edited:NO];
    for (NSUInteger i = 0; i < titles.count; ++i) {
        NSMutableDictionary *tags = [@{@"title": titles[i], @"album": @"Night Sessions", @"disc": @1, @"track": @(i + 1)} mutableCopy];
        if (i == 0) [tags addEntriesFromDictionary:SGLocalMusicMetadata((id)[CreditAsset new])[@"tags"]];
        else tags[@"artist"] = @"Mira & The Coast";
        NSString *uri = [NSString stringWithFormat:@"spotify:local:Mira:Night:Song%lu:60", (unsigned long)i];
        SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:[NSString stringWithFormat:@"Sessions/%@.flac", titles[i]]
            metadataURI:uri tags:tags edit:@{} artwork:art];
        if (i < 2) song.playbackURI = uri;
        [songs addObject:song];
    }
    [songs addObject:[[SGLocalMusicSong alloc] initWithName:@"Untitled recording.wav" metadataURI:nil tags:@{} edit:@{} artwork:nil]];
    self.index = [[SGLocalMusicIndex alloc] initWithSongs:songs];
    self.nav = [[UINavigationController alloc] initWithRootViewController:[[SGLocalMusicPage alloc] initWithIndex:self.index kind:@"library" key:nil]];
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge void *)self, advance, CFSTR("com.retrine.localpages.next"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    return YES;
}
- (void)shot:(NSString *)name {
    [self.window layoutIfNeeded];
    NSLog(@"[harness] SHOT %@", name);
}
- (void)advance {
    SGLocalMusicPage *page = (id)self.nav.topViewController;
    switch (self.step++) {
        case 0:
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:0] == 2);
            NSLog(@"[harness] NEXT");
            break;
        case 1: {
            NSIndexPath *artistPath = [NSIndexPath indexPathForRow:1 inSection:0];
            [page tableView:page.tableView didSelectRowAtIndexPath:artistPath];
            [self.nav.view layoutIfNeeded];
            break;
        }
        case 2:
            HARNESS_CHECK([page.title isEqual:@"Mira & The Coast"]);
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:0] == 6);
            HARNESS_CHECK([page numberOfSectionsInTableView:page.tableView] == 2);
            [self shot:@"Artist"];
            break;
        case 3: {
            [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:5 inSection:0]];
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:0] == 7);
            NSIndexPath *shelfPath = [NSIndexPath indexPathForRow:0 inSection:1];
            [page.tableView scrollToRowAtIndexPath:shelfPath atScrollPosition:UITableViewScrollPositionBottom animated:NO];
            [page.tableView layoutIfNeeded];
            UICollectionView *albums = albumCollection([page.tableView cellForRowAtIndexPath:shelfPath]);
            HARNESS_CHECK(albums != nil);
            [albums.delegate collectionView:albums didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
            break;
        }
        case 4: {
            HARNESS_CHECK([page.title isEqual:@"Night Sessions"]);
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:0] == 7);
            NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
            [page.tableView layoutIfNeeded];
            [page.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
            [page.tableView layoutIfNeeded];
            UITableViewCell *cell = [page.tableView cellForRowAtIndexPath:path];
            UIListContentConfiguration *content = (id)cell.contentConfiguration;
            HARNESS_CHECK([content.secondaryText isEqual:@"Mira & The Coast, June, Luna"]);
            HARNESS_CHECK(page.navigationItem.leftBarButtonItem && button(cell.accessoryView, @"More"));
            UIView *header = page.tableView.tableHeaderView;
            HARNESS_CHECK(button(header, @"Add to Library") && button(header, @"Shuffle").enabled);
            [button(header, @"Play") sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(([[played valueForKey:@"title"] isEqual:@[@"First Light", @"Blue Hour"]]));
            HARNESS_CHECK([page tableView:page.tableView contextMenuConfigurationForRowAtIndexPath:path point:CGPointZero] != nil);
            HARNESS_CHECK(content.image != nil);
            [page tableView:page.tableView didEndDisplayingCell:cell forRowAtIndexPath:path];
            [page tableView:page.tableView willDisplayCell:cell forRowAtIndexPath:path];
            HARNESS_CHECK([(UIListContentConfiguration *)cell.contentConfiguration image] != nil);
            UIButton *artists = button(cell.contentView, @"Mira & The Coast, June, Luna");
            HARNESS_CHECK(artists.window && !CGRectIsEmpty(artists.bounds));
            played = nil;
            NSUInteger depth = self.nav.viewControllers.count;
            [artists sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_AWAIT(self.nav.presentedViewController.view.window && !self.nav.presentedViewController.isBeingPresented);
            UITableViewController *sheet = (id)[(UINavigationController *)self.nav.presentedViewController topViewController];
            HARNESS_CHECK(!played && [sheet.tableView numberOfRowsInSection:0] == 3);
            [sheet.tableView.delegate tableView:sheet.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
            HARNESS_AWAIT(!self.nav.presentedViewController);
            HARNESS_CHECK(self.nav.viewControllers.count == depth && self.nav.topViewController == page);
            [page tableView:page.tableView didSelectRowAtIndexPath:path];
            HARNESS_CHECK(played.count == 2);
            SGLocalMusicGroup *album = [self.index albumsForArtist:[self.index artistNamed:@"Mira & The Coast"]].firstObject;
            NSString *uri = album.songs.firstObject.metadataURI;
            HARNESS_CHECK(SGLocalUpdateTrack(uri, @"samples", @[@{@"name":@"Reprise", @"uri":@"spotify:track:0000000000000000000001"}]));
            SGLocalEditSong(page, uri, YES);
            HARNESS_AWAIT(self.nav.presentedViewController.view.window && !self.nav.presentedViewController.isBeingPresented);
            UITableViewController *viewer = (id)[(UINavigationController *)self.nav.presentedViewController topViewController];
            HARNESS_CHECK([viewer.title isEqual:@"Credits & SongDNA"] && viewer.navigationItem.leftBarButtonItem);
            HARNESS_CHECK([viewer.tableView numberOfSections] == 5 && [viewer.tableView numberOfRowsInSection:3] == 1);
            [viewer.tableView.delegate tableView:viewer.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:3]];
            HARNESS_AWAIT(!self.nav.presentedViewController && opened);
            HARNESS_CHECK([opened.absoluteString isEqual:@"spotify:track:0000000000000000000001"]);
            SGLocalEditRelease(page, album);
            HARNESS_AWAIT(self.nav.presentedViewController.view.window && !self.nav.presentedViewController.isBeingPresented);
            UITableViewController *editor = (id)[(UINavigationController *)self.nav.presentedViewController topViewController];
            HARNESS_CHECK([editor.tableView numberOfRowsInSection:2] == 0);
            HARNESS_CHECK(SGLocalUpdateTrack(uri, @"artists", @[@{@"name":@"June", @"uri":@"spotify:artist:0000000000000000000002"}]));
            HARNESS_CHECK([editor.tableView numberOfRowsInSection:2] == 1);
            HARNESS_CHECK(SGLocalUpdateTrack(uri, @"artists", nil));
            HARNESS_CHECK([editor.tableView numberOfRowsInSection:2] == 0);
            [editor.tableView.delegate tableView:editor.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];
            HARNESS_CHECK(!editor.presentedViewController);
            [editor dismissViewControllerAnimated:NO completion:nil];
            HARNESS_AWAIT(!self.nav.presentedViewController);
            [self shot:@"Album"];
            [button(header, @"Search") sendActionsForControlEvents:UIControlEventTouchUpInside];
            UISearchBar *bar = (id)SGFirstView(page.tableView.tableHeaderView, ^BOOL(UIView *view) { return [view isKindOfClass:UISearchBar.class]; });
            HARNESS_CHECK(bar);
            bar.text = @"June";
            [bar.delegate searchBar:bar textDidChange:bar.text];
            HARNESS_CHECK([page.tableView numberOfRowsInSection:0] == 1);
            [button(page.tableView.tableHeaderView, @"Select") sendActionsForControlEvents:UIControlEventTouchUpInside];
            [page tableView:page.tableView didSelectRowAtIndexPath:path];
            HARNESS_CHECK([page tableView:page.tableView cellForRowAtIndexPath:path].accessoryType == UITableViewCellAccessoryCheckmark);
            HARNESS_CHECK(button(page.tableView.tableHeaderView, @"More").menu.children.count == 5);
            break;
        }
        case 5: {
            SGLocalMusicGroup *folder = self.index.folders.lastObject;
            [self.nav pushViewController:[[SGLocalMusicPage alloc] initWithIndex:self.index kind:@"folder" key:folder.key] animated:NO];
            break;
        }
        case 6:
            HARNESS_CHECK([page.title isEqual:@"Sessions"]);
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:0] == 7);
            [UIApplication.sharedApplication sendAction:page.navigationItem.rightBarButtonItem.action
                to:page.navigationItem.rightBarButtonItem.target from:nil forEvent:nil];
            HARNESS_CHECK(imports == 1);
            [self shot:@"Folder"];
            break;
        case 7:
            [self.nav popToRootViewControllerAnimated:NO];
            NSLog(@"[harness] NEXT");
            break;
        case 8:
            [self shot:@"Library"];
            break;
        default:
            NSLog(@"[harness] PASS local pages navigation, first five/See All, album/folder songs, artist action and import entry");
            exit(0);
    }
    if (self.step == 2 || self.step == 4 || self.step == 6) {
        // The runner acknowledges after the navigation transition, without a time-based test assertion.
        NSLog(@"[harness] NEXT");
    }
}
@end

@interface PagesScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation PagesScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    PagesApp *app = (id)UIApplication.sharedApplication.delegate;
    self.window = app.window;
    self.window.windowScene = (UIWindowScene *)scene;
    [self.window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    PagesApp *app = (id)UIApplication.sharedApplication.delegate;
    if (!app.step) [app advance];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(PagesApp.class)); }
}
