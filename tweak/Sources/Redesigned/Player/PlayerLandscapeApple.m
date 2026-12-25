// Our own layer: the Apple Music layout for the landscape player, after michaelmelita1's
// native-only landscape (SystemLandscape.m, itself measured on iOS 27.3's Music app). A category
// on the landscape controller; PlayerLandscape.x only calls in where the switch is read, the
// screen is laid out, and state changes. The switch is "Apple Music layout" in the player
// settings (spotifyglass.redesign.player.landscape.fullCover, on until switched off); Cinema
// still wins over it, and off is upstream's landscape untouched.
//
// The clip full height on the left, mirrored, stretched and blurred past its edge (one player
// layer drawn twice, so the mirror is live), or without one the square cover inset on a fluid
// field; on the right a column headed by the title, the artist, the star and the more button,
// then either the player (the progress bar and its times, shuffle, previous, play, next, repeat,
// the volume) or the lines or the queue, and at its foot lyrics, AirPlay with the output's name
// under it, and the queue. The pieces are the portrait player's own: the Kit's glyph buttons,
// the save control behind the star, the volume row, the queue list, the shuffle and repeat
// actions, and the Animated clip file the player already found.
//
// Threading: main thread only.
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import "PlayerQueue.h"
#import "PlayerLandscapeInternal.h"
#import "Redesigned/ContextMenu/ContextMenu.h"

// Private, as declared in ArtistHeader.x and PlayerMotion.x: the variable blur past the
// clip's edge and the saturation wash under the column.
@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

// The Apple Music layout (the switch in PlayerSettings.m), after michaelmelita1's native-only
// landscape (SystemLandscape.m, itself measured on iOS 27.3's Music app): the clip full height on
// the left, mirrored, stretched and blurred past its edge, the cover inset on a fluid field
// without one, and a column on the right headed by the title, the artist, the star and the more
// button, then the player or the lines, and the foot. Shares of the screen, as there.
static const CGFloat kClipStretch = 4.5, kBlurFrom = 0.86, kBlurRadius = 72;
static const CGFloat kSideBlur[][2] = {{0, 0}, {0.05, 0.06}, {0.12, 0.2}, {0.22, 0.45}, {0.36, 0.75}, {0.55, 1}};
static const CGFloat kLeadBlurEdge = 0.6;
static const CGFloat kWashSaturation = 1.5, kWashDim = 0.55, kWashDimRamp = 120, kFieldDim = 0.35;
static const CGFloat kClipZoom = 1.08, kTallHeight = 1.16, kTallTop = -0.015, kTallCentre = 0.255, kTallFrom = 1.1;
static const CGFloat kColumnLeft = 0.495, kColumnRight = 0.944;
static const CGFloat kCoverLeft = 0.076, kCoverTop = 0.084, kCoverHeight = 0.82;
static const CGFloat kHeadMid = 0.222, kHeadMidLines = 0.135, kBarMid = 0.372, kTimesTop = 0.405, kTransportMid = 0.524;
static const CGFloat kVolumeMid = 0.675, kFootMid = 0.862, kRouteNameMid = 0.934, kLinesTop = 0.235, kLinesBottom = 0.815;
static const CGFloat kLinesTopResting = 0.06, kLinesBottomResting = 0.95;
static const CGFloat kStarCentre = 0.876, kMoreCentre = 0.927, kPreviousCentre = 0.607, kNextCentre = 0.831;
static const CGFloat kLyricsCentre = 0.514, kRouteCentre = 0.719, kQueueCentre = 0.924;
static const CGFloat kPausedScale = 0.84;
static const CGFloat kControlSide = 44;   // the star and more buttons' frame, as upstream's landscape
static const CGFloat kTitleSwipeDistance = 0.28, kTitleSwipeSpeed = 600, kTitlePageGap = 24, kTitleFade = 14;


@implementation SGRAppleShieldView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *passing = self.passing;
    if (passing.window && passing.alpha > 0.01 && !passing.hidden
        && CGRectContainsPoint([passing convertRect:passing.bounds toView:self], point)) return nil;
    return [super hitTest:point withEvent:event];
}
@end



@implementation SGRLandscapeLyricsController (AppleMusicLayout)

