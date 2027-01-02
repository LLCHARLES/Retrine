#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGGlass.h"
#import "Core/SGTopController.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"
#import "Shared/Lyrics/PixieLyricsQueue.h"

static void editServer(NSString *title) {
    NSString *current = SGLrcLibMirror();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:SGL(@"settings.lyrics.lrclib.message", @"Try this server first, then lrclib.net if it fails or finds no lyrics. Use HTTPS. Unencrypted HTTP is only allowed on local networks and tailnets.")
        preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *presenter = SGTopController();
    UIViewController *visible = SGTopControllerInWindow(presenter.view.window, nil, nil);
    __weak SGModPage *page = [visible isKindOfClass:SGModPage.class] ? (SGModPage *)visible : nil;
    void (^store)(NSString *) = ^(NSString *base) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (base && ![base isEqual:SGLrcLibDefaultBase]) [defaults setObject:base forKey:SGKeyLrcLibBaseURL];
        else [defaults removeObjectForKey:SGKeyLrcLibBaseURL];
        SGPixieLyricsSettingsChanged();
        SGLyricsWordTimingChanged();
        [page tick];
    };
    __weak UIAlertController *weakAlert = alert;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *base = SGLrcLibNormalizeBase(weakAlert.textFields.firstObject.text);
        if (base) store(base);
    }];
    save.enabled = current != nil;
    __weak UIAlertAction *weakSave = save;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        SGViewSetRedactsDiagnosticText(field, YES);
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.placeholder = SGLrcLibDefaultBase;
        field.text = current;
        [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
            weakSave.enabled = SGLrcLibNormalizeBase(weakAlert.textFields.firstObject.text) != nil;
        }] forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:save];
    if (current) [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.lyricssources.reset", @"Reset to default")
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { store(nil); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    SGViewSetRedactsDiagnosticText(alert.view, YES);
    [presenter presentViewController:alert animated:YES completion:nil];
}

SGModRow *SGLrcLibServerRow(void) {
    NSString *title = SGL(@"settings.lyrics.lrclib.server", @"LRCLIB server");
    SGModRow *row = SGStatActionRow(title, nil, ^NSString *{
        return SGLrcLibMirror() ?: SGL(@"menu.default", @"Default");
    }, ^{ editServer(title); });
    row.searchIdentifier = SGKeyLrcLibBaseURL;
    row.redactsDiagnosticText = YES;
    row.searchKeywords = @"LRCLIB URL";
    return row;
}
