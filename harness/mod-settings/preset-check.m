#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsIndex.h"
#import "Settings/SGGlowSwitch.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGRestartBar.h"
#import "Redesigned/Player/Player.h"
#import "../harness-wait.h"

static void checkLabels(UIView *view) {
    if (view.hidden || !view.alpha) return;
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (id)view;
        if (!label.text.length) return;
        CGSize fit = [label sizeThatFits:CGSizeMake(label.bounds.size.width, CGFLOAT_MAX)];
        HARNESS_CHECK(fit.width <= label.bounds.size.width + 1 && fit.height <= label.bounds.size.height + 1);
        if (label.numberOfLines == 1) HARNESS_CHECK(label.intrinsicContentSize.width <= label.bounds.size.width + 1);
    }
    for (UIView *child in view.subviews) checkLabels(child);
}

static UIListContentConfiguration *render(UITableView *table, NSIndexPath *path) {
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell && !CGRectIsEmpty(cell.frame));
    [cell layoutIfNeeded];
    checkLabels(cell);
    return (id)cell.contentConfiguration;
}

static void tap(UITableView *table, NSIndexPath *path) {
    [table.delegate tableView:table didSelectRowAtIndexPath:path];
}

static void confirm(UINavigationController *nav, dispatch_block_t done) {
    HarnessWhen(@"preset confirmation", ^BOOL {
        return nav.presentedViewController.viewIfLoaded.window && !nav.presentedViewController.transitionCoordinator;
    }, ^{
        UIAlertController *alert = (id)nav.presentedViewController;
        HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.message.length);
        UIAlertAction *action = alert.actions.lastObject;
        HARNESS_CHECK(action.style == UIAlertActionStyleDefault);
        void (^handler)(UIAlertAction *) = [action valueForKey:@"handler"];
        HARNESS_CHECK(handler);
        [alert dismissViewControllerAnimated:NO completion:^{
            handler(action);
            done();
        }];
    });
}

static void backToRoot(SGModPage *root, NSIndexPath *look, BOOL on, dispatch_block_t done) {
    UINavigationController *nav = root.navigationController;
    [nav popViewControllerAnimated:YES];
    HarnessWhen(@"root and restart bar", ^BOOL {
        return nav.topViewController == root && root.viewIfLoaded.window && !nav.transitionCoordinator &&
               !root.tableView.hasUncommittedUpdates && (SGRestartBarRoom(root.tableView) > 0) == on;
    }, ^{
        UITableViewCell *cell = [root.tableView cellForRowAtIndexPath:look];
        SGGlowSwitch *toggle = (id)SGEndWithoutInfo(cell.accessoryView);
        HARNESS_CHECK([toggle isKindOfClass:SGGlowSwitch.class] && toggle.isOn == on && SGRedesignedUIStored() == on);
        done();
    });
}

static void reapplyAndRestore(SGModPage *root, NSIndexPath *entry, NSIndexPath *look) {
    UINavigationController *nav = root.navigationController;
    SGSetEnabled(SGRKeyPlayerMusicIcons, NO);
    tap(root.tableView, entry);
    HarnessWhen(@"customized preset", ^BOOL {
        return nav.topViewController != root && nav.topViewController.viewIfLoaded.window && !nav.transitionCoordinator;
    }, ^{
        SGModPage *page = (id)nav.topViewController;
        UITableView *list = page.tableView;
        NSIndexPath *action = [NSIndexPath indexPathForRow:1 inSection:0];
        HARNESS_CHECK([page.sections.firstObject.rows.firstObject.value() isEqual:@"Customized"]);
        HARNESS_CHECK([render(list, action).text isEqual:@"Reapply"]);
        tap(list, action);
        HARNESS_CHECK(SGEnabled(SGRKeyPlayerMusicIcons) && [page.sections.firstObject.rows.firstObject.value() isEqual:@"On"]);
        HARNESS_CHECK([render(list, action).text isEqual:@"Restore previous settings"]);
        tap(list, action);
        confirm(nav, ^{
            HARNESS_CHECK([page.sections.firstObject.rows.firstObject.value() isEqual:@"Off"] && !SGRestartCount());
            HARNESS_CHECK([render(list, action).text isEqual:@"Apply"]);
            backToRoot(root, look, NO, ^{
                puts("Apple Music preset preview PASS");
                exit(0);
            });
        });
    });
}

void SGCheckMusicPreset(UINavigationController *nav) {
    SGModPage *root = (id)nav.topViewController;
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while (index.running) [index step];
    HARNESS_CHECK([[[index hitsForQuery:@"Apple Music preset"] valueForKey:@"place"] containsObject:@[@"page.musicPreset"]]);
    UITableView *table = root.tableView;
    NSIndexPath *entry = nil, *look = nil;
    for (NSInteger s = 0; s < table.numberOfSections; s++) {
        if (![root.sections[s].title isEqual:@"Look & navigation"]) continue;
        for (NSInteger r = 0; r < [table numberOfRowsInSection:s]; r++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:r inSection:s];
            UIListContentConfiguration *content = (id)[table.dataSource tableView:table cellForRowAtIndexPath:path].contentConfiguration;
            if ([content.text isEqual:@"Apple Music preset"]) entry = path;
            if ([content.text isEqual:@"Redesigned UI"]) look = path;
        }
    }
    HARNESS_CHECK(look && entry && render(table, entry).image);
    HARNESS_CHECK([table cellForRowAtIndexPath:look]);
    tap(table, entry);
    HarnessWhen(@"preset preview", ^BOOL {
        return nav.topViewController != root && nav.topViewController.viewIfLoaded.window && !nav.transitionCoordinator;
    }, ^{
        SGModPage *page = (id)nav.topViewController;
        HARNESS_CHECK([page.title isEqual:@"Apple Music preset"]);
        UITableView *list = page.tableView;
        NSInteger options = 0;
        for (NSInteger s = 1; s < list.numberOfSections; s++) {
            for (NSInteger r = 0; r < [list numberOfRowsInSection:s]; r++) {
                UIListContentConfiguration *content = render(list, [NSIndexPath indexPathForRow:r inSection:s]);
                HARNESS_CHECK(content.text.length && content.secondaryText.length && content.image);
                options++;
            }
        }
        HARNESS_CHECK(options == 21);
        NSIndexPath *action = [NSIndexPath indexPathForRow:1 inSection:0];
        HARNESS_CHECK([render(list, action).text isEqual:@"Apply"]);
        BOOL warning = !SGRedesignAvailable();
        tap(list, action);
        dispatch_block_t applied = ^{
            HARNESS_CHECK([page.sections.firstObject.rows.firstObject.value() isEqual:@"On"] && SGRestartCount() > 0);
            HARNESS_CHECK([render(list, action).text isEqual:@"Restore previous settings"]);
            backToRoot(root, look, YES, ^{
                reapplyAndRestore(root, entry, look);
            });
        };
        if (warning) confirm(nav, applied);
        else applied();
    });
}
