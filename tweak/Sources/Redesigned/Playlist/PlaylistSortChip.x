// Widen only the closed curation row so the ⋯ sheet finds Mix and Select in any language.
// Threading: main thread only.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Playlist.h"

static BOOL closedCuration(UICollectionView *row) {
    if (!SGRPlaylistClosesCuration() || SGRPlaylistSelectHost(row)) return NO;
    // The free toolbar shares this class but stays visible even when curation is hidden.
    for (UIView *view = row.superview; view; view = view.superview) {
        if ([view isKindOfClass:UICollectionViewCell.class])
            return view.clipsToBounds && view.bounds.size.height == 0;
    }
    return NO;
}

static void fitToolbarRow(UICollectionView *row) {
    if (!row.window || !row.superview || !SGRPlaylistPageOf(row)) return;
    CGFloat width = row.superview.bounds.size.width;
    if (closedCuration(row)) width = MAX(width, row.contentSize.width);
    CGRect frame = row.frame;
    if (fabs(frame.size.width - width) <= 0.5) return;
    frame.size.width = width;
    row.frame = frame;
}

%ctor {
    if (!SGRedesignedUI()) return;
    Class rowClass = NSClassFromString(@"_TtC21Reprise_ActionsBarKit28ActionsBarChipCollectionView")
        ?: NSClassFromString(@"Reprise_ActionsBarKit.ActionsBarChipCollectionView");
    if (rowClass) SGRPassView(rowClass, ^(UIView *row) { fitToolbarRow((UICollectionView *)row); });
}
