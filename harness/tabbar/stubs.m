// What the harness does not compile: the accent hook (SGRAccent.x), the repaint hook (SGRRepaint.x), the
// tab bar's composition (Navbar.x) and Mod Settings. Spotify's order of tabs stays as the mock has it.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGLog.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Navigation/StartPage.h"
#import "../shared/local-audio-open.m"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/SGLastTrack.h"
#import "Redesigned/Radio/RadioStream.h"
#import "Redesigned/Radio/RadioDirectory.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "../harness-fail.h"

SGAppFont SGAppFontDrawn(void) { return SGAppFontSystem; }

UIColor *sgHarnessAccent;
UIColor *SGRAccentColor(void) { return sgHarnessAccent; }
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"harness.artwork";
NSNotificationName const SGCurrentArtworkDidChange = @"harness.currentArtwork";
BOOL SGAlbumCoverShowsSelection(UIImageView *host, NSString *owner, NSString *album) { return NO; }
__weak UIView *sgr_nowPlayingRoot = nil;
NSHashTable<UIView *> *sgr_nowPlayingPainted = nil;
__weak UIView *sgr_lyricsPageRoot = nil;
__weak UIView *sgr_playlistRoot = nil;
__weak UIView *sgr_albumRoot = nil;
__weak UIView *sgr_artistRoot = nil;

__weak UIView *sgHarnessLitTab = nil;
NSUInteger sgHarnessTabBarRefreshes = 0;
BOOL sgHarnessTabBarRefreshedOffMain = NO;

#ifndef HARNESS_COMPOSED
BOOL SGRSystemTabBarOn(void) { return NO; }
void SGRUpdateSystemTabProminence(void) {}
NSArray *SGRSystemTabGroups(NSArray *visible) { return visible; }
UIImage *SGRSystemTabGlyph(NSString *title, BOOL active) { return nil; }
NSDictionary *SGRTabPresentation(UIView *source) { return nil; }
NSString *SGRLastStockID(UIView *source) { return nil; }
void SGRComposeTabBar(UIView *tabBar, NSMapTable *pass) {}
NSArray<UIView *> *SGRComposedTabItems(UIView *tabBar) { return nil; }

// With `split` among the launch words, Search is a split tab, which TabBar.x stands on a bar of its own;
// with `split2`, Create is one too; with `splitcreate`, Create alone.
BOOL SGRTabIsApart(UIView *item) {
    extern NSArray<NSString *> *SGHarnessTabArguments(void);
    NSArray<NSString *> *args = SGHarnessTabArguments();
    BOOL two = [args containsObject:@"split2"], create = [args containsObject:@"splitcreate"];
    if (![args containsObject:@"split"] && !two && !create) return NO;
    for (UIView *sub in item.subviews) {
        if (![sub isKindOfClass:UILabel.class]) continue;
        NSString *text = ((UILabel *)sub).text;
        if ([text isEqualToString:@"Search"] && !create) return YES;
        if ([text isEqualToString:@"Create"] && (two || create)) return YES;
    }
    return NO;
}
// The tab the `lit` launch word sets by hand.
UIView *SGRNavbarLitTab(void) { return sgHarnessLitTab; }
UIView *SGRNavbarConfirmedTab(void) { return sgHarnessLitTab; }
void SGRNavbarForgetTab(void) {
    if (sgHarnessLitTab) NSLog(@"[harness] the lit tab forgotten");
    sgHarnessLitTab = nil;
}
// Navbar.x's lays out the bar SGRComposeTabBar last composed, and the stub above composes none, so it lays out
// nothing here: what the Tab bar page changes reaches the bar only through TabBar.x's own path (`navsettings`). It
// counts its calls and notes one off the main thread, for `symbols`' list read off it.
void SGRRefreshTabBar(void) {
    if (!NSThread.isMainThread) sgHarnessTabBarRefreshedOffMain = YES;
    sgHarnessTabBarRefreshes++;
}

#endif

// How often a hold opened Mod Settings, for `symbols hold`.
NSUInteger sgHarnessModSettingsOpens = 0;
void SGOpenModSettings(UIView *source) { sgHarnessModSettingsOpens++; }
void SGPresentMusicRecognition(BOOL identifyNow) {}

