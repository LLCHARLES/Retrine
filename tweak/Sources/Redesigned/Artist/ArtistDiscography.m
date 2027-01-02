#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Navigation/Links.h"
#import "Shared/LikedSongs/TrackActions.inc"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/LocalFiles/LocalReleaseEditor.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistReleasesPass.h"
#import "ArtistHiddenReleases.h"
#import "ArtistHiddenReleasesPage.h"
#import "ArtistReleaseSearch.h"
#import "ArtistReleaseOverrides.h"
#import "ArtistReleaseReview.h"
#import "ReleaseCard.h"

static const NSUInteger searchTrackLimit = 240, trackBatchSize = 30, searchRequestLimit = 24;
typedef NS_ENUM(NSUInteger, ReleaseKind) { Latest = SGAlbums - 1, Albums = SGAlbums, Singles = SGSingles, Compilations = SGCompilations, Mixtapes, EPs, Appearances };

static UIViewController *releasesEntry(UIViewController *controller) {
    UINavigationController *navigation = controller.navigationController;
    if (!navigation) return nil;
    UIViewController *entry = controller;
    while (entry.parentViewController && entry.parentViewController != navigation) entry = entry.parentViewController;
    return entry;
}

UIView *SGRArtistReleasesOrigin(UIViewController *controller) {
    UINavigationController *navigation = controller.navigationController;
    NSUInteger index = [navigation.viewControllers indexOfObjectIdenticalTo:releasesEntry(controller)];
    if (index == NSNotFound || index == 0) return nil;
    UIView *below = navigation.viewControllers[index - 1].viewIfLoaded;
    static char key;
    return SGFindRemembered(below, &key, ^BOOL(UIView *view) { return SGRArtistPageOf(view) == view; });
}

static NSString *originArtist(UIView *page, NSString **name) {
    if (SGRedesignedUI()) return SGRArtistPageArtist(page, name);
    static char key;
    UIView *header = SGFindRemembered(page, &key, ^BOOL(UIView *view) {
        return SGClassEndsWith(view.class, @"ImageHeaderView");
    });
    if (name) *name = SGRFirstLabelText(SGRFindByIdentifier(header, @"Encore.AdaptiveTitle", NULL));
    return SGArtistIdentity(header);
}

@interface SGRDiscRecord : SGSpotifyRelease
@property (nonatomic, strong) SGSpotifyRelease *source;
@property (nonatomic, strong) SGLocalMusicGroup *local;
@property (nonatomic, copy) NSString *year, *searchText, *editURI, *typeName;
@property (nonatomic) ReleaseKind shelf;
@property (nonatomic) NSUInteger dateRank, manualRank;
@end
@implementation SGRDiscRecord
@end

static NSString *localTitle(NSString *name) {
    return name.length ? name : SGL(@"settings.pixie.album.unknown", @"Unknown album");
}

static NSArray *localLinks(NSString *artist) {
    NSArray *visible = SGLocalArtistReleases(artist);
    NSMutableOrderedSet *links = [NSMutableOrderedSet orderedSetWithArray:SGRArtistReleaseOverrides(artist)[@"local"] ?: @[]];
    [links intersectSet:[NSSet setWithArray:visible]];
    [links addObjectsFromArray:visible];
    return links.array;
}

@interface SGRLocalAlbumPicker : UITableViewController
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *artistName;
@end

@implementation SGRLocalAlbumPicker {
    NSArray<NSString *> *_ids;
    NSDictionary<NSString *, SGLocalMusicGroup *> *_groups;
    NSSet *_linked;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.artist.disc.link", @"Link local albums");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rebuild)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    [self rebuild];
    [SGLocalMusicStore.sharedStore reload];
}
- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)rebuild {
    SGLocalMusicIndex *index = SGLocalMusicStore.sharedStore.index;
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSet];
    for (SGLocalMusicGroup *group in index.albums) {
        NSString *uri = SGRLocalAlbumID(group.key);
        if (!uri) continue;
        groups[uri] = group;
        [ids addObject:uri];
    }
    NSArray *links = localLinks(_artist);
    _linked = [NSSet setWithArray:links];
    [ids addObjectsFromArray:links];
    _ids = ids.array;
    _groups = groups;
    [self.tableView reloadData];
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (_ids.count) return nil;
    return SGLocalMusicStore.sharedStore.index ? SGL(@"settings.localmusic.empty", @"No local audio files found")
        : SGL(@"settings.localmusic.loading", @"Loading local files…");
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _ids.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"album"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"album"];
    NSString *uri = _ids[path.row];
    SGLocalMusicGroup *group = _groups[uri];
    NSArray *key = group.key ?: SGRLocalAlbumKey(uri);
    cell.textLabel.text = localTitle(group.name ?: key.firstObject);
    cell.detailTextLabel.text = group ? group.artist : [NSString stringWithFormat:@"%@ · %@", key.lastObject,
        SGL(@"settings.artist.disc.missing", @"Files unavailable")];
    cell.accessoryType = group ? UITableViewCellAccessoryDetailButton : UITableViewCellAccessoryNone;
    cell.imageView.image = [_linked containsObject:uri] ? [UIImage systemImageNamed:@"checkmark.circle.fill"] : nil;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *uri = _ids[path.row];
    SGLocalMusicGroup *group = _groups[uri];
    if ([_linked containsObject:uri]) SGRArtistSetLocalAlbums(_artist, @[uri], NO);
    else if (group && _artistName.length) {
        NSMutableArray *people = [SGLocalAlbumArtists(group) mutableCopy];
        if (![SGLocalRelease(uri)[@"artists"] count] && people.count == 1 && !people.firstObject[@"uri"]) [people removeAllObjects];
        NSUInteger match = [people indexOfObjectPassingTest:^BOOL(NSDictionary *person, NSUInteger index, BOOL *stop) {
            return [person[@"uri"] isEqual:self.artist] || (!person[@"uri"] && [person[@"name"] caseInsensitiveCompare:self.artistName] == NSOrderedSame);
        }];
        if (match == NSNotFound) match = people.count;
        people[match] = @{@"name":_artistName, @"uri":_artist};
        if (!SGLocalUpdateRelease(group, @"artists", people)) return;
        if ([SGLocalShelf(uri, _artist) isEqual:@"hidden"]) {
            NSMutableDictionary *shelves = [SGLocalRelease(uri)[@"shelves"] mutableCopy];
            [shelves removeObjectForKey:_artist];
            SGLocalUpdateRelease(group, @"shelves", shelves);
        }
        SGRArtistSetLocalAlbums(_artist, @[uri], YES);
        if (!group.tagName.length) SGLocalEditRelease(self, group);
    } else SGRArtistSetLocalAlbums(_artist, @[uri], YES);
    [self rebuild];
}
- (void)tableView:(UITableView *)table accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)path {
    SGLocalEditRelease(self, _groups[_ids[path.row]]);
}
@end

@interface SGRLocalSongCredit : SGSpotifyCredit
@property (nonatomic, copy) NSArray<NSString *> *albumKey;
@end
@implementation SGRLocalSongCredit
@end

static void openAlbum(NSArray<NSString *> *key) {
    SGShowPage(SGTopController(), [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"album" key:key]);
}

@interface SGRArtistDiscography () <UICollectionViewDataSource, UICollectionViewDelegate, UITableViewDataSource, UITableViewDelegate, SGRArtistReleaseTitles, UIGestureRecognizerDelegate>
@property (nonatomic, strong) NSMutableSet<NSString *> *selection;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *songSelection;
@property (nonatomic) BOOL reordering;
- (BOOL)canReorderShelf:(NSInteger)tag;
- (BOOL)currentArtist:(NSString **)name;
- (void)selectHeld:(NSString *)uri;
- (void)editRelease:(NSString *)uri inShelf:(NSInteger)tag;
@end

static CGFloat songLineHeight(UIFont *font) {
    return ceil(font.lineHeight) + SGRGrid / 2;
}

@interface SGRDiscSongCell : UITableViewCell
@property (nonatomic, readonly) UILabel *songTitle, *credits;
- (void)setTrackMenuForURI:(NSString *)uri;
- (void)showTrack:(NSString *)uri selection:(NSOrderedSet *)selection;
@end

@implementation SGRDiscSongCell {
    UIImageView *_note;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    _note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    _note.tintColor = SGRSecondary();
    _note.contentMode = UIViewContentModeScaleAspectFit;
    _songTitle = [UILabel new];
    _songTitle.textColor = SGRPrimary();
    _credits = [UILabel new];
    _credits.textColor = SGRSecondary();
    for (UIView *part in @[_note, _songTitle, _credits]) [self.contentView addSubview:part];
    return self;
}
- (void)showTrack:(NSString *)uri selection:(NSOrderedSet *)selection {
    BOOL selected = uri && [selection containsObject:uri];
    BOOL disabled = selection && !uri;
    self.contentView.alpha = disabled ? 0.45 : 1;
    self.selectionStyle = disabled ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    self.accessibilityTraits = disabled ? UIAccessibilityTraitNotEnabled :
        UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    _note.image = [UIImage systemImageNamed:selection && uri ? (selected ? @"checkmark.circle.fill" : @"circle") : @"music.note"];
    _note.tintColor = selected ? SGRAccent() : SGRSecondary();
    [self setTrackMenuForURI:selection ? nil : uri];
}
- (void)setTrackMenuForURI:(NSString *)uri {
    if (!uri) {
        self.accessoryView = nil;
        return;
    }
    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(0, 0, SGRGlassCircleSize, SGRGlassCircleSize);
    more.tintColor = SGRSecondary();
    [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    more.accessibilityLabel = SGL(@"settings.album.hide.more.title", @"More options");
    more.accessibilityValue = _songTitle.text;
    more.showsMenuAsPrimaryAction = YES;
    __weak UIButton *anchor = more;
    more.menu = [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
            image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
                if (!SGAddTracksToPlaylist(@[uri]))
                    [SGGlassNotice showIn:anchor.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                                   detail:nil symbol:@"exclamationmark.circle"];
            }],
        [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
            image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
                SGQueueTracksWithConfirmation(@[uri], anchor.window, nil);
            }]
    ]];
    self.accessoryView = more;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat side = 2 * SGRGrid;
    _note.frame = CGRectMake(rtl ? bounds.size.width - SGRSideMargin - side : SGRSideMargin,
                             (bounds.size.height - side) / 2, side, side);
    CGFloat indent = side + SGRGrid;
    CGFloat x = SGRSideMargin + (rtl ? 0 : indent);
    CGFloat width = MAX(0, bounds.size.width - 2 * SGRSideMargin - indent);
    _songTitle.frame = CGRectMake(x, SGRGrid, width, songLineHeight(_songTitle.font));
    _credits.frame = CGRectMake(x, CGRectGetMaxY(_songTitle.frame), width, songLineHeight(_credits.font));
}
@end

@interface SGRDiscCard : SGRReleaseCard
@property (nonatomic, readonly) UIImageView *handle;
- (void)show:(SGRDiscRecord *)record owner:(SGRArtistDiscography *)owner detail:(NSString *)detail;
- (void)updateCheck;
@end

