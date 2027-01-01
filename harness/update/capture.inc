// `capture`: the Updates page written as PNGs into $UPDATE_SHOTS, for a person to look at.
static void drawShot(UIWindow *window, NSString *name) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 2;
    NSData *png = [[[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size format:format]
        PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
            [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
        }];
    NSString *file = [NSString stringWithFormat:@"%s/%@.png", getenv("UPDATE_SHOTS") ?: "", name];
    if (![png writeToFile:file atomically:YES]) HARNESS_FAIL(@"could not write %@", file);
}

static void settle(dispatch_block_t next) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 6 / 10), dispatch_get_main_queue(), next);
}

static void takeShots(UITableView *table, NSArray<NSString *> *widths, NSString *tag) {
    if (!widths.count) {
        puts("PASS captured");
        exit(0);
    }
    UIWindow *window = table.window;
    NSString *name = [NSString stringWithFormat:@"%@-%@", tag, widths.firstObject];
    window.frame = CGRectMake(0, 0, widths.firstObject.doubleValue, SGAccessibilityTextSize() ? 1900 : 1000);
    [window layoutIfNeeded];
    SGUpdaterFlow *cell = (SGUpdaterFlow *)[table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK(cell);
    [cell setValue:@"9.1.92" forKey:@"spotifyVersion"];
    [cell updateSpotify];
    [cell chooseBundle:@"net.dusk122.hercules29"];
    [table reloadData];
    dispatch_block_t next = ^{ takeShots(table, [widths subarrayWithRange:NSMakeRange(1, widths.count - 1)], tag); };
    settle(^{
        drawShot(window, name);
        if (![NSProcessInfo.processInfo.arguments containsObject:@"states"]) {
            next();
            return;
        }
        [cell start:SGL(@"updater.preparing", @"Preparing Retrine…")];
        settle(^{
            drawShot(window, [name stringByAppendingString:@"-installing"]);
            [cell finish:SGL(@"updater.stage_error", @"Could not prepare this release. Check the connection and free space, or try another version.")];
            settle(^{
                drawShot(window, [name stringByAppendingString:@"-error"]);
                [cell finish:nil];
                openCertificates(cell, ^(SGModPage *page) {
                    settle(^{
                        drawShot(window, [name stringByAppendingString:@"-certificates"]);
                        [page dismissViewControllerAnimated:NO completion:^{
                            UIButton *versions = control(cell, SGL(@"updater.release", @"Retrine version"));
                            if (@available(iOS 17.4, *)) [versions performPrimaryAction];
                            settle(^{
                                drawShot(window, [name stringByAppendingString:@"-versions"]);
                                [versions.contextMenuInteraction dismissMenu];
                                settle(next);
                            });
                        }];
                    });
                });
            });
        });
    });
}

static void capture(UITableView *table) {
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    NSUserDefaults *given = NSUserDefaults.standardUserDefaults;
    if ([arguments containsObject:@"light"]) {
        SGPageColors = [UpdateLightTheme new];
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    }
    HarnessWhen(@"visible Updates page to capture", ^BOOL {
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        if ([arguments containsObject:@"rtl"]) table.window.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
        settle(^{ takeShots(table, [[given stringForKey:@"shotWidths"] componentsSeparatedByString:@","], [given stringForKey:@"shotTag"]); });
    });
}
