// The landscape player's picture (PlayerLandscape.h), fading out toward the player's controls into the field behind it.
//
// The animated artwork's clip plays over the still picture, under the same fade. The clip is the one the portrait player
// has (SGRPlayerMotionClip), whose own copy is held still under this screen, so there is none under Reduce Motion or
// in Low Power Mode. It plays while the song does, in a window, with the app in front.
#import <AVFoundation/AVFoundation.h>
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerVoice.h"
#import "Player.h"
#import "PlayerLandscape.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"

// Where the picture starts to fade, as a share of its width. It is gone at its edge.
static const CGFloat kFadeFrom = 0.55;
// m1 SystemLandscape's clip constants, verbatim.
static const CGFloat kClipStretch = 4.5, kBlurFrom = 0.86, kBlurRadius = 72;
static const CGFloat kSideBlur[][2] = {{0, 0}, {0.05, 0.06}, {0.12, 0.2}, {0.22, 0.45}, {0.36, 0.75}, {0.55, 1}};
static const CGFloat kLeadBlurEdge = 0.6, kLeadBlurAtClip = 0, kLeadBlurInside = 0;
static const CGFloat kWashSaturation = 1.5;
static const CGFloat kWashDim = 0.55, kWashDimRamp = 120;
static const CGFloat kClipZoom = 1.08, kTallHeight = 1.16, kTallTop = -0.015, kTallCentre = 0.255, kTallFrom = 1.1;
static const CGFloat kM1ColumnLeft = 0.495;
@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

@interface SGRLandscapeCover () <SGPlayerStateObserver>
@end

@implementation SGRLandscapeCover {
    UIImageView *_still;
    CAGradientLayer *_fade;
    UIView *_clip;
    CAReplicatorLayer *_clipCopy, *_clipLead;
    AVPlayerLayer *_clipLayer;
    CAGradientLayer *_clipDim;
    UIView *_clipTint;
    CAGradientLayer *_clipTintMask;
    NSString *_blurKey;
    BOOL _fadeRight, _fadeEnabled;
    NSURL *_file;
    CGFloat _clipAspect;   // the clip's height over its width, from its poster (m1's way)
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _suppressesClip = SGRActiveLyricsBackground() != SGRLyricsBackgroundPlayer;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _still = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_still);
    _still.contentMode = UIViewContentModeScaleAspectFill;
    _still.clipsToBounds = YES;
    [self addSubview:_still];
    // Eased at both ends: a straight ramp shows a line where it starts.
    _fade = [CAGradientLayer layer];
    _fade.startPoint = CGPointMake(0, 0.5);
    _fade.endPoint = CGPointMake(1, 0.5);
    NSMutableArray *colors = [NSMutableArray new], *stops = [NSMutableArray new];
    for (int i = 0; i <= 8; i++) {
        CGFloat t = i / 8.0;
        [colors addObject:(id)[UIColor colorWithWhite:0 alpha:1 - t * t * (3 - 2 * t)].CGColor];
        [stops addObject:@(kFadeFrom + (1 - kFadeFrom) * t)];
    }
    _fade.colors = colors;
    _fade.locations = stops;
    self.layer.mask = _fade;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(takePicture) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(takePicture) name:SGPlayerVoiceDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(pictureChanged) name:SGRPlayerMotionDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(playOrHold) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(resigning) name:UIApplicationWillResignActiveNotification object:nil];
    SGAddPlayerStateObserver(self);
    [self refresh:NO];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self dropClip];
}

- (void)fadeFromRight:(BOOL)right enabled:(BOOL)enabled {
    // Stored, then applied in layout: a mirrored clip carries its own wash to the edges and the still
    // picture's fade would cut it, and layout runs after this on every pass.
    _fadeRight = right;
    _fadeEnabled = enabled;
    [self setNeedsLayout];
}

- (void)setMirrorClip:(BOOL)mirrorClip {
    if (_mirrorClip == mirrorClip) return;
    _mirrorClip = mirrorClip;
    [self setNeedsLayout];
}

- (BOOL)hasClip {
    return _file != nil;
}