- (void)setupAppleViews {
    // The Apple Music layout's ground: a dim over the fluid field for the inset cover, and the
    // clip with its mirrored, stretched copy under a progressive blur, dimmed and saturated
    // behind the column. One player layer drawn twice, so the copy shows the very frame the
    // clip does.
    _fieldDim = [UIView new];
    _fieldDim.backgroundColor = [UIColor colorWithWhite:0 alpha:kFieldDim];
    _fieldDim.userInteractionEnabled = NO;
    _fieldDim.hidden = YES;
    // Under the cover: the dim is the field's, the inset cover itself stays as bright as in portrait.
    [self.view insertSubview:_fieldDim belowSubview:_cover];
    _clipView = [UIView new];
    _clipView.clipsToBounds = YES;
    _clipView.alpha = 0;
    _clipView.userInteractionEnabled = NO;
    _clipLayer = [AVPlayerLayer layer];
    _clipLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _clipCopy = [CAReplicatorLayer layer];
    _clipCopy.anchorPoint = CGPointZero;
    _clipCopy.instanceCount = 2;
    _clipLead = [CAReplicatorLayer layer];
    _clipLead.anchorPoint = CGPointZero;
    [_clipLead addSublayer:_clipLayer];
    [_clipCopy addSublayer:_clipLead];
    [_clipView.layer addSublayer:_clipCopy];
    _clipDim = [CAGradientLayer layer];
    _clipDim.startPoint = CGPointMake(0, 0.5);
    _clipDim.endPoint = CGPointMake(1, 0.5);
    _clipDim.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:kWashDim].CGColor];
    [_clipView.layer addSublayer:_clipDim];
    if (![NSClassFromString(@"CAFilter") filterWithType:@"variableBlur"]) {
        _clipBlur = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        UIView *mask = [UIView new];
        _clipBlurMask = [CAGradientLayer layer];
        _clipBlurMask.startPoint = CGPointMake(0, 0.5);
        _clipBlurMask.endPoint = CGPointMake(1, 0.5);
        _clipBlurMask.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
        [mask.layer addSublayer:_clipBlurMask];
        _clipBlur.maskView = mask;
        [_clipView addSubview:_clipBlur];
    }
    [self.view insertSubview:_clipView aboveSubview:_fieldDim];
    _clipTint = [UIView new];
    _clipTint.alpha = 0;
    _clipTint.userInteractionEnabled = NO;
    Class backdrop = NSClassFromString(@"CABackdropLayer");
    id saturate = [NSClassFromString(@"CAFilter") filterWithType:@"colorSaturate"];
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
    [self.view insertSubview:_clipTint aboveSubview:_clipView];
    // The Apple Music layout's column, reusing the portrait player's own pieces: the Kit's glyph
    // buttons, the save control behind the star, the volume row, the queue list, and the
    // shuffle and repeat actions. Hidden while the switch is off.
    __weak SGRLandscapeLyricsController *weakButtons = self;
    // The portrait player's own ⋯ menu (PlayerMenu.m): Spotify's rows and the player's items,
    // with Exit Full Screen after them, as native-only's menu holds it.
    _more = SGRPlayerMoreButtonIn(self.view, ^NSArray<UIMenuElement *> *(UIButton *button) {
        UIAction *back = [UIAction actionWithTitle:SGL(@"settings.player.landscape.exit", @"Exit Full Screen")
                                             image:[UIImage systemImageNamed:@"arrow.down.right.and.arrow.up.left"]
                                        identifier:nil handler:^(UIAction *action) { [weakButtons turnBack]; }];
        return @[back];
    });
    UIImageSymbolConfiguration *moreSize = [UIImageSymbolConfiguration configurationWithPointSize:20
                                                                                           weight:UIImageSymbolWeightSemibold];
    [_more setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:moreSize] forState:UIControlStateNormal];
    _more.tintColor = [UIColor colorWithWhite:1 alpha:0.46];
    _more.accessibilityLabel = SGL(@"settings.player.landscape.more", @"More");
    _star = [SGRGlyphButton buttonWithSymbol:@"star" pointSize:22
                                       title:SGL(@"settings.player.landscape.star", @"Add to Liked Songs")];
    _star.glyph.tintColor = [UIColor colorWithWhite:1 alpha:0.46];
    _star.onTap = ^{ [weakButtons toggleStar]; };
    [self.view addSubview:_star];
    _prevBtn = [SGRGlyphButton buttonWithSymbol:@"backward.fill" pointSize:28
                                          title:SGL(@"settings.player.landscape.previous", @"Previous track")];
    _prevBtn.onTap = ^{ [weakButtons previous]; };
    _playBtn = [SGRGlyphButton buttonWithSymbol:@"pause.fill" pointSize:36
                                          title:SGL(@"settings.player.landscape.pause", @"Pause")];
    _playBtn.onTap = ^{ [weakButtons togglePlay]; };
    _nextBtn = [SGRGlyphButton buttonWithSymbol:@"forward.fill" pointSize:28
                                          title:SGL(@"settings.player.landscape.next", @"Next track")];
    _nextBtn.onTap = ^{ [weakButtons next]; };
    for (SGRGlyphButton *button in @[_prevBtn, _playBtn, _nextBtn]) {
        button.glyph.tintColor = UIColor.whiteColor;
        [self.view addSubview:button];
    }
    _shuffleBtn = [SGRGlyphButton buttonWithSymbol:@"shuffle" pointSize:19
                                             title:SGL(@"settings.player.landscape.shuffle", @"Shuffle")];
    _shuffleBtn.onTap = ^{ [weakButtons toggleShuffle]; };
    _repeatBtn = [SGRGlyphButton buttonWithSymbol:@"repeat" pointSize:19
                                            title:SGL(@"settings.player.landscape.repeat", @"Repeat")];
    _repeatBtn.onTap = ^{ [weakButtons advanceRepeat]; };
    for (SGRGlyphButton *button in @[_shuffleBtn, _repeatBtn]) {
        button.glyph.tintColor = UIColor.whiteColor;
        button.layer.compositingFilter = @"plusL";
        [self.view addSubview:button];
    }
    _volume = SGRPlayerMakeVolumeRow();
    [self.view addSubview:_volume];
    _lyricsBtn = [SGRGlyphButton buttonWithSymbol:@"quote.bubble" pointSize:20
                                            title:SGL(@"settings.player.landscape.lyrics", @"Lyrics")];
    _lyricsBtn.glyph.tintColor = UIColor.whiteColor;
    _lyricsBtn.onTap = ^{ [weakButtons toggleLyricsMode]; };
    _queueBtn = [SGRGlyphButton buttonWithSymbol:@"list.bullet" pointSize:20
                                           title:SGL(@"settings.player.landscape.queue", @"Queue")];
    _queueBtn.glyph.tintColor = UIColor.whiteColor;
    _queueBtn.onTap = ^{ [weakButtons toggleQueueMode]; };
    // The footer's own mark and press (PlayerFooter.x): the disc with the glyph cut out of it
    // while the control is on, the glyph dimmed under a finger, as in the portrait player.
    for (SGRGlyphButton *button in @[_lyricsBtn, _queueBtn]) {
        SGRPlayerFooterPress(button);
        [self.view addSubview:button];
    }
    // The portrait footer's Connect, drawn its way (the device's own glyph, lit): Spotify's
    // control itself stays in the portrait window, so a tap turns back and fires it there,
    // and its sheet is Spotify's own.
    _route = SGRPlayerMakeConnectButton();
    _route.onTap = ^{
        [weakButtons turnBack];
        SGRPlayerFireConnect();
    };
    [self.view addSubview:_route];
    _routeName = [UILabel new];
    _routeName.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _routeName.textColor = [UIColor colorWithWhite:1 alpha:0.46];
    _routeName.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_routeName];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(syncRouteName)
                                               name:AVAudioSessionRouteChangeNotification object:nil];
    [self syncRouteName];

}

