// Player redesign: the player turns sideways with the phone onto a landscape screen of its own, laid out as the Music
// app's is and in the shares of michaelmelita1's design (PR 199). By default the cover or clip fills the leading
// side from edge to edge and fades into the field (PlayerLandscapeCover.m). The trailing side has the title and the
// artist with the add button and the ⋯, then the progress bar, the controls and the volume, or the lyrics in their
// place, and the lyrics, Connect and queue buttons along the bottom. Open lyrics have that side to themselves: the
// buttons go to the picture's, and in Cinema, where no cover stands there, the title too.
//
// It is a second face of the portrait player, which goes on under it: whether the lyrics are open is the portrait
// player's to say (SGRPlayerLyricsOpen), and what only Spotify's buttons do, this screen's fire there. Once it is
// opaque the portrait player's field, clip, visualizer and lines hold still (SGRPlayerLandscapeCovers).
//
// Over the lyrics the buttons fade after a few seconds without a touch, by the portrait player's rules: a tap or a
// scroll back brings them, a tap on a timed line seeks. "Exit Full Screen" at the top of the ⋯ menu turns the screen
// back to portrait, as VoiceOver's escape does, for a phone held flat or on its side; the screen stays shut then until
// the phone has stood upright again. Queue and Add to playlist can appear over this screen; other presentations
// in Spotify's upright window turn it back.
//
// Spotify's iPhone Info.plist allows portrait only, and UIKit asks the app delegate's
// -application:supportedInterfaceOrientationsForWindow: in its place where there is one. So the delegate
// answers landscape for this screen's own window and portrait for every other, and the scene is asked to
// turn while the window is up. With Landscape app on the answers are those of Pages/AppLandscape.x.
#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#if SG_CLOVER
#import "Redesigned/ShaderPort/SGRShaderPlayer.h"
#endif
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/LyricsPiP/LyricsPiPOverlay.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/AudioQuality.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerVoice.h"
#import "Shared/VitrineDJ/VitrineDJ.h"
#import "Shared/Player/TrackArtists.h"
#import "Player.h"
#import "PlayerCoverCD.h"
#import "PlayerQueue.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "Redesigned/Kit/SGROrientation.h"
#import "Redesigned/Kit/SGRSideways.h"
#import "Redesigned/Kit/SGRAddSymbol.h"
#import "Shared/SpotifyControls/SGControlActivation.h"
#import "Shared/ContextMenu/SGMenuPageURI.h"
#import "Shared/Navigation/Links.h"
#import "PlayerTap.h"
#import "Shared/TrackColors/TrackColors.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Lyrics/SGRSingButton.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Sing/Sing.h"
#import "PlayerSingStagePanel.h"
#import "PlayerLandscape.h"
#import "PlayerSides.h"
#import "PlayerLyricLine.h"
#import "SGRLyricLine.h"
#import "PlayerChorus.h"

// The trailing column, as shares of the screen's width, and the rows on it, as shares of its height. A screen taller
// than an iPhone's keeps the rows this close together in its middle, the last one at its bottom.
static const CGFloat kColumnLeft = 0.495, kColumnRight = 0.944, kTallest = 480;
static const CGFloat kHeadRow = 0.222, kBarRow = 0.372, kPlayRow = 0.524, kPlayRowAlone = 0.6, kVolumeRow = 0.675, kFootRow = 0.862;
static const CGFloat kLinesHeadRow = 0.135, kLinesTop = 0.235, kLinesBottom = 0.815, kAloneTop = 0.06, kAloneBottom = 0.95;
static const CGFloat kSidesAnchor = 0.36, kLyricsButtons = 34, kVolumeInset = 7, kLineGap = 4;
static const CGFloat kCoverShare = 0.93;   // of the column's left: the picture is no wider than this
static const CGFloat kCardGap = 8;
static const CGFloat kArtworkShadePadding = 12;
static const CGFloat kArtworkShadeOpacity = 0.62;
static const CGFloat kButton = 44, kBarTouch = 52, kVolumeHeight = 32, kHeadGap = 46, kCloseDrag = 60;
static const CGFloat kFooterGap = 4;
static const CGFloat kTransportBarGap = 12;   // own layer: between the transport row and the card scrubber's touch area
static const CGFloat kMixerMinimumHeight = 120;
static const CGFloat kPlaySize = 38, kSkipSize = 28, kJumpSize = 26, kModeSize = 18, kFootSize = 20, kMoreSize = 20, kActionSize = 18;
static const NSTimeInterval kLandscapeRest = 4, kProgressTick = 0.5;
static const double kJump = 15;   // seconds, an episode's two buttons
static const CGFloat kSkipDrag = 56, kSkipSpeed = 500, kSkipSlide = 40;   // the title's swipe: what skips, and how far the text slides
static const CGFloat kHeadOver = 16, kHeadUnder = 6;   // what the title and the artist take of a touch above and below them
static const CGFloat kRowInset = (kButton - kFootSize) / 2;   // from the end of a row of buttons to its last glyph
static const NSTimeInterval kSkipWait = 0.5;   // for the new song, before the text goes back
// Same dispatch-to-sheet budget as the player's ⋯ menu in ContextMenu.x.
static const NSTimeInterval kPlayerSheetWait = 3;
static char kAddKey, kShuffleKey, kRepeatKey, kCloseKey, kTitleKey, kArtistKey;

static UIWindow *sg_window;
static __weak UIWindow *sg_opaqueWindow;

BOOL SGRPlayerLandscapeOwns(UIWindow *window) {
    return sg_window && window && sg_window.windowScene == window.windowScene && window.windowLevel < sg_window.windowLevel;
}

BOOL SGRPlayerLandscapeCovers(UIWindow *window) {
    return sg_opaqueWindow && window && sg_opaqueWindow.windowScene == window.windowScene && window.windowLevel < sg_opaqueWindow.windowLevel;
}

static void didReveal(UIWindow *window) {
    if (!window || window != sg_window || window == sg_opaqueWindow) return;
    sg_opaqueWindow = window;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
}
// Shut from the screen: turning the phone again does not reopen it until it has stood upright.
static BOOL sg_shut;

static void finishReveal(UIWindow *window, BOOL finished) {
    if (finished) didReveal(window);
    else if (window && window == sg_window && window != sg_opaqueWindow) {
        sg_shut = YES;
        SGRPlayerShowLandscape(NO);
    }
}
static BOOL sg_manual, sg_waitingForTilt, sg_generatingOrientation, sg_active;
static void syncOrientationWatch(void);
// Spotify's player (NowPlayingViewController) once laid out in a window, until it goes: the screen goes up in its
// scene, and only while it is on screen.
static __weak UIViewController *sg_player;
static __weak UIViewController *sg_dismissingPlayer;

BOOL SGRIsLandscapePlayer(UIWindow *window) {
    return window && window == sg_window;
}

SGRLandscapeTurnMode SGRLandscapeTurnModeNow(void) {
    if ([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLandscapeTurnMode] != nil) {
        NSInteger stored = SGInt(SGRKeyLandscapeTurnMode, SGRLandscapeTurnLyrics);
        if (stored < SGRLandscapeTurnPlayer || stored > SGRLandscapeTurnNever) return SGRLandscapeTurnLyrics;
        return (SGRLandscapeTurnMode)stored;
    }
    if (SGFlag(SGRKeyPlayerLandscape, NO)) return SGRLandscapeTurnPlayer;
    return SGEnabled(SGRKeyLyricsLandscape) ? SGRLandscapeTurnLyrics : SGRLandscapeTurnNever;
}

void SGRSetLandscapeTurnMode(SGRLandscapeTurnMode mode) {
    if (mode < SGRLandscapeTurnPlayer || mode > SGRLandscapeTurnNever) mode = SGRLandscapeTurnLyrics;
    SGSetInt(SGRKeyLandscapeTurnMode, mode);
    SGSetEnabled(SGRKeyPlayerLandscape, mode == SGRLandscapeTurnPlayer);
    SGSetEnabled(SGRKeyLyricsLandscape, mode != SGRLandscapeTurnNever);
}

SGRLandscapeArtworkStyle SGRLandscapeArtworkStyleNow(void) {
    if ([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLandscapeArtworkStyle] != nil) {
        NSInteger stored = SGInt(SGRKeyLandscapeArtworkStyle, SGRLandscapeArtworkFill);
        if (stored < SGRLandscapeArtworkCentred || stored > SGRLandscapeArtworkNone) return SGRLandscapeArtworkFill;
        return (SGRLandscapeArtworkStyle)stored;
    }
    return SGFlag(SGRKeyLandscapeInset, NO) ? SGRLandscapeArtworkCentred : SGRLandscapeArtworkFill;
}

void SGRSetLandscapeArtworkStyle(SGRLandscapeArtworkStyle style) {
    if (style < SGRLandscapeArtworkCentred || style > SGRLandscapeArtworkNone) style = SGRLandscapeArtworkFill;
    SGSetInt(SGRKeyLandscapeArtworkStyle, style);
    SGSetEnabled(SGRKeyLandscapeInset, style == SGRLandscapeArtworkCentred);
}

static BOOL isPad(void) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
}

static BOOL spotifyTurns(void) {
    UIWindow *window = sg_window ?: sg_player.viewIfLoaded.window;
    return isPad() || (window.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone && SGRWideBothWays(window.bounds.size));
}

static CGRect divisionIn(UIView *view) {
    SEL regions = NSSelectorFromString(@"reservedRegionsOfKind:options:");
    if (![view respondsToSelector:regions]) return CGRectZero;
    id kind = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"UIViewReservedRegionKind"), NSSelectorFromString(@"divisionRegionKind"));
    const NSUInteger includeInactive = 1;
    for (id region in ((NSArray *(*)(id, SEL, id, NSUInteger))objc_msgSend)(view, regions, kind, includeInactive)) {
        CGRect frame = [[region valueForKey:@"frame"] CGRectValue];
        if (frame.size.height > frame.size.width) return frame;
    }
    return CGRectZero;
}

static SGRPlayerSides playerSides(UIView *view) {
    CGSize size = view.bounds.size;
    UIEdgeInsets safe = view.safeAreaInsets;
    CGRect fold = SGRWideBothWays(size) ? divisionIn(view) : CGRectZero;
    return SGRPlayerSidesFor(size.width, size.height, safe.top, safe.left, safe.right, CGRectGetMinX(fold), CGRectGetMaxX(fold));
}

static BOOL needsSeparateSides(void) {
    // Expanded iPad players already have live, resizable lyrics/queue columns in PlayerLyrics.x.
    UIView *host = sg_player.viewIfLoaded;
    if (!SGRPlayerLyricsOpen() || SGRPlayerTwoColumns()) return NO;
    // A portrait panel can share a landscape window with Home.
    return (!isPad() || playerSides(host).two) && playerSides(host.window).two;
}

static void followPlayer(void);

// Whether the player has closed onto an app that turns with the phone, which is on its side already (Pages/AppLandscape.x).
static BOOL closedOntoTurningApp(void) {
    return SGRAppTurns() && !SGPlayerIsOpen();
}

// What the scene goes back to. An iPad's Spotify turns by itself.
static UIInterfaceOrientationMask wayBack(void) {
    if (closedOntoTurningApp()) return UIInterfaceOrientationMaskAllButUpsideDown;
    return spotifyTurns() ? UIInterfaceOrientationMaskAll : UIInterfaceOrientationMaskPortrait;
}

static UIControl *spotifyControl(NSString *identifier, const void *key) {
    UIView *view = SGRFindByIdentifier(SGRPlayerSpotifyView(), identifier, key);
    return [view isKindOfClass:UIControl.class] ? (UIControl *)view : nil;
}

static UIControl *addControl(void) { return spotifyControl(@"Components.UI.AddToButton", &kAddKey); }
static UIControl *shuffleControl(void) { return spotifyControl(@"Components.UI.ShuffleButton", &kShuffleKey); }
static UIControl *closeControl(void) { return spotifyControl(@"now-playing-minimize-button", &kCloseKey); }
static UIControl *repeatControl(void) { return spotifyControl(@"Nowplaying-RepeatButton", &kRepeatKey); }

static id<SPTPlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(pause:)] ? player : nil;
}

#pragma mark - the screen

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver, UIGestureRecognizerDelegate>
- (BOOL)queueShown;
@property (nonatomic) CFTimeInterval sheetDeadline;
- (SGRArtworkField *)lyricsField;
- (BOOL)coverUsesClip;
@end

@implementation SGRLandscapeLyricsController {
    SGRArtworkField *_field;
    UIView *_backdrop;
    SGRPlayerBackgroundKind _background;
    CGSize _laidOutSize;
    UIView *_scrim;
    BOOL _visible, _closing, _cinema, _right, _inset, _lyricsFirst, _tapOnly, _awake;
    SGRLandscapeArtworkStyle _artworkStyle;
    SGRPlayerCoverCDView *_cd;
    UIButton *_close, *_more;
    UILabel *_clock;
    NSTimer *_clockTimer;
    NSArray<UIButton *> *_actions;
    UITapGestureRecognizer *_hide;   // only while the controls are up
    BOOL _inactive, _sceneBackgrounded;
    SGRLandscapeCover *_cover;
    UIView *_head, *_text;           // the title and the artist: what is touched, and in it what a swipe slides
    CGFloat _leaving, _slidFrom;     // the side the text went to with a skip (-1, 1) until it is back; where the finger took it
    NSUInteger _slide;               // counts the swipes
    BOOL _sliding;
    SGMarqueeLabel *_title, *_artist;
    SGRGlyphButton *_add, *_refuse;
    UIView *_controls;               // everything the lyrics take the place of
    UIView *_footShade;              // under the buttons at the bottom while they stand on the picture
    UIView *_transport;
    SGRPlayerScrubber *_scrubber;
    SGRChorusButton *_chorus;
    SGRProgressLyricLine *_line;
    SGRPlayerSides _sides;
    SGRGlyphButton *_shuffle, *_previous, *_play, *_next, *_repeat;
    UIView *_volume;
    SGRGlyphButton *_lyricsButton, *_mixerButton, *_route, *_queue;
    UILabel *_routeName;
    UIView *_stage;                  // the lines' own view: the karaoke view dims every sibling it has
    SGRKaraokeView *_lyrics;         // made the first time they are open, and kept
    UIViewController *_queuePage;    // the portrait player's Music queue page, in the column (own layer)
    UIView *_mixerHost;
    SGRPlayerSingStagePanelView *_mixerPanel;
    BOOL _mixerOpen;
    BOOL _lines, _skipFirst, _queueMode;
    BOOL _alone;                     // and the buttons are away
    BOOL _touching, _episode;
    NSString *_uri;                  // the track _artist is of
    NSTimer *_rest, *_progress;
    UITapGestureRecognizer *_wake;
}

