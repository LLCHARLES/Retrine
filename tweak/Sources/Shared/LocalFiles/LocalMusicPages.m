#import "LocalMusicPages.h"
#import "LocalMusicStore.h"
#import "LocalFiles.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "LocalMusicShelf.h"
#import "LocalMusicPlayback.h"
#import "LocalReleaseStore.h"
#import "LocalReleaseEditor.h"
#import "LocalAudioImport.h"
#import "Shared/Navigation/Links.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/SpotifyControls/SGCollectionState.h"

@protocol SGLocalCollection <NSObject>
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(id<SGRCollectionState>, NSError *))completion;
- (void)cancel;
@end

static UIButton *symbolButton(NSString *symbol, NSString *label, dispatch_block_t run) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityLabel = label;
    button.tintColor = UIColor.whiteColor;
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    if (run) [button addAction:[UIAction actionWithHandler:^(UIAction *action) { run(); }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static UIAction *option(NSString *title, NSString *symbol, dispatch_block_t run) {
    return [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *action) { run(); }];
}

static NSArray *playable(NSArray *songs) {
    return [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGLocalMusicSong *song, NSDictionary *bindings) {
        return song.playbackURI.length > 0;
    }]];
}

static void showHint(UIViewController *host) {
    SGPresentInformation(host, SGL(@"local.release.unverified", @"Not yet verified"),
        SGL(@"settings.localmusic.verify_songs", @"To play unverified songs here, first play them once in Spotify's Local Files. Spoof Premium alone does not verify them."));
}

static NSString *likeTitle(BOOL liked) {
    return liked ? SGL(@"liked.remove", @"Remove from Liked Songs") : SGL(@"album.search.like", @"Add to Liked Songs");
}

static NSString *unknown(void) { return SGL(@"settings.localmusic.unknown", @"Unknown"); }
static NSString *groupTitle(SGLocalMusicGroup *group, NSString *kind) {
    if (group.name.length) return group.name;
    return [kind isEqual:@"folder"] ? SGL(@"settings.localmusic.documents", @"Documents") : unknown();
}
static UIColor *coverColour(UIImage *image) {
    if (!image.CGImage) return [UIColor colorWithWhite:0.16 alpha:1];
    enum { side = 32 };
    uint8_t pixels[side * side][4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, 8, side * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return [UIColor colorWithWhite:0.16 alpha:1];
    CGContextDrawImage(context, CGRectMake(0, 0, side, side), image.CGImage);
    CGContextRelease(context);
    NSUInteger bins[512] = {0}, best = 0;
    for (NSUInteger i = 0; i < side * side; ++i) {
        NSUInteger bin = (pixels[i][0] >> 5) * 64 + (pixels[i][1] >> 5) * 8 + (pixels[i][2] >> 5);
        if (++bins[bin] > bins[best]) best = bin;
    }
    return [UIColor colorWithRed:(best / 64 + 0.5) / 10 green:((best / 8) % 8 + 0.5) / 10 blue:(best % 8 + 0.5) / 10 alpha:1];
}

@interface SGLocalMusicRowCell : UITableViewCell
@property (nonatomic, strong) NSOperation *artworkRequest;
@property (nonatomic, strong) id<SGLocalCollection> watch;
@property (nonatomic, strong) UIButton *artistButton;
@end
@implementation SGLocalMusicRowCell
- (void)dealloc { if ([_watch respondsToSelector:@selector(cancel)]) [_watch cancel]; }
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.artworkRequest cancel];
    self.artworkRequest = nil;
    if ([_watch respondsToSelector:@selector(cancel)]) [_watch cancel];
    self.watch = nil;
    [self.artistButton removeFromSuperview];
    self.artistButton = nil;
    self.accessoryView = nil;
}
@end

@interface SGLocalMusicPage () <UISearchBarDelegate>
@end

