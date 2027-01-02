#import "App/About/Updater/SGUpdaterCertificate.h"
#import "App/About/Updater/SGUpdaterFlow.h"
#import "App/About/Updater/SGUpdaterKit.h"
#import "App/About/Updater/SGUpdaterOTA.h"
#import "App/About/Updater/SGUpdaterViews.h"
#import "App/About/Updater/Signer/SGUpdaterSigner.h"
#import "Core/SGViewTree.h"

@interface SGUpdaterFlow (Harness)
- (void)updateSpotify;
- (void)chooseBundle:(NSString *)bundle;
- (NSProgress *)start:(NSString *)message;
- (void)finish:(NSString *)error;
@end

typedef NS_ENUM(NSInteger, ImportCase) { InvalidPair, CancelAfterInsert, ImportWildcard };
static ImportCase importCase;
static SGUpdaterCertificate *stored;
static dispatch_block_t cancelImport;
static NSString *const longIdentity = @"iPhone Distribution: Hong Yun Dang Tou Cai Xun Information Technology Co., Ltd. (J7SH62725W)";

@implementation SGUpdaterCertificate {
    NSString *_testKind;
    BOOL _expired;
}
+ (NSArray *)all {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"long-certificate"]) {
        SGUpdaterCertificate *distribution = [self new];
        distribution->_testKind = @"enterprise";
        return @[distribution];
    }
    if (![NSProcessInfo.processInfo.arguments containsObject:@"installer"]) return @[];
    SGUpdaterCertificate *valid = [self new], *expired = [self new], *store = [self new];
    expired->_expired = YES;
    store->_testKind = @"store";
    SGUpdaterCertificate *eligible = [self new];
    eligible->_testKind = @"adhoc";
    NSArray *initial = @[valid, expired, store, eligible];
    return stored ? [initial arrayByAddingObject:stored] : initial;
}
- (NSString *)name { return [_testKind isEqual:@"enterprise"] ? longIdentity : self == stored ? @"Wildcard Team" : self.canKeepWidgets ? @"Widget Team" : _expired ? @"Expired Team" : _testKind ? @"Store Team" : @"Test Team"; }
- (BOOL)canKeepExtensions { return self == stored || self.canKeepWidgets; }
- (BOOL)canKeepWidgets { return [_testKind isEqual:@"adhoc"]; }
- (BOOL)needsWidgetCheck { return NO; }
- (NSString *)pattern { return [_testKind isEqual:@"enterprise"] ? @"net.dusk122.*" : @"com.vojta.*"; }
- (NSString *)kind { return _testKind ?: @"development"; }
- (NSDate *)expiration { return [_testKind isEqual:@"enterprise"] ? [NSDate dateWithTimeIntervalSince1970:1810771200] : _expired ? NSDate.distantPast : NSDate.distantFuture; }
- (BOOL)allowsBundleID:(NSString *)bundleID { return [bundleID hasPrefix:[self.pattern substringToIndex:self.pattern.length - 1]]; }
- (BOOL)withCredentials:(BOOL (^)(NSData *, NSString *, NSData *))use {
    return use(NSData.data, @"", NSData.data);
}
+ (instancetype)importP12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile
                 progress:(NSProgress *)progress error:(SGUpdaterImportError *)error {
    HARNESS_CHECK(progress && !progress.cancelled && p12.length && profile.length && !NSThread.isMainThread);
    if (importCase == InvalidPair) {
        *error = SGUpdaterImportP12;
        return nil;
    }
    stored = [self new];
    if (importCase == CancelAfterInsert) dispatch_async(dispatch_get_main_queue(), cancelImport);
    return stored;
}
- (BOOL)remove {
    HARNESS_CHECK(self == stored && !NSThread.isMainThread);
    stored = nil;
    return YES;
}
@end

static BOOL expectTask;
static dispatch_block_t expiration;
static const UIBackgroundTaskIdentifier testTask = 730021;

@interface UpdateApplication : UIApplication
@end
@implementation UpdateApplication
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithExpirationHandler:(void (^)(void))handler {
    if (!expectTask) return [super beginBackgroundTaskWithExpirationHandler:handler];
    HARNESS_CHECK(NSThread.isMainThread && handler && !expiration);
    expectTask = NO;
    expiration = [handler copy];
    return testTask;
}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)identifier {
    if (identifier != testTask) {
        [super endBackgroundTask:identifier];
        return;
    }
    HARNESS_CHECK(NSThread.isMainThread && expiration);
    expiration = nil;
}
@end

