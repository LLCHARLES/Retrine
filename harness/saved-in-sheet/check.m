// The Saved in sheet as a Mac Catalyst app; no simulator: SaveFolderGlass.x and SGRPlainCheck.x (through Logos) run
// over stand-ins matching the live 13pro FLEX tree (sheet-view -> dark wash wrapper -> ATPContainerViewController /
// ATPContainerView with top bar Cancel/Done/NewPlaylistButton -> ATPMainView with SPTEncoreLabel header,
// ManageDefaultsButton, ATPTableView + SPTEncoreTableViewCell + Encore.ImageView wrapping UIImageView +
// AddToButton(24x24 -> StateMicroInteractionView 56x56 -> LottieAnimationView) + CurationButton + 0.67pt section
// divider + NewPlaylist tile + ATPDoneButtonView), while Redesigned/Pages/SavedInSheet.m restyles the sheet.
//
// Checked across modern (iOS 26+) and legacy (< iOS 26) on default Saved mark (SGRSavedMarkSpotify), plus explicit
// PlainCheck, Dot and Heart Saved marks: sheet wash clearing, < iOS 26 sheet surface, Reduce Transparency & Optimized Mode, top bar
// & header & ManageDefaultsButton & bottom Done pill styling, SPTEncoreLabel attributedText persistence across
// overwrites, rounded Encore.ImageView + inner UIImageView, NewPlaylist tile glass inside ATPTableView, inset
// hairlines (LTR & RTL), 0.67pt #FFFFFF@0.10 section divider, Apple Music selection indicators without double-drawing
// or fighting SGRPlainCheck.x, in-place state toggling, untouched MixedIcon/chevron, cell reuse, Reduce Motion,
// custom theme palette / contrast updates, and non-interference outside the Saved in sheet.
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import "Core/SGUIMode.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRMotionPolicy.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "../harness-wait.h"

static NSUInteger sg_checks;
static NSString *sg_mode, *sg_mark;
static BOOL sg_contrast, sg_reduceMotion, sg_reduceTransparency, sg_lowPower;
static NSProcessInfoThermalState sg_thermalState = NSProcessInfoThermalStateNominal;
static NSUInteger sg_flatBoxes, sg_addBoxes, sg_identifiedControls, sg_sheetPaneSurfaces, sg_surfacesIn;

#define CHECK(condition, ...) do { sg_checks++; if (!(condition)) HARNESS_FAIL(__VA_ARGS__); } while (0)

#pragma mark - test doubles for the Kit around the code under test

atomic_bool SGRThemeActive;
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
SGRThemePalette *(*SGRThemeForView)(UIView *);
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);

static NSString *harnessArg(NSString *key) {
    return [NSUserDefaults.standardUserDefaults stringForKey:key];
}
static BOOL harnessLowPowerModeEnabled(id self, SEL _cmd) { return sg_lowPower; }
static NSProcessInfoThermalState harnessThermalState(id self, SEL _cmd) { return sg_thermalState; }
static void installPowerModeDoubles(void) {
    Class processClass = object_getClass(NSProcessInfo.processInfo);
    Method lowPower = class_getInstanceMethod(processClass, @selector(isLowPowerModeEnabled));
    Method thermal = class_getInstanceMethod(processClass, @selector(thermalState));
    if (!lowPower || !thermal) HARNESS_FAIL(@"NSProcessInfo missing power/thermal methods");
    class_replaceMethod(processClass, @selector(isLowPowerModeEnabled),
                        (IMP)harnessLowPowerModeEnabled, method_getTypeEncoding(lowPower));
    class_replaceMethod(processClass, @selector(thermalState),
                        (IMP)harnessThermalState, method_getTypeEncoding(thermal));
}
static void pinPowerModeDefaults(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *args = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
    args[SGKeyOptimizeLowPower] = @YES;
    args[SGKeyStock] = @NO;
    [defaults setVolatileDomain:args forName:NSArgumentDomain];
    SGPrefsChanged();
}
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return [harnessArg(@"harness.mode") isEqualToString:@"modern"]; }
BOOL SGRReduceMotion(void) { return sg_reduceMotion; }
BOOL SGRReduceTransparency(void) { return sg_reduceTransparency; }
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    animations();
    if (completion) completion(YES);
}
const NSTimeInterval SGRCrossfade = 0.35;
const CGFloat SGRRadiusArtwork = 12;
const CGFloat SGRSideMargin = 16;
const CGFloat SGRRadiusThumb = 6;
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.80 : 0.65]; }
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.60 : 0.40]; }
UIColor *SGRAccent(void) { return [UIColor colorWithRed:1 green:0.2 blue:0.3 alpha:1]; }
UIColor *SGRHairline(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.20 : 0.12]; }
UIFont *SGMonospacedDigitsFont(UIFont *font) { return [UIFont monospacedDigitSystemFontOfSize:font.pointSize weight:UIFontWeightRegular]; }
BOOL SGRRollingDigitsWatched(UILabel *label) { return NO; }
void SGRRollingDigitsTextChanged(UILabel *label, NSAttributedString *before) {}
void SGRRollingDigitsMovedToWindow(UILabel *label) {}
// The system's type ramp at the default text size.
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    NSDictionary<UIFontTextStyle, NSNumber *> *sizes = @{UIFontTextStyleTitle3: @20, UIFontTextStyleBody: @17,
        UIFontTextStyleSubheadline: @15, UIFontTextStyleFootnote: @13, UIFontTextStyleCaption1: @12};
    if (!sizes[style] || ![largest isEqualToString:UIContentSizeCategoryLarge]) HARNESS_FAIL(@"unexpected font request %@ capped at %@", style, largest);
    return [UIFont systemFontOfSize:sizes[style].doubleValue weight:weight];
}
void SGRGlassFlatBox(UIView *view, BOOL prominent) { sg_flatBoxes++; }
void SGRGlassAddBox(UIView *box, const void *key, CGFloat radius) {
    if (radius != 6) HARNESS_FAIL(@"New playlist's tile glass at r=%.1f, want 6", radius);
    sg_addBoxes++;
}
void SGRGlassIdentifiedControls(UIView *root, NSArray<NSString *> *identifiers) { sg_identifiedControls++; }
UIView *SGRSheetAround(UIView *content) {
    for (UIView *v = content; v; v = v.superview)
        if ([v.accessibilityIdentifier isEqualToString:@"sheet-view"]) return v;
    return nil;
}
void SGRSheetPaneSurface(UIView *sheet) { if (sheet) sg_sheetPaneSurfaces++; }
void SGRSurfaceIn(UIView *card, CGFloat radius) { if (card) sg_surfacesIn++; }

@interface SGHarnessPalette : NSObject
@property (nonatomic, strong) UIColor *primary, *secondary, *tertiary, *accent, *hairline, *glass, *card;
@property (nonatomic) UIUserInterfaceStyle style;
@end
@implementation SGHarnessPalette @end

static SGHarnessPalette *sg_palette;
static SGRThemePalette *paletteForView(UIView *view) { return (SGRThemePalette *)sg_palette; }

#pragma mark - stand-ins of Spotify's classes

static char savedIconToken, plusIconToken, tuneIconToken, chevronIconToken;
static void *mockCheckAltFill = &savedIconToken;
void **mockCheckAltFillAddressor(void) asm("_$s16EncoreFoundation0A0O4IconC12checkAltFillAEvau");
void **mockCheckAltFillAddressor(void) { return &mockCheckAltFill; }

@interface SPTEncoreIconView : UIView { void *icon; }
@property (nonatomic, strong) UIColor *foregroundColor;
@property (nonatomic, strong) UIColor *activeForegroundColor;
- (id)renderIcon:(void *)value;
@end
@implementation SPTEncoreIconView
- (id)renderIcon:(void *)value {
    icon = value;
    CGSize size = CGSizeMake(value == mockCheckAltFill ? 2 : 3, 2);
    UIImage *image = value ? [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [ctx fillRect:(CGRect){CGPointZero, size}];
    }] : nil;
    id contents = (__bridge id)image.CGImage;
    self.layer.contents = contents;
    return contents;
}
@end