@implementation SGRDiscCard {
    SGRDiscRecord *_record;
    __weak SGRArtistDiscography *_owner;
    UIImageView *_check;
    NSOperation *_artRequest;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _check = [[UIImageView alloc] initWithFrame:CGRectMake(SGRGrid, SGRGrid, 26, 26)];
    _check.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.75];
    _check.layer.cornerRadius = 13;
    [self.contentView addSubview:_check];
    _handle = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal"]];
    _handle.contentMode = UIViewContentModeCenter;
    _handle.layer.cornerRadius = SGRGrid;
    _handle.hidden = YES;
    [self.contentView addSubview:_handle];
    return self;
}
- (void)bindShelf:(NSInteger)tag owner:(SGRArtistDiscography *)owner {
    _owner = owner;
    __weak SGRArtistDiscography *weakOwner = owner;
    SGRArtistAddReleaseHold(self, ^NSString *(UICollectionViewCell *cell, NSString **artist, NSString **title, NSString **name) {
        SGRDiscCard *card = (id)cell;
        SGRArtistDiscography *owner = card->_owner;
        if (owner.reordering || owner.selection || owner.songSelection || ![owner currentArtist:name]) return nil;
        *artist = owner.artist;
        if (title) *title = card->_record.title;
        return card->_record.uri;
    }, ^(NSString *album) {
        [weakOwner selectHeld:album];
    }, ^(NSString *artist, NSString *album) {
        SGRArtistDiscography *disc = weakOwner;
        if ([disc.artist isEqual:artist]) [disc editRelease:album inShelf:tag];
    });
}
- (void)dealloc {
    [_artRequest cancel];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    self.contentView.backgroundColor = nil;
    [_artRequest cancel];
    _artRequest = nil;
    _record = nil;
}
- (void)updateCheck {
    NSSet *selection = _owner.selection;
    BOOL selected = [selection containsObject:_record.uri];
    _check.hidden = !selection;
    _check.image = [UIImage systemImageNamed:selected ? @"checkmark.circle.fill" : @"circle"];
    _check.tintColor = selected ? SGRAccent() : SGRPrimary();
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    _handle.hidden = !_owner.reordering || ![_owner canReorderShelf:self.tag];
    _handle.tintColor = self.listRow ? SGRPrimary() : UIColor.whiteColor;
    _handle.backgroundColor = self.listRow ? UIColor.clearColor : [UIColor.blackColor colorWithAlphaComponent:0.75];
    self.trailingInset = _handle.hidden || !self.listRow ? 0 : SGRGlassCircleSize + SGRGrid;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect art = self.art.frame;
    CGFloat x = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ?
        CGRectGetMaxX(art) - SGRGrid - _check.bounds.size.width : CGRectGetMinX(art) + SGRGrid;
    _check.frame = CGRectMake(x, CGRectGetMinY(art) + SGRGrid, _check.bounds.size.width, _check.bounds.size.height);
    if (_handle.hidden) return;
    CGFloat side = SGRGlassCircleSize, margin = self.listRow ? SGRSideMargin : SGRGrid;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _handle.frame = CGRectMake(rtl ? margin : self.bounds.size.width - margin - side,
        self.listRow ? (self.bounds.size.height - side) / 2 : SGRGrid, side, side);
}
- (void)show:(SGRDiscRecord *)item owner:(SGRArtistDiscography *)owner detail:(NSString *)detail {
    // Each category has its own reuse pool so the held category survives reuse during an edit.
    if (!_owner) [self bindShelf:self.tag owner:owner];
    _record = item;
    [_artRequest cancel];
    _artRequest = nil;
    [self display:item detail:detail];
    if (!item.local.artwork) return;
    __weak SGRDiscCard *weakSelf = self;
    _artRequest = [SGLocalMusicArtworkCache.sharedCache load:item.local.artwork
        pixelSize:(NSUInteger)ceil(SGRReleaseCoverSide * self.traitCollection.displayScale) completion:^(UIImage *image) {
            SGRDiscCard *card = weakSelf;
            if (card && card->_record == item) card.art.image = image;
        }];
}
@end

static UIButton *discButton(id owner, SEL action, UIColor *color) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    [button addTarget:owner action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static NSString *discModeTitle(BOOL selecting) {
    return selecting ? SGL(@"common.cancel", @"Cancel") : SGL(@"settings.pixie.library.select", @"Select");
}

static NSString *reorderTitle(void) {
    return SGL(@"settings.artist.disc.reorder", @"Reorder");
}

static const CGFloat linkIconSide = 24;

@interface SGRDiscLink : UIButton
@end

@implementation SGRDiscLink
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat side = MIN(linkIconSide, MIN(width, height));
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.imageView.frame = CGRectMake(rtl ? width - side : 0, (height - side) / 2, side, side);
    CGFloat textWidth = self.currentTitle.length ? MAX(0, width - side - SGRGrid) : 0;
    self.titleLabel.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    self.titleLabel.frame = CGRectMake(rtl ? 0 : width - textWidth, 0, textWidth, height);
}
@end

static void presentEditor(UIAlertController *sheet, UIView *anchor) {
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = anchor;
    sheet.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentDark(sheet);
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}

@interface SGRDiscHeading : UICollectionReusableView
@property (nonatomic, readonly) UILabel *title;
@end
@implementation SGRDiscHeading
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, SGRSideMargin, 0)];
    _title.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _title.font = [UIFont boldSystemFontOfSize:20];
    _title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self addSubview:_title];
    return self;
}
@end

static char releasesKey;

typedef NS_ENUM(NSUInteger, DiscAction) { DiscQueue, DiscPlaylist, DiscLike };

@implementation SGRArtistDiscography {
    SGSpotifyReleaseLoad *_load;
    NSArray *_profileRows;
    dispatch_block_t _cancel;
    NSArray<SGSpotifyRelease *> *_records;
    NSArray<SGRDiscRecord *> *_display;
    NSDictionary *_titles;
    NSDictionary *_hidden;
    NSMutableDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *_sections;
    UISearchTextField *_search;
    UIView *_bar;
    UIView *_actions;
    id _actionSelection;
    dispatch_block_t _cancelAlbums;
    UILabel *_empty, *_count;
    UIButton *_link, *_mode, *_all, *_hide, *_showAll;
    UIButton *_reorder, *_resetOrder;
    UICollectionView *_movingList, *_committingList;
    CGPoint _dragOffset;
    UISelectionFeedbackGenerator *_feedback;
    NSIndexPath *_dragTarget;
    __weak SGRDiscCard *_lifted;
    UIButton *_songActions;
    NSArray<NSString *> *_selectableSongs;
    BOOL _filteredSelection;
    NSArray<NSString *> *_tokens;
    NSMutableDictionary<NSNumber *, NSValue *> *_offsets;
    NSSet<NSString *> *_matches;
    NSMutableArray<NSArray *> *_pending;
    NSMutableDictionary<NSString *, SGSpotifyCredit *> *_tracks;
    BOOL _partial, _invalidated, _refilling, _searchingAlbums;
    NSUInteger _requests;
    UITableView *_songs;
    UIFont *_songTitleFont, *_songCreditsFont;
    NSArray<SGSpotifyCredit *> *_results;
    NSDictionary<NSString *, NSString *> *_contexts;
    CGFloat _messageHeight;
    __weak UICollectionView *_nativeList;
    __weak UIViewController *_controller;
    UIActivityIndicatorView *_loading;
    BOOL _extendingFallback;
    NSTimer *_rowWait;
    UICollectionView *_fullList;
    CGFloat _nativeCoverSide;
    BOOL _compact;
    NSArray<NSNumber *> *_categories;
    NSSet<NSString *> *_unfilteredRows;
    NSSet<NSString *> *_compilationRows;
    NSIndexSet *_primaryShelves;
    BOOL _snapshotChanged;
    NSString *_latestURI;
    ReleaseKind _filter;
    UIButton *_hiddenButton, *_reviewButton;
    __weak SGRArtistReleaseReview *_review;
}
// A recognized strip with no selection means Show all, not an unknown filter.
NSNumber *SGRArtistReleaseFilter(UIView *chips) {
    Class chipClass = NSClassFromString(SGRReleaseChipClass);
    __block NSNumber *filter = nil;
    SGFirstView(chips, ^BOOL(UIView *chip) {
        if (![chip isKindOfClass:chipClass] || chip.hidden || !chip.alpha) return NO;
        NSString *identifier = chip.accessibilityIdentifier;
        ReleaseKind kind;
        if ([identifier isEqual:@"album"]) kind = Albums;
        else if ([identifier isEqual:@"single"]) kind = Singles;
        else if ([identifier isEqual:@"compilation"]) kind = Compilations;
        else if ([identifier isEqual:@"featured"]) kind = Appearances;
        else return NO;
        BOOL selected = (chip.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
        filter = selected ? @(kind) : @0;
        return selected;
    });
    return filter;
}

+ (void)snapshotChanged:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (view) view->_snapshotChanged = YES;
    [controller.viewIfLoaded setNeedsLayout];
}

- (void)applyFilter:(ReleaseKind)filter latest:(NSString *)latest rows:(NSSet *)rows {
    BOOL newMembership = filter == Compilations && rows && ![_compilationRows isEqual:rows];
    if (newMembership) _compilationRows = rows;
    if (!newMembership && _filter == filter && (_latestURI == latest || [_latestURI isEqual:latest])) return;
    _latestURI = latest;
    _filter = filter;
    if (!_fullList) return;
    _reordering = NO;
    if (self.selection) [self endSelection];
    [self refresh];
    _fullList.contentOffset = CGPointZero;
}

static BOOL isLatestReleaseHeading(NSString *heading) {
    if (SGRArtistClassifyHeading(heading) == SGRArtistSectionLatest) return YES;
    NSString *normalized = sgr_artistNormHeading(heading);
    return [normalized isEqual:@"new releases"] || [normalized isEqual:@"최신 발매 음악"];
}

static UIView *releaseChips(UIViewController *controller) {
    static char chipsKey;
    return SGRFindByIdentifier(controller.viewIfLoaded, SGRReleaseChipsID, &chipsKey);
}

+ (void)chipsChanged:(UIView *)chips controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (!view.superview) return;
    NSNumber *selection = SGRArtistReleaseFilter(chips);
    if (selection && selection.unsignedIntegerValue != view->_filter)
        [self layoutReleases:view->_nativeList controller:controller];
    else [view fitList:view->_nativeList chips:chips];
}

+ (void)insetsChanged:(UICollectionView *)list controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (!view || !view.superview || view->_nativeList != list || !list.superview) return;
    [view fitList:list chips:releaseChips(controller)];
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (!self.superview && _nativeList) SGRArtistSetReleasesCovered(_nativeList, NO);
}