// Portrait once the screen is on its way out, or the scene could not turn back while it fades.
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    if (spotifyTurns()) return UIInterfaceOrientationMaskAll;
    return sg_window.rootViewController == self ? UIInterfaceOrientationMaskLandscape : wayBack();
}

- (BOOL)prefersStatusBarHidden {
    return !isPad();
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

// A glyph in a 44pt square, so the touch is as large as the default control whatever the glyph's size.
static UIButton *controlButton(NSString *symbol, CGFloat size, NSString *label, SEL action, id target) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)applyFonts {
    _title.font = SGRPlayerTitleFont(UIContentSizeCategoryExtraExtraExtraLarge);
    _artist.font = SGRPlayerArtistFont(UIContentSizeCategoryExtraExtraExtraLarge);
    if (SGCurrentVisualMode() && (SGCurrentVisualMode() != SGModeTokyoStereo || SGInt(SGKeyAppFont, -1) == -1)) {
        _title.font = SGRModeLabelFont(_title.font, UIFontWeightBold);
        _artist.font = SGRModeLabelFont(_artist.font, UIFontWeightRegular);
    }
    _routeName.font = SGCategoryCappedFont(UIFontTextStyleCaption1, UIFontWeightSemibold, UIContentSizeCategoryExtraLarge);
    _routeName.textColor = SGRSecondary();
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self applyFonts];
    [self updateTitleForState:SGPlayerState()];
    [self.view setNeedsLayout];
}

- (SGRGlyphButton *)button:(NSString *)symbol size:(CGFloat)size label:(NSString *)label in:(UIView *)host tap:(void (^)(SGRLandscapeLyricsController *screen))tap {
    SGRGlyphButton *button = [SGRGlyphButton buttonWithSymbol:symbol pointSize:size title:label];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    button.onTap = ^{
        SGRLandscapeLyricsController *screen = weakSelf;
        screen.sheetDeadline = 0;
        if (screen) tap(screen);
    };
    [host addSubview:button];
    return button;
}

// A tap on the title or the artist does what the upright player's does, and a swipe skips. VoiceOver has the two as buttons,
// as upright, with the skips as their actions.
- (void)makeHead {
    _head = [UIView new];
    _head.clipsToBounds = YES;
    _text = [UIView new];
    [_head addSubview:_text];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    BOOL (^change)(NSInteger) = ^BOOL(NSInteger way) {
        [weakSelf changeTrack:way];
        return YES;
    };
    NSArray<UIAccessibilityCustomAction *> *actions = @[
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"settings.gestures.action.next", @"Next track") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return change(1); }],
        [[UIAccessibilityCustomAction alloc] initWithName:SGL(@"settings.gestures.action.previous", @"Previous track") actionHandler:^BOOL(UIAccessibilityCustomAction *action) { return change(-1); }],
    ];
    for (SGMarqueeLabel *label in @[_title, _artist]) {
        [_text addSubview:label];
        label.accessibilityTraits = UIAccessibilityTraitButton;
        label.accessibilityCustomActions = actions;
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(headTapped:)];
    UIPanGestureRecognizer *swipe = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(headSwiped:)];
    for (UIGestureRecognizer *recognizer in @[tap, swipe]) {
        recognizer.delegate = self;
        [_head addGestureRecognizer:recognizer];
    }
    [self.view addSubview:_head];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *view = self.view;
    view.backgroundColor = UIColor.blackColor;
    // Spotify's player is still there under the screen.
    view.accessibilityViewIsModal = YES;

    // The player's own field behind the screen, so the colors carry over from the portrait player.
    _field = [[SGRArtworkField alloc] initWithFrame:view.bounds];
    _field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _field.showsBackdrop = YES;
    [view addSubview:_field];
    _cover = [SGRLandscapeCover new];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _cover.clipChanged = ^{ [weakSelf.view setNeedsLayout]; };
    [view addSubview:_cover];
    _scrim = [[UIView alloc] initWithFrame:view.bounds];
    _scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:kArtworkShadeOpacity];
    _scrim.userInteractionEnabled = NO;
    [view addSubview:_scrim];
    [self artworkChanged];

    _stage = [UIView new];
    _stage.alpha = 0;
    _controls = [[UIView alloc] initWithFrame:view.bounds];
    _controls.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:_controls];
    _footShade = [UIView new];
    _footShade.layer.cornerRadius = kButton / 2;
    _footShade.userInteractionEnabled = NO;
    [view addSubview:_footShade];

    _title = [SGMarqueeLabel playerLabel];
    _title.textColor = UIColor.whiteColor;
    _artist = [SGMarqueeLabel playerLabel];
    _title.partner = _artist;
    _artist.partner = _title;
    [self updateMarquee];
    [self makeHead];
    _add = [self button:SGRAddSymbol(SGRPlayerAddGlyph(NO, YES), NO) size:SGRPlayerAddSize label:SGL(@"settings.player.hide.add_to_playlist.title", @"Add to playlist") in:view tap:^(SGRLandscapeLyricsController *screen) {
        UIControl *add = addControl();
        screen.sheetDeadline = CACurrentMediaTime() + kPlayerSheetWait;
        if (!SGRActivate(add)) screen.sheetDeadline = 0;
        [screen readButtonsLater];
    }];
    _refuse = [self button:@"xmark" size:SGRPlayerAddSize label:SGL(@"settings.dj.retrine.refuse", @"Not this song") in:view tap:^(SGRLandscapeLyricsController *screen) {
        SGVitrineDJRefuse();
    }];
    _refuse.hidden = YES;
    _close = controlButton(@"arrow.down.right.and.arrow.up.left", 17, SGL(@"player.landscape.exit", @"Exit Full Screen"), @selector(turnBack), self);
    [self.view addSubview:_close];

    _clock = [UILabel new];
    _clock.font = [UIFont monospacedDigitSystemFontOfSize:21 weight:UIFontWeightMedium];
    _clock.textColor = UIColor.whiteColor;
    _clock.adjustsFontSizeToFitWidth = YES;
    [view addSubview:_clock];
    _close.layer.cornerRadius = _clock.layer.cornerRadius = kButton / 2;
    _hide = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rest)];
    _hide.delegate = self;
    [self.view addGestureRecognizer:_hide];
    _scrubber = [SGRPlayerScrubber new];
    _scrubber.timeRowHost = view;
    _scrubber.seeked = ^(double seconds) { SGKaraokeSeek(lround(seconds * 1000)); };
    [_controls addSubview:_scrubber];
    _chorus = [SGRChorusButton new];
    [_chorus addTarget:_scrubber action:@selector(forgetSeek) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:_chorus];
    if (SGRPlayerLyricLineOn()) {
        _line = [SGRProgressLyricLine new];
        [_controls addSubview:_line];
    }
    _transport = [UIView new];
    _transport.layer.cornerRadius = kButton / 2;
    [_controls addSubview:_transport];
    _shuffle = [self button:@"shuffle" size:kModeSize label:SGL(@"settings.player.ipad.shuffle", @"Shuffle") in:_transport tap:^(SGRLandscapeLyricsController *screen) {
        SGRActivate(shuffleControl());
    }];
    _repeat = [self button:@"repeat" size:kModeSize label:SGL(@"settings.player.ipad.repeat", @"Repeat") in:_transport tap:^(SGRLandscapeLyricsController *screen) {
        SGRActivate(repeatControl());
    }];
    _previous = [self button:@"backward.fill" size:kSkipSize label:SGL(@"settings.gestures.action.previous", @"Previous track") in:_transport tap:^(SGRLandscapeLyricsController *screen) { [screen skip:-1]; }];
    _play = [self button:@"pause.fill" size:kPlaySize label:SGL(@"settings.player.landscape.pause", @"Pause") in:_transport tap:^(SGRLandscapeLyricsController *screen) { [screen togglePlay]; }];
    _next = [self button:@"forward.fill" size:kSkipSize label:SGL(@"settings.gestures.action.next", @"Next track") in:_transport tap:^(SGRLandscapeLyricsController *screen) { [screen skip:1]; }];
    if (SGRPlayerVolumeOn()) {
        _volume = SGRPlayerMakeVolumeRow();
        [_controls addSubview:_volume];
    }

    _lyricsButton = SGRPlayerLyricsGlyphIn(view);
    dispatch_block_t tapped = _lyricsButton.onTap;
    _lyricsButton.onTap = ^{
        SGRLandscapeLyricsController *screen = weakSelf;
        if (!screen) return;
        if (screen->_queueMode) {
            [screen showQueue:NO];
            if (!SGRPlayerLyricsOpen()) tapped();
            return;
        }
        if (screen->_mixerOpen) [screen setMixerOpen:NO];
        if (screen->_lines && !SGRPlayerLyricsOpen()) {
            screen->_skipFirst = YES;
            [screen showLyrics];
        } else {
            screen->_skipFirst = SGRPlayerLyricsOpen();
            tapped();
        }
    };
    if (SGSingOSSupported()) {
        _mixerButton = [self button:@"music.mic" size:kFootSize label:SGL(@"player.mixer.title", @"Mixer & Stage") in:view tap:^(SGRLandscapeLyricsController *screen) {
            [screen toggleMixer];
        }];
        [self updateMixerButton];
    }
    _route = [self button:@"airplayaudio" size:kFootSize label:SGL(@"settings.home.pill.devices", @"Devices") in:view tap:^(SGRLandscapeLyricsController *screen) {
        screen.sheetDeadline = CACurrentMediaTime() + kPlayerSheetWait;
        SGRPlayerOpenConnect();
    }];
    _routeName = [UILabel new];
    _routeName.textAlignment = NSTextAlignmentCenter;
    _routeName.isAccessibilityElement = NO;
    [view addSubview:_routeName];
    // Own layer: the portrait footer's queue glyph (active disc and press included), opening the portrait
    // player's Music queue page in the column instead of Spotify's queue in the portrait window.
    _queue = SGRPlayerQueueGlyphIn(view, NO);
    _queue.onTap = ^{
        SGRLandscapeLyricsController *screen = weakSelf;
        screen.sheetDeadline = 0;
        if (screen) [screen showQueue:!screen->_queueMode];
    };
    [self applyFonts];
    _more = SGRPlayerMenuIn(view, ^{ [weakSelf turnBack]; });

    _wake = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(wake)];
    _wake.delegate = self;
    _wake.cancelsTouchesInView = NO;
    _wake.delaysTouchesEnded = NO;
    _wake.enabled = NO;
    [view addGestureRecognizer:_wake];
    if (SGRAppTurns()) {
        // Not a swipe recognizer, which gives up on a finger that takes half a second.
        UIPanGestureRecognizer *down = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(draggedDown:)];
        down.delegate = self;
        [view addGestureRecognizer:down];
    }

    [self landscapeSettingsChanged];
    SGAddPlayerStateObserver(self);
    [self playerStateDidChange:SGPlayerState()];
    [self showRoute];
    [self showLyrics];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        [center addObserver:self selector:@selector(rotationButtonChanged) name:SGRKeyPlayerHideLyricsRotate object:nil];
        [self rotationButtonChanged];
    }
    [center addObserver:self selector:@selector(artworkChanged) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(holdField) name:SGRPlayerMotionDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(voiceChanged:) name:SGPlayerVoiceDidChangeNotification object:nil];
    [center addObserver:view selector:@selector(setNeedsLayout) name:SGRChorusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(showRoute) name:SGRPlayerRouteDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(titleSettingsChanged:) name:SGTrackColorsChanged object:nil];
    [center addObserver:self selector:@selector(titleSettingsChanged:) name:SGRFieldColorDidChangeNotification object:_field];
    [center addObserver:self selector:@selector(updateLine) name:SGRPlayerLyricLineDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(updateMixerButton) name:SGSingChangedNotification object:nil];
    [center addObserver:self selector:@selector(wake) name:UIAccessibilityVoiceOverStatusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(wake) name:UIAccessibilitySwitchControlStatusDidChangeNotification object:nil];
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification,
                              UISceneDidEnterBackgroundNotification, UISceneWillDeactivateNotification, UISceneDidActivateNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(restActivity:) name:event object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(translatedTitleChanged:)
                                               name:SGTranslatedTitleDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(titleSettingsChanged:)
                                               name:SGTitleTranslationSettingsDidChangeNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_mixerPanel teardown];
    [_rest invalidate];
    [_clockTimer invalidate];
    [_progress invalidate];
    SGRLyricsHoldAwake(self, NO);
}

- (SGRArtworkField *)lyricsField {
    return _lines ? _field : nil;
}

- (BOOL)coverUsesClip {
    return _cover && !_cover.suppressesClip;
}

