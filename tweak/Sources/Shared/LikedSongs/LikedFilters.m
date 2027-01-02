#import "LikedFilters.h"
#import "LikedOptions.h"
#import "LikedSearch.h"
#import "LikedSelection.h"
#import "LikedMarks.h"
#import "FilterScan.h"
#import "FilterChips.h"
#import "Core/SGCore.h"
#import "Core/SGScreenAwake.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"

@interface SGLikedTracks : NSObject
+ (SGTrackMetadata *)searchMetadataIn:(id)page source:(id)source;
@end

@interface SGLikedFilters () <UIAdaptivePresentationControllerDelegate>
@end

@implementation SGLikedFilters {
    __weak UIViewController *_page;
    __weak UICollectionView *_list;
    __weak SGLikedSelection *_selection;
    SGFilterScan *_scan;
    SGFilterChips *_chips;
    __weak UIAlertController *_alert;
    NSObject *_hold;
}
- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list selection:(SGLikedSelection *)selection {
    if (!(self = [super init])) return nil;
    _page = page;
    _list = list;
    _selection = selection;
    _button = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
        style:UIBarButtonItemStylePlain target:nil action:nil];
    _button.accessibilityLabel = SGL(@"liked.filters", @"Custom filters");
    _button.accessibilityIdentifier = @"Retrine.Liked.Filters";
    _chips = [SGFilterChips new];
    __weak typeof(self) weak = self;
    _chips.visibilityChanged = ^(BOOL visible) {
        SGLikedFilters *live = weak;
        if (!live || live->_hasRow == visible) return;
        live->_hasRow = visible;
        if (live.rowChanged) live.rowChanged();
    };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:SGAccountDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged:) name:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
    return self;
}
- (void)dealloc {
    NSObject *hold = _hold;
    if (!hold) return;
    if (NSThread.isMainThread) SGHoldAwake(hold, NO);
    else dispatch_async(dispatch_get_main_queue(), ^{ SGHoldAwake(hold, NO); });
}
- (void)stop {
    SGHoldAwake(_hold, NO);
    _hold = nil;
    [_scan cancel];
    _scan = nil;
    [_alert dismissViewControllerAnimated:NO completion:nil];
    _alert = nil;
}
- (void)accountChanged:(NSNotification *)note {
    [self stop];
    if (_selection.panel.filterName) [_selection.panel dismiss];
}
- (void)background:(NSNotification *)note { [self stop]; }
- (void)defaultsChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self defaultsChanged:note]; });
        return;
    }
    if (![NSUserDefaults.standardUserDefaults boolForKey:SGKeyLikedFilters] ||
        (_scan && ![SGLikedNames() containsObject:_scan.name])) [self stop];
}
- (void)detach {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self stop];
    _chips.visibilityChanged = nil;
    [_chips detach];
}
- (void)update {
    __weak typeof(self) weak = self;
    NSMutableArray *actions = [NSMutableArray array], *menus = [NSMutableArray array], *choices = [NSMutableArray array];
    for (NSString *name in SGLikedNames()) {
        UIAction *open = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *sender) {
            [weak choose:name rescan:NO];
        }];
        UIAction *rename = [UIAction actionWithTitle:SGL(@"liked.filters.rename", @"Rename filter") image:[UIImage systemImageNamed:@"pencil"]
            identifier:nil handler:^(UIAction *sender) { [weak edit:name]; }];
        UIAction *rescan = [UIAction actionWithTitle:SGL(@"liked.filters.rescan", @"Scan again") image:[UIImage systemImageNamed:@"arrow.clockwise"]
            identifier:nil handler:^(UIAction *sender) { [weak choose:name rescan:YES]; }];
        UIAction *remove = [UIAction actionWithTitle:SGL(@"common.remove", @"Remove") image:[UIImage systemImageNamed:@"trash"]
            identifier:nil handler:^(UIAction *sender) {
                SGRemoveLikedFilter(name);
                [weak update];
            }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [menus addObject:[UIMenu menuWithTitle:name children:@[rename, rescan, remove]]];
        [actions addObject:open];
        [choices addObject:open];
    }
    if (actions.count < SGFilterLimit) {
        UIAction *add = [UIAction actionWithTitle:SGL(@"liked.filters.add", @"Add filter") image:[UIImage systemImageNamed:@"plus"]
            identifier:nil handler:^(UIAction *sender) { [weak edit:nil]; }];
        [actions addObject:add];
        [choices addObject:add];
    }
    if (menus.count) [choices addObject:[UIMenu menuWithTitle:SGL(@"liked.filters.manage", @"Manage filters") children:menus]];
    _button.menu = [UIMenu menuWithChildren:choices];
    [_chips attach:_list actions:actions menus:menus];
}
- (void)edit:(NSString *)name {
    __weak typeof(self) weak = self;
    SGEditLikedFilter(_page, name, ^(NSString *saved) {
        [weak update];
        [weak choose:saved rescan:NO];
    });
}
- (void)settings {
    [self stop];
    SGModRow *row = SGLikedFiltersRow();
    UIViewController *settings = row.page();
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    __weak typeof(nav) weak = nav;
    dispatch_block_t refresh = self.settingsClosed;
    settings.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weak dismissViewControllerAnimated:YES completion:refresh]; }]];
    SGPresentDark(nav);
    nav.presentationController.delegate = self;
    [_page presentViewController:nav animated:YES completion:nil];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (self.settingsClosed) self.settingsClosed();
}
- (void)showResults {
    if (!_page.viewIfLoaded.window || _selection.selecting || !_scan) return;
    NSArray *tracks = SGLikedPlaylistURIs(_list, _page, @[]);
    NSArray *matches = [_scan matchesIn:tracks];
    NSMutableDictionary *metadata = [[SGLikedTracks searchMetadataIn:_page source:_list.dataSource] mutableCopy];
    if (_scan.metadata) [metadata addEntriesFromDictionary:_scan.metadata];
    SGTrackSearchResults *panel = [SGTrackSearchResults new];
    panel.filterName = _scan.name;
    panel.selection = _selection;
    _selection.panel = panel;
    [panel setTracks:matches metadata:metadata];
    [panel showOn:_page.view playAlbumTrack:nil];
    _scan = nil;
}
- (void)choose:(NSString *)name rescan:(BOOL)rescan {
    if (!_page.viewIfLoaded.window || _selection.selecting || _selection.panel || _page.presentedViewController) return;
    NSArray *tracks = SGLikedPlaylistURIs(_list, _page, @[]);
    if (!tracks.count) {
        SGPresentInformation(_page, name, SGL(@"liked.search.partial", @"Some songs couldn’t be searched."));
        return;
    }
    [self stop];
    _scan = [[SGFilterScan alloc] initWithName:name];
    __weak typeof(self) weak = self;
    [_scan prepare:tracks rescan:rescan ready:^{ [weak resolve]; }];
}
- (void)resolve {
    if (!_scan.pending.count) { [self showResults]; return; }
    [self scan:nil];
}
- (void)confirm {
    if (!_scan.pending.count) { [self showResults]; return; }
    NSString *service = SGLikedService();
    NSString *recipient = SGLikedServiceName(service);
    NSString *problem = SGLikedServiceProblem(service);
    NSString *message = problem ?: [NSString stringWithFormat:[service isEqual:@"apple"]
        ? SGL(@"liked.filters.local", @"%@ will check %lu songs on this device. Nothing is sent to an AI service.")
        : SGL(@"liked.filters.cloud", @"Send this filter name to %@ with the titles and artists of %lu songs? Your provider may charge for this."),
        recipient, (unsigned long)_scan.pending.count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_scan.name message:message preferredStyle:UIAlertControllerStyleAlert];
    _alert = alert;
    __weak typeof(self) weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel
        handler:^(UIAlertAction *action) { [weak stop]; }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"liked.filters.cached", @"Show saved results") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { [weak showResults]; }]];
    if (problem) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"liked.filters.settings", @"Filter settings") style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) { [weak settings]; }]];
    } else {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"liked.filters.scan", @"Scan songs") style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                if ([recipient isEqual:SGLikedServiceName(service)]) [weak scan:service];
                else [weak confirm];
            }]];
    }
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}
- (void)scan:(NSString *)service {
    if (!_scan || !_page.viewIfLoaded.window) return;
    NSString *message = service ? nil : SGL(@"liked.search.loading", @"Searching…");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_scan.name message:message preferredStyle:UIAlertControllerStyleAlert];
    _alert = alert;
    __weak typeof(self) weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel
        handler:^(UIAlertAction *action) { [weak stop]; }]];
    __weak UIAlertController *progress = alert;
    _scan.progress = ^(NSUInteger count, NSUInteger total) {
        progress.message = [NSString stringWithFormat:SGL(@"liked.filters.progress", @"Checked %lu of %lu songs"), (unsigned long)count, (unsigned long)total];
    };
    __weak SGFilterScan *scan = _scan;
    _scan.finished = ^(NSString *problem) {
        SGLikedFilters *live = weak;
        if (!live || !scan || live->_scan != scan) return;
        SGHoldAwake(live->_hold, NO);
        live->_hold = nil;
        [progress dismissViewControllerAnimated:YES completion:^{
            SGLikedFilters *owner = weak;
            if (!owner || !scan || owner->_scan != scan) return;
            if (service || problem) [owner finished:problem];
            else [owner confirm];
        }];
    };
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:^{
        SGLikedFilters *live = weak;
        if (!live || live->_alert != alert || !live->_page.viewIfLoaded.window || !alert.presentingViewController) return;
        live->_hold = [NSObject new];
        SGHoldAwake(live->_hold, YES);
        if (service) [live->_scan start:service];
        else [live->_scan resolveMetadata:[SGLikedTracks searchMetadataIn:live->_page source:live->_list.dataSource] ready:live->_scan.finished];
    }];
}
- (void)finished:(NSString *)problem {
    if (!_scan) return;
    if (problem) SGPresentInformation(_page, _scan.name, problem);
    [self showResults];
}
@end