@interface SPTEncoreLabel : UIView
@property (nonatomic, strong) UILabel *internalLabel;
- (void)setSpotifyText:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color;
@end
@implementation SPTEncoreLabel
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.internalLabel = [UILabel new];
    self.internalLabel.accessibilityIdentifier = @"Encore.Label-internal";
    [self addSubview:self.internalLabel];
    return self;
}
- (void)setSpotifyText:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    if (!text.length) {
        self.internalLabel.attributedText = nil;
        self.internalLabel.text = @"";
        return;
    }
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:size weight:weight],
                            NSForegroundColorAttributeName: color};
    self.internalLabel.attributedText = [[NSAttributedString alloc] initWithString:text attributes:attrs];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.internalLabel.frame = self.bounds;
}
@end

@interface _TtC6Lottie19LottieAnimationView : UIView @end
@implementation _TtC6Lottie19LottieAnimationView @end

@interface _TtC16Encore_MotionKit25StateMicroInteractionView : UIView @end
@implementation _TtC16Encore_MotionKit25StateMicroInteractionView @end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView : UIView
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) UIControl *doneButton;
@property (nonatomic, strong) UILabel *doneLabel;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:0.9];
    self.gradient = [CAGradientLayer layer];
    self.gradient.colors = @[(__bridge id)UIColor.clearColor.CGColor, (__bridge id)UIColor.blackColor.CGColor];
    [self.layer addSublayer:self.gradient];
    self.doneButton = [[UIControl alloc] initWithFrame:CGRectZero];
    self.doneButton.accessibilityIdentifier = @"done-button";
    self.doneButton.backgroundColor = UIColor.whiteColor;
    self.doneLabel = [UILabel new];
    self.doneLabel.text = @"Done";
    self.doneLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.doneLabel.textColor = UIColor.blackColor;
    [self.doneButton addSubview:self.doneLabel];
    [self addSubview:self.doneButton];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.gradient.frame = self.bounds;
    self.doneButton.frame = CGRectMake((self.bounds.size.width - 76) / 2, 16, 76, 48);
    self.doneLabel.frame = self.doneButton.bounds;
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView : UIView
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) UITableView *list;
@property (nonatomic, strong) _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView *doneView;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat headerTop = 48, headerHeight = 32, doneHeight = 98;
    self.header.frame = CGRectMake(0, headerTop, self.bounds.size.width, headerHeight);
    self.list.frame = CGRectMake(0, headerTop + headerHeight, self.bounds.size.width, self.bounds.size.height - headerTop - headerHeight);
    self.doneView.frame = CGRectMake(0, self.bounds.size.height - doneHeight, self.bounds.size.width, doneHeight);
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView : UIView
@property (nonatomic, strong) UIControl *cancelButton, *doneTopButton, *topNewPlaylistButton;
@property (nonatomic, strong) _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *mainView;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.cancelButton.frame = rtl ? CGRectMake(width - 16 - 48, 24, 48, 32) : CGRectMake(16, 24, 48, 32);
    self.doneTopButton.frame = rtl ? CGRectMake(16, 24, 48, 32) : CGRectMake(width - 16 - 48, 24, 48, 32);
    self.topNewPlaylistButton.frame = rtl ? CGRectMake(16, 24, 96, 32) : CGRectMake(width - 16 - 96, 24, 96, 32);
    self.mainView.frame = CGRectMake(0, 24, width, self.bounds.size.height - 24);
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController : UIViewController @end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; }
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView : UITableView @end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView
- (void)layoutSubviews { [super layoutSubviews]; }
@end

@interface SPTEncoreTableViewCell : UITableViewCell @end
@implementation SPTEncoreTableViewCell
- (void)layoutSubviews { [super layoutSubviews]; }
@end

static const CGFloat kWidth = 390, kRowHeight = 64, kTextLeading = 76, kTextTrailing = 64, kArtSide = 48;
static const CGFloat kSpotifyTitle = 16, kSpotifySubtitle = 14, kSpotifyEyebrow = 12;

static UILabel *label(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    return label;
}

static CGRect leading(CGRect frame, CGFloat width, BOOL rtl) {
    if (rtl) frame.origin.x = width - CGRectGetMaxX(frame);
    return frame;
}

static UIButton *makeAddToButton(UIView **animationOut) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityIdentifier = @"Components.UI.AddToButton";
    button.accessibilityLabel = @"Add to playlist";
    button.accessibilityValue = @"Not added";
    button.accessibilityTraits = UIAccessibilityTraitButton;
    UIView *state = [[_TtC16Encore_MotionKit25StateMicroInteractionView alloc] initWithFrame:CGRectMake(-16, -16, 56, 56)];
    state.userInteractionEnabled = NO;
    UIView *anim = [[_TtC6Lottie19LottieAnimationView alloc] initWithFrame:state.bounds];
    [state addSubview:anim];
    [button addSubview:state];
    if (animationOut) *animationOut = anim;
    return button;
}

// Persistent row subtree reused in-place across Playlist (AddToButton), YourLibrary (CurationButton), Folder (chevron),
// NewPlaylist, and placeholder items without destroying/recreating `row`.
@interface SGHarnessCell : SPTEncoreTableViewCell
@property (nonatomic, strong) UIView *row, *skeleton, *iconArt, *addAnimation, *photoWrapper;
@property (nonatomic, strong) UIImageView *photoArt;
@property (nonatomic, strong) SPTEncoreLabel *eyebrowWrap, *titleWrap, *subtitleWrap;
@property (nonatomic, readonly) UILabel *eyebrow, *title, *subtitle;
@property (nonatomic, strong) UIButton *addButton;
@property (nonatomic, strong) UIControl *curationButton;
@property (nonatomic, strong) SPTEncoreIconView *curationIcon, *mixedIcon, *chevronIcon;
@property (nonatomic, copy) NSString *kind, *indicatorType;
@property (nonatomic, strong) id mixedNativeContents, chevronNativeContents;
@end
@implementation SGHarnessCell
- (UILabel *)eyebrow { return self.eyebrowWrap.internalLabel; }
- (UILabel *)title { return self.titleWrap.internalLabel; }
- (UILabel *)subtitle { return self.subtitleWrap.internalLabel; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) return nil;
    self.row = [UIView new];
    [self.contentView addSubview:self.row];

    self.skeleton = [UIView new];
    self.skeleton.backgroundColor = [UIColor colorWithWhite:0.3 alpha:1];
    [self.row addSubview:self.skeleton];

    self.photoWrapper = [UIView new];
    self.photoWrapper.accessibilityIdentifier = @"Encore.ImageView";
    self.photoArt = [UIImageView new];
    [self.photoWrapper addSubview:self.photoArt];
    [self.row addSubview:self.photoWrapper];

    self.iconArt = [UIView new];
    self.iconArt.backgroundColor = [UIColor colorWithRed:0x2A / 255.0 green:0x2A / 255.0 blue:0x2A / 255.0 alpha:1];
    self.iconArt.layer.cornerRadius = 4;
    [self.iconArt addSubview:[SPTEncoreIconView new]];
    [self.row addSubview:self.iconArt];

    self.eyebrowWrap = [SPTEncoreLabel new];
    self.titleWrap = [SPTEncoreLabel new];
    self.subtitleWrap = [SPTEncoreLabel new];
    [self.row addSubview:self.eyebrowWrap];
    [self.row addSubview:self.titleWrap];
    [self.row addSubview:self.subtitleWrap];

    self.mixedIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 0, 14, 14)];
    self.mixedIcon.accessibilityIdentifier = @"PlaylistCuration.PlaylistRowAddToPlaylist.MixedIcon";
    [self.row addSubview:self.mixedIcon];

    UIView *anim = nil;
    self.addButton = makeAddToButton(&anim);
    self.addAnimation = anim;
    [self.row addSubview:self.addButton];

    self.curationButton = [UIControl new];
    self.curationButton.accessibilityIdentifier = @"Components.UI.CurationButton";
    self.curationButton.accessibilityLabel = @"Save to Your Library";
    self.curationButton.accessibilityTraits = UIAccessibilityTraitButton;
    self.curationIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(10, 10, 24, 24)];
    [self.curationButton addSubview:self.curationIcon];
    [self.row addSubview:self.curationButton];

    self.chevronIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 0, 16, 16)];
    self.chevronIcon.accessibilityIdentifier = @"Components.UI.ChevronIcon";
    [self.row addSubview:self.chevronIcon];
    return self;
}