+ (void)layoutReleases:(UICollectionView *)list controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    NSString *artist = list ? originArtist(SGRArtistReleasesOrigin(controller), NULL) : nil;
    BOOL samePage = view && view->_nativeList == list && [view.artist isEqual:artist];
    UIView *chips = releaseChips(controller);
    NSNumber *selection = SGRArtistReleaseFilter(chips);
    ReleaseKind filter = selection.unsignedIntegerValue;
    // Element_List can advance without a collection update. Only Compilations and
    // Show all need its current membership or Latest row on a chip transition.
    BOOL needsRows = selection && samePage && view->_filter != filter && (!filter || filter == Compilations);
    if (samePage && view.superview && view->_fullList && !view->_snapshotChanged && selection && !needsRows) {
        [view applyFilter:filter latest:view->_latestURI rows:nil];
        [view fitList:list chips:chips];
        return;
    }
    if (view) view->_snapshotChanged = NO;
    NSDictionary *rows = artist ? [NSClassFromString(@"SGRArtistReleaseRow") rowsIn:nil controller:controller] : nil;
    NSMutableOrderedSet *albums = [NSMutableOrderedSet orderedSet];
    NSString *firstRelease = nil;
    BOOL latestHeading = NO;
    NSMutableSet *laterGroups = [NSMutableSet set];
    NSUInteger headings = 0;
    for (NSIndexPath *path in [rows.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (rows[path] == NSNull.null || ![rows[path] hasPrefix:@"spotify:"]) {
            if (!headings && rows[path] != NSNull.null && SGRedesignedUI())
                latestHeading = isLatestReleaseHeading(rows[path]);
            headings++;
            continue;
        }
        if (![rows[path] hasPrefix:@"spotify:album:"]) continue;
        if (!SGSpotifyValidURI(rows[path], @"album")) {
            [albums removeAllObjects];
            break;
        }
        if (headings == 1) firstRelease = albums.count ? nil : rows[path];
        if (headings > 1) [laterGroups addObject:rows[path]];
        [albums addObject:rows[path]];
    }
    NSSet *required = albums.set;
    // A failed catalog can be retried with just the active pill's rows.
    NSSet *unfiltered = samePage && view.required ? view->_unfilteredRows : required;
    // When the native fallback paginates, leave its scroll anchor and fitted rows
    // intact until the larger catalog actually succeeds.
    BOOL extendingFallback = samePage && view.required && !view->_records && !view->_load &&
        [view.required isSubsetOfSet:required];
    if (view && (!samePage ||
                 (view.required && !view->_load && required.count && ![view.required isEqual:required] && ![required isSubsetOfSet:view.albums]))) {
        [view removeFromSuperview];
        [view invalidate];
        objc_setAssociatedObject(controller, &releasesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view = nil;
    }
    if (!artist || !list.superview) return;
    BOOL awaitingRows = SGRedesignedUI() && headings == rows.count && (!view || view->_rowWait);
    if (!required.count && !awaitingRows && !(view && view->_load)) {
        if (view.superview) {
            [view stopLoading];
            [view removeFromSuperview];
            if (view.selection) [view endSelection];
        }
        return;
    }
    if (!view) {
        view = [[self alloc] initWithFrame:CGRectZero];
        view->_controller = controller;
        view->_nativeList = list;
        view->_extendingFallback = extendingFallback;
        view->_artist = [artist copy];
        objc_setAssociatedObject(controller, &releasesKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (awaitingRows) {
            // Element exposes no completion signal for an empty or unsupported snapshot.
            // Cover the push and first second of placeholders, never time out the catalog.
            const NSTimeInterval postPushSeconds = 1;
            NSTimeInterval wait = controller.transitionCoordinator.transitionDuration + postPushSeconds;
            __weak SGRArtistDiscography *weakView = view;
            view->_rowWait = [NSTimer scheduledTimerWithTimeInterval:wait repeats:NO block:^(NSTimer *timer) {
                SGRArtistDiscography *disc = weakView;
                if (!disc) return;
                disc->_rowWait = nil;
                [self layoutReleases:disc->_nativeList controller:disc->_controller];
            }];
        }
    }
    if (required.count && !view.required) {
        [view cancelRowWait];
        view->_unfilteredRows = unfiltered;
        view->_required = required;
        view->_load = [SGSpotifyReleaseLoad new];
        __weak SGRArtistDiscography *weakView = view;
        [view->_load discography:artist rows:albums.array finished:^(NSArray *records) {
            SGRArtistDiscography *disc = weakView;
            if (!disc || disc->_invalidated) return;
            disc->_albums = disc->_load.albums;
            disc->_load = nil;
            disc->_records = records;
            if (!records) {
                [disc stopLoading];
                [disc removeFromSuperview];
            }
            [disc->_controller.viewIfLoaded setNeedsLayout];
        }];
    }
    if (!view->_records) {
        if (SGRedesignedUI() && (awaitingRows || (view->_load && !view->_extendingFallback))) {
            [view fitList:list chips:chips];
            if (!view->_loading) {
                view->_loading = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [view addSubview:view->_loading];
                [view->_loading startAnimating];
            }
        }
        return;
    }
    NSString *latest = latestHeading ? firstRelease : nil;
    if (!latest && firstRelease && laterGroups.count) {
        for (SGSpotifyRelease *record in view->_records)
            if ([record.editions containsObject:firstRelease] && [record.editions intersectsSet:laterGroups]) {
                latest = firstRelease;
                break;
            }
    }
    if (!selection && !latest && ![view->_unfilteredRows isSubsetOfSet:required]) {
        for (SGSpotifyRelease *record in view->_records) {
            if (![required intersectsSet:record.editions]) continue;
            ReleaseKind group = record.featured ? Appearances : (ReleaseKind)record.kind;
            if (filter && filter != group) { filter = 0; break; }
            filter = group;
        }
    }
    // A mixed snapshot is not a membership list for the selected chip.
    [view applyFilter:filter latest:latest rows:headings <= 1 ? required : nil];
    if (!view->_fullList) {
        if (SGRedesignedUI()) {
            for (UICollectionViewCell *cell in list.visibleCells) {
                UIView *cover = SGRHeaderArtworkIn(cell.contentView);
                if (cover && cover.bounds.size.width == cover.bounds.size.height) {
                    view->_nativeCoverSide = cover.bounds.size.width;
                    break;
                }
            }
        }
        [view buildFullList];
        [view hiddenChanged:nil];
    }
    [view fitList:list chips:chips];
    if (view->_loading) [view stopLoading];
}
- (void)fitList:(UICollectionView *)list chips:(UIView *)chips {
    if (self.superview != list.superview) [list.superview insertSubview:self aboveSubview:list];
    SGRArtistSetReleasesCovered(list, YES);
    self.backgroundColor = list.backgroundColor ?: UIColor.clearColor;
    self.semanticContentAttribute = list.semanticContentAttribute;
    UIEdgeInsets insets = list.adjustedContentInset;
    insets.top = MAX(insets.top, list.safeAreaInsets.top);
    CGFloat bottom = MAX(0, MAX(insets.bottom, list.safeAreaInsets.bottom));
    insets.bottom = 0;
    if (chips && !chips.hidden && chips.alpha > 0 && ![chips isDescendantOfView:list]) {
        CGRect strip = [chips convertRect:chips.bounds toView:list.superview];
        if (CGRectIntersectsRect(strip, list.frame))
            insets.top = MAX(SGRedesignedUI() ? list.safeAreaInsets.top : insets.top,
                             CGRectGetMaxY(strip) - CGRectGetMinY(list.frame));
    }
    CGRect target = UIEdgeInsetsInsetRect(list.frame, insets);
    if (!CGRectEqualToRect(self.frame, target)) self.frame = target;
    if (!_fullList) return;
    UIEdgeInsets content = UIEdgeInsetsMake(0, 0, bottom, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(_fullList.contentInset, content))
        _fullList.contentInset = content;
    if (!UIEdgeInsetsEqualToEdgeInsets(_fullList.verticalScrollIndicatorInsets, content))
        _fullList.verticalScrollIndicatorInsets = content;
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    UICollectionView *list = _nativeList;
    if (!_fullList || !self.superview || !list.superview) return;
    [self fitList:list chips:releaseChips(_controller)];
}
- (BOOL)currentArtist:(NSString **)name {
    if (_invalidated) return NO;
    UIView *origin = _fullList ? SGRArtistReleasesOrigin(_controller) : SGRArtistPageOf(self);
    return [_artist isEqual:originArtist(origin, name)];
}
- (void)hiddenChanged:(NSNotification *)note {
    [self filterHidden:SGRArtistHiddenReleases()[_artist] ?: @{} latest:_latestURI];
}
- (void)colorsChanged:(NSNotification *)note {
    [self cancelDrag];
    for (UIView *part in _bar.subviews) {
        if (![part isKindOfClass:UIButton.class]) continue;
        UIButton *button = (id)part;
        [button setTitleColor:SGRPrimary() forState:UIControlStateNormal];
        button.tintColor = SGRPrimary();
    }
    [_all setTitleColor:SGRPrimary() forState:UIControlStateNormal];
    _songActions.tintColor = SGRPrimary();
    [_showAll setTitleColor:SGRPrimary() forState:UIControlStateNormal];
    _count.textColor = _empty.textColor = SGRSecondary();
    for (UICollectionView *list in self.subviews)
        if ([list isKindOfClass:UICollectionView.class]) [list reloadData];
}
- (BOOL)compactRows {
    NSInteger layout = SGInt(SGRKeyReleaseLayout, SGRReleaseCompactSelecting);
    return layout == SGRReleaseCompact || (layout == SGRReleaseCompactSelecting && _selection);
}
- (UICollectionViewLayout *)releaseLayout {
    _compact = [self compactRows];
    NSCollectionLayoutDimension *width = [NSCollectionLayoutDimension fractionalWidthDimension:1];
    CGFloat height = _compact ? 9 * SGRGrid : MAX(13 * SGRGrid, _nativeCoverSide + 2 * SGRGrid);
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:width
        heightDimension:[NSCollectionLayoutDimension absoluteDimension:height]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
        subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
    NSCollectionLayoutSize *header = [NSCollectionLayoutSize sizeWithWidthDimension:width
        heightDimension:[NSCollectionLayoutDimension absoluteDimension:SGRReleaseHeadingHeight]];
    section.boundarySupplementaryItems = @[[NSCollectionLayoutBoundarySupplementaryItem
        boundarySupplementaryItemWithLayoutSize:header elementKind:UICollectionElementKindSectionHeader alignment:NSRectAlignmentTop]];
    return [[UICollectionViewCompositionalLayout alloc] initWithSection:section];
}
- (void)buildFullList {
    _fullList = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[self releaseLayout]];
    _fullList.backgroundColor = UIColor.clearColor;
    _fullList.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _fullList.automaticallyAdjustsScrollIndicatorInsets = NO;
    [_fullList registerClass:SGRDiscHeading.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"heading"];
    for (NSNumber *category in [self fullCategories])
        [_fullList registerClass:SGRDiscCard.class forCellWithReuseIdentifier:category.stringValue];
    [self configureList:_fullList];
    [self addSubview:_fullList];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hiddenChanged:)
        name:SGRArtistHiddenReleasesDidChange object:nil];
}
- (NSArray<NSNumber *> *)fullCategories {
    return @[@(Latest), @(Albums), @(Singles), @(EPs), @(Compilations), @(Mixtapes), @(Appearances)];
}
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _artist = [artist copy];
    _required = [NSSet setWithArray:rows];
    _includesFeatured = SGFlag(SGRKeyFeaturedReleases, NO);
    _profileRows = [rows copy];
    _hidden = SGRArtistHiddenReleases()[artist] ?: @{};
    [self loadProfile:finished];
    return self;
}
- (void)loadProfile:(dispatch_block_t)finished {
    if (!_load) _load = [SGSpotifyReleaseLoad new];
    __weak SGRArtistDiscography *weakSelf = self;
    [_load profile:_artist rows:_profileRows includeFeatured:_includesFeatured hidden:[NSSet setWithArray:_hidden.allKeys]
          finished:^(NSArray *records) {
        SGRArtistDiscography *view = weakSelf;
        if (!view || view->_invalidated) return;
        view->_refilling = NO;
        if (records || !view->_records) {
            if (view->_pending && ![view->_records isEqualToArray:records]) {
                if (view->_cancel) view->_cancel();
                view->_cancel = nil;
                view->_pending = nil;
            }
            view->_albums = view->_load.albums;
            view->_partial |= view->_load.limited;
            view->_records = records;
        }
        SGLog(@"artist disc: result=%@ required=%lu available=%lu", records ? @"ready" : view->_records ? @"retained" : @"native",
              (unsigned long)view->_profileRows.count, (unsigned long)view->_albums.count);
        if (finished) finished();
        else {
            [view loadSearch];
            [view projectReleases];
            [view refresh];
            if (!view->_tokens.count) view->_offsets = nil;
        }
    }];
}
- (void)cancelRowWait {
    [_rowWait invalidate];
    _rowWait = nil;
}
- (void)stopLoading {
    [self cancelRowWait];
    [_loading removeFromSuperview];
    _loading = nil;
}
- (void)invalidate {
    [_review close];
    [self cancelDrag];
    _reordering = NO;
    [self stopLoading];
    _invalidated = YES;
    [self cancelTrackAction];
    if (_profileRows && _records) [_load cancelTransfers];
    else _load = nil;
    if (_cancel) _cancel();
    _cancel = nil;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self invalidate];
}
- (void)showAll {
    if (![self currentArtist:NULL]) return;
    if (_activateNative && _activateNative()) return;
    SGOpenSpotifyURI([NSURL URLWithString:[_artist stringByAppendingString:@":releases"]]);
}
- (void)overridesChanged:(NSNotification *)note {
    if ([note.name isEqual:SGLocalMusicIndexDidChangeNotification]) {
        if (!localLinks(_artist).count) {
            BOOL hadLocal = NO;
            for (SGRDiscRecord *item in _display) {
                if (item.local) { hadLocal = YES; break; }
            }
            if (!hadLocal) return;
        }
    } else if (![note.name isEqual:SGRReleasePresentationDidChange] &&
               ![note.name isEqual:SGRArtistLookDidChange] && ![note.object isEqual:_artist]) return;
    [self projectReleases];
    [self refresh];
}
static void styleHiddenReleasesSheet(UINavigationController *nav) {
    UIUserInterfaceStyle style = SGPageColors.style ?: UIUserInterfaceStyleDark;
    nav.overrideUserInterfaceStyle = style;
    if (@available(iOS 17, *)) nav.presentationController.traitOverrides.userInterfaceStyle = style;
    else nav.presentationController.overrideTraitCollection = [UITraitCollection traitCollectionWithUserInterfaceStyle:style];
}
- (void)showHiddenReleases {
    if (![self currentArtist:NULL]) return;
    SGRHiddenReleasesPage *picker = [[SGRHiddenReleasesPage alloc] initWithArtist:_artist];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    SGPresentDark(nav);
    if (SGPageColors) styleHiddenReleasesSheet(nav);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}
