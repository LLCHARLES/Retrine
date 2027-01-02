#import "SGLyricsTiming.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ModelDownload/SGModelPicker.h"

NSString *SGLyricsTimingDownloadMessage(void) {
    return [NSString stringWithFormat:SGL(@"lyrics.ai.download", @"Download the %@ model from Hugging Face? Audio stays on this device."), SGLyricsTimingModels().downloadText];
}

@interface SGLyricsTimingPicker : SGModelPicker
@end

@implementation SGLyricsTimingPicker
- (NSString *)missing { return SGLyricsTimingSupported() ? nil : SGL(@"lyrics.ai.requires", @"Requires iOS 17 or later."); }
- (NSString *)summaryOf:(NSInteger)model { return self.missing ?: self.store.noun; }
- (NSString *)downloadTitle { return SGLyricsTimingTitle(); }
- (NSString *)downloadMessageAfter:(NSString *)failure { return [failure stringByAppendingString:SGLyricsTimingDownloadMessage()]; }
- (NSString *)removeName { return SGL(@"lyrics.ai.remove_model", @"Remove sync model"); }
- (NSString *)removeTitle { return self.removeName; }
- (NSString *)removeMessage { return self.store.noun; }
- (void)removeModel { SGLyricsTimingPrepareRemoval(^{ [super removeModel]; }); }
@end

static SGModRow *automaticRow(void) {
    SGModRow *automatic = SGOptionRow(SGL(@"lyrics.ai.auto", @"Sync untimed lyrics automatically"),
        SGL(@"lyrics.ai.note", @"Uses the downloaded model. For streaming tracks, play the full song at normal speed."), SGKeyLyricsTimingAutomatic);
    automatic.changed = ^(BOOL on) { SGLyricsTimingAutomaticChanged(on); };
    return automatic;
}

SGModSection *SGLyricsTimingSection(void) {
    SGModRow *model = SGStatRow(SGLyricsTimingTitle(), nil);
    model.searchIdentifier = @"lyricsTiming.model";
    __block SGLyricsTimingPicker *picker;
    model.cell = ^UITableViewCell *(UITableView *table) {
        if (!picker) picker = [[SGLyricsTimingPicker alloc] initWithStore:SGLyricsTimingModels()
            titles:@[SGLyricsTimingTitle()] name:SGLyricsTimingTitle() changed:^{}];
        [picker refresh];
        return picker;
    };
    SGModRow *clear = SGActionRow(SGL(@"lyrics.ai.clear", @"Clear AI sync cache"), nil, nil);
    clear.searchIdentifier = @"lyricsTiming.clear";
    __weak SGModRow *weakRow = clear;
    void (^show)(long long) = ^(long long bytes) {
        weakRow.subtitle = SGModelBytes(bytes);
        UIViewController *top = SGTopController();
        if (weakRow && [top isKindOfClass:SGModPage.class]) [((SGModPage *)top).tableView reloadData];
    };
    SGLyricsTimingCacheSize(NO, show);
    clear.action = ^{
        SGModelAsk(weakRow.title, weakRow.subtitle, SGL(@"settings.dj.model.remove", @"Remove"), YES, ^{
            SGLyricsTimingCacheSize(YES, show);
        });
    };
    return SGSection(SGLyricsTimingTitle(), SGLyricsTimingSupported() ? @[model, automaticRow(), clear] : @[model, clear]);
}