- (UIView *)activeArt {
    if ([self.kind isEqualToString:@"placeholder"]) return nil;
    return [self.kind isEqualToString:@"Playlist"] ? self.photoWrapper : self.iconArt;
}

- (void)configure:(NSDictionary *)item {
    self.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1];
    NSString *kind = item[@"kind"];
    self.kind = kind;
    BOOL placeholder = [kind isEqualToString:@"placeholder"];
    self.row.accessibilityIdentifier = placeholder ? nil : [kind stringByAppendingString:@".Row.AddToPlaylist"];
    self.skeleton.hidden = !placeholder;

    BOOL isPlaylist = [kind isEqualToString:@"Playlist"];
    self.photoWrapper.hidden = placeholder || !isPlaylist;
    self.iconArt.hidden = placeholder || isPlaylist;
    if (isPlaylist) {
        self.photoWrapper.layer.cornerRadius = 4;
        self.photoArt.layer.cornerRadius = 0;
    } else if ([kind isEqualToString:@"NewPlaylist"]) {
        self.iconArt.backgroundColor = [UIColor colorWithRed:0x2A / 255.0 green:0x2A / 255.0 blue:0x2A / 255.0 alpha:1];
        self.iconArt.layer.cornerRadius = 4;
    }

    NSString *eyebrow = item[@"eyebrow"], *title = item[@"title"], *subtitle = item[@"subtitle"];
    [self.eyebrowWrap setSpotifyText:eyebrow size:kSpotifyEyebrow weight:UIFontWeightRegular color:UIColor.grayColor];
    self.eyebrowWrap.hidden = !eyebrow.length;

    [self.titleWrap setSpotifyText:title size:kSpotifyTitle weight:UIFontWeightBold color:UIColor.whiteColor];
    self.titleWrap.hidden = !title.length;

    [self.subtitleWrap setSpotifyText:subtitle size:kSpotifySubtitle weight:UIFontWeightRegular color:UIColor.grayColor];
    self.subtitleWrap.hidden = !subtitle.length;

    BOOL hasMixed = [item[@"mixed"] boolValue];
    self.mixedIcon.hidden = !hasMixed;
    self.mixedNativeContents = hasMixed ? [self.mixedIcon renderIcon:&tuneIconToken] : [self.mixedIcon renderIcon:NULL];

    NSString *indicator = item[@"indicator"];
    self.indicatorType = indicator;
    BOOL saved = [item[@"saved"] boolValue];
    BOOL enabled = item[@"enabled"] ? [item[@"enabled"] boolValue] : YES;

    BOOL useAdd = [indicator isEqualToString:@"add"];
    self.addButton.hidden = !useAdd;
    self.addButton.enabled = enabled;
    self.addButton.selected = useAdd && saved;
    self.addButton.accessibilityValue = saved ? @"Added" : @"Not added";

    BOOL useCuration = [indicator isEqualToString:@"curation"];
    self.curationButton.hidden = !useCuration;
    self.curationButton.enabled = enabled;
    [self.curationIcon renderIcon:useCuration ? (saved ? mockCheckAltFill : &plusIconToken) : NULL];

    BOOL useChevron = [indicator isEqualToString:@"chevron"];
    self.chevronIcon.hidden = !useChevron;
    self.chevronNativeContents = useChevron ? [self.chevronIcon renderIcon:&chevronIconToken] : [self.chevronIcon renderIcon:NULL];

    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.row.frame = self.contentView.bounds;
    self.skeleton.frame = CGRectInset(self.row.bounds, 16, 16);
    CGRect artFrame = leading(CGRectMake(16, 8, kArtSide, kArtSide), width, rtl);
    self.photoWrapper.frame = artFrame;
    self.photoArt.frame = self.photoWrapper.bounds;
    self.iconArt.frame = artFrame;
    self.iconArt.subviews.firstObject.frame = CGRectMake(12, 12, 24, 24);
    CGFloat textWidth = width - kTextLeading - kTextTrailing;
    CGFloat titleTop = !self.eyebrowWrap.hidden ? 26 : !self.subtitleWrap.hidden ? 14 : 22;
    self.eyebrowWrap.frame = leading(CGRectMake(kTextLeading, 10, textWidth, 14), width, rtl);
    self.titleWrap.frame = leading(CGRectMake(kTextLeading, titleTop, textWidth, 20), width, rtl);
    self.subtitleWrap.frame = leading(CGRectMake(kTextLeading, 36, textWidth, 16), width, rtl);
    self.mixedIcon.frame = leading(CGRectMake(kTextLeading, 37, 14, 14), width, rtl);
    CGRect addTrailing = leading(CGRectMake(width - 16 - 24, 20, 24, 24), width, rtl);
    self.addButton.frame = addTrailing;
    self.addButton.subviews.firstObject.frame = CGRectMake(-16, -16, 56, 56);
    self.addAnimation.frame = CGRectMake(0, 0, 56, 56);
    CGRect curTrailing = leading(CGRectMake(width - 16 - 44, 10, 44, 44), width, rtl);
    self.curationButton.frame = curTrailing;
    self.curationIcon.frame = CGRectMake(10, 10, 24, 24);
    self.chevronIcon.frame = leading(CGRectMake(width - 16 - 16, 24, 16, 16), width, rtl);
}
@end

@interface SGHarnessList : NSObject <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSArray<NSDictionary *> *> *sections;
@property (nonatomic, strong) UIView *divider, *dividerLine, *searchHeader, *searchLine;
@end
@implementation SGHarnessList
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.searchHeader = [UIView new];
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(16, 8, kWidth - 32, 36)];
    [self.searchHeader addSubview:field];
    self.searchLine = [[UIView alloc] initWithFrame:CGRectMake(0, 51, kWidth, 1)];
    self.searchLine.backgroundColor = UIColor.grayColor;
    [self.searchHeader addSubview:self.searchLine];
    self.divider = [UIView new];
    UIView *inner = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 17)];
    self.dividerLine = [[UIView alloc] initWithFrame:CGRectMake(0, 8, kWidth, 0.67)];
    self.dividerLine.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    [inner addSubview:self.dividerLine];
    [self.divider addSubview:inner];
    return self;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    SGHarnessCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    [cell configure:self.sections[path.section][path.row]];
    return cell;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return section == 0 ? self.searchHeader : self.divider;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return section == 0 ? 52 : 17; }
@end

#pragma mark - checks

static BOOL sameFont(UIFont *font, CGFloat size, UIFontWeight weight) {
    return [font isEqual:[UIFont systemFontOfSize:size weight:weight]];
}

static NSArray<CALayer *> *ownLayers(UIView *view) {
    NSMutableArray *layers = [NSMutableArray array];
    for (CALayer *layer in view.layer.sublayers)
        if (![layer.delegate isKindOfClass:UIView.class]) [layers addObject:layer];
    return layers;
}

