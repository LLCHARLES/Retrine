#import "LocalMusicPages.h"
#import "LocalMusicStore.h"
#import "LocalMusicPlayback.h"
#import "LocalReleaseStore.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"

@interface SGLocalSearch : NSObject
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic, weak) UITextView *field;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic) NSUInteger request;
@end

@implementation SGLocalSearch
- (void)query:(NSNotification *)note {
    UITextView *field = note.object;
    if (![field isKindOfClass:UITextView.class] || ![field.accessibilityIdentifier isEqual:@"SearchBarSearch.TextField"] ||
        !field.window || !field.isFirstResponder) return;
    UIViewController *page = nil;
    for (UIResponder *owner = field; owner; owner = owner.nextResponder) {
        if ([owner isKindOfClass:UIViewController.class] && [NSStringFromClass(owner.class) hasSuffix:@"SearchUIContainerViewController"]) {
            page = (id)owner;
            break;
        }
    }
    if (!page) return;
    if (self.page != page || self.field != field) {
        [self.button removeFromSuperview];
        self.page = page;
        self.field = field;
        self.button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.baseBackgroundColor = UIColor.secondarySystemBackgroundColor;
        config.baseForegroundColor = UIColor.labelColor;
        config.image = [UIImage systemImageNamed:@"music.note.house"];
        config.imagePadding = 8;
        self.button.configuration = config;
        self.button.showsMenuAsPrimaryAction = YES;
        self.button.translatesAutoresizingMaskIntoConstraints = NO;
        self.button.hidden = YES;
        [page.view addSubview:self.button];
        [NSLayoutConstraint activateConstraints:@[
            [self.button.centerXAnchor constraintEqualToAnchor:page.view.centerXAnchor],
            [self.button.widthAnchor constraintLessThanOrEqualToAnchor:page.view.safeAreaLayoutGuide.widthAnchor],
            [self.button.bottomAnchor constraintEqualToAnchor:page.view.keyboardLayoutGuide.topAnchor constant:-12],
        ]];
        [SGLocalMusicStore.sharedStore reload];
    }
    [self refresh];
}
- (void)openSong:(SGLocalMusicSong *)song {
    UIViewController *page = self.page;
    if (!song.playbackURI.length) {
        SGPresentInformation(page, SGL(@"local.release.unverified", @"Not yet verified"),
            SGL(@"settings.localmusic.verify_songs", @"To play unverified songs here, first play them once in Spotify's Local Files. Spoof Premium alone does not verify them."));
        return;
    }
    SGLocalMusicPlay(@[song], NO, ^(NSError *error) {
        if (error) SGPresentInformation(page, SGLocalMusicFailureMessage(error), nil);
    });
}
- (void)refresh {
    NSString *query = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSUInteger request = ++self.request;
    self.button.hidden = YES;
    SGLocalMusicIndex *index = SGLocalMusicStore.sharedStore.index;
    if (!query.length || !index || !self.field.window) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *albums = [NSMutableArray array], *songs = [NSMutableArray array];
        for (SGLocalMusicGroup *album in index.albums)
            if ([album.name localizedStandardContainsString:query] || [album.artist localizedStandardContainsString:query]) [albums addObject:album];
        for (SGLocalMusicSong *song in index.songs) if (SGLocalSongMatches(song, query)) [songs addObject:song];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (request != self.request || !self.field.window || !(albums.count + songs.count)) return;
            NSMutableArray *items = [NSMutableArray array];
            __weak typeof(self) weak = self;
            for (SGLocalMusicGroup *album in albums) {
                UIAction *open = [UIAction actionWithTitle:album.name image:[UIImage systemImageNamed:@"opticaldisc"] identifier:nil handler:^(UIAction *action) {
                    SGShowPage(weak.page, [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"album" key:album.key]);
                }];
                open.subtitle = album.artist;
                [items addObject:open];
            }
            for (SGLocalMusicSong *song in songs) {
                NSString *title = song.explicitSong ? [@"[E]  " stringByAppendingString:song.title] : song.title;
                UIAction *play = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"music.note"] identifier:nil handler:^(UIAction *action) {
                    [weak openSong:song];
                }];
                play.subtitle = song.performer;
                [items addObject:play];
            }
            self.button.menu = [UIMenu menuWithChildren:items];
            self.button.hidden = NO;
            [self.page.view bringSubviewToFront:self.button];
            [self.button setTitle:[NSString stringWithFormat:@"%@ · %lu", SGL(@"settings.localmusic.library", @"Local Library"),
                (unsigned long)items.count] forState:UIControlStateNormal];
        });
    });
}
@end

__attribute__((constructor)) static void localSearch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGLocalSearch *search;
        search = [SGLocalSearch new];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UITextViewTextDidBeginEditingNotification, UITextViewTextDidChangeNotification])
            [center addObserver:search selector:@selector(query:) name:name object:nil];
        [center addObserverForName:SGLocalMusicIndexDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { [search refresh]; }];
    });
}
