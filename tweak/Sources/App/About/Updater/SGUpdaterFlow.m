#import "SGUpdaterFlow.h"
#import "SGUpdaterViews.h"
#import "SGUpdaterCertificate.h"
#import "SGUpdaterKit.h"
#import "SGUpdaterOTA.h"
#import "Signer/SGUpdaterSigner.h"
#import "../About.h"
#import "Core/SGCore.h"
#import "App/Onboarding/Onboarding.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static BOOL removeWork(NSURL *url) {
    NSError *error = nil;
    return [NSFileManager.defaultManager removeItemAtURL:url error:&error] ||
        ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileNoSuchFileError);
}

static dispatch_queue_t updateQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("Retrine.updater", DISPATCH_QUEUE_SERIAL);
        dispatch_async(queue, ^{ removeWork(SGUpdaterWorkRoot()); });
    });
    return queue;
}

// File providers may move or hydrate the selected file. Keep access open only for the coordinated read.
static BOOL readDocument(NSURL *url, BOOL (^read)(NSURL *)) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    __block BOOL success = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *local) {
        success = read(local);
    }];
    if (scoped) [url stopAccessingSecurityScopedResource];
    return success;
}

static NSString *importMessage(SGUpdaterImportError error) {
    switch (error) {
        case SGUpdaterImportNone: return nil;
        case SGUpdaterImportP12:
            return SGL(@"updater.import_p12", @"Check the .p12 password or export the signing identity again with its private key.");
        case SGUpdaterImportProfile:
            return SGL(@"updater.import_profile", @"Choose a valid, unexpired iOS provisioning profile signed by Apple.");
        case SGUpdaterImportCertificate:
            return SGL(@"updater.import_certificate", @"Choose a .p12 with one valid signing certificate that matches this profile.");
        case SGUpdaterImportTrust:
            return SGL(@"updater.import_trust", @"Could not verify the certificate chain. Connect to the internet or include the Apple WWDR intermediate in the .p12.");
        case SGUpdaterImportAccess:
            return SGL(@"updater.import_access", @"This app cannot access its private Keychain group. Check the app’s signing entitlements.");
        case SGUpdaterImportKeychain:
            return SGL(@"updater.import_keychain", @"Could not save to Keychain. Set a device passcode, unlock the device and try again.");
    }
}

static NSString *expiryDate(SGUpdaterCertificate *certificate) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = SGLanguageLocale();
    format.dateStyle = NSDateFormatterMediumStyle;
    return [format stringFromDate:certificate.expiration];
}

static NSString *certificateDetails(SGUpdaterCertificate *certificate) {
    NSDictionary *types = @{
        @"development": SGL(@"updater.development", @"Development"),
        @"adhoc": SGL(@"updater.adhoc", @"Ad Hoc"),
        @"enterprise": SGL(@"updater.enterprise", @"Enterprise"),
        @"store": SGL(@"updater.store", @"App Store")
    };
    return [NSString stringWithFormat:SGL(@"updater.details", @"%@ · Expires %@\nBundle IDs: %@"),
        types[certificate.kind], expiryDate(certificate), certificate.pattern];
}

// "iPhone Distribution: Example Inc. (A1B2C3D4E5)" is Apple's certificate type, the holder and the team.
static NSString *holder(SGUpdaterCertificate *certificate) {
    NSString *name = certificate.name;
    for (NSString *noise in @[@"\\A(?:Apple|iPhone|iOS) [A-Za-z ]+: *", @" *\\([A-Z0-9]{10}\\)\\z"])
        name = [name stringByReplacingOccurrencesOfString:noise withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, name.length)];
    return name.length ? name : certificate.name;
}

static UIButton *actionButton(NSString *title, id target, SEL action) {
    UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
    config.title = title;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = attributes.mutableCopy;
        styled[NSFontAttributeName] = SGPageFont(14, YES);
        return styled;
    };
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}

static void paintButton(UIButton *button, UIColor *fill, UIColor *ink) {
    UIButtonConfiguration *config = button.configuration;
    config.baseBackgroundColor = fill;
    config.baseForegroundColor = ink;
    button.configuration = config;
}

static SGUpdateButton *choice(NSString *title, NSString *symbol, BOOL picker) {
    UIView *end = picker ? SGSymbolView(@"chevron.up.chevron.down", 11, UIImageSymbolWeightSemibold, 16) : SGChevronView();
    SGUpdateButton *button = [[SGUpdateButton alloc] initWithRow:[[SGUpdateRow alloc] initWithTitle:title symbol:symbol end:end]];
    button.accessibilityLabel = title;
    button.showsMenuAsPrimaryAction = picker;
    return button;
}

static BOOL validBundle(NSString *bundle) {
    return bundle.length && bundle.length <= 255 &&
        [bundle rangeOfString:@"\\A[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+\\z" options:NSRegularExpressionSearch].location == 0;
}

