- (void)setScreenHeight:(CGFloat)height {
    if (height == _screenHeight) return;
    _screenHeight = height;
    [self setNeedsLayout];
}

// Black down to `from`, then clear by `to`, eased at both ends: a straight ramp shows a line where it starts.
static void easeOut(CAGradientLayer *gradient, CGFloat from, CGFloat to) {
    NSMutableArray *colors = [NSMutableArray array], *stops = [NSMutableArray array];
    for (int i = 0; i <= 8; i++) {
        CGFloat t = i / 8.0;
        [colors addObject:(id)[UIColor colorWithWhite:0 alpha:1 - t * t * (3 - 2 * t)].CGColor];
        [stops addObject:@(from + (to - from) * t)];
    }
    gradient.colors = colors;
    gradient.locations = stops;
}

- (void)framingChanged:(NSNotification *)note {
    if (note.object && ![note.object isEqual:_framingAlbum]) return;
    _framedSize = CGSizeZero;
    [self setNeedsLayout];
}
- (void)setFramingAlbum:(NSString *)album {
    _framingAlbum = album.copy;
    [self framingChanged:nil];
}
- (void)placeVideo {
    CGSize size = _still.bounds.size;
    if (!_framingPoster || CGRectIsEmpty(_still.bounds) || !SGImageFramingHas(SGImageFramingAlbum, _framingAlbum)) {
        _clip.frame = _still.bounds;
        if (_framingPoster) _still.contents = (__bridge id)_framingPoster.CGImage;
        return;
    }
    SGImageFraming framing = SGImageFramingGet(SGImageFramingAlbum, _framingAlbum);
    SGImageFramingPlace(_clip, _framingPoster.size, size, framing);
    if (!CGSizeEqualToSize(size, _framedSize)) {
        _framedSize = size;
        CGFloat scale = _framingPoster.size.width / size.width;
        UIImage *still = SGImageFramingRender(_framingPoster, framing, CGSizeMake(_framingPoster.size.width, round(size.height * scale)));
        _still.contents = (__bridge id)still.CGImage;
    }
}
- (void)layOutFullWidth:(CGRect)bounds {
    CGFloat height = MAX(1, bounds.size.height), screen = _screenHeight > 0 ? _screenHeight : height;
    _picture.frame = bounds;
    // One bitmap of the picture, its fade and its dim, drawn again only when one of them changes, however the field moves.
    _picture.layer.shouldRasterize = YES;
    _picture.layer.rasterizationScale = MAX(1, self.traitCollection.displayScale);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _still.frame = bounds;
    _clipMask.frame = bounds;
    _dim.frame = bounds;
    CGFloat topEnd = screen * kDimTop;
    easeOut(_dim, MIN(1, topEnd / height), MIN(1, (topEnd + kStillDimFade) / height));
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    if (_fullWidthCover) {
        [self layOutFullWidth:bounds];
        return;
    }
    if (_inCover) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _picture.frame = bounds;
        _still.frame = bounds;
        [self placeVideo];
        [CATransaction commit];
        return;
    }
    CGFloat width = bounds.size.width, total = MAX(1, bounds.size.height);
    CGFloat screen = _screenHeight > 0 ? _screenHeight : total;
    CGFloat height = round(width * _aspect);
    if (_aspect > kCanvasAspect) height = MAX(height, screen);
    BOOL tall = height < screen - 0.5;
    CGFloat from = tall ? kTallFootFrom : kFootFrom;
    CGFloat seam = round(height * from), blurBy = MIN(seam, round(screen * kBlurByControls));
    _picture.frame = bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _still.frame = CGRectMake(0, 0, width, height);
    [self placeVideo];
    _clipMask.frame = _still.bounds;
    _clipMask.locations = @[@0, @(from), @1];
    _foot.frame = CGRectMake(0, seam, width, MAX(0, total - seam));
    BOOL shorter = _veilRow && tall && total > seam;
    _veil.hidden = !shorter;
    [self layoutSoftFor:shorter || !tall width:width height:height total:total blurBy:blurBy];
    if (shorter) {
        _veil.frame = _foot.frame;
        CGRect geometry = CGRectMake(seam, height, width, total);
        if (!CGRectEqualToRect(geometry, _veilFor)) {
            _veilFor = geometry;
            _veilShade.rampTo = -1;   // drawn again below, once the ramp is laid out
        }
    }
    _dim.frame = bounds;
    _deepen.frame = bounds;
    _lift.frame = bounds;
    // The window's safe area: this view's own, on the field in the player's list, reads none.
    CGFloat safeTop = self.window.safeAreaInsets.top;
    _scrim.frame = CGRectMake(0, 0, width, safeTop + kStillScrimBelowSafeTop);
    NSNumber *(^at)(CGFloat) = ^NSNumber *(CGFloat y) { return @(MIN(1, y / total)); };
    // Whole again by the controls.
    CGRect line = SGRPlayerVisibleClipLineIn(self);
    CGFloat dimFrom = CGRectIsNull(line) ? blurBy : MIN(blurBy, MAX(0, CGRectGetMinY(line)));
    // The band at the top reaches as far as there is something to read: the status bar, and the header while it
    // shows more than the grabber.
    CGFloat bandEnd = SGRPlayerHeaderShowsIn(self) ? screen * kDimTop : safeTop;
    CGFloat topEnd = MIN(bandEnd, dimFrom);
    CGFloat fadeEnd = topEnd + kDimFade, rampFrom = MAX(fadeEnd, screen * kBottomStart);
    NSMutableArray *stops = [NSMutableArray arrayWithObjects:@0, at(topEnd), nil];
    for (int i = 1; i <= kDimSteps; i++) [stops addObject:at(topEnd + (fadeEnd - topEnd) * i / kDimSteps)];
    [stops addObject:at(rampFrom)];
    for (int j = 1; j <= kRampSteps; j++) [stops addObject:at(rampFrom + (screen - rampFrom) * j / kRampSteps)];
    _dim.locations = stops;
    NSMutableArray *deepen = [NSMutableArray arrayWithObject:at(rampFrom)];
    for (int j = 1; j <= kRampSteps; j++) [deepen addObject:at(rampFrom + (screen - rampFrom) * j / kRampSteps)];
    _deepen.locations = deepen;
    _rampFrom = rampFrom;
    _rampTo = screen;
    [self redrawVeilIfShaded];
    CGFloat liftFrom = screen * kLiftFrom;
    NSMutableArray *lift = [NSMutableArray arrayWithObject:at(liftFrom)];
    for (int j = 1; j <= kRampSteps; j++) [lift addObject:at(liftFrom + (screen - liftFrom) * j / kRampSteps)];
    _lift.locations = lift;
    [CATransaction commit];
}