- (void)setFramed:(BOOL)framed {
    if (_framed == framed && (!framed || self.layer.shadowRadius == SGRPlayerCoverRadius())) return;
    _framed = framed;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius = self.framed ? SGRPlayerCoverRadius() : 0;
    _still.layer.cornerRadius = _clip.layer.cornerRadius = radius;
    _still.layer.cornerCurve = _clip.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.shadowOpacity = self.framed ? 0.3 : 0;
    self.layer.shadowRadius = radius;
    self.layer.shadowOffset = CGSizeMake(0, radius / 2);
    self.layer.shadowPath = self.framed ? [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath : nil;
    _still.frame = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = self.bounds;
    _fade.startPoint = CGPointMake(_fadeRight ? 1 : 0, 0.5);
    _fade.endPoint = CGPointMake(_fadeRight ? 0 : 1, 0.5);
    BOOL mirror = _clip && _mirrorClip && self.bounds.size.width > self.bounds.size.height;
    self.layer.mask = mirror || !_fadeEnabled ? nil : _fade;
    _still.hidden = mirror;
    if (mirror) {
        // m1 SystemLandscape's clip layout, verbatim in structure: square full height zoomed, tall
        // larger a quarter across, mirrored stretched copy, wash dim + saturation, variable blur.
        CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
        CGFloat aspect = _clipAspect > 0 ? _clipAspect : 1;
        BOOL tall = aspect > kTallFrom;
        CGRect clipRect;
        if (tall) {
            CGFloat height = round(H * kTallHeight), width = round(height / aspect);
            clipRect = CGRectMake(round(W * kTallCentre - width / 2), round(H * kTallTop), width, height);
        } else {
            CGFloat side = MIN(H, round(W * kM1ColumnLeft)), bleed = side * (kClipZoom - 1) / 2;
            clipRect = CGRectMake(-bleed, -bleed, side + 2 * bleed, H + 2 * bleed);
        }
        CGFloat clipLeft = MAX(0, CGRectGetMinX(clipRect)), clipRight = tall ? CGRectGetMaxX(clipRect) : MIN(H, round(W * kM1ColumnLeft));
        CGFloat clipWidth = clipRight - clipLeft;
        _clip.frame = self.bounds;
        _clipCopy.frame = self.bounds;
        _clipLead.frame = self.bounds;
        _clipLayer.frame = clipRect;
        CATransform3D flip = CATransform3DMakeTranslation(-clipRight, 0, 0);
        flip = CATransform3DConcat(flip, CATransform3DMakeScale(-kClipStretch, 1, 1));
        _clipCopy.instanceTransform = CATransform3DConcat(flip, CATransform3DMakeTranslation(clipRight, 0, 0));
        _clipCopy.instanceCount = 2;
        _clipLead.instanceCount = clipLeft > 0 ? 2 : 1;
        CATransform3D lead = CATransform3DMakeTranslation(-clipLeft, 0, 0);
        lead = CATransform3DConcat(lead, CATransform3DMakeScale(-1, 1, 1));
        _clipLead.instanceTransform = CATransform3DConcat(lead, CATransform3DMakeTranslation(clipLeft, 0, 0));
        _clipDim.frame = self.bounds;
        _clipTint.frame = self.bounds;
        _clipTint.layer.sublayers.firstObject.frame = self.bounds;
        _clipTintMask.frame = self.bounds;
        CGFloat dimFrom = clipLeft + clipWidth * kBlurFrom;
        _clipTintMask.locations = @[@(dimFrom / W), @(MIN(1, (dimFrom + kWashDimRamp) / W))];
        _clipDim.locations = @[@(dimFrom / W), @(MIN(1, (dimFrom + kWashDimRamp) / W))];
        [self sideBlurFrom:clipRight lead:clipLeft width:clipWidth size:self.bounds.size];
    } else {
        // Upstream's full-height fade: undo every m1 layer a centred pass may have left behind, so
        // switching to fill (or cinema, right, two-sided, decorated) shows the plain clip again.
        _clip.frame = self.bounds;
        _clipCopy.frame = _clip.bounds;
        _clipLead.frame = _clip.bounds;
        _clipCopy.instanceCount = 1;
        _clipCopy.instanceTransform = CATransform3DIdentity;
        _clipLead.instanceCount = 1;
        _clipLead.instanceTransform = CATransform3DIdentity;
        _clipLayer.frame = _clip.bounds;
        _clipDim.frame = CGRectZero;
        _clipTint.frame = CGRectZero;
        _clipTint.layer.sublayers.firstObject.frame = CGRectZero;
        _clipTintMask.frame = CGRectZero;
        _clip.layer.filters = nil;
        _blurKey = nil;
    }
    [CATransaction commit];
}

// On the next turn of the run loop: a skip lets the last clip go and brings the next in one after the other.
- (void)pictureChanged {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(takePicture) object:nil];
    [self performSelector:@selector(takePicture) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
}

- (void)takePicture {
    [self refresh:YES];
}

- (void)setSuppressesClip:(BOOL)suppressesClip {
    if (_suppressesClip == suppressesClip) return;
    _suppressesClip = suppressesClip;
    // Yield before the field starts playing; on return let the player's clip selection settle first.
    if (suppressesClip) [self takePicture];
    else [self pictureChanged];
}

- (void)refresh:(BOOL)animated {
    UIImage *poster = nil;
    BOOL voice = SGPlayerVoice();
    NSURL *file = voice || _suppressesClip ? nil : SGRPlayerMotionClip(&poster);
    // Own layer: pausing freezes the clip itself, as m1's does; it does not swap to the still cover.
    // The portrait clip source lets go while paused, so keep the file already playing here.
    if (!file && _file && !voice && !_suppressesClip && SGPlayerState().isPaused) file = _file;
    if (file && (![file isEqual:_file] || _clipAspect <= 0)) {
        // m1's way: the poster's proportions say whether the clip is the tall 3:4 one. Reading the
        // player's presentationSize instead laid a tall clip out square until the item was ready,
        // tight to the leading edge with no mirrored band before it.
        _clipAspect = poster.size.width > 0 ? poster.size.height / poster.size.width : 0;
        if (_clipAspect <= 0) {
            _clipAspect = 1;
            __weak SGRLandscapeCover *weakSelf = self;
            [[AVURLAsset assetWithURL:file] loadTracksWithMediaType:AVMediaTypeVideo
                                                  completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
                AVAssetTrack *track = tracks.firstObject;
                if (!track) return;
                CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
                if (fabs(size.width) <= 0) return;
                CGFloat aspect = fabs(size.height / size.width);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRLandscapeCover *cover = weakSelf;
                    if (!cover || ![cover->_file isEqual:file]) return;
                    cover->_clipAspect = aspect;
                    [cover setNeedsLayout];
                });
            }];
        }
        [self setNeedsLayout];
    }
    [self showClip:file animated:animated];
    [self playOrHold];
    // Until the playing track's own picture is in, the last one stays.
    NSString *owner = nil;
    // Paused with the clip held (above), poster is nil; keep the picture already up.
    UIImage *picture = voice ? SGPlayerVoiceArtwork() : file ? (poster ?: _still.image) : SGRNowPlayingArtwork(&owner, NULL);
    SPTPlayerTrack *track = SGPlayerState().track;
    if (!voice && !file && ![owner isEqual:SGURIString(track.URI)]) {
        if (picture && track.URI && SGRTrackArtworkSource(track, NULL)) return;
        picture = nil;
    }
    if (picture == _still.image) return;
    if (!animated) _still.image = picture;
    // On the field's clock, so the picture and the colors behind it change as one.
    else [UIView transitionWithView:_still duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                         animations:^{ self->_still.image = picture; } completion:nil];
}

