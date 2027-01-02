#import "MusicPreset.h"
#import "Core/SGUIMode.h"
#import "Core/SGVisualMode.h"
#import "Core/SGAccentWash.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRAddChoice.h"
#import "Redesigned/Theme/AppLook.h"
#import "Redesigned/Theme/PlayerSkin.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Shared/AnimatedArtwork/SGArtworkSources.h"

static NSDictionary *targets(void) {
    static NSDictionary *values;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        values = @{
            SGKeyRedesign: @YES, SGKeyVisualMode: @(SGModeNormal),
            SGRKeyLook: @(SGRLookStandard), SGRKeyPlayerStyle: @(SGRPlayerStyleStandard),
            SGRKeyAccent: @(SGAppleMusicRed), SGRKeyAccentAuto: @NO,
            SGRKeySavedMark: @(SGRSavedMarkStar), SGRKeySavedMarkPosition: @(SGRSavedMarkPositionLeading),
            SGRKeyExplicitBadgeStyle: @(SGRExplicitBadgeE),
            SGRKeyPlayerQueueStyle: @(SGRPlayerQueueStyleMusic), SGRKeyPlayerMusicIcons: @YES,
            SGRKeyPlayerAddStyle: @(SGRPlayerAddStyleStar), SGRKeyPlayerMusicClose: @YES,
            SGRKeyPlayerVolume: @YES, SGRKeyPlayerHideContext: @YES, SGRKeyPlayerShrinkOnPause: @YES,
            SGRKeyPlayerBackground: @(SGRPlayerBackgroundFluid),
            SGRKeyLyricsLook: @0, SGRKeyLyricsStyle: NSNull.null,
            SGRKeyAlbumMotion: @YES, SGRKeyArtistLogo: @YES, SGRKeyArtistMotion: @YES
        };
    });
    return values;
}

static id current(NSString *key) {
    if ([key isEqual:SGKeyRedesign]) return @(SGRedesignedUIStored());
    if ([key isEqual:SGKeyVisualMode]) return @(SGInt(key, SGModeNormal));
    if ([key isEqual:SGRKeyLook]) return @(SGInt(key, SGRLookStandard));
    if ([key isEqual:SGRKeyPlayerStyle]) return @(SGInt(key, SGRPlayerStyleStandard));
    if ([key isEqual:SGRKeyAccent]) return @(SGInt(key, SGRDefaultAccent));
    if ([key isEqual:SGRKeyAccentAuto] || [key isEqual:SGRKeyPlayerMusicClose]) return @(SGHidden(key));
    if ([key isEqual:SGRKeySavedMark]) return @(SGRSavedMarkFrom(SGInt(key, -1), SGHidden(SGRKeyPlainCheck)));
    if ([key isEqual:SGRKeySavedMarkPosition]) return @(SGRSavedMarkPositionFrom(SGInt(key, SGRSavedMarkPositionTrailing)));
    if ([key isEqual:SGRKeyExplicitBadgeStyle]) return @(SGRExplicitBadgeStyleNow());
    if ([key isEqual:SGRKeyPlayerQueueStyle]) return @(SGInt(key, SGRPlayerQueueStyleSpotify));
    if ([key isEqual:SGRKeyPlayerAddStyle]) return @(SGRPreferredAddStyle());
    if ([key isEqual:SGRKeyPlayerBackground]) return @(SGInt(key, SGEnabled(SGRKeyPlayerMotion) ? SGRPlayerBackgroundColours : SGRPlayerBackgroundStill));
    if ([key isEqual:SGRKeyLyricsLook]) return @(SGRLyricsLookPresetIndex(SGRLyricsLookNow()));
    if ([key isEqual:SGRKeyLyricsStyle]) return [SGRLyricsStyleNow() isEqual:SGRLyricsStyleIDs().firstObject] ? NSNull.null : SGRLyricsStyleNow();
    return @(SGEnabled(key));
}

BOOL SGMusicPresetMatches(NSString *key) {
    return [targets()[key] isEqual:current(key)];
}

static NSDictionary *previous(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMusicPresetSnapshot];
}

SGMusicPresetState SGMusicPresetStatus(void) {
    if (!previous()) return SGMusicPresetOff;
    for (NSString *key in targets()) if (!SGMusicPresetMatches(key)) return SGMusicPresetCustomized;
    return SGMusicPresetOn;
}

BOOL SGMusicPresetNeedsWarning(BOOL restoring) {
    if (SGRedesignAvailable() || SGRedesignedUIStored()) return NO;
    NSDictionary *saved = previous();
    return !restoring || ([saved[SGKeyRedesign] boolValue] && [saved[SGKeyRedesignUntested] boolValue]);
}

BOOL SGChangeMusicPreset(BOOL restoring, BOOL acceptedWarning) {
    if (!NSThread.isMainThread || (!acceptedWarning && SGMusicPresetNeedsWarning(restoring))) return NO;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = previous();
    if (restoring && !saved) return NO;
    // The background picker remembers its last artwork choice when switching to a photo or black.
    NSArray *keys = [targets().allKeys arrayByAddingObjectsFromArray:@[SGKeyRedesignUntested, SGRKeyPlayerArtworkBackground]];
    if (!saved) {
        NSDictionary *domain = [store persistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
        NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
        for (NSString *key in keys) snapshot[key] = domain[key];
        [store setObject:snapshot forKey:SGKeyMusicPresetSnapshot];
    }
    for (NSString *key in @[SGKeyRedesign, SGKeyVisualMode, SGRKeyLook, SGRKeyAccent, SGRKeySavedMark, SGRKeySavedMarkPosition,
                            SGRKeyPlayerQueueStyle, SGRKeyPlayerAddStyle, SGRKeyPlayerMusicClose, SGRKeyPlayerVolume]) {
        SGRestartWillChange(key, ^id { return current(key); });
    }
    BOOL live = SGRedesignedUI();
    SGRPlayerBackgroundKind old = live ? SGRPlayerBackground() : SGRPlayerBackgroundStill;
    for (NSString *key in keys) {
        id value = restoring ? saved[key] : targets()[key];
        if (!restoring && !value) continue;
        if (!restoring && [key isEqual:SGRKeyLyricsLook])
            value = SGRLyricsLookValues(SGRLyricsLookApplyingPreset(SGRLyricsLookNow(), [value unsignedIntegerValue]));
        if (!value || value == NSNull.null) [store removeObjectForKey:key];
        else [store setObject:value forKey:key];
    }
    if (restoring) [store removeObjectForKey:SGKeyMusicPresetSnapshot];
    else if (!SGRedesignAvailable()) [store setBool:YES forKey:SGKeyRedesignUntested];
    SGPrefsChanged();
    SGRefreshAccentWash();
    if (!live) return YES;
    SGRAccentPreferencesChanged();
    SGRRefreshExplicitBadges();
    SGRPlayerBackgroundStoredChange(old);
    SGRPlayerSkinFollowStyle();
    SGRPlayerLookChanged();
    SGRPlayerMusicIconsChanged();
    SGRPlayerRefreshCoverScale();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsLookDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    return YES;
}
