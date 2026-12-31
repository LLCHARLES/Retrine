#import "ArtistReleaseReview.h"
#import "ArtistHiddenReleases.h"
#import "Core/SGCore.h"
#import "Shared/SpotifyMetadata/SGReleaseScan.h"

static NSString *exclusiveLabel(void) {
    return SGL(@"settings.artist.review.exclusive", @"Exclusive");
}

@interface SGRReviewTracks : UITableViewController
@property (nonatomic, copy) NSArray<SGScanSong *> *tracks;
@property (nonatomic, copy) NSSet *exclusive;
@property (nonatomic, copy) NSString *artist;
@end

@implementation SGRReviewTracks
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _tracks.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"song"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"song"];
    SGScanSong *song = _tracks[path.row];
    NSUInteger seconds = song.milliseconds / 1000;
    NSMutableArray *details = [NSMutableArray array];
    if ([_exclusive containsObject:song]) [details addObject:exclusiveLabel()];
    if (song.credited && _artist.length) [details addObject:_artist];
    [details addObject:[NSString stringWithFormat:@"%lu:%02lu", (unsigned long)seconds / 60, (unsigned long)seconds % 60]];
    [details addObject:song.recording];
    cell.textLabel.text = song.title;
    cell.textLabel.numberOfLines = cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.text = [details componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = [_exclusive containsObject:song] ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}
@end

@interface SGRReviewCell : UITableViewCell
@property (nonatomic, strong) SGRReleaseCover *cover;
@property (nonatomic, strong) UIImageView *check;
@property (nonatomic, strong) UILabel *title, *details;
- (void)markChecked:(BOOL)checked;
@end

@implementation SGRReviewCell
- (void)markChecked:(BOOL)checked {
    _check.image = [UIImage systemImageNamed:checked ? @"checkmark.circle.fill" : @"circle"];
    self.accessibilityTraits = UIAccessibilityTraitButton | (checked ? UIAccessibilityTraitSelected : 0);
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    _cover = [SGRReleaseCover new];
    _cover.layer.cornerRadius = 5;
    _cover.clipsToBounds = YES;
    _cover.backgroundColor = UIColor.tertiarySystemFillColor;
    _title = [UILabel new];
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _title.numberOfLines = 2;
    _details = [UILabel new];
    _details.numberOfLines = 0;
    _details.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _details.textColor = UIColor.secondaryLabelColor;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[_title, _details]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 3;
    _check = [UIImageView new];
    _check.contentMode = UIViewContentModeScaleAspectFit;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_check, _cover, text]];
    row.spacing = 10;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:row];
    UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_check.widthAnchor constraintEqualToConstant:22], [_check.heightAnchor constraintEqualToAnchor:_check.widthAnchor],
        [_cover.widthAnchor constraintEqualToConstant:48], [_cover.heightAnchor constraintEqualToAnchor:_cover.widthAnchor],
        [row.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:margins.topAnchor], [row.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor]
    ]];
    return self;
}
@end

@interface SGRArtistReleaseReview () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation SGRArtistReleaseReview {
    NSString *_artist, *_name;
    NSDictionary *_types;
    NSArray<SGSpotifyRelease *> *_items, *_retained;
    NSSet *_hidden;
    BOOL (^_current)(void);
    SGReleaseScan *_scan;
    SGScanResult *_result;
    UISegmentedControl *_tabs;
    UITableView *_list;
    UILabel *_status;
    UIButton *_more, *_retry, *_all, *_none, *_hide;
    NSMutableSet *_selection, *_edited, *_manual;
    NSMutableSet *_candidates, *_ordinary;
    BOOL _reading;
}

static NSSet *hiddenReleases(NSString *artist) {
    return [NSSet setWithArray:SGRArtistHiddenReleases()[artist].allKeys ?: @[]];
}

