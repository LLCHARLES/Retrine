// Spotify's Saved in / Add-to-Playlist sheet, styled after Apple Music across both iOS 26+ and < iOS 26:
// translucent Liquid Glass sheet surface (stripping Spotify's opaque gray/dark washes while honoring dark/light
// appearance, custom themes, Reduce Transparency, Optimized Mode, and < iOS 26 fallback), Apple Music top bar
// (44x44 circular glass Close and Done buttons + centered live title, hiding Spotify's bottom ATPDoneButtonView pill
// and cleaning up table bottom insets), translucent glass search bar, SF Pro typography, continuous 8pt rounded
// artwork & glass New playlist tile, accent Manage action, 1-pixel title-inset row hairlines, margin-to-margin
// section divider, and Apple Music selection indicators via SGRPlainCheck.x.
//
// Tree (PlaylistCuration_AddToPlaylistImpl in 9.2.6 and 9.2.10):
//   sheet-view -> wrapper (bg=#1F1F1F@0.35) -> ATPContainerView (bg=#1F1F1F@0.35, VC: ATPContainerViewController)
//     - Top bar siblings outside ATPMainView: Encore.Button.Tertiary (Cancel / Done) & AddToPlaylist.TopBar.NewPlaylistButton
//     - ATPMainView (VC: ATPViewController)
//       - Components.UI.SavedInHeaderAddToPlaylist (title SPTEncoreLabel, NewPlaylistButton, ManageDefaultsButton)
//       - Optional search bar (Components.Header.UI.Toolbar.SearchField / UISearchBar / UITextField)
//       - ATPTableView (id=AddToPlaylistTableView) -> SPTEncoreTableViewCell (Playlist/Folder/NewPlaylist/YourLibrary.Row.AddToPlaylist)
//         and ATPSectionHeaderProvider divider view
//       - ATPDoneButtonView -> Encore.Button.Primary (id=done-button)
//
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import "Shared/ContextMenu/SGMenuPageURI.h"

static inline BOOL SGRSavedInPage(UIViewController *page, Class atp, BOOL allowURI) {
    if ([page isKindOfClass:atp]) return YES;
    if (allowURI) {
        NSString *uri = SGRPageURI(page, @"spt_pageURI") ?: SGRPageURI(page, @"URI");
        NSString *route = [uri componentsSeparatedByString:@"?"].firstObject;
        if ([route isEqual:@"spotify:add-to-playlist"] || [route hasPrefix:@"spotify:add-to-playlist:"]) return YES;
    }
    for (UIViewController *child in page.childViewControllers) {
        if (SGRSavedInPage(child, atp, allowURI)) return YES;
    }
    return NO;
}

static inline BOOL SGRSavedInMatches(UISheetPresentationController *sheet, BOOL allowURI) {
    if (![sheet isKindOfClass:NSClassFromString(@"_TtC22NavigationUI_SheetImpl27SheetPresentationController")]) return NO;
    UIViewController *owner = sheet.presentedViewController;
    if (![owner.viewIfLoaded.accessibilityIdentifier isEqual:@"sheet-view"]) return NO;
    Class atp = NSClassFromString(@"_TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController");
    return SGRSavedInPage(owner, atp, allowURI);
}

static inline BOOL SGRSavedInPresentation(UISheetPresentationController *sheet) {
    return SGRSavedInMatches(sheet, NO);
}

static inline BOOL SGRSavedInSurfacePresentation(UISheetPresentationController *sheet) {
    return SGRSavedInMatches(sheet, YES);
}

void SGRSavedInStylePresentation(UISheetPresentationController *presentation);
// Sheet Liquid Glass backing, wash clearing, Apple Music top bar controls, and child ATPMainView.
void SGRSavedInStyleContainer(UIView *container);
// Header buttons (including legacy glass), hidden Done pill, search bar, New playlist row, and child ATPTableView.
void SGRSavedInStyleSheet(UIView *sheet);
// Visible rows, search headers and divider; publish the selection to the top bar after all rows are styled.
void SGRSavedInStyleList(UITableView *list);
// Single cell pass when a cell lays out inside ATPTableView outside a table layout pass.
void SGRSavedInStyleCell(UITableViewCell *cell);