- (void)layoutApple {
    // The Apple Music layout across the whole screen, the camera's side included, at
    // native-only's shares. The cover-side setting does not apply: the clip is on the left.
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    _fieldDim.frame = self.view.bounds;
    BOOL tall = _clipAspect > kTallFrom;
    CGRect clipRect;
    if (tall) {
        CGFloat height = round(H * kTallHeight), width = round(height / _clipAspect);
        clipRect = CGRectMake(round(W * kTallCentre - width / 2), round(H * kTallTop), width, height);
    } else {
        CGFloat side = MIN(H, round(W * kColumnLeft)), bleed = side * (kClipZoom - 1) / 2;
        clipRect = CGRectMake(-bleed, -bleed, side + 2 * bleed, H + 2 * bleed);
    }
    CGFloat clipLeft = MAX(0, CGRectGetMinX(clipRect));
    CGFloat clipRight = tall ? CGRectGetMaxX(clipRect) : MIN(H, round(W * kColumnLeft));
    CGFloat clipWidth = MAX(1, clipRight - clipLeft);
    _clipView.frame = self.view.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clipCopy.frame = self.view.bounds;
    _clipLead.frame = self.view.bounds;
    _clipLayer.frame = clipRect;
    CATransform3D flip = CATransform3DMakeTranslation(-clipRight, 0, 0);
    flip = CATransform3DConcat(flip, CATransform3DMakeScale(-kClipStretch, 1, 1));
    _clipCopy.instanceTransform = CATransform3DConcat(flip, CATransform3DMakeTranslation(clipRight, 0, 0));
    _clipLead.instanceCount = clipLeft > 0 ? 2 : 1;
    CATransform3D lead = CATransform3DMakeTranslation(-clipLeft, 0, 0);
    lead = CATransform3DConcat(lead, CATransform3DMakeScale(-1, 1, 1));
    _clipLead.instanceTransform = CATransform3DConcat(lead, CATransform3DMakeTranslation(clipLeft, 0, 0));
    _clipDim.frame = self.view.bounds;
    _clipTint.frame = self.view.bounds;
    _clipTint.layer.sublayers.firstObject.frame = self.view.bounds;
    _clipTintMask.frame = self.view.bounds;
    CGFloat dimFrom = clipLeft + clipWidth * kBlurFrom;
    _clipTintMask.locations = @[@(dimFrom / W), @(MIN(1, (dimFrom + kWashDimRamp) / W))];
    _clipDim.locations = @[@(dimFrom / W), @(MIN(1, (dimFrom + kWashDimRamp) / W))];
    if (_clipBlur) {
        _clipBlur.frame = self.view.bounds;
        _clipBlur.maskView.frame = self.view.bounds;
        _clipBlurMask.frame = self.view.bounds;
        NSUInteger blurCount = sizeof(kSideBlur) / sizeof(kSideBlur[0]);
        _clipBlurMask.locations = @[@(MIN(1, (clipRight + clipWidth * kSideBlur[4][0]) / W)),
                                    @(MIN(1, (clipRight + clipWidth * kSideBlur[blurCount - 1][0]) / W))];
    } else {
        [self sideBlurFrom:clipRight lead:clipLeft width:clipWidth size:self.view.bounds.size];
    }
    [CATransaction commit];
    // Without a clip the square cover inset on the fluid field, its corners back.
    CGFloat coverSide = round(H * kCoverHeight);
    _cover.bounds = CGRectMake(0, 0, coverSide, coverSide);
    _cover.center = CGPointMake(round(W * kCoverLeft) + coverSide / 2, round(H * kCoverTop) + coverSide / 2);
    _cover.layer.cornerRadius = SGRRadiusArtwork;
    _cover.alpha = _clipped ? 0 : 1;
    _fieldDim.alpha = _clipped ? 0 : 1;

    CGFloat left = round(W * kColumnLeft), right = round(W * kColumnRight), width = right - left;
    CGFloat headMid = round(H * ((_lyricsMode || _queueMode) && !_bare ? kHeadMidLines : kHeadMid));
    CGFloat titleHeight = ceil(_title.font.lineHeight), artistHeight = ceil(_artist.font.lineHeight);
    CGFloat textWidth = MAX(0, W * kStarCentre - kControlSide / 2 - 4 - left);
    CGFloat textTop = round(headMid - (titleHeight + artistHeight) / 2);
    _titleBlock.frame = CGRectMake(left - kTitleFade, textTop, textWidth + 2 * kTitleFade,
                                   titleHeight + artistHeight);
    _title.frame = _besideTitle.frame = CGRectMake(kTitleFade, 0, textWidth, titleHeight);
    _artist.frame = _besideArtist.frame = CGRectMake(kTitleFade, titleHeight, textWidth, artistHeight);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _titleFade.frame = _titleBlock.bounds;
    CGFloat titleEdge = _titleBlock.bounds.size.width > 0
        ? MIN(0.25, kTitleFade / _titleBlock.bounds.size.width) : 0;
    _titleFade.locations = @[@0, @(titleEdge), @(1 - titleEdge), @1];
    [CATransaction commit];
    _star.frame = CGRectMake(round(W * kStarCentre - kControlSide / 2), headMid - kControlSide / 2,
                             kControlSide, kControlSide);
    _more.frame = CGRectMake(round(W * kMoreCentre - kControlSide / 2), headMid - kControlSide / 2,
                             kControlSide, kControlSide);
    // The player's view: the bar and its times in the column, the transport, the volume.
    _progress.frame = CGRectMake(left, round(H * kBarMid) - 14, width, 28);
    CGFloat timesHeight = ceil(_elapsed.font.lineHeight);
    _elapsed.font = _remaining.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    _elapsed.textColor = _remaining.textColor = [UIColor colorWithWhite:1 alpha:0.46];
    _elapsed.frame = CGRectMake(left, round(H * kTimesTop), width / 2, timesHeight);
    _remaining.frame = CGRectMake(left + width / 2, round(H * kTimesTop), width / 2, timesHeight);
    CGFloat transportMid = H * kTransportMid;
    _prevBtn.frame = CGRectMake(round(W * kPreviousCentre) - 28, transportMid - 28, 56, 56);
    _playBtn.frame = CGRectMake(round(W * (kPreviousCentre + kNextCentre) / 2) - 32, transportMid - 32, 64, 64);
    _nextBtn.frame = CGRectMake(round(W * kNextCentre) - 28, transportMid - 28, 56, 56);
    _shuffleBtn.frame = CGRectMake(left + 12 - 22, transportMid - 22, 44, 44);
    _repeatBtn.frame = CGRectMake(right - 12 - 22, transportMid - 22, 44, 44);
    _volume.frame = CGRectMake(left, round(H * kVolumeMid) - 16, width, 32);
    // The lines between the head and the foot, growing at rest.
    CGFloat linesTop = round(H * kLinesTop), linesBottom = round(H * kLinesBottom);
    if (_resting && _lyricsMode && !_queueMode && !_bare) {
        linesBottom = round(H * kLinesBottomResting);
        if (SGRLyricsHideMode() != SGRLyricsHideControls) linesTop = round(H * kLinesTopResting);
    }
    _stage.frame = CGRectMake(left - 24, linesTop, width + 48, linesBottom - linesTop);
    _lyrics.frame = _stage.bounds;
    [_lyrics setNeedsLayout];
    CGFloat footMid = H * kFootMid;
    if (_queueVC) _queueVC.view.frame = CGRectMake(left - 16, linesTop, width + 32, footMid - 22 - linesTop);
    _lyricsBtn.frame = CGRectMake(round(W * kLyricsCentre) - 22, footMid - 22, 44, 44);
    _route.frame = CGRectMake(round(W * kRouteCentre) - 22, footMid - 22, 44, 44);
    _routeName.frame = CGRectMake(round(W * kRouteCentre) - width / 4, round(H * kRouteNameMid) - 10,
                                  width / 2, 20);
    _queueBtn.frame = CGRectMake(round(W * kQueueCentre) - 22, footMid - 22, 44, 44);
    [self applyAppleMode];
    _laidOutSize = self.view.bounds.size;
    }

