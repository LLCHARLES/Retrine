#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LocalReleaseEditor.h"
#import "LocalCreditSearch.h"
#import "LocalReleaseStore.h"
#import "LocalMusicStore.h"
#import "LocalMusicPages.h"
#import "LocalFiles.h"
#import "Core/SGLocalize.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

NSString *SGLocalTypeLabel(NSString *type) {
    return @{@"album":SGL(@"settings.pixie.category.album", @"Album"),
             @"single":SGL(@"settings.pixie.category.single", @"Single"),
             @"ep":SGL(@"settings.artist.disc.ep", @"EP"),
             @"compilation":SGL(@"settings.pixie.category.compilation", @"Compilation"),
             @"mixtape":SGL(@"settings.artist.disc.mixtape", @"Mixtape")}[type];
}

NSString *SGLocalCreditsLabel(void) {
    return SGL(@"local.release.credits", @"Credits & SongDNA");
}

static NSString *label(NSString *key) {
    return @{@"title":SGL(@"settings.edit_info.field.title", @"Title"),
             @"description":SGL(@"local.release.description", @"Description"),
             @"date":SGL(@"settings.artist.disc.date", @"Release date"),
             @"type":SGL(@"settings.artist.disc.type", @"Release type"),
             @"cover":SGL(@"settings.album.cover.header", @"Cover"),
             @"artists":SGL(@"settings.localmusic.artists", @"Artists"),
             @"guests":SGL(@"settings.pixie.category.appears_on", @"Appears on"),
             @"tracks":SGL(@"settings.localmusic.songs", @"Songs"),
             @"tags":SGL(@"settings.edit_info.title", @"Edit info"),
             @"explicit":SGL(@"settings.appearance.explicit_badge.title", @"Explicit badge"),
             @"performed":SGL(@"local.release.performed", @"Performed by"),
             @"written":SGL(@"local.release.written", @"Written by"),
             @"produced":SGL(@"local.release.produced", @"Produced by"),
             @"samples":SGL(@"local.release.samples", @"Samples"),
             @"covers":SGL(@"local.release.covers", @"Covers")}[key];
}

static NSString *shelfLabel(NSString *key) {
    return @{@"appears":SGL(@"settings.pixie.category.appears_on", @"Appears on"),
             @"album":SGL(@"settings.pixie.category.albums", @"Albums"),
             @"single":SGL(@"settings.pixie.category.singles_eps", @"Singles & EPs"),
             @"compilation":SGL(@"settings.pixie.category.compilations", @"Compilations"),
             @"mixtape":SGL(@"settings.artist.disc.mixtapes", @"Mixtapes"),
             @"hidden":SGL(@"menu.hidden", @"Hidden")}[key];
}

static NSArray *songGuests(SGLocalMusicGroup *album) {
    NSMutableOrderedSet *guests = [NSMutableOrderedSet orderedSet];
    NSArray *lead = SGLocalAlbumArtists(album);
    NSMutableSet *uris = [NSMutableSet set];
    for (NSDictionary *credit in lead) if (credit[@"uri"]) [uris addObject:credit[@"uri"]];
    for (SGLocalMusicSong *song in album.songs) {
        for (NSDictionary *person in SGLocalTrack(song.metadataURI)[@"artists"]) {
            if (!person[@"uri"] || [uris containsObject:person[@"uri"]]) continue;
            [uris addObject:person[@"uri"]];
            [guests addObject:person];
        }
    }
    return guests.array;
}

static void present(UIViewController *host, UIViewController *page) {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    SGPresentDark(nav);
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    __weak UINavigationController *weak = nav;
    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weak dismissViewControllerAnimated:YES completion:nil]; }]];
    [host presentViewController:nav animated:YES completion:nil];
}

static void failure(UIViewController *host) {
    SGPresentInformation(host, SGL(@"liked.failed", @"Couldn’t update the selected songs."), nil);
}

static void choose(UIViewController *host, UIView *anchor, NSString *title, NSArray *choices, void (^picked)(NSUInteger)) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [choices enumerateObjectsUsingBlock:^(NSString *choice, NSUInteger i, BOOL *stop) {
        [sheet addAction:[UIAlertAction actionWithTitle:choice style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { picked(i); }]];
    }];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = anchor;
    sheet.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentDark(sheet);
    [host presentViewController:sheet animated:YES completion:nil];
}

