// The lyricists' row under the last line, in the real view over the real LyricsWriters.m.
#import "Shared/LyricsSources/LyricsWriters.h"

extern NSNumber *SGHarnessContrast, *SGHarnessTransparency;

// Catalyst gives the unscaled font back even for an Accessibility XL trait override; the cap is the page's own.
static IMP systemWritersFont;
static UIFont *writersAccessibilityFont(UIFontMetrics *metrics, SEL selector, UIFont *font, CGFloat most, UITraitCollection *traits) {
    if ([traits.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraLarge])
        return [font fontWithSize:MIN(most, 2 * font.pointSize)];
    return ((UIFont *(*)(id, SEL, UIFont *, CGFloat, UITraitCollection *))systemWritersFont)(metrics, selector, font, most, traits);
}

// What the page itself says about a view being read, which UIKit's getter does not tell from its own default.
static IMP systemSetElement;
static NSMapTable<id, NSNumber *> *writersOwnElement;
static void writersSetElement(id view, SEL selector, BOOL element) {
    [writersOwnElement setObject:@(element) forKey:view];
    ((void (*)(id, SEL, BOOL))systemSetElement)(view, selector, element);
}

static void writersChecks(UIWindow *window) {
    extern id SGPlayerState(void);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyLyricsLook, SGRKeyLyricsStyle, SGRKeyLyricsColors, SGRKeyLyricsTextOrder, SGRKeyLyricsTranslation,
        SGRKeyLyricsPronunciation, SGRKeyLyricsAutoTranslation, SGKeyLyricsRomanised, SGKeyLyricsCulturalNotes,
        SGKeyLyricsCredit, SGKeyLyricsDelay];
    NSDictionary *saved = [defaults dictionaryWithValuesForKeys:keys];
    for (NSString *key in keys) [defaults removeObjectForKey:key];
    [defaults setBool:YES forKey:SGKeyLyricsCredit];
    SGHarnessReducedMotion = @YES;
    SGHarnessContrast = SGHarnessTransparency = @NO;
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    writersOwnElement = [NSMapTable weakToStrongObjectsMapTable];
    Method setElement = class_getInstanceMethod(UILabel.class, @selector(setIsAccessibilityElement:));
    systemSetElement = method_setImplementation(setElement, (IMP)writersSetElement);
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 390, 600)];
    view.traitOverrides.displayScale = 2;
    view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [root.view addSubview:view];
    UILabel *names = [view valueForKey:@"writers"], *credit = [view valueForKey:@"credit"];
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    UIView *(^row)(NSUInteger) = ^UIView *(NSUInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    // The names are kept between runs, so each run has songs of its own.
    NSString *run = NSUUID.UUID.UUIDString;
    NSString *(^song)(NSString *) = ^NSString *(NSString *name) { return [NSString stringWithFormat:@"%@-%@", name, run]; };
    void (^at)(NSInteger) = ^(NSInteger ms) {
        SGHarnessStartClock(ms, 0, -1, 0);
        autoTick(view);
    };
    void (^show)(NSString *, NSArray *, NSInteger) = ^(NSString *track, NSArray *lines, NSInteger ms) {
        SGHarnessPlayingTrack = track;
        SGKaraokeKeepLines(track, lines);
        at(ms);
        HARNESS_AWAIT([[view valueForKey:@"tops"] count] == lines.count);
        autoTick(view);
        HARNESS_AWAIT(!view.hidden);
    };
    BOOL (^lit)(void) = ^BOOL { return CGColorGetAlpha(names.textColor.CGColor) > 0.99; };
    BOOL (^read)(void) = ^BOOL { return [view.accessibilityElements containsObject:names]; };
    void (^length)(double) = ^(double seconds) { [SGPlayerState() setValue:@(seconds) forKey:@"duration"]; };

    length(60);
    NSArray *numbers = @[sungLine(0, @"Hello"), sungLine(40000, @"1 2 3")];
    SGLyricsNoteWriters(song(@"numbers"), @[@"Ada Writer"]);
    show(song(@"numbers"), numbers, 1000);
    check([names.text isEqual:@"Lyrics by Ada Writer"] && !names.hidden && !lit(), @"a last line of numbers is still to be sung");
    check(fabs(CGColorGetAlpha(names.textColor.CGColor) - kExpectedWhiteWaitingAlpha) < 0.01, @"the lyricists wait in the lines' waiting ink");
    at(41400);
    check(!lit(), @"the numbers are sung out before the lyricists light up");
    at(41500);
    check(lit(), @"the lyricists light up as the numbers end");
    SGLyricsNoteWriters(song(@"rest"), @[@"Ada Writer"]);
    show(song(@"rest"), @[sungLine(0, @"Hello"), sungLine(40000, @"\u266a")], 1000);
    check(lit(), @"a rest's mark after the last line is not waited for");

    SGKaraokeLine *endless = sungLine(20000, @"1 2 3");
    endless.timing = SGKaraokeTimingLine;
    endless.end = endless.start;
    NSArray *open = @[sungLine(10000, @"Hello"), endless];
    [defaults setInteger:1000 forKey:SGKeyLyricsDelay];
    length(0);
    SGLyricsNoteWriters(song(@"open"), @[@"Ada Writer"]);
    show(song(@"open"), open, 59500);
    check(!lit(), @"an open last line in a song of unknown length is not over");
    length(60);
    at(59900);
    check(!lit(), @"an open last line closes with the song");
    at(60000);
    check(lit(), @"the length known late still ends the last line");
    at(59500);
    [defaults removeObjectForKey:SGKeyLyricsDelay];
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffsetsDidChangeNotification object:nil];
    autoTick(view);
    check(!lit(), @"an offset taken off moves the end of an open last line with it");
    at(60000);
    check(lit(), @"and the lyricists light up at the song's end again");

    NSString *late = song(@"late");
    show(late, numbers, 50000);
    check(names.hidden && !names.text.length && !read(), @"a song without lyricists has no row, and nothing for VoiceOver");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    scroll.contentOffset = CGPointMake(0, -40);
    SGLyricsNoteWriters(late, @[@"Ada Writer"]);
    autoTick(view);
    check(!names.hidden && !lit() && scroll.contentOffset.y == -40, @"lyricists arriving under a browsed page neither light up nor move it");
    UIView *before = row(0);
    [view restyle];
    HARNESS_AWAIT(row(0) && row(0) != before);
    autoTick(view);
    check(!lit() && fabs(scroll.contentOffset.y + 40) < 1, @"laying the browsed page out again does not light them either");
    [view followSong];
    check(lit() && !scroll.contentOffset.y, @"following the song again lights them");
    NSArray *elements = view.accessibilityElements;
    // UIKit has a label read its text only once a screen reader or automation has turned accessibility on in the
    // process. Until then the row must answer as any label does, with nothing of its own keeping it silent.
    UILabel *plain = [UILabel new];
    plain.text = @"Lyrics by Ada Writer";
    NSNumber *own = [writersOwnElement objectForKey:names];
    BOOL readable = own ? own.boolValue : names.isAccessibilityElement == plain.isAccessibilityElement;
    check(read() && [elements indexOfObject:names] == [elements indexOfObject:row(1)] + 1 &&
          [names.accessibilityLabel ?: names.text isEqual:plain.text] && readable &&
          (names.accessibilityTraits & UIAccessibilityTraitStaticText), @"VoiceOver reads the lyricists after the last line");

    NSMutableArray *many = [NSMutableArray array];
    for (NSInteger i = 0; i < 12; i++) [many addObject:[NSString stringWithFormat:@"Writer With A Long Name %ld", (long)i]];
    SGLyricsNoteWriters(late, many);
    BOOL (^fits)(void) = ^BOOL {
        CGSize size = [names sizeThatFits:CGSizeMake(326, CGFLOAT_MAX)];
        return fabs(CGRectGetHeight(names.frame) - ceil(size.height)) < 0.01 && CGRectGetMinY(names.frame) >= CGRectGetMaxY(row(1).frame) &&
            credit.text.length && CGRectGetMinY(credit.frame) >= CGRectGetMaxY(names.frame);
    };
    check(names.font.pointSize == 20 && fits(), @"lyricists two thirds the size of a 30 pt line wrap in full above the source");
    SGRLyricsLook look = SGRLyricsLookNow();
    look.size = 39;
    SGRSetLyricsLook(look, nil);
    HARNESS_AWAIT(names.font.pointSize == 26);
    check(fits(), @"a new lyric size resizes the lyricists and the room they take");
    SGRSetLyricsTextLook(SGRLyricsTextLyrics, (SGRLyricsTextLook){100, 0, 100});
    HARNESS_AWAIT([names.font.fontName isEqual:[UIFont systemFontOfSize:26 weight:UIFontWeightRegular].fontName]);
    check(fits(), @"a new lyric weight is the lyricists' too");
    view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraLarge;
    [view updateTraitsIfNeeded];
    Method scaled = class_getInstanceMethod(UIFontMetrics.class,
                                            @selector(scaledFontForFont:maximumPointSize:compatibleWithTraitCollection:));
    systemWritersFont = method_setImplementation(scaled, (IMP)writersAccessibilityFont);
    [NSNotificationCenter.defaultCenter postNotificationName:UIContentSizeCategoryDidChangeNotification object:nil];
    HARNESS_AWAIT(names.font.pointSize > 26);
    check(names.font.pointSize < 39 && fits(), @"Dynamic Type grows the lyricists, still under a line's size");
    method_setImplementation(scaled, systemWritersFont);
    SGRSetLyricsTextLook(SGRLyricsTextLyrics, SGRLyricsTextLookDefault(SGRLyricsTextLyrics));
    view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;

    show(song(@"next"), numbers, 50000);
    SGLyricsNoteWriters(late, @[@"Someone Else"]);
    autoTick(view);
    check(names.hidden && !names.text.length && !read(), @"the next song clears the lyricists, and late ones of the last song stay away");

    SGKaraokeLine *reply = sungLine(4000, @"And me too");
    reply.align = SGKaraokeAlignTrailing;
    NSArray<NSArray *> *sides = @[@[@"left", sungLine(4000, @"Goodbye"), @NO], @[@"rtl", sungLine(4000, @"\u05e9\u05dc\u05d5\u05dd"), @YES],
                                  @[@"reply", reply, @YES]];
    for (NSArray *side in sides) {
        SGLyricsNoteWriters(song(side[0]), @[@"Ada Writer"]);
        show(song(side[0]), @[sungLine(0, @"Hello"), side[1]], 4100);
        BOOL right = [side[2] boolValue];
        check(names.textAlignment == (right ? NSTextAlignmentRight : NSTextAlignmentLeft) &&
              (right ? CGRectGetMaxX(names.frame) == 358 : CGRectGetMinX(names.frame) == 32),
              [@"the lyricists keep to the last line's edge: " stringByAppendingString:side[0]]);
    }
    NSMutableArray *long_ = [NSMutableArray array];
    for (NSInteger i = 0; i < 30; i++) [long_ addObject:sungLine(i * 2000, @"Verse")];
    SGLyricsNoteWriters(song(@"far"), @[@"Ada Writer"]);
    show(song(@"far"), long_, 0);
    check(!names.hidden && !read(), @"VoiceOver is not offered lyricists many lines below the page");

    [view removeFromSuperview];
    method_setImplementation(setElement, systemSetElement);
    length(0);
    SGHarnessReducedMotion = SGHarnessContrast = SGHarnessTransparency = nil;
    for (NSString *key in keys) {
        if (saved[key] == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:saved[key] forKey:key];
    }
}