- (void)syncBackground:(SPTPlayerState *)state {
    BOOL lyrics = SGRConfigureLyricsField(_field);
    SGRPlayerBackgroundKind kind = lyrics ? SGRPlayerBackgroundStill : SGRPlayerRenderedBackground();
    if (kind != _background) {
        _background = kind;
        [_backdrop removeFromSuperview];
        _backdrop = lyrics ? nil : SGRPlayerBackdropPreview();
        if (_backdrop) {
            _backdrop.frame = _field.bounds;
            _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [_field addSubview:_backdrop];
        }
        _field.backdropCovered = _backdrop != nil;
    }
    _cover.hidden = [self noArtwork] || (lyrics && _cinema && !_sides.two);
    BOOL suppress = lyrics || _cover.hidden;
    if (_cover.suppressesClip != suppress) {
        _cover.suppressesClip = suppress;
        if (sg_opaqueWindow && self == sg_opaqueWindow.rootViewController)
            [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    }
    if (lyrics) return;
    BOOL withoutClip = SGRPlayerTrackHasNoClip();
    SGRPlayerConfigureField(_field, withoutClip);
    BOOL showingClip = !_cover.suppressesClip && !SGPlayerVoice() && SGRPlayerMotionClip(NULL);
    _field.motionHeld = state.isPaused || _backdrop || showingClip || (withoutClip && SGRPlayerNoClipHoldEnabled());
}

- (void)holdField {
    [self syncBackground:SGPlayerState()];
}

- (void)updateActions:(SPTPlayerState *)state {
    for (UIButton *button in _actions) {
        NSString *symbol = nil;
        SGRAddGlyph glyph = SGRAddGlyphSpotify;
        BOOL on = NO;
        if (button.tag == SGRLandscapeSave) {
            UIControl *save = SGRPlayerSaveControl();
            button.enabled = state.track && save.enabled;
            on = save.selected;
            glyph = SGRPlayerAddGlyph(on, button.enabled);
            symbol = SGRAddSymbol(glyph, on);
            button.accessibilityLabel = on ? SGL(@"player.menu.add.saved", @"Change Where It's Saved") : SGL(@"player.menu.add.save", @"Save to Your Library");
        } else if (button.tag == SGRLandscapeShuffle) {
            button.enabled = SGRPlayerCanShuffle(state);
            on = state.options.shufflingContext;
            button.accessibilityValue = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        } else if (button.tag == SGRLandscapeRepeat) {
            button.enabled = SGRPlayerCanRepeat(state);
            BOOL one = state.options.repeatingTrack;
            on = one || state.options.repeatingContext;
            symbol = one ? @"repeat.1" : @"repeat";
            button.accessibilityValue = one ? SGL(@"settings.player.ipad.repeat.one", @"One") :
                on ? SGL(@"settings.player.ipad.repeat.all", @"All") : SGL(@"common.off", @"Off");
        }
        if (symbol && ![button.accessibilityIdentifier isEqual:symbol]) {
            button.accessibilityIdentifier = symbol;
            UIImageSymbolConfiguration *config = button.tag == SGRLandscapeSave
                ? SGRAddConfiguration(glyph, kActionSize, SGRPlayerAddStyleChosen() != SGRPlayerAddStyleOff)
                : [UIImageSymbolConfiguration configurationWithPointSize:kActionSize weight:UIImageSymbolWeightBold];
            [button setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
        }
        button.tintColor = on ? SGRPlayerLitColor() : UIColor.whiteColor;
        button.accessibilityTraits = on ? button.accessibilityTraits | UIAccessibilityTraitSelected :
                                         button.accessibilityTraits & ~UIAccessibilityTraitSelected;
    }
}

- (void)configureActions {
    NSMutableArray<NSNumber *> *choices = [NSMutableArray array];
    for (NSString *key in @[SGRKeyLandscapeButton1, SGRKeyLandscapeButton2]) {
        NSInteger pick = SGInt(key, SGRLandscapeNone);
        if (pick > SGRLandscapeNone && pick <= SGRLandscapeRepeat && ![choices containsObject:@(pick)]) [choices addObject:@(pick)];
    }
    if ([choices isEqual:[_actions valueForKey:@"tag"]]) return;
    for (UIButton *button in _actions) [button removeFromSuperview];
    NSArray *symbols = @[@"", @"list.bullet", SGRAddSymbol(SGRPlayerAddGlyph(NO, YES), NO), @"shuffle", @"repeat"];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSNumber *choice in choices) {
        NSInteger pick = choice.integerValue;
        UIButton *button = controlButton(symbols[pick], kActionSize, SGRLandscapeActionNames()[pick], @selector(performAction:), self);
        button.tag = pick;
        button.alpha = _alone ? 0 : 1;
        [self.view addSubview:button];
        [buttons addObject:button];
    }
    _actions = buttons;
    [self updateActions:SGPlayerState()];
}

- (void)landscapeSettingsChanged {
    [self configureActions];
    _cinema = SGFlag(SGRKeyLandscapeCinema, NO);
    _right = SGFlag(SGRKeyLandscapeRight, NO);
    _artworkStyle = SGRLandscapeArtworkStyleNow();
    [self syncBackground:SGPlayerState()];
    _inset = _artworkStyle == SGRLandscapeArtworkCentred;
    _awake = SGFlag(SGRKeyLandscapeAwake, NO);
    BOOL tapOnly = SGFlag(SGRKeyLandscapeTapOnly, NO);
    BOOL first = SGFlag(SGRKeyLandscapeLyricsFirst, NO);
    _clock.hidden = !SGFlag(SGRKeyLandscapeClock, NO);
    [self updateBar];
    if (_tapOnly != tapOnly) {
        _tapOnly = tapOnly;
        [self wake];
    }
    if (_lyricsFirst != first) _skipFirst = NO;
    _lyricsFirst = first;
    [self showLyrics];
    // Own layer: Keep the mic may have changed while the lines rest; re-apply it without waking.
    if (_alone) SGRAnimate(SGRMotionFade, ^{ [self showButtons:NO]; }, nil);
    [self syncActivity];
    [self.view setNeedsLayout];
}

- (void)beginClosing {
    _closing = YES;
    _visible = NO;
    _scrubber.enabled = NO;
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    [_mixerPanel teardown];
    [_rest invalidate];
    _rest = nil;
    [self syncActivity];
}

- (void)retireLyrics {
    _lyrics.renderingSuspended = YES;
}

- (BOOL)hasLandscapeLayout {
    [self.viewIfLoaded layoutIfNeeded];
    return _laidOutSize.height > 0 && _laidOutSize.width > _laidOutSize.height &&
        CGSizeEqualToSize(_laidOutSize, self.viewIfLoaded.bounds.size);
}

- (BOOL)upright {
    return !isPad() && self.view.bounds.size.height > self.view.bounds.size.width;
}

- (BOOL)linesOverControls {
    return _lines && !_queueMode && !_sides.two;
}

- (void)updateMarquee {
    BOOL held = !_visible || _closing || [self upright] || ![self restHostActive] || _sliding ||
        (_alone && SGRLyricsHideMode() != SGRLyricsHideControls);
    _title.held = _artist.held = held;
    _title.scrollingPaused = _artist.scrollingPaused = held;
}

- (void)updateLine {
    if (!_line) return;
    BOOL hidden = _lines || !SGRPlayerLyricLineWanted();
    if (_line.hidden != hidden) {
        _line.hidden = hidden;
        [self.view setNeedsLayout];
    }
    _line.held = hidden || !_visible || _alone || _mixerOpen || ![self restHostActive];
}

- (void)updateBar {
    BOOL over = [self linesOverControls];
    UIView *parent = over ? self.view : _controls;
    if (_scrubber.superview != parent) {
        if (_line && !over) [parent insertSubview:_scrubber belowSubview:_line];
        else [parent addSubview:_scrubber];
        [parent addSubview:_chorus];
        [parent addSubview:_transport];
    }
    _scrubber.hidden = !_sides.two && !SGFlag(SGRKeyLandscapeProgress, NO);
    _chorus.hidden = _scrubber.hidden;
    _scrim.hidden = _sides.two || !_cinema;
    [self updateLine];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    BOOL two = _sides.two;
    _sides = spotifyTurns() ? playerSides(self.view) : (SGRPlayerSides){0};
    if (_sides.two == two) return;
    [self holdField];
    if (_alone) [self setAlone:NO];
    [self updateBar];
    [self showButtons:YES];
    [self showModes];
    [self runProgress];
    [self restartRest];
}

- (BOOL)noArtwork {
    return !_sides.two && !_cinema && _artworkStyle == SGRLandscapeArtworkNone;
}

- (CGFloat)columnLeft {
    CGFloat width = self.view.bounds.size.width;
    if ([self noArtwork]) return round(MAX(self.view.safeAreaInsets.left + kButton + kCardGap, width * (1 - kColumnRight)));
    return round(_right && !_cinema ? MAX(width * (1 - kColumnRight), self.view.safeAreaInsets.left) : width * kColumnLeft);
}

- (CGFloat)columnRight {
    CGFloat width = self.view.bounds.size.width;
    if ([self noArtwork]) return round(MIN(width - self.view.safeAreaInsets.right - kButton - kCardGap, width * kColumnRight));
    if (_right && !_cinema) return round(width * (1 - kColumnLeft));
    return round(MIN(width * kColumnRight, width - self.view.safeAreaInsets.right));
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width, height = self.view.bounds.size.height, rows = MIN(height, kTallest);
    CGFloat left = _sides.two ? _sides.column : [self columnLeft];
    CGFloat right = _sides.two ? left + _sides.cover : [self columnRight], column = right - left;
    CGFloat coverFoot = _sides.coverTop + _sides.cover;
    CGFloat (^row)(CGFloat) = ^CGFloat(CGFloat share) { return round(height / 2 + (share - 0.5) * rows); };
    void (^put)(UIView *, CGFloat, CGFloat) = ^(UIView *button, CGFloat x, CGFloat y) {
        button.bounds = CGRectMake(0, 0, kButton, kButton);
        button.center = CGPointMake(round(x), y);
    };

    // A phone always ends up on its side: the picture is laid out for that from the first pass, upright still, so it does
    // not change size as the screen turns.
    BOOL upright = [self upright];
    [self updateMarquee];
    BOOL noArt = [self noArtwork];
    CGFloat tall = upright ? width : height, picture = MIN(tall, round((upright ? height : width) * kColumnLeft * kCoverShare));
    BOOL decorate = !noArt && !_lines && !_cinema && !_sides.two && SGFlag(SGRKeyPlayerCoverCD, NO);
    CGFloat scale = _cinema && !_sides.two ? 1 : SGRPlayerCoverScale();
    BOOL card = _inset && !_cover.hasClip && !_sides.two && !_cinema;   // own layer: inset is for the still cover only, a clip keeps the full-height fade
    _cover.framed = _sides.two || card;
    CGFloat x = _right ? width - picture : 0;
    CGFloat side = picture * scale;
    CGRect slot = CGRectMake(x + (picture - side) / 2, (tall - side) / 2, side, side);
    BOOL lyricsTransport = [self linesOverControls], aside = lyricsTransport && !noArt, headAside = aside && _cinema;
    BOOL artworkRight = !noArt && !_sides.two && _right && !_cinema;
    CGFloat start = artworkRight ? right + kButton : self.view.safeAreaInsets.left;
    CGFloat closeX = round(start + kButton / 2);
    CGFloat top = self.view.safeAreaInsets.top + kButton / 2;
    CGFloat end = artworkRight ? width - self.view.safeAreaInsets.right : left - kButton;
    CGFloat barLeft = aside ? start + kRowInset : left, barRight = aside ? end - kRowInset : right;
    _scrubber.bounds = CGRectMake(0, 0, MAX(0, barRight - barLeft), kBarTouch);
    [_scrubber layoutIfNeeded];
    CGFloat timeY = CGRectGetMidY(_scrubber.played.frame);
    [_chorus placeAt:CGPointMake(CGRectGetMidX(_scrubber.bounds), timeY) like:_scrubber.played];
    CGFloat footTop = [self footerTop];
    if (noArt) {
        _cover.frame = CGRectZero;
    } else if (_sides.two) {
        CGFloat inset = column * (1 - scale) / 2;
        if (isPad()) {
            // Keep the square centered, clearing the close button on either axis.
            CGFloat clearance = MIN(closeX + kButton / 2 - left, top + kButton / 2 - _sides.coverTop);
            inset = MAX(inset, clearance);
        }
        _cover.frame = CGRectInset(CGRectMake(left, _sides.coverTop, column, column), inset, inset);
    } else if (card) {
        // Own layer: m1's still-cover place under the centred style -- left 0.076 of the width, top
        // 0.084 of the height (level with the song title), side 0.82 of the height, capped so it
        // never reaches into the text column. A clip never takes it (see card above); the lyrics
        // scrubber overlays the card's foot below, so the card does not shrink for it, and the place
        // is the same over lyrics and over controls.
        CGFloat wide = upright ? height : width;
        CGFloat room = round(wide * kColumnLeft) - kButton / 2 - round(wide * 0.076);
        // Own layer: the slot keeps the unscaled card, so the scrubber at its foot and the
        // transport row above it stand still when the cover shrinks (paused, or a smaller cover
        // size setting); only the cover itself insets, centred in the slot.
        CGFloat fullSide = MAX(0, MIN(tall * 0.82, room));
        side = fullSide * scale;
        CGFloat leading = round(wide * 0.076);
        slot = CGRectMake(_right ? wide - leading - fullSide : leading, round(tall * 0.084), fullSide, fullSide);
        _cover.frame = CGRectInset(slot, (fullSide - side) / 2, (fullSide - side) / 2);
    } else if (_inset && _cover.hasClip && !_cinema && !decorate) {
        // Own layer: m1's clip place, under the centred artwork style only -- a square full height from
        // the leading edge, zoomed 1.08 about its middle, not stretched across the column's width.
        _cover.frame = self.view.bounds;
    } else _cover.frame = _cinema ? self.view.bounds : decorate ? slot : CGRectMake(x, 0, picture, tall);
    // Own layer: the mirrored clip layout is m1's left-side one and follows the centred style; fill,
    // cinema, right-side, two-sided and decorated covers keep the upstream full-height fade.
    _cover.mirrorClip = _inset && _cover.hasClip && !noArt && !_cinema && !_right && !_sides.two && !decorate;
    [_cover fadeFromRight:_right enabled:!noArt && !_cover.framed && !_cinema && !decorate];
    if (decorate) {
        if (!_cd) {
            _cd = [SGRPlayerCoverCDView new];
            [self.view insertSubview:_cd belowSubview:_cover];
            _cd.artwork = SGRNowPlayingArtwork(NULL, NULL);
        }
        [_cd placeBehindSleeve:_cover inSlot:slot];
        _cd.playbackVisible = _visible && [self restHostActive] && !SGPlayerState().isPaused;
    } else if (_cd) {
        [_cd removeFromSuperview];
        _cd = nil;
    }
    for (NSUInteger i = 0; !aside && i < _actions.count; i++)
        put(_actions[i], noArt ? start + kButton / 2 : start + kButton * (i + 0.5),
            height - self.view.safeAreaInsets.bottom - kButton / 2 - (noArt ? kButton * i : 0));
    _laidOutSize = self.view.bounds.size;
    if (SGRActiveLyricsBackground() == SGRLyricsBackgroundAnimated) SGRPlayerMotionFieldLaidOut();

    // The glyphs stand on the column's two edges, the 44pt squares they are touched in past them.
    CGFloat headMiddle = _sides.two ? coverFoot + SGRSideHead : _lines ? [self linesHeadMiddle] : _queueMode ? round(kLinesHeadRow * rows) : row(kHeadRow);
    CGFloat headLeft = headAside ? barLeft : left, headRight = headAside ? barRight : right;
    CGFloat bar = _sides.two ? coverFoot + SGRSideBar : row(kBarRow);
    CGFloat foot = _sides.two ? coverFoot + SGRSideFoot : [self footerCenterY];
    CGFloat play = lyricsTransport ? (aside ? footTop - kButton / 2 : foot)
        : _sides.two ? coverFoot + (_volume ? SGRSidePlay : SGRSidePlayAlone) : row(_volume ? kPlayRow : kPlayRowAlone);
    CGFloat barY = lyricsTransport ? footTop : MIN(bar - kBarTouch / 4,
        play - kButton / 2 - ceil(timeY + _chorus.bounds.size.height / 2));
    CGFloat titleHeight = ceil(_title.font.lineHeight), artistHeight = ceil(_artist.font.lineHeight);
    CGFloat sung = [SGRProgressLyricLine rowHeight];
    if (noArt && !_clock.hidden)
        headMiddle = MAX(headMiddle, self.view.safeAreaInsets.top + kButton + (titleHeight + artistHeight) / 2);
    CGFloat lineLimit = _scrubber.hidden ? bar : barY;
    if (_line && !_line.hidden)
        headMiddle = MIN(headMiddle, floor(lineLimit - sung - 2 * kLineGap - kHeadUnder - (titleHeight + artistHeight) / 2));
    if (!noArt && !_cover.framed) top = MAX(top, headAside ? round(kLinesHeadRow * rows) : headMiddle);
    put(_close, closeX, top);
    // Keep the white controls legible over artwork, including a CD sleeve. Cinema already has a scrim.
    BOOL shade = !noArt && !_cover.framed && !_cinema;
    _close.layer.backgroundColor = _clock.layer.backgroundColor = shade ? _scrim.backgroundColor.CGColor : NULL;
    _clock.textAlignment = shade || noArt ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    if (noArt) {
        CGFloat clockTop = self.view.safeAreaInsets.top;
        CGFloat clockHeight = MIN(kButton, MAX(0, floor(headMiddle - (titleHeight + artistHeight) / 2) - clockTop));
        _clock.frame = CGRectMake(left, clockTop, column, clockHeight);
    } else {
        CGFloat clockLeft = start + kButton + (shade ? kCardGap : 0);
        CGFloat clockWidth = MAX(0, end - clockLeft);
        if (shade) clockWidth = MIN(clockWidth, ceil(_clock.intrinsicContentSize.width) + 2 * kArtworkShadePadding);
        _clock.frame = CGRectMake(clockLeft, top - kButton / 2, clockWidth, kButton);
    }
    put(_more, headRight - kMoreSize / 2, headMiddle);
    put(_add, headRight - kMoreSize / 2 - kHeadGap, headMiddle);
    UIView *last = _add.hidden ? _more : _add;
    put(_refuse, last.center.x - kHeadGap, headMiddle);
    CGFloat textWidth = MAX(0, CGRectGetMinX(_refuse.hidden ? last.frame : _refuse.frame) - headLeft);
    CGFloat textTop = round(headMiddle - (titleHeight + artistHeight) / 2);
    // The two open different pages, so each gets more to touch than its line; less below, where the progress bar's touches begin.
    CGFloat over = kHeadOver;
    _head.frame = CGRectMake(headLeft, textTop - over, textWidth, over + titleHeight + artistHeight + kHeadUnder);
    // Not its frame: a swipe may have it slid.
    _text.bounds = _head.bounds;
    _text.center = CGPointMake(CGRectGetMidX(_head.bounds), CGRectGetMidY(_head.bounds));
    _title.frame = CGRectMake(0, over, textWidth, titleHeight);
    _artist.frame = CGRectMake(0, over + titleHeight, textWidth, artistHeight);

    _line.frame = CGRectMake(left, round((CGRectGetMaxY(_head.frame) + lineLimit - sung) / 2), column, sung);
    // Own layer: over an inset still-cover card the scrubber matches the card's width, time labels
    // inside it, overlaying the card's foot; every other case keeps the upstream placement below.
    if (lyricsTransport && card) {
        _scrubber.bounds = CGRectMake(0, 0, CGRectGetWidth(slot), kBarTouch);
        [_scrubber layoutIfNeeded];
        [_chorus placeAt:CGPointMake(CGRectGetMidX(_scrubber.bounds), CGRectGetMidY(_scrubber.played.frame)) like:_scrubber.played];
        _scrubber.frame = CGRectOffset(_scrubber.bounds, CGRectGetMinX(slot), CGRectGetMaxY(slot) - kBarTouch);
    }
    CGFloat middle = left + column / 2, step = column / 4;
    if (lyricsTransport) {
        if (aside) middle = (start + end) / 2;
        step = kButton * 1.5;
        // Own layer: over the still-cover card the scrubber sits at the card's foot, below where
        // footTop puts this row, so the row stands clear above the scrubber's touch area instead.
        play = aside && card ? CGRectGetMinY(_scrubber.frame) - kTransportBarGap - kButton / 2
                             : aside ? footTop - kButton / 2 : foot;
    } else {
        put(_shuffle, left + kModeSize / 2, play);
        put(_repeat, right - kModeSize / 2, play);
    }
    put(_previous, middle - step, play);
    put(_play, middle, play);
    put(_next, middle + step, play);
    // Keep the buttons in column coordinates while the shader samples only their row.
    CGRect transport = lyricsTransport ? CGRectUnion(_previous.frame, _next.frame) : CGRectUnion(_shuffle.frame, _repeat.frame);
    _transport.layer.backgroundColor = lyricsTransport && shade ? _scrim.backgroundColor.CGColor : NULL;
    _transport.bounds = transport;
    _transport.center = CGPointMake(CGRectGetMidX(transport), CGRectGetMidY(transport));
    // Own layer: the card scrubber already stands at the card's foot (above); upstream's barY
    // placement covers every other case. The chorus conversion below runs once for both.
    if (!(lyricsTransport && card)) _scrubber.frame = CGRectOffset(_scrubber.bounds, barLeft, barY);
    _chorus.center = [_scrubber convertPoint:_chorus.center toView:_chorus.superview];
    CGFloat volume = _sides.two ? coverFoot + SGRSideVolume : row(kVolumeRow);
    _volume.frame = CGRectInset(CGRectMake(left, volume - kVolumeHeight / 2, column, kVolumeHeight), _sides.two ? -kVolumeInset : 0, 0);

    _footShade.layer.backgroundColor = aside && shade ? _scrim.backgroundColor.CGColor : NULL;
    CGFloat nameTop = foot + kFootSize / 2 + 4, nameHeight = ceil(_routeName.font.lineHeight);
    if (aside) {
        // One row with the chosen buttons: a second one would take its height from a framed cover.
        NSMutableArray<UIView *> *buttons = [_actions mutableCopy];
        [buttons addObject:_lyricsButton];
        if (_mixerButton) [buttons addObject:_mixerButton];
        [buttons addObjectsFromArray:@[_route, _queue]];
        CGFloat apart = (end - start - kButton) / (buttons.count - 1);
        for (NSUInteger i = 0; i < buttons.count; i++) put(buttons[i], start + kButton / 2 + apart * i, foot);
        // As wide as it can be in the middle under its button without reaching the lit lyrics button.
        CGFloat half = MIN(_route.center.x - CGRectGetMaxX(_lyricsButton.frame), end - _route.center.x);
        _routeName.frame = CGRectMake(_route.center.x - half, nameTop, 2 * half, nameHeight);
        _footShade.frame = CGRectMake(start, foot - kButton / 2, end - start, nameTop + nameHeight - foot + kButton / 2);
    } else {
        _footShade.frame = CGRectZero;
        CGFloat inset = (lyricsTransport ? SGRPlayerExtrasSide : kFootSize) / 2;
        put(_lyricsButton, left + inset, foot);
        put(_queue, right - inset, foot);
        CGFloat nameLeft = left + kButton;
        if (lyricsTransport) {
            // Share the wide footer instead of taking a row from the lyrics.
            put(_mixerButton, (CGRectGetMaxX(_lyricsButton.frame) + CGRectGetMinX(transport)) / 2, foot);
            nameLeft = CGRectGetMaxX(transport);
            put(_route, (nameLeft + right - kButton) / 2, foot);
        } else if (_mixerButton && !_mixerButton.hidden) {
            CGFloat span = (right - inset) - (left + inset);
            put(_mixerButton, left + inset + span / 3.0, foot);
            put(_route, left + inset + span * 2.0 / 3.0, foot);
        } else put(_route, left + column / 2, foot);
        _routeName.frame = CGRectMake(nameLeft, nameTop, right - kButton - nameLeft, nameHeight);
    }

    [self placeStage];
    if (_queuePage) {
        CGFloat queueTop = round(kLinesTop * rows);
        _queuePage.view.frame = _sides.two ? _stage.frame
            : CGRectMake(left, queueTop, column, MAX(0, foot - kButton / 2 - kFooterGap - queueTop));
    }
    [self placeTimeRow];
#if SG_CLOVER
    NSMutableDictionary *views = [@{@0:_cover, @1:_title, @2:_artist, @4:_close, @5:_more,
        @6:_scrubber, @8:_scrubber.played, @9:_scrubber.left, @10:_play, @11:_previous, @12:_next,
        @13:_shuffle, @14:_repeat, @15:_add, @16:_lyricsButton, @17:_queue, @18:_route, @20:_transport} mutableCopy];
    for (UIButton *button in _actions) {
        switch (button.tag) {
            case SGRLandscapeQueue: views[@17] = button; break;
            case SGRLandscapeSave: views[@15] = button; break;
            case SGRLandscapeShuffle: views[@13] = button; break;
            case SGRLandscapeRepeat: views[@14] = button; break;
        }
    }
    SGRShaderLandscape(_field, views, !_lines);
#endif
}
- (CGFloat)footerCenterY {
    CGFloat height = self.view.bounds.size.height;
    return round(height - (1 - kFootRow) * MIN(height, kTallest));
}

- (void)placeTimeRow {
    CGFloat room;
    UIView *badge = SGAudioQualityPlaceLandscapeBadge(self.view, _scrubber.played, _scrubber.left,
        _closing || _alone || SGPlayerVoice() || [self upright] || _scrubber.superview.alpha <= 0.01, &room);
    if (badge) SGAudioQualitySetRedesignedInk(self.view, UIColor.whiteColor, _scrim.backgroundColor, NO);
    [_chorus fitBeside:badge room:room];
    if (badge && !isPad()) {
        CGFloat bottom = [self linesOverControls] ? [self footerCenterY] - kButton / 2 : CGRectGetMinY(_transport.frame);
        CGFloat overflow = CGRectGetMaxY(badge.frame) - bottom;
        if (overflow > 0) {
            badge.center = CGPointMake(badge.center.x, badge.center.y - overflow);
            if (!_chorus.hidden) _chorus.center = CGPointMake(_chorus.center.x, _chorus.center.y - overflow);
        }
    }
}

- (CGFloat)footerTop {
    CGFloat top = [self footerCenterY] - kButton / 2;
    BOOL noArt = [self noArtwork], lines = [self linesOverControls];
    if (_scrubber.hidden || !(noArt || lines)) return top;
    CGFloat depth = kBarTouch;
    // Beside the picture the chorus button has its room kept while it is away, or it would move the rows over it.
    if (lines) {
        CGFloat touchBottom = CGRectGetMidY(_scrubber.played.frame) + CGRectGetHeight(_chorus.bounds) / 2;
        if (!noArt || SGRChorusAhead()) touchBottom += _chorus.reach.bottom;
        depth = MAX(depth, ceil(touchBottom));
    }
    return top - depth;
}

- (CGFloat)headHeight {
    return ceil(_title.font.lineHeight) + ceil(_artist.font.lineHeight);
}

// Over the controls in Cinema, else at the very top of the lines' column.
- (CGFloat)linesHeadMiddle {
    if ([self noArtwork]) return round(kLinesHeadRow * MIN(self.view.bounds.size.height, kTallest));
    CGFloat half = [self headHeight] / 2;
    if (_cinema) return floor([self footerTop] - kButton - kCardGap - kHeadUnder - half);
    // Own layer: over the still-cover card the title's top stands level with the card's top
    // (0.084 of the height, where the card is placed), not at the safe area's edge.
    if (_inset && !_cover.hasClip && !_sides.two && !_cinema)
        return round(self.view.bounds.size.height * 0.084) + half;
    return floor(self.view.safeAreaInsets.top + kHeadOver + half);
}

- (void)placeMixer {
    if (!_mixerOpen) return;
    BOOL yieldBar = NO;
    if (_sides.two || ([self linesOverControls] && ![self noArtwork])) {
        CGRect column = CGRectInset(_stage.frame, SGRPlayerSideMargin, 0);
        if (_sides.two) {
            CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
            column = CGRectInset(CGRectIntersection(column, safe), 0, kCardGap);
        }
        _mixerHost.frame = column;
    } else {
        CGFloat left = [self columnLeft], column = [self columnRight] - left;
        CGFloat mixerTop = MAX(CGRectGetMaxY(_head.frame), CGRectGetMaxY(_more.frame)) + kCardGap;
        CGFloat mixerBottom = CGRectGetMinY(_mixerButton.frame) - kCardGap;
        if ([self linesOverControls] && !_scrubber.hidden) {
            CGFloat bar = CGRectGetMinY(_scrubber.frame);
            if (!_chorus.hidden) bar = MIN(bar, CGRectGetMinY(_chorus.frame) - _chorus.reach.top);
            yieldBar = bar - kCardGap - mixerTop < kMixerMinimumHeight;
            if (!yieldBar) mixerBottom = bar - kCardGap;
        }
        _mixerHost.frame = CGRectMake(left, mixerTop, column, MAX(0, mixerBottom - mixerTop));
    }
    CGFloat alpha = yieldBar ? 0 : 1;
    if (_scrubber.alpha != alpha) {
        _scrubber.alpha = _chorus.alpha = alpha;
        [self runProgress];
    }
    _mixerPanel.frame = _mixerHost.bounds;
}

- (void)placeStage {
    // The lines are measured anew for each width, and the upright one is only passed through on a turn.
    if ([self upright]) return;
    _lyrics.landscapePlayerColumn = !_sides.two;
    if (_sides.two) {
        CGFloat foot = _sides.coverTop + _sides.cover + SGRSideFoot + kLyricsButtons;
        CGFloat top = isPad() ? self.view.safeAreaInsets.top : 0;
        _stage.frame = CGRectMake(_sides.lines - SGRPlayerSideMargin, top, _sides.linesWidth + 2 * SGRPlayerSideMargin, foot - top);
        _lyrics.frame = _stage.bounds;
        _lyrics.anchorTop = round(_stage.bounds.size.height * kSidesAnchor);
        _lyrics.anchorInsets = UIEdgeInsetsZero;
        [_lyrics layoutIfNeeded];
        [self placeMixer];
        return;
    }
    CGFloat height = self.view.bounds.size.height, rows = MIN(height, kTallest);
    CGFloat left = [self columnLeft], column = [self columnRight] - left;
    // The lines have a margin of their own inside their view, so their text starts at the column's edge. On their own
    // they take the screen's height, the sung line staying where it is.
    CGFloat top = round(kLinesTop * rows), bottom = round(height - (1 - kLinesBottom) * rows);
    UIEdgeInsets safe = self.view.safeAreaInsets;
    BOOL noArt = [self noArtwork];
    CGFloat clear = round(kAloneTop * height);
    CGFloat shared = _cinema ? clear : ceil(safe.top + kHeadOver + [self headHeight] + kHeadUnder);
    if (noArt) {
        shared = MAX(top, CGRectGetMaxY(_head.frame));
        if (!_clock.hidden) clear = MAX(clear, CGRectGetMaxY(_clock.frame));
    }
    CGFloat stageTop = _alone && SGRLyricsHideMode() != SGRLyricsHideControls ? clear : shared;
    CGFloat fullBottom = MIN(round(kAloneBottom * height), height - safe.bottom - kFooterGap);
    CGFloat sharedBottom = noArt ? [self footerTop] - kFooterGap : fullBottom;
    CGFloat stageBottom = _alone ? fullBottom : sharedBottom;
    _stage.frame = CGRectMake(left - SGRPlayerSideMargin, stageTop, column + 2 * SGRPlayerSideMargin, stageBottom - stageTop);
    _lyrics.frame = _stage.bounds;
    _lyrics.anchorTop = top + (bottom - top) * SGRKaraokeAnchor - stageTop;
    _lyrics.anchorInsets = UIEdgeInsetsMake(shared - stageTop, 0, stageBottom - sharedBottom, 0);
    [_lyrics layoutIfNeeded];
    [self placeMixer];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    [_title scrollAgain];
    [self syncActivity];
    [self.view setNeedsLayout];
    if (_mixerOpen && _mixerPanel) [_mixerPanel refresh];
    [self readButtonsLater];
    [self restartRest];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_mixerPanel teardown];
    [self syncActivity];
}