static void prompt(UIViewController *host, NSString *title, NSString *initial, void (^picked)(NSString *)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = initial;
        field.clearButtonMode = UITextFieldViewModeAlways;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        picked(text.length ? text : nil);
    }]];
    SGPresentDark(alert);
    [host presentViewController:alert animated:YES completion:nil];
}

@interface SGLocalCreditPicker : UITableViewController <UISearchBarDelegate>
@property (nonatomic, copy) NSString *kind, *initial;
@property (nonatomic, copy) void (^picked)(NSDictionary *);
@end

@implementation SGLocalCreditPicker {
    NSArray *_results;
    NSUInteger _request;
    UISearchBar *_bar;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _bar = [UISearchBar new];
    _bar.text = self.initial;
    _bar.placeholder = SGL(@"settings.keyboard.find", @"Search");
    _bar.delegate = self;
    [_bar sizeToFit];
    self.tableView.tableHeaderView = _bar;
    [self searchBar:_bar textDidChange:self.initial];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_bar becomeFirstResponder];
}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    NSString *query = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSUInteger request = ++_request;
    _results = query.length ? @[@{@"name":query}] : @[];
    [self.tableView reloadData];
    if (!query.length) return;
    __weak typeof(self) weak = self;
    SGSpotifySearch(self.kind, query, ^(NSData *answer) {
        SGLocalCreditPicker *picker = weak;
        if (!picker || picker->_request != request) return;
        picker->_results = [picker->_results arrayByAddingObjectsFromArray:SGLocalSearchCredits(answer, picker.kind)];
        [picker.tableView reloadData];
    });
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _results.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSDictionary *row = _results[path.row];
    cell.textLabel.text = row[@"name"];
    cell.detailTextLabel.text = row[@"uri"] ?: SGL(@"settings.localmusic.library", @"Local Library");
    cell.imageView.image = [UIImage systemImageNamed:!path.row ? @"plus" : [self.kind isEqual:@"artist"] ? @"person.circle" : @"music.note"];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *row = _results[path.row];
    [self.navigationController popViewControllerAnimated:YES];
    self.picked(row);
}
@end

@interface SGLocalDetails : UITableViewController <UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) SGLocalMusicGroup *album;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic) BOOL creditsOnly;
@end