@interface SGUpdaterFlow () <UIDocumentPickerDelegate>
@end

@implementation SGUpdaterFlow {
    __weak UITableViewController<SGUpdaterNotes> *_page;
    SGUpdateButton *_release, *_notes, *_spotify, *_certificate, *_bundleChoice;
    UIButton *_cancel, *_proceed;
    UILabel *_status;
    UIStackView *_stack, *_remarks, *_activity;
    NSArray<SGUpdateRow *> *_toggles;
    SGUpdateNote *_warning, *_hint;
    SGUpdateCard *_releaseCard, *_signing, *_preferences;
    UIActivityIndicatorView *_spinner;
    SGInstallSlider *_slide;
    UIProgressView *_bar;
    NSArray<SGUpdateRelease *> *_releases;
    NSString *_version, *_bundle;
    NSArray<SGUpdaterCertificate *> *_certificates;   // nil until the Keychain has been read
    SGUpdaterCertificate *_selected;
    NSURL *_ipa;
    NSString *_spotifyVersion;
    void (^_picked)(NSURL *);
    NSProgress *_progress;
    UIBackgroundTaskIdentifier _background;
    NSString *_waitingVersion;
    BOOL _delivering;
    void (^_pending)(SGUpdaterFlow *, BOOL);
    BOOL _resizePending;
}

+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{ updateQueue(); });
}

- (instancetype)initWithPage:(UITableViewController<SGUpdaterNotes> *)page switches:(NSArray<SGModRow *> *)switches {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) return nil;
    _page = page;
    _background = UIBackgroundTaskInvalid;
    self.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    self.isAccessibilityElement = NO;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _release = choice(nil, @"arrow.clockwise", YES);
    _release.accessibilityLabel = SGL(@"updater.release", @"Retrine version");
    _notes = choice(SGL(@"settings.mod.whats_new.title", @"What's New"), @"doc.text", NO);
    [_notes addTarget:self action:@selector(showNotes) forControlEvents:UIControlEventTouchUpInside];
    _releaseCard = [[SGUpdateCard alloc] initWithRows:@[_release, _notes]];

    _certificate = choice(nil, @"checkmark.seal", NO);
    [_certificate addTarget:self action:@selector(openCertificates) forControlEvents:UIControlEventTouchUpInside];
    _bundleChoice = choice(SGL(@"updater.bundle", @"Bundle ID"), @"tag", YES);
    _bundleChoice.row.truncation = NSLineBreakByTruncatingMiddle;
    _bundle = NSBundle.mainBundle.bundleIdentifier;
    _spotify = choice(@"Spotify", @"music.note", YES);
    _signing = [[SGUpdateCard alloc] initWithRows:@[_certificate, _bundleChoice, _spotify]];
    _warning = [SGUpdateNote new];
    _hint = [SGUpdateNote new];
    _remarks = SGUpdateStack(@[_warning, _hint], 6);
    _remarks.layoutMargins = UIEdgeInsetsMake(0, 16, 0, 16);
    _remarks.layoutMarginsRelativeArrangement = YES;

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [_spinner setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _status = [UILabel new];
    _status.font = SGTitleFont();
    _status.adjustsFontForContentSizeCategory = YES;
    _status.numberOfLines = 0;
    UIStackView *state = SGUpdateStack(@[_spinner, _status], 10);
    state.axis = UILayoutConstraintAxisHorizontal;
    state.alignment = UIStackViewAlignmentCenter;
    _bar = [UIProgressView new];
    _cancel = actionButton(SGL(@"common.cancel", @"Cancel"), self, @selector(cancel));
    _proceed = actionButton(SGL(@"updater.continue", @"Continue without these features"), self, @selector(proceed));
    _activity = SGUpdateStack(@[state, _bar, _proceed, _cancel], 12);
    _activity.layoutMargins = UIEdgeInsetsMake(16, 16, 16, 16);
    _activity.layoutMarginsRelativeArrangement = YES;
    _slide = [SGInstallSlider new];
    [_slide addTarget:self action:@selector(slid) forControlEvents:UIControlEventTouchUpInside];
    [_slide addTarget:self action:@selector(resetSlide) forControlEvents:UIControlEventTouchCancel | UIControlEventTouchUpOutside];

    NSMutableArray<SGUpdateRow *> *toggles = [NSMutableArray array];
    for (SGModRow *row in switches) {
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = row.title;
        toggle.on = SGFlag(row.key, row.defaultOn);
        [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
            BOOL on = [(UISwitch *)action.sender isOn];
            SGSetEnabled(row.key, on);
            if (row.changed) row.changed(on);
        }] forControlEvents:UIControlEventValueChanged];
        NSString *symbol = [row.key isEqual:SGKeyUpdateBetas] ? @"testtube.2" : @"bell";
        [toggles addObject:[[SGUpdateRow alloc] initWithTitle:row.title symbol:symbol end:toggle]];
    }
    _toggles = toggles;
    _preferences = [[SGUpdateCard alloc] initWithRows:toggles];

    _stack = SGUpdateStack(@[_releaseCard, _signing, _remarks, _activity, _slide, _preferences], SGSectionGap);
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_stack];
    UIView *guide = self.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [_stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],
        [_stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
        [_stack.topAnchor constraintEqualToAnchor:guide.topAnchor],
        [_stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(restyle)
                                               name:SGPageThemeDidChange object:nil];
    [self updateSpotify];
    [self restyle];
    dispatch_async(updateQueue(), ^{
        NSArray *available = SGUpdaterCertificate.all;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_certificates = available ?: @[];
            self->_selected = available.firstObject;
            [self updateCertificates];
        });
    });
    return self;
}

