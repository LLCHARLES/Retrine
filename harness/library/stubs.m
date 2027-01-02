#import "../shared/redesigned-page-stubs.m"
#import "Shared/Account/SGAccountScope.h"
BOOL SGRLibraryPinnedRowAvailable(void) { return NO; }
// PinOrder.x, which cuts the list, is not compiled here.
BOOL harnessSinglesChosen, harnessSinglesAsked;
void SGRLibraryChooseSingles(BOOL chosen) { harnessSinglesChosen = chosen; }
void SGRLibraryTapSingles(void) {
    harnessSinglesChosen = YES;
    harnessSinglesAsked = NO;
}
BOOL SGRLibraryDropUnaskedSingles(void) {
    if (!harnessSinglesAsked) harnessSinglesChosen = NO;
    return !harnessSinglesAsked;
}
SGAccountScope *harnessAccount;
@implementation SGAccountScope
+ (instancetype)current { return harnessAccount; }
@end
void SGRLookDressHeader(UIView *header) {}
#import "../album/motion-player-double.h"
#import "../shared/placeholder-artwork.m"
#import "../shared/no-music-spectrum.h"
#import "Shared/AppBackground/SGAppBackgroundView.h"
SGAppBackgroundView *harnessCustomBackground;
SGAppBackgroundView *SGBackgroundForRoot(UIView *root) { return harnessCustomBackground; }
void SGRLayoutPageAmbient(UIView *owner, UIView *page, UIScrollView *list) {}

NSURL *harnessLastOpenedURI;
BOOL SGOpenSpotifyURI(NSURL *uri) {
    harnessLastOpenedURI = uri;
    return uri != nil;
}

// Shared/AlbumQueue/AlbumQueueMenu.x: a tapped album header ⋯ records its album for the menu; no menu here.
void SGAlbumQueueMarkSource(UIView *view) {}
// ContextMenu.x: the + opens its Create sheet as the system menu (harness/system-menu's `create` covers it); no menu here.
void SGRSystemMenuWatchCreate(UIView *button) {}
void SGRWatchLegacyLibraryCreateDropdown(UIView *button) {}