static CALayer *shownLine(UIView *view, NSString *what) {
    NSArray<CALayer *> *layers = ownLayers(view);
    CHECK(layers.count <= 1, @"%@: %lu lines of the redesign, want at most one", what, (unsigned long)layers.count);
    CALayer *line = layers.firstObject;
    return line.hidden ? nil : line;
}

static void checkFrame(CGRect got, CGRect want, NSString *what) {
    CHECK(CGRectEqualToRect(got, want), @"%@ at %@, want %@", what, NSStringFromCGRect(got), NSStringFromCGRect(want));
}

static NSArray<UIImageView *> *glyphsIn(UIView *host) {
    NSMutableArray<UIImageView *> *views = [NSMutableArray array];
    for (UIView *sub in host.subviews)
        if ([sub isKindOfClass:UIImageView.class]) [views addObject:(UIImageView *)sub];
    return views;
}

static UIColor *expectedAccent(void) { return sg_palette.accent ?: SGRAccent(); }
static UIColor *expectedPrimary(void) { return sg_palette.primary ?: SGRPrimary(); }
static UIColor *expectedSecondary(void) { return sg_palette.secondary ?: SGRSecondary(); }
static UIColor *expectedTertiary(void) { return sg_palette.tertiary ?: SGRTertiary(); }
static UIColor *expectedHairline(void) { return sg_palette.hairline ?: SGRHairline(); }

static void expectedIndicator(BOOL saved, CGFloat plainSize, NSString **symbolOut, CGFloat *sizeOut, UIImageSymbolWeight *weightOut, UIColor **tintOut) {
    if ([sg_mark isEqualToString:@"plain"]) {
        *symbolOut = saved ? @"checkmark" : @"plus";
        *sizeOut = plainSize;
        *weightOut = UIImageSymbolWeightBold;
        *tintOut = saved ? expectedAccent() : expectedSecondary();
    } else if ([sg_mark isEqualToString:@"dot"]) {
        *symbolOut = saved ? @"circle.fill" : @"circle";
        *sizeOut = saved ? 10 : 22;
        *weightOut = saved ? UIImageSymbolWeightMedium : UIImageSymbolWeightRegular;
        *tintOut = saved ? expectedAccent() : expectedTertiary();
    } else if ([sg_mark isEqualToString:@"heart"]) {
        *symbolOut = saved ? @"heart.fill" : @"heart";
        *sizeOut = 18;
        *weightOut = UIImageSymbolWeightMedium;
        *tintOut = saved ? expectedAccent() : expectedSecondary();
    } else {
        *symbolOut = saved ? @"checkmark.circle.fill" : @"circle";
        *sizeOut = 22;
        *weightOut = UIImageSymbolWeightRegular;
        *tintOut = saved ? expectedAccent() : expectedTertiary();
    }
}

static void checkGlyph(UIView *host, BOOL saved, BOOL enabled, CGFloat plainSize, NSString *what) {
    NSArray<UIImageView *> *views = glyphsIn(host);
    CHECK(views.count == 1, @"%@: %lu glyph views inside host, want exactly 1 (no double-draw)", what, (unsigned long)views.count);
    UIImageView *glyph = views.firstObject;
    NSString *symbol = nil;
    CGFloat size = 0;
    UIImageSymbolWeight weight = UIImageSymbolWeightRegular;
    UIColor *tint = nil;
    expectedIndicator(saved, plainSize, &symbol, &size, &weight, &tint);
    UIImageSymbolConfiguration *wantConfig = [[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]
        configurationWithTraitCollection:glyph.image.symbolConfiguration.traitCollection];
    CHECK(glyph.image && [glyph.image.description containsString:symbol],
          @"%@: glyph image %@, want symbol %@", what, glyph.image.description, symbol);
    if ([symbol isEqualToString:@"circle"])
        CHECK(![glyph.image.description containsString:@"circle.fill"] && ![glyph.image.description containsString:@"plus"],
              @"%@: unsaved circle matched wrong symbol %@", what, glyph.image.description);
    if ([symbol isEqualToString:@"heart"])
        CHECK(![glyph.image.description containsString:@"heart.fill"],
              @"%@: unsaved heart matched filled heart %@", what, glyph.image.description);
    if ([symbol isEqualToString:@"plus"])
        CHECK(![glyph.image.description containsString:@"circle"],
              @"%@: unsaved plus is circled %@", what, glyph.image.description);
    CHECK([glyph.image.symbolConfiguration isEqualToConfiguration:wantConfig],
          @"%@: symbol config %@, want %.0f pt weight %ld", what, glyph.image.symbolConfiguration, size, (long)weight);
    CHECK([glyph.tintColor isEqual:tint], @"%@: tint %@, want %@", what, glyph.tintColor, tint);
    CGFloat wantAlpha = enabled ? 1.0 : 0.4;
    CHECK(fabs(glyph.alpha - wantAlpha) < 0.01, @"%@: glyph alpha %.2f, want %.2f", what, glyph.alpha, wantAlpha);
    CHECK(!glyph.userInteractionEnabled && !glyph.isAccessibilityElement,
          @"%@: glyph took touches or exposed accessibility", what);
    CHECK(CGRectEqualToRect(glyph.frame, host.bounds),
          @"%@: glyph frame %@ != host bounds %@", what, NSStringFromCGRect(glyph.frame), NSStringFromCGRect(host.bounds));
    BOOL tagged = [glyph.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier];
    CHECK(tagged == saved, @"%@: accent identifier tagged=%d, want %d", what, tagged, saved);
}

static void checkIndicatorOnCell(SGHarnessCell *cell, NSDictionary *item, NSString *what) {
    NSString *indicator = item[@"indicator"];
    BOOL saved = [item[@"saved"] boolValue];
    BOOL enabled = item[@"enabled"] ? [item[@"enabled"] boolValue] : YES;
    if ([indicator isEqualToString:@"add"]) {
        CHECK(!cell.addButton.hidden && cell.addButton.userInteractionEnabled, @"%@: AddToButton lost hit target", what);
        CHECK(cell.addButton.isSelected == saved, @"%@: AddToButton selected mutated", what);
        CHECK([cell.addButton.accessibilityLabel isEqualToString:@"Add to playlist"] &&
              [cell.addButton.accessibilityValue isEqualToString:saved ? @"Added" : @"Not added"] &&
              (cell.addButton.accessibilityTraits & UIAccessibilityTraitButton),
              @"%@: AddToButton accessibility mutated", what);
        CHECK(cell.addAnimation.alpha == 0, @"%@: Spotify Lottie animation still visible (alpha %.2f)", what, cell.addAnimation.alpha);
        checkGlyph(cell.addButton, saved, enabled, 16, [what stringByAppendingString:@" AddToButton"]);
    } else if ([indicator isEqualToString:@"curation"]) {
        CHECK(!cell.curationButton.hidden && cell.curationButton.userInteractionEnabled, @"%@: CurationButton lost hit target", what);
        CHECK([cell.curationButton.accessibilityLabel isEqualToString:@"Save to Your Library"] &&
              (cell.curationButton.accessibilityTraits & UIAccessibilityTraitButton),
              @"%@: CurationButton accessibility mutated", what);
        CHECK(cell.curationIcon.layer.contents == nil, @"%@: Spotify CurationButton native contents still visible", what);
        checkGlyph(cell.curationIcon, saved, enabled, 24, [what stringByAppendingString:@" CurationButton"]);
    } else if ([indicator isEqualToString:@"chevron"]) {
        CHECK(!cell.chevronIcon.hidden && cell.chevronIcon.layer.contents == cell.chevronNativeContents && glyphsIn(cell.chevronIcon).count == 0,
              @"%@: folder chevron was altered", what);
    }
    if ([item[@"mixed"] boolValue]) {
        CHECK(!cell.mixedIcon.hidden && cell.mixedIcon.layer.contents == cell.mixedNativeContents && glyphsIn(cell.mixedIcon).count == 0,
              @"%@: MixedIcon (tune badge) was altered", what);
    }
}