#pragma mark - the clip

// m1's sideBlurFrom:lead:width:size:, verbatim.
- (void)sideBlurFrom:(CGFloat)edge lead:(CGFloat)lead width:(CGFloat)width size:(CGSize)size {
    if (size.width < 1 || size.height < 1) return;
    NSString *key = [NSString stringWithFormat:@"%.0fx%.0f %.0f %.0f %.0f", size.width, size.height, edge, lead, width];
    if ([key isEqualToString:_blurKey]) return;
    _blurKey = key;
    NSMutableArray *colors = [NSMutableArray array];
    CGFloat locations[16];
    NSUInteger n = 0;
    if (lead > 0) {
        CGFloat leadStops[3][2] = {{0, kLeadBlurEdge}, {lead, kLeadBlurAtClip}, {lead + width * kLeadBlurInside, 0}};
        for (int i = 0; i < 3; i++, n++) {
            [colors addObject:(id)[UIColor colorWithWhite:0 alpha:leadStops[i][1]].CGColor];
            locations[n] = MIN(1, MAX(0, leadStops[i][0] / size.width));
        }
    }
    NSUInteger count = sizeof(kSideBlur) / sizeof(kSideBlur[0]);
    for (NSUInteger i = 0; i < count && n < 15; i++, n++) {
        [colors addObject:(id)[UIColor colorWithWhite:0 alpha:kSideBlur[i][1]].CGColor];
        locations[n] = MIN(1, MAX(0, (edge + width * kSideBlur[i][0]) / size.width));
    }
    const CGFloat *at = locations;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = NO;
    UIImage *mask = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, at);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(size.width, 0),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    }];
    id blur = [CAFilter filterWithType:@"variableBlur"];
    [blur setValue:@(kBlurRadius) forKey:@"inputRadius"];
    [blur setValue:(__bridge id)mask.CGImage forKey:@"inputMaskImage"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
    _clip.layer.filters = blur ? @[blur] : nil;
}