typedef NS_ENUM(NSInteger, InstallCase) { FailStage, SpecificStage, StillMismatched, CancelStage, ExpireStage, DeclineLoss, AcceptLoss, Deliver };
static InstallCase installCase;
static NSURL *staged;
static dispatch_block_t completeDelivery;
static NSUInteger metadataChecks;

NSURL *SGUpdaterStage(NSString *version, NSURL *ipa, NSString *expectedSpotifyVersion, NSString *bundle, BOOL extensions,
                      BOOL widgets, NSURL *work, NSProgress *progress) {
    HARNESS_CHECK(!NSThread.isMainThread && !ipa && extensions && widgets == (installCase >= AcceptLoss));
    HARNESS_CHECK([version isEqual:@"1.0.0-beta.35"] && [bundle isEqual:@"com.vojta.updateharness"]);
    SGUpdateRelease *release = SGUpdateNewestRelease();
    HARNESS_CHECK([release.version isEqual:version] && release.kitDigests.count == 2);
    HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:work.path]);
    BOOL updated = [release.kitDigests[SGUpdateKitArchive] isEqual:fixtureDigest()];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (staged) {
            HARNESS_CHECK((installCase == StillMismatched || installCase == Deliver) && updated);
            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
        } else if (installCase == StillMismatched || installCase == Deliver) {
            HARNESS_CHECK(!updated);
        }
        staged = work;
    });
    if (installCase == FailStage) return nil;
    if (installCase == SpecificStage || installCase == StillMismatched || !updated) {
        [progress setUserInfoObject:release.kitDigests forKey:SGUpdaterRejectedDigestsKey];
        progress.localizedAdditionalDescription = @"Invalid release checksum.";
        return nil;
    }
    if (installCase == CancelStage || installCase == ExpireStage) {
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        progress.cancellationHandler = ^{ dispatch_semaphore_signal(done); };
        if (!progress.cancelled)
            HARNESS_CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        HARNESS_CHECK(progress.cancelled);
    }
    [progress setUserInfoObject:@(widgets) forKey:SGUpdaterSpotifyWidgetKey];
    [progress setUserInfoObject:installCase == AcceptLoss ? @[@"Share.appex"] :
        installCase == DeclineLoss ? @[@"WidgetExtension.appex"] : @[] forKey:SGUpdaterOmittedPluginsKey];
    return [work URLByAppendingPathComponent:@"Payload/Test.app"];
}

NSString *SGUpdaterIPAVersion(NSURL *ipa, NSProgress *progress) { return nil; }

BOOL SGUpdaterSign(NSURL *app, NSData *p12, NSString *password, NSData *profile, NSString *bundle, BOOL extensions, NSProgress *progress) {
    HARNESS_CHECK(installCase >= DeclineLoss && !NSThread.isMainThread && extensions && progress && !progress.cancelled);
    return YES;
}

NSURL *SGUpdaterPackage(NSURL *app, NSURL *work, NSProgress *progress) {
    return [work URLByAppendingPathComponent:@"Test.ipa"];
}

void SGUpdaterDeliver(UIViewController *presenter, NSURL *ipa, NSURL *app, void (^finished)(void)) {
    HARNESS_CHECK(NSThread.isMainThread && presenter.view.window && [ipa.lastPathComponent isEqual:@"Test.ipa"]);
    completeDelivery = finished;
}

static UIButton *control(UIView *view, NSString *name) {
    return (UIButton *)SGFirstView(view, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UIButton.class]) return NO;
        UIButton *button = (UIButton *)v;
        return [button.currentTitle isEqual:name] || [button.configuration.title isEqual:name] || [button.accessibilityLabel isEqual:name];
    });
}

static UILabel *visibleNote(UIView *view, NSString *text) {
    return (UILabel *)SGFirstView(view, ^BOOL(UIView *v) {
        return !v.hidden && [v isKindOfClass:UILabel.class] && [((UILabel *)v).text containsString:text];
    });
}