- (void)restyle {
    for (SGUpdateCard *card in @[_releaseCard, _signing, _preferences]) [card restyleWithSeparator:_page.tableView.separatorColor];
    _activity.backgroundColor = SGCardBackground();
    _activity.layer.cornerRadius = _signing.layer.cornerRadius;
    _activity.layer.cornerCurve = kCACornerCurveContinuous;
    _spinner.color = SGGrey();
    _bar.progressTintColor = SGAccentFill();
    _bar.trackTintColor = SGUpdateFill();
    paintButton(_proceed, SGAccentFill(), SGOnAccent());
    paintButton(_cancel, SGUpdateFill(), SGPagePrimary());
    [_slide restyle];
    [self updateSummary];
    [self updateCertificates];
}

// A label wraps by the width it was last laid out at, and one that was hidden or empty has had none: lay the text out
// at this width before asking how tall it is.
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(UILayoutPriority)horizontal verticalFittingPriority:(UILayoutPriority)vertical {
    if (CGRectGetWidth(self.bounds) != size.width) self.bounds = CGRectMake(0, 0, size.width, CGRectGetHeight(self.bounds));
    [self layoutIfNeeded];
    return [super systemLayoutSizeFittingSize:size withHorizontalFittingPriority:horizontal verticalFittingPriority:vertical];
}

- (void)resize {
    if (!self.window || _resizePending) return;
    _resizePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_resizePending = NO;
        UITableView *table = self->_page.tableView;
        if ([table indexPathForCell:self]) [UIView performWithoutAnimation:^{
            [table performBatchUpdates:nil completion:nil];
        }];
    });
}

- (SGUpdateRelease *)currentRelease {
    for (SGUpdateRelease *release in _releases) {
        if ([_version isEqual:release.version]) return release;
    }
    return nil;
}

- (void)showNotes { [_page showNotesForRelease:self.currentRelease]; }

- (void)setReleases:(NSArray<SGUpdateRelease *> *)releases {
    BOOL latest = [_version isEqual:_releases.firstObject.version];
    _releases = releases;
    [self selectRelease:latest && !_progress ? releases.firstObject : self.currentRelease ?: releases.firstObject];
}

- (void)selectRelease:(SGUpdateRelease *)selected {
    _version = selected.version;
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGUpdateRelease *release in _releases) {
        UIAction *pick = [UIAction actionWithTitle:release.version image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (owner && [owner->_releases containsObject:release]) [owner selectRelease:release];
        }];
        pick.subtitle = release.prerelease ? SGL(@"updater.beta", @"Beta") : SGL(@"updater.stable", @"Stable");
        if (release == selected) pick.state = UIMenuElementStateOn;
        [actions addObject:pick];
    }
    _release.menu = [UIMenu menuWithChildren:actions];
    _release.row.title = [@"Retrine " stringByAppendingString:_version ?: @(SG_VERSION)];
    [self updateSummary];
    [self validate];
    [self resize];
}

- (void)updateSummary {
    NSString *issue = SGUpdateCheckIssue(), *checking = SGL(@"settings.mod.update.status.checking", @"checking…");
    BOOL newer = SGUpdateIsNewer(_version), older = _version && SGVersionIsNewer(@(SG_VERSION), _version);
    NSString *format = newer ? SGL(@"updater.newer", @"Update available · %@") :
        older ? SGL(@"updater.older", @"Older version · %@") : SGL(@"updater.running", @"Installed · %@");
    NSString *channel = self.currentRelease.prerelease ? SGL(@"updater.beta", @"Beta") : SGL(@"updater.stable", @"Stable");
    NSString *text = issue ?: (_version ? [NSString stringWithFormat:format, channel] :
                                         SGL(@"updater.no_release", @"Check for releases first"));
    SGUpdateRow *row = _release.row;
    row.symbol = issue || !_version ? @"arrow.clockwise" : newer ? @"arrow.down.circle.fill" :
        older ? @"clock.arrow.circlepath" : @"checkmark.circle.fill";
    row.statusColor = [issue isEqual:checking] ? SGGrey() : issue ? SGRed() : SGAccentMark();
    _release.accessibilityValue = [NSString stringWithFormat:@"%@, %@", _version ?: @(SG_VERSION), text];
    if ([row.subtitle isEqual:text]) return;
    row.subtitle = text;
    [self resize];
}

