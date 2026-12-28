// Spotify's Saved in / Add-to-Playlist sheet, styled after Apple Music across both iOS 26+ and < iOS 26:
// clean sheet surface (removing Spotify's stacked #1F1F1F@0.35 washes), top bar actions (Cancel, Done, New playlist),
// SF Pro header & row typography (persisting across SPTEncoreLabel attributedText updates), continuous rounded artwork
// & glass New playlist tile, 1-pixel title-inset row hairlines, margin-to-margin section divider, bottom Done pill,
// and Apple Music selection indicators via SGRPlainCheck.x.
//
// Tree (PlaylistCuration_AddToPlaylistImpl in 9.2.6 and 9.2.10):
//   sheet-view -> wrapper (bg=#1F1F1F@0.35) -> ATPContainerView (bg=#1F1F1F@0.35, VC: ATPContainerViewController)
//     - Top bar siblings outside ATPMainView: Encore.Button.Tertiary (Cancel / Done) & AddToPlaylist.TopBar.NewPlaylistButton
//     - ATPMainView (VC: ATPViewController)
//       - Components.UI.SavedInHeaderAddToPlaylist (title SPTEncoreLabel, NewPlaylistButton, ManageDefaultsButton)
//       - ATPTableView (id=AddToPlaylistTableView) -> SPTEncoreTableViewCell (Playlist/Folder/NewPlaylist/YourLibrary.Row.AddToPlaylist)
//         and ATPSectionHeaderProvider divider view
//       - ATPDoneButtonView -> Encore.Button.Primary (id=done-button)
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

// Sheet surface washes, < iOS 26 SGRSheetSurface backing, top bar buttons, and child ATPMainView.
void SGRSavedInStyleContainer(UIView *container);
// Header title/buttons, bottom Done pill, New playlist row, and child ATPTableView.
void SGRSavedInStyleSheet(UIView *sheet);
// Visible rows (artwork, New playlist tile glass, typography, indicators, hairlines) and section divider.
void SGRSavedInStyleList(UITableView *list);
// Single cell pass when a cell lays out inside ATPTableView outside a table layout pass.
void SGRSavedInStyleCell(UITableViewCell *cell);