static void checkRows(UITableView *list, SGHarnessList *data, BOOL rtl, NSString *pass) {
    UIColor *hairline = expectedHairline();
    for (SGHarnessCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        NSDictionary *item = data.sections[path.section][path.row];
        NSString *what = [NSString stringWithFormat:@"%@ %@ row %ld.%ld (%@)", pass, rtl ? @"rtl" : @"ltr", (long)path.section, (long)path.row,
                          item[@"title"] ?: @"placeholder"];
        CHECK(!cell.backgroundColor || CGColorGetAlpha(cell.backgroundColor.CGColor) == 0, @"%@: Spotify's base paint stays", what);
        BOOL between = path.row + 1 < [list numberOfRowsInSection:path.section];
        CALayer *line = shownLine(cell, what);
        if ([item[@"kind"] isEqualToString:@"placeholder"]) {
            CHECK(!line, @"%@: a placeholder keeps a hairline", what);
            CHECK(cell.addButton.hidden && cell.curationButton.hidden, @"%@: placeholder exposed a button", what);
            continue;
        }
        UIView *art = [cell activeArt];
        CHECK(art.layer.cornerRadius == 6 && [art.layer.cornerCurve isEqualToString:kCACornerCurveContinuous] && art.clipsToBounds,
              @"%@: artwork r=%.1f %@ clips=%d, want 6 continuous clipped", what, art.layer.cornerRadius, art.layer.cornerCurve, art.clipsToBounds);
        if ([item[@"kind"] isEqualToString:@"Playlist"]) {
            CHECK(cell.photoArt.layer.cornerRadius == 6 &&
                  [cell.photoArt.layer.cornerCurve isEqualToString:kCACornerCurveContinuous] &&
                  cell.photoArt.clipsToBounds,
                  @"%@: inner UIImageView under Encore.ImageView not clipped to r=6 continuous", what);
        }
        if ([item[@"kind"] isEqualToString:@"NewPlaylist"]) {
            CHECK(!cell.iconArt.backgroundColor || CGColorGetAlpha(cell.iconArt.backgroundColor.CGColor) == 0,
                  @"%@: NewPlaylist + tile kept stock opaque background %@", what, cell.iconArt.backgroundColor);
        }
        CHECK(sameFont(cell.title.font, 17, UIFontWeightRegular) && [cell.title.textColor isEqual:expectedPrimary()],
              @"%@: title %@ %@", what, cell.title.font, cell.title.textColor);
        if (cell.title.attributedText.length) {
            UIFont *attrFont = [cell.title.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
            UIColor *attrColor = [cell.title.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
            CHECK(sameFont(attrFont, 17, UIFontWeightRegular) && [attrColor isEqual:expectedPrimary()],
                  @"%@: title attributedText %@ %@", what, attrFont, attrColor);
        }
        if (item[@"subtitle"])
            CHECK(sameFont(cell.subtitle.font, 13, UIFontWeightRegular) && [cell.subtitle.textColor isEqual:expectedSecondary()],
                  @"%@: subtitle %@ %@", what, cell.subtitle.font, cell.subtitle.textColor);
        if (item[@"eyebrow"])
            CHECK(sameFont(cell.eyebrow.font, 12, UIFontWeightSemibold) && [cell.eyebrow.textColor isEqual:expectedSecondary()],
                  @"%@: Default line %@ %@", what, cell.eyebrow.font, cell.eyebrow.textColor);
        checkIndicatorOnCell(cell, item, what);
        if (!between) {
            CHECK(!line, @"%@: a section's last row keeps a hairline", what);
            continue;
        }
        CHECK(line != nil, @"%@: no hairline under a row followed by another", what);
        checkFrame(line.frame, rtl ? CGRectMake(16, kRowHeight - 0.5, kWidth - kTextLeading - 16, 0.5)
                                   : CGRectMake(kTextLeading, kRowHeight - 0.5, kWidth - kTextLeading - 16, 0.5),
                   [what stringByAppendingString:@" hairline"]);
        CHECK(CGColorEqualToColor(line.backgroundColor, hairline.CGColor), @"%@: hairline in another ink", what);
    }
}

static void checkDivider(SGHarnessList *data, NSString *pass) {
    CHECK(data.dividerLine.alpha == 0 && !data.dividerLine.userInteractionEnabled, @"%@: Spotify's full-width divider still shows", pass);
    CALayer *line = shownLine(data.divider, [pass stringByAppendingString:@" divider"]);
    CHECK(line != nil, @"%@: no hairline between the sections", pass);
    CHECK(fabs(line.frame.origin.x - 16) < 0.01 && fabs(line.frame.size.width - (kWidth - 32)) < 0.01 &&
          fabs(line.frame.size.height - 0.5) < 0.01 && fabs(line.frame.origin.y - 8.085) < 0.05,
          @"%@: divider hairline at %@, want x=16 w=%.0f h=0.5 y~8.09", pass, NSStringFromCGRect(line.frame), kWidth - 32);
    CHECK(CGColorEqualToColor(line.backgroundColor, expectedHairline().CGColor), @"%@: divider in another ink", pass);
    CHECK(data.searchLine.alpha == 1 && !shownLine(data.searchHeader, [pass stringByAppendingString:@" search header"]),
          @"%@: the search bar's header was restyled", pass);
}

typedef struct {
    UIViewController *controller;
    UIView *sheetView, *washWrapper, *container, *sheet;
    SPTEncoreLabel *titleWrap;
    UILabel *title, *action, *manageLabel, *cancelLabel, *doneTopLabel, *topNewPlaylistLabel;
    SPTEncoreIconView *manageIcon;
    _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView *doneView;
    UITableView *list;
    SGHarnessList *data;
} SGHarnessSheet;

static SGHarnessSheet makeSheet(UIWindow *window) {
    SGHarnessSheet sheet = {0};
    UIView *root = window.rootViewController.view;
    for (UIView *old in root.subviews) [old removeFromSuperview];
    for (UIViewController *child in [window.rootViewController.childViewControllers copy]) {
        [child willMoveToParentViewController:nil];
        [child.view removeFromSuperview];
        [child removeFromParentViewController];
    }

    UIView *sheetView = [[UIView alloc] initWithFrame:CGRectMake(0, 47, kWidth, 797)];
    sheetView.accessibilityIdentifier = @"sheet-view";
    sheetView.clipsToBounds = YES;

    UIView *washWrapper = [[UIView alloc] initWithFrame:sheetView.bounds];
    washWrapper.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:0.35];

    _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController *vc = [_TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController new];
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *container =
        [[_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView alloc] initWithFrame:sheetView.bounds];
    container.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:0.35];
    vc.view = container;

    container.cancelButton = [UIControl new];
    container.cancelButton.accessibilityIdentifier = @"Encore.Button.Tertiary";
    sheet.cancelLabel = label(@"Cancel", 12, UIFontWeightBold, UIColor.whiteColor);
    sheet.cancelLabel.frame = CGRectMake(0, 0, 48, 32);
    [container.cancelButton addSubview:sheet.cancelLabel];
    [container addSubview:container.cancelButton];

    container.doneTopButton = [UIControl new];
    container.doneTopButton.accessibilityIdentifier = @"Encore.Button.Tertiary";
    container.doneTopButton.hidden = YES;
    sheet.doneTopLabel = label(@"Done", 12, UIFontWeightBold, UIColor.whiteColor);
    sheet.doneTopLabel.frame = CGRectMake(0, 0, 48, 32);
    [container.doneTopButton addSubview:sheet.doneTopLabel];
    [container addSubview:container.doneTopButton];

    container.topNewPlaylistButton = [UIControl new];
    container.topNewPlaylistButton.accessibilityIdentifier = @"AddToPlaylist.TopBar.NewPlaylistButton";
    sheet.topNewPlaylistLabel = label(@"New playlist", 12, UIFontWeightBold, UIColor.greenColor);
    sheet.topNewPlaylistLabel.frame = CGRectMake(0, 0, 96, 32);
    [container.topNewPlaylistButton addSubview:sheet.topNewPlaylistLabel];
    [container addSubview:container.topNewPlaylistButton];

    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *main = [_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView new];
    main.header = [UIView new];
    main.header.accessibilityIdentifier = @"Components.UI.SavedInHeaderAddToPlaylist";
    sheet.titleWrap = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(16, 0, 200, 32)];
    [sheet.titleWrap setSpotifyText:@"Saved in" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    sheet.title = sheet.titleWrap.internalLabel;
    [main.header addSubview:sheet.titleWrap];

    UIControl *button = [[UIControl alloc] initWithFrame:CGRectMake(kWidth - 180, 0, 104, 32)];
    button.accessibilityIdentifier = @"SavedInHeaderAddToPlaylist.NewPlaylistButton";
    sheet.action = label(@"New playlist", 12, UIFontWeightBold, UIColor.greenColor);
    sheet.action.frame = button.bounds;
    [button addSubview:sheet.action];
    [main.header addSubview:button];

    UIControl *manage = [[UIControl alloc] initWithFrame:CGRectMake(kWidth - 72, 0, 56, 32)];
    manage.accessibilityIdentifier = @"SavedInHeaderAddToPlaylist.ManageDefaultsButton";
    sheet.manageIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 8, 16, 16)];
    sheet.manageLabel = label(@"Manage", 12, UIFontWeightRegular, UIColor.grayColor);
    sheet.manageLabel.frame = CGRectMake(20, 0, 36, 32);
    [manage addSubview:sheet.manageIcon];
    [manage addSubview:sheet.manageLabel];
    [main.header addSubview:manage];
    [main addSubview:main.header];

    sheet.data = [SGHarnessList new];
    sheet.data.sections = @[
        @[@{@"kind": @"Playlist", @"eyebrow": @"Default", @"title": @"Liked Songs", @"indicator": @"add", @"saved": @YES},
          @{@"kind": @"Playlist", @"title": @"all that is", @"subtitle": @"3.990 songs", @"indicator": @"add", @"saved": @YES, @"mixed": @YES},
          @{@"kind": @"YourLibrary", @"title": @"Your Library", @"subtitle": @"Saved", @"indicator": @"curation", @"saved": @YES}],
        @[@{@"kind": @"Playlist", @"title": @"zomra ta9ta7em", @"subtitle": @"32 songs", @"indicator": @"add", @"saved": @NO},
          @{@"kind": @"YourLibrary", @"title": @"Episodes", @"subtitle": @"Unsaved", @"indicator": @"curation", @"saved": @NO},
          @{@"kind": @"Folder", @"title": @"Demos lasmer", @"subtitle": @"3 playlists", @"indicator": @"chevron"},
          @{@"kind": @"NewPlaylist", @"title": @"New playlist"}],
    ];
    UITableView *list = [[_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    list.accessibilityIdentifier = @"AddToPlaylistTableView";
    list.rowHeight = kRowHeight;
    list.estimatedRowHeight = 0;
    list.estimatedSectionHeaderHeight = 0;
    list.sectionHeaderTopPadding = 0;
    list.separatorStyle = UITableViewCellSeparatorStyleNone;
    [list registerClass:SGHarnessCell.class forCellReuseIdentifier:@"row"];
    list.dataSource = sheet.data;
    list.delegate = sheet.data;
    main.list = list;
    [main addSubview:list];

    main.doneView = [_TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView new];
    [main addSubview:main.doneView];

    container.mainView = main;
    [container addSubview:main];

    [window.rootViewController addChildViewController:vc];
    [washWrapper addSubview:container];
    [sheetView addSubview:washWrapper];
    [root addSubview:sheetView];
    [vc didMoveToParentViewController:window.rootViewController];

    sheet.controller = vc;
    sheet.sheetView = sheetView;
    sheet.washWrapper = washWrapper;
    sheet.container = container;
    sheet.sheet = main;
    sheet.doneView = main.doneView;
    sheet.list = list;
    return sheet;
}

static void layOut(SGHarnessSheet sheet) {
    [sheet.container setNeedsLayout];
    [sheet.sheet setNeedsLayout];
    [sheet.list setNeedsLayout];
    [sheet.sheet.window layoutIfNeeded];
    [sheet.controller viewDidLayoutSubviews];
}

static NSString *snapshot(SGHarnessSheet sheet) {
    NSMutableString *state = [NSMutableString string];
    for (SGHarnessCell *cell in sheet.list.visibleCells) {
        UIImageView *addGlyph = glyphsIn(cell.addButton).firstObject;
        UIImageView *curGlyph = glyphsIn(cell.curationIcon).firstObject;
        [state appendFormat:@"%@|%@|%@|%.2f|%@|%@;", cell.title.font, cell.title.textColor, cell.subtitle.font, [cell activeArt].layer.cornerRadius,
         addGlyph.tintColor, curGlyph.tintColor];
        for (CALayer *layer in ownLayers(cell)) [state appendFormat:@"%@ %d;", NSStringFromCGRect(layer.frame), layer.hidden];
    }
    for (CALayer *layer in ownLayers(sheet.data.divider)) [state appendFormat:@"%@ %d;", NSStringFromCGRect(layer.frame), layer.hidden];
    [state appendFormat:@"%@|%@", sheet.title.font, sheet.action.font];
    return state;
}

static void checkInPlaceToggles(SGHarnessSheet sheet, NSString *pass) {
    // 1. AddToButton in-place saved <-> unsaved <-> disabled <-> hidden (without ATPTableView layout pass).
    SGHarnessCell *addCell = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    CHECK(addCell && [addCell.indicatorType isEqualToString:@"add"], @"%@: missing unsaved AddToButton row", pass);
    UIView *rowBefore = addCell.row;
    CGRect frameBefore = addCell.addButton.frame;

    // Simulate TouchDown + unsaved -> saved under Reduce Motion ON and OFF.
    sg_reduceMotion = YES;
    [addCell.addButton sendActionsForControlEvents:UIControlEventTouchDown];
    addCell.addButton.selected = YES;
    CHECK(addCell.addAnimation.alpha == 0 && CGAffineTransformIsIdentity(glyphsIn(addCell.addButton).firstObject.transform),
          @"%@: Reduce Motion left transform or Lottie visible", pass);
    checkGlyph(addCell.addButton, YES, YES, 16, [pass stringByAppendingString:@" in-place add->saved (RM)"]);

    addCell.addButton.selected = NO;
    checkGlyph(addCell.addButton, NO, YES, 16, [pass stringByAppendingString:@" in-place add->unsaved"]);

    sg_reduceMotion = NO;
    [addCell.addButton sendActionsForControlEvents:UIControlEventTouchDown];
    addCell.addButton.selected = YES;
    checkGlyph(addCell.addButton, YES, YES, 16, [pass stringByAppendingString:@" in-place add->saved"]);

    addCell.addButton.enabled = NO;
    CHECK(addCell.addAnimation.alpha == 0, @"%@: disabled AddToButton exposed Spotify Lottie", pass);
    checkGlyph(addCell.addButton, YES, NO, 16, [pass stringByAppendingString:@" in-place add disabled"]);

    addCell.addButton.enabled = YES;
    addCell.addButton.selected = NO;
    checkGlyph(addCell.addButton, NO, YES, 16, [pass stringByAppendingString:@" in-place add re-enabled"]);
    CHECK(addCell.row == rowBefore && CGRectEqualToRect(addCell.addButton.frame, frameBefore),
          @"%@: AddToButton frame or row subtree changed on toggle", pass);

    // 2. CurationButton in-place saved -> unsaved -> nil -> saved without recreating row subtree.
    SGHarnessCell *curCell = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    CHECK(curCell && [curCell.indicatorType isEqualToString:@"curation"], @"%@: missing saved CurationButton row", pass);
    UIView *curRowBefore = curCell.row;
    [curCell.curationIcon renderIcon:&plusIconToken];
    CHECK(curCell.curationIcon.layer.contents == nil, @"%@: CurationButton unsaved exposed native contents", pass);
    checkGlyph(curCell.curationIcon, NO, YES, 24, [pass stringByAppendingString:@" in-place curation->unsaved"]);

    [curCell.curationIcon renderIcon:NULL];
    CHECK(curCell.curationIcon.layer.contents == nil && glyphsIn(curCell.curationIcon).firstObject.alpha == 0,
          @"%@: CurationButton nil icon left stale glyph", pass);

    [curCell.curationIcon renderIcon:mockCheckAltFill];
    CHECK(curCell.curationIcon.layer.contents == nil, @"%@: CurationButton saved exposed native contents", pass);
    checkGlyph(curCell.curationIcon, YES, YES, 24, [pass stringByAppendingString:@" in-place curation->saved"]);
    CHECK(curCell.row == curRowBefore, @"%@: CurationButton row subtree changed on toggle", pass);
}

static void checkOutsideSheetUnchanged(UIWindow *window) {
    // On default preferences (SGRSavedMarkSpotify), AddToButton & CurationButton OUTSIDE Saved in sheet must stay Spotify's.
    if (![sg_mark isEqualToString:@"default"]) return;
    UIView *outside = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    [window addSubview:outside];
    UIView *anim = nil;
    UIButton *add = makeAddToButton(&anim);
    add.frame = CGRectMake(0, 0, 44, 44);
    add.selected = YES;
    [outside addSubview:add];
    [add setNeedsLayout];
    [add layoutIfNeeded];
    CHECK(anim.alpha == 1 && glyphsIn(add).count == 0, @"default Saved mark altered AddToButton outside Saved in sheet");

    UIControl *cur = [[UIControl alloc] initWithFrame:CGRectMake(44, 0, 44, 44)];
    cur.accessibilityIdentifier = @"Components.UI.CurationButton";
    SPTEncoreIconView *icon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(10, 10, 24, 24)];
    [cur addSubview:icon];
    [outside addSubview:cur];
    id native = [icon renderIcon:mockCheckAltFill];
    [icon setNeedsLayout];
    [icon layoutIfNeeded];
    CHECK(icon.layer.contents == native && glyphsIn(icon).count == 0, @"default Saved mark altered CurationButton outside Saved in sheet");
    [outside removeFromSuperview];
}