- (void)updateSpotify {
    NSString *current = SGSpotifyVersion();
    _spotify.row.value = _spotify.accessibilityValue = _spotifyVersion ?: current;
    __weak typeof(self) weakSelf = self;
    UIAction *installed = [UIAction actionWithTitle:[NSString stringWithFormat:SGL(@"updater.installed", @"Installed (%@)"), current]
        image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (!owner) return;
            owner->_ipa = nil;
            owner->_spotifyVersion = nil;
            [owner updateSpotify];
        }];
    installed.state = _ipa ? UIMenuElementStateOff : UIMenuElementStateOn;
    UIAction *local = [UIAction actionWithTitle:SGL(@"updater.pick_ipa", @"Choose a decrypted Spotify .ipa")
        image:nil identifier:nil handler:^(UIAction *action) {
            [weakSelf pick:@"ipa" completion:^(NSURL *url) { [weakSelf inspectIPA:url]; }];
        }];
    local.state = _ipa ? UIMenuElementStateOn : UIMenuElementStateOff;
    _spotify.menu = [UIMenu menuWithChildren:@[installed, local]];
    [self validate];
}

- (void)updateCertificates {
    SGUpdateRow *row = _certificate.row;
    BOOL none = _certificates && !_selected;
    NSString *title = none ? SGL(@"updater.add", @"Add certificate") : SGL(@"updater.certificate", @"Certificate");
    row.title = _certificate.accessibilityLabel = title;
    row.titleColor = none ? SGAccentMark() : nil;
    row.subtitle = none ? SGL(@"updater.files", @"Choose a .p12 and its .mobileprovision file") :
        _selected ? [NSString stringWithFormat:SGL(@"updater.expires", @"Expires %@"), expiryDate(_selected)] : nil;
    row.value = _selected ? holder(_selected) : nil;
    [self chooseBundle:_bundle];
    [self resize];
}

- (NSString *)certificateWarning {
    if (_selected && !_selected.canKeepExtensions) return SGL(@"updater.widgets", @"Widgets will not be preserved");
    if (_ipa || (_selected && !_selected.needsWidgetCheck && !_selected.canKeepWidgets))
        return SGL(@"updater.no_spotify_widget", @"This installation will not include the Spotify widget.");
    return nil;
}

- (void)openCertificates {
    if (!_selected) {
        [self addCertificate];
        return;
    }
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"updater.certificate", @"Certificate") intro:nil sections:@[] footer:nil];
    [page updateIntro:nil sections:[self certificateSectionsOn:page]];
    __weak SGModPage *weakPage = page;
    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakPage dismissViewControllerAnimated:YES completion:nil]; }]];
    page.navigationItem.leftBarButtonItem = close;
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:page];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(sheet);
    if (SGPageColors) {
        sheet.overrideUserInterfaceStyle = SGPageColors.style;
        sheet.presentationController.overrideTraitCollection = [UITraitCollection traitCollectionWithUserInterfaceStyle:SGPageColors.style];
    }
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    [_page presentViewController:sheet animated:YES completion:nil];
}

// Every certificate in full, a checkmark against the one in use; the file pickers and the question before a removal
// come up over the installer, once the sheet is away.
- (NSArray<SGModSection *> *)certificateSectionsOn:(SGModPage *)page {
    __weak typeof(self) weakSelf = self;
    __weak SGModPage *weakPage = page;
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (SGUpdaterCertificate *certificate in _certificates) {
        SGModRow *row = SGActionRow(certificate.name, certificateDetails(certificate), ^{
            typeof(self) owner = weakSelf;
            if (!owner) return;
            owner->_selected = certificate;
            [owner updateCertificates];
            [weakPage updateIntro:nil sections:[owner certificateSectionsOn:weakPage]];
        });
        row.checked = ^BOOL {
            typeof(self) owner = weakSelf;
            return owner && owner->_selected == certificate;
        };
        [rows addObject:row];
    }
    void (^leave)(dispatch_block_t) = ^(dispatch_block_t then) { [weakPage dismissViewControllerAnimated:YES completion:then]; };
    return @[
        SGNotedSection(nil, rows, self.certificateWarning),
        SGSection(nil, @[
            SGActionRow(SGL(@"updater.add", @"Add certificate"), SGL(@"updater.files", @"Choose a .p12 and its .mobileprovision file"),
                        ^{ leave(^{ [weakSelf addCertificate]; }); }),
            SGEraseRow(SGL(@"updater.remove", @"Remove selected certificate"), nil, ^{ leave(^{ [weakSelf confirmRemoval]; }); }),
        ]),
    ];
}