// The window comes up clear and fades in as the scene turns, so the screen is never seen laid out upright.
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    UIWindow *window = self.view.window;
    if (!window || window != sg_window) return;
    if (spotifyTurns() || SGRWideBothWays(size)) {
        [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            if (window == sg_window) followPlayer();
        }];
        return;
    }
    if (size.width <= size.height) return;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        window.alpha = 1;
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        finishReveal(window, !context.isCancelled);
    }];
}

#pragma mark - what is shown

- (void)syncArtworkAnimated:(BOOL)animated {
    if (SGPlayerVoice()) {
        UIImage *art = SGPlayerVoiceArtwork();
        _cd.artwork = art;
        [_field setArtwork:art identity:SGPlayerVoiceArtworkIdentity animated:animated];
        return;
    }
    NSString *owner = nil, *identity = nil;
    UIImage *art = SGRNowPlayingArtwork(&owner, &identity);
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *playing = SGURIString(track.URI);
    if (![owner isEqualToString:playing]) {
        if (art && playing && SGRTrackArtworkSource(track, NULL)) return;
        art = nil;
    }
    _cd.artwork = art;
    if (!art) {
        [_field clearArtwork];
        return;
    }
    [_field setArtwork:art identity:identity animated:animated];
}

- (void)artworkChanged {
    [self syncArtworkAnimated:YES];
    [self showModes];
}