// Lighter under the veil (kDeepenVeiled), except behind the lyrics and under Increase Contrast.
- (void)updateDeepen {
    BOOL veiled = !_veil.hidden && !_lyricsUp && !UIAccessibilityDarkerSystemColorsEnabled();
    float opacity = (float)([self adjusted] ? 0 : veiled ? kDeepenVeiled : kDeepenBottom);
    if (_deepen.opacity != opacity) _deepen.opacity = opacity;
}

// Whether the lyrics' blur does for a full-height clip's foot. A mirror is itself the picture below a shorter cover, and
// a still's foot is not drawn every frame.
- (BOOL)lyricsBlurFoot {
    return _lyricsUp && _framingPoster && _veil.hidden && _picture.layer.filters.count;
}

// Full-height video needs the same untinted blur, but no reflection or color adjustment.
- (void)layoutSoftFor:(BOOL)visible width:(CGFloat)width height:(CGFloat)height total:(CGFloat)total blurBy:(CGFloat)blurBy {
    BOOL shown = visible && width > 0 && height > 0 && _soft.filters.count;
    // Under the lyrics it would be blurred every frame only to be blurred again. Its clip stays ready for them closing.
    BOOL byLyrics = [self lyricsBlurFoot];
    _soft.hidden = !shown || (_softCovered && byLyrics);
    float opacity = byLyrics ? 0 : 1;
    if (_soft.opacity != opacity) {
        // The layout turned between a full-height clip and a mirror, which no fade is for.
        [_soft removeAnimationForKey:@"opacity"];
        _soft.opacity = opacity;
    }
    if (shown && _player && !_softClip) {
        _softClip = [AVPlayerLayer layer];
        _softClip.videoGravity = AVLayerVideoGravityResizeAspectFill;
        [_softPicture addSublayer:_softClip];
    }
    if (_softClip.player != (shown ? _player : nil)) _softClip.player = shown ? _player : nil;
    [self updateDim];
    if (!shown) return;
    // Keep a whole raster texel beyond each edge so the blur never samples the underlayer on screen.
    CGFloat softWidth = (ceil(width * kSoftScale) + 2) / kSoftScale;
    _soft.frame = CGRectMake((width - softWidth) / 2, 0, softWidth, total);
    _soft.mask.frame = _soft.bounds;
    _softPicture.contents = _still.contents;
    _softPicture.bounds = _still.bounds;
    _softPicture.position = CGPointMake(softWidth / 2, height / 2);
    _softPicture.affineTransform = CGAffineTransformMakeScale(softWidth / width, 1);
    _softClip.frame = _clip.frame;
    _soft.instanceCount = _veil.hidden ? 1 : 2;
    NSNumber *(^at)(CGFloat) = ^NSNumber *(CGFloat y) { return @(MIN(1, MAX(0, y / total))); };
    CAGradientLayer *mask = (CAGradientLayer *)_soft.mask;
    if (_veil.hidden) {
        mask.type = kCAGradientLayerAxial;
        mask.startPoint = CGPointMake(0.5, 0);
        mask.endPoint = CGPointMake(0.5, 1);
        mask.locations = @[at(blurBy - kBlurRamp), at(blurBy)];
        return;
    }
    _soft.instanceTransform = SGRHeroMirror(height);
    CGFloat screen = _screenHeight > 0 ? MIN(_screenHeight, total) : total, adjustFrom = screen * kAdjustFrom;
    SGRHeroArcRamp(mask, softWidth, total, height * kSoftFrom, height * kSoftWhole);
    NSMutableArray *adjustAt = [NSMutableArray arrayWithCapacity:1 + kAdjustSteps];
    for (int j = 0; j <= kAdjustSteps; j++) [adjustAt addObject:at(adjustFrom + (screen - adjustFrom) * j / kAdjustSteps)];
    for (CAGradientLayer *layer in @[_adjust, _adjustLift]) {
        layer.frame = CGRectMake(0, 0, width, total);
        layer.locations = adjustAt;
    }
}

