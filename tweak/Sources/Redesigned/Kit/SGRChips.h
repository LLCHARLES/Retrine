#import <UIKit/UIKit.h>

void SGRGlassFlatBox(UIView *view, BOOL prominent);
// From the safe area's leading edge to Back's circle. Spotify's header rests its 32pt disc on the 16pt page margin, and
// the 44pt circle is centered on it.
extern const CGFloat SGRBackCircleInset;
// `overPhoto` is for a page whose bar stands on a photo of any brightness: under Reduce Transparency the circle is then
// the opaque gray of the page's other buttons, where the pale film would leave the white glyph on the photo.
void SGRGlassBackButton(UIView *button, BOOL overPhoto);
void SGRGlassEncoreChip(UIView *chip);
void SGRGlassIdentifiedControls(UIView *root, NSArray<NSString *> *identifiers);