- (void)linkAlbums {
    NSString *name;
    if (![self currentArtist:&name]) return;
    SGRLocalAlbumPicker *picker = [[SGRLocalAlbumPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.artist = _artist;
    picker.artistName = name;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    SGPresentDark(nav);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}
- (BOOL)isCompilation:(SGRDiscRecord *)item {
    return item.shelf == Compilations || (item.shelf == Appearances &&
        (item.kind == SGCompilations || [_compilationRows intersectsSet:item.editions]));
}
- (void)reviewReleases {
    NSString *name;
    if (![self currentArtist:&name]) return;
    NSString *artist = _artist;
    NSMutableArray *items = [NSMutableArray array];
    NSMutableDictionary *types = [NSMutableDictionary dictionary];
    NSString *compilation = SGRReleaseTypeLabels()[@"compilation"];
    for (SGRDiscRecord *row in _display) {
        if (row.local) continue;
        SGSpotifyRelease *item = [SGSpotifyRelease new];
        item.uri = row.uri;
        item.title = row.title;
        item.date = row.date;
        item.image = row.image;
        item.editions = row.editions;
        item.featured = row.shelf == Appearances;
        item.kind = [self isCompilation:row] ? SGCompilations : SGAlbums;
        NSString *type = item.kind == SGCompilations ? compilation : row.typeName;
        if (item.featured && type) type = [NSString stringWithFormat:@"%@ · %@", _titles[@(Appearances)], type];
        types[item.uri] = type ?: _titles[@(row.shelf)];
        if (!name.length) name = row.source.artist;
        [items addObject:item];
    }
    __weak typeof(self) weakSelf = self;
    SGRArtistReleaseReview *review = [[SGRArtistReleaseReview alloc] initWithArtist:artist name:name releases:items
        types:types current:^BOOL{
            SGRArtistDiscography *page = weakSelf;
            return page.superview && [page.artist isEqual:artist] && [page currentArtist:NULL];
        }];
    _review = review;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:review];
    SGPresentDark(nav);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}
- (void)projectReleases {
    NSDictionary *page = SGRArtistReleaseOverrides(_artist);
    NSDictionary *labels = SGRReleaseTypeLabels();
    NSInteger details = _fullList ? SGInt(SGRKeyReleaseDetails, -1) : SGRReleaseDate;
    BOOL redesignedDefault = details == -1 && SGRedesignedUI();
    NSDictionary *kinds = @{@"album":@(Albums), @"single":@(Singles), @"ep":@(_fullList ? EPs : Singles),
                            @"compilation":@(Compilations), @"mixtape":@(Mixtapes)};
    NSDictionary *natural = @{@(Albums):@"album", @(Singles):@"single", @(Compilations):@"compilation"};
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    NSMutableArray *projected = [NSMutableArray array];
    NSMutableArray *undated = [NSMutableArray array];
    NSMutableArray *sources = [_records mutableCopy];
    NSArray *linked = localLinks(_artist);
    if (linked.count) {
        NSMutableDictionary *groups = [NSMutableDictionary dictionary];
        for (SGLocalMusicGroup *group in SGLocalMusicStore.sharedStore.index.albums) groups[group.key] = group;
        for (NSString *uri in linked) {
            SGLocalMusicGroup *group = groups[SGRLocalAlbumKey(uri)];
            if (!group) continue;
            SGRDiscRecord *source = [SGRDiscRecord new];
            source.local = group;
            source.uri = uri;
            source.title = localTitle(SGLocalReleaseTitle(group, SGLocalRelease(uri)[@"type"] ?: page[@"releases"][uri][@"type"]));
            source.artists = group.artist;
            source.kind = SGAlbums;
            [sources addObject:source];
        }
    }
    for (SGSpotifyRelease *source in sources) {
        if (!source.title.length) continue;
        BOOL local = [source isKindOfClass:SGRDiscRecord.class];
        if (!_pending && !local && ![_albums containsObject:source.uri] && ![_load.overflowGuests containsObject:source.uri]) continue;
        NSString *editURI = SGRReleaseEditKey(source, page[@"releases"]);
        NSDictionary *edit = page[@"releases"][editURI];
        SGRDiscRecord *item = local ? (SGRDiscRecord *)source : [SGRDiscRecord new];
        NSDictionary *release = local ? SGLocalRelease(source.uri) : nil;
        NSString *type = release[@"type"] ?: edit[@"type"] ?: item.local.releaseType;
        NSString *date = release[@"date"] ?: edit[@"date"] ?: source.date;
        item.uri = source.uri;
        item.editURI = editURI;
        item.manualRank = NSNotFound;
        item.title = source.title;
        item.image = source.image;
        if (!item.local) item.source = source;
        item.date = date;
        item.featured = source.featured;
        item.editions = source.editions;
        SGReleaseKind kind = source.kind ?: SGAlbums;
        item.kind = source.kind;
        item.shelf = type ? [kinds[type] unsignedIntegerValue] : _fullList && source.featured ? Appearances :
            _fullList && source.ep ? EPs : (ReleaseKind)kind;
        if (local) {
            NSString *placement = SGLocalShelf(item.uri, _artist);
            if ([placement isEqual:@"appears"]) {
                item.shelf = Appearances;
                item.featured = YES;
            } else if (placement && kinds[placement]) item.shelf = [kinds[placement] unsignedIntegerValue];
        }
        NSString *term = type ?: natural[@(kind)];
        NSString *label = !type && !source.kind ? nil : labels[!type && source.ep ? @"ep" : term];
        item.typeName = label;
        NSMutableArray *parts = [NSMutableArray array];
        BOOL concise = local || details == SGRReleaseTypeAndYear || (redesignedDefault && !edit && !item.featured);
        if (concise) {
            if (label) [parts addObject:label];
            if (date.length) [parts addObject:date.length > 4 ? [date substringToIndex:4] : date];
        } else {
            if (details != SGRReleaseType && date.length) [parts addObject:date];
            if ((details == SGRReleaseType || details == SGRReleaseDateAndType || type) && label) [parts addObject:label];
        }
        item.year = [parts componentsJoinedByString:concise ? @" • " : @" · "];
        NSString *category = _titles[@(item.shelf)];
        if ([type isEqual:@"single"]) category = SGL(@"settings.pixie.category.singles", @"Singles");
        else if ([type isEqual:@"ep"]) category = SGL(@"settings.pixie.category.eps", @"EPs");
        item.searchText = SGRFoldReleaseText([NSString stringWithFormat:@"%@ %@ %@ %@ %@s%@ %@", item.title, item.date ?: @"", category,
            labels[term], term, !type && (item.shelf == Singles || source.ep) ? @" eps" : @"", source.artists ?: @""]);
        items[item.uri] = item;
        if (page[@"order"]) for (NSString *uri in item.editions) aliases[uri] = item.uri;
        if ((_fullList || (_includesFeatured && item.local)) && !date.length) [undated addObject:item];
        else [projected addObject:item];
    }
    NSMutableArray *display = [NSMutableArray array];
    for (NSString *uri in page[@"order"]) {
        NSString *key = aliases[uri] ?: uri;
        SGRDiscRecord *item = items[key];
        if (!item) continue;
        item.manualRank = display.count;
        [display addObject:item];
        [items removeObjectForKey:key];
    }
    NSUInteger rank = 0;
    NSMutableArray *guests = _includesFeatured ? [NSMutableArray array] : nil;
    for (SGRDiscRecord *item in (_fullList || _includesFeatured) ? SGSpotifyLatestReleases(projected) : projected) {
        item.dateRank = rank++;
        if (items[item.uri]) [(guests && item.featured ? guests : display) addObject:item];
    }
    for (SGRDiscRecord *item in undated) if (items[item.uri]) [display addObject:item];
    if (guests) [display addObjectsFromArray:guests];
    _display = display;
}
- (void)sizeSongRows {
    _songTitleFont = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:self.traitCollection];
    _songCreditsFont = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:self.traitCollection];
    _songs.rowHeight = 2 * SGRGrid + songLineHeight(_songTitleFont) + songLineHeight(_songCreditsFont);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) return;
    if (_fullList) [self setNeedsLayout];
    if (!_songs) return;
    CGFloat before = self.height;
    [self sizeSongRows];
    [_songs reloadData];
    [self setNeedsLayout];
    if (before != self.height && _heightChanged) _heightChanged();
}
- (void)buildShelves {
    _titles = @{@(Latest):SGL(@"settings.artist.releases.latest", @"Latest releases"),
                             @(Albums):SGL(@"settings.pixie.category.albums", @"Albums"),
                             @(Singles):_fullList ? SGL(@"settings.pixie.category.singles", @"Singles") :
                                 SGL(@"settings.pixie.category.singles_eps", @"Singles & EPs"),
                             @(EPs):SGL(@"settings.pixie.category.eps", @"EPs"),
                             @(Compilations):SGL(@"settings.pixie.category.compilations", @"Compilations"),
                             @(Mixtapes):SGL(@"settings.artist.disc.mixtapes", @"Mixtapes"),
                             @(Appearances):SGL(@"settings.artist.hide.appears_on.title", @"Appears on")};
    [self projectReleases];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(colorsChanged:)
        name:SGPageThemeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRReleasePresentationDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRArtistLookDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRArtistReleaseOverridesDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    if (localLinks(_artist).count) [SGLocalMusicStore.sharedStore reload];
    if (!_fullList) [self buildSearchShelves];
    _mode = discButton(self, @selector(toggleMode), SGRPrimary());
    _reorder = discButton(self, @selector(beginReordering), SGRPrimary());
    _reorder.accessibilityLabel = reorderTitle();
    _resetOrder = discButton(self, @selector(resetOrder), SGRPrimary());
    _resetOrder.accessibilityLabel = SGL(@"settings.artist.disc.reset_order", @"Reset artist’s release order");
    [_resetOrder setImage:[UIImage systemImageNamed:@"arrow.counterclockwise"] forState:UIControlStateNormal];
    _resetOrder.tintColor = _reorder.tintColor = SGRPrimary();
    UIButton *link = _fullList ? [SGRDiscLink new] : discButton(self, @selector(linkAlbums), SGRPrimary());
    _link = link;
    link.accessibilityLabel = SGL(@"settings.artist.disc.link", @"Link local albums");
    [link setImage:[UIImage systemImageNamed:@"plus.circle"] forState:UIControlStateNormal];
    link.tintColor = SGRPrimary();
    if (_fullList) {
        [link addTarget:self action:@selector(linkAlbums) forControlEvents:UIControlEventTouchUpInside];
        [link setTitleColor:SGRPrimary() forState:UIControlStateNormal];
        link.titleLabel.font = _mode.titleLabel.font;
        link.imageView.contentMode = UIViewContentModeScaleAspectFit;
        _mode.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
        _hiddenButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _hiddenButton.accessibilityLabel = SGL(@"settings.artist.hidden_releases.title", @"Hidden releases");
        [_hiddenButton setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
        _hiddenButton.tintColor = SGRPrimary();
        [_hiddenButton addTarget:self action:@selector(showHiddenReleases) forControlEvents:UIControlEventTouchUpInside];
        _reviewButton = discButton(self, @selector(reviewReleases), SGRPrimary());
        _reviewButton.accessibilityLabel = SGL(@"settings.artist.review.title", @"Review duplicates and compilations");
        [_reviewButton setImage:[UIImage systemImageNamed:@"rectangle.on.rectangle"] forState:UIControlStateNormal];
        _reviewButton.tintColor = SGRPrimary();
        _bar = [UIView new];
        for (UIButton *button in @[link, _reorder, _resetOrder, _hiddenButton, _reviewButton, _mode]) {
            button.clipsToBounds = YES;
            [_bar addSubview:button];
        }
    } else {
        [_mode setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_reorder setImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] forState:UIControlStateNormal];
        for (UIButton *icon in @[link, _reorder, _resetOrder]) {
            NSLayoutConstraint *size = [icon.widthAnchor constraintEqualToConstant:SGRGlassCircleSize];
            size.priority = UILayoutPriorityDefaultHigh;
            size.active = YES;
        }
        UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[_search, link, _reorder, _resetOrder, _mode]];
        bar.spacing = SGRGrid;
        _bar = bar;
    }
    _all = discButton(self, @selector(toggleAll), SGRPrimary());
    _count = [UILabel new];
    _count.textColor = SGRSecondary();
    _count.font = [UIFont systemFontOfSize:14];
    _count.adjustsFontSizeToFitWidth = YES;
    _count.textAlignment = NSTextAlignmentCenter;
    _hide = discButton(self, @selector(confirmHide), UIColor.systemRedColor);
    [_hide setTitle:SGL(@"settings.artist.hidden_releases.hide.selected", @"Hide selected") forState:UIControlStateNormal];
    _songActions = [UIButton buttonWithType:UIButtonTypeSystem];
    [_songActions setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
    _songActions.tintColor = SGRPrimary();
    _songActions.accessibilityLabel = SGL(@"settings.album.hide.more.title", @"More options");
    _songActions.showsMenuAsPrimaryAction = YES;
    _songActions.menu = [self songMenu];
    _actions = [UIView new];
    for (UIView *part in @[_all, _count, _hide, _songActions]) [_actions addSubview:part];
    _actions.hidden = YES;
    _empty = [UILabel new];
    _empty.numberOfLines = 0;
    _empty.lineBreakMode = NSLineBreakByWordWrapping;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = SGRSecondary();
    _empty.font = [UIFont systemFontOfSize:15];
    for (UIView *part in @[_bar, _actions, _empty]) [self addSubview:part];
}
- (void)buildSearchShelves {
    for (ReleaseKind kind = _includesFeatured ? Latest : Albums; kind <= Appearances; kind++) {
        if (kind == EPs) continue;
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.baseForegroundColor = SGRPrimary();
        if (kind != Latest) config.image = [UIImage systemImageNamed:@"chevron.forward"];
        config.imagePlacement = NSDirectionalRectEdgeTrailing;
        config.imagePadding = SGRGrid / 2;
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
        config.attributedTitle = [[NSAttributedString alloc] initWithString:_titles[@(kind)]
            attributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:20]}];
        UIButton *heading = [UIButton buttonWithConfiguration:config primaryAction:nil];
        heading.tag = kind;
        heading.isAccessibilityElement = YES;
        heading.accessibilityLabel = _titles[@(kind)];
        heading.accessibilityTraits = kind == Latest ? UIAccessibilityTraitHeader : UIAccessibilityTraitButton | UIAccessibilityTraitHeader;
        heading.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        if (kind == Latest) heading.userInteractionEnabled = NO;
        else [heading addTarget:self action:@selector(showAll) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:heading];
        SGRDiscFlow *flow = [SGRDiscFlow new];
        UICollectionView *shelf = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:flow];
        shelf.tag = kind;
        shelf.backgroundColor = UIColor.clearColor;
        shelf.showsHorizontalScrollIndicator = NO;
        shelf.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [shelf registerClass:SGRDiscCard.class forCellWithReuseIdentifier:@"release"];
        [self configureList:shelf];
        [self addSubview:shelf];
    }
    _search = [UISearchTextField new];
    _search.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _search.textColor = SGRPrimary();
    _search.tintColor = SGRAccent();
    _search.accessibilityLabel = _search.placeholder = SGL(@"settings.artist.hidden_releases.search", @"Release, song, artist, year or type");
    _search.clearButtonMode = UITextFieldViewModeWhileEditing;
    _search.returnKeyType = UIReturnKeySearch;
    [_search addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged | UIControlEventEditingDidEnd];
    [_search addTarget:_search action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    _songs = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _songs.backgroundColor = UIColor.clearColor;
    _songs.separatorStyle = UITableViewCellSeparatorStyleNone;
    _songs.scrollsToTop = NO;
    _songs.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self sizeSongRows];
    _songs.dataSource = self;
    _songs.delegate = self;
    [_songs registerClass:SGRDiscSongCell.class forCellReuseIdentifier:@"song"];
    [self addSubview:_songs];
    _showAll = discButton(self, @selector(showAll), SGRPrimary());
    [_showAll setTitle:SGL(@"settings.home.show_all", @"Show all") forState:UIControlStateNormal];
    [self addSubview:_showAll];
}
- (void)filterHidden:(NSDictionary *)hidden latest:(NSString *)latest {
    BOOL changed = ![_hidden isEqual:hidden] || (_invalidated && _refilling);
    if (!_records || (_bar && !_invalidated && !changed && (_latestURI == latest || [_latestURI isEqual:latest]))) return;
    _latestURI = latest;
    if (!_bar) [self buildShelves];
    _hidden = [hidden copy];
    _invalidated = NO;
    if (_profileRows && changed) {
        if (!_tokens.count && !_refilling) [self saveShelfOffsets];
        _refilling = YES;
        [self loadProfile:nil];
        if (!_refilling) return;
    } else [self loadSearch];
    [self refresh];
}
- (void)queueTracks {
    _searchingAlbums = NO;
    if (!_tracks) _tracks = [NSMutableDictionary dictionary];
    NSUInteger remaining = searchTrackLimit - _tracks.count;
    NSMutableOrderedSet *uris = [NSMutableOrderedSet orderedSet];
    NSUInteger longest = 0;
    for (SGSpotifyRelease *item in _records) {
        if (!item.tracks.count || !item.title.length) _partial = YES;
        longest = MAX(longest, item.tracks.count);
    }
    // Give every release a turn before a large box set can consume the budget.
    for (NSUInteger i = 0; i < longest && uris.count <= remaining; i++) {
        for (SGSpotifyRelease *item in _records)
            if (i < item.tracks.count && !_tracks[item.tracks[i]]) [uris addObject:item.tracks[i]];
    }
    if (uris.count > remaining) _partial = YES;
    _pending = SGSpotifyReleaseBatches([uris.array subarrayWithRange:NSMakeRange(0, MIN(uris.count, remaining))], trackBatchSize);
    [self projectReleases];
}
- (void)loadSearch {
    if (_invalidated || !_tokens.count || _cancel) return;
    if (!_pending) {
        _searchingAlbums = YES;
        NSMutableArray *missing = [NSMutableArray array];
        for (SGSpotifyRelease *item in _records) {
            if (item.hydrated || (item.tracks.count && item.title.length && (!item.featured || item.date.length))) continue;
            if (missing.count == SGReleaseAlbumLookupLimit) { _partial = YES; break; }
            [missing addObject:item.uri];
        }
        _pending = SGSpotifyReleaseBatches(missing, SGSpotifyAlbumBatchSize);
        if (_pending.count) [self projectReleases];
    }
    if (!_pending.count && _searchingAlbums) [self queueTracks];
    NSArray *batch = _pending.firstObject;
    if (!batch) return;
    if (_requests == searchRequestLimit) {
        _partial = YES;
        [_pending removeAllObjects];
        return;
    }
    NSUInteger request = ++_requests;
    BOOL songs = !_searchingAlbums;
    NSData *ask = SGSpotifyExtensionRequest(batch, @[@(songs ? SGSpotifyTrackV4 : SGSpotifyAlbumV4)]);
    __weak SGRArtistDiscography *weakSelf = self;
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, ask, ^(NSData *data, NSInteger status, NSError *error) {
        NSSet *wanted = [NSSet setWithArray:batch];
        NSMutableDictionary *loaded = [NSMutableDictionary dictionary];
        if (!error && status == 200) {
            if (songs) {
                SGSpotifyVisitTracks(data, wanted, ^BOOL(NSString *uri, NSArray *fields) {
                    NSString *title = SGPBText(SGPBFirst(fields, 2));
                    if (!title.length || ![SGSpotifyEntityURI(fields, @"track") isEqual:uri]) return NO;
                    SGSpotifyCredit *track = [SGSpotifyCredit new];
                    track.uri = uri;
                    track.title = title;
                    [track readArtists:[SGTrackFields(fields, 4, 2) arrayByAddingObjectsFromArray:SGTrackFields(fields, 32, 2)]];
                    loaded[uri] = track;
                    return NO;
                });
            } else [loaded addEntriesFromDictionary:SGSpotifyReleaseAlbums(data, wanted, YES)];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *owner = weakSelf;
            if (!owner || owner->_invalidated || request != owner->_requests || !owner->_cancel) return;
            owner->_cancel = nil;
            [owner->_pending removeObjectAtIndex:0];
            if (!SGSpotifySplitReleaseBatch(owner->_pending, batch, error)) {
                if (loaded.count < batch.count) owner->_partial = YES;
                if (songs) [owner->_tracks addEntriesFromDictionary:loaded];
                else for (SGSpotifyRelease *item in owner->_records) {
                    SGSpotifyRelease *detail = loaded[item.uri];
                    if (!detail) continue;
                    [item mergeAlbum:detail creditsOnly:[owner->_albums containsObject:item.uri]];
                }
            }
            if (!owner->_tokens.count) return;
            [owner loadSearch];
            [owner refresh];
        });
    });
}
- (void)saveShelfOffsets {
    _offsets = [NSMutableDictionary dictionary];
    for (UICollectionView *rail in self.subviews)
        if ([rail isKindOfClass:UICollectionView.class] && !rail.hidden)
            _offsets[@(rail.tag)] = [NSValue valueWithCGPoint:rail.contentOffset];
}
- (void)searchChanged {
    if (_search.markedTextRange) return;
    NSArray *tokens = SGRReleaseTokens(_search.text);
    if ([_tokens isEqualToArray:tokens] || (!_tokens.count && !tokens.count)) return;
    if (!_tokens.count && tokens.count) [self saveShelfOffsets];
    [self cancelTrackAction];
    _tokens = tokens;
    _songSelection = nil;
    if (_filteredSelection) _selection = nil;
    [self loadSearch];
    _songs.contentOffset = CGPointZero;
    [self refresh];
    if (!_tokens.count) _offsets = nil;
}
static NSSet<NSString *> *visibleReleaseURIs(NSDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *sections) {
    NSMutableSet *uris = [NSMutableSet set];
    for (NSArray *shelf in sections.allValues)
        for (SGRDiscRecord *release in shelf) [uris addObject:release.uri];
    return uris;
}
- (void)refresh {
    [self cancelDrag];
    CGFloat previous = self.height;
    BOOL hidLatest = self.hidesNativeLatest;
    NSMutableDictionary *sections = [NSMutableDictionary dictionary];
    NSMutableArray *results = [NSMutableArray array];
    NSMutableDictionary *contexts = [NSMutableDictionary dictionary];
    BOOL available = _refilling && (_tokens.count || _selection);
    BOOL showLatest = !_tokens.count && !_filter && !SGHidden(SGRKeyArtistHideLatest);
    SGRDiscRecord *nativeLatest = nil;
    SGRDiscRecord *own = nil;
    NSMutableArray<SGRDiscRecord *> *guests = showLatest && _includesFeatured ? [NSMutableArray array] : nil;
    NSMutableIndexSet *primaryShelves = [NSMutableIndexSet indexSet];
    NSSet *hidden = [NSSet setWithArray:_hidden.allKeys];
    for (SGRDiscRecord *item in _display) {
        if ([item hiddenBy:hidden]) continue;
        ReleaseKind shelf = item.shelf;
        if (_filter == Compilations && [self isCompilation:item]) shelf = Compilations;
        if (_filter && shelf != _filter && !(_filter == Singles && shelf == EPs)) continue;
        BOOL displayed = item.local || [_albums containsObject:item.uri];
        if (showLatest && _includesFeatured && item.date.length) {
            if (item.featured) {
                if (displayed || [_load.overflowGuests containsObject:item.uri]) [guests addObject:item];
            } else if (displayed && (!own || item.dateRank < own.dateRank)) own = item;
        }
        if (!displayed && !_tokens.count) continue;
        if (displayed) available = YES;
        BOOL match = NO;
        if (_tokens.count) for (SGLocalMusicSong *song in item.local.songs) {
            if (!SGRReleaseContainsTokens(SGRFoldReleaseText([NSString stringWithFormat:@"%@ %@ %@", song.title, song.performer, song.artist]), _tokens)) continue;
            SGRLocalSongCredit *track = [SGRLocalSongCredit new];
            track.uri = [@"file:" stringByAppendingString:song.name];
            track.title = song.explicitSong ? [@"[E]  " stringByAppendingString:song.title] : song.title;
            track.artists = song.performer;
            track.albumKey = item.local.key;
            [results addObject:track];
            contexts[track.uri] = item.title;
            match = YES;
        }
        if (_tokens.count && _tracks.count) for (NSString *uri in item.source.tracks) {
            SGSpotifyCredit *track = _tracks[uri];
            if (!track || (item.featured && ![track.artistIDs containsObject:_artist])) continue;
            NSString *text = SGRFoldReleaseText([NSString stringWithFormat:@"%@ %@", track.title, track.artists]);
            if (!SGRReleaseContainsTokens(text, _tokens)) continue;
            match = YES;
            if (!contexts[uri]) {
                [results addObject:track];
                contexts[uri] = item.title;
            }
        }
        // ArtistV4 establishes album membership; track credits only qualify individual songs.
        if (!match) match = SGRReleaseContainsTokens(item.searchText, _tokens);
        if (!match) continue;
        if (!item.featured) [primaryShelves addIndex:shelf];
        if (showLatest && _latestURI && [item.editions containsObject:_latestURI]) nativeLatest = item;
        NSNumber *key = @(shelf);
        if (!sections[key]) sections[key] = [NSMutableArray array];
        [sections[key] addObject:item];
    }
    _showsLatest = NO;
    NSMutableArray *latest = guests.count ? [NSMutableArray array] : nil;
    if (own) [latest addObject:own];
    for (SGRDiscRecord *guest in SGSpotifyLatestReleases(guests)) {
        if (latest.count == SGReleaseShelfLimit) break;
        if (own && guest.dateRank > own.dateRank && !(own.date.length == 10 && [guest.date isEqual:own.date])) break;
        [latest addObject:guest];
        _showsLatest = YES;
    }
    if (_showsLatest) {
        sections[@(Latest)] = [latest sortedArrayUsingComparator:^NSComparisonResult(SGRDiscRecord *a, SGRDiscRecord *b) {
            if (a.manualRank != b.manualRank) return a.manualRank < b.manualRank ? NSOrderedAscending : NSOrderedDescending;
            return [@(a.dateRank) compare:@(b.dateRank)];
        }];
    } else if (_fullList && nativeLatest) {
        sections[@(Latest)] = @[nativeLatest];
    }
    NSArray *promoted = sections[@(Latest)];
    if (!promoted && nativeLatest && !_selection) promoted = @[nativeLatest];
    for (SGRDiscRecord *item in promoted) {
        NSNumber *key = @(item.shelf);
        [sections[key] removeObjectIdenticalTo:item];
        if (![sections[key] count]) [sections removeObjectForKey:key];
    }
    if (!_fullList) {
        if (SGHidden(SGRKeyArtistHideAlbums)) [sections removeObjectForKey:@(Albums)];
        if (SGHidden(SGRKeyArtistHideSingles)) {
            [sections removeObjectForKey:@(Singles)];
            [sections removeObjectForKey:@(EPs)];
        }
        if (SGHidden(SGRKeyArtistHideCompilations)) [sections removeObjectForKey:@(Compilations)];
        if (SGHidden(SGRKeyArtistHideAppears)) [sections removeObjectForKey:@(Appearances)];
        if (nativeLatest && !_showsLatest && _selection && !sections[@(nativeLatest.shelf)])
            sections[@(nativeLatest.shelf)] = @[nativeLatest];
        _showAll.hidden = _showsLatest ? sections.count != 1 : !nativeLatest || sections.count != 0;
    }
    if (!available) {
        _selection = nil;
        _tokens = nil;
        _offsets = nil;
        _search.text = @"";
        [_search resignFirstResponder];
        [sections removeAllObjects];
        [results removeAllObjects];
        [contexts removeAllObjects];
    }
    _matches = visibleReleaseURIs(sections);
    [_selection intersectSet:_matches];
    NSDictionary *old = _sections;
    NSIndexSet *oldPrimaryShelves = _primaryShelves;
    _sections = sections;
    _primaryShelves = primaryShelves;
    _bar.hidden = !_fullList && !available && !localLinks(_artist).count;
    _search.enabled = _mode.enabled = available;
    _results = results;
    _contexts = contexts;
    NSMutableArray *selectable = [NSMutableArray array];
    for (SGSpotifyCredit *track in results)
        if (SGSpotifyValidURI(track.uri, @"track")) [selectable addObject:track.uri];
    _selectableSongs = selectable;
    if (!_selectableSongs.count) _songSelection = nil;
    else if (_songSelection) [_songSelection intersectSet:[NSSet setWithArray:_selectableSongs]];
    _songs.hidden = !available || !results.count;
    NSString *message = !available && !_bar.hidden && localLinks(_artist).count ?
        SGL(@"settings.artist.disc.missing", @"Files unavailable") : nil;
    if (available && _tokens.count) {
        if (_cancel) message = SGL(@"settings.artist.disc.loading", @"Searching songs and collaborations…");
        else {
            if (!_matches.count && !results.count)
                message = [NSString stringWithFormat:SGL(@"liked.search.no_results", @"No results found for “%@”."), _search.text];
            if (_partial) {
                NSString *notice = SGL(@"settings.artist.disc.partial", @"Only some songs and collaborations were searched.");
                message = message ? [NSString stringWithFormat:@"%@\n%@", message, notice] : notice;
            }
        }
    }
    _empty.hidden = !message;
    _empty.text = message;
    _messageHeight = [self messageHeight];
    if (_fullList) {
        NSMutableArray *categories = [NSMutableArray array];
        for (NSNumber *category in [self fullCategories]) if (sections[category]) [categories addObject:category];
        _categories = categories;
        if (!_committingList) [_fullList reloadData];
    }
    for (UIView *part in self.subviews) {
        if (!part.tag) continue;
        NSNumber *key = @(part.tag);
        part.hidden = !sections[key];
        if (![part isKindOfClass:UICollectionView.class]) continue;
        UICollectionView *rail = (id)part;
        BOOL creditChanged = !part.hidden && [oldPrimaryShelves containsIndex:part.tag] != [primaryShelves containsIndex:part.tag];
        if (rail != _committingList && (creditChanged || (old[key] != sections[key] && ![old[key] isEqual:sections[key]])))
            [rail reloadData];
        if (!_tokens.count && _offsets[key] && !part.hidden) {
            [rail layoutIfNeeded];
            CGPoint point = _offsets[key].CGPointValue;
            point.x = MIN(point.x, MAX(0, rail.contentSize.width - rail.bounds.size.width));
            rail.contentOffset = point;
        }
    }
    [self updateSelection];
    [_songs reloadData];
    if ((previous != self.height || hidLatest != self.hidesNativeLatest) && _heightChanged) _heightChanged();
}
- (UIMenu *)selectionMenu {
    __weak SGRArtistDiscography *weakSelf = self;
    return [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.artist.disc.select_songs", @"Select songs")
            image:[UIImage systemImageNamed:@"music.note"] identifier:nil handler:^(UIAction *action) {
                [weakSelf beginSelection:YES];
            }],
        [UIAction actionWithTitle:SGL(@"settings.artist.disc.select_releases", @"Select releases")
            image:[UIImage systemImageNamed:@"square.stack"] identifier:nil handler:^(UIAction *action) {
                [weakSelf beginSelection:NO];
            }]
    ]];
}
- (UIMenu *)songMenu {
    __weak SGRArtistDiscography *weakSelf = self;
    return [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
            image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
                [weakSelf performTrackAction:DiscQueue];
            }],
        [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
            image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
                [weakSelf performTrackAction:DiscPlaylist];
            }],
        [UIAction actionWithTitle:SGL(@"album.search.like", @"Add to Liked Songs")
            image:[UIImage systemImageNamed:@"heart"] identifier:nil handler:^(UIAction *action) {
                [weakSelf performTrackAction:DiscLike];
            }]
    ]];
}
- (void)songActionFailed {
    [SGGlassNotice showIn:self.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                   detail:nil symbol:@"exclamationmark.circle"];
}
- (void)cancelTrackAction {
    _actionSelection = nil;
    if (_cancelAlbums) _cancelAlbums();
    _cancelAlbums = nil;
}
- (void)restoreTrackActions {
    [self cancelTrackAction];
    [self updateSelection];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window && _reordering) [self toggleMode];
    if (!self.window && _actionSelection) [self restoreTrackActions];
}
- (BOOL)trackActionPageActive {
    if (!self.window || ![self currentArtist:NULL]) return NO;
    if (!_fullList) return YES;
    UIViewController *entry = releasesEntry(_controller);
    return entry && entry.navigationController.visibleViewController == entry;
}
- (BOOL)activeSelection:(id)selection {
    if (_actionSelection != selection) return NO;
    if ([self trackActionPageActive]) return YES;
    [self restoreTrackActions];
    return NO;
}
- (BOOL)finishSelection:(id)selection success:(BOOL)success {
    if (![self activeSelection:selection]) return NO;
    if (success) [self endSelection];
    else [self restoreTrackActions];
    return YES;
}
- (void)submitTracks:(NSArray<NSString *> *)tracks action:(DiscAction)action {
    id selection = _actionSelection;
    if (action == DiscPlaylist) {
        BOOL opened = SGAddTracksToPlaylist(tracks);
        if ([self finishSelection:selection success:opened] && !opened) [self songActionFailed];
        return;
    }
    __weak SGRArtistDiscography *weakSelf = self;
    if (action == DiscQueue) {
        SGQueueTracksWithConfirmation(tracks, self.window, ^BOOL(BOOL queued) {
            return [weakSelf finishSelection:selection success:queued];
        });
        return;
    }
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in tracks) [urls addObject:[NSURL URLWithString:uri]];
    if (!SGAddLikedTracks(urls, ^(BOOL added) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *view = weakSelf;
            if (![view finishSelection:selection success:added]) return;
            if (!added) { [view songActionFailed]; return; }
            [SGGlassNotice showIn:view.window title:SGL(@"liked.added", @"Added to Liked Songs") detail:nil symbol:@"heart.fill"];
        });
    }) && [self finishSelection:selection success:NO]) [self songActionFailed];
}
- (void)resolveAlbums:(NSArray<SGSpotifyRelease *> *)albums pending:(NSMutableArray *)pending action:(DiscAction)action {
    NSArray *batch = pending.firstObject;
    id selection = _actionSelection;
    if (!batch) {
        NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
        for (SGSpotifyRelease *album in albums) [tracks addObjectsFromArray:album.tracks];
        [self submitTracks:tracks.array action:action];
        return;
    }
    [pending removeObjectAtIndex:0];
    NSData *request = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyAlbumV4)]);
    __weak SGRArtistDiscography *weakSelf = self;
    _cancelAlbums = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, request, ^(NSData *data, NSInteger status, NSError *error) {
        NSDictionary *loaded = !error && status == 200 ? SGSpotifyReleaseAlbums(data, [NSSet setWithArray:batch], YES) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *view = weakSelf;
            if (![view activeSelection:selection]) return;
            view->_cancelAlbums = nil;
            if (!SGSpotifySplitReleaseBatch(pending, batch, error)) {
                for (SGSpotifyRelease *album in albums) {
                    SGSpotifyRelease *detail = loaded[album.uri];
                    if (detail.tracks.count) album.tracks = detail.tracks;
                }
                for (NSString *uri in batch) {
                    SGSpotifyRelease *detail = loaded[uri];
                    if (detail.tracks.count) continue;
                    [view finishSelection:selection success:NO];
                    [SGGlassNotice showIn:view.window title:SGL(@"bulk.load_error", @"Spotify could not load the complete track list. Try again.")
                                   detail:nil symbol:@"exclamationmark.circle"];
                    return;
                }
            }
            [view resolveAlbums:albums pending:pending action:action];
        });
    });
}
- (void)performTrackAction:(DiscAction)action {
    if (_actionSelection || ![self trackActionPageActive]) return;
    if (_songSelection.count) {
        _actionSelection = [_songSelection copy];
        [self updateSelection];
        [self submitTracks:_songSelection.array action:action];
        return;
    }
    NSMutableOrderedSet *albums = [NSMutableOrderedSet orderedSet];
    for (NSNumber *category in [self fullCategories])
        for (SGRDiscRecord *item in _sections[category])
            if (!item.local && [_selection containsObject:item.uri]) [albums addObject:item.source];
    if (!albums.count) return;
    _actionSelection = [_selection copy];
    [self updateSelection];
    NSMutableArray *missing = [NSMutableArray array];
    for (SGSpotifyRelease *album in albums)
        if (!album.tracks.count) [missing addObject:album.uri];
    [self resolveAlbums:albums.array pending:SGSpotifyReleaseBatches(missing, SGSpotifyAlbumBatchSize) action:action];
}
- (void)updateSelection {
    BOOL selecting = _selection || _songSelection;
    BOOL available = NO;
    for (NSNumber *key in _sections) if ([self canReorderShelf:key.integerValue]) { available = YES; break; }
    if (!available) _reordering = NO;
    _reorder.hidden = _reordering || !available;
    _resetOrder.hidden = !_reordering || !SGRArtistReleaseOverrides(_artist)[@"order"];
    BOOL hideLink = _reordering || SGHidden(SGRKeyArtistHideLinkAlbums);
    if (_link.hidden != hideLink) {
        _link.hidden = hideLink;
        if (hideLink) {
            if (!_fullList) [_link removeFromSuperview];
            _link.frame = CGRectZero;
        } else if (!_fullList) {
            _link.tintColor = SGRPrimary();
            [(UIStackView *)_bar insertArrangedSubview:_link atIndex:1];
        }
    }
    _hiddenButton.hidden = _reordering || !_hidden.count;
    _reviewButton.hidden = _reordering || selecting;
    if (_actionSelection && ![_actionSelection isEqual:_selection ?: (id)_songSelection]) [self cancelTrackAction];
    if (_fullList && _compact != [self compactRows])
        [_fullList setCollectionViewLayout:[self releaseLayout] animated:NO];
    _actions.hidden = !selecting;
    _mode.menu = !selecting && _selectableSongs.count ? [self selectionMenu] : nil;
    _mode.showsMenuAsPrimaryAction = _mode.menu != nil;
    [_mode setTitle:_reordering ? SGL(@"common.done", @"Done") : discModeTitle(selecting) forState:UIControlStateNormal];
    _all.enabled = !_actionSelection && (_songSelection ? _selectableSongs.count > 0 : _matches.count > 0);
    BOOL all = _songSelection ? _songSelection.count == _selectableSongs.count :
        _selection && _matches.count && [_matches isSubsetOfSet:_selection];
    [_all setTitle:all ? SGL(@"liked.none", @"Deselect All") : SGL(@"liked.all", @"Select All") forState:UIControlStateNormal];
    _count.text = _songSelection ? [NSString stringWithFormat:SGL(@"liked.selected", @"Selected: %lu"), (unsigned long)_songSelection.count]
        : _selection.count == 1 ? SGL(@"settings.artist.hidden_releases.selected_one", @"1 release selected")
        : [NSString stringWithFormat:SGL(@"settings.pixie.artist.selected_releases", @"%lu releases selected"), (unsigned long)_selection.count];
    _hide.hidden = _songSelection != nil;
    _hide.enabled = !_actionSelection && _selection.count > 0;
    BOOL canSubmit = _songSelection.count > 0;
    for (NSString *uri in _selection)
        if (!SGRLocalAlbumKey(uri)) { canSubmit = YES; break; }
    _songActions.enabled = !_actionSelection && canSubmit;
    _songs.userInteractionEnabled = !_selection;
    _songs.alpha = _selection ? 0.45 : 1;
    for (UICollectionView *rail in self.subviews)
        if ([rail isKindOfClass:UICollectionView.class] && !rail.hidden) {
            rail.alpha = _songSelection ? 0.45 : 1;
            for (SGRDiscCard *card in rail.visibleCells) [card updateCheck];
        }
    [self setNeedsLayout];
}
- (void)selectionModeChanged {
    if (_latestURI && !_fullList) {
        [self refresh];
        return;
    }
    [self updateSelection];
    [_songs reloadData];
    if (_heightChanged) _heightChanged();
}
- (void)beginSelection:(BOOL)songs {
    if (_reordering || _selection || _songSelection || ![self currentArtist:NULL]) return;
    if (songs) {
        if (!_selectableSongs.count) return;
        _songSelection = [NSMutableOrderedSet orderedSet];
    } else {
        _filteredSelection = _tokens.count > 0;
        _selection = [NSMutableSet set];
    }
    [_search resignFirstResponder];
    [self selectionModeChanged];
}
- (void)endSelection {
    [self cancelTrackAction];
    _selection = nil;
    _songSelection = nil;
    [self selectionModeChanged];
}
- (void)toggleMode {
    if (_reordering) {
        [self cancelDrag];
        _reordering = NO;
        [self updateSelection];
    } else if (_selection || _songSelection) [self endSelection];
    else if (!_mode.menu) [self beginSelection:NO];
}
- (BOOL)canActOnRelease:(NSString *)uri {
    return !_reordering && [_matches containsObject:uri] && [self currentArtist:NULL];
}
- (void)selectHeld:(NSString *)uri {
    if (_actionSelection || ![self canActOnRelease:uri]) return;
    if (!_selection) [self beginSelection:NO];
    [_selection addObject:uri];
    [self updateSelection];
}
static void editDate(NSString *artist, NSString *uri, UIView *anchor) {
    NSDictionary *edit = SGRArtistReleaseOverrides(artist)[@"releases"][uri];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.disc.date", @"Release date")
        message:SGL(@"settings.artist.disc.format", @"YYYY or YYYY-MM-DD. Leave blank to reset.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.text = edit[@"date"];
        field.placeholder = SGL(@"menu.default", @"Default");
    }];
    UITextField *input = alert.textFields.firstObject;
    __block NSString *date = input.text;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            SGRArtistSetRelease(artist, uri, date.length ? date : nil, edit[@"type"]);
        }];
    [input addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UITextField *field = action.sender;
        date = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        save.enabled = !date.length || SGRReleaseDateValid(date);
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:save];
    presentEditor(alert, anchor);
}
static void editType(NSString *artist, SGRDiscRecord *item, UIView *anchor) {
    NSDictionary *edit = SGRArtistReleaseOverrides(artist)[@"releases"][item.editURI];
    NSDictionary *labels = SGRReleaseTypeLabels();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.disc.type", @"Release type")
        message:item.title preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *type in [@[@""] arrayByAddingObjectsFromArray:SGRReleaseTypes()]) {
        NSString *title = labels[type] ?: SGL(@"menu.default", @"Default");
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGRArtistSetRelease(artist, item.editURI, edit[@"date"], type.length ? type : nil);
        }]];
    }
    presentEditor(sheet, anchor);
}
- (BOOL)canReorderShelf:(NSInteger)tag {
    return !_invalidated && !_tokens.count && !_selection && !_songSelection && _sections[@(tag)].count >= 2;
}
- (void)beginReordering {
    if (_reorder.hidden || ![self currentArtist:NULL]) return;
    [_search resignFirstResponder];
    _reordering = YES;
    [self updateSelection];
}
- (void)resetOrder {
    if (_reordering && [self currentArtist:NULL]) SGRArtistSetReleaseOrder(_artist, nil);
}
- (void)configureList:(UICollectionView *)list {
    list.dataSource = self;
    list.delegate = self;
    UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dragRelease:)];
    drag.minimumPressDuration = 0;
    drag.delegate = self;
    [list addGestureRecognizer:drag];
    [list.panGestureRecognizer requireGestureRecognizerToFail:drag];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (!_reordering || _movingList) return NO;
    UICollectionView *list = (id)gesture.view;
    NSIndexPath *path = [list indexPathForItemAtPoint:[touch locationInView:list]];
    SGRDiscCard *card = path ? (id)[list cellForItemAtIndexPath:path] : nil;
    return card && !card.handle.hidden && [card.handle pointInside:[touch locationInView:card.handle] withEvent:nil];
}
- (void)finishDrag:(BOOL)commit {
    UICollectionView *list = _movingList;
    _movingList = nil;
    _lifted.contentView.backgroundColor = nil;
    _lifted = nil;
    _feedback = nil;
    _dragTarget = nil;
    if (commit) {
        _committingList = list;
        [list endInteractiveMovement];
        _committingList = nil;
    } else [list cancelInteractiveMovement];
}
- (void)cancelDrag {
    if (_movingList) [self finishDrag:NO];
}
- (void)dragRelease:(UILongPressGestureRecognizer *)drag {
    UICollectionView *list = (id)drag.view;
    CGPoint point = [drag locationInView:list];
    if (drag.state == UIGestureRecognizerStateBegan) {
        NSIndexPath *path = [list indexPathForItemAtPoint:point];
        if (!path || _movingList || ![self collectionView:list canMoveItemAtIndexPath:path]) return;
        SGRDiscCard *card = (id)[list cellForItemAtIndexPath:path];
        _dragOffset = CGPointMake(card.center.x - point.x, card.center.y - point.y);
        card.contentView.backgroundColor = [SGRPrimary() colorWithAlphaComponent:0.16];
        if (![list beginInteractiveMovementForItemAtIndexPath:path]) {
            card.contentView.backgroundColor = nil;
            return;
        }
        _lifted = card;
        _movingList = list;
        _dragTarget = path;
        _feedback = [UISelectionFeedbackGenerator new];
        [_feedback selectionChanged];
    } else if (_movingList == list) {
        if (drag.state == UIGestureRecognizerStateChanged) {
            [list updateInteractiveMovementTargetPosition:CGPointMake(point.x + _dragOffset.x, point.y + _dragOffset.y)];
        } else [self finishDrag:drag.state == UIGestureRecognizerStateEnded && [self currentArtist:NULL]];
    }
}
- (BOOL)collectionView:(UICollectionView *)list canMoveItemAtIndexPath:(NSIndexPath *)path {
    if (!_reordering || ![self currentArtist:NULL]) return NO;
    return [self canReorderShelf:_fullList ? _categories[path.section].integerValue : list.tag];
}
- (NSIndexPath *)collectionView:(UICollectionView *)list targetIndexPathForMoveOfItemFromOriginalIndexPath:(NSIndexPath *)from
             atCurrentIndexPath:(NSIndexPath *)current toProposedIndexPath:(NSIndexPath *)proposed {
    NSInteger last = [self collectionView:list numberOfItemsInSection:from.section] - 1;
    NSInteger item = proposed.section < from.section ? 0 : proposed.section > from.section ? last : MIN(proposed.item, last);
    NSIndexPath *target = [NSIndexPath indexPathForItem:item inSection:from.section];
    if (_movingList == list && ![_dragTarget isEqual:target]) {
        _dragTarget = target;
        [_feedback selectionChanged];
    }
    return target;
}
static void moveRelease(NSString *artist, NSArray<SGRDiscRecord *> *items, NSUInteger from, NSUInteger to) {
    NSMutableArray *shelf = [[items valueForKey:@"uri"] mutableCopy];
    [shelf removeObjectAtIndex:from];
    [shelf insertObject:items[from].uri atIndex:to];
    NSMutableDictionary *canonical = [NSMutableDictionary dictionary];
    for (SGRDiscRecord *record in items) {
        canonical[record.uri] = record.uri;
        for (NSString *edition in record.editions) canonical[edition] = record.uri;
    }
    // Latest interleaves shelves. Refill only the slots belonging to this visible shelf.
    NSMutableArray *order = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSEnumerator *moved = shelf.objectEnumerator;
    for (NSString *uri in SGRArtistReleaseOverrides(artist)[@"order"]) {
        NSString *key = canonical[uri];
        if (!key) [order addObject:uri];
        else if (![seen containsObject:key]) {
            [seen addObject:key];
            [order addObject:moved.nextObject];
        }
    }
    [order addObjectsFromArray:moved.allObjects];
    NSMutableArray *local = [NSMutableArray array];
    for (NSString *uri in order) if (SGRLocalAlbumKey(uri)) [local addObject:uri];
    if (local.count) SGRArtistSetLocalAlbums(artist, local, YES);
    SGRArtistSetReleaseOrder(artist, order);
}
- (void)collectionView:(UICollectionView *)list moveItemAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (from.section != to.section || from.item == to.item || ![self collectionView:list canMoveItemAtIndexPath:from]) return;
    NSNumber *key = _fullList ? _categories[from.section] : @(list.tag);
    NSArray *before = _sections[key];
    moveRelease(_artist, before, from.item, to.item);
    if (_committingList && before == _sections[key])
        dispatch_async(dispatch_get_main_queue(), ^{ [list reloadData]; });
}
- (NSArray<SGRDiscRecord *> *)editableShelf:(NSInteger)tag {
    if (tag != Latest && (_tokens.count || (_latestURI && !_showsLatest))) {
        NSSet *hidden = [NSSet setWithArray:_hidden.allKeys];
        NSMutableArray *category = [NSMutableArray array];
        for (SGRDiscRecord *item in _display) {
            if (item.shelf != (ReleaseKind)tag || [item hiddenBy:hidden]) continue;
            if (item.local || [_albums containsObject:item.uri] || [_matches containsObject:item.uri]) [category addObject:item];
        }
        return category;
    }
    return _sections[@(tag)];
}
static void editRelease(NSString *artist, SGRDiscRecord *item, NSArray *items, UIView *anchor, SGRArtistDiscography *owner, NSInteger tag) {
    NSString *uri = item.uri;
    NSDictionary *page = SGRArtistReleaseOverrides(artist);
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.title message:item.year
        preferredStyle:UIAlertControllerStyleActionSheet];
    void (^option)(NSString *, dispatch_block_t) = ^(NSString *title, dispatch_block_t run) {
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            run();
        }]];
    };
    if (item.local) option(SGL(@"settings.artist.disc.edit", @"Edit release"), ^{ SGLocalEditRelease(SGTopController(), item.local); });
    else {
        option(SGL(@"settings.artist.disc.date", @"Release date"), ^{ editDate(artist, item.editURI, anchor); });
        option(SGL(@"settings.artist.disc.type", @"Release type"), ^{ editType(artist, item, anchor); });
    }
    NSUInteger index = [items indexOfObjectIdenticalTo:item];
    void (^move)(NSUInteger) = ^(NSUInteger destination) {
        moveRelease(artist, items, index, destination);
    };
    if (index != NSNotFound) {
        if ([owner canReorderShelf:tag] && [owner->_sections[@(tag)] containsObject:item])
            option(reorderTitle(), ^{ [owner beginReordering]; });
        if (index) option(SGL(@"settings.artist.disc.earlier", @"Move earlier"), ^{ move(index - 1); });
        if (index + 1 < items.count) option(SGL(@"settings.artist.disc.later", @"Move later"), ^{ move(index + 1); });
    }
    if (page[@"releases"][item.editURI]) option(SGL(@"settings.artist.disc.reset", @"Reset release details"), ^{
        SGRArtistSetRelease(artist, item.editURI, nil, nil);
    });
    if (page[@"order"]) option(SGL(@"settings.artist.disc.reset_order", @"Reset artist’s release order"), ^{
        SGRArtistSetReleaseOrder(artist, nil);
    });
    if (item.local) {
        option(SGL(@"settings.pixie.library.select", @"Select"), ^{ [owner selectHeld:uri]; });
        option(SGL(@"settings.artist.disc.unlink", @"Unlink album"), ^{
            SGRArtistSetLocalAlbums(artist, @[uri], NO);
        });
    }
    presentEditor(sheet, anchor);
}
- (void)editRelease:(NSString *)uri inShelf:(NSInteger)tag {
    if (![self canActOnRelease:uri]) return;
    NSArray *items = _sections[@(tag)];
    for (SGRDiscRecord *item in items) {
        if (![item.uri isEqual:uri]) continue;
        if (_fullList && tag == Latest) items = [self editableShelf:item.shelf];
        else if (!_fullList) items = [self editableShelf:tag];
        editRelease(_artist, item, items, _bar, self, tag);
        return;
    }
}
- (SGRDiscRecord *)recordForAlbum:(NSString *)uri {
    SGRDiscRecord *record = nil;
    for (SGRDiscRecord *item in _display) {
        if ([item.uri isEqual:uri]) return item;
        if ([item.editions containsObject:uri]) record = item;
    }
    return record;
}
- (NSDictionary *)editForAlbum:(NSString *)uri {
    SGRDiscRecord *record = [self recordForAlbum:uri];
    return SGRArtistReleaseOverrides(_artist)[@"releases"][record.editURI ?: uri];
}
- (BOOL)hidesNativeLatest {
    if (!_latestURI || _fullList) return NO;
    SGRDiscRecord *item = [self recordForAlbum:_latestURI];
    return _showsLatest || (item && [_matches containsObject:item.uri]) ||
        (_hidden.count && [item hiddenBy:[NSSet setWithArray:_hidden.allKeys]]);
}
+ (void)editNativeRelease:(NSString *)uri title:(NSString *)title artist:(NSString *)artist
                   onPage:(UIView *)page allowMoves:(BOOL)allowMoves anchor:(UIView *)anchor {
    SGRArtistDiscography *owner = (id)SGFirstView(page, ^BOOL(UIView *view) {
        return [view isKindOfClass:SGRArtistDiscography.class] && [((SGRArtistDiscography *)view).artist isEqual:artist];
    });
    SGRDiscRecord *record = [owner recordForAlbum:uri];
    NSArray *items = record && allowMoves ? [owner editableShelf:record.shelf] : @[];
    if (!record) {
        record = [SGRDiscRecord new];
        record.uri = uri;
        record.editURI = uri;
        record.title = title;
    }
    editRelease(artist, record, items, anchor, owner, record.shelf);
}
- (void)toggleAll {
    if (_songSelection) {
        if (_songSelection.count == _selectableSongs.count) [_songSelection removeAllObjects];
        else [_songSelection addObjectsFromArray:_selectableSongs];
        [_songs reloadData];
    } else if ([_matches isSubsetOfSet:_selection]) [_selection minusSet:_matches];
    else [_selection unionSet:_matches];
    [self updateSelection];
}
- (void)confirmHide {
    NSString *name;
    if (![self currentArtist:&name]) return;
    NSMutableSet *local = [NSMutableSet set];
    for (NSString *uri in _selection) if (SGRLocalAlbumKey(uri)) [local addObject:uri];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_count.text
        message:local.count ? SGL(@"settings.artist.disc.hide_local", @"Spotify releases will be hidden on this page. Local albums will be unlinked without deleting files.")
            : SGL(@"settings.artist.hidden_releases.hide.message", @"Only on this artist’s page and its Show all list. Bring it back in Screens › Artists › Hidden releases.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:_hide.currentTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (![self currentArtist:NULL] || !self.selection.count) return;
        [local intersectSet:self.selection];
        NSMutableDictionary *titles = [NSMutableDictionary dictionary];
        for (SGSpotifyRelease *item in self->_records)
            if ([self.selection containsObject:item.uri]) titles[item.uri] = item.title;
        [self endSelection];
        if (local.count) SGRArtistSetLocalAlbums(self.artist, local.allObjects, NO);
        SGRArtistSetReleasesHidden(self.artist, titles, name, YES);
    }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}