@implementation SGLocalDetails {
    NSArray *_sections, *_tracks, *_guests;
    UIDatePicker *_date;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _tracks = self.album.songs;
    _sections = self.album ? @[@"fields", @"artists", @"guests", @"tracks"] : self.creditsOnly ? SGLocalCreditRoles() :
        [@[@"fields", @"artists"] arrayByAddingObjectsFromArray:SGLocalCreditRoles()];
    self.title = self.album ? SGL(@"settings.artist.disc.edit", @"Edit release") :
        self.creditsOnly ? SGLocalCreditsLabel() : SGL(@"local.release.edit_song", @"Edit song");
    if (self.album) {
        _guests = songGuests(self.album);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(songChanged:)
            name:SGLocalFileEditsDidChangeNotification object:nil];
        self.tableView.allowsSelectionDuringEditing = YES;
        [self.tableView setEditing:YES animated:NO];
    }
}
- (void)songChanged:(NSNotification *)note {
    NSArray *guests = songGuests(self.album);
    if ([_guests isEqual:guests]) return;
    _guests = guests;
    [self.tableView reloadData];
}
- (NSDictionary *)record { return self.album ? SGLocalRelease(self.album.releaseID) : SGLocalTrack(self.uri); }
- (void)save:(id)value field:(NSString *)field {
    BOOL ok = self.album ? SGLocalUpdateRelease(self.album, field, value) : SGLocalUpdateTrack(self.uri, field, value);
    if (!ok) failure(self);
    [self.tableView reloadData];
}
- (NSArray *)entries:(NSString *)key {
    if ([key isEqual:@"fields"]) return self.album ? @[@"title", @"cover", @"type", @"date", @"description"] : @[@"tags", @"explicit"];
    if ([key isEqual:@"tracks"]) return _tracks;
    if ([key isEqual:@"guests"]) return _guests;
    if ([key isEqual:@"artists"]) {
        if (self.album) return SGLocalAlbumArtists(self.album);
        NSArray *people = SGLocalArtists(self.uri);
        if (people.count) return people;
        for (SGLocalMusicSong *song in SGLocalMusicStore.sharedStore.index.songs)
            if ([self.uri isEqual:song.metadataURI]) return song.credits;
        NSString *artist = SGLocalFileInfo(self.uri)[@"artist"];
        return artist ? @[@{@"name":artist}] : @[];
    }
    return [self record][key] ?: @[];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    NSString *key = _sections[section];
    return [self entries:key].count + (![key isEqual:@"fields"] && ![key isEqual:@"tracks"] && ![key isEqual:@"guests"]);
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return [self tableView:table numberOfRowsInSection:section] ? label(_sections[section]) : nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSString *key = _sections[path.section];
    NSArray *entries = [self entries:key];
    if ([key isEqual:@"guests"] && (NSUInteger)path.row >= entries.count) return cell;
    NSDictionary *record = [self record];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.numberOfLines = 0;
    if ([key isEqual:@"fields"]) {
        NSString *field = entries[path.row];
        cell.textLabel.text = label(field);
        if ([field isEqual:@"explicit"]) {
            UISwitch *toggle = [UISwitch new];
            toggle.on = [record[field] boolValue];
            [toggle addTarget:self action:@selector(explicitChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else if ([field isEqual:@"type"]) cell.detailTextLabel.text = SGLocalTypeLabel(record[field] ?: self.album.releaseType);
        else if ([field isEqual:@"title"]) cell.detailTextLabel.text = SGLocalReleaseTitle(self.album, record[@"type"] ?: self.album.releaseType);
        else if ([field isEqual:@"date"]) cell.detailTextLabel.text = record[field] ?: self.album.releaseDate;
        else if ([field isEqual:@"tags"]) cell.detailTextLabel.text = SGLocalFileInfo(self.uri)[@"title"];
        else if (![field isEqual:@"cover"]) cell.detailTextLabel.text = record[field];
        if ([field isEqual:@"date"] && _date) cell.editingAccessoryView = _date;
    } else if ([key isEqual:@"tracks"]) {
        cell.textLabel.text = [entries[path.row] title];
        cell.showsReorderControl = YES;
    } else if ((NSUInteger)path.row == entries.count) {
        cell.textLabel.text = SGL(@"common.add", @"Add");
        cell.imageView.image = [UIImage systemImageNamed:@"plus.circle"];
        cell.textLabel.textColor = UIColor.systemGreenColor;
    } else {
        NSDictionary *person = entries[path.row];
        cell.textLabel.text = person[@"name"];
        if (person[@"uri"]) {
            cell.imageView.image = [UIImage systemImageNamed:@"link"];
            if (self.album && (path.row || [key isEqual:@"guests"])) cell.detailTextLabel.text = shelfLabel(record[@"shelves"][person[@"uri"]] ?: @"appears");
        }
    }
    return cell;
}
- (void)explicitChanged:(UISwitch *)sender { [self save:@(sender.on) field:@"explicit"]; }
- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path {
    return [_sections[path.section] isEqual:@"tracks"];
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return NO; }
- (NSIndexPath *)tableView:(UITableView *)table targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source toProposedIndexPath:(NSIndexPath *)dest {
    return dest.section == source.section ? dest : source;
}
- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSMutableArray *songs = [_tracks mutableCopy];
    id item = songs[from.row];
    [songs removeObjectAtIndex:from.row];
    [songs insertObject:item atIndex:to.row];
    if (SGLocalUpdateRelease(self.album, @"order", [songs valueForKey:@"name"])) _tracks = songs;
    else { [table reloadData]; failure(self); }
}
- (void)changeDate:(UIDatePicker *)picker {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.dateFormat = @"yyyy-MM-dd";
    [self save:[format stringFromDate:picker.date] field:@"date"];
}
- (void)editDate:(UIView *)anchor {
    choose(self, anchor, label(@"date"), @[label(@"date"), SGL(@"settings.edit_info.suggest.year", @"Year"),
        SGL(@"settings.player.queue.clear", @"Clear")], ^(NSUInteger index) {
        self->_date = nil;
        NSString *current = [self record][@"date"] ?: self.album.releaseDate;
        if (index == 2) [self save:@"" field:@"date"];
        else if (index == 1) prompt(self, label(@"date"), current.length ? [current substringToIndex:4] : nil, ^(NSString *year) {
            [self save:year ?: @"" field:@"date"];
        });
        else {
            UIDatePicker *picker = self->_date = [UIDatePicker new];
            picker.datePickerMode = UIDatePickerModeDate;
            picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
            NSDateFormatter *format = [NSDateFormatter new];
            format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            format.dateFormat = current.length == 4 ? @"yyyy" : @"yyyy-MM-dd";
            if (current.length) picker.date = [format dateFromString:current] ?: NSDate.date;
            [picker addTarget:self action:@selector(changeDate:) forControlEvents:UIControlEventValueChanged];
            [picker sizeToFit];
            [self.tableView reloadData];
        }
    });
}
- (void)storeCover:(NSData *)data {
    SGLocalSetReleaseCover(self.album, data, ^(BOOL saved) {
        if (!saved) failure(self);
        [self.tableView reloadData];
    });
}
- (void)loadCover:(NSURL *)url image:(UIImage *)original {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = SGLocalFileCoverData(url ? SGLocalFileReadCover(url) : SGLocalFileThumbnail(original));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (data) [self storeCover:data];
            else SGPresentInformation(self, SGL(@"settings.edit_info.not_an_image.title", @"Not an Image"), nil);
        });
    });
}
- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    [picker dismissViewControllerAnimated:YES completion:^{ [self loadCover:info[UIImagePickerControllerImageURL] image:info[UIImagePickerControllerOriginalImage]]; }];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker { [picker dismissViewControllerAnimated:YES completion:nil]; }
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self loadCover:urls.firstObject image:nil];
}
- (void)editCover:(UIView *)anchor {
    choose(self, anchor, label(@"cover"), @[SGL(@"settings.edit_info.cover.choose_photos", @"Choose from Photos"),
        SGL(@"settings.edit_info.cover.choose_files", @"Choose from Files"), SGL(@"settings.edit_info.cover.remove", @"Remove cover")], ^(NSUInteger index) {
        if (index == 2) [self storeCover:nil];
        else if (index == 1) {
            UIDocumentPickerViewController *files = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
            files.delegate = self;
            [self presentViewController:files animated:YES completion:nil];
        } else {
            UIImagePickerController *photos = [UIImagePickerController new];
            photos.delegate = self;
            [self presentViewController:photos animated:YES completion:nil];
        }
    });
}
- (void)chooseShelf:(NSDictionary *)person anchor:(UIView *)anchor {
    NSString *uri = person[@"uri"];
    if (!SGSpotifyValidURI(uri, @"artist")) return;
    NSMutableArray *choices = [NSMutableArray array];
    for (NSString *shelf in SGLocalShelves()) [choices addObject:shelfLabel(shelf)];
    choose(self, anchor, person[@"name"], choices, ^(NSUInteger action) {
        if (![SGLocalAlbumArtists(self.album) containsObject:person] && ![self->_guests containsObject:person]) return;
        NSMutableDictionary *shelves = [[self record][@"shelves"] mutableCopy] ?: [NSMutableDictionary dictionary];
        shelves[uri] = SGLocalShelves()[action];
        [self save:shelves field:@"shelves"];
    });
}
- (void)editEntry:(NSString *)key index:(NSUInteger)i anchor:(UIView *)anchor {
    NSMutableArray *entries = [[self entries:key] mutableCopy];
    NSDictionary *entry = i < entries.count ? entries[i] : nil;
    if ([key isEqual:@"guests"]) {
        if (entry) [self chooseShelf:entry anchor:anchor];
        return;
    }
    if (i > entries.count) return;
    BOOL artist = ![key isEqual:@"samples"] && ![key isEqual:@"covers"];
    void (^replace)(NSDictionary *) = ^(NSDictionary *value) {
        if (value) entries[i] = value;
        else if (entry) [entries removeObjectAtIndex:i];
        [self save:entries.count ? entries : nil field:key];
    };
    dispatch_block_t edit = ^{
        SGLocalCreditPicker *picker = [[SGLocalCreditPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
        picker.title = label(key);
        picker.kind = artist ? @"artist" : @"track";
        picker.initial = entry[@"name"];
        picker.picked = replace;
        [self.navigationController pushViewController:picker animated:YES];
    };
    if (!entry) { edit(); return; }
    NSMutableArray *actions = [NSMutableArray arrayWithObjects:SGL(@"settings.appicon.edit", @"Edit"), SGL(@"common.remove", @"Remove"), nil];
    NSString *uri = entry[@"uri"];
    if (uri) [actions addObject:artist ? SGL(@"settings.localmusic.go_artist", @"Go to Artist") : SGL(@"settings.localmusic.play", @"Play")];
    if (uri && self.album && i) [actions addObject:shelfLabel([self record][@"shelves"][uri] ?: @"appears")];
    choose(self, anchor, entry[@"name"], actions, ^(NSUInteger action) {
        if (action == 0) edit();
        else if (action == 1) replace(nil);
        else if (action == 2) [self dismissViewControllerAnimated:YES completion:^{ SGOpenSpotifyURI([NSURL URLWithString:uri]); }];
        else [self chooseShelf:entry anchor:anchor];
    });
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    if ((NSUInteger)path.section >= _sections.count ||
        path.row >= [self tableView:table numberOfRowsInSection:path.section]) return;
    [table deselectRowAtIndexPath:path animated:YES];
    UIView *anchor = [table cellForRowAtIndexPath:path];
    NSString *key = _sections[path.section];
    if ([key isEqual:@"tracks"]) { SGLocalEditSong(self, [_tracks[path.row] metadataURI], NO); return; }
    if (![key isEqual:@"fields"]) { [self editEntry:key index:path.row anchor:anchor]; return; }
    NSString *field = [self entries:key][path.row];
    if ([field isEqual:@"tags"]) SGLocalFilePresentEditor(self, self.uri);
    else if ([field isEqual:@"date"]) [self editDate:anchor];
    else if ([field isEqual:@"cover"]) [self editCover:anchor];
    else if ([field isEqual:@"type"]) {
        NSMutableArray *choices = [NSMutableArray array];
        for (NSString *type in SGRReleaseTypes()) [choices addObject:SGLocalTypeLabel(type)];
        choose(self, anchor, label(field), choices, ^(NSUInteger index) { [self save:SGRReleaseTypes()[index] field:field]; });
    } else if (![field isEqual:@"explicit"]) {
        prompt(self, label(field), [self record][field], ^(NSString *text) { [self save:text field:field]; });
    }
}
@end

void SGLocalEditRelease(UIViewController *host, SGLocalMusicGroup *album) {
    if (!album.releaseID) { failure(host); return; }
    SGLocalDetails *editor = [[SGLocalDetails alloc] initWithStyle:UITableViewStyleInsetGrouped];
    editor.album = album;
    present(host, editor);
}

@interface SGLocalCreditsViewer : UITableViewController
@property (nonatomic, copy) NSString *uri;
@end

@implementation SGLocalCreditsViewer {
    NSArray<NSArray<NSDictionary *> *> *_sections;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGLocalCreditsLabel();
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemEdit
        target:self action:@selector(editCredits)];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSDictionary *record = SGLocalTrack(self.uri);
    NSArray *artists = SGLocalArtists(self.uri);
    NSString *raw = SGLocalFileInfo(self.uri)[@"artist"];
    if (!artists.count && raw.length) artists = @[@{@"name":raw}];
    NSMutableArray *sections = [NSMutableArray array];
    for (NSString *role in SGLocalCreditRoles()) {
        NSArray *entries = record[role];
        if (!entries.count && [role isEqual:@"performed"]) entries = artists;
        [sections addObject:entries ?: @[]];
    }
    _sections = sections;
    [self.tableView reloadData];
}
- (void)editCredits {
    SGLocalDetails *editor = [[SGLocalDetails alloc] initWithStyle:UITableViewStyleInsetGrouped];
    editor.uri = self.uri;
    editor.creditsOnly = YES;
    [self.navigationController pushViewController:editor animated:YES];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return MAX(1, _sections[section].count);
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return label(SGLocalCreditRoles()[section]);
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSArray *rows = _sections[path.section];
    NSDictionary *row = rows.count ? rows[path.row] : nil;
    cell.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1];
    cell.textLabel.text = row[@"name"] ?: @"—";
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    cell.textLabel.textColor = row ? UIColor.whiteColor : UIColor.secondaryLabelColor;
    if (row[@"uri"]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.imageView.image = [UIImage systemImageNamed:SGSpotifyValidURI(row[@"uri"], @"artist") ? @"person.circle" : @"music.note"];
    } else cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSArray *rows = _sections[path.section];
    if ((NSUInteger)path.row >= rows.count) return;
    NSString *uri = rows[path.row][@"uri"];
    if (uri) [self dismissViewControllerAnimated:YES completion:^{ SGOpenSpotifyURI([NSURL URLWithString:uri]); }];
}
@end