- (void)chooseBundle:(NSString *)bundle {
    _bundle = bundle;
    _bundleChoice.row.value = _bundleChoice.accessibilityValue = bundle;
    NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSetWithObject:NSBundle.mainBundle.bundleIdentifier];
    NSString *pattern = _selected.pattern;
    if ([pattern hasSuffix:@".*"]) pattern = [[pattern substringToIndex:pattern.length - 1] stringByAppendingString:@"retrine"];
    if (validBundle(pattern)) [ids addObject:pattern];
    [ids addObject:bundle];
    __weak typeof(self) weakSelf = self;
    NSMutableArray *actions = [NSMutableArray array];
    for (NSString *identifier in ids) {
        UIAction *pick = [UIAction actionWithTitle:identifier image:nil identifier:nil handler:^(UIAction *action) {
            [weakSelf chooseBundle:identifier];
        }];
        if ([identifier isEqual:bundle]) pick.state = UIMenuElementStateOn;
        [actions addObject:pick];
    }
    [actions addObject:[UIAction actionWithTitle:SGL(@"updater.custom", @"Custom Bundle ID…") image:nil identifier:nil
        handler:^(UIAction *action) { [weakSelf customBundle]; }]];
    _bundleChoice.menu = [UIMenu menuWithChildren:actions];
    [self validate];
    [self resize];
}

- (void)customBundle {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.bundle", @"Bundle ID")
        message:SGL(@"updater.invalid", @"Use a dotted ID such as com.example.app. Only letters, numbers and hyphens are allowed in each part.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self->_bundle;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.smartDashesType = UITextSmartDashesTypeNo;
    }];
    UITextField *field = alert.textFields.firstObject;
    __weak UITextField *input = field;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { if (validBundle(input.text)) [self chooseBundle:input.text]; }];
    save.enabled = validBundle(field.text);
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        save.enabled = validBundle(input.text);
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:save];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)validate {
    NSString *bundle = _bundle;
    NSString *error = nil;
    if (!validBundle(bundle))
        error = SGL(@"updater.invalid", @"Use a dotted ID such as com.example.app. Only letters, numbers and hyphens are allowed in each part.");
    else if (_selected && ![_selected allowsBundleID:bundle])
        error = [NSString stringWithFormat:SGL(@"updater.mismatch", @"This certificate can’t sign %@. Choose another Bundle ID or certificate."), bundle];
    else if ([_selected.kind isEqual:@"store"])
        error = SGL(@"updater.store_error", @"App Store profiles cannot install directly.");
    else if (_selected && _selected.expiration.timeIntervalSinceNow <= 0)
        error = SGL(@"updater.expired", @"The signing certificate or profile has expired.");
    BOOL same = [bundle isEqual:NSBundle.mainBundle.bundleIdentifier];
    NSString *hint = error ?: (same ? nil : SGL(@"updater.copy", @"Changing the bundle ID installs a second copy."));
    NSString *warning = self.certificateWarning;
    _certificate.accessibilityValue = !_selected ? _certificate.row.subtitle :
        [@[_selected.name, certificateDetails(_selected), warning ?: @""] componentsJoinedByString:@"\n"];
    [_warning showText:warning symbol:@"exclamationmark.triangle.fill" mark:UIColor.systemOrangeColor ink:SGGrey()];
    [_hint showText:hint symbol:error ? @"exclamationmark.circle.fill" : @"info.circle" mark:error ? SGRed() : SGGrey() ink:error ? SGRed() : SGGrey()];
    _remarks.hidden = !warning && !hint;
    [_stack setCustomSpacing:_remarks.hidden ? SGSectionGap : 8 afterView:_signing];
    _bundleChoice.row.valueColor = error ? SGRed() : nil;
    _slide.title = same && _version && !SGUpdateIsNewer(_version) && !SGVersionIsNewer(@(SG_VERSION), _version) ?
        SGL(@"updater.reinstall", @"Slide to reinstall") : SGL(@"updater.install", @"Slide to install");
    BOOL idle = !_progress;
    _slide.enabled = idle && !error && _selected && _version.length;
    _slide.hidden = !idle;
    _release.opens = idle && _releases.count > 1;
    _notes.enabled = idle && _version.length;
    _certificate.opens = _certificates != nil;
    _certificate.enabled = _spotify.enabled = _bundleChoice.enabled = idle;
    for (SGUpdateRow *row in _toggles) row.enabled = idle;
    _activity.hidden = idle && !_status.text.length;
    [_stack setCustomSpacing:idle ? 12 : SGSectionGap afterView:_activity];
    _status.textColor = idle ? SGRed() : SGPagePrimary();
    if (idle || _pending || _delivering) [_spinner stopAnimating];
    else [_spinner startAnimating];
    _cancel.hidden = idle || _delivering;
    _cancel.enabled = !_progress.cancelled;
    _proceed.hidden = !_pending;
    _bar.hidden = idle || _delivering || _pending || _progress.totalUnitCount <= 0;
    [self resize];
}