// A late title must not wake the controls, restart the idle timer, or alter playback state.
- (void)updateTitleForState:(SPTPlayerState *)state {
    if (!state) return;
    if (SGPlayerVoice()) {
        _title.text = SGL(@"settings.dj.section", @"DJ");
        _artist.text = nil;
        return;
    }
    // The title and artist as the player shows them, simplified or translated (PlayerTitle.x).
    NSString *artist = nil, *uri = SGURIString(state.track.URI);
    NSString *track = [uri hasPrefix:@"spotify:track:"] ? [uri substringFromIndex:@"spotify:track:".length] : nil;
    NSString *credits = SGTrackArtists(state.track, state.track.metadata);
    NSNumber *titleInk = SGTrackColorRGB(SGTrackColorTitle, uri, state.track.metadata[@"album_uri"]);
    NSNumber *artistInk = SGTrackColorRGB(SGTrackColorArtist, uri, state.track.metadata[@"album_uri"]);
    _title.textColor = titleInk ? SGColorRGB(titleInk.integerValue) : UIColor.whiteColor;
    _artist.textColor = artistInk ? SGColorRGB(artistInk.integerValue) : SGRPlayerArtistColor(_field);
    _title.text = SGRShownTitle(track, state.track.trackTitle, credits, &artist);
    _artist.text = artist.length ? artist : state.track.metadata[@"album_title"];
    _artist.isAccessibilityElement = _artist.text.length > 0;
}
- (void)translatedTitleChanged:(NSNotification *)note {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    NSString *track = [uri hasPrefix:@"spotify:track:"] ? [uri substringFromIndex:@"spotify:track:".length] : nil;
    if (track && [note.object isEqual:track]) [self updateTitleForState:state];
}
- (void)titleSettingsChanged:(NSNotification *)note { [self updateTitleForState:SGPlayerState()]; }

- (void)voiceChanged:(NSNotification *)note {
    [self syncArtworkAnimated:YES];
    [self playerStateDidChange:SGPlayerState()];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    _refuse.hidden = !state || !SGVitrineDJCanRefuse();
    [self syncActivity];
    if (!state) {
        [self updateActions:nil];
        _uri = nil;
        [self syncArtworkAnimated:NO];
        return;
    }
    [self updateTitleForState:state];
    [self.view setNeedsLayout];
    NSString *uri = SGURIString(state.track.URI);
    if (![uri isEqualToString:_uri]) {
        _uri = uri;
        [_title scrollAgain];
        _skipFirst = NO;
        [_scrubber cancelTrackingWithEvent:nil];
        [_scrubber forgetSeek];
        if (_leaving) [self textBackFrom:-_leaving];
        [self syncArtworkAnimated:YES];
        [self readButtonsLater];
    }
    // A state report may beat the lyrics watcher's new grace period. Let its verdict retire the lines.
    if (SGPlayerVoice() || !SGRPlayerLyricsOpen() || SGRPlayerLyricsAvailable()) [self showLyrics];
    [_play.glyph setSymbol:state.isPaused ? @"play.fill" : @"pause.fill" animated:YES];
    _title.paused = _artist.paused = state.isPaused;
    _play.accessibilityLabel = _play.largeContentTitle = state.isPaused ? SGL(@"settings.player.landscape.play", @"Play") : SGL(@"settings.player.landscape.pause", @"Pause");
    BOOL episode = [uri hasPrefix:@"spotify:episode:"];
    if (episode != _episode) {
        _episode = episode;
        [self showJump:_previous symbol:episode ? @"gobackward.15" : @"backward.fill" label:episode ? SGL(@"podcast.back", @"Back 15 seconds") : SGL(@"settings.gestures.action.previous", @"Previous track")];
        [self showJump:_next symbol:episode ? @"goforward.15" : @"forward.fill" label:episode ? SGL(@"podcast.forward", @"Forward 15 seconds") : SGL(@"settings.gestures.action.next", @"Next track")];
    }
    _scrubber.userInteractionEnabled = !SGPlayerVoice() && ![uri hasPrefix:@"spotify:ad:"];
    [self holdField];
    [self showModes];
    [self readAdd];
    // A pause brings the buttons back and keeps them; playing again, from here or anywhere, starts the clock.
    if (state.isPaused) [self wake];
    else if (!_rest && !_alone) [self restartRest];
    [self runProgress];
}

// Every report: a seek, repeat, and playback moved to another device, which the change above says nothing of.
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (![self restHostActive]) return;
    [self showProgress];
    [self showModes];
    [self showRoute];
}

- (void)showJump:(SGRGlyphButton *)button symbol:(NSString *)symbol label:(NSString *)label {
    button.glyph.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:_episode ? kJumpSize : kSkipSize];
    [button.glyph setSymbol:symbol animated:NO];
    button.accessibilityLabel = button.largeContentTitle = label;
    [button setNeedsLayout];
}

// Shuffle and repeat are there where Spotify's own are, and under the switches that hide those.
- (void)showModes {
    [self updateActions:SGPlayerState()];
    if ([self linesOverControls]) {
        _shuffle.hidden = _repeat.hidden = YES;
        return;
    }
    SPTPlayerOptions *options = SGPlayerState().options;
    [self showMode:_shuffle on:options.shufflingContext symbol:@"shuffle"
              from:SGHidden(SGRKeyPlayerHideShuffle) ? nil : shuffleControl()];
    [self showMode:_repeat on:options.repeatingContext || options.repeatingTrack symbol:options.repeatingTrack ? @"repeat.1" : @"repeat"
              from:SGHidden(SGRKeyPlayerHideRepeat) ? nil : repeatControl()];
}

- (void)showMode:(SGRGlyphButton *)button on:(BOOL)on symbol:(NSString *)symbol from:(UIControl *)control {
    button.hidden = !control;
    if (!control) return;
    if (button.enabled != control.enabled) button.enabled = control.enabled;
    [button.glyph setSymbol:symbol animated:YES];
    UIColor *color = on ? SGRPlayerLitColor() : SGRSecondary();
    if (![button.glyph.tintColor isEqual:color]) button.glyph.tintColor = color;
    // Spotify's words for the state it is in ("Shuffle", "Smart Shuffle"), in the app's language.
    if (control.accessibilityLabel.length) button.accessibilityLabel = control.accessibilityLabel;
    button.accessibilityValue = control.accessibilityValue;
    button.selected = on;
}