static void checkSheet(UIWindow *window, BOOL rtl) {
    window.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
    SGHarnessSheet sheet = makeSheet(window);
    layOut(sheet);
    HARNESS_AWAIT(sheet.list.visibleCells.count == 7);
    NSString *pass = [NSString stringWithFormat:@"%@/%@", sg_mark, rtl ? @"rtl" : @"ltr"];
    // Sheet dark washes cleared with optimized mode off; legacy installs SGRSheetPaneSurface.
    CHECK(!SGOptimizedModeActive(), @"%@: optimized mode should start inactive", pass);
    CHECK(CGColorGetAlpha(sheet.washWrapper.backgroundColor.CGColor) == 0 &&
          CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0,
          @"%@: stacked #1F1F1F@0.35 sheet washes not cleared", pass);
    // Top bar siblings outside ATPMainView (Cancel, Done, TopBar.NewPlaylistButton).
    CHECK(sameFont(sheet.cancelLabel.font, 17, UIFontWeightRegular) && [sheet.cancelLabel.textColor isEqual:expectedPrimary()],
          @"%@: top Cancel %@ %@", pass, sheet.cancelLabel.font, sheet.cancelLabel.textColor);
    CHECK(sameFont(sheet.doneTopLabel.font, 17, UIFontWeightSemibold) && [sheet.doneTopLabel.textColor isEqual:expectedAccent()],
          @"%@: top Done %@ %@", pass, sheet.doneTopLabel.font, sheet.doneTopLabel.textColor);
    CHECK(sameFont(sheet.topNewPlaylistLabel.font, 15, UIFontWeightSemibold) && [sheet.topNewPlaylistLabel.textColor isEqual:expectedAccent()],
          @"%@: top New playlist %@ %@", pass, sheet.topNewPlaylistLabel.font, sheet.topNewPlaylistLabel.textColor);
    // Header title (SPTEncoreLabel attributedText + overwrite persistence), NewPlaylistButton, ManageDefaultsButton.
    CHECK(sameFont(sheet.title.font, 20, UIFontWeightBold) && [sheet.title.textColor isEqual:expectedPrimary()],
          @"%@: header title %@ %@", pass, sheet.title.font, sheet.title.textColor);
    CHECK(sameFont([sheet.title.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL], 20, UIFontWeightBold) &&
          [[sheet.title.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:expectedPrimary()],
          @"%@: header title attributedText was not updated", pass);
    [sheet.titleWrap setSpotifyText:@"Saved in" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    CHECK(sameFont(sheet.title.font, 20, UIFontWeightBold) &&
          sameFont([sheet.title.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL], 20, UIFontWeightBold),
          @"%@: SPTEncoreLabel overwrite reset header title font", pass);
    CHECK(sameFont(sheet.action.font, 15, UIFontWeightSemibold) && [sheet.action.textColor isEqual:expectedAccent()],
          @"%@: New playlist %@ %@", pass, sheet.action.font, sheet.action.textColor);
    CHECK(sameFont(sheet.manageLabel.font, 15, UIFontWeightMedium) && [sheet.manageLabel.textColor isEqual:expectedSecondary()] &&
          [sheet.manageIcon.foregroundColor isEqual:expectedSecondary()] && [sheet.manageIcon.activeForegroundColor isEqual:expectedSecondary()],
          @"%@: ManageDefaultsButton label/icon not harmonized", pass);
    // Bottom ATPDoneButtonView: gradient hidden, done-button pill styled in accent with contrast label.
    CHECK(sheet.doneView.gradient.hidden && CGColorGetAlpha(sheet.doneView.backgroundColor.CGColor) == 0,
          @"%@: ATPDoneButtonView gradient/background not cleared", pass);
    CHECK(sheet.doneView.doneButton.layer.cornerRadius == 24 &&
          [sheet.doneView.doneButton.layer.cornerCurve isEqualToString:kCACornerCurveContinuous] &&
          sheet.doneView.doneButton.clipsToBounds &&
          [sheet.doneView.doneButton.backgroundColor isEqual:expectedAccent()] &&
          sameFont(sheet.doneView.doneLabel.font, 17, UIFontWeightSemibold),
          @"%@: ATPDoneButtonView done-button not styled as accent pill", pass);

    checkRows(sheet.list, sheet.data, rtl, @"first");
    checkDivider(sheet.data, pass);

    NSString *before = snapshot(sheet);
    layOut(sheet);
    CHECK([snapshot(sheet) isEqualToString:before], @"%@: a second pass changed the sheet:\n%@\n%@", pass, before, snapshot(sheet));

    checkInPlaceToggles(sheet, pass);

    // Remember cell -> row pointers so we prove cell reuse happens in-place without recreating row subtrees.
    NSMapTable<SGHarnessCell *, UIView *> *rowsByCell = [NSMapTable strongToWeakObjectsMapTable];
    for (SGHarnessCell *cell in sheet.list.visibleCells) [rowsByCell setObject:cell.row forKey:cell];

    sheet.data.sections = @[
        @[@{@"kind": @"placeholder"},
          @{@"kind": @"Playlist", @"title": @"forgotten songs", @"subtitle": @"42 songs", @"indicator": @"add", @"saved": @NO, @"mixed": @YES},
          @{@"kind": @"YourLibrary", @"title": @"Liked Episodes", @"subtitle": @"Saved", @"indicator": @"curation", @"saved": @YES}],
        @[@{@"kind": @"Playlist", @"eyebrow": @"Default", @"title": @"Liked Songs", @"indicator": @"add", @"saved": @YES},
          @{@"kind": @"NewPlaylist", @"title": @"New playlist"},
          @{@"kind": @"Folder", @"title": @"Demos lasmer", @"subtitle": @"3 playlists", @"indicator": @"chevron"},
          @{@"kind": @"Playlist", @"title": @"Offline mix", @"subtitle": @"18 songs", @"indicator": @"add", @"saved": @NO, @"enabled": @NO}],
    ];
    [sheet.list reloadData];
    layOut(sheet);
    HARNESS_AWAIT(sheet.list.visibleCells.count == 7);
    NSUInteger preserved = 0;
    for (SGHarnessCell *cell in sheet.list.visibleCells) {
        UIView *prior = [rowsByCell objectForKey:cell];
        if (prior) {
            CHECK(cell.row == prior, @"%@: reused cell recreated its row subtree", pass);
            preserved++;
        }
    }
    CHECK(preserved > 0, @"%@: reloadData did not reuse any existing cell", pass);
    checkRows(sheet.list, sheet.data, rtl, @"reused");
    checkDivider(sheet.data, [pass stringByAppendingString:@" reused"]);

    // Dynamic contrast update reaches hairlines AND unsaved selection indicators.
    sg_contrast = YES;
    layOut(sheet);
    checkRows(sheet.list, sheet.data, rtl, @"contrast");
    checkDivider(sheet.data, [pass stringByAppendingString:@" contrast"]);
    sg_contrast = NO;

    // Reduce Transparency and Optimized Mode on modern each apply solid sheet backing without leaking into normal passes.
    if ([sg_mode isEqualToString:@"modern"]) {
        CHECK(!SGOptimizedModeActive() && CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0.0,
              @"%@: normal modern pass expected transparent container with optimized mode off", pass);

        sg_reduceTransparency = YES;
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 1.0,
              @"%@: Reduce Transparency did not apply solid container fill on modern", pass);
        sg_reduceTransparency = NO;
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0.0,
              @"%@: clearing Reduce Transparency left stale container fill", pass);

        sg_lowPower = YES;
        CHECK(SGOptimizedModeActive(), @"%@: Low Power Mode did not activate optimized mode", pass);
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 1.0,
              @"%@: Low Power optimized mode did not apply solid container fill on modern", pass);
        sg_lowPower = NO;
        CHECK(!SGOptimizedModeActive(), @"%@: clearing Low Power Mode left optimized mode active", pass);
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0.0,
              @"%@: clearing Low Power optimized mode left stale container fill", pass);

        sg_thermalState = NSProcessInfoThermalStateFair;
        CHECK(SGOptimizedModeActive(), @"%@: elevated thermal state did not activate optimized mode", pass);
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 1.0,
              @"%@: thermal optimized mode did not apply solid container fill on modern", pass);
        sg_thermalState = NSProcessInfoThermalStateNominal;
        CHECK(!SGOptimizedModeActive(), @"%@: clearing thermal state left optimized mode active", pass);
        layOut(sheet);
        CHECK(CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0.0,
              @"%@: clearing thermal optimized mode left stale container fill", pass);
    }

    // Theme palette update (SGRThemeForView) reaches container, top bar, header, Done pill, rows, hairlines, AND indicators.
    sg_palette = [SGHarnessPalette new];
    sg_palette.primary = [UIColor colorWithRed:0.95 green:0.92 blue:0.88 alpha:1];
    sg_palette.secondary = [UIColor colorWithRed:0.75 green:0.70 blue:0.65 alpha:1];
    sg_palette.tertiary = [UIColor colorWithRed:0.55 green:0.50 blue:0.45 alpha:1];
    sg_palette.accent = [UIColor colorWithRed:0.20 green:0.65 blue:0.95 alpha:1];
    sg_palette.hairline = [UIColor colorWithRed:0.40 green:0.35 blue:0.30 alpha:0.30];
    sg_palette.glass = [UIColor colorWithRed:0.14 green:0.12 blue:0.10 alpha:1];
    sg_palette.card = [UIColor colorWithRed:0.18 green:0.16 blue:0.14 alpha:1];
    sg_palette.style = UIUserInterfaceStyleDark;
    SGRThemeForView = paletteForView;
    layOut(sheet);
    CHECK([sheet.title.textColor isEqual:sg_palette.primary] && [sheet.action.textColor isEqual:sg_palette.accent] &&
          [sheet.topNewPlaylistLabel.textColor isEqual:sg_palette.accent] && [sheet.cancelLabel.textColor isEqual:sg_palette.primary] &&
          [sheet.doneView.doneButton.backgroundColor isEqual:sg_palette.accent],
          @"%@: theme palette did not repaint header/top bar/Done pill", pass);
    checkRows(sheet.list, sheet.data, rtl, @"themed");
    checkDivider(sheet.data, [pass stringByAppendingString:@" themed"]);
    SGRThemeForView = NULL;
    sg_palette = nil;
    layOut(sheet);
    checkRows(sheet.list, sheet.data, rtl, @"unthemed");
}