- (void)resetSlide {
    [_slide setValue:0 animated:!UIAccessibilityIsReduceMotionEnabled()];
    [_slide setNeedsLayout];
}

- (void)endBackground {
    if (_background == UIBackgroundTaskInvalid) return;
    UIBackgroundTaskIdentifier task = _background;
    _background = UIBackgroundTaskInvalid;
    [UIApplication.sharedApplication endBackgroundTask:task];
}

- (void)dealloc {
    [_progress cancel];
    [self endBackground];
}

- (void)cancel {
    if (!_progress || _delivering) return;
    [_progress cancel];
    [self endBackground];
    if (_waitingVersion) {
        [self metadataReady];
        return;
    }
    _cancel.enabled = NO;
    _status.text = SGL(@"updater.cancelling", @"Cancelling…");
    if (_pending) [self decide:NO];
}

- (void)refreshProgress {
    [self updateSummary];
    if (!_progress) {
        if (_slide.enabled && _selected.expiration.timeIntervalSinceNow <= 0) [self validate];
        return;
    }
    if (_delivering || _pending || _progress.cancelled) return;
    BOOL hidden = _progress.totalUnitCount <= 0;
    _bar.progress = _progress.fractionCompleted;
    if (_bar.hidden != hidden) {
        _bar.hidden = hidden;
        [self resize];
    }
}

- (void)showStatus:(NSString *)text {
    _status.text = text;
    [self validate];
    [self resize];
}

- (NSProgress *)start:(NSString *)message {
    [self endEditing:YES];
    _progress = [NSProgress progressWithTotalUnitCount:0];
    [self showStatus:message];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _status);
    return _progress;
}

- (void)finish:(NSString *)error {
    [self endBackground];
    _delivering = NO;
    _progress = nil;
    [self showStatus:error];
}

- (void)confirmRemoval {
    SGUpdaterCertificate *certificate = _selected;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.remove", @"Remove selected certificate")
        message:certificate.name preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [self start:SGL(@"updater.removing", @"Removing certificate…")];
        self->_cancel.hidden = YES;
        dispatch_async(updateQueue(), ^{
            BOOL removed = [certificate remove];
            NSArray *remaining = SGUpdaterCertificate.all;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_certificates = remaining;
                self->_selected = remaining.firstObject;
                [self updateCertificates];
                [self finish:removed ? nil : SGL(@"updater.remove_error", @"Could not remove the certificate.")];
            });
        });
    }]];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)pick:(NSString *)extension completion:(void (^)(NSURL *))completion {
    [self endEditing:YES];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithFilenameExtension:extension]] asCopy:NO];
    picker.delegate = self;
    picker.title = [@"." stringByAppendingString:extension];
    _picked = [completion copy];
    SGPresentDark(picker);
    [_page presentViewController:picker animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    _picked = nil;
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    void (^picked)(NSURL *) = _picked;
    _picked = nil;
    if (!picked || !urls.count) return;
    void (^next)(void) = ^{ picked(urls.firstObject); };
    if (controller.transitionCoordinator && [controller.transitionCoordinator animateAlongsideTransition:nil
        completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { next(); }]) return;
    if (controller.presentingViewController) [controller dismissViewControllerAnimated:YES completion:next];
    else next();
}

- (void)pickCredential:(NSString *)extension completion:(void (^)(NSData *))completion {
    __weak typeof(self) weakSelf = self;
    [self pick:extension completion:^(NSURL *url) {
        NSProgress *progress = [weakSelf start:SGL(@"updater.importing", @"Checking certificate…")];
        dispatch_async(updateQueue(), ^{
            __block NSData *data;
            readDocument(url, ^BOOL(NSURL *local) {
                data = [NSData dataWithContentsOfURL:local];
                return data != nil;
            });
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf finish:data || progress.cancelled ? nil :
                    SGL(@"updater.import_file", @"Could not read the file. Download it in Files and select it again.")];
                if (data && !progress.cancelled) completion(data);
            });
        });
    }];
}

- (void)addCertificate {
    __weak typeof(self) weakSelf = self;
    [self pickCredential:@"p12" completion:^(NSData *p12) {
        [weakSelf pickCredential:@"mobileprovision" completion:^(NSData *profile) {
            [weakSelf prompt:p12 profile:profile];
        }];
    }];
}