// The add button shows what Spotify's shows. Its view changes a while after the track does or a tap, and says nothing
// of it, so it is read again then.
- (void)readAdd {
    UIControl *add = addControl();
    if (_add.hidden != !add) {
        _add.hidden = !add;
        [self.view setNeedsLayout];
    }
    if (!add) return;
    BOOL saved = add.selected;
    if (_add.enabled != add.enabled) {
        BOOL faded = _add.alpha == 0;
        _add.enabled = add.enabled;
        if (faded) _add.alpha = 0;
    }
    _add.selected = saved;
    SGRAddGlyph glyph = SGRPlayerAddGlyph(saved, add.enabled);
    _add.glyph.preferredSymbolConfiguration = SGRAddConfiguration(glyph, SGRPlayerAddSize, SGRPlayerAddStyleChosen() != SGRPlayerAddStyleOff);
    [_add.glyph setSymbol:SGRAddSymbol(glyph, saved) animated:YES];
    _add.glyph.tintColor = saved ? SGRPlayerLitColor() : SGRPrimary();
    if (add.accessibilityLabel.length) _add.accessibilityLabel = add.accessibilityLabel;
}

- (void)readButtonsLater {
    [self readAdd];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    // Shuffle and repeat too: a player opened from an app on its side has Spotify's own only then, and a paused song reports nothing.
    for (NSNumber *delay in @[@0.4, @1.2, @2.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.doubleValue * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (![weakSelf restHostActive]) return;
            [weakSelf readAdd];
            [weakSelf showModes];
        });
    }
}

- (void)showRoute {
    SGRPlayerShowRoute(_route.glyph);
    [_route setNeedsLayout];
    NSString *name = SGRPlayerRouteName();
    _routeName.text = name;
    _route.accessibilityValue = name;
}

#pragma mark - progress

- (BOOL)progressShown {
    return !_closing && !_scrubber.hidden && (!_mixerOpen || (_scrubber.superview != _controls && _scrubber.alpha > 0));
}

- (void)showProgress {
    if (![self progressShown]) return;
    SPTPlayerState *state = SGPlayerVoice() ? nil : SGPlayerState();
    [_scrubber showPosition:state.isPaused ? state.positionAsOfTimestamp : state.position duration:state.duration];
}

- (void)stopProgress {
    [_progress invalidate];
    _progress = nil;
}

// Only while the bar is there to be seen and the song moves it.
- (void)runProgress {
    [self showProgress];
    BOOL run = !_alone && [self progressShown] && _visible && self.view.window && !SGPlayerState().isPaused && [self restHostActive];
    if (run == (_progress != nil)) return;
    [self stopProgress];
    if (!run) return;
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _progress = [NSTimer timerWithTimeInterval:kProgressTick repeats:YES block:^(NSTimer *timer) { [weakSelf showProgress]; }];
    _progress.tolerance = kProgressTick / 10;
    [NSRunLoop.mainRunLoop addTimer:_progress forMode:NSRunLoopCommonModes];
}

- (void)updateClock {
    NSString *time = [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
    if ([_clock.text isEqual:time]) return;
    _clock.text = time;
    [self.view setNeedsLayout];
}

- (void)syncActivity {
    SPTPlayerState *state = SGPlayerState();
    UIWindow *window = self.viewIfLoaded.window;
    BOOL active = _visible && window && window == sg_window && !window.hidden && [self restHostActive] &&
        window.windowScene && window.windowScene.activationState == UISceneActivationStateForegroundActive;
    BOOL playing = active && state.isPlaying && !state.isPaused;
    SGRLyricsHoldAwake(self, playing && _awake);
    [self updateMarquee];
    [self updateLine];
    _cd.playbackVisible = playing;
    [self runProgress];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    if (!active || _clock.hidden) {
        [_clockTimer invalidate];
        _clockTimer = nil;
    } else if (!_clockTimer) {
        [self updateClock];
        _clockTimer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
            [weakSelf updateClock];
        }];
    }
}

#pragma mark - controls

// These buttons carry no identifier of Spotify's for ControlHaptics.x to know them by, so they play their own tap. The
// ones that fire a button of Spotify's leave it to that one.
- (void)togglePlay {
    [self restartRest];
    BOOL paused = SGPlayerState().isPaused;
    SGPlayFeedback(paused ? SGFeedbackPlay : SGFeedbackPause);
    // At the touch: the state that says so arrives a beat later.
    [_play.glyph setSymbol:paused ? @"pause.fill" : @"play.fill" animated:YES];
    if (paused) [player() resume:nil];
    else [player() pause:nil];
}

- (void)skip:(NSInteger)way {
    [self restartRest];
    SGPlayFeedback(SGFeedbackSkip);
    [_scrubber forgetSeek];
    if (_episode) SGKaraokeSeek(MIN(SGKaraokePositionMs() + way * kJump * 1000, SGPlayerState().duration * 1000));
    else [self changeTrack:way];
}

- (void)changeTrack:(NSInteger)way {
    if (way < 0) [player() skipToPreviousTrackWithOptions:nil];
    else [player() skipToNextTrackWithOptions:nil];
}

// Spotify's own tap on the upright player's title or artist, under this screen: the page it opens closes the player, as the
// ⋯ menu's Go to album does. An artist without a tap of its own opens what the title does.
- (void)headTapped:(UITapGestureRecognizer *)tap {
    UIView *title = SGRFindByIdentifier(SGRPlayerSpotifyView(), @"now-playing-title-label", &kTitleKey);
    UIView *artist = SGRFindByIdentifier(SGRPlayerSpotifyView(), @"now-playing-subtitle-label", &kArtistKey);
    BOOL onArtist = [tap locationInView:_text].y >= CGRectGetMinY(_artist.frame);
    BOOL opened = (onArtist && fireTapRecognizers(artist)) || fireTapRecognizers(title);
    if (!opened) SGLog(@"redesign player: landscape, the upright title takes no tap");
}

// The text follows the finger and goes past kSkipDrag; the new song's comes in from the other side. When there is none (an ad,
// a song that only starts over) the text goes back the way it went. Reduce Motion has it fade in its place.
- (void)headSwiped:(UIPanGestureRecognizer *)pan {
    CGFloat moved = [pan translationInView:_head].x, speed = [pan velocityInView:_head].x, x = _slidFrom + moved;
    BOOL still = SGRReduceMotion();
    UIView *text = _text;
    if (pan.state == UIGestureRecognizerStateBegan) {
        // From where the slide before has got to.
        _slidFrom = still ? 0 : text.layer.presentationLayer.affineTransform.tx;
        _leaving = 0;
        _slide++;
        _sliding = YES;
        [self updateMarquee];
        [text.layer removeAllAnimations];
        text.transform = CGAffineTransformMakeTranslation(_slidFrom, 0);
        text.alpha = 1;
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        if (still) return;
        text.transform = CGAffineTransformMakeTranslation(x, 0);
        text.alpha = 1 - 0.6 * MIN(1, fabs(x) / kSkipDrag / 2);
    } else if (pan.state == UIGestureRecognizerStateEnded && moved * speed >= 0 && (fabs(moved) > kSkipDrag || fabs(speed) > kSkipSpeed)) {
        // Far enough, or fast enough the way it went.
        CGFloat side = moved < 0 ? -1 : 1;
        NSUInteger slide = _slide;
        _leaving = side;
        SGRAnimate(SGRMotionExit, ^{
            if (!still) text.transform = CGAffineTransformMakeTranslation(x + side * kSkipSlide, 0);
            text.alpha = 0;
        }, nil);
        SGPlayFeedback(SGFeedbackSkip);
        [self changeTrack:(side < 0) != SGRRightToLeft(self.view) ? 1 : -1];
        __weak SGRLandscapeLyricsController *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSkipWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGRLandscapeLyricsController *screen = weakSelf;
            if (screen && screen->_slide == slide && screen->_leaving) [screen textBackFrom:side];
        });
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        [self settleText];
    }
}

- (void)settleText {
    NSUInteger slide = _slide;
    SGRAnimate(SGRReduceMotion() ? SGRMotionFade : SGRMotionLayout, ^{
        self->_text.transform = CGAffineTransformIdentity;
        self->_text.alpha = 1;
    }, ^(BOOL finished) {
        if (self->_slide != slide) return;
        self->_sliding = NO;
        [self updateMarquee];
    });
}

- (void)textBackFrom:(CGFloat)side {
    _leaving = 0;
    UIView *text = _text;
    [text.layer removeAllAnimations];
    text.alpha = 0;
    text.transform = SGRReduceMotion() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(side * kSkipSlide, 0);
    [self settleText];
}

- (void)performAction:(UIButton *)button {
    [self restartRest];
    self.sheetDeadline = 0;
    switch ((SGRLandscapeAction)button.tag) {
        case SGRLandscapeQueue: [self showQueue:!_queueMode]; break;
        case SGRLandscapeSave: {
            UIControl *save = SGRPlayerSaveControl();
            if (!save.enabled) return;
            self.sheetDeadline = CACurrentMediaTime() + kPlayerSheetWait;
            SGRFireControl(save);
            if (!_closing) [self updateActions:SGPlayerState()];
            break;
        }
        case SGRLandscapeShuffle: SGRPlayerToggleShuffle(); break;
        case SGRLandscapeRepeat: SGPlayerAdvanceRepeat(SGPlayer(), SGPlayerState().options); break;
        case SGRLandscapeNone: break;
    }
}

- (void)rotationButtonChanged {
    _close.hidden = SGHidden(SGRKeyPlayerHideLyricsRotate);
}

- (void)turnBack {
    sg_shut = spotifyTurns() || UIDevice.currentDevice.orientation != UIDeviceOrientationPortrait;
    SGRPlayerShowLandscape(NO);
}

// VoiceOver's two-finger scrub.
- (BOOL)accessibilityPerformEscape {
    [self turnBack];
    return YES;
}

// A swipe down closes the player onto an app on its side: Spotify's own arrow, under this screen, which goes once the player
// has (followPlayer).
- (void)draggedDown:(UIPanGestureRecognizer *)pan {
    if (pan.state != UIGestureRecognizerStateEnded || [pan velocityInView:self.view].y < 0) return;
    if ([pan translationInView:self.view].y > kCloseDrag) [closeControl() sendActionsForControlEvents:UIControlEventTouchUpInside];
}

#pragma mark - the lyrics

// The lyrics or the controls on the column, as the portrait player has them open or not: one crossfade, the title and
// its buttons moving to their row in it.
- (void)showLyrics {
    if (_closing) return;
    BOOL lines = !SGPlayerVoice() && (SGRPlayerLyricsOpen() ? !SGRPlayerLyricsNone() :
        !_skipFirst && _lyricsFirst && SGRPlayerLyricsAvailable() && SGKaraokeLinesForTrack(SGKaraokePlayingTrack()).count);
    if (lines == _lines) return;
    _lines = lines;
    SGRSyncLyricsBackground();
    if (SGRActiveLyricsBackground() == SGRLyricsBackgroundAnimated) SGRPlayerMotionFieldLaidOut();
    _alone = NO;
    [_title scrollAgain];
    [self updateMarquee];
    _wake.enabled = NO;
    _hide.enabled = YES;
    UIView *view = self.view, *stage = _stage;
    [self updateBar];
    if (lines) {
        if (!_lyrics) [self makeLyrics];
        _lyrics.renderingSuspended = _mixerOpen;
        // Out of the window while they are away, so their display link stops with them.
        [view insertSubview:stage aboveSubview:_controls];
        // In its place before it fades in, or it would grow into it.
        [UIView performWithoutAnimation:^{ [self placeStage]; }];
    }
    [self runProgress];
    [self showModes];
    void (^change)(void) = ^{
        stage.alpha = lines && !_queueMode && !self->_mixerOpen ? 1 : 0;
        [self showButtons:YES];
        [view setNeedsLayout];
        [view layoutIfNeeded];
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        if (!self->_lines) [stage removeFromSuperview];
    };
    if (view.window) SGRAnimateLayout(view, change, done);
    else {
        change();
        done(YES);
    }
    [self restartRest];
    SGLog(@"redesign player: landscape %@", lines ? @"with the lyrics" : @"with the controls");
}

// Own layer: the portrait player's Music queue page in the column, as m1's landscape has it: the head row
// stays, the page takes the lines'/controls' place, and the footer's queue glyph marks itself active the
// portrait way (SGRPlayerMarkQueueGlyph, through SGRPlayerQueueShown).
- (BOOL)queueShown { return _queueMode; }

- (void)showQueue:(BOOL)on {
    if (on == _queueMode) return;
    if (on && _mixerOpen) [self setMixerOpen:NO];   // own layer: queue and mixer share the right column
    _queueMode = on;
    if (_alone) [self setAlone:NO];
    UIView *view = self.view;
    if (on && !_queuePage) {
        _queuePage = SGRPlayerQueuePage();
        SGRPlayerQueuePageConfigure(_queuePage, 0, nil);
        [self addChildViewController:_queuePage];
        _queuePage.view.alpha = 0;
        [view insertSubview:_queuePage.view aboveSubview:_controls];
        [_queuePage didMoveToParentViewController:self];
    }
    if (on) {
        [view insertSubview:_queuePage.view aboveSubview:_controls];
        [UIView performWithoutAnimation:^{ [view setNeedsLayout]; [view layoutIfNeeded]; }];
    }
    [self updateBar];
    void (^change)(void) = ^{
        self->_queuePage.view.alpha = on ? 1 : 0;
        self->_stage.alpha = !on && self->_lines ? 1 : 0;
        [self showButtons:YES];
        [view setNeedsLayout];
        [view layoutIfNeeded];
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        if (!self->_queueMode) [self->_queuePage.view removeFromSuperview];
        SGRPlayerQueueVisibilityChanged(self->_queuePage);
    };
    if (view.window) SGRAnimateLayout(view, change, done);
    else {
        change();
        done(YES);
    }
    SGRPlayerQueueVisibilityChanged(_queuePage);
    SGRPlayerMarkQueueGlyph();
    [self restartRest];
    SGLog(@"redesign player: landscape %@", on ? @"with the queue" : @"without the queue");
}

