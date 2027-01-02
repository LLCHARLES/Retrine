#import "Core/SGViewTree.h"

@interface SGRLibraryItem : NSObject
+ (NSURL *)pageZoomURIIn:(UIView *)cell;
+ (NSURL *)stockPlaylistIn:(UIView *)cell artwork:(UIView *)art grid:(BOOL)grid;
+ (NSString *)folderURIIn:(UIView *)cell;
@end

static inline UIView *itemAround(UIView *cell, UIView *art) {
    for (UIView *v = art.superview; v && v != cell.superview; v = v.superview) {
        NSString *name = v.accessibilityIdentifier;
        if ([name hasSuffix:@".Row.Library"] || [name isEqual:@"Components.UI.CardLibrary"]) return v;
    }
    return nil;
}

static inline BOOL gridArtwork(UIView *art) {
    return [art.accessibilityIdentifier isEqual:@"Components.UI.CardLibrary.Artwork"];
}

static inline UIView *artworkIn(UIView *root) {
    static char artworkKey;
    return SGFindRemembered(root, &artworkKey, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"Artwork.Row.Library"] || gridArtwork(view);
    });
}
