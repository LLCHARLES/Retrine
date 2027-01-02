#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "ArtistHiddenReleases.h"
#import "ArtistHiddenReleasesPage.h"
#import "ArtistReleaseSearch.h"

@interface SGRHiddenReleasesPage () <UISearchBarDelegate>
@end

@implementation SGRHiddenReleasesPage {
    NSString *_artist;
    UISearchBar *_search;
    NSArray<NSArray<NSString *> *> *_rows, *_shown; // artist URI (empty for Following), album URI, title, detail
}

- (instancetype)init {
    return [self initWithArtist:nil];
}

- (instancetype)initWithArtist:(NSString *)artist {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _artist = [artist copy];
    self.title = SGL(@"settings.artist.hidden_releases.title", @"Hidden releases");
    if (_artist) self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    return self;
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _search = [UISearchBar new];
    _search.placeholder = SGL(@"settings.artist.hidden_releases.search.placeholder", @"Search hidden releases");
    SGDressSearchBar(_search);
    _search.delegate = self;
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(hiddenChanged:) name:SGRArtistHiddenReleasesDidChange object:nil];
    if (!_artist) [center addObserver:self selector:@selector(hiddenChanged:) name:SGRFollowingHiddenReleasesDidChange object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)hiddenChanged:(NSNotification *)note {
    [self reload];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    _search.searchTextField.font = SGSearchFont();
    CGFloat height = SGSearchBarHeight(_search);
    if (_search.bounds.size.height != height) {
        CGRect frame = _search.frame;
        frame.size.height = height;
        _search.frame = frame;
        self.tableView.tableHeaderView = _search;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_artist) SGInsetForBars(self.tableView);
}

- (void)reload {
    NSMutableArray<NSArray<NSString *> *> *rows = [NSMutableArray array];
    [SGRArtistHiddenReleases() enumerateKeysAndObjectsUsingBlock:^(NSString *artist, NSDictionary<NSString *, NSArray<NSString *> *> *releases, BOOL *stop) {
        if (self->_artist && ![self->_artist isEqual:artist]) return;
        [releases enumerateKeysAndObjectsUsingBlock:^(NSString *album, NSArray<NSString *> *names, BOOL *stop) {
            [rows addObject:@[artist, album, SGRHiddenReleaseTitle(names[0], album), self->_artist ? @"" : names[1]]];
        }];
    }];
    if (!_artist) [SGRFollowingHiddenReleases() enumerateKeysAndObjectsUsingBlock:^(NSString *album, NSArray<NSString *> *names, BOOL *stop) {
        NSString *source = SGL(@"settings.home.following", @"Following");
        NSString *detail = names[1].length ? [NSString stringWithFormat:@"%@ · %@", source, names[1]] : source;
        [rows addObject:@[@"", album, SGRHiddenReleaseTitle(names[0], album), detail]];
    }];
    [rows sortUsingComparator:^NSComparisonResult(NSArray<NSString *> *a, NSArray<NSString *> *b) {
        NSComparisonResult byArtist = [a[3] localizedCaseInsensitiveCompare:b[3]];
        return byArtist != NSOrderedSame ? byArtist : [a[2] localizedCaseInsensitiveCompare:b[2]];
    }];
    _rows = rows;
    [self filter];
}

- (void)filter {
    NSArray *tokens = SGRReleaseTokens(_search.text);
    _shown = !tokens.count ? _rows : [_rows objectsAtIndexes:[_rows indexesOfObjectsPassingTest:^BOOL(NSArray *row, NSUInteger i, BOOL *stop) {
        return SGRHiddenReleaseMatches(row[2], row[3], tokens);
    }]];
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    [self filter];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    [bar resignFirstResponder];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)_shown.count, 1);
}

static NSString *hiddenReleasesFooter(void) {
    return SGL(@"settings.artist.hidden_releases.footer", @"Touch and hold a release on an artist’s page or its Show all list to hide it there. Swipe one here to show it again.");
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return _artist ? nil : SGSectionFooter(table, hiddenReleasesFooter());
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return _artist ? CGFLOAT_MIN : SGSectionFooterHeight(table, hiddenReleasesFooter());
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (!_shown.count) {
        UITableViewCell *empty = SGDequeueCell(table, @"empty");
        NSString *text = _rows.count ? SGL(@"menu.releases.empty", @"No matching releases found.")
                                     : SGL(@"settings.artist.hidden_releases.empty", @"No hidden releases");
        SGFillCell(empty, text, nil, SGGrey(), nil);
        return empty;
    }
    UITableViewCell *cell = SGDequeueCell(table, @"release");
    NSArray<NSString *> *row = _shown[path.row];
    if (_artist) SGFillActionCell(cell, row[2], SGL(@"settings.artist.hidden_releases.show", @"Show"), NO);
    else SGFillCell(cell, row[2], row[3], nil, nil);
    return cell;
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return !_artist && (NSUInteger)path.row < _shown.count;
}

- (NSString *)tableView:(UITableView *)table titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)path {
    return SGL(@"settings.artist.hidden_releases.show", @"Show");
}

- (void)showRow:(NSIndexPath *)path {
    if ((NSUInteger)path.row >= _shown.count) return;
    NSArray<NSString *> *row = _shown[path.row];
    if (row[0].length) SGRArtistSetReleaseHidden(row[0], row[1], nil, nil, NO);
    else SGRFollowingSetReleaseHidden(row[1], nil, nil, NO);
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style == UITableViewCellEditingStyleDelete) [self showRow:path];
}

- (NSIndexPath *)tableView:(UITableView *)table willSelectRowAtIndexPath:(NSIndexPath *)path {
    return _artist && _shown.count ? path : nil;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_artist) [self showRow:path];
}
@end
