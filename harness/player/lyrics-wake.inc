static CGPoint centerInWindow(UIView *view) {
    return [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:view.window];
}

- (void)runLyricsWakeChecks {
    HarnessWhen(@"portrait player has artwork and lyrics", ^BOOL{
        return self->_host.window && SGRNowPlayingArtwork(NULL, NULL) && SGRPlayerLyricsAvailable();
    }, ^{
        [UIView setAnimationsEnabled:NO];
        BOOL plain = [scenario() hasSuffix:@"plain"];
        if (plain) SGKaraokeKeepLines(SGKaraokePlayingTrack(), SGKaraokeStaticLines(@[@"Untimed verse", @"Untimed chorus"]));
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        NSDictionary *saved = [prefs persistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
        atexit_b(^{
            for (NSString *key in @[SGRKeyLyricsAutoHide, SGKeySingButton, SGRKeyLyricsKeepMic]) {
                if (saved[key]) [prefs setObject:saved[key] forKey:key];
                else [prefs removeObjectForKey:key];
            }
            SGPrefsChanged();
        });
        BOOL keepTitle = [scenario() hasSuffix:@"title"];
        SGSetInt(SGRKeyLyricsAutoHide, keepTitle ? SGRLyricsHideControls : SGRLyricsHideAll);
        SGSetEnabled(SGKeySingButton, YES);
        SGSetEnabled(SGRKeyLyricsKeepMic, YES);
        SGRPlayerToggleLyrics();
        UIView *overlay = lyricsOverlay(self->_host);
        SGRKaraokeView *lines = [overlay valueForKey:@"madeLyrics"];
        UIScrollView *scroll = [lines valueForKey:@"scroll"];
        UIView *controls = nil;
        for (UIViewController *unit in self->_units)
            if ([unit isKindOfClass:_TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit.class]) controls = unit.view;
        HARNESS_CHECK(controls && controls.alpha == 1 && scroll.window);
        UIWindow *window = lines.window;
        CGRect normal = [lines convertRect:lines.bounds toView:window];
        HARNESS_AWAIT(controls.alpha == 0);
        NSInteger before = SGKaraokePositionMs();
        if (plain) {
            HARNESS_CHECK(lines.untimed);
            CGPoint offset = scroll.contentOffset;
            SGHarnessTap(window, CGPointMake(CGRectGetMidX(normal), CGRectGetMidY(normal)));
            HARNESS_AWAIT(controls.alpha == 1);
            HARNESS_CHECK(CGPointEqualToPoint(offset, scroll.contentOffset) && SGKaraokePositionMs() == before);
        } else {
            UIView *(^row)(BOOL) = ^UIView *(BOOL bottom) {
                for (UIView *view in scroll.subviews) {
                    if (![view isKindOfClass:NSClassFromString(@"SGRKaraokeLineView")]) continue;
                    CGPoint at = centerInWindow(view);
                    if (view.hidden || ![view valueForKey:@"line"] ||
                        [(SGKaraokeLine *)[view valueForKey:@"line"] start] == SGKaraokePositionMs()) continue;
                    if (at.y < CGRectGetMinY(normal) || (at.y > CGRectGetMaxY(normal)) != bottom) continue;
                    if ([[window hitTest:at withEvent:nil] isDescendantOfView:scroll]) return view;
                }
                return nil;
            };
            void (^seek)(BOOL) = ^(BOOL bottom) {
                if (!HarnessRunUntil(^BOOL { return row(bottom) != nil; }))
                    HARNESS_FAIL(@"no %@ seek row: controls %.2f, normal %@, scroll %@, offset %@, top %@",
                                 bottom ? @"lower" : @"upper", controls.alpha, NSStringFromCGRect(normal),
                                 NSStringFromCGRect([scroll convertRect:scroll.bounds toView:window]),
                                 NSStringFromCGPoint(scroll.contentOffset), NSStringFromClass(SGTopController().class));
                UIView *view = row(bottom);
                NSInteger expected = [(SGKaraokeLine *)[view valueForKey:@"line"] start];
                SGHarnessTap(window, centerInWindow(view));
                HARNESS_AWAIT(SGKaraokePositionMs() == expected);
            };
            HARNESS_AWAIT(row(YES));
            SGHarnessTap(window, centerInWindow(row(YES)));
            HARNESS_AWAIT(controls.alpha == 1);
            HARNESS_CHECK(SGKaraokePositionMs() == before);
            seek(NO);
            HARNESS_CHECK(controls.alpha == 1);
            HARNESS_AWAIT(controls.alpha == 0);
            seek(NO);
            HARNESS_CHECK(controls.alpha == 0);

            UIView *mic = [lines valueForKey:@"sing"];
            CGPoint micPoint = centerInWindow(mic);
            before = SGKaraokePositionMs();
            void (^dismissExplanation)(void) = ^{
                HARNESS_AWAIT([SGTopController() isKindOfClass:UIAlertController.class] && !SGTopController().isBeingPresented);
                __block BOOL dismissed = NO;
                [SGTopController() dismissViewControllerAnimated:NO completion:^{ dismissed = YES; }];
                HARNESS_AWAIT(dismissed);
            };
            SGHarnessTap(window, micPoint);
            dismissExplanation();
            HARNESS_CHECK(controls.alpha == 0 && SGKaraokePositionMs() == before);
            // Sing presents the alert at pan begin, before the shared synthetic finger is free for the lyrics.
            UITouch *finger = SGHarnessTouchDown(window, micPoint);
            CGPoint end = CGPointMake(micPoint.x, micPoint.y - 60);
            __block BOOL lifted = NO;
            moveVolumeFinger(finger, end, ^{
                SGHarnessTouchUp(finger, end);
                lifted = YES;
            });
            HARNESS_AWAIT(lifted);
            dismissExplanation();
            HARNESS_CHECK(controls.alpha == 0 && SGKaraokePositionMs() == before && ![[mic valueForKey:@"expanded"] boolValue]);

            HARNESS_AWAIT(row(YES));
            CGPoint from = centerInWindow(row(YES));
            CGFloat y = scroll.contentOffset.y;
            SGHarnessDrag(window, from, CGPointMake(from.x, from.y - 90), 0.25);
            HARNESS_AWAIT(scroll.contentOffset.y > y && !scroll.dragging && !scroll.decelerating);
            HARNESS_CHECK(controls.alpha == 0 && SGKaraokePositionMs() == before);
            seek(YES);
            HARNESS_CHECK(controls.alpha == 0);
            UIView *tilt = self->_tilt, *parent = tilt.superview;
            NSUInteger index = [parent.subviews indexOfObject:tilt];
            [tilt removeFromSuperview];
            [self layOut];
            HARNESS_CHECK(CGRectIsNull(SGRPlayerArtworkAreaIn(self->_host)) && lines.window);
            HARNESS_AWAIT(row(NO));
            UIView *upper = row(NO);
            NSInteger expected = [(SGKaraokeLine *)[upper valueForKey:@"line"] start];
            SGHarnessTap(window, centerInWindow(upper));
            HARNESS_AWAIT(controls.alpha != 0 || SGKaraokePositionMs() == expected);
            HARNESS_CHECK(controls.alpha == 0 && SGKaraokePositionMs() == expected);
            before = SGKaraokePositionMs();
            HARNESS_AWAIT(row(YES));
            SGHarnessTap(window, centerInWindow(row(YES)));
            HARNESS_AWAIT(controls.alpha == 1);
            HARNESS_CHECK(SGKaraokePositionMs() == before);
            [parent insertSubview:tilt atIndex:index];
            [self layOut];
            HARNESS_CHECK(!CGRectIsNull(SGRPlayerArtworkAreaIn(self->_host)));

            if (keepTitle) HARNESS_AWAIT(controls.alpha == 0);
            UIView *thumb = [overlay valueForKey:@"thumb"];
            HARNESS_CHECK(thumb.window && thumb.alpha == 1 && SGRPlayerLyricsOpen());
            SGHarnessTap(window, centerInWindow(thumb));
            HARNESS_AWAIT(!SGRPlayerLyricsOpen() && !overlay.window && controls.alpha == 1);
        }
        NSLog(@"[harness] %@ checks: 1 of 1 right -- PASS", scenario());
        exit(0);
    });
}