#pragma mark - the Apple Music layout

- (BOOL)appleOn { return _fullCover && !_cinema; }

// The star is the portrait player's own save control, drawn as a star: its state says saved or
// not, and firing it saves or opens the playlist picker as there.
- (void)syncStar {
    UIControl *save = SGRPlayerSaveControl();
    BOOL on = save.selected;
    _star.enabled = SGPlayerState().track && save.enabled;
    [_star.glyph setSymbol:on ? @"star.fill" : @"star" animated:self.view.window != nil];
    _star.glyph.tintColor = on ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.46];
    _star.accessibilityLabel = on ? SGL(@"settings.player.landscape.unstar", @"Remove from Liked Songs")
                                  : SGL(@"settings.player.landscape.star", @"Add to Liked Songs");
}

- (void)toggleStar {
    UIControl *save = SGRPlayerSaveControl();
    if (!save.enabled) return;
    if (save.selected) {
        [self turnBack];
        [save.window makeKeyWindow];
    }
    SGRFireControl(save);
    if (!_closing) [self syncStar];
    [self restartRest];
}

- (void)toggleShuffle {
    SGRPlayerToggleShuffle();
    [self restartRest];
}

- (void)advanceRepeat {
    SGPlayerAdvanceRepeat(SGPlayer(), SGPlayerState().options);
    [self restartRest];
}