- (NSArray *)sgr_releaseTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (SGSpotifyRelease *item in _records) if (!item.featured) [titles addObject:item.title];
    return titles;
}
- (CGFloat)messageHeight {
    if (_empty.hidden) return 0;
    CGFloat width = MAX(0, self.bounds.size.width - 2 * SGRSideMargin);
    return MAX(SGRReleaseHeadingHeight, ceil([_empty sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) + 2 * SGRGrid);
}
- (CGFloat)songHeight {
    return _songs.hidden ? 0 : MIN(4, _results.count) * _songs.rowHeight;
}
- (void)setBelowNativeLatest:(BOOL)below {
    if (_belowNativeLatest == below) return;
    _belowNativeLatest = below;
    [self setNeedsLayout];
}
- (CGFloat)barInset {
    return _belowNativeLatest ? SGRGrid : 0;
}
- (CGFloat)actionsHeight {
    if (_actions.hidden) return 0;
    CGFloat width = self.bounds.size.width - 2 * SGRSideMargin;
    CGFloat needed = _all.intrinsicContentSize.width + _count.intrinsicContentSize.width + SGRGlassCircleSize + 2 * SGRGrid;
    if (!_hide.hidden) needed += _hide.intrinsicContentSize.width + SGRGrid;
    return SGRReleaseHeadingHeight + (needed > width ? ceil(_count.font.lineHeight) + SGRGrid : 0);
}
- (void)layoutActions {
    CGFloat width = _actions.bounds.size.width, height = SGRReleaseHeadingHeight;
    CGFloat top = _actions.bounds.size.height - height;
    BOOL rtl = _actions.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat gap = MIN(SGRGrid, width / 6);
    CGFloat menu = MIN(SGRGlassCircleSize, width / 3);
    CGFloat space = width - menu - gap;
    CGFloat all = _all.intrinsicContentSize.width;
    CGFloat hide = _hide.hidden ? 0 : _hide.intrinsicContentSize.width;
    if (top > 0) {
        _count.frame = CGRectMake(0, 0, width, top);
        if (hide) {
            all = floor((space - gap) * all / (all + hide));
            hide = space - gap - all;
        } else all = space;
    } else {
        CGFloat end = space - (hide ? hide + gap : 0);
        _count.frame = CGRectMake(rtl ? width - end : all + gap, 0, MAX(0, end - all - gap), height);
    }
    _all.frame = CGRectMake(rtl ? width - all : 0, top, all, height);
    _hide.frame = CGRectMake(rtl ? width - space : space - hide, top, hide, height);
    _songActions.frame = CGRectMake(rtl ? 0 : width - menu, top, menu, height);
}
- (CGFloat)height {
    if (!_bar || _bar.hidden) return 0;
    return [self barInset] + SGRReleaseHeadingHeight * (1 + (_showAll && !_showAll.hidden)) + [self actionsHeight] + _messageHeight + [self songHeight] +
        _sections.count * (SGRReleaseHeadingHeight + SGRReleaseCoverSide + SGRReleaseCaptionHeight);
}
- (void)layoutReleaseBar {
    CGFloat width = _bar.bounds.size.width, height = _bar.bounds.size.height;
    BOOL rtl = _bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (UIView *button in _bar.subviews) button.semanticContentAttribute = _bar.semanticContentAttribute;
    CGFloat gap = MIN(SGRGrid, width / 9);
    CGFloat eye = MIN(height, (width - 4 * gap) / 3);
    CGFloat icon = MIN(SGRGlassCircleSize, floor((width - 4 * gap - 2 * eye) / 3));
    NSDictionary *attributes = @{NSFontAttributeName:_mode.titleLabel.font};
    CGFloat select = [discModeTitle(NO) sizeWithAttributes:attributes].width;
    CGFloat cancel = [discModeTitle(YES) sizeWithAttributes:attributes].width;
    CGFloat title = _reordering ? _mode.intrinsicContentSize.width : ceil(MAX(select, cancel));
    CGFloat mode = MIN(MAX(height, title), width - eye - 3 * icon - 4 * gap);
    _mode.frame = CGRectMake(rtl ? 0 : width - mode, 0, mode, height);
    CGFloat end = mode + gap;
    _hiddenButton.frame = _hiddenButton.hidden ? CGRectZero : CGRectMake(rtl ? end : width - end - eye, 0, eye, height);
    if (!_hiddenButton.hidden) end += eye + gap;
    _reviewButton.frame = _reviewButton.hidden ? CGRectZero : CGRectMake(rtl ? end : width - end - icon, 0, icon, height);
    if (!_reviewButton.hidden) end += icon + gap;
    _resetOrder.frame = _resetOrder.hidden ? CGRectZero : CGRectMake(rtl ? width - icon : 0, 0, icon, height);
    if (_reordering) {
        _link.frame = _reorder.frame = CGRectZero;
        return;
    }
    CGFloat link = width - end;
    NSString *label = _link.accessibilityLabel;
    CGFloat needed = ceil([label sizeWithAttributes:attributes].width) + linkIconSide + SGRGrid;
    if (!_reorder.hidden) {
        CGFloat text = ceil([reorderTitle() sizeWithAttributes:attributes].width);
        CGFloat space = MAX(icon, text);
        BOOL compact = space + (_link.hidden ? 0 : gap + needed) > link;
        if (compact) space = icon;
        [_reorder setTitle:compact ? nil : reorderTitle() forState:UIControlStateNormal];
        [_reorder setImage:compact ? [UIImage systemImageNamed:@"arrow.up.arrow.down"] : nil forState:UIControlStateNormal];
        _reorder.frame = CGRectMake(rtl ? end : width - end - space, 0, space, height);
        link -= space + gap;
    } else _reorder.frame = CGRectZero;
    if (_link.hidden) return;
    [_link setTitle:needed <= link ? label : nil forState:UIControlStateNormal];
    _link.frame = CGRectMake(rtl ? width - link : 0, 0, link, height);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _loading.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    CGFloat y = [self barInset];
    if (!_bar || _bar.hidden) return;
    CGFloat measured = [self messageHeight];
    if (_messageHeight != measured) {
        _messageHeight = measured;
        if (_heightChanged) _heightChanged();
    }
    for (UIView *control in @[_bar, _actions, _empty]) {
        if (control.hidden) continue;
        control.semanticContentAttribute = self.semanticContentAttribute;
        CGFloat height = control == _empty ? _messageHeight : control == _actions ? [self actionsHeight] : SGRReleaseHeadingHeight;
        BOOL resized = control == _actions && control.bounds.size.height != height;
        control.frame = CGRectMake(SGRSideMargin, y, MAX(0, self.bounds.size.width - 2 * SGRSideMargin), height);
        if (control == _actions) [self layoutActions];
        if (resized && _heightChanged) _heightChanged();
        y += height;
    }
    if (_fullList) {
        [self layoutReleaseBar];
        _fullList.frame = CGRectMake(0, y, self.bounds.size.width, MAX(0, self.bounds.size.height - y));
        return;
    }
    _songs.frame = CGRectMake(0, y, self.bounds.size.width, [self songHeight]);
    y += [self songHeight];
    for (UIView *part in self.subviews) {
        if (!part.tag || part.hidden) continue;
        part.semanticContentAttribute = self.semanticContentAttribute;
        CGFloat height = [part isKindOfClass:UIButton.class] ? SGRReleaseHeadingHeight : SGRReleaseCoverSide + SGRReleaseCaptionHeight;
        part.frame = CGRectMake(0, y, self.bounds.size.width, height);
        y += height;
    }
    if (!_showAll.hidden) _showAll.frame = CGRectMake(0, y, self.bounds.size.width, SGRReleaseHeadingHeight);
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _results.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRDiscSongCell *cell = [table dequeueReusableCellWithIdentifier:@"song" forIndexPath:path];
    SGSpotifyCredit *track = _results[path.row];
    cell.songTitle.font = _songTitleFont;
    cell.songTitle.text = track.title;
    cell.credits.font = _songCreditsFont;
    cell.credits.text = [NSString stringWithFormat:@"%@ · %@", track.artists, _contexts[track.uri]];
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", cell.songTitle.text, cell.credits.text];
    [cell showTrack:SGSpotifyValidURI(track.uri, @"track") ? track.uri : nil selection:_songSelection];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_actionSelection || _selection || ![self currentArtist:NULL] || path.row >= (NSInteger)_results.count) return;
    SGSpotifyCredit *track = _results[path.row];
    if (_songSelection) {
        if (![_selectableSongs containsObject:track.uri]) return;
        if ([_songSelection containsObject:track.uri]) [_songSelection removeObject:track.uri];
        else [_songSelection addObject:track.uri];
        [(SGRDiscSongCell *)[table cellForRowAtIndexPath:path] showTrack:track.uri selection:_songSelection];
        [self updateSelection];
    } else if ([track isKindOfClass:SGRLocalSongCredit.class]) openAlbum(((SGRLocalSongCredit *)track).albumKey);
    else SGOpenSpotifyURI([NSURL URLWithString:track.uri]);
}
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)list {
    return _fullList ? _categories.count : 1;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)list viewForSupplementaryElementOfKind:(NSString *)kind
                                atIndexPath:(NSIndexPath *)path {
    SGRDiscHeading *heading = [list dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"heading" forIndexPath:path];
    heading.title.textColor = SGRPrimary();
    heading.title.text = _titles[_categories[path.section]];
    return heading;
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _sections[_fullList ? _categories[section] : @(list.tag)].count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    NSNumber *key = _fullList ? _categories[path.section] : @(list.tag);
    SGRDiscCard *cell = [list dequeueReusableCellWithReuseIdentifier:_fullList ? key.stringValue : @"release" forIndexPath:path];
    cell.tag = key.integerValue;
    cell.listRow = _fullList != nil;
    SGRDiscRecord *item = _sections[key][path.item];
    NSString *detail = item.year;
    if (!item.local && item.featured && (_includesFeatured || _fullList) &&
        (cell.tag == Latest || [_primaryShelves containsIndex:cell.tag])) {
        NSString *credit = _titles[@(Appearances)];
        detail = detail.length ? [detail stringByAppendingFormat:@" · %@", credit] : credit;
    }
    [cell show:item owner:self detail:detail];
    return cell;
}
- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [(SGRDiscCard *)cell updateCheck];
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (_reordering || _actionSelection || _songSelection || ![self currentArtist:NULL]) return;
    SGRDiscRecord *item = _sections[_fullList ? _categories[path.section] : @(list.tag)][path.item];
    NSString *uri = item.uri;
    if (!_selection && item.local) openAlbum(item.local.key);
    else if (!_selection) SGOpenSpotifyURI([NSURL URLWithString:uri]);
    else {
        if ([_selection containsObject:uri]) [_selection removeObject:uri];
        else [_selection addObject:uri];
        [self updateSelection];
    }
}
@end