static void slideTo(UISlider *slider, float value) {
    slider.value = value;
    [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
}

static void tapRow(UITableViewController *page, NSInteger section, NSInteger row) {
    [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
}

// The certificate row opens the sheet that lists them; its first section is the list, its second Add and Remove.
static void openCertificates(UITableViewCell *cell, void (^shown)(SGModPage *page)) {
    UIViewController *stack = cell.window.rootViewController;
    [control(cell, SGL(@"updater.certificate", @"Certificate")) sendActionsForControlEvents:UIControlEventTouchUpInside];
    HarnessWhen(@"certificate sheet", ^BOOL {
        UINavigationController *sheet = (id)stack.presentedViewController;
        return [sheet isKindOfClass:UINavigationController.class] && !sheet.transitionCoordinator &&
            [sheet.topViewController isKindOfClass:SGModPage.class] && sheet.topViewController.viewIfLoaded.window;
    }, ^{ shown((SGModPage *)((UINavigationController *)stack.presentedViewController).topViewController); });
}

static void exerciseInstall(UITableViewCell *cell, UISlider *slider, InstallCase scenario) {
    staged = nil;
    installCase = scenario;
    metadataChecks = 0;
    if (scenario == StillMismatched || scenario == Deliver) {
        NSMutableDictionary *stale = [entry(@(SG_VERSION), @"Old assets") mutableCopy];
        NSString *oldDigest = [@"b" stringByPaddingToLength:64 withString:@"b" startingAtIndex:0];
        stale[@"kitDigests"] = @{SGUpdateKitArchive:oldDigest, SGUpdateKitChecksum:oldDigest};
        [NSUserDefaults.standardUserDefaults setObject:@[stale] forKey:@"spotifyglass.update.releases"];
    }
    expectTask = YES;
    if (scenario == Deliver) HARNESS_CHECK([slider accessibilityActivate]);
    else slideTo(slider, 1);
    HARNESS_CHECK(!slider.enabled && expiration);
    HarnessWhen(@"installation reached staging", ^BOOL { return staged != nil; }, ^{
        if (scenario == ExpireStage) {
            dispatch_block_t expire = expiration;
            HARNESS_CHECK(expire);
            expire();
            HARNESS_CHECK(!expiration);
        } else if (scenario == CancelStage) {
            UIButton *cancel = control(cell, @"Cancel");
            HARNESS_CHECK(cancel.enabled && !cancel.hidden);
            [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
        } else if (scenario == DeclineLoss || scenario == AcceptLoss) {
            UIButton *proceed = control(cell, @"Continue without these features");
            HarnessWhen(@"review actual omitted features", ^BOOL { return proceed && !proceed.hidden; }, ^{
                HARNESS_CHECK(!expiration && !completeDelivery && !slider.enabled && [NSFileManager.defaultManager fileExistsAtPath:staged.path]);
                HARNESS_CHECK(visibleNote(cell, scenario == DeclineLoss ? @"Spotify widget" : @"Extensions not included: Share"));
                UIButton *decision = scenario == DeclineLoss ? control(cell, @"Cancel") : proceed;
                HARNESS_CHECK(!decision.hidden && decision.enabled);
                [decision sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
        }
        if (scenario == AcceptLoss || scenario == Deliver) {
            HarnessWhen(@"delivery holds staging", ^BOOL { return completeDelivery != nil; }, ^{
                HARNESS_CHECK(!slider.enabled && [NSFileManager.defaultManager fileExistsAtPath:staged.path]);
                completeDelivery();
                completeDelivery = nil;
            });
        }
        HarnessWhen(@"installer ready again", ^BOOL { return slider.enabled; }, ^{
            HARNESS_CHECK(!expiration && ![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
            if (scenario == SpecificStage || scenario == StillMismatched || scenario == Deliver) {
                HARNESS_CHECK(metadataChecks == 1 && [SGUpdateNewestRelease().kitDigests[SGUpdateKitArchive] isEqual:fixtureDigest()]);
            }
            if (scenario == FailStage) {
                HARNESS_CHECK(visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, SpecificStage);
            } else if (scenario == SpecificStage) {
                HARNESS_CHECK(visibleNote(cell, @"Invalid release checksum."));
                exerciseInstall(cell, slider, StillMismatched);
            } else if (scenario == StillMismatched) {
                HARNESS_CHECK(visibleNote(cell, @"Invalid release checksum.") && !completeDelivery);
                exerciseInstall(cell, slider, CancelStage);
            } else if (scenario == CancelStage) {
                exerciseInstall(cell, slider, ExpireStage);
            } else if (scenario == ExpireStage) {
                HARNESS_CHECK(!visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, DeclineLoss);
            } else if (scenario == DeclineLoss) {
                HARNESS_CHECK(!completeDelivery);
                openCertificates(cell, ^(SGModPage *page) {
                    tapRow(page, 0, 3);
                    [page dismissViewControllerAnimated:NO completion:^{ exerciseInstall(cell, slider, AcceptLoss); }];
                });
            } else if (scenario == AcceptLoss) {
                exerciseInstall(cell, slider, Deliver);
            } else {
                fputs("PASS installer controls and lifecycle\n", stderr);
                exit(0);
            }
        });
    });
}

static void pickCredential(UIViewController *stack, NSURL *url, dispatch_block_t next) {
    HarnessWhen(@"credential document picker", ^BOOL {
        UIViewController *picker = stack.presentedViewController;
        return [picker isKindOfClass:UIDocumentPickerViewController.class] && picker.viewIfLoaded.window && !picker.transitionCoordinator;
    }, ^{
        UIDocumentPickerViewController *picker = (id)stack.presentedViewController;
        HARNESS_CHECK(picker.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[url]];
        if (!next) return;
        HarnessWhen(@"next import step", ^BOOL {
            return stack.presentedViewController && stack.presentedViewController != picker && !stack.presentedViewController.transitionCoordinator;
        }, next);
    });
}

static void exerciseImport(UITableViewCell *cell, UISlider *slider, ImportCase scenario) {
    importCase = scenario;
    UIViewController *stack = cell.window.rootViewController;
    UIButton *certificate = control(cell, @"Certificate");
    cancelImport = ^{
        UIButton *cancel = control(cell, @"Cancel");
        HARNESS_CHECK(cancel.enabled && !cancel.hidden);
        [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    };
    NSURL *fixture = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Info.plist"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *first = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK([files copyItemAtURL:fixture toURL:first error:nil]);
    openCertificates(cell, ^(SGModPage *page) { tapRow(page, 1, 0); });
    pickCredential(stack, first, ^{
        HARNESS_CHECK([files removeItemAtURL:first error:nil]);
        pickCredential(stack, fixture, ^{
            UIAlertController *alert = (id)stack.presentedViewController;
            HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.textFields.firstObject.secureTextEntry);
            UIAlertAction *add = alert.actions.lastObject;
            void (^confirm)(UIAlertAction *) = [add valueForKey:@"handler"];
            HARNESS_CHECK(confirm);
            confirm(add);
            HARNESS_CHECK(!slider.enabled);
            [stack dismissViewControllerAnimated:NO completion:nil];
            HarnessWhen(@"credential transaction finished", ^BOOL { return slider.enabled && !stack.presentedViewController; }, ^{
                cancelImport = nil;
                if (scenario == ImportWildcard) {
                    HARNESS_CHECK(stored && [certificate.accessibilityValue containsString:@"Wildcard Team"]);
                    HARNESS_CHECK(visibleNote(cell, @"Spotify widget"));
                    exerciseInstall(cell, slider, FailStage);
                } else {
                    HARNESS_CHECK(!stored && [certificate.accessibilityValue containsString:@"Widget Team"]);
                    HARNESS_CHECK((visibleNote(cell, @"Check the .p12 password") != nil) == (scenario == InvalidPair));
                    exerciseImport(cell, slider, scenario == InvalidPair ? CancelAfterInsert : ImportWildcard);
                }
            });
        });
    });
}

static void checkNotes(UIViewController *stack, UITableViewCell *cell, UISlider *slider) {
    slideTo(slider, 0.5);
    HARNESS_CHECK(slider.enabled && slider.value == 0);
    UIButton *notes = control(cell, @"What's New");
    HARNESS_CHECK(notes.enabled && !notes.hidden);
    [notes sendActionsForControlEvents:UIControlEventTouchUpInside];
    HarnessWhen(@"selected release notes", ^BOOL {
        UIViewController *sheet = stack.presentedViewController;
        return sheet.viewIfLoaded.window && !sheet.transitionCoordinator && visibleNote(sheet.view, @"Beta fix");
    }, ^{
        HARNESS_CHECK(!visibleNote(stack.presentedViewController.view, @"Stable fix"));
        HARNESS_CHECK(visibleNote(stack.presentedViewController.view, @"On GitHub"));
        [stack dismissViewControllerAnimated:NO completion:^{
            NSURL *missing = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
            openCertificates(cell, ^(SGModPage *page) { tapRow(page, 1, 0); });
            pickCredential(stack, missing, nil);
            HarnessWhen(@"unreadable credential", ^BOOL {
                return slider.enabled && !stack.presentedViewController && visibleNote(cell, @"Could not read the file");
            }, ^{ exerciseImport(cell, slider, InvalidPair); });
        }];
    });
}

static void relayoutSettingsCard(UITableView *table, UITableViewCell *cell, CGFloat width) {
    UIWindow *window = table.window;
    window.frame = CGRectMake(0, 0, width, 844);
    [window setNeedsLayout];
    [window layoutIfNeeded];
    [UIView performWithoutAnimation:^{
        [table performBatchUpdates:nil completion:nil];
    }];
    [table layoutIfNeeded];
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
}

static UILabel *labelReading(UIView *view, NSString *text) {
    return (UILabel *)SGFirstView(view, ^BOOL(UIView *v) {
        return !v.hidden && [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:text];
    });
}

static CGRect within(UIView *view, UIView *host) { return [view convertRect:view.bounds toView:host]; }

static void checkUncut(UILabel *label, UIView *host) {
    CGRect frame = within(label, host);
    if (CGRectIsEmpty(frame) || !CGRectContainsRect(CGRectInset(host.bounds, -0.5, -0.5), frame))
        HARNESS_FAIL(@"'%@' at %@ leaves %@", label.text, NSStringFromCGRect(frame), NSStringFromCGRect(host.bounds));
    CGFloat needed = [label sizeThatFits:CGSizeMake(CGRectGetWidth(frame), CGFLOAT_MAX)].height;
    if (CGRectGetHeight(frame) + 1 < needed) HARNESS_FAIL(@"'%@' is %.1f tall, needs %.1f", label.text, CGRectGetHeight(frame), needed);
}

// One row at the table's width: the shared columns, nothing over anything, and its value on one line beside the title,
// or under it at an accessibility size.
static void checkRow(SGUpdateRow *row, SGUpdateRow *like, BOOL rtl) {
    BOOL stacked = SGAccessibilityTextSize();
    UIImageView *icon = (UIImageView *)SGFirstView(row, ^BOOL(UIView *v) { return [v isKindOfClass:UIImageView.class] && v.bounds.size.width == 29; });
    UILabel *title = labelReading(row, row.title);
    HARNESS_CHECK(icon.image && title && row.end);
    CGRect face = within(icon, row), name = within(title, row), end = within(row.end, row);
    CGFloat width = CGRectGetWidth(row.bounds), lead = 16 + 29 + 14;
    HARNESS_CHECK(fabs(CGRectGetWidth(row.bounds) - CGRectGetWidth(like.bounds)) <= 0.5 && CGRectGetHeight(row.bounds) >= 54);
    HARNESS_CHECK(fabs((rtl ? width - CGRectGetMaxX(face) : CGRectGetMinX(face)) - 16) <= 0.5);
    HARNESS_CHECK(fabs((rtl ? width - CGRectGetMaxX(name) : CGRectGetMinX(name)) - lead) <= 0.5);
    HARNESS_CHECK(fabs((rtl ? CGRectGetMinX(end) : width - CGRectGetMaxX(end)) - 16) <= 0.5);
    HARNESS_CHECK(fabs(CGRectGetMidY(face) - CGRectGetMidY(row.bounds)) <= 0.5 && fabs(CGRectGetMidY(end) - CGRectGetMidY(row.bounds)) <= 0.5);
    checkUncut(title, row);
    HARNESS_CHECK(!CGRectIntersectsRect(name, end));
    UILabel *detail = row.subtitle.length ? labelReading(row, row.subtitle) : nil;
    if (detail) {
        checkUncut(detail, row);
        HARNESS_CHECK(CGRectGetMinY(within(detail, row)) >= CGRectGetMaxY(name) && !CGRectIntersectsRect(within(detail, row), end));
    }
    UILabel *value = row.value.length ? labelReading(row, row.value) : nil;
    if (!value) return;
    checkUncut(value, row);
    CGRect reading = within(value, row);
    HARNESS_CHECK(!CGRectIntersectsRect(reading, name) && !CGRectIntersectsRect(reading, end));
    HARNESS_CHECK(!detail || !CGRectIntersectsRect(reading, within(detail, row)));
    if (stacked) HARNESS_CHECK(CGRectGetMinY(reading) >= CGRectGetMaxY(name));
    else {
        HARNESS_CHECK(CGRectGetHeight(reading) < value.font.lineHeight * 1.5);
        HARNESS_CHECK(rtl ? CGRectGetMaxX(reading) + 11.5 <= CGRectGetMinX(name) : CGRectGetMaxX(name) + 11.5 <= CGRectGetMinX(reading));
    }
}

// Every wrapping line of text on the installer has the height it asks for.
static void checkAllUncut(UIView *view, UIView *host) {
    if (view.hidden) return;
    if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).numberOfLines == 0 && ((UILabel *)view).text.length)
        checkUncut((UILabel *)view, host);
    for (UIView *child in view.subviews) checkAllUncut(child, host);
}

static SGUpdateRow *rowOf(UIView *cell, NSString *name) {
    SGUpdateButton *button = (SGUpdateButton *)control(cell, name);
    HARNESS_CHECK([button isKindOfClass:SGUpdateButton.class] && button.window);
    return button.row;
}

// Every width a phone gives, left to right and right to left.
static void checkRows(UITableView *table, UITableViewCell *cell, NSArray<NSString *> *names) {
    const CGFloat widths[] = {320, 375, 393, 430};
    for (NSUInteger pass = 0; pass < 2; pass++) {
        BOOL rtl = pass == 1;
        table.window.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
        for (size_t i = 0; i < sizeof(widths) / sizeof(widths[0]); i++) {
            relayoutSettingsCard(table, cell, widths[i]);
            checkAllUncut(cell, cell);
            SGUpdateRow *first = rowOf(cell, names.firstObject);
            for (NSString *name in names) {
                SGUpdateRow *row = rowOf(cell, name);
                checkRow(row, first, rtl);
                if (!SGAccessibilityTextSize() && widths[i] >= 393 && row.value.length &&
                    fabs(CGRectGetHeight(row.bounds) - CGRectGetHeight(first.bounds)) > 1)
                    HARNESS_FAIL(@"%@ is %.1f tall beside %.1f at %g", name, CGRectGetHeight(row.bounds), CGRectGetHeight(first.bounds), widths[i]);
            }
            UISlider *slider = (UISlider *)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UISlider.class]; });
            CGRect knob = [slider thumbRectForBounds:slider.bounds trackRect:[slider trackRectForBounds:slider.bounds] value:0];
            HARNESS_CHECK(CGRectContainsRect(slider.bounds, knob));
            HARNESS_CHECK(rtl ? CGRectGetMidX(knob) > CGRectGetMidX(slider.bounds) : CGRectGetMidX(knob) < CGRectGetMidX(slider.bounds));
            checkUncut(labelReading(slider, slider.accessibilityLabel), slider);
        }
    }
    [table.window.traitOverrides removeTrait:UITraitLayoutDirection.class];
}

static void checkVersions(UITableView *table, UITableViewCell *cell, NSString *selector) {
    NSArray<NSString *> *all = @[@"1.0.5-beta.10", @"1.0.5-beta.9", @"1.0.4", @"1.0.3", @"1.0.2", @"1.0.1", @"1.0.0"];
    const NSUInteger counts[] = {1, 2, 3, 7};
    for (size_t i = 0; i < sizeof(counts) / sizeof(counts[0]); i++) {
        NSMutableArray *releases = [NSMutableArray array];
        for (NSString *version in [all subarrayWithRange:NSMakeRange(0, counts[i])]) {
            SGUpdateRelease *release = [SGUpdateRelease new];
            release.version = version;
            release.prerelease = [version containsString:@"-"];
            [releases addObject:release];
        }
        [(SGUpdaterFlow *)cell setReleases:releases];
        SGUpdateButton *picker = (SGUpdateButton *)control(cell, selector);
        HARNESS_CHECK(picker.menu.children.count == counts[i] && picker.opens == (counts[i] > 1) && picker.row.end.hidden == (counts[i] == 1));
        UIAction *oldest = (UIAction *)picker.menu.children.lastObject;
        HARNESS_CHECK([oldest.title isEqual:all[counts[i] - 1]] && oldest.subtitle.length);
        if (counts[i] > 1) [picker sendAction:oldest];
        HARNESS_CHECK([picker.row.title isEqual:[@"Retrine " stringByAppendingString:all[counts[i] - 1]]]);
        HARNESS_CHECK([picker.accessibilityValue containsString:all[counts[i] - 1]]);
        HARNESS_CHECK(((UIAction *)picker.menu.children.lastObject).state == UIMenuElementStateOn);
        if (counts[i] > 1) [picker sendAction:(UIAction *)picker.menu.children.firstObject];
        relayoutSettingsCard(table, cell, 320);
        UILabel *title = labelReading(picker, @"Retrine 1.0.5-beta.10");
        CGFloat natural = [title sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width;
        HARNESS_CHECK(title.numberOfLines == 0 || natural * title.minimumScaleFactor <= CGRectGetWidth(title.bounds));
    }
}

// The caption on its fill, for the accents a look can have: Spotify's green, a pale one and a dark one.
static void checkSliderInk(UIWindow *window) {
    NSArray *keys = @[@"spotifyglass.accent", @"spotifyglass.redesign.accent"];
    for (NSNumber *accent in @[@0x1ED760, @0xFFE98A, @0x14205A]) {
        for (NSString *key in keys) [NSUserDefaults.standardUserDefaults setObject:accent forKey:key];
        SGInstallSlider *slider = [[SGInstallSlider alloc] initWithFrame:CGRectMake(0, 0, 300, 56)];
        slider.title = @"Slide";
        [window addSubview:slider];
        CGFloat fill = SGLuminanceRGB(opaqueRGB(slider.backgroundColor, slider));
        CGFloat ink = SGLuminanceRGB(opaqueRGB(labelReading(slider, @"Slide").textColor, slider));
        if ((MAX(fill, ink) + 0.05) / (MIN(fill, ink) + 0.05) < 4.5) HARNESS_FAIL(@"the caption fades on accent %06lx", (long)accent.integerValue);
        [slider removeFromSuperview];
    }
    for (NSString *key in keys) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
}

static void checkSettingsCardLayout(UITableView *table) {
    BOOL korean = [NSUserDefaults.standardUserDefaults integerForKey:SGKeyLanguage] == 2;
    BOOL accessible = [NSProcessInfo.processInfo.arguments containsObject:@"accessible"];
    BOOL signs = [NSProcessInfo.processInfo.arguments containsObject:@"long-certificate"];
    __block UITableViewCell *cell;
    NSString *identity = signs ? (korean ? @"인증서" : @"Certificate") : korean ? @"인증서 추가" : @"Add certificate";
    HarnessWhen(@"the Keychain read on a visible Updates page", ^BOOL {
        cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive &&
            ((SGUpdateButton *)control(cell, identity)).opens;
    }, ^{
        HARNESS_CHECK(cell.window && cell.traitCollection.displayScale == 2 && SGAccessibilityTextSize() == accessible);
        SGUpdateButton *certificate = (SGUpdateButton *)control(cell, identity);
        if (signs) {
            NSString *warning = korean ? @"위젯이 유지되지 않습니다" : @"Widgets will not be preserved";
            HARNESS_CHECK([certificate.row.value isEqual:@"Hong Yun Dang Tou Cai Xun Information Technology Co., Ltd."]);
            for (NSString *part in @[longIdentity, @"2027", @"net.dusk122.*", @"Enterprise", warning])
                HARNESS_CHECK([certificate.accessibilityValue containsString:part]);
            HARNESS_CHECK(visibleNote(cell, warning));
        } else {
            HARNESS_CHECK(!certificate.row.value.length && [certificate.row.subtitle containsString:@".mobileprovision"]);
        }
        // The page itself makes room for a note that wraps.
        [(SGUpdaterFlow *)cell chooseBundle:@"not_an_identifier"];
        NSString *invalid = korean ? @"com.example.app 같은" : @"such as com.example.app";
        HarnessWhen(@"a wrapped note in full", ^BOOL {
            UILabel *note = visibleNote(cell, invalid);
            CGFloat width = CGRectGetWidth(note.bounds);
            return width > 0 && CGRectGetHeight(note.bounds) + 1 >= [note sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height &&
                CGRectGetHeight(note.bounds) > note.font.lineHeight * 1.5;
        }, ^{
        [(SGUpdaterFlow *)cell chooseBundle:@"net.dusk122.hercules29"];
        [table reloadData];
        [table layoutIfNeeded];
        checkAllUncut(cell, cell);
        NSString *selector = korean ? @"Retrine 버전" : @"Retrine version", *bundle = korean ? @"번들 ID" : @"Bundle ID";
        checkRows(table, cell, @[selector, korean ? @"새로운 기능" : @"What's New", identity, bundle, @"Spotify"]);
        if (!accessible) {
            relayoutSettingsCard(table, cell, 375);
            for (NSString *name in @[bundle, @"Spotify"]) {
                UILabel *value = labelReading(rowOf(cell, name), rowOf(cell, name).value);
                HARNESS_CHECK([value sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width <= CGRectGetWidth(value.bounds) + 0.5);
            }
        }
        checkVersions(table, cell, selector);
        checkSliderInk(table.window);
        fputs("PASS installer layout\n", stderr);
        exit(0);
        });
    });
}

static void checkInstaller(UITableView *table) {
    [NSNotificationCenter.defaultCenter addObserverForName:SGUpdateCheckedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { metadataChecks++; }];
    HarnessWhen(@"visible Updates page", ^BOOL {
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [table layoutIfNeeded];
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        HARNESS_CHECK(cell.window && cell.traitCollection.displayScale == 2);
        UISlider *slider = (UISlider *)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UISlider.class]; });
        UIButton *bundle = control(cell, @"Bundle ID");
        UIViewController *stack = table.window.rootViewController;
        HarnessWhen(@"valid certificate loaded", ^BOOL { return slider.enabled; }, ^{
            HARNESS_CHECK(control(cell, @"Spotify").menu.children.count == 2);
            HARNESS_CHECK(!control(cell, @"Add certificate"));
            HARNESS_CHECK([control(cell, @"Certificate").accessibilityValue containsString:@"Test Team"]);
            HARNESS_CHECK(visibleNote(cell, @"Widgets will not be preserved"));
            openCertificates(cell, ^(SGModPage *sheet) {
            HARNESS_CHECK([sheet.tableView numberOfRowsInSection:0] == 4);
            HARNESS_CHECK(visibleNote(sheet.view, @"Test Team") && visibleNote(sheet.view, @"Bundle IDs: com.vojta.*"));
            tapRow(sheet, 0, 1);
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"has expired"));
            tapRow(sheet, 0, 2);
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"App Store profiles cannot install"));
            tapRow(sheet, 0, 3);
            HARNESS_CHECK(slider.enabled);
            [sheet dismissViewControllerAnimated:NO completion:^{
            UIButton *versions = control(cell, @"Retrine version");
            HARNESS_CHECK(versions.menu.children.count == 4 && versions.userInteractionEnabled);
            [versions sendAction:(UIAction *)versions.menu.children[1]];
            HARNESS_CHECK(visibleNote(cell, @"Retrine 1.0.0-beta.35") && visibleNote(cell, @"Installed · Beta"));
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to reinstall"]);
            HARNESS_CHECK([bundle.accessibilityValue isEqual:@"com.vojta.updateharness"]);
            [bundle sendAction:(UIAction *)bundle.menu.children[1]];
            HARNESS_CHECK([bundle.accessibilityValue isEqual:@"com.vojta.retrine"]);
            HARNESS_CHECK(slider.enabled && visibleNote(cell, @"second copy"));
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to install"]);
            [bundle sendAction:(UIAction *)bundle.menu.children.lastObject];
            HarnessWhen(@"custom bundle editor", ^BOOL {
                return stack.presentedViewController.viewIfLoaded.window && !stack.presentedViewController.transitionCoordinator;
            }, ^{
                UIAlertController *alert = (id)stack.presentedViewController;
                HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
                UITextField *field = alert.textFields.firstObject;
                UIAlertAction *save = alert.actions.lastObject;
                field.text = @"com.vojta.bad_id";
                [field sendActionsForControlEvents:UIControlEventEditingChanged];
                HARNESS_CHECK(!save.enabled);
                field.text = @"com.other.app";
                [field sendActionsForControlEvents:UIControlEventEditingChanged];
                HARNESS_CHECK(save.enabled);
                void (^confirm)(UIAlertAction *) = [save valueForKey:@"handler"];
                HARNESS_CHECK(confirm);
                confirm(save);
                UILabel *error = visibleNote(cell, @"can’t sign com.other.app");
                HARNESS_CHECK(!slider.enabled && error && opaqueRGB(error.textColor, error) == 0xFF453A);
                slideTo(slider, 1);
                HARNESS_CHECK(bundle.enabled);
                [stack dismissViewControllerAnimated:NO completion:^{
                    [bundle sendAction:(UIAction *)bundle.menu.children.firstObject];
                    checkNotes(stack, cell, slider);
                }];
            });
            }];
            });
        });
    });
}