- (void)makeLyrics {
    _lyrics = [[SGRKaraokeView alloc] initWithFrame:_stage.bounds];
    _lyrics.sizePlace = SGRLyricsPlaceFullScreen;
#if SG_CLOVER
    _lyrics.shaderCanvas = _field;
#endif
    // The mic stays at rest by the Keep the mic setting, or while Sing is on, as in the portrait player
    // (showButtons sets it each time the controls go or return).
    _lyrics.keepsSing = SGFlag(SGRKeyLyricsKeepMic, YES) || SGSingCurrentState() >= SGSingStateWaiting;
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _lyrics.browsingBegan = ^{
        SGRLandscapeLyricsController *screen = weakSelf;
        if (screen && !screen->_tapOnly) [screen rest];
    };
    _lyrics.browsingFlicked = ^(CGFloat velocity) { if (velocity < 0) [weakSelf wake]; };
    _lyrics.tapYieldsToHost = ^BOOL(UITouch *touch) {
        SGRLandscapeLyricsController *screen = weakSelf;
        return screen && screen->_alone && screen->_tapOnly;
    };
    [_stage addSubview:_lyrics];
}

- (void)updateMixerButton {
    // Own layer: Sing may have turned off while the lines rest; the mic follows it without waking.
    if (_alone) SGRAnimate(SGRMotionFade, ^{ [self showButtons:NO]; }, nil);
    if (!_mixerButton) return;
    BOOL active = _mixerOpen || SGSingRuns();
    _mixerButton.selected = _mixerOpen;
    _mixerButton.glyph.tintColor = active ? SGRPlayerLitColor() : SGRSecondary();
}

- (void)toggleMixer {
    [self setMixerOpen:!_mixerOpen];
}

- (void)setMixerOpen:(BOOL)open {
    if (_closing || open == _mixerOpen) return;
    if (open && _queueMode) [self showQueue:NO];   // own layer: queue and mixer share the right column
    _mixerOpen = open;
    if (_lines) _lyrics.renderingSuspended = open;
    [self updateLine];
    [self runProgress];
    [self updateMixerButton];
    if (open) {
        if (!_mixerHost) {
            _mixerHost = [UIView new];
            _mixerHost.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.65];
            _mixerHost.layer.cornerRadius = 18;
            _mixerHost.layer.cornerCurve = kCACornerCurveContinuous;
            _mixerHost.layer.borderWidth = 0.5;
            _mixerHost.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
            _mixerHost.clipsToBounds = YES;
            _mixerHost.alpha = 0;
            _mixerPanel = [SGRPlayerSingStagePanelView new];
            _mixerPanel.landscapeColumn = YES;
            [_mixerHost addSubview:_mixerPanel];
        }
        [self setAlone:NO];
        [self.view insertSubview:_mixerHost aboveSubview:_controls];
        [UIView performWithoutAnimation:^{ [self placeStage]; }];
        [_mixerPanel refresh];
    } else {
        [_mixerPanel teardown];
    }
    UIView *view = self.view;
    UIView *host = _mixerHost;
    void (^change)(void) = ^{
        host.alpha = open ? 1 : 0;
        self->_stage.alpha = !open && self->_lines ? 1 : 0;
        [self showButtons:YES];
        [view setNeedsLayout];
        [view layoutIfNeeded];
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        if (!self->_mixerOpen) [host removeFromSuperview];
    };
    if (view.window) SGRAnimateLayout(view, change, done);
    else {
        change();
        done(YES);
    }
    [self restartRest];
}

- (void)showButtons:(BOOL)shown {
    // Keeping the title (Player.h), the title and the artist stay over the lines.
    // Own layer: the add button and the menu stay up while the lines rest.
    _add.alpha = _more.alpha = 1;
    NSMutableArray<UIView *> *fading = [@[_refuse, _footShade, _lyricsButton, _route, _routeName, _queue, _close] mutableCopy];
    if (!_mixerOpen) [fading addObjectsFromArray:@[_scrubber, _chorus]];
    if (_mixerButton) [fading addObject:_mixerButton];
    [fading addObjectsFromArray:_actions];
    _controls.alpha = shown && !_mixerOpen && ![self linesOverControls] && !_queueMode ? 1 : 0;
    _transport.alpha = shown || ![self linesOverControls] ? 1 : 0;
    // The volume row after what it stands in: as it comes back it has iOS look for a volume in sight (PlayerVolume.m).
    _volume.alpha = _controls.alpha;
    if (SGRLyricsHideMode() != SGRLyricsHideControls) [fading addObject:_head];
    for (UIView *view in fading) view.alpha = shown ? 1 : 0;
    // SGRGlyphButton owns the disabled dimming, not the controls' fade.
    if (shown && !_add.enabled) _add.enabled = NO;
    if (shown && !_lyricsButton.enabled) _lyricsButton.enabled = NO;
    // Own layer: the mic follows Keep the mic here as in the portrait lyrics -- kept at rest while the
    // setting is on, hiding with the controls while it is off, and staying either way while Sing is on.
    _lyrics.keepsSing = SGFlag(SGRKeyLyricsKeepMic, YES) || SGSingCurrentState() >= SGSingStateWaiting;
    _lyrics.extrasHidden = !shown;
}

- (void)setAlone:(BOOL)alone {
    if (alone == _alone || (alone && (_queueMode || _mixerOpen || _sides.two || (!_lines && !_tapOnly) || SGKeepsControlsUp()))) return;
    _alone = alone;
    if (!alone && _head.alpha == 0) [_title scrollAgain];
    [self updateMarquee];
    _wake.enabled = alone;
    _hide.enabled = !alone;
    [self updateLine];
    [self runProgress];
    // Back at a touch, away on their own time, each from where the other had got to, as in the portrait player.
    SGRAnimate(alone ? SGRMotionFade : SGRMotionRespond, ^{ [self showButtons:!alone]; }, nil);
    SGRAnimateLayout(_stage, ^{
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    }, nil);
    [self restartRest];
}

- (void)rest {
    if (!_mixerOpen && !self.presentedViewController && !SGPlayerState().isPaused) [self setAlone:YES];
}

- (void)wake {
    [self setAlone:NO];
    [self restartRest];
}

- (void)restartRest {
    [_rest invalidate];
    _rest = nil;
    if (_mixerOpen || _tapOnly || ![self restHostActive] || ![self linesOverControls] || _alone || _touching || SGRLyricsHideMode() == SGRLyricsHideOff || SGPlayerState().isPaused || SGKeepsControlsUp()) return;
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _rest = [NSTimer scheduledTimerWithTimeInterval:kLandscapeRest repeats:NO block:^(NSTimer *timer) {
        SGRLandscapeLyricsController *screen = weakSelf;
        if (!screen || ![screen restHostActive]) return;
        // A menu or a sheet over the lines keeps the buttons up, and so does Sing getting ready: the clock runs again.
        if (SGSingCurrentState() != SGSingStatePreparing) [screen rest];
        if (!screen->_alone) [screen restartRest];
    }];
}

// From the window, of every touch on the screen.
- (void)touching:(BOOL)touching {
    if (touching == _touching) return;
    _touching = touching;
    if (touching) {
        SGRPlayerLyricsStayAway();
        if (SGPlayerVoice()) _skipFirst = YES;
    }
    if (!_alone) [self restartRest];
}

// The swipe down and the title's across. Across elsewhere, a finger is on the progress bar or the volume.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (![recognizer isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    CGPoint velocity = [(UIPanGestureRecognizer *)recognizer velocityInView:self.view];
    return recognizer.view == _head ? fabs(velocity.x) > fabs(velocity.y) : velocity.y > fabs(velocity.x);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return recognizer == _wake;
}

- (BOOL)restHostActive {
    if (_closing || _inactive || _sceneBackgrounded || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    UIWindow *window = self.viewIfLoaded.window;
    id scene = [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
    return !([scene respondsToSelector:@selector(activationState)] &&
             [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground);
}

- (void)restActivity:(NSNotification *)note {
    NSString *name = note.name;
    if ([name isEqual:UISceneDidEnterBackgroundNotification] || [name isEqual:UISceneWillDeactivateNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        UIWindow *window = self.viewIfLoaded.window;
        id scene = [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
        if (!scene || note.object != scene) return;
        _sceneBackgrounded = ![name isEqual:UISceneDidActivateNotification];
    } else {
        _inactive = ![name isEqual:UIApplicationDidBecomeActiveNotification];
    }
    if (![self restHostActive]) [self setAlone:NO];
    [self syncActivity];
    [self restartRest];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (_mixerOpen && _mixerHost && [touch.view isDescendantOfView:_mixerHost]) return NO;
    // Over the lines alone a touch on the title only brings the buttons back.
    if (recognizer.view == _head) return !_alone;
    // The swipe down: on the lines a finger scrolls.
    if (recognizer != _wake && recognizer != _hide) return ![touch.view isDescendantOfView:_stage] && ![touch.view isDescendantOfView:_queuePage.view];
    for (UIView *view = touch.view; view; view = view.superview) {
        if ([view isKindOfClass:UIControl.class] || view == _volume || view == _line || view == _queuePage.view || (recognizer == _hide && view == _head)) return NO;
        if (view == _lyrics) return recognizer == _wake && (_tapOnly || _lyrics.untimed);
    }
    return YES;
}

@end

@interface SGRLandscapeWindow : UIWindow <SGLyricsPiPOverlay>
@property (nonatomic, weak) UIWindow *lyricsPiPWindow;
@end

@implementation SGRLandscapeWindow
- (void)sendEvent:(UIEvent *)event {
    [super sendEvent:event];
    if (event.type != UIEventTypeTouches || self != sg_window) return;
    BOOL touching = NO;
    for (UITouch *touch in [event touchesForWindow:self]) {
        if (touch.phase == UITouchPhaseBegan) ((SGRLandscapeLyricsController *)self.rootViewController).sheetDeadline = 0;
        if (touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled) touching = YES;
    }
    [(SGRLandscapeLyricsController *)self.rootViewController touching:touching];
}
@end

#pragma mark - turning

static void answerForOrientations(void) {
    static dispatch_once_t once;
    if (SGRAppTurns()) return;   // every window may turn by then
    dispatch_once(&once, ^{
        SGRAnswerOrientations(^UIInterfaceOrientationMask(UIWindow *window) { return SGRIsLandscapePlayer(window) ? UIInterfaceOrientationMaskLandscape : 0; });
    });
}

// A landscape window still clear when no turn is coming to fade it in.
static void reveal(UIWindow *window) {
    if (window && window == sg_window && window.alpha < 1)
        SGRAnimate(SGRMotionFade, ^{ window.alpha = 1; }, ^(BOOL finished) { finishReveal(window, finished); });
}

// Over an app on its side the screen comes up in front of a picture of it: Spotify's window turns upright for its player at
// once, which would show through the fade.
static void riseOverApp(UIWindow *window, UIWindowScene *scene) {
    UIView *picture = [scene.screen snapshotViewAfterScreenUpdates:NO], *screen = window.rootViewController.view;
    [window insertSubview:picture atIndex:0];
    window.alpha = 1;
    screen.alpha = 0;
    SGRAnimate(SGRMotionFade, ^{ screen.alpha = 1; }, ^(BOOL finished) {
        [picture removeFromSuperview];
        finishReveal(window, finished);
    });
}

static void requestOrientations(UIWindowScene *scene, UIInterfaceOrientationMask mask) {
    __weak UIWindow *window = sg_window;
    UIWindowSceneGeometryPreferencesIOS *preferences = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:mask];
    [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError *error) {
        SGLog(@"redesign player: the scene did not turn: %@", SGErrorCode(error));
        if (mask != UIInterfaceOrientationMaskLandscape) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIWindow *requested = window;
            if (!requested || requested != sg_window || requested.windowScene != scene) return;
            if (UIInterfaceOrientationIsLandscape(scene.interfaceOrientation) &&
                [(SGRLandscapeLyricsController *)requested.rootViewController hasLandscapeLayout])
                reveal(requested);
            else {
                sg_shut = YES;
                SGRPlayerShowLandscape(NO);
            }
        });
    }];
}

static SGRLandscapeLyricsController *shownScreen(void) {
    return (SGRLandscapeLyricsController *)sg_window.rootViewController;
}

BOOL SGRPlayerLandscapeQueueShown(void) {
    return [shownScreen() queueShown];
}

SGRArtworkField *SGRLandscapeLyricsField(void) {
    return [shownScreen() lyricsField];
}

BOOL SGRLandscapeCoverUsesClip(void) {
    return [shownScreen() coverUsesClip];
}

void SGRPlayerLandscapeLinesChanged(void) {
    [shownScreen() showLyrics];
    if (SGRPlayerLyricLineOn()) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerLyricLineDidChangeNotification object:nil];
    }
    if (spotifyTurns() && !SGRPlayerLyricsOpen()) sg_shut = NO;
    followPlayer();
}

void SGRPlayerLandscapeVideoChanged(void) {
    followPlayer();
}

void SGRPlayerLandscapeBackgroundChanged(void) {
    [shownScreen() holdField];
}

static UIWindow *giveKeyBack(UIWindowScene *scene, UIWindow *from) {
    for (UIWindow *other in scene.windows) {
        if (other == from || other.hidden || other.windowLevel != UIWindowLevelNormal) continue;
        [other makeKeyWindow];
        return other;
    }
    return nil;
}

void SGRPlayerLandscapeCoverStyleChanged(void) {
    UIView *screen = sg_window.rootViewController.viewIfLoaded;
    [screen setNeedsLayout];
    [screen layoutIfNeeded];
}

