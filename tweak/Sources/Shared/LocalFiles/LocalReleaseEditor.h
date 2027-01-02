#import "LocalMusicIndex.h"
#import "Core/SGLocalize.h"
#import "Shared/ContextMenu/MenuLayout.h"

NSString *SGLocalTypeLabel(NSString *type);
NSString *SGLocalCreditsLabel(void);
static inline NSArray<UIAction *> *SGLocalSongMenuActions(void (^open)(BOOL credits)) {
    return @[
        [UIAction actionWithTitle:SGL(@"local.release.edit_song", @"Edit song") image:[UIImage systemImageNamed:@"pencil"]
            identifier:SGMenuLocalEdit handler:^(UIAction *action) { open(NO); }],
        [UIAction actionWithTitle:SGLocalCreditsLabel() image:[UIImage systemImageNamed:@"person.2"]
            identifier:SGMenuLocalCredits handler:^(UIAction *action) { open(YES); }]
    ];
}
void SGLocalEditRelease(UIViewController *host, SGLocalMusicGroup *album);
void SGLocalEditSong(UIViewController *host, NSString *uri, BOOL credits);
void SGLocalShowArtists(UIViewController *host, SGLocalMusicGroup *album, SGLocalMusicSong *song);
void SGLocalShowCover(UIViewController *host, SGLocalMusicGroup *album, UIImage *image);
