#import "SGLaunchAnimationSettings.h"
#import "SGLaunchAnimation.h"
#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Settings/SGPageStyle.h"

static NSString *pageTitle(void) {
    return SGL(@"settings.launch_animation.title", @"Launch animation");
}

@interface SGLaunchAnimationPage : SGModPage
- (void)previewSelectedStyle;
@end

@implementation SGLaunchAnimationPage

- (instancetype)init {
    self = [super initWithTitle:pageTitle() intro:nil sections:@[] footer:nil];
    if (!self) return nil;
    __weak typeof(self) weakPage = self;

    NSMutableArray<SGModRow *> *styleRows = [NSMutableArray array];
    for (NSNumber *entry in SGLaunchAnimationAllStyles()) {
        SGLaunchAnimationStyle style = (SGLaunchAnimationStyle)entry.integerValue;
        SGModRow *row = SGActionRow(SGLaunchAnimationStyleName(style),
                                    SGLaunchAnimationStyleDetail(style),
                                    ^{
            SGSetLaunchAnimationStyle(style);
            [weakPage refreshVisibility];
            [weakPage.tableView reloadData];
        });
        row.checked = ^BOOL { return SGLaunchAnimationCurrentStyle() == style; };
        SGWithPartSymbol(row, SGLaunchAnimationStyleSymbol(style));
        SGAppliesAtOnce(row);
        [styleRows addObject:row];
    }

    SGModRow *previewRow = SGActionRow(SGL(@"settings.launch_animation.preview_row", @"Preview animation"),
                                       nil,
                                       ^{
        [weakPage previewSelectedStyle];
    });
    SGWithPartSymbol(previewRow, @"play.fill");
    SGAppliesAtOnce(previewRow);

    SGModSection *stylesSection = SGSection(nil, styleRows);
    SGModRow *wait = SGBlockSwitchRow(SGL(@"settings.launch_animation.wait", @"Wait for Home to load"),
        SGL(@"settings.launch_animation.wait_detail", @"Loop while covers load. Tap anywhere to skip."),
        ^BOOL { return SGLaunchAnimationWaitForHome(); },
        ^(BOOL on) { SGSetLaunchAnimationWaitForHome(on); });
    wait.visible = ^BOOL { return SGLaunchAnimationCurrentStyle() != SGLaunchAnimationStyleNone; };
    SGSearchIdentified(wait, SGKeyLaunchAnimationWaitForHome);
    SGAppliesAtOnce(wait);
    SGModSection *previewSection = SGNotedSection(nil,
                                                  @[wait, previewRow],
                                                  SGL(@"settings.launch_animation.footer", @"Applies the next time Spotify starts. Skipped when Reduce Motion is on."));
    [self updateIntro:nil sections:@[stylesSection, previewSection]];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIBarButtonItem *previewButton = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.launch_animation.preview", @"Preview")
                                                                      style:UIBarButtonItemStylePlain
                                                                     target:self
                                                                     action:@selector(previewSelectedStyle)];
    previewButton.tintColor = SGAccentMark();
    self.navigationItem.rightBarButtonItem = previewButton;
}

- (void)previewSelectedStyle {
    UIWindow *window = self.viewIfLoaded.window ?: SGAppWindow();
    if (!window) return;
    SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationCurrentStyle(), YES, nil, nil);
}

@end

@implementation SGLaunchAnimationSettings

+ (SGModRow *)settingsRow {
    return SGLaunchAnimationSettingsRow();
}

+ (UIViewController *)settingsPage {
    return SGLaunchAnimationSettingsPage();
}

@end

UIViewController *SGLaunchAnimationSettingsPage(void) {
    return [SGLaunchAnimationPage new];
}

SGModRow *SGLaunchAnimationSettingsRow(void) {
    SGModRow *row = SGPageRow(pageTitle(), ^UIViewController * {
        return SGLaunchAnimationSettingsPage();
    });
    row.value = ^NSString * {
        return SGLaunchAnimationStyleName(SGLaunchAnimationCurrentStyle());
    };
    SGAppliesAtOnce(row);
    SGWithSymbol(row, @"wand.and.stars");
    SGSearchKeywords(row, SGL(@"settings.launch_animation.keywords", @"splash startup intro animation launch screen glass vinyl waves drops shuffle wait home loading covers skip"));
    return SGSearchIdentified(row, SGKeyLaunchAnimationStyle);
}