- (void)prompt:(NSData *)p12 profile:(NSData *)profile {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.password", @"Certificate password")
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.secureTextEntry = YES; }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UITextField *input = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.add", @"Add") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *password = input.text ?: @"";
        input.text = nil;
        NSProgress *progress = [self start:SGL(@"updater.importing", @"Checking certificate…")];
        dispatch_async(updateQueue(), ^{
            SGUpdaterImportError failure = SGUpdaterImportNone;
            SGUpdaterCertificate *added = [SGUpdaterCertificate importP12:p12 password:password profile:profile
                                                                 progress:progress error:&failure];
            // Keep subsequent Keychain reads behind the main-thread decision and any rollback.
            __block BOOL rollback = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                if (added && progress.cancelled) {
                    rollback = YES;
                    return;
                }
                if (added) {
                    self->_certificates = [(self->_certificates ?: @[]) arrayByAddingObject:added];
                    self->_selected = added;
                    [self updateCertificates];
                }
                [self finish:progress.cancelled ? nil : importMessage(failure)];
            });
            if (rollback) {
                BOOL removed = [added remove];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self finish:removed ? nil : SGL(@"updater.remove_error", @"Could not remove the certificate.")];
                });
            }
        });
    }]];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)inspectIPA:(NSURL *)url {
    NSProgress *progress = [self start:SGL(@"updater.inspect", @"Checking Spotify…")];
    dispatch_async(updateQueue(), ^{
        __block NSString *version;
        readDocument(url, ^BOOL(NSURL *local) {
            version = SGUpdaterIPAVersion(local, progress);
            return version.length > 0;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            if (version.length && !progress.cancelled) {
                self->_ipa = url;
                self->_spotifyVersion = version;
                [self updateSpotify];
            }
            [self finish:version.length || progress.cancelled ? nil : SGL(@"updater.ipa_error", @"Choose a readable, decrypted Spotify .ipa.")];
        });
    });
}

- (void)cleanup:(NSURL *)work error:(NSString *)error {
    dispatch_async(updateQueue(), ^{
        BOOL removed = removeWork(work);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finish:removed ? error : SGL(@"updater.cleanup_error", @"Could not clear temporary files. Restart Retrine to try again.")];
        });
    });
}

- (void)phase:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_progress.cancelled) [self showStatus:message];
    });
}

- (void)proceed {
    if (_pending) [self decide:YES];
}

- (void)decide:(BOOL)proceed {
    void (^decision)(SGUpdaterFlow *, BOOL) = _pending;
    _pending = nil;
    _proceed.hidden = YES;
    decision(self, proceed);
}

- (void)offerPackage:(NSURL *)package app:(NSURL *)app work:(NSURL *)work {
    [self endBackground];
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (_ipa || [_progress.userInfo[SGUpdaterOmittedPluginsKey] containsObject:@"WidgetExtension.appex"])
        [warnings addObject:SGL(@"updater.no_spotify_widget", @"This installation will not include the Spotify widget.")];
    NSMutableArray *omitted = [NSMutableArray array];
    for (NSString *plugin in _progress.userInfo[SGUpdaterOmittedPluginsKey]) {
        if ([plugin isEqual:@"WidgetExtension.appex"]) continue;
        [omitted addObject:[plugin.stringByDeletingPathExtension stringByReplacingOccurrencesOfString:@"SpotifyGlass" withString:@"Retrine"]];
    }
    if (omitted.count) [warnings addObject:[NSString stringWithFormat:SGL(@"updater.omitted", @"Extensions not included: %@"),
        [omitted componentsJoinedByString:@", "]]];
    _pending = ^(SGUpdaterFlow *owner, BOOL proceed) {
        UITableViewController *page = owner->_page;
        if (!proceed || !page.viewIfLoaded.window || owner->_progress.cancelled) {
            [owner cleanup:work error:nil];
        } else if (!package || page.presentedViewController) {
            NSString *reason = owner->_progress.localizedAdditionalDescription;
            [owner cleanup:work error:!package && reason.length ? reason :
                SGL(@"updater.package_error", @"Could not open the signed IPA. Check free space and try again.")];
        } else {
            owner->_delivering = YES;
            [owner showStatus:SGL(@"updater.ready", @"Signed IPA ready")];
            SGUpdaterDeliver(page, package, app, ^{ [owner cleanup:work error:nil]; });
        }
    };
    if (!warnings.count || !package || !_page.viewIfLoaded.window || _progress.cancelled) {
        [self decide:YES];
        return;
    }
    [self showStatus:[warnings componentsJoinedByString:@"\n"]];
}

