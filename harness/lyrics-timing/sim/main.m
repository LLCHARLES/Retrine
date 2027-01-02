#import "sheet.inc"
#import "picker.inc"

static BOOL supported = YES;
static SGLyricsTimingState timing;
static int failures;
#define CHECK(ok) do { if (!(ok)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #ok); failures++; } } while (0)

@interface CardStore : NSObject
@property(nonatomic) SGModelState state;
@property(nonatomic) long long pausedBytes;
@end
@implementation CardStore
- (NSInteger)chosen { return 0; }
- (NSString *)notification { return @"model"; }
- (NSString *)noun { return @"omniASR-CTC-300M v2"; }
- (NSString *)sizeText { return @"253 MB"; }
- (NSString *)downloadText { return self.sizeText; }
- (NSString *)error { return nil; }
- (long long)otherBytes { return 0; }
- (double)progress { return 0.5; }
- (BOOL)checking { return NO; }
- (BOOL)waiting { return NO; }
@end

NSString *SGModelBytes(long long bytes) { return [NSString stringWithFormat:@"%lld B", bytes]; }
SGModelStore *SGLyricsTimingModels(void) { return nil; }
BOOL SGLyricsTimingSupported(void) { return supported; }
BOOL SGLyricsTimingCanStart(NSString *track) { return YES; }
NSString *SGLyricsTimingTitle(void) { return @"AI lyrics sync"; }
SGLyricsTimingState SGLyricsTimingStatus(NSString *track, double *progress, NSInteger *part) {
    if (progress) *progress = 0.5;
    if (part) *part = 3;
    return timing;
}
void SGLyricsTimingStart(NSString *track) { timing = SGTimingCapturing; }
void SGLyricsTimingCancel(void) { timing = SGTimingIdle; }
void SGLyricsTimingAutomaticChanged(BOOL enabled) {}
void SGLyricsTimingPrepareRemoval(dispatch_block_t remove) { remove(); }
void SGLyricsTimingRemove(NSString *track) { timing = SGTimingIdle; }
NSNotificationName const SGLyricsTimingChanged = @"timing";
NSNotificationName const SGKaraokeLinesKeptNotification = @"kept";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"offset";
NSDictionary *SGLocalFileInfo(NSString *track) { return nil; }
SPTPlayerTrack *SGKaraokeTrackFor(NSString *track) { return nil; }
NSString *SGLyricsRouteName(void) { return nil; }
NSInteger SGLyricsDelayMs(void) { return 0; }
NSInteger SGLyricsTrackOffsetMs(NSString *track) { return 0; }
NSInteger SGLyricsRouteOffsetMs(void) { return 0; }
void SGLyricsSetRouteOffsetMs(NSInteger ms) {}
void SGLyricsSetTrackOffsetMs(NSString *track, NSInteger ms) {}
NSString *SGL(NSString *key, NSString *english) { return english; }
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *vc) {}
void SGPresentInformation(UIViewController *vc, NSString *title, NSString *message) {}
id<SGPageTheme> SGPageColors;
const CGFloat SGCardRadius = 16;
UIColor *SGCardBackground(void) { return UIColor.blackColor; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return UIColor.lightGrayColor; }
UIColor *SGRTertiary(void) { return UIColor.grayColor; }
UIColor *SGRAccent(void) { return UIColor.systemGreenColor; }
UIColor *SGGrey(void) { return UIColor.grayColor; }
UIColor *SGRed(void) { return UIColor.redColor; }
UIColor *SGAccentFill(void) { return UIColor.systemGreenColor; }
UIColor *SGGreen(void) { return UIColor.systemGreenColor; }
UIColor *SGOnAccent(void) { return UIColor.blackColor; }
BOOL SGAccessibilityTextSize(void) { return NO; }
CGFloat SGFitSegments(UISegmentedControl *control, CGFloat width) { return width; }
UIFont *SGTitleFont(void) { return [UIFont systemFontOfSize:13]; }
UIFont *SGSubtitleFont(void) { return [UIFont systemFontOfSize:11]; }
UIFont *SGBoldTitleFont(void) { return [UIFont boldSystemFontOfSize:13]; }
UIFont *SGMonospacedDigitsFont(UIFont *font) { return font; }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    return [UIFont systemFontOfSize:16 weight:weight];
}

