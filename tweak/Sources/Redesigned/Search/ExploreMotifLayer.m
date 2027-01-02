#import "ExploreMotifLayer.h"
#import "ExploreModel.h"

@implementation SGRExploreMotifLayer {
    CAShapeLayer *_fieldDots;
    CAShapeLayer *_accentDots;
    NSString *_title;
    UIColor *_tintColor;
    BOOL _rtl;
    CGSize _laidSize;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.masksToBounds = YES;
    _fieldDots = [CAShapeLayer layer];
    _accentDots = [CAShapeLayer layer];
    [self addSublayer:_fieldDots];
    [self addSublayer:_accentDots];
    return self;
}

- (void)configureWithTitle:(NSString *)title tintColor:(UIColor *)color rtl:(BOOL)rtl {
    BOOL sameTitle = (_title == title) || [_title isEqualToString:title];
    BOOL sameColor = (_tintColor == color) || (_tintColor && color && CGColorEqualToColor(_tintColor.CGColor, color.CGColor));
    if (sameTitle && sameColor && _rtl == rtl && !CGSizeEqualToSize(_laidSize, CGSizeZero)) return;
    _title = [title copy];
    _tintColor = color;
    _rtl = rtl;
    _laidSize = CGSizeZero;
    [self setNeedsLayout];
}

static UIColor *liftedDotColor(UIColor *color, CGFloat lift, CGFloat alpha) {
    CGFloat h = 0, s = 0, b = 0, a = 1;
    if (color && [color getHue:&h saturation:&s brightness:&b alpha:&a]) {
        CGFloat newS = MAX(0.12, s * 0.72);
        CGFloat newB = MIN(1.0, MAX(b, 0.35) + lift);
        return [UIColor colorWithHue:h saturation:newS brightness:newB alpha:alpha];
    }
    return [UIColor colorWithWhite:1.0 alpha:alpha];
}

- (void)layoutSublayers {
    [super layoutSublayers];
    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds) || CGSizeEqualToSize(_laidSize, bounds.size)) return;
    _laidSize = bounds.size;

    CGFloat r = 0.2, g = 0.45, b = 0.38, a = 1.0;
    if (_tintColor) [_tintColor getRed:&r green:&g blue:&b alpha:&a];
    SGRExploreMotifSpec spec = SGRExploreMotifForTile(_title, r, g, b);

    CGFloat step = MAX(5.0, MIN(7.5, bounds.size.width / (CGFloat)MAX(12U, spec.columns)));
    NSInteger cols = MAX(6, (NSInteger)floor((bounds.size.width - 12.0) / step));
    NSInteger rows = MAX(4, (NSInteger)floor((bounds.size.height - 12.0) / step));
    CGFloat originX = (bounds.size.width - (cols - 1) * step) * 0.5;
    CGFloat originY = (bounds.size.height - (rows - 1) * step) * 0.5;

    NSInteger innerCols = MIN(cols - 2, (NSInteger)spec.innerColumns);
    NSInteger innerRows = MIN(rows - 1, (NSInteger)spec.innerRows);
    // Align the bright geometric motif toward the trailing side so the leading title stays crisp.
    NSInteger innerStartCol = _rtl ? 1 : MAX(1, cols - innerCols - 2);
    NSInteger innerStartRow = MAX(1, (rows - innerRows) / 2);

    CGFloat baseRadius = MAX(1.0, step * 0.17);
    CGFloat accentRadius = MAX(1.3, step * 0.23);

    CGMutablePathRef fieldPath = CGPathCreateMutable();
    CGMutablePathRef accentPath = CGPathCreateMutable();

    for (NSInteger row = 0; row < rows; row++) {
        for (NSInteger col = 0; col < cols; col++) {
            CGFloat cx = originX + col * step;
            CGFloat cy = originY + row * step;
            BOOL inBox = (col >= innerStartCol && col < innerStartCol + innerCols &&
                          row >= innerStartRow && row < innerStartRow + innerRows);
            BOOL isAccent = NO;
            if (spec.patternStyle == 0) {
                // Framed luminous dot square (matching the Explore Moods & genres graphic reference).
                isAccent = inBox;
            } else if (spec.patternStyle == 1) {
                // Stepped halftone block: inner square with outer corner echo.
                BOOL border = inBox && (col == innerStartCol || col == innerStartCol + innerCols - 1 ||
                                        row == innerStartRow || row == innerStartRow + innerRows - 1);
                BOOL core = (col >= innerStartCol + 2 && col < innerStartCol + innerCols - 2 &&
                             row >= innerStartRow + 1 && row < innerStartRow + innerRows - 1);
                isAccent = border || core;
            } else {
                // Geometric diamond cluster centered in the trailing half.
                CGFloat centerCol = innerStartCol + (innerCols - 1) * 0.5;
                CGFloat centerRow = innerStartRow + (innerRows - 1) * 0.5;
                CGFloat manhattan = fabs(col - centerCol) / MAX(1.0, innerCols * 0.55)
                                  + fabs(row - centerRow) / MAX(1.0, innerRows * 0.55);
                isAccent = manhattan <= 1.05;
            }

            if (isAccent) {
                CGPathAddEllipseInRect(accentPath, NULL, CGRectMake(cx - accentRadius, cy - accentRadius, accentRadius * 2.0, accentRadius * 2.0));
            } else {
                CGPathAddEllipseInRect(fieldPath, NULL, CGRectMake(cx - baseRadius, cy - baseRadius, baseRadius * 2.0, baseRadius * 2.0));
            }
        }
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fieldDots.frame = bounds;
    _accentDots.frame = bounds;
    _fieldDots.path = fieldPath;
    _accentDots.path = accentPath;
    _fieldDots.fillColor = liftedDotColor(_tintColor, 0.25, (CGFloat)spec.baseDotOpacity).CGColor;
    _accentDots.fillColor = liftedDotColor(_tintColor, 0.48, (CGFloat)spec.accentDotOpacity).CGColor;
    [CATransaction commit];

    CGPathRelease(fieldPath);
    CGPathRelease(accentPath);
}

@end
