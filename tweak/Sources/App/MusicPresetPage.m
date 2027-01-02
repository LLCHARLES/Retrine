#import "MusicPreset.h"
#import "Pages.h"
#import "Core/SGCore.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Theme/AppLook.h"
#import "Redesigned/Theme/PlayerSkin.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Shared/AnimatedArtwork/SGArtworkSources.h"

static NSString *title(void) {
    return SGL(@"settings.music_preset.title", @"Apple Music preset");
}

static NSString *status(void) {
    switch (SGMusicPresetStatus()) {
        case SGMusicPresetOff: return SGL(@"common.off", @"Off");
        case SGMusicPresetOn: return SGL(@"common.on", @"On");
        case SGMusicPresetCustomized: return SGL(@"settings.music_preset.customized", @"Customized");
    }
}

static SGModRow *item(NSString *key, NSString *label, NSString *target) {
    SGModRow *row = SGActionRow(label, target, nil);
    return SGWithPartSymbol(row, SGMusicPresetMatches(key) ? @"checkmark.circle.fill" : @"arrow.right.circle");
}

static void preview(SGModPage *page);

static void change(SGModPage *page, BOOL restore, NSString *action) {
    BOOL warn = SGMusicPresetNeedsWarning(restore);
    if (!warn && !restore) {
        if (SGChangeMusicPreset(NO, NO)) preview(page);
        return;
    }
    NSString *message = restore ? SGL(@"settings.music_preset.confirm", @"This replaces any changes you made to these settings since first applying the preset.") : nil;
    if (warn) message = message ? [message stringByAppendingFormat:@"\n\n%@", SGRedesignUntestedWarning()] : SGRedesignUntestedWarning();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:restore ? action : SGL(@"settings.redesign.confirm.alert.title", @"Turn On the Redesign?")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *sender) {
        if (SGChangeMusicPreset(restore, warn)) preview(page);
    }]];
    SGPresentDark(alert);
    [page presentViewController:alert animated:YES completion:nil];
}