- (void)slid {
    BOOL confirmed = _slide.value == _slide.maximumValue;
    [self resetSlide];
    [self validate];
    if (!confirmed || !_slide.enabled) return;
    NSProgress *progress = [self start:SGL(@"updater.preparing", @"Preparing Retrine…")];
    __weak typeof(self) weakSelf = self;
    _background = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{
        typeof(self) owner = weakSelf;
        if (owner && owner->_progress == progress && owner->_background != UIBackgroundTaskInvalid) [owner cancel];
    }];
    if (SGCheckForUpdate(![self digestsForVersion:_version])) {
        [self awaitMetadata:_version];
    } else {
        [self prepareVersion:_version mayRefresh:YES];
    }
}

- (NSDictionary *)digestsForVersion:(NSString *)version {
    for (SGUpdateRelease *release in SGUpdateReleases()) {
        if ([release.version isEqual:version]) return release.kitDigests;
    }
    return nil;
}

- (void)awaitMetadata:(NSString *)version {
    _waitingVersion = version;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(metadataReady)
                                               name:SGUpdateCheckedNotification object:nil];
}

- (void)metadataReady {
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGUpdateCheckedNotification object:nil];
    NSString *version = _waitingVersion;
    _waitingVersion = nil;
    if (_progress.cancelled) {
        [self finish:nil];
        return;
    }
    NSDictionary *rejected = _progress.userInfo[SGUpdaterRejectedDigestsKey];
    if (rejected) {
        NSDictionary *updated = [self digestsForVersion:version];
        if (SGUpdateCheckIssue() || !updated || [rejected isEqual:updated]) {
            [self finish:_progress.localizedAdditionalDescription];
            return;
        }
    }
    [self prepareVersion:version mayRefresh:NO];
}

- (void)prepareVersion:(NSString *)version mayRefresh:(BOOL)mayRefresh {
    SGUpdaterCertificate *certificate = _selected;
    NSString *bundle = _bundle;
    NSURL *ipa = _ipa;
    NSString *spotifyVersion = _spotifyVersion;
    NSProgress *progress = _progress;
    progress.localizedAdditionalDescription = @"";
    dispatch_async(updateQueue(), ^{
        NSURL *work = [SGUpdaterWorkRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        if (![NSFileManager.defaultManager createDirectoryAtURL:work withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil] ||
            ![work setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) {
            [self cleanup:work error:SGL(@"updater.space", @"Could not prepare temporary storage. Check free space.")];
            return;
        }
        if (!ipa && certificate.needsWidgetCheck && ![certificate withCredentials:^BOOL(NSData *p12, NSString *password, NSData *profile) {
            return YES;
        }]) {
            [self cleanup:work error:SGL(@"updater.sign_error", @"Signing failed. Check the certificate, profile and bundle ID.")];
            return;
        }
        BOOL extensions = certificate.canKeepExtensions;
        BOOL widgets = !ipa && certificate.canKeepWidgets;
        __block NSURL *app;
        BOOL (^stage)(NSURL *) = ^BOOL(NSURL *local) {
            app = SGUpdaterStage(version, local, spotifyVersion, bundle, extensions, widgets, work, progress);
            return YES;
        };
        BOOL readable = ipa ? readDocument(ipa, stage) : stage(nil);
        if (!app || progress.cancelled) {
            if (mayRefresh && !progress.cancelled && progress.userInfo[SGUpdaterRejectedDigestsKey]) {
                BOOL removed = removeWork(work);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!removed) [self finish:SGL(@"updater.cleanup_error", @"Could not clear temporary files. Restart Retrine to try again.")];
                    else if (progress.cancelled) [self finish:nil];
                    else if (SGCheckForUpdate(YES)) [self awaitMetadata:version];
                    else [self finish:progress.localizedAdditionalDescription];
                });
                return;
            }
            NSString *reason = progress.localizedAdditionalDescription;
            if (!readable) reason = SGL(@"updater.ipa_error", @"Choose a readable, decrypted Spotify .ipa.");
            if (!reason.length) reason = SGL(@"updater.stage_error", @"Could not prepare this release. Check the connection and free space, or try another version.");
            [self cleanup:work error:progress.cancelled ? nil : reason];
            return;
        }
        [self phase:SGL(@"updater.signing", @"Signing Retrine…")];
        BOOL signedApp = [certificate withCredentials:^BOOL(NSData *p12, NSString *password, NSData *profile) {
            return SGUpdaterSign(app, p12, password, profile, bundle, extensions, progress);
        }];
        if (!signedApp || progress.cancelled) {
            [self cleanup:work error:progress.cancelled ? nil : SGL(@"updater.sign_error", @"Signing failed. Check the certificate, profile and bundle ID.")];
            return;
        }
        [self phase:SGL(@"updater.packaging", @"Packaging Retrine…")];
        NSURL *package = SGUpdaterPackage(app, work, progress);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self offerPackage:package app:app work:work];
        });
    });
}

@end