- (instancetype)initWithArtist:(NSString *)artist name:(NSString *)name releases:(NSArray *)items
                         types:(NSDictionary *)types current:(BOOL (^)(void))current {
    if (!(self = [super init])) return nil;
    _artist = artist;
    _name = name;
    _types = types;
    _items = [items copy];
    _current = current;
    _hidden = hiddenReleases(artist);
    _scan = [[SGReleaseScan alloc] initWithArtist:artist releases:items hidden:_hidden];
    _selection = [NSMutableSet set];
    _edited = [NSMutableSet set];
    _manual = [NSMutableSet set];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hiddenChanged:)
        name:SGRArtistHiddenReleasesDidChange object:nil];
    return self;
}
- (void)dealloc { [_scan cancel]; }
- (void)close {
    if (!_scan) return;
    [_scan cancel];
    _scan = nil;
    [self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:nil];
}
- (void)hiddenChanged:(NSNotification *)note {
    if (![_hidden isEqual:hiddenReleases(_artist)]) [self close];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.navigationController.isBeingDismissed) [_scan cancel];
}
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.numberOfLines = 2;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    _tabs = [[UISegmentedControl alloc] initWithItems:@[SGL(@"settings.artist.review.duplicates", @"Duplicates"),
        SGL(@"settings.pixie.category.compilations", @"Compilations")]];
    _tabs.selectedSegmentIndex = 0;
    [_tabs addTarget:self action:@selector(changeTab) forControlEvents:UIControlEventValueChanged];
    _status = [UILabel new];
    _status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _status.textColor = UIColor.secondaryLabelColor;
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 0;
    _more = [self button:SGL(@"settings.whatsnew.continue", @"Continue") action:@selector(readMore)];
    _retry = [self button:SGL(@"radio.retry", @"Retry") action:@selector(retry)];
    UIStackView *requests = [[UIStackView alloc] initWithArrangedSubviews:@[_retry, _more]];
    requests.distribution = UIStackViewDistributionFillEqually;
    _list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _list.delegate = self;
    _list.dataSource = self;
    [_list registerClass:SGRReviewCell.class forCellReuseIdentifier:@"release"];
    _all = [self button:nil action:@selector(selectAll)];
    _none = [self button:SGL(@"liked.none", @"Deselect All") action:@selector(deselectAll)];
    _hide = [self button:SGL(@"settings.artist.hidden_releases.hide.selected", @"Hide selected") action:@selector(confirmHide)];
    _hide.tintColor = UIColor.systemRedColor;
    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[_all, _none, _hide]];
    actions.distribution = UIStackViewDistributionFillEqually;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_tabs, _status, requests, _list, actions]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor], [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];
    [self readMore];
}
- (void)readMore { [self read:NO]; }
- (void)retry { [self read:YES]; }
- (void)read:(BOOL)retry {
    if (_reading || !_scan) return;
    _reading = YES;
    [self updateProgress:0];
    [self refresh];
    __weak typeof(self) weakSelf = self;
    [_scan readNextRetrying:retry progress:^(NSUInteger requests) {
        [weakSelf updateProgress:requests];
    } finished:^(SGScanResult *result) {
        [weakSelf showResult:result];
    }];
}
- (void)updateProgress:(NSUInteger)requests {
    _status.text = [NSString stringWithFormat:SGL(@"settings.artist.review.progress", @"Scanning… Requests completed: %lu"),
        (unsigned long)requests];
}
- (void)showResult:(SGScanResult *)result {
    if (!_current()) { [self close]; return; }
    _reading = NO;
    _result = result;
    _candidates = [NSMutableSet set];
    _ordinary = [NSMutableSet set];
    NSMutableSet *keepers = [NSMutableSet set];
    [_selection intersectSet:_edited];
    NSMutableSet *unlisted = [_selection mutableCopy];
    for (SGScanGroup *group in result.groups) {
        [keepers addObject:group.members.firstObject.uri];
        for (SGSpotifyRelease *item in group.members) {
            [unlisted removeObject:item.uri];
            if (item == group.members.firstObject) continue;
            [_candidates addObject:item.uri];
            if (!group.similar && ![_edited containsObject:item.uri])
                [_selection addObject:item.uri];
        }
    }
    [_candidates minusSet:keepers];
    [_selection minusSet:keepers];
    [_selection unionSet:_manual];
    for (SGSpotifyRelease *item in result.compilations) {
        [unlisted removeObject:item.uri];
        NSSet *exclusive = result.exclusive[item.uri];
        if (exclusive && !exclusive.count && ![keepers containsObject:item.uri]) [_ordinary addObject:item.uri];
    }
    NSMutableArray *retained = [NSMutableArray array];
    for (SGSpotifyRelease *item in _items) if ([unlisted containsObject:item.uri]) [retained addObject:item];
    _retained = retained;
    [self refresh];
}
- (void)changeTab {
    [self refresh];
    [_list setContentOffset:CGPointZero animated:NO];
}
- (void)refresh {
    BOOL compilations = _tabs.selectedSegmentIndex == 1;
    if (!_reading) {
        NSMutableArray *lines = [NSMutableArray array];
        if (_result.limited) [lines addObject:SGL(@"settings.artist.review.limited", @"Too many requests. Try again later.")];
        if (_result.unchecked) [lines addObject:[NSString stringWithFormat:
            SGL(@"settings.artist.review.unchecked", @"Couldn’t check: %lu"), (unsigned long)_result.unchecked]];
        if (_result.remaining) [lines addObject:[NSString stringWithFormat:
            SGL(@"settings.artist.review.remaining", @"Left to scan: %lu"), (unsigned long)_result.remaining]];
        if (!(compilations ? _result.compilations.count : _result.groups.count + _retained.count))
            [lines addObject:SGL(@"settings.artist.review.empty", @"No results so far")];
        _status.text = [lines componentsJoinedByString:@" · "];
    }
    _more.hidden = _reading || !_result.remaining;
    _retry.hidden = _reading || !_result.retryable;
    _more.superview.hidden = _more.hidden && _retry.hidden;
    [_all setTitle:compilations ? SGL(@"settings.artist.review.ordinary", @"Select without exclusives") :
        SGL(@"liked.all", @"Select All") forState:UIControlStateNormal];
    _all.enabled = compilations ? _ordinary.count > 0 : _candidates.count > 0;
    [self updateCount];
    [_list reloadData];
}
- (void)updateCount {
    _none.enabled = _selection.count > 0;
    _hide.enabled = !_reading && _none.enabled;
    self.title = _selection.count == 1 ? SGL(@"settings.artist.hidden_releases.selected_one", @"1 release selected") :
        [NSString stringWithFormat:SGL(@"settings.pixie.artist.selected_releases", @"%lu releases selected"), (unsigned long)_selection.count];
}
- (void)selectionChanged {
    [self updateCount];
    for (NSIndexPath *path in _list.indexPathsForVisibleRows) {
        SGRReviewCell *cell = (id)[_list cellForRowAtIndexPath:path];
        [cell markChecked:[_selection containsObject:[self releaseAt:path].uri]];
    }
}
- (void)selectAll {
    NSSet *add = _tabs.selectedSegmentIndex ? _ordinary : _candidates;
    [_selection unionSet:add];
    [_edited unionSet:add];
    [self selectionChanged];
}
- (void)deselectAll {
    [_edited addObjectsFromArray:_types.allKeys];
    [_manual removeAllObjects];
    [_selection removeAllObjects];
    [self selectionChanged];
}
- (void)confirmHide {
    if (_reading || !_selection.count || !_scan) return;
    NSMutableDictionary *titles = [NSMutableDictionary dictionary];
    for (SGSpotifyRelease *item in _items) if ([_selection containsObject:item.uri]) titles[item.uri] = item.title;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title
        message:SGL(@"settings.artist.hidden_releases.hide.message", @"Only on this artist’s page and its Show all list. Bring it back in Screens › Artists › Hidden releases.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:_hide.currentTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (self->_scan && self->_current() && [self->_hidden isEqual:hiddenReleases(self->_artist)])
            SGRArtistSetReleasesHidden(self->_artist, titles, self->_name, YES);
        [self close];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return _tabs.selectedSegmentIndex ? 1 : _result.groups.count + (_retained.count > 0);
}
- (NSArray *)itemsInSection:(NSInteger)section {
    if (_tabs.selectedSegmentIndex) return _result.compilations;
    return section == _result.groups.count ? _retained : _result.groups[section].members;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return [self itemsInSection:section].count;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (_tabs.selectedSegmentIndex) return _name;
    if (section == _result.groups.count) return SGL(@"settings.pixie.selection.selected", @"Selected");
    return _result.groups[section].similar ? SGL(@"settings.artist.review.similar", @"Similar · check versions") :
        SGL(@"settings.artist.review.same", @"Same recordings");
}
- (SGSpotifyRelease *)releaseAt:(NSIndexPath *)path {
    return [self itemsInSection:path.section][path.row];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRReviewCell *cell = [table dequeueReusableCellWithIdentifier:@"release" forIndexPath:path];
    SGSpotifyRelease *item = [self releaseAt:path];
    NSString *uri = item.uri;
    NSArray *songs = _result.songs[uri];
    cell.title.text = item.title;
    [cell.cover load:item.image];
    cell.accessoryType = songs ? UITableViewCellAccessoryDetailButton : UITableViewCellAccessoryNone;
    [cell markChecked:[_selection containsObject:uri]];
    NSMutableArray *info = [NSMutableArray arrayWithObject:_types[uri]];
    if (item.date.length) [info addObject:item.date];
    if (songs) [info addObject:[NSString stringWithFormat:@"%@: %lu", SGL(@"settings.album.tracks.header", @"Tracks"), (unsigned long)songs.count]];
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[info componentsJoinedByString:@" · "]];
    if (!_tabs.selectedSegmentIndex) {
        if (!path.row && path.section < _result.groups.count)
            [lines insertObject:SGL(@"settings.environment.leftovers.action.keep", @"Keep") atIndex:0];
    } else {
        NSSet *exclusive = _result.exclusive[uri];
        [lines addObject:!exclusive ? SGL(@"settings.artist.review.unknown", @"Exclusivity unknown") :
            exclusive.count ? [NSString stringWithFormat:@"%@: %lu", exclusiveLabel(), (unsigned long)exclusive.count] :
            SGL(@"settings.artist.review.none", @"No exclusive songs")];
        NSMutableArray *preview = [NSMutableArray array];
        for (SGScanSong *song in songs) {
            if (!song.credited) continue;
            if (preview.count == 3) { [preview addObject:@"…"]; break; }
            [preview addObject:[exclusive containsObject:song] ? [@"★ " stringByAppendingString:song.title] : song.title];
        }
        if (preview.count) [lines addObject:[preview componentsJoinedByString:@" · "]];
    }
    cell.details.text = [lines componentsJoinedByString:@"\n"];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *uri = [self releaseAt:path].uri;
    if ([_selection containsObject:uri]) {
        [_selection removeObject:uri];
        [_manual removeObject:uri];
    } else {
        [_selection addObject:uri];
        [_manual addObject:uri];
    }
    [_edited addObject:uri];
    [table deselectRowAtIndexPath:path animated:NO];
    [self selectionChanged];
}
- (void)tableView:(UITableView *)table accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)path {
    SGSpotifyRelease *item = [self releaseAt:path];
    SGRReviewTracks *page = [[SGRReviewTracks alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = item.title;
    page.tracks = _result.songs[item.uri];
    page.exclusive = _result.exclusive[item.uri];
    page.artist = _name;
    [self.navigationController pushViewController:page animated:YES];
}
@end