@implementation SGLocalMusicPage {
    SGLocalMusicIndex *_index;
    BOOL _live, _allSongs;
    NSString *_kind;
    NSArray *_key;
    NSInteger _category;
    id _observer;
    UIStackView *_header;
    UIImageView *_artwork;
    UILabel *_initial;
    NSUInteger _artGeneration, _coverGeneration;
    NSOperation *_headerArtworkRequest;
    CAGradientLayer *_wash;
    UISearchBar *_search;
    NSMutableSet *_selected;
    NSArray *_ordered, *_filtered, *_libraryAlbums;
    BOOL _reordering;
    NSMutableSet *_liked;
    UIButton *_batch;
}
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray<NSString *> *)key {
    if (!(self = [super initWithStyle:[kind isEqual:@"album"] ? UITableViewStylePlain : UITableViewStyleInsetGrouped])) return nil;
    _index = index;
    _live = index == nil;
    _kind = [kind copy];
    _key = [key copy];
    _liked = [NSMutableSet set];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    [self.tableView registerClass:SGLocalMusicRowCell.class forCellReuseIdentifier:@"row"];
    [self.tableView registerClass:SGLocalMusicShelf.class forCellReuseIdentifier:@"shelf"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:SGL(@"settings.localmusic.add", @"Add Files") style:UIBarButtonItemStylePlain
        target:self action:@selector(addFiles)];
    if (_live) {
        __weak typeof(self) weakSelf = self;
        _observer = [NSNotificationCenter.defaultCenter addObserverForName:SGLocalMusicIndexDidChangeNotification
            object:SGLocalMusicStore.sharedStore queue:nil usingBlock:^(NSNotification *note) {
                SGLocalMusicPage *page = weakSelf;
                if (!page) return;
                page->_index = SGLocalMusicStore.sharedStore.index;
                [page rebuild];
            }];
        _index = SGLocalMusicStore.sharedStore.index;
    }
    [self rebuild];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL root = self.navigationController.viewControllers.firstObject == self;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:root ? @"xmark" : @"chevron.backward"]
        style:UIBarButtonItemStylePlain target:self action:@selector(leave)];
    self.navigationItem.leftBarButtonItem.accessibilityLabel = root ? SGL(@"common.close", @"Close") : SGL(@"menu.dropdown.back", @"Back");
    if (_live) [SGLocalMusicStore.sharedStore reload];
}
- (void)leave {
    if (self.navigationController.viewControllers.firstObject == self) [self dismissViewControllerAnimated:YES completion:nil];
    else [self.navigationController popViewControllerAnimated:YES];
}
- (void)dealloc {
    if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer];
}
- (void)addFiles { SGLocalAudioPresentPicker(self); }
- (NSArray<SGLocalMusicGroup *> *)groups {
    NSString *kind = [_kind isEqual:@"library"] ? @[@"artist", @"album", @"folder"][_category] : _kind;
    if ([kind isEqual:@"album"] && [_kind isEqual:@"library"]) return _libraryAlbums;
    return [kind isEqual:@"artist"] ? _index.artists : [kind isEqual:@"album"] ? _index.albums : _index.folders;
}
- (SGLocalMusicGroup *)group {
    for (SGLocalMusicGroup *group in [self groups]) if ([group.key isEqual:_key]) return group;
    return nil;
}
- (BOOL)showsAlbum:(SGLocalMusicGroup *)album {
    return [_kind isEqual:@"album"] && [_key isEqual:album.key];
}
- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style {
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    return label;
}
- (void)rebuild {
    ++_artGeneration;
    [_headerArtworkRequest cancel];
    SGLocalMusicGroup *group = [self group];
    BOOL library = [_kind isEqual:@"library"];
    BOOL album = [_kind isEqual:@"album"];
    if (library) {
        NSMutableArray *saved = [NSMutableArray array], *others = [NSMutableArray array];
        for (SGLocalMusicGroup *item in _index.albums)
            [([SGLocalRelease(item.releaseID)[@"saved"] boolValue] ? saved : others) addObject:item];
        _libraryAlbums = [saved arrayByAddingObjectsFromArray:others];
    }
    if (!_reordering) _ordered = group.songs;
    [self filter];
    if (_selected) [_selected intersectSet:[NSSet setWithArray:[_ordered valueForKey:@"name"] ?: @[]]];
    if (album) {
        self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        self.tableView.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
        self.navigationItem.rightBarButtonItem = nil;
    }
    self.title = library ? SGL(@"settings.localmusic.library", @"Local Library") : groupTitle(group, _kind);
    _header = [[UIStackView alloc] init];
    _header.axis = UILayoutConstraintAxisVertical;
    _header.spacing = 16;
    _header.layoutMargins = UIEdgeInsetsMake(24, 20, 24, 20);
    _header.layoutMarginsRelativeArrangement = YES;
    _header.layer.cornerRadius = album ? 0 : 20;
    _header.clipsToBounds = YES;
    _header.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1];
    if (album) {
        _header.backgroundColor = UIColor.clearColor;
        _wash = [CAGradientLayer layer];
        [_header.layer insertSublayer:_wash atIndex:0];
    }
    if (!library) {
        UIView *art = [UIView new];
        if (album) {
            [art.heightAnchor constraintEqualToAnchor:art.widthAnchor multiplier:0.68].active = YES;
            [art addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(coverTapped)]];
            art.isAccessibilityElement = YES;
            art.accessibilityTraits = UIAccessibilityTraitButton;
            art.accessibilityLabel = SGL(@"settings.album.cover.header", @"Cover");
        } else [art.heightAnchor constraintEqualToConstant:200].active = YES;
        _artwork = [UIImageView new];
        _artwork.contentMode = album ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
        _artwork.clipsToBounds = YES;
        _artwork.translatesAutoresizingMaskIntoConstraints = NO;
        [art addSubview:_artwork];
        _initial = [self label:self.title.length ? [self.title substringWithRange:[self.title rangeOfComposedCharacterSequenceAtIndex:0]] : @"" style:UIFontTextStyleLargeTitle];
        _initial.font = [UIFont systemFontOfSize:72 weight:UIFontWeightBold];
        _initial.textAlignment = NSTextAlignmentCenter;
        _initial.translatesAutoresizingMaskIntoConstraints = NO;
        [art addSubview:_initial];
        [NSLayoutConstraint activateConstraints:@[
            [_artwork.topAnchor constraintEqualToAnchor:art.topAnchor], [_artwork.bottomAnchor constraintEqualToAnchor:art.bottomAnchor],
            [_artwork.centerXAnchor constraintEqualToAnchor:art.centerXAnchor],
            [_artwork.widthAnchor constraintEqualToAnchor:album ? art.heightAnchor : art.widthAnchor],
            [_initial.centerXAnchor constraintEqualToAnchor:art.centerXAnchor], [_initial.centerYAnchor constraintEqualToAnchor:art.centerYAnchor],
        ]];
        [_header addArrangedSubview:art];
        [self showCover:nil generation:_artGeneration];
        NSUInteger generation = _artGeneration;
        __weak typeof(self) weakSelf = self;
        _headerArtworkRequest = [SGLocalMusicArtworkCache.sharedCache load:group.artwork
            pixelSize:(NSUInteger)ceil(MAX(200, self.tableView.bounds.size.width * 0.68) * self.traitCollection.displayScale) completion:^(UIImage *image) {
                [weakSelf showCover:image generation:generation];
            }];
    }
    [_header addArrangedSubview:[self label:self.title style:UIFontTextStyleLargeTitle]];
    NSArray *ready = playable(group.songs);
    if (album && group) [self releaseHeader:group playable:ready];
    else if (!SGLocalMusicPlaybackAvailable()) {
        UILabel *notice = [self label:SGL(@"settings.localmusic.browse", @"Browse only. Playback and queueing are not verified for these files in this Spotify version.") style:UIFontTextStyleFootnote];
        notice.textColor = [UIColor colorWithWhite:1 alpha:0.75];
        [_header addArrangedSubview:notice];
    } else if (!library && SGLocalMusicCanPlaySongs(ready)) {
        __weak typeof(self) weakSelf = self;
        UIButton *play = [UIButton buttonWithType:UIButtonTypeSystem];
        [play setTitle:SGL(@"settings.localmusic.play", @"Play") forState:UIControlStateNormal];
        [play addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf playSongs:ready shuffle:NO]; }]
            forControlEvents:UIControlEventTouchUpInside];
        UIButton *shuffle = [UIButton buttonWithType:UIButtonTypeSystem];
        [shuffle setTitle:SGL(@"settings.localmusic.shuffle", @"Shuffle") forState:UIControlStateNormal];
        [shuffle addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf playSongs:ready shuffle:YES]; }]
            forControlEvents:UIControlEventTouchUpInside];
        UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[play, shuffle]];
        buttons.distribution = UIStackViewDistributionFillEqually;
        [buttons.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [_header addArrangedSubview:buttons];
    }
    if (library) {
        UISegmentedControl *tabs = [[UISegmentedControl alloc] initWithItems:@[
            SGL(@"settings.localmusic.artists", @"Artists"), SGL(@"settings.localmusic.albums", @"Albums"), SGL(@"settings.localmusic.folders", @"Folders")]];
        tabs.selectedSegmentIndex = _category;
        [tabs addTarget:self action:@selector(categoryChanged:) forControlEvents:UIControlEventValueChanged];
        [_header addArrangedSubview:tabs];
    }
    self.tableView.tableHeaderView = _header;
    [self fitHeader];
    [self.tableView reloadData];
}
- (void)coverTapped { SGLocalShowCover(self, self.group, _artwork.image); }
- (void)filter {
    NSString *query = _search.text;
    _filtered = !query.length ? _ordered : [_ordered filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(SGLocalMusicSong *song, NSDictionary *bindings) {
            return SGLocalSongMatches(song, query);
        }]];
}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    [self filter];
    [self.tableView reloadData];
}
- (void)toggleSearch {
    if (_search) _search = nil;
    else {
        _search = [UISearchBar new];
        _search.delegate = self;
        _search.searchBarStyle = UISearchBarStyleMinimal;
    }
    [self rebuild];
    [_search becomeFirstResponder];
}
- (void)toggleSelection {
    _selected = _selected ? nil : [NSMutableSet set];
    _search = nil;
    [self rebuild];
}
- (void)toggleOrder {
    _reordering = !_reordering;
    _search = nil;
    [self.tableView setEditing:_reordering animated:NO];
    if (!_reordering) {
        if (!SGLocalUpdateRelease(self.group, @"order", [_ordered valueForKey:@"name"])) [self failed];
    }
    [self rebuild];
}
- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path {
    return _reordering && (NSUInteger)path.row < _ordered.count;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return NO; }
- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSMutableArray *songs = [_ordered mutableCopy];
    id song = songs[from.row];
    [songs removeObjectAtIndex:from.row];
    [songs insertObject:song atIndex:to.row];
    _ordered = _filtered = songs;
}
- (void)releaseHeader:(SGLocalMusicGroup *)album playable:(NSArray *)ready {
    __weak typeof(self) weak = self;
    NSDictionary *release = SGLocalRelease(album.releaseID);
    UIButton *artist = [UIButton buttonWithType:UIButtonTypeSystem];
    [artist setTitle:album.artist.length ? album.artist : SGL(@"settings.localmusic.artists", @"Artists") forState:UIControlStateNormal];
    artist.titleLabel.numberOfLines = 0;
    artist.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    artist.tintColor = UIColor.whiteColor;
    artist.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    [artist addAction:[UIAction actionWithHandler:^(UIAction *action) { SGLocalShowArtists(weak, album, nil); }] forControlEvents:UIControlEventTouchUpInside];
    [_header addArrangedSubview:artist];
    NSString *type = SGLocalTypeLabel(album.releaseType), *date = album.releaseDate;
    NSString *detail = date.length ? [NSString stringWithFormat:@"%@ • %@", type, [date substringToIndex:4]] : type;
    [_header addArrangedSubview:[self label:detail style:UIFontTextStyleSubheadline]];
    if ([release[@"description"] length]) [_header addArrangedSubview:[self label:release[@"description"] style:UIFontTextStyleBody]];
    NSUInteger seconds = 0;
    for (SGLocalMusicSong *song in album.songs) seconds += song.seconds;
    NSDateComponentsFormatter *time = [NSDateComponentsFormatter new];
    time.unitsStyle = NSDateComponentsFormatterUnitsStyleShort;
    time.allowedUnits = NSCalendarUnitMinute | NSCalendarUnitSecond;
    NSString *count = [NSString stringWithFormat:SGL(@"playlist.liked.songs", @"%lu songs"), (unsigned long)album.songs.count];
    NSString *length = [NSString stringWithFormat:@"%@ • %@", count, [time stringFromTimeInterval:seconds] ?: @"0:00"];
    if (date.length == 10) length = [NSString stringWithFormat:@"%@ • %@", date, length];
    UILabel *info = [self label:length style:UIFontTextStyleFootnote];
    info.textColor = UIColor.lightGrayColor;
    [_header addArrangedSubview:info];
    UIStackView *actions = [UIStackView new];
    actions.distribution = UIStackViewDistributionFillEqually;
    [actions.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
    [_header addArrangedSubview:actions];
    if (_selected || _reordering) {
        UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
        [done setTitle:SGL(@"common.done", @"Done") forState:UIControlStateNormal];
        [done addTarget:self action:_selected ? @selector(toggleSelection) : @selector(toggleOrder) forControlEvents:UIControlEventTouchUpInside];
        [actions addArrangedSubview:done];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
            target:self action:_selected ? @selector(toggleSelection) : @selector(toggleOrder)];
        if (_selected) {
            _batch = symbolButton(@"ellipsis.circle", SGL(@"menu.more", @"More"), nil);
            _batch.showsMenuAsPrimaryAction = YES;
            [actions addArrangedSubview:_batch];
            [self refreshBatch];
        }
        return;
    }
    BOOL saved = [release[@"saved"] boolValue];
    UIButton *save = symbolButton(saved ? @"checkmark.circle.fill" : @"plus.circle",
        saved ? SGL(@"common.remove", @"Remove") : SGL(@"player.skin.add_to_library", @"Add to Library"), ^{
        if (!SGLocalUpdateRelease(album, @"saved", @(!saved))) [weak failed];
        else [weak rebuild];
    });
    if (saved) save.tintColor = UIColor.systemGreenColor;
    UIButton *search = symbolButton(@"magnifyingglass", SGL(@"settings.keyboard.find", @"Search"), ^{ [weak toggleSearch]; });
    UIButton *select = symbolButton(@"checklist", SGL(@"settings.pixie.library.select", @"Select"), ^{ [weak toggleSelection]; });
    UIButton *more = symbolButton(@"ellipsis", SGL(@"menu.more", @"More"), nil);
    more.showsMenuAsPrimaryAction = YES;
    more.menu = [UIMenu menuWithChildren:@[
        option(SGL(@"settings.artist.disc.edit", @"Edit release"), @"pencil", ^{ SGLocalEditRelease(weak, album); }),
        option(SGL(@"settings.album.cover.header", @"Cover"), @"photo", ^{ [weak coverTapped]; }),
        option(SGL(@"settings.artist.disc.reorder", @"Reorder"), @"line.3.horizontal", ^{ [weak toggleOrder]; })
    ]];
    UIButton *shuffle = symbolButton(@"shuffle", SGL(@"settings.localmusic.shuffle", @"Shuffle"), ^{ [weak playSongs:ready shuffle:YES]; });
    UIButton *play = symbolButton(@"play.circle.fill", SGL(@"settings.localmusic.play", @"Play"), ^{ [weak playSongs:ready shuffle:NO]; });
    [play setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44] forImageInState:UIControlStateNormal];
    play.tintColor = UIColor.systemGreenColor;
    play.enabled = shuffle.enabled = SGLocalMusicCanPlaySongs(ready);
    for (UIButton *button in @[save, search, select, more, shuffle, play]) [actions addArrangedSubview:button];
    if (_search) [_header addArrangedSubview:_search];
}
- (void)refreshBatch {
    NSMutableArray *chosen = [NSMutableArray array];
    for (SGLocalMusicSong *song in _ordered) if ([_selected containsObject:song.name]) [chosen addObject:song];
    BOOL all = chosen.count == _ordered.count;
    __weak typeof(self) weak = self;
    UIAction *toggle = option(all ? SGL(@"liked.none", @"Deselect All") : SGL(@"liked.all", @"Select All"), @"checkmark.circle", ^{
        [weak selectAllSongs:!all];
    });
    NSArray *options = chosen.count ? [self songMenu:chosen batch:YES].children : @[];
    _batch.menu = [UIMenu menuWithChildren:[@[toggle] arrayByAddingObjectsFromArray:options]];
    [_batch setTitle:[NSString stringWithFormat:@"  %lu", (unsigned long)chosen.count] forState:UIControlStateNormal];
    [self.tableView reloadData];
}
- (void)selectAllSongs:(BOOL)all {
    [_selected removeAllObjects];
    if (all) [_selected addObjectsFromArray:[_ordered valueForKey:@"name"]];
    [self refreshBatch];
}
- (void)failed { SGPresentInformation(self, SGL(@"liked.failed", @"Couldn’t update the selected songs."), nil); }
- (void)like:(NSArray *)songs remove:(BOOL)remove {
    NSMutableArray *urls = [NSMutableArray array];
    for (SGLocalMusicSong *song in songs) {
        NSURL *url = song.playbackURI ? [NSURL URLWithString:song.playbackURI] : nil;
        if (!url) { showHint(self); return; }
        [urls addObject:url];
    }
    void (^done)(BOOL) = ^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) { [self failed]; return; }
            for (NSURL *url in urls) {
                if (remove) [self->_liked removeObject:url.absoluteString];
                else [self->_liked addObject:url.absoluteString];
            }
            [self.tableView reloadData];
        });
    };
    if (!(remove ? SGRemoveLikedTracks(urls, done) : SGAddLikedTracks(urls, done))) [self failed];
}
- (UIMenu *)songMenu:(NSArray *)songs batch:(BOOL)batch {
    SGLocalMusicSong *song = songs.firstObject;
    SGLocalMusicGroup *album = self.group;
    if (![_kind isEqual:@"album"]) {
        for (SGLocalMusicGroup *candidate in _index.albums) if ([candidate.songs containsObject:song]) { album = candidate; break; }
    }
    BOOL liked = !batch && song.playbackURI && [_liked containsObject:song.playbackURI];
    NSArray *ready = playable(songs);
    __weak typeof(self) weak = self;
    NSMutableArray *items = [NSMutableArray array];
    if (ready.count || batch) {
        if (SGLocalMusicPlaybackAvailable()) {
            [items addObject:option(SGL(@"settings.localmusic.play_next", @"Play Next"), @"text.line.first.and.arrowtriangle.forward", ^{ [weak queueSongs:ready next:YES]; })];
            [items addObject:option(SGL(@"settings.localmusic.queue", @"Add to Queue"), @"text.badge.plus", ^{ [weak queueSongs:ready next:NO]; })];
        }
        [items addObject:option(SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist"), @"music.note.list", ^{
            if (!SGAddTracksToPlaylist([ready valueForKey:@"playbackURI"])) [weak failed];
        })];
        [items addObject:option(likeTitle(liked), liked ? @"minus.circle" : @"plus.circle", ^{ [weak like:ready remove:liked]; })];
        if (!ready.count) for (UIAction *action in items) action.attributes = UIMenuElementAttributesDisabled;
    }
    if (!batch) {
        [items addObjectsFromArray:SGLocalSongMenuActions(^(BOOL credits) { SGLocalEditSong(weak, song.metadataURI, credits); })];
        [items addObject:option(SGL(@"settings.localmusic.go_artist", @"Go to Artist"), @"person", ^{ SGLocalShowArtists(weak, album, song); })];
    }
    return [UIMenu menuWithChildren:items];
}
- (void)configure:(SGLocalMusicRowCell *)cell song:(SGLocalMusicSong *)song {
    __weak typeof(self) weak = self;
    NSString *uri = song.playbackURI;
    BOOL liked = uri && [_liked containsObject:uri];
    UIButton *like = symbolButton(liked ? @"checkmark.circle.fill" : @"plus.circle", likeTitle(liked), ^{
        [weak like:@[song] remove:liked];
    });
    if (liked) like.tintColor = UIColor.systemGreenColor;
    NSURL *file = [SGLocalAudioFolder() URLByAppendingPathComponent:song.name];
    BOOL present = song.fileIdentity && [song.fileIdentity isEqual:SGLocalMusicFileIdentity(file)];
    UIButton *download = symbolButton(present ? @"arrow.down.circle.fill" : @"exclamationmark.circle", song.name, nil);
    download.tintColor = present ? UIColor.systemGreenColor : UIColor.systemOrangeColor;
    __weak UIButton *anchor = download;
    download.showsMenuAsPrimaryAction = YES;
    UIAction *share = option(SGL(@"common.share", @"Share"), @"square.and.arrow.up", ^{
        if (![song.fileIdentity isEqual:SGLocalMusicFileIdentity(file)]) { [weak failed]; return; }
        UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        sheet.popoverPresentationController.sourceView = anchor;
        sheet.popoverPresentationController.sourceRect = anchor.bounds;
        [weak presentViewController:sheet animated:YES completion:nil];
    });
    if (!present) share.attributes = UIMenuElementAttributesDisabled;
    download.menu = [UIMenu menuWithTitle:present ? song.name : SGL(@"settings.artist.disc.missing", @"Files unavailable") children:@[share]];
    UIButton *more = symbolButton(@"ellipsis", SGL(@"menu.more", @"More"), nil);
    more.showsMenuAsPrimaryAction = YES;
    more.menu = [self songMenu:@[song] batch:NO];
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[like, download, more]];
    controls.distribution = UIStackViewDistributionFillEqually;
    controls.frame = CGRectMake(0, 0, 114, 44);
    cell.accessoryView = controls;
    if (!uri) return;
    id<SGLocalCollection> provider = SGTrackCollectionProvider();
    NSInteger mask = SGCollectionSavedMask();
    if (!mask || ![provider respondsToSelector:@selector(subscribeCollectionStateForURL:completion:)]) return;
    __weak SGLocalMusicRowCell *row = cell;
    cell.watch = [provider subscribeCollectionStateForURL:[NSURL URLWithString:uri] completion:^(id<SGRCollectionState> state, NSError *error) {
        if (error || ![state respondsToSelector:@selector(rawValue)]) return;
        BOOL saved = (state.rawValue & mask) == mask;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLocalMusicPage *page = weak;
            if (!page || row.accessoryView != controls || saved == [page->_liked containsObject:uri]) return;
            if (saved) [page->_liked addObject:uri];
            else [page->_liked removeObject:uri];
            NSIndexPath *path = [page.tableView indexPathForCell:row];
            if (path) [page.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
        });
    }];
}
- (void)showCover:(UIImage *)image generation:(NSUInteger)generation {
    if (generation != _artGeneration) return;
    NSUInteger coverGeneration = ++_coverGeneration;
    _artwork.image = image;
    _initial.hidden = image != nil;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIColor *colour = coverColour(image);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLocalMusicPage *page = weakSelf;
            if (!page || generation != page->_artGeneration || coverGeneration != page->_coverGeneration) return;
            if (page->_wash) page->_wash.colors = @[(id)colour.CGColor, (id)[colour colorWithAlphaComponent:0].CGColor];
            else page->_header.backgroundColor = colour;
        });
    });
}
- (void)fitHeader {
    CGFloat width = self.tableView.bounds.size.width;
    CGSize size = [_header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (_header.frame.size.width != width || _header.frame.size.height != size.height) {
        _header.frame = CGRectMake(0, 0, width, size.height);
        self.tableView.tableHeaderView = _header;
    }
    _wash.frame = _header.bounds;
}
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (!_wash || !_artwork.bounds.size.height) return;
    CGFloat progress = (scroll.contentOffset.y + scroll.adjustedContentInset.top) / _artwork.bounds.size.height;
    CGFloat scale = MIN(1.28, MAX(0.75, 1 - progress * 0.24));
    _artwork.transform = CGAffineTransformMakeScale(scale, scale);
    _artwork.alpha = MAX(0, MIN(1, 1 - progress));
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
    [self fitHeader];
}
- (void)categoryChanged:(UISegmentedControl *)sender { _category = sender.selectedSegmentIndex; [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return [_kind isEqual:@"artist"] && [_index albumsForArtist:[self group]].count ? 2 : 1;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if ([_kind isEqual:@"library"]) return nil;
    return section == 1 ? SGL(@"settings.localmusic.albums", @"Albums") : SGL(@"settings.localmusic.songs", @"Songs");
}
- (NSArray<SGLocalMusicSong *> *)shownSongs {
    NSArray *songs = _filtered;
    return [_kind isEqual:@"artist"] && !_allSongs && songs.count > 5 ? [songs subarrayWithRange:NSMakeRange(0, 5)] : songs;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if ([_kind isEqual:@"library"]) return MAX([self groups].count, 1);
    if (section == 1) return 1;
    NSUInteger count = [self shownSongs].count;
    return MAX(count, 1) + ([_kind isEqual:@"artist"] && !_allSongs && [self group].songs.count > 5 ? 1 : 0);
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1) {
        SGLocalMusicShelf *cell = [table dequeueReusableCellWithIdentifier:@"shelf" forIndexPath:path];
        __weak typeof(self) weakSelf = self;
        [cell showAlbums:[_index albumsForArtist:[self group]] select:^(SGLocalMusicGroup *album) {
            [weakSelf openGroup:album kind:@"album"];
        }];
        return cell;
    }
    SGLocalMusicRowCell *cell = [table dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    if ([_kind isEqual:@"album"]) cell.backgroundColor = UIColor.clearColor;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    if ([_kind isEqual:@"library"] && [self groups].count) {
        SGLocalMusicGroup *group = [self groups][path.row];
        content.text = groupTitle(group, @[@"artist", @"album", @"folder"][_category]);
        content.secondaryText = _category == 1 ? (group.artist.length ? group.artist : unknown()) : nil;
        if (_category == 1 && [SGLocalRelease(group.releaseID)[@"saved"] boolValue])
            content.secondaryText = [@"✓  " stringByAppendingString:content.secondaryText];
        content.image = [UIImage systemImageNamed:@[@"person.crop.square", @"opticaldisc", @"folder"][_category]];
        content.imageProperties.maximumSize = CGSizeMake(48, 48);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (![_kind isEqual:@"library"] && [self shownSongs].count && (NSUInteger)path.row < [self shownSongs].count) {
        SGLocalMusicSong *song = [self shownSongs][path.row];
        content.text = song.explicitSong ? [@"[E]  " stringByAppendingString:song.title] : song.title;
        content.secondaryText = song.performer.length ? song.performer : unknown();
        if (!song.playbackURI.length) content.secondaryText = [NSString stringWithFormat:@"%@ · %@", content.secondaryText, SGL(@"local.release.unverified", @"Not yet verified")];
        content.secondaryTextProperties.numberOfLines = 0;
        content.image = [UIImage systemImageNamed:@"music.note"];
        content.imageProperties.maximumSize = CGSizeMake(38, 38);
        if (_selected) cell.accessoryType = [_selected containsObject:song.name] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        else if ([_kind isEqual:@"album"] && !_reordering) [self configure:cell song:song];
    } else if ([self shownSongs].count && ![_kind isEqual:@"library"]) {
        content.text = SGL(@"settings.localmusic.see_all", @"See All");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        content.text = _index ? SGL(@"settings.localmusic.empty", @"No local audio files found") : SGL(@"settings.localmusic.loading", @"Loading local files…");
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.contentConfiguration = content;
    if ([_kind isEqual:@"album"] && !_selected && !_reordering && (NSUInteger)path.row < _filtered.count) {
        SGLocalMusicSong *song = _filtered[path.row];
        if (song.performer.length && [cell.contentView isKindOfClass:UIListContentView.class]) {
            UIListContentView *view = (UIListContentView *)cell.contentView;
            UILayoutGuide *label = view.secondaryTextLayoutGuide;
            __weak typeof(self) weak = self;
            UIButton *button = cell.artistButton = [UIButton buttonWithType:UIButtonTypeCustom];
            button.accessibilityLabel = song.performer;
            button.translatesAutoresizingMaskIntoConstraints = NO;
            [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
                SGLocalShowArtists(weak, weak.group, song);
            }] forControlEvents:UIControlEventTouchUpInside];
            [view addSubview:button];
            [NSLayoutConstraint activateConstraints:@[
                [button.leadingAnchor constraintEqualToAnchor:label.leadingAnchor],
                [button.trailingAnchor constraintEqualToAnchor:label.trailingAnchor],
                [button.topAnchor constraintEqualToAnchor:label.topAnchor],
                [button.bottomAnchor constraintEqualToAnchor:label.bottomAnchor]
            ]];
        }
    }
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)item forRowAtIndexPath:(NSIndexPath *)path {
    SGLocalMusicArtworkReference *art;
    if ([_kind isEqual:@"library"] && [self groups].count) art = [self groups][path.row].artwork;
    else if ([_kind isEqual:@"album"] && (NSUInteger)path.row < _filtered.count) {
        SGLocalMusicSong *song = _filtered[path.row];
        art = song.artwork;
    }
    if (!art) return;
    SGLocalMusicRowCell *cell = (id)item;
    [cell.artworkRequest cancel];
    __weak UITableViewCell *weakCell = cell;
    cell.artworkRequest = [SGLocalMusicArtworkCache.sharedCache load:art
        pixelSize:(NSUInteger)ceil(48 * self.traitCollection.displayScale) completion:^(UIImage *image) {
            UITableViewCell *shown = weakCell;
            if (!shown || !image) return;
            UIListContentConfiguration *content = [(UIListContentConfiguration *)shown.contentConfiguration copy];
            content.image = image;
            shown.contentConfiguration = content;
        }];
}
- (void)tableView:(UITableView *)table didEndDisplayingCell:(UITableViewCell *)item forRowAtIndexPath:(NSIndexPath *)path {
    if (![_kind isEqual:@"library"] && ![_kind isEqual:@"album"]) return;
    SGLocalMusicRowCell *cell = (id)item;
    [cell.artworkRequest cancel];
    cell.artworkRequest = nil;
    UIListContentConfiguration *content = [(UIListContentConfiguration *)cell.contentConfiguration copy];
    content.image = [_kind isEqual:@"album"] ? [UIImage systemImageNamed:@"music.note"] : nil;
    cell.contentConfiguration = content;
}
- (void)openGroup:(SGLocalMusicGroup *)group kind:(NSString *)kind {
    SGLocalMusicPage *page = [[SGLocalMusicPage alloc] initWithIndex:_live ? nil : _index kind:kind key:group.key];
    SGShowPage(self, page);
}
- (void)showPlaybackError:(NSError *)error {
    if (error) SGPresentInformation(self, SGLocalMusicFailureMessage(error), nil);
}
- (void)playSongs:(NSArray *)songs shuffle:(BOOL)shuffle {
    __weak typeof(self) weakSelf = self;
    SGLocalMusicPlay(songs, shuffle, ^(NSError *error) { [weakSelf showPlaybackError:error]; });
}
- (void)queueSongs:(NSArray *)songs next:(BOOL)next {
    __weak typeof(self) weakSelf = self;
    SGLocalMusicQueue(songs, next, ^(NSError *error) { [weakSelf showPlaybackError:error]; });
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section) return;
    if ([_kind isEqual:@"library"] && [self groups].count)
        [self openGroup:[self groups][path.row] kind:@[@"artist", @"album", @"folder"][_category]];
    else if ([_kind isEqual:@"artist"] && (NSUInteger)path.row == [self shownSongs].count && [self group].songs.count > 5) {
        _allSongs = YES;
        [table reloadData];
    } else if (![_kind isEqual:@"library"] && (NSUInteger)path.row < [self shownSongs].count) {
        SGLocalMusicSong *song = [self shownSongs][path.row];
        if (_selected) {
            if ([_selected containsObject:song.name]) [_selected removeObject:song.name];
            else [_selected addObject:song.name];
            [self refreshBatch];
        } else if (!song.playbackURI.length) showHint(self);
        else if ([_kind isEqual:@"album"]) [self playSongs:playable([_filtered subarrayWithRange:NSMakeRange(path.row, _filtered.count - path.row)]) shuffle:NO];
        else [self playSongs:@[song] shuffle:NO];
    }
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)table contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    if ([_kind isEqual:@"library"] && _category == 1 && [self groups].count) {
        SGLocalMusicGroup *album = [self groups][path.row];
        __weak typeof(self) weak = self;
        return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
            return [UIMenu menuWithChildren:@[option(SGL(@"settings.artist.disc.edit", @"Edit release"), @"pencil", ^{ SGLocalEditRelease(weak, album); })]];
        }];
    }
    if (_selected || _reordering || [_kind isEqual:@"library"] || path.section || (NSUInteger)path.row >= [self shownSongs].count) return nil;
    SGLocalMusicSong *song = [self shownSongs][path.row];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
        return [weakSelf songMenu:@[song] batch:NO];
    }];
}
@end

UIViewController *SGLocalMusicLibraryPage(void) {
    return [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"library" key:nil];
}