- (void)syncRouteName {
    // Only a device the sound goes to is named, as the Music app does: the phone's own speaker is not.
    NSString *name = nil;
    for (AVAudioSessionPortDescription *port in AVAudioSession.sharedInstance.currentRoute.outputs) {
        if (![port.portType isEqualToString:AVAudioSessionPortBuiltInSpeaker]
            && ![port.portType isEqualToString:AVAudioSessionPortBuiltInReceiver]) { name = port.portName; break; }
    }
    _routeName.text = name;
    _routeName.hidden = ![self appleOn] || name.length == 0;
    SGRPlayerPaintConnectButton(_route);
}

// The track's clip in, a new one, or none: the layout follows, crossing over on the field's clock.
// The file is the portrait player's own Animated clip (SGRPlayerMotionClip), played again here
// so its mirror is live; the cover's hosted clip is left where it is.
- (void)updateClip {
    if (![self appleOn]) {
        [_clipPlayer pause];
        return;
    }
    NSURL *file = nil;
    UIImage *poster = nil;
    BOOL has = SGRPlayerMotionClip(&file, &poster) && !SGRReduceMotion()
        && !NSProcessInfo.processInfo.lowPowerModeEnabled;
    if (has && ![file isEqual:_clipFile]) {
        _clipFile = file;
        _clipAspect = poster.size.width > 0 ? poster.size.height / poster.size.width : 0;
        if (_clipAspect <= 0) {
            _clipAspect = 1;
            __weak SGRLandscapeLyricsController *weakSelf = self;
            [[AVURLAsset assetWithURL:file] loadTracksWithMediaType:AVMediaTypeVideo
                                                  completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
                AVAssetTrack *track = tracks.firstObject;
                if (!track) return;
                CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
                if (fabs(size.width) <= 0) return;
                CGFloat aspect = fabs(size.height / size.width);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRLandscapeLyricsController *screen = weakSelf;
                    if (!screen || ![screen->_clipFile isEqual:file]) return;
                    screen->_clipAspect = aspect;
                    [screen.view setNeedsLayout];
                });
            }];
        }
        _clipPlayer = [AVQueuePlayer new];
        _clipPlayer.muted = YES;
        _clipPlayer.preventsDisplaySleepDuringVideoPlayback = NO;
        _clipLooper = [AVPlayerLooper playerLooperWithPlayer:_clipPlayer
                                                templateItem:[AVPlayerItem playerItemWithURL:file]];
        _clipLayer.player = _clipPlayer;
        [self.view setNeedsLayout];
    } else if (!has && _clipFile) {
        _clipFile = nil;
        [_clipPlayer pause];
        _clipPlayer = nil;
        _clipLooper = nil;
        _clipLayer.player = nil;
    }
    if (has == _clipped) { [self syncClipPlaying]; return; }
    _clipped = has;
    [self.view setNeedsLayout];
    void (^swap)(void) = ^{
        self->_clipView.alpha = has ? 1 : 0;
        self->_clipTint.alpha = has ? 1 : 0;
        self->_field.alpha = has ? 0 : 1;
        self->_fieldDim.alpha = has ? 0 : 1;
        [self.view layoutIfNeeded];
    };
    if (self.view.window) [UIView animateWithDuration:SGRCrossfade animations:swap];
    else swap();
    [self syncClipPlaying];
}

