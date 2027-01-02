#import "settings-filter.inc"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "../harness-fail.h"

static BOOL supported;
BOOL SGRedesignAvailable(void) { return supported; }
BOOL SGRedesignedUI(void) { return NO; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGRAccentPreferencesChanged(void) { HARNESS_FAIL(@"Redesigned accent refresh in Native"); }
void SGRefreshAccentWash(void) {}
SGRPlayerBackgroundKind SGRPlayerBackground(void) { return SGInt(SGRKeyPlayerBackground, SGRPlayerBackgroundStill); }

int main(void) {
    @autoreleasepool {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        NSString *domain = NSBundle.mainBundle.bundleIdentifier;
        HARNESS_CHECK([domain isEqual:@"app.retrine.test.music-preset"]);
        NSDictionary *original = [store persistentDomainForName:domain];
        NSDictionary *before = @{
            SGKeyVisualMode: @2, SGRKeyLook: @3, SGRKeyPlayerStyle: @5, SGRKeyAccent: @0x123456,
            SGRKeyAccentAuto: @YES, SGRKeyPlayerBackground: @(SGRPlayerBackgroundAnimated), SGRKeyPlayerArtworkBackground: @3,
            SGRKeyLyricsStyle: @"neon", SGRKeyLyricsLook: @{@"size": @32, @"motion": @1, @"anchor": @2, @"context": @1},
            SGRKeyPlayerVolume: @NO, SGKeyModePlayerBackground: @7, SGKeyAutoMix: @YES
        };
        [store setPersistentDomain:before forName:domain];
        [store registerDefaults:@{SGRKeyArtistLogo: @NO}];
        SGPrefsChanged();
        HARNESS_CHECK(!isSetting(SGKeyMusicPresetSnapshot) && isSetting(SGRKeyAccent));
        HARNESS_CHECK(SGMusicPresetStatus() == SGMusicPresetOff && SGMusicPresetNeedsWarning(NO));
        HARNESS_CHECK(!SGChangeMusicPreset(NO, NO) && [[store persistentDomainForName:domain] isEqual:before]);
        HARNESS_CHECK(SGChangeMusicPreset(NO, YES) && SGRedesignedUIStored());
        HARNESS_CHECK([store boolForKey:SGKeyRedesignUntested] && SGMusicPresetStatus() == SGMusicPresetOn);
        HARNESS_CHECK(SGRestartCount() == 10);
        HARNESS_CHECK([store integerForKey:SGRKeyAccent] == 0xFA2D48 && ![store boolForKey:SGRKeyAccentAuto]);
        HARNESS_CHECK([store integerForKey:SGRKeySavedMark] == 4 && [store integerForKey:SGRKeyPlayerAddStyle] == 1);
        HARNESS_CHECK([store integerForKey:SGRKeySavedMarkPosition] == 1 && isSetting(SGRKeySavedMarkPosition));
        HARNESS_CHECK([store integerForKey:SGRKeyPlayerBackground] == 2 && [store integerForKey:SGRKeyPlayerQueueStyle] == 1);
        HARNESS_CHECK([store boolForKey:SGRKeyPlayerVolume] && [store boolForKey:SGRKeyArtistLogo]);
        HARNESS_CHECK(![store objectForKey:SGRKeyLyricsStyle] && SGRLyricsLookNow().size == 30);
        SGRLyricsLook look = SGRLyricsLookNow();
        HARNESS_CHECK(look.motion == 1 && look.anchor == 2 && look.context == 1);
        look.motion = SGRLyricsMotionExpressive;
        look.anchor = SGRLyricsAnchorCenter;
        look.context = SGRLyricsContextBalanced;
        SGRSetLyricsLook(look, nil);
        HARNESS_CHECK(SGMusicPresetStatus() == SGMusicPresetOn);
        look.spacing = 28;
        SGRSetLyricsLook(look, nil);
        HARNESS_CHECK(!SGMusicPresetMatches(SGRKeyLyricsLook));
        HARNESS_CHECK([store integerForKey:SGKeyModePlayerBackground] == 7 && [store boolForKey:SGKeyAutoMix]);
        SGSetEnabled(SGRKeyPlayerVolume, NO);
        HARNESS_CHECK(SGMusicPresetStatus() == SGMusicPresetCustomized && SGRestartCount() == 9);
        SGSetInt(SGRKeyPlayerArtworkBackground, 2);
        HARNESS_CHECK(SGChangeMusicPreset(NO, NO) && SGMusicPresetStatus() == SGMusicPresetOn);
        look = SGRLyricsLookNow();
        HARNESS_CHECK(look.spacing == 24 && look.motion == 2 && look.anchor == 3 && look.context == 2);
        HARNESS_CHECK(SGChangeMusicPreset(YES, NO) && SGRestartCount() == 0);
        HARNESS_CHECK([[store persistentDomainForName:domain] isEqual:before] && SGMusicPresetStatus() == SGMusicPresetOff);
        supported = YES;
        [store removeObjectForKey:SGRKeyLyricsLook];
        NSDictionary *withoutLook = [store persistentDomainForName:domain];
        HARNESS_CHECK(SGChangeMusicPreset(NO, NO) && ![store objectForKey:SGKeyRedesignUntested]);
        HARNESS_CHECK([store dictionaryForKey:SGRKeyLyricsLook]);
        HARNESS_CHECK(SGChangeMusicPreset(YES, NO) && [[store persistentDomainForName:domain] isEqual:withoutLook]);
        if (original) [store setPersistentDomain:original forName:domain];
        else [store removePersistentDomainForName:domain];
        puts("Apple Music preset PASS");
    }
}