// The veil's picture again from the foot's colors now, for the layout it was last placed in.
- (void)redrawVeil {
    if (_veil.hidden || !_veilRow || CGRectIsEmpty(_veilFor)) return;
    _veilShade = [self veilShadeNow];
    CGImageRef image = veilImage(_veilRow, _veilFor.origin.x, _veilFor.origin.y, _veilFor.size.height, _veilShade);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _veil.contents = (__bridge id)image;
    [CATransaction commit];
    CGImageRelease(image);
}

// The dim and the deepening over the veil now (kVeilFootLuma).
- (SGRVeilShade)veilShadeNow {
    if ([self adjusted]) return (SGRVeilShade){0, 0, _rampFrom, _rampTo, NO};   // the ramps stand aside there
    return (SGRVeilShade){_dim.opacity, _deepen.opacity, _rampFrom, _rampTo, _lyricsUp};
}

// Whether the Music app's color adjustment is over the lower half.
- (BOOL)adjusted {
    return !_adjust.hidden && !_lyricsUp;
}

// The veil's picture again when the dim or the deepening over it changed since it was drawn.
- (void)redrawVeilIfShaded {
    SGRVeilShade now = [self veilShadeNow], was = _veilShade;
    if (fabs(now.dim - was.dim) > 0.01 || fabs(now.deepen - was.deepen) > 0.01 || fabs(now.rampFrom - was.rampFrom) > 0.5
        || fabs(now.rampTo - was.rampTo) > 0.5 || now.wholeDim != was.wholeDim) [self redrawVeil];
}