void SGLocalEditSong(UIViewController *host, NSString *uri, BOOL credits) {
    if (!SGLocalFileTags(uri)) { failure(host); return; }
    if (credits) {
        SGLocalCreditsViewer *viewer = [[SGLocalCreditsViewer alloc] initWithStyle:UITableViewStyleInsetGrouped];
        viewer.uri = uri;
        present(host, viewer);
        return;
    }
    SGLocalDetails *editor = [[SGLocalDetails alloc] initWithStyle:UITableViewStyleInsetGrouped];
    editor.uri = uri;
    present(host, editor);
}

@interface SGLocalArtistsSheet : UITableViewController
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, strong) SGLocalMusicGroup *album;
@property (nonatomic, strong) SGLocalMusicSong *song;
@property (nonatomic, copy) NSArray *people;
@end
@implementation SGLocalArtistsSheet
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.album ? 2 : 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? 1 : MAX(self.people.count, 1); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    if (path.section) {
        cell.textLabel.text = self.album.name;
        cell.detailTextLabel.text = self.album.artist;
        cell.imageView.image = [UIImage systemImageNamed:@"opticaldisc"];
        [SGLocalMusicArtworkCache.sharedCache load:self.album.artwork pixelSize:ceil(56 * self.traitCollection.displayScale)
            completion:^(UIImage *image) {
                if (!image) return;
                UIListContentConfiguration *content = cell.defaultContentConfiguration;
                content.image = image;
                content.imageProperties.maximumSize = CGSizeMake(56, 56);
                content.text = self.album.name;
                content.secondaryText = self.album.artist;
                cell.contentConfiguration = content;
            }];
    } else {
        NSDictionary *credit = self.people.count ? self.people[path.row] : nil;
        cell.textLabel.text = credit[@"name"] ?: SGL(@"common.add", @"Add");
        cell.imageView.image = [UIImage systemImageNamed:@"person.circle.fill"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *person = !path.section && self.people.count ? self.people[path.row] : nil;
    UIViewController *host = self.host;
    [self dismissViewControllerAnimated:YES completion:^{
        if (path.section) {
            if ([host isKindOfClass:SGLocalMusicPage.class] && [(SGLocalMusicPage *)host showsAlbum:self.album]) return;
            SGShowPage(host, [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"album" key:self.album.key]);
        }
        else if (person[@"uri"]) SGOpenSpotifyURI([NSURL URLWithString:person[@"uri"]]);
        else if (self.song) SGLocalEditSong(host, self.song.metadataURI, NO);
        else SGLocalEditRelease(host, self.album);
    }];
}
@end

void SGLocalShowArtists(UIViewController *host, SGLocalMusicGroup *album, SGLocalMusicSong *song) {
    SGLocalArtistsSheet *sheet = [[SGLocalArtistsSheet alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sheet.title = label(@"artists");
    sheet.host = host;
    sheet.people = song ? song.credits : [SGLocalAlbumArtists(album) arrayByAddingObjectsFromArray:songGuests(album)];
    sheet.album = album;
    sheet.song = song;
    present(host, sheet);
    sheet.navigationController.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
}

void SGLocalShowCover(UIViewController *host, SGLocalMusicGroup *album, UIImage *image) {
    if (!image) { SGLocalEditRelease(host, album); return; }
    UIViewController *page = [UIViewController new];
    UIImageView *art = [[UIImageView alloc] initWithImage:image];
    art.contentMode = UIViewContentModeScaleAspectFit;
    art.backgroundColor = UIColor.blackColor;
    art.userInteractionEnabled = YES;
    page.view = art;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemEdit
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
            [host dismissViewControllerAnimated:YES completion:^{ SGLocalEditRelease(host, album); }];
        }]];
    present(host, page);
    [SGLocalMusicArtworkCache.sharedCache load:album.artwork pixelSize:ceil(host.view.bounds.size.width * host.traitCollection.displayScale)
        completion:^(UIImage *full) { if (full) art.image = full; }];
}