- (void)syncClipPlaying {
    BOOL front = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (_clipPlayer && self.view.window && front && !_closing
        && !NSProcessInfo.processInfo.lowPowerModeEnabled && !SGPlayerState().isPaused) [_clipPlayer play];
    else [_clipPlayer pause];
}

// The variable blur on the clip and its copies, by kSideBlur from the mirror line at `edge`,
// none before it; a tall clip's leading mirror lightly blurred at the screen's edge.
- (void)sideBlurFrom:(CGFloat)edge lead:(CGFloat)lead width:(CGFloat)width size:(CGSize)size {
    if (size.width < 1 || size.height < 1) return;
    NSString *key = [NSString stringWithFormat:@"%.0fx%.0f %.0f %.0f %.0f", size.width, size.height, edge, lead, width];
    if ([key isEqualToString:_blurKey]) return;
    _blurKey = key;
    NSMutableArray *colors = [NSMutableArray array];
    CGFloat locations[16];
    NSUInteger n = 0;
    if (lead > 0) {
        CGFloat leadStops[2][2] = {{0, kLeadBlurEdge}, {lead, 0}};
        for (int i = 0; i < 2; i++, n++) {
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
    UIImage *mask = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
            CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, at);
            CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero,
                                        CGPointMake(size.width, 0),
                                        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
        }];
    id blur = [NSClassFromString(@"CAFilter") filterWithType:@"variableBlur"];
    [blur setValue:@(kBlurRadius) forKey:@"inputRadius"];
    [blur setValue:(__bridge id)mask.CGImage forKey:@"inputMaskImage"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
    _clipView.layer.filters = blur ? @[blur] : nil;
}

