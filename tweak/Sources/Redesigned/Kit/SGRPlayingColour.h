#import "SGRPalette.h"

#define SGRPlayingColourDidChangeNotification @"spotifyglass.redesign.playingColourDidChange"

@interface SGRPalette (PlayingSample)
// Glass needs the same sample before surface dimming to choose light or dark ink.
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong colors:(void (^)(UIColor *tint, NSInteger artworkRGB))colors;
@end

@interface SGRPalette (PlayingColour)
// Main thread. Starts following on first use; nil until the current track's artwork has a tint.
+ (UIColor *)playingColour;
// Tab glass keeps the previous undimmed sample briefly while the next cover loads.
+ (NSInteger)playingArtworkRGB;
@end