// The window of the player on screen; nil while it is closed, or opening or closing.
static UIWindow *playerWindow(void) {
    UIWindow *window = sg_player.viewIfLoaded.window;
    // An interactive gesture can outlive the shared animation-duration estimate.
    if (SGRAppTurns() && SGPlayerIsOpen()) return window ?: SGRPlayerSpotifyView().window ?: SGTopController().viewIfLoaded.window;
    return window && !sg_player.transitionCoordinator && !SGRPlayerIsTransitioning() ? window : nil;
}

void SGRPlayerShowLandscape(BOOL show) {
    BOOL nativeTurn = spotifyTurns();
    if (show && nativeTurn && !needsSeparateSides()) return;
    // The scene the screen went up in, or for a new one the player's, in front.
    UIWindow *player = show && !sg_window ? playerWindow() : nil;
    UIWindowScene *scene = sg_window.windowScene ?: player.windowScene;
    if (show && !scene) return;
    if (show && !sg_window) {
        if (scene.activationState != UISceneActivationStateForegroundActive) return;
        if (!nativeTurn) answerForOrientations();
        SGRLandscapeWindow *overlay = [[SGRLandscapeWindow alloc] initWithWindowScene:scene];
        overlay.lyricsPiPWindow = player;
        overlay.windowLevel = UIWindowLevelNormal + 1;
        sg_window = overlay;
        // The window is the mod's own, so what it presents (Sing's alerts, a line's meanings) is dark too.
        sg_window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        sg_window.alpha = 0;
        sg_window.rootViewController = [SGRLandscapeLyricsController new];
        [overlay.rootViewController loadViewIfNeeded];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
        if (overlay != sg_window) return;
        [overlay makeKeyAndVisible];
        if (overlay != sg_window) return;
        if (nativeTurn) {
            reveal(sg_window);
            return;
        }
        requestOrientations(scene, UIInterfaceOrientationMaskLandscape);
        if (UIInterfaceOrientationIsLandscape(scene.interfaceOrientation)) {
            if (SGRAppTurns()) riseOverApp(sg_window, scene);
            else reveal(sg_window);
        }
        SGLog(@"redesign player: turned sideways");
    } else if (!show && sg_window) {
        UIWindow *window = sg_window;
        BOOL revealed = window.alpha > 0;
        sg_window = nil;
        SGRSyncLyricsBackground();
        if (SGRActiveLyricsBackground() == SGRLyricsBackgroundAnimated) SGRPlayerMotionFieldLaidOut();
        sg_manual = sg_waitingForTilt = NO;
        syncOrientationWatch();
        [(SGRLandscapeLyricsController *)window.rootViewController beginClosing];
        sg_opaqueWindow = nil;
        // The portrait field and progress clocks are seen through the fade, and a scene that never turned has no
        // layout to wake them: they resume now, the landscape page only once its fade is done.
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
        SGRPlayerPreparePortraitLyricsForReveal();
        window.userInteractionEnabled = NO;
        // A sheet up over the lines (a line's meanings) goes with them, or it would be left on a hidden window.
        [window.rootViewController dismissViewControllerAnimated:NO completion:nil];
        [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
        if (scene && !nativeTurn) requestOrientations(scene, wayBack());
        // Spotify's window turns as it becomes key. Onto an app on its side that has to be under this one, not after it.
        if (closedOntoTurningApp()) {
            [giveKeyBack(scene, window) layoutIfNeeded];
            SGRAppPlaceUnderPlayer();
        }
        // Faded out as the scene turns back; the player is key again once it is gone, unless the screen
        // came back meanwhile.
        SGRAnimate(SGRMotionFade, ^{ window.alpha = 0; }, ^(BOOL finished) {
            [(SGRLandscapeLyricsController *)window.rootViewController retireLyrics];
            window.hidden = YES;
            // The screen goes with the window, and its lines' display link with it.
            window.rootViewController = nil;
            [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
            if (sg_window) return;
            giveKeyBack(scene, window);
            // The app's safe area follows only now, and UIKit moves an album by the difference.
            if (closedOntoTurningApp()) dispatch_async(dispatch_get_main_queue(), ^{ SGRAppPlaceUnderPlayer(); });
            // A refused geometry request must not immediately request the same turn again.
            if (revealed) followPlayer();
        });
        SGLog(@"redesign player: turned back");
    }
}
// The lyrics open as Landscape lyrics has it, or the player with them closed as Landscape player has it.
void SGRPlayerRotateLyrics(void) {
    if (sg_window || !SGRPlayerLyricsOpen() || SGCustomVideos().fullscreen) return;
    SGRPlayerShowLandscape(YES);
    if (!sg_window) return;
    sg_shut = NO;
    sg_manual = YES;
    sg_waitingForTilt = !UIDeviceOrientationIsLandscape(UIDevice.currentDevice.orientation);
    syncOrientationWatch();
}

// What the player shows has a place on the screen: a music video stays in Spotify's player, and an iPad's Spotify turns by
// itself, so there the screen is only the lyrics'.
static BOOL belongs(void) {
    if (SGCustomVideos().fullscreen) return NO;
    return spotifyTurns() ? needsSeparateSides() : SGRPlayerLyricsOpen() || !SGRPlayerVideoShowing();
}

// A phone lying flat or upside down keeps the app the way it was, and so its player.
static BOOL onItsSide(void) {
    UIDeviceOrientation orientation = UIDevice.currentDevice.orientation;
    if (UIDeviceOrientationIsLandscape(orientation)) return YES;
    if (!SGRAppTurns() || orientation == UIDeviceOrientationPortrait) return NO;
    return UIInterfaceOrientationIsLandscape(playerWindow().windowScene.interfaceOrientation);
}

// The screen goes with what it has no place for, and comes on a phone already on its side once the player is open and
// still with nothing over it.
static void followPlayer(void) {
    if (!sg_active) return;
    SGRLandscapeTurnMode turnMode = SGRLandscapeTurnModeNow();
    BOOL wantsTurn = turnMode == SGRLandscapeTurnPlayer || (SGRPlayerLyricsOpen() && turnMode == SGRLandscapeTurnLyrics);
    if (sg_window) {
        if (!belongs() || closedOntoTurningApp()) SGRPlayerShowLandscape(NO);
    } else if ((spotifyTurns() || (sg_generatingOrientation && onItsSide())) && !sg_shut && belongs() && SGPlayerIsOpen()
               && wantsTurn
               && (SGRAppTurns() || !SGRPlayerIsTransitioning()) && !SGRPlayerCoveredBySheet()) {
        SGRPlayerShowLandscape(YES);
    }
}

static void orientationChanged(BOOL active) {
    if (!active) return;
    if (spotifyTurns()) {
        followPlayer();
        return;
    }
    UIDeviceOrientation orientation = UIDevice.currentDevice.orientation;
    if (sg_generatingOrientation && onItsSide()) {
        sg_waitingForTilt = NO;
        followPlayer();
    } else if (orientation == UIDeviceOrientationPortrait && !sg_waitingForTilt) {
        sg_shut = NO;
        SGRPlayerShowLandscape(NO);
    }
}

static void syncOrientationWatch(void) {
    BOOL needed = !isPad() && sg_active && (sg_manual || SGRLandscapeTurnModeNow() != SGRLandscapeTurnNever);
    if (needed != sg_generatingOrientation) {
        sg_generatingOrientation = needed;
        if (needed) [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
        else [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
    }
}

// A sheet's page can have its URI before Spotify has loaded the content controller.
static BOOL sheetStaysSideways(UIViewController *page, BOOL requested) {
    if ([page isKindOfClass:NSClassFromString(@"Queue_ViewImpl.QueueViewController")] ||
        [page isKindOfClass:NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController")] ||
        [page isKindOfClass:NSClassFromString(@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController")]) return YES;
    NSString *uri = SGRPageURI(page, @"spt_pageURI") ?: SGRPageURI(page, @"URI");
    NSString *route = [uri componentsSeparatedByString:@"?"].firstObject;
    if ([route isEqual:@"spotify:now-playing:queue"] || [route isEqual:@"spotify:add-to-playlist"] ||
        [route hasPrefix:@"spotify:add-to-playlist:"]) return YES;
    for (UIViewController *child in page.childViewControllers) {
        BOOL loading = SGClassNamed(child.class, @"MusicAppPageHostingViewController") ||
                       SGClassNamed(child.class, @"LoadableTemplateViewController");
        if (sheetStaysSideways(child, requested && !uri && loading)) return YES;
    }
    return requested && !uri && !page.childViewControllers.count;
}

%hook UIViewController
- (void)presentViewController:(UIViewController *)presented animated:(BOOL)animated completion:(void (^)(void))completion {
    SGRLandscapeLyricsController *screen = shownScreen();
    if (screen && !spotifyTurns() && !screen.presentedViewController &&
        ([presented isKindOfClass:NSClassFromString(@"NavigationUI_SheetImpl.ContainerViewController")] ||
         [presented isKindOfClass:NSClassFromString(@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController")])) {
        UIViewController *source = self;
        while (!source.viewIfLoaded.window && source.parentViewController) source = source.parentViewController;
        UIWindow *from = source.viewIfLoaded.window;
        if (from.windowScene == sg_window.windowScene && (from == sg_window || from.windowLevel == UIWindowLevelNormal)) {
            // Spotify may not install the page until its presentation completion. Only the next
            // empty wrapper or loading host after a Queue, Save or Connect tap can stand in for a known page.
            BOOL requested = screen.sheetDeadline > CACurrentMediaTime();
            screen.sheetDeadline = 0;
            if (from != sg_window && sheetStaysSideways(presented, requested)) {
                [screen presentViewController:presented animated:animated completion:completion];
                return;
            }
        }
    }
    %orig;
    if (!sg_window || SGRSystemMenuHolds(presented)) return;
    // Where it came up, not where it was asked for: the ⋯ menu takes Spotify's sheet into an unseen window of its own.
    UIWindow *window = presented.presentingViewController.viewIfLoaded.window;
    // Own layer: not inside the presentation itself. Closing here dismissed this screen's own presented
    // controllers and handed the key back while UIKit was still presenting Spotify's sheet underneath,
    // which crashed. Queue, Save and Connect sheets are presented above and never reach this; other sheets
    // turn the player back once the presentation has settled. The window is captured so a landscape
    // reopened in between is not closed by this.
    if (window && window != sg_window && window.windowLevel == UIWindowLevelNormal) {
        UIWindow *closing = sg_window;
        dispatch_async(dispatch_get_main_queue(), ^{ if (sg_window == closing) SGRPlayerShowLandscape(NO); });
    }
}

// And went, by a swipe as well: a phone still on its side has the player back on its side.
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (!sg_window && self.isBeingDismissed && SGPlayerIsOpen()) dispatch_async(dispatch_get_main_queue(), ^{ followPlayer(); });
}
%end

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *player = (UIViewController *)self;
    if (player.viewIfLoaded.window && player != sg_dismissingPlayer) {
        sg_dismissingPlayer = nil;
        sg_player = player;
        if (isPad() || (spotifyTurns() && !sg_window && !sg_shut && needsSeparateSides())) followPlayer();
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    UIViewController *player = (UIViewController *)self;
    if (sg_player == player) {
        sg_player = nil;
        id<UIViewControllerTransitionCoordinator> coordinator = player.transitionCoordinator;
        if (coordinator.isInteractive) {
            sg_dismissingPlayer = player;
            __weak UIViewController *weakPlayer = player;
            BOOL registered = [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                BOOL cancelled = context.isCancelled;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIViewController *owner = weakPlayer;
                    if (!owner || sg_dismissingPlayer != owner) return;
                    sg_dismissingPlayer = nil;
                    if (!cancelled || !owner.viewIfLoaded.window) return;
                    sg_player = owner;
                    orientationChanged(sg_active);
                });
            }];
            if (!registered) sg_dismissingPlayer = nil;
        }
    }
    %orig;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!isPad() && UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return;
    %init;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = UIApplication.sharedApplication;
        sg_active = app && app.applicationState == UIApplicationStateActive;
        __block SGRLandscapeTurnMode turnMode = SGRLandscapeTurnModeNow();
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        NSOperationQueue *main = NSOperationQueue.mainQueue;
        for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                                           UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:main usingBlock:^(NSNotification *note) {
                sg_active = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
                syncOrientationWatch();
                orientationChanged(sg_active);
            }];
        }
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_block_t changed = ^{
                SGPrefsChanged();
                [(SGRLandscapeLyricsController *)sg_window.rootViewController landscapeSettingsChanged];
                SGRLandscapeTurnMode newMode = SGRLandscapeTurnModeNow();
                if (newMode == turnMode) return;
                turnMode = newMode;
                syncOrientationWatch();
                orientationChanged(sg_active);
                if (turnMode == SGRLandscapeTurnNever && !sg_manual && sg_window) SGRPlayerShowLandscape(NO);
            };
            if (NSThread.isMainThread) changed();
            else dispatch_async(dispatch_get_main_queue(), changed);
        }];
        [center addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:main
                                                    usingBlock:^(NSNotification *note) { orientationChanged(sg_active); }];
        [center addObserverForName:SGCustomVideoClosedNotification object:nil queue:main
                                                    usingBlock:^(NSNotification *note) { orientationChanged(sg_active); }];
        // A player opened on a phone already on its side turns once it is up.
        [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionEndedNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            if (closedOntoTurningApp()) sg_shut = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ followPlayer(); });
        }];
        // From an app on its side it comes up at once, over Spotify's opening of an upright player.
        if (SGRAppTurns()) [center addObserverForName:SGPlayerTransitionNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGPlayerIsOpen()) followPlayer();
        }];
        syncOrientationWatch();
        orientationChanged(sg_active);
    });
    SGRequireClasses(@[@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController"]);
}