// The player's view or the lines' or the queue's, as the foot's buttons say.
- (void)applyAppleMode {
    BOOL apple = [self appleOn];
    BOOL lines = apple && _lyricsMode && !_bare && !_queueMode;
    BOOL queue = apple && _queueMode;
    for (UIView *view in @[_progress, _elapsed, _remaining, _volume, _prevBtn, _playBtn, _nextBtn]) {
        view.hidden = !apple || lines || queue;
        view.userInteractionEnabled = apple && !lines && !queue;
    }
    BOOL shuffleOff = SGHidden(SGRKeyPlayerHideShuffle), repeatOff = SGHidden(SGRKeyPlayerHideRepeat);
    _shuffleBtn.hidden = !apple || lines || queue || shuffleOff;
    _repeatBtn.hidden = !apple || lines || queue || repeatOff;
    _stage.alpha = !apple || lines ? 1 : 0;
    _stage.userInteractionEnabled = !apple || lines;
    if (_queueVC) {
        _queueVC.view.alpha = queue ? 1 : 0;
        _queueVC.view.userInteractionEnabled = queue;
    }
    for (UIView *view in @[_star, _more, _lyricsBtn, _queueBtn, _route]) view.hidden = !apple;
    _routeName.hidden = !apple || _routeName.text.length == 0;
    _lyricsBtn.enabled = !_bare;
    [_lyricsBtn.glyph setSymbol:lines ? @"quote.bubble.fill" : @"quote.bubble" animated:self.view.window != nil];
    if (apple) {
        SGRPlayerMarkFooterActive(_lyricsBtn, lines ? @"quoteActive" : @"quote", lines, self.view.window != nil);
        SGRPlayerMarkFooterActive(_queueBtn, @"queue", queue, self.view.window != nil);
    }
    [self paintAppleProgress];
    _lyricsBtn.accessibilityValue = lines ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    _queueBtn.accessibilityValue = queue ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    _fieldDim.hidden = !apple;
    _clipView.hidden = _clipTint.hidden = !apple;
    _mirror.hidden = _mirrorBlur.hidden = YES;
    _controls.hidden = _close.hidden = apple;
    _clock.hidden = apple || !SGFlag(SGRKeyLandscapeClock, NO);
    if (!apple) {
        _progress.hidden = _elapsed.hidden = _remaining.hidden = !SGFlag(SGRKeyLandscapeProgress, NO);
        _stage.alpha = 1;
        _stage.userInteractionEnabled = YES;
    }
}

- (void)switchColumnAnimated {
    [self setControlsShown:YES];
    void (^change)(void) = ^{
        [self applyAppleMode];
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    };
    if (self.view.window) SGRAnimateLayout(self.view, change, nil);
    else change();
}

- (void)toggleLyricsMode {
    _lyricsMode = !(_lyricsMode && !_queueMode);
    _queueMode = NO;
    [self switchColumnAnimated];
    [self restartRest];
}

- (void)toggleQueueMode {
    _queueMode = !_queueMode;
    if (_queueMode) {
        _lyricsMode = NO;
        if (!_queueVC) {
            // The portrait player's own Music-style queue page, in the column in the lines'
            // place: its history, the toggles row and Playing Next, as there. No head room:
            // the column's head already stands over it.
            _queueVC = SGRPlayerQueuePage();
            SGRPlayerQueuePageConfigure(_queueVC, 0, nil);
            [self addChildViewController:_queueVC];
            [self.view insertSubview:_queueVC.view belowSubview:_lyricsBtn];
            [_queueVC didMoveToParentViewController:self];
        }
        SGRPlayerQueueVisibilityChanged(_queueVC);
    }
    [self switchColumnAnimated];
    [self restartRest];
}

// The cover smaller while paused, with a spring; at full size under Reduce Motion. Only the
// inset cover: a clip keeps its place.
- (void)showPaused:(BOOL)paused {
    if (paused == _pausedShown && self.isViewLoaded) return;
    _pausedShown = paused;
    BOOL shrink = paused && [self appleOn] && !_clipped && !SGRReduceMotion();
    CGAffineTransform transform = shrink ? CGAffineTransformMakeScale(kPausedScale, kPausedScale)
                                         : CGAffineTransformIdentity;
    if (!self.view.window || SGRReduceMotion()) { _cover.transform = transform; return; }
    [UIView animateWithDuration:0.6 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self->_cover.transform = transform; } completion:nil];
}

#pragma mark - the title's swipe