static UIView *visible(UIView *view, Class cls, NSString *title) {
    if (view.hidden) return nil;
    if ([view isKindOfClass:cls]) {
        if (!title) return view;
        NSString *text = [view isKindOfClass:UILabel.class] ? [(UILabel *)view text]
            : ([(UIButton *)view configuration].title ?: [(UIButton *)view configuration].attributedTitle.string ?: [(UIButton *)view currentTitle]);
        if ([text containsString:title]) return view;
    }
    for (UIView *child in view.subviews) {
        UIView *found = visible(child, cls, title);
        if (found) return found;
    }
    return nil;
}

static void checkCards(void) {
    [UIView setAnimationsEnabled:NO];
    SGModRow *automatic = automaticRow();
    CHECK([automatic.key isEqual:SGKeyLyricsTimingAutomatic]);
    CHECK(![NSUserDefaults.standardUserDefaults objectForKey:SGKeyLyricsTimingAutomatic] && !automatic.defaultOn && !automatic.inverted);
    for (int i = 0; i < 5; i++) {
        CardStore *store = [CardStore new];
        supported = i != 4;
        store.state = i == 1 ? SGModelDownloading : i == 3 ? SGModelReady : SGModelMissing;
        store.pausedBytes = i == 2 ? 32 : 0;
        SGModelPicker *cell = [[SGLyricsTimingPicker alloc] initWithStore:(id)store titles:@[@"Model"] name:@"AI" changed:^{}];
        [cell refresh];
        CGSize size = [cell systemLayoutSizeFittingSize:CGSizeMake(320, 0) withHorizontalFittingPriority:UILayoutPriorityRequired
            verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        cell.bounds = CGRectMake(0, 0, 320, size.height);
        [cell layoutIfNeeded];
        CHECK(size.height > 44 && !visible(cell, UISegmentedControl.class, nil));
        CHECK((visible(cell, UIProgressView.class, nil) != nil) == (i == 1));
        if (i == 4) CHECK(visible(cell, UILabel.class, @"Requires iOS 17"));
        else {
            NSString *title = @[@"Download",@"Pause",@"Resume",@"Downloaded"][i];
            UIView *button = visible(cell, UIButton.class, title);
            CHECK(button && CGRectContainsRect(cell.bounds, [button convertRect:button.bounds toView:cell]));
        }
    }
    supported = YES;
    SGRLyricsSyncSheet *sheet = [[SGRLyricsSyncSheet alloc] initWithTrack:@"song"];
    sheet.view.frame = CGRectMake(0,0,320,800);
    [sheet.view.traitOverrides setDisplayScale:2];
    for (timing = SGTimingIdle; timing <= SGTimingSynced; timing++) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsTimingChanged object:@"song"];
        [sheet.view layoutIfNeeded];
        NSString *status = @[@"Uses the downloaded", @"Downloading model", @"Capturing audio", @"Stage 3 of 5", @"Synced"][timing];
        NSString *action = timing == SGTimingIdle ? @"Sync Lyrics with AI" : timing == SGTimingSynced ? @"Remove AI Sync" : @"Cancel AI Sync";
        UIView *note = visible(sheet.view, UILabel.class, status);
        UIButton *button = (id)visible(sheet.view, UIButton.class, action);
        CHECK(note && button && CGRectGetHeight(button.bounds) >= 44);
        CHECK(CGRectGetMaxY([note convertRect:note.bounds toView:sheet.view]) <= CGRectGetMinY([button convertRect:button.bounds toView:sheet.view]));
        UIProgressView *bar = (id)visible(sheet.view, UIProgressView.class, nil);
        CHECK((timing > SGTimingIdle && timing < SGTimingSynced) ? bar.progress == 0.5f : !bar);
    }
}

@interface TimingApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation TimingApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    dispatch_async(dispatch_get_main_queue(), ^{
        checkCards();
        if (!failures) puts("PASS AI lyrics timing cards");
        exit(failures ? 1 : 0);
    });
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(TimingApp.class)); }
}