- (void)dropClip {
    [_looper disableLooping];
    [_player pause];
    _clipTint = nil;
    _clipLayer = nil;
    _clipCopy = nil;
    _clipLead = nil;
    _clipDim = nil;
    _clipTintMask = nil;
    _blurKey = nil;
    _looper = nil;
    _player = nil;
    _file = nil;
}

- (void)showClip:(NSURL *)file animated:(BOOL)animated {
    if (file == _file || [file isEqual:_file]) return;
    UIView *last = _clip;
    UIView *lastTint = _clipTint;
    [self dropClip];
    _clip = nil;
    if (_suppressesClip) {
        [last removeFromSuperview];
        [lastTint removeFromSuperview];
    } else if (last) {
        SGRAnimate(SGRMotionFade, ^{ last.alpha = 0; lastTint.alpha = 0; }, ^(BOOL finished) {
            [last removeFromSuperview];
            [lastTint removeFromSuperview];
        });
    }
    if (!file) {
        _still.hidden = NO;
        if (self.clipChanged) self.clipChanged();
        return;
    }
    // The still picture does not pad the clip out: the mirrored copies fill the sides (m1).
    _still.hidden = YES;
    _file = file;
    _player = [AVQueuePlayer new];
    _player.muted = YES;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:[AVPlayerItem playerItemWithURL:file]];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    _clip.userInteractionEnabled = NO;
    _clipLayer = [AVPlayerLayer playerLayerWithPlayer:_player];
    _clipLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _clipCopy = [CAReplicatorLayer layer];
    _clipCopy.anchorPoint = CGPointZero;
    _clipCopy.instanceCount = 2;
    _clipLead = [CAReplicatorLayer layer];
    _clipLead.anchorPoint = CGPointZero;
    [_clipLead addSublayer:_clipLayer];
    [_clipCopy addSublayer:_clipLead];
    [_clip.layer addSublayer:_clipCopy];
    _clipDim = [CAGradientLayer layer];
    _clipDim.startPoint = CGPointMake(0, 0.5);
    _clipDim.endPoint = CGPointMake(1, 0.5);
    _clipDim.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:kWashDim].CGColor];
    [_clip.layer addSublayer:_clipDim];
    [self addSubview:_clip];
    _clipTint = [UIView new];
    _clipTint.userInteractionEnabled = NO;
    Class backdrop = NSClassFromString(@"CABackdropLayer");
    id saturate = [CAFilter filterWithType:@"colorSaturate"];
    if (backdrop && saturate) {
        [saturate setValue:@(kWashSaturation) forKey:@"inputAmount"];
        CALayer *layer = [backdrop layer];
        layer.filters = @[saturate];
        layer.name = @"tint";
        [_clipTint.layer addSublayer:layer];
        _clipTintMask = [CAGradientLayer layer];
        _clipTintMask.startPoint = CGPointMake(0, 0.5);
        _clipTintMask.endPoint = CGPointMake(1, 0.5);
        _clipTintMask.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
        _clipTint.layer.mask = _clipTintMask;
    }
    [self addSubview:_clipTint];
    [self setNeedsLayout];
    if (animated) {
        _clip.alpha = 0;
        _clipTint.alpha = 0;
        UIView *clip = _clip;
        UIView *tint = _clipTint;
        SGRAnimate(SGRMotionFade, ^{ clip.alpha = 1; tint.alpha = 1; }, nil);
    }
    [self playOrHold];
    if (self.clipChanged) self.clipChanged();
}

- (void)playOrHold {
    if (self.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive && !SGPlayerState().isPaused) [_player play];
    else [_player pause];
}

// Told before the state says so.
- (void)resigning {
    [_player pause];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self takePicture];
    [self playOrHold];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self playOrHold];
}

@end