- (SPTPlayerTrack *)trackFrom:(NSInteger)way {
    // No previous track is handed out; the swipe back still skips, without a page beside.
    if (way > 0) return nil;
    id track = SGPlayerUpNextIn(SGPlayerState());
    return [track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? track : nil;
}

- (void)placeTitlePagesAt:(CGFloat)offset way:(NSInteger)way step:(CGFloat)step {
    _title.transform = _artist.transform = CGAffineTransformMakeTranslation(offset, 0);
    _besideTitle.transform = _besideArtist.transform = CGAffineTransformMakeTranslation(offset - way * step, 0);
}

- (void)titleSwiped:(UIPanGestureRecognizer *)swipe {
    if (![self appleOn]) return;
    CGFloat step = _titleBlock.bounds.size.width - 2 * kTitleFade + kTitlePageGap;
    CGFloat x = [swipe translationInView:_titleBlock].x;
    NSInteger way = x < 0 ? -1 : 1;
    SPTPlayerTrack *beside = [self trackFrom:way];
    switch (swipe.state) {
        case UIGestureRecognizerStateBegan:
            [self restartRest];
            _titlePast = NO;
            // fall through
        case UIGestureRecognizerStateChanged: {
            _besideTitle.text = beside.trackTitle ?: @"";
            _besideArtist.text = beside.artistName ?: @"";
            _besideTitle.hidden = _besideArtist.hidden = !beside;
            [self placeTitlePagesAt:beside ? x : x / 4 way:way step:step];
            BOOL past = beside && fabs(x) > step * kTitleSwipeDistance;
            if (past != _titlePast) _titlePast = past;
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            CGFloat speed = [swipe velocityInView:_titleBlock].x;
            way = fabs(x) > 12 ? way : (speed < 0 ? -1 : 1);
            beside = [self trackFrom:way];
            BOOL against = (way < 0 && speed > kTitleSwipeSpeed / 2) || (way > 0 && speed < -kTitleSwipeSpeed / 2);
            BOOL skip = swipe.state == UIGestureRecognizerStateEnded && step > kTitlePageGap && !against
                && (way > 0 || beside)
                && (fabs(x) > step * kTitleSwipeDistance || fabs(speed) > kTitleSwipeSpeed);
            if (!skip) {
                [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                                    options:UIViewAnimationOptionAllowUserInteraction
                                 animations:^{ [self placeTitlePagesAt:0 way:way step:step]; } completion:nil];
                break;
            }
            _titleSkipping = YES;
            _titleSkipFrom = SGURIString(SGPlayerState().track.URI);
            [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.95 initialSpringVelocity:0
                                options:UIViewAnimationOptionAllowUserInteraction
                             animations:^{ [self placeTitlePagesAt:way * step way:way step:step]; } completion:nil];
            if (way < 0) [self next]; else [self previous];
            __weak SGRLandscapeLyricsController *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                SGRLandscapeLyricsController *me = weakSelf;
                if (!me || !me->_titleSkipping) return;
                me->_titleSkipping = NO;
                [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:0
                                 animations:^{ [me placeTitlePagesAt:0 way:way step:step]; }
                                 completion:^(BOOL finished) {
                                     me->_besideTitle.hidden = me->_besideArtist.hidden = YES;
                                 }];
            });
            break;
        }
        default:
            break;
    }
}

- (void)endTitleSkip {
    _titleSkipping = NO;
    [UIView performWithoutAnimation:^{
        self->_title.transform = self->_artist.transform = CGAffineTransformIdentity;
        self->_besideTitle.hidden = self->_besideArtist.hidden = YES;
    }];
}

// The progress bar as the portrait player draws it (PlayerControls.x): a thin capsule track in
// the bar's own fill and track colors over the backdrop, no thumb. The other layouts keep
// upstream's slider, thumb and all, given back when the switch goes off.
- (void)paintAppleProgress {
    if (!_progress) return;
    if (![self appleOn]) {
        if (_barFill || _barTrack) {
            _barFill = _barTrack = nil;
            [_progress setThumbImage:nil forState:UIControlStateNormal];
            [_progress setMinimumTrackImage:nil forState:UIControlStateNormal];
            [_progress setMaximumTrackImage:nil forState:UIControlStateNormal];
            _progress.minimumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.9];
            _progress.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.3];
        }
        return;
    }
    UIColor *fill = SGRPlayerBarFillOver(_progress, NO, NO);
    UIColor *track = SGRPlayerBarTrackOver(_progress);
    if ([fill isEqual:_barFill] && [track isEqual:_barTrack]) return;
    _barFill = fill;
    _barTrack = track;
    [_progress setThumbImage:[UIImage new] forState:UIControlStateNormal];
    [_progress setMinimumTrackImage:SGRPlayerBarImage(fill, SGRPlayerBarHeight) forState:UIControlStateNormal];
    [_progress setMaximumTrackImage:SGRPlayerBarImage(track, SGRPlayerBarHeight) forState:UIControlStateNormal];
    SGRPlayerRepaintHeldVolumeBar(_progress);
}

// A drag thickens and lights the bar, as a scrub does in the portrait player: the same held
// rail the volume row borrows (PlayerControls.x).
- (void)appleProgressDrag:(BOOL)held {
    if (![self appleOn] || !_progress) return;
    if (held) SGRPlayerHoldVolumeBar(_progress, YES);
    else SGRPlayerHoldVolumeBar(_progress, NO);
}

// A quarter-second tick in the Apple Music layout: the bar, the star, the route name, the clip.
- (void)appleTick {
    if (![self appleOn] || _closing) return;
    [self updateClip];
    [self syncStar];
    [self syncRouteName];
    if (_scrub == LandscapeScrubIdle && _visible) [self playerStateDidReport:SGPlayerState()];
}


@end
