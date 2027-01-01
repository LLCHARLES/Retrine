#import <UIKit/UIKit.h>

void SGRGlassFlatBox(UIView *view, BOOL prominent);
// From the safe area's leading edge to Back's circle. Spotify's header rests its 32pt disc on the 16pt page margin, and
// the 44pt circle is centered on it.
extern const CGFloat SGRBackCircleInset;
void SGRGlassBackButton(UIView *button);
void SGRGlassEncoreChip(UIView *chip);
void SGRGlassIdentifiedControls(UIView *root, NSArray<NSString *> *identifiers);