static void run(UIWindow *window) {
    window.traitOverrides.displayScale = 2;
    SGRSavedMark wantMark = [sg_mark isEqualToString:@"plain"] ? SGRSavedMarkPlainCheck
                          : [sg_mark isEqualToString:@"dot"] ? SGRSavedMarkDot
                          : [sg_mark isEqualToString:@"heart"] ? SGRSavedMarkHeart
                          : SGRSavedMarkSpotify;
    CHECK(SGRSavedMarkChosen() == wantMark, @"launch Saved mark %ld, want %ld (%@)", (long)SGRSavedMarkChosen(), (long)wantMark, sg_mark);
    checkOutsideSheetUnchanged(window);
    checkSheet(window, NO);
    checkSheet(window, YES);
    BOOL legacy = [sg_mode isEqualToString:@"legacy"];
    CHECK(legacy ? sg_sheetPaneSurfaces > 0 : sg_sheetPaneSurfaces == 0,
          @"%@: SGRSheetPaneSurface called %lu times", sg_mode, (unsigned long)sg_sheetPaneSurfaces);
    CHECK(legacy ? sg_identifiedControls > 0 : sg_identifiedControls == 0,
          @"%@: header controls glassed %lu times", sg_mode, (unsigned long)sg_identifiedControls);
    CHECK(legacy ? sg_flatBoxes > 0 && !sg_addBoxes : sg_addBoxes > 0 && !sg_flatBoxes,
          @"%@: New playlist's tile took %lu flat and %lu rounded glass", sg_mode, (unsigned long)sg_flatBoxes, (unsigned long)sg_addBoxes);
    NSString *label = [sg_mark isEqualToString:@"default"] ? sg_mode : sg_mark;
    printf("[harness] saved-in-sheet %s: %lu checks passed\n", label.UTF8String, (unsigned long)sg_checks);
    fflush(stdout);
    exit(0);
}

@interface SavedInSheetApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SavedInSheetApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kWidth, 844)];
    self.window.rootViewController = [UIViewController new];
    HarnessWhen(@"saved-in sheet window joined its scene", ^BOOL { return self.window.windowScene != nil; }, ^{
        run(self.window);
    });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        sg_mode = harnessArg(@"harness.mode");
        sg_mark = harnessArg(@"harness.mark") ?: @"default";
        if (![@[@"modern", @"legacy"] containsObject:sg_mode ?: @""] ||
            ![@[@"default", @"plain", @"dot", @"heart"] containsObject:sg_mark]) {
            fprintf(stderr, "usage: -harness.mode modern|legacy -harness.mark default|plain|dot|heart\n");
            return 2;
        }
        installPowerModeDoubles();
        pinPowerModeDefaults();
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SavedInSheetApp.class));
    }
}