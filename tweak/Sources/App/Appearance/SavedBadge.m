#import "Settings/SGSavedBadge.h"
#import "Redesigned/Kit/SGRAddSymbol.h"

// Album search uses the launch mark in either look, independently of the redesigned button hooks.
__attribute__((constructor)) static void installSavedBadge(void) {
    if (SGRSavedMarkChosen() == SGRSavedMarkSpotify) return;
    [NSNotificationCenter.defaultCenter addObserverForName:SGSavedBadgeRequested object:nil queue:nil usingBlock:^(NSNotification *note) {
        UIImageView *badge = note.object;
        SGRAddGlyph glyph = SGRAddGlyphFor(YES, YES, NO, SGRPlayerAddStyleOff, SGRSavedMarkChosen());
        badge.image = [UIImage systemImageNamed:SGRAddSymbol(glyph, YES)];
        badge.preferredSymbolConfiguration = SGRAddConfiguration(glyph, SGStatusBadgeSize, NO);
    }];
}