// The double taps and holds (TapActions.x): only that they were performed.
void SGTapPerform(NSString *place, SGTapKind kind) { SGLog(@"taps: %@ on %@", kind == SGTapDouble ? @"double tap" : @"hold", place); }
NSString *sgHarnessHeldPlace;
void SGTapHeld(NSString *place) {
    sgHarnessHeldPlace = [place copy];
    SGTapPerform(place, SGTapHold);
}
NSString *sgHarnessSideSwipePlace;
void SGTapSwiped(NSString *place, SGTapKind kind) {
    if (kind == SGTapSwipeSide) sgHarnessSideSwipePlace = [place copy];
    SGTapPerform(place, kind);
}
void SGTapSpeak(UIView *view, NSString *place) {}
void SGTapActionsChanged(void) {}

@class SGRArtworkField;
__weak UIView *sgHarnessRadioField;
SGRArtworkField *SGRPlayerField(void) { return (id)sgHarnessRadioField; }
BOOL SGRPlayerIsVisible(void) { return sgHarnessRadioField.window != nil; }
CGFloat SGRPlayerCoverRadius(void) { return 12; }
UIFont *SGRPlayerTitleFont(UIContentSizeCategory largest) { return [UIFont boldSystemFontOfSize:22]; }
UIFont *SGRPlayerArtistFont(UIContentSizeCategory largest) { return [UIFont systemFontOfSize:17]; }
NSString *const SGRKeyPlayerShrinkOnPause = @"spotifyglass.redesign.player.shrinkOnPause";
// The Player page's cover size (PlayerArtwork.x), set by the radio check.
NSInteger sgHarnessCoverSize = 100;
NSInteger SGRPlayerCoverSize(void) { return sgHarnessCoverSize; }
// A volume row stand-in of the player's (PlayerVolume.m), so the radio screen lays out with it.
BOOL SGRPlayerVolumeOn(void) { return YES; }
UIView *SGRPlayerMakeVolumeRow(void) { return [UIView new]; }
void SGRPlayerInkVolumeRow(UIView *row, UIColor *ink, UIColor *empty, UIColor *glyphs) {}
@implementation SGRShadowPlate
@end
SGRStation *sgHarnessDiscoveredStation;
void SGRRadioDiscover(NSString *country, void (^receive)(NSArray<SGRStation *> *)) {
    NSArray *stations = SGRStations(SGRRadioAll);
    if (sgHarnessDiscoveredStation) stations = [stations arrayByAddingObject:sgHarnessDiscoveredStation];
    dispatch_async(dispatch_get_main_queue(), ^{ receive(stations); });
}
void (^sgHarnessRadioLogo)(NSData *);
void SGRRadioDownload(NSURL *url, void (^receive)(NSData *)) {
    if (![url.absoluteString isEqual:@"https://radio.example.org/logo.png"] || sgHarnessRadioLogo)
        HARNESS_FAIL(@"unexpected radio network access");
    sgHarnessRadioLogo = [receive copy];
}
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"SGRPlayerVisibilityDidChange";
static BOOL sgHarnessCovered;
void SGHarnessSetCovered(BOOL covered) {
    sgHarnessCovered = covered;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionEndedNotification object:nil];
}
CGRect SGRSettledPlayerRect(UIWindow *window) { return sgHarnessCovered ? window.bounds : CGRectNull; }
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
@interface SGRLook : NSObject
@property (nonatomic) BOOL square;
@property (nonatomic) UIColor *barInk, *barDim;
@end
@implementation SGRLook
@end
static SGRLook *sgHarnessLook;
void SGHarnessSetSquareLook(BOOL square) {
    sgHarnessLook = square ? [SGRLook new] : nil;
    sgHarnessLook.square = square;
}
SGRLook *SGRLookNow(void) { return sgHarnessLook; }
void SGRLookDressTabBar(UITabBar *bar, UIView *platter, NSArray<UIView *> *buttons) {}
void SGRLookDressCard(UIView *glass, UIView *bar, CGFloat radius) {}
void SGRLookDressProgress(UIView *line, BOOL inSheet) {}
UIFont *SGRLookFont(UIFont *font) { return font; }
static char visibilityKey;
void SGRObserveVisibility(UIView *view, dispatch_block_t changed) {
    objc_setAssociatedObject(view, &visibilityKey, changed, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
void SGHarnessVisibilityChanged(UIView *view) {
    dispatch_block_t changed = objc_getAssociatedObject(view, &visibilityKey);
    if (changed) changed();
}

#import "../shared/placeholder-artwork.m"
#include "../shared/bar-title-notifications.inc"
NSString *SGRShownTitle(NSString *trackID, NSString *title, NSString *artist, NSString **shownArtist) {
    *shownArtist = artist;
    return title;
}
// Playback, cover and shader checks share the same player snapshot.
@class SPTPlayerState;
@interface SGHarnessTabPlayerState : NSObject
@property (nonatomic) BOOL isPaused;
@property (nonatomic, readonly) BOOL isPlaying, isLoading;
@property (nonatomic, readonly) double position, duration, playbackSpeed;
@property (nonatomic, strong) SGHarnessTabPlayerState *track;
@property (nonatomic, readonly) NSArray *future, *reverse;
@property (nonatomic, readonly) id options;
@property (nonatomic, copy) NSString *URI;
@property (nonatomic, readonly) NSString *UID, *trackTitle, *artistName;
@property (nonatomic, readonly) NSDictionary *metadata;
@end
@implementation SGHarnessTabPlayerState
- (BOOL)isPlaying { return self.track != nil && !self.isPaused; }
- (double)playbackSpeed { return 1; }
@end
static SGHarnessTabPlayerState *sgHarnessPlayerState;
static NSHashTable *sgHarnessPlayerObservers;
static SGHarnessTabPlayerState *playerSnapshot(NSString *uri, BOOL paused) {
    SGHarnessTabPlayerState *state = [SGHarnessTabPlayerState new];
    state.isPaused = paused;
    state.track = [SGHarnessTabPlayerState new];
    state.track.URI = uri;
    return state;
}
static NSString *currentSong(void) {
    return sgHarnessPlayerState.track.URI ?: @"spotify:track:first";
}
SPTPlayerState *SGPlayerState(void) { return (id)sgHarnessPlayerState; }
static UIImage *playingArtwork;
static NSString *artworkOwner;
static BOOL withdrawn;
UIImage *SGCurrentArtwork(void) {
    return !withdrawn && [artworkOwner isEqual:sgHarnessPlayerState.track.URI] ? playingArtwork : nil;
}
void SGHarnessWithdrawCover(void) {
    withdrawn = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
}
UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) {
    if (uri) *uri = artworkOwner;
    if (identity) *identity = artworkOwner;
    return playingArtwork;
}
void SGHarnessSetCover(UIImage *image) {
    static SGHarnessTabPlayerState *saved;
    if (!image && !playingArtwork) return;
    if (image && !playingArtwork) {
        saved = sgHarnessPlayerState;
        if (!saved) sgHarnessPlayerState = playerSnapshot(currentSong(), NO);
    } else if (!image) {
        sgHarnessPlayerState = saved;
        saved = nil;
    }
    withdrawn = NO;
    playingArtwork = image;
    artworkOwner = image ? sgHarnessPlayerState.track.URI : nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
}
static void publishPlayer(NSString *uri, BOOL paused) {
    sgHarnessPlayerState = playerSnapshot(uri, paused);
    for (id observer in sgHarnessPlayerObservers.allObjects) {
        if ([observer respondsToSelector:@selector(playerStateDidChange:)])
            [observer performSelector:@selector(playerStateDidChange:) withObject:sgHarnessPlayerState];
    }
}
void SGHarnessSetPaused(BOOL paused) {
    publishPlayer(currentSong(), paused);
}
void SGHarnessSetSong(NSString *uri) {
    HARNESS_CHECK(uri.length);
    publishPlayer(uri, sgHarnessPlayerState.isPaused);
}
void SGRBarMotionStop(void) {}
BOOL SGRPageFullCover(NSString *key) { return NO; }
id SGPublishedPlayer(void) { return nil; }
id SGPlayerInstance(void) { return nil; }
void SGMusicSetStreamActive(BOOL (^active)(void)) {}
@implementation SGRRadioStream
- (void)start:(NSURL *)url station:(SGRStation *)station {
    dispatch_async(dispatch_get_main_queue(), ^{
        [SGRRadioPlayer.shared stream:self changed:SGRRadioPlaying];
        [SGRRadioPlayer.shared stream:self metadata:@"Quartet"];
    });
}
- (void)pause {}
- (void)closeRestoringAudioCategory:(BOOL)restore {}
@end
void SGRProgressVisibilityChanged(void) {}
NSString *SGURIString(id uri) { return [uri description]; }
@interface SGStoredField : NSObject
@end
@implementation SGStoredField
+ (NSString *)stringField:(NSString *)name on:(id)value { return nil; }
+ (id)barItemAt:(NSIndexPath *)path source:(id)source { return nil; }
@end
// The player the card's next button skips on (NowPlayingBar.x): none here, so a tap on it does nothing.
id SGPlayer(void) { return nil; }
// Shared/Player/PlayerState.x's observers and repeat, which NowPlayingBar.x reaches for: no player here, so nothing
// reports and the card's repeat does nothing.
void SGAddPlayerStateObserver(id observer) {
    if (!sgHarnessPlayerObservers) sgHarnessPlayerObservers = [NSHashTable weakObjectsHashTable];
    if (observer) [sgHarnessPlayerObservers addObject:observer];
}
id SGPlayerAdvanceRepeat(id player, id options) { return nil; }
// Redesigned/Kit's accent (SGRAccent.x), Spotify's green with no change of it, and the player's lyrics and queue
// (Redesigned/Player), which the card's buttons open: nothing opened.
NSNotificationName const SGRAccentDidChangeNotification = @"spotifyglass.redesign.accentDidChange";
NSInteger sgHarnessAccentRGB = 0x1ED760;
NSInteger SGRAccentRGB(void) { return sgHarnessAccentRGB; }
NSInteger SGRInheritedAccentRGB(void) { return sgHarnessAccentRGB; }
SGBackgroundMode SGBackgroundEffectiveMode(void) { return SGBackgroundDefault; }
void SGRPreserveArtworkColor(UIColor *color) {}
NSInteger SGRPickedAccentRGB(void) { return 0x1ED760; }
void SGRAccentPreferencesChanged(void) {}
// SGRRestyle.m's lookup, which NowPlayingBar.x finds the glass tab bar with: the first view with the identifier, depth
// first, uncached (the harness's ids are exact).
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = SGRFindByIdentifier(sub, identifier, cacheKey);
        if (found) return found;
    }
    return nil;
}
void SGRPlayerShowLyricsOnOpen(void) {}
void SGRPlayerShowQueue(UIView *from, BOOL fromBar) {}
// Shared/Player/PlayerEvents.x
NSString *const SGPlayerTransitionNotification = @"spotifyglass.playerTransition";
CFTimeInterval SGPlayerTransitionEnds(void) { return 0; }
BOOL SGRSideways(UIView *view) { return NO; }
NSString *const SGPlayerTransitionEndedNotification = @"spotifyglass.playerTransitionEnded";
NSUInteger sgHarnessSelections;
void SGPlayFeedback(SGFeedback feedback) {
    if (feedback == SGFeedbackGrab) sgHarnessSelections++;
}
void SGPrepareFeedback(SGFeedback feedback) {}
SGShownTrack *SGShownTrackUpcoming(SPTPlayerTrack *track) { return nil; }
void SGShownTrackArtwork(SGShownTrack *track, void (^done)(UIImage *)) { done(nil); }
BOOL sgHarnessAppleBar;
BOOL SGRSystemTabBarAvailable(void) { return NO; }
BOOL SGRUIKitTabBarOn(void) { return sgHarnessAppleBar; }
