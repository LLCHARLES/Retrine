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

@interface SGRLandscapeCover () <SGPlayerStateObserver>
@end

@implementation SGRLandscapeCover {
    UIImageView *_still;
    CAGradientLayer *_fade;
    UIView *_clip, *_mirror;
    CAGradientLayer *_mirrorDim;
    NSURL *_file;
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
    self.layer.mask = enabled ? _fade : nil;
    _fade.startPoint = CGPointMake(right ? 1 : 0, 0.5);
    _fade.endPoint = CGPointMake(right ? 0 : 1, 0.5);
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
    if (_clip && self.bounds.size.width > self.bounds.size.height * 1.5) {
        // Own layer: m1's mirror -- the clip square at the leading edge, its flipped copy carrying the
        // picture on toward the column under the same fade. A tall clip (3:4) stands larger, centred
        // a quarter across, as m1 places it.
        CGSize size = _player.currentItem.presentationSize;
        CGFloat aspect = size.height > 0 ? size.width / size.height : 1;
        CGFloat tall = self.bounds.size.height;
        CGRect square;
        if (aspect > 0 && aspect < 0.9) {
            CGFloat height = tall * 1.16, width = height * aspect;
            square = CGRectMake(tall * 0.51 - width / 2, -tall * 0.015, width, height);
        } else square = CGRectMake(0, 0, tall, tall);
        _clip.frame = square;
        _clip.layer.sublayers.firstObject.frame = _clip.bounds;
        if (!_mirror) {
            _mirror = [UIView new];
            _mirror.clipsToBounds = YES;
            AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:_player];
            layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
            layer.masksToBounds = YES;
            [_mirror.layer addSublayer:layer];
            [self insertSubview:_mirror belowSubview:_clip];
        }
        _mirror.hidden = NO;
        _mirror.bounds = CGRectMake(0, 0, square.size.width, square.size.height);
        _mirror.center = CGPointMake(CGRectGetMaxX(square) + square.size.width / 2, CGRectGetMidY(square));
        _mirror.transform = CGAffineTransformMakeScale(-1, 1);
        _mirror.layer.sublayers.firstObject.frame = _mirror.bounds;
        // m1's wash over the mirror: dimmed to 0.55 toward the column, blurred, saturated 1.5.
        if (!_mirrorDim) {
            _mirrorDim = [CAGradientLayer layer];
            _mirrorDim.startPoint = CGPointMake(0, 0.5);
            _mirrorDim.endPoint = CGPointMake(1, 0.5);
            // The mirror is flipped, so its gradient runs dim-to-clear in local space to read
            // clear-to-dim on screen, toward the column.
            _mirrorDim.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.55].CGColor,
                                  (id)UIColor.clearColor.CGColor];
            _mirrorDim.locations = @[@0.35, @0.9];
            [_mirror.layer addSublayer:_mirrorDim];
            id blur = [NSClassFromString(@"CAFilter") filterWithType:@"gaussianBlur"];
            [blur setValue:@18 forKey:@"inputRadius"];
            id saturate = [NSClassFromString(@"CAFilter") filterWithType:@"colorSaturate"];
            [saturate setValue:@1.5 forKey:@"inputAmount"];
            NSMutableArray *filters = [NSMutableArray new];
            if (blur) [filters addObject:blur];
            if (saturate) [filters addObject:saturate];
            _mirror.layer.sublayers.firstObject.filters = filters.count ? filters : nil;
        }
        _mirrorDim.frame = _mirror.bounds;
    } else {
        _mirror.hidden = YES;
        _clip.frame = self.bounds;
        _clip.layer.sublayers.firstObject.frame = _clip.bounds;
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
    [self showClip:file animated:animated];
    [self playOrHold];
    // Until the playing track's own picture is in, the last one stays.
    NSString *owner = nil;
    UIImage *picture = voice ? SGPlayerVoiceArtwork() : file ? poster : SGRNowPlayingArtwork(&owner, NULL);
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

- (void)dropClip {
    [_looper disableLooping];
    [_player pause];
    [_mirror removeFromSuperview];
    _mirror = nil;
    _mirrorDim = nil;
    _looper = nil;
    _player = nil;
    _file = nil;
}

- (void)showClip:(NSURL *)file animated:(BOOL)animated {
    if (file == _file || [file isEqual:_file]) return;
    UIView *last = _clip;
    [self dropClip];
    _clip = nil;
    if (_suppressesClip) [last removeFromSuperview];
    else if (last) {
        SGRAnimate(SGRMotionFade, ^{ last.alpha = 0; }, ^(BOOL finished) {
            [last removeFromSuperview];
        });
    }
    if (!file) {
        if (self.clipChanged) self.clipChanged();
        return;
    }
    _file = file;
    _player = [AVQueuePlayer new];
    _player.muted = YES;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:[AVPlayerItem playerItemWithURL:file]];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:_player];
    layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    layer.masksToBounds = YES;
    [_clip.layer addSublayer:layer];
    [self addSubview:_clip];
    [self setNeedsLayout];
    if (animated) {
        _clip.alpha = 0;
        UIView *clip = _clip;
        SGRAnimate(SGRMotionFade, ^{ clip.alpha = 1; }, nil);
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
