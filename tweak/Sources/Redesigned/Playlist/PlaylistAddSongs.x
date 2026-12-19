#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"

static void glassAddBoxes(UIView *holder) {
    if (SGRIsGlassShape(holder)) return;
    BOOL circle = CGSizeEqualToSize(holder.bounds.size, CGSizeMake(48, 48));
    for (UIView *box in holder.subviews) {
        if (SGRIsGlassShape(box)) continue;
        glassAddBoxes(box);
        if (circle && [box isMemberOfClass:UIView.class] && CGSizeEqualToSize(box.bounds.size, holder.bounds.size) &&
            SGIsVisibleColor(box.layer.backgroundColor)) SGRGlassFlatBox(box, NO);
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    SGRPassView(NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell"), ^(UIView *cell) {
        if (!cell.window) return;
        static char key;
        UIView *row = SGFindRemembered(cell, &key, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqual:@"PlaylistCuration.AddButton"] || [v.accessibilityIdentifier isEqual:@"Components.UI.AddMediaRow"];
        });
        if (!row) return;
        UICollectionViewCell *item = (UICollectionViewCell *)cell;
        UIBackgroundConfiguration *background = item.backgroundConfiguration;
        if (background && ![background isEqual:UIBackgroundConfiguration.clearConfiguration])
            item.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
        SGRClearCellPaint(cell);
        glassAddBoxes(row);
    });
}