static void preview(SGModPage *page) {
    __weak SGModPage *weakPage = page;
    SGMusicPresetState state = SGMusicPresetStatus();
    NSMutableArray *actions = [NSMutableArray arrayWithObject:SGStatRow(title(), ^NSString *{ return status(); })];
    if (state != SGMusicPresetOn) {
        NSString *apply = state == SGMusicPresetCustomized ? SGL(@"settings.music_preset.reapply", @"Reapply") : SGL(@"settings.stage.preset.apply", @"Apply");
        [actions addObject:SGWithPartSymbol(SGActionRow(apply, nil, ^{ change(weakPage, NO, apply); }), @"wand.and.stars")];
    }
    if (state != SGMusicPresetOff) {
        NSString *restore = SGL(@"settings.music_preset.restore", @"Restore previous settings");
        [actions addObject:SGWithPartSymbol(SGActionRow(restore, nil, ^{ change(weakPage, YES, restore); }), @"arrow.uturn.backward")];
    }
    NSString *on = SGL(@"common.on", @"On"), *standard = SGL(@"settings.appearance.motion.standard", @"Standard");
    NSString *music = SGL(@"settings.lyricslook.choice.apple_music", @"Apple Music");
    NSString *star = SGL(@"settings.appearance.saved_mark.star", @"Star");
    [page updateIntro:SGL(@"settings.music_preset.intro", @"Switch to the Apple Music look. Checkmarks show settings that already match. Some changes require a restart. You can restore your original settings later.") sections:@[
        SGSection(nil, actions),
        SGSection(SGL(@"settings.main.appearance.title", @"Appearance"), @[
            item(SGKeyRedesign, SGL(@"settings.redesign.title", @"Redesigned UI"), on),
            item(SGKeyVisualMode, SGL(@"settings.visual_mode.title", @"Visual mode"), SGL(@"settings.visual_mode.normal", @"Normal")),
            item(SGRKeyLook, SGL(@"settings.look.title", @"App look"), standard),
            item(SGRKeyAccent, SGL(@"settings.appearance.accent_color.title", @"Accent color"), SGL(@"settings.appearance.swatch.apple_music.spoken", @"Apple Music red")),
            item(SGRKeyAccentAuto, SGL(@"settings.appearance.accent.mode.title", @"Accent source"), SGL(@"settings.appearance.accent.mode.picked", @"Picked")),
            item(SGRKeySavedMark, SGL(@"settings.appearance.saved_mark.title", @"Saved mark"), star),
            item(SGRKeySavedMarkPosition, SGL(@"settings.appearance.saved_mark.position", @"Star position"), SGL(@"settings.appearance.saved_mark.leading", @"Leading")),
            item(SGRKeyExplicitBadgeStyle, SGL(@"settings.appearance.explicit_badge.title", @"Explicit badge"), SGL(@"settings.appearance.explicit_badge.e", @"E"))
        ]),
        SGSection(SGL(@"settings.main.player.title", @"Player"), @[
            item(SGRKeyPlayerStyle, SGL(@"settings.player.style.title", @"Player style"), standard),
            item(SGRKeyPlayerQueueStyle, SGL(@"settings.player.queue_style.title", @"Queue"), music),
            item(SGRKeyPlayerMusicIcons, SGL(@"settings.player.music_icons.title", @"Music app icons"), on),
            item(SGRKeyPlayerAddStyle, SGL(@"settings.player.add_button.title", @"Add button"), star),
            item(SGRKeyPlayerMusicClose, SGL(@"settings.player.music_close.title", @"Music-like player close"), on),
            item(SGRKeyPlayerVolume, SGL(@"settings.player.volume_slider", @"Volume slider"), on),
            item(SGRKeyPlayerHideContext, SGL(@"settings.player.hide_context.title", @"Where it plays from"), SGL(@"common.off", @"Off")),
            item(SGRKeyPlayerShrinkOnPause, SGL(@"settings.player.shrink_on_pause.title", @"Shrink cover when paused"), on),
            item(SGRKeyPlayerBackground, SGL(@"settings.player.background.a11y", @"Background"), SGL(@"settings.player.background.fluid", @"Fluid"))
        ]),
        SGSection(SGL(@"settings.main.lyrics.title", @"Lyrics"), @[
            item(SGRKeyLyricsLook, SGL(@"settings.lyricslook.title", @"Tune look"), music),
            item(SGRKeyLyricsStyle, SGL(@"settings.lyricsstyle.title", @"Lyrics styles"), music)
        ]),
        SGSection(SGL(@"settings.main.albums.title", @"Albums"), @[
            item(SGRKeyAlbumMotion, SGL(@"settings.album.animated_covers.title", @"Animated covers"), on)
        ]),
        SGSection(SGL(@"settings.main.artists.title", @"Artists"), @[
            item(SGRKeyArtistLogo, SGL(@"settings.artist.logos.title", @"Use Apple Music logos"), on),
            item(SGRKeyArtistMotion, SGL(@"settings.artist.motion.title", @"Animated artist artwork"), on)
        ])
    ]];
}

SGModRow *SGMusicPresetRow(void) {
    SGModRow *row = SGPageRow(title(), ^UIViewController *{
        SGModPage *page = [[SGModPage alloc] initWithTitle:title() intro:nil sections:@[] footer:nil];
        preview(page);
        return page;
    });
    row.value = ^NSString *{ return status(); };
    row.searchIdentifier = @"page.musicPreset";
    row.searchLinkOnly = YES;
    row.searchKeywords = [@[@"Apple Music", SGL(@"settings.redesign.title", @"Redesigned UI"),
        SGL(@"settings.appearance.swatch.apple_music.spoken", @"Apple Music red"), SGL(@"settings.appearance.saved_mark.star", @"Star"),
        SGL(@"settings.main.player.title", @"Player"), SGL(@"settings.player.queue_style.title", @"Queue"),
        SGL(@"settings.main.lyrics.title", @"Lyrics"), SGL(@"settings.album.animated_covers.title", @"Animated covers"),
        SGL(@"settings.music_preset.restore", @"Restore previous settings")] componentsJoinedByString:@"\n"];
    return SGWithTile(row, @"music.note", UIColor.systemIndigoColor);
}
