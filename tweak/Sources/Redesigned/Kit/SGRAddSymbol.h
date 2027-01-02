#import "SGRRefinements.h"

static const CGFloat SGRDotSize = 10, SGRSavedHeartSize = 18, SGRPlayerAddSize = 22, SGRStarScale = 0.92;
SGRAddGlyph SGRPlayerAddGlyph(BOOL saved, BOOL enabled);

static inline NSString *SGRAddSymbol(SGRAddGlyph glyph, BOOL saved) {
    switch (glyph) {
        case SGRAddGlyphSpotify: return saved ? @"checkmark.circle.fill" : @"plus.circle";
        case SGRAddGlyphPlainCheck: return @"checkmark";
        case SGRAddGlyphPlainPlus: return @"plus";
        case SGRAddGlyphDot: return @"circle.fill";
        case SGRAddGlyphStarFilled: return @"star.fill";
        case SGRAddGlyphStarOutline: return @"star";
        case SGRAddGlyphSavedHeart:
        case SGRAddGlyphHeartFilled: return @"heart.fill";
        case SGRAddGlyphHeartOutline: return @"heart";
    }
}

static inline UIImageSymbolConfiguration *SGRAddConfiguration(SGRAddGlyph glyph, CGFloat size, BOOL playerOverride) {
    UIImageSymbolWeight weight = UIImageSymbolWeightMedium;
    switch (glyph) {
        case SGRAddGlyphDot: size = SGRDotSize; break;
        case SGRAddGlyphSavedHeart: size = SGRSavedHeartSize; break;
        case SGRAddGlyphPlainCheck:
        case SGRAddGlyphPlainPlus: weight = UIImageSymbolWeightBold; break;
        case SGRAddGlyphStarFilled:
        case SGRAddGlyphStarOutline:
            if (!playerOverride) {
                size *= SGRStarScale;
                weight = UIImageSymbolWeightSemibold;
            }
            break;
        default: break;
    }
    return [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
}
