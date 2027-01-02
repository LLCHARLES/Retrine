// The status bar over the artist's photo (ArtistHeader.x): dark content over a bright photo, light over a dark one, and
// where the photo lets neither read on both sides, the one that needs the lighter shade under it. The photo's picture is sampled once,
// off the main thread; what is behind the bar at a step of the scroll is looked up in that sample.
#import <UIKit/UIKit.h>
#import "Shared/ImageFraming/SGImageFraming.h"

// An image as a box shows it: filling it, framed as the listener framed it.
@interface SGRArtistStatusPicture : NSObject
// 0xRRGGBB at `place`, in fractions of the box from its top left.
- (NSInteger)rgbAt:(CGPoint)place;
@end

// Calls `done` once on the main thread, with nil when the image cannot be drawn.
void SGRArtistStatusPictureRead(UIImage *image, CGSize box, SGImageFraming framing, void (^done)(SGRArtistStatusPicture *picture));

// How much of itself a top-to-bottom gradient layer draws at `y` of its superlayer: 0 outside it or while it is hidden.
CGFloat SGRArtistGradientAlpha(CAGradientLayer *layer, CGFloat y);

enum { SGRArtistStatusRows = 5, SGRArtistStatusColumns = 16, SGRArtistStatusSamples = SGRArtistStatusRows * SGRArtistStatusColumns };
// What is behind one group of the bar's glyphs, 0xRRGGBB spread evenly over it.
typedef struct {
    NSInteger rgb[SGRArtistStatusSamples];
} SGRArtistStatusArea;

typedef struct {
    BOOL dark;       // dark content
    CGFloat share;   // of white under dark content, of black under light
} SGRArtistStatusInk;
// The one ink that reads on every area, each judged by its overall brightness: a detail in it asks for no shade. `dark` is
// the ink the bar has, kept while it reads.
SGRArtistStatusInk SGRArtistStatusInkOver(const SGRArtistStatusArea *areas, NSUInteger count, BOOL dark);
