// iOS Simulator harness verifying ExploreCarouselView, ExploreExperienceView, ExploreMotifLayer,
// SearchCards.x glass-off motif rendering/cleanup, live category-card detection, playback matching,
// URI-less action gating, bounded image retention, and SGRPalette ambient backdrop integration.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "ExploreCarouselView.h"
#import "ExploreExperienceView.h"
#import "ExploreModel.h"
#import "ExploreMotifLayer.h"
#import "Search.h"
#import "Redesigned/Kit/SGRTokens.h"

// Controllable Kit & Search preference stubs for deterministic Simulator testing.
NSString *const SGRSearchListIdentifier = @"BrowsePage.ContentScrollView";
const CGFloat SGRSideMargin = 16.0;
const CGFloat SGRGrid = 8.0;
const CGFloat SGRRadiusCard = 16.0;
const CGFloat SGRRadiusArtwork = 12.0;
const CGFloat SGRRadiusCover = 8.0;
const CGFloat SGRRadiusThumb = 6.0;
const NSTimeInterval SGRCrossfade = 0.35;

static BOOL gGlassCards = YES;
static BOOL gExploreCards = YES;
static BOOL gReduceMotion = NO;
static BOOL gReduceTransparency = NO;
static BOOL gIncreaseContrast = NO;
static NSUInteger gAnimatedCalls = 0;

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return YES; }
BOOL SGEnabled(NSString *key) {
    if ([key isEqualToString:SGRKeySearchGlassCards]) return gGlassCards;
    if ([key isEqualToString:SGRKeySearchExploreCards]) return gExploreCards;
    return YES;
}
BOOL SGRReduceMotion(void) { return gReduceMotion; }
BOOL SGRReduceTransparency(void) { return gReduceTransparency; }
BOOL SGRIncreaseContrast(void) { return gIncreaseContrast; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1.0 alpha:gIncreaseContrast ? 0.80 : 0.65]; }
UIColor *SGRPageSecondary(void) { return SGRSecondary(); }
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1.0 alpha:0.4]; }
UIColor *SGRNeutralField(void) { return [UIColor colorWithWhite:0.07 alpha:1.0]; }
UIColor *SGRSolidGlassFill(void) { return [UIColor colorWithWhite:1.0 alpha:0.16]; }
NSString *SGL(NSString *key, NSString *english) { (void)key; return english; }
void SGShapeGlass(UIView *view, CGFloat radius, BOOL capsule) {
    (void)capsule;
    view.layer.cornerRadius = radius;
}
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory cap) {
    (void)cap;
    CGFloat base = [style isEqualToString:UIFontTextStyleTitle3] ? 20.0
                 : [style isEqualToString:UIFontTextStyleHeadline] ? 17.0 : 16.0;
    return [UIFont systemFontOfSize:base weight:weight];
}
void SGRObserveVisibilityForKey(UIView *view, const void *key, dispatch_block_t changed) {
    (void)view; (void)key; (void)changed;
}
BOOL SGRObserveText(UILabel *label, void (^changed)(UILabel *)) {
    (void)label; (void)changed;
    return YES;
}
BOOL SGRObserveLayout(UIView *view, void (^laidOut)(UIView *)) {
    (void)view; (void)laidOut;
    return YES;
}

void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    (void)motion;
    if (!gReduceMotion) gAnimatedCalls++;
    if (animations) animations();
    if (completion) completion(YES);
}

// Mock Spotify Encore Box & Label classes exercised by SearchCards.x.
@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box : UIView
@property (nonatomic, getter=isHighlighted) BOOL highlighted;
@end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box
- (void)layoutSubviews { [super layoutSubviews]; }
@end

@interface SPTEncoreLabel : UIView
@end
@implementation SPTEncoreLabel
@end

@interface SGRExploreHarnessScrollList : UICollectionView
@property (nonatomic) BOOL simulatedDragging;
@property (nonatomic) NSUInteger origInsetCalls;
@end
@implementation SGRExploreHarnessScrollList
- (BOOL)isDragging { return _simulatedDragging || [super isDragging]; }
- (void)setContentInset:(UIEdgeInsets)inset {
    // Mirrors SearchPage.x %hook UICollectionView -setContentInset: interception contract.
    if ([SGRExploreExperienceView interceptContentInset:&inset forList:self]) return;
    _origInsetCalls++;
    [super setContentInset:inset];
}
@end

static NSCalendar *utcCalendar(void) {
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    return cal;
}

static NSDate *utcDate(NSInteger y, NSInteger m, NSInteger d) {
    NSDateComponents *c = [NSDateComponents new];
    c.year = y; c.month = m; c.day = d; c.hour = 12;
    return [utcCalendar() dateFromComponents:c];
}

// Explicitly pins scale = 2.0 so 1x CI runners and 2x Macs produce identical bitmaps.
static UIImage *renderSolidSquare(UIColor *color, CGSize size) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 2.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [ctx fillRect:(CGRect){CGPointZero, size}];
    }];
}

static BOOL imageHasPixelVariance(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg) return NO;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (!w || !h) return NO;
    size_t bytesPerRow = w * 4;
    uint8_t *buf = calloc(h, bytesPerRow);
    if (!buf) return NO;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, bytesPerRow, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);

    uint8_t r0 = buf[0], g0 = buf[1], b0 = buf[2];
    BOOL varied = NO;
    for (size_t i = 4; i < w * h * 4; i += 4) {
        if (abs((int)buf[i] - (int)r0) > 12 || abs((int)buf[i + 1] - (int)g0) > 12 || abs((int)buf[i + 2] - (int)b0) > 12) {
            varied = YES;
            break;
        }
    }
    free(buf);
    return varied;
}

static UIImage *snapshotViewPinned2x(UIView *view) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 2.0;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [view.layer renderInContext:ctx.CGContext];
    }];
}

static SGRExploreSnapshot *makeTestSnapshot(NSDate *now, NSCalendar *cal) {
    SGRExploreCardItem *c0 = [SGRExploreCardItem new];
    c0.uri = @"spotify:album:stack0";
    c0.title = @"NEON HORIZONS";
    c0.subtitle = @"Luna Park";
    c0.kind = SGRExploreItemKindAlbum;
    c0.releaseDate = SGRExploreParseReleaseDate(@"2026-12-27", cal); // Out 6 days ago
    c0.genre = @"Pop";

    SGRExploreCardItem *c1 = [SGRExploreCardItem new];
    c1.uri = @"spotify:album:stack1";
    c1.title = @"MIDNIGHT SIGNAL";
    c1.subtitle = @"Echo District";
    c1.kind = SGRExploreItemKindSingle;
    c1.releaseDate = nil; // intentionally nil -> must omit date pill
    c1.genre = nil;       // intentionally nil -> must omit genre pill

    SGRExploreCardItem *c2 = [SGRExploreCardItem new];
    c2.uri = @"spotify:album:stack2";
    c2.title = @"BARE ARCHIVE";
    c2.subtitle = @"Studio Nine";
    c2.kind = SGRExploreItemKindUnknown;
    c2.releaseDate = nil;
    c2.genre = nil;

    SGRExploreCardItem *h1 = [SGRExploreCardItem new];
    h1.uri = @"spotify:track:hot1";
    h1.title = @"Velvet Sky";
    h1.subtitle = @"Luna Park";
    h1.kind = SGRExploreItemKindTrack;
    h1.categoryTags = @[@"Hits"];
    h1.genre = @"Pop";

    SGRExploreCardItem *h2 = [SGRExploreCardItem new];
    h2.uri = @"spotify:track:hot2";
    h2.title = @"Static Pulse";
    h2.subtitle = @"Echo District";
    h2.kind = SGRExploreItemKindTrack;
    h2.categoryTags = @[@"Hits"];
    h2.genre = @"Alternative";

    SGRExploreCardItem *h3 = [SGRExploreCardItem new];
    h3.uri = @"spotify:track:hot3";
    h3.title = @"Gold Rush";
    h3.subtitle = @"Nova Wave";
    h3.kind = SGRExploreItemKindTrack;
    h3.releaseDate = SGRExploreParseReleaseDate(@"2026-12-30", cal);
    h3.genre = @"Pop";

    SGRExploreArtistItem *a1 = [SGRExploreArtistItem new];
    a1.uri = @"spotify:artist:art1";
    a1.name = @"Luna Park";
    a1.playCount = 54;

    SGRExploreArtistItem *a2 = [SGRExploreArtistItem new];
    a2.uri = @"spotify:artist:art2";
    a2.name = @"Echo District";
    a2.playCount = 31;

    SGRExploreMoodTile *m1 = [SGRExploreMoodTile new];
    m1.title = @"COMMUTE";
    m1.red = 0.06; m1.green = 0.36; m1.blue = 0.25; m1.alpha = 1.0;

    SGRExploreMoodTile *m2 = [SGRExploreMoodTile new];
    m2.title = @"FEEL GOOD & LATE NIGHT ELECTRONIC";
    m2.red = 0.44; m2.green = 0.38; m2.blue = 0.09; m2.alpha = 1.0;

    return SGRExploreBuildSnapshot(@[c0, c1, c2], @[h1, h2, h3], @[a1, a2], @"Most played in your library", @[m1, m2], now, cal);
}

static NSUInteger countMotifLayersIn(CALayer *root) {
    NSUInteger count = 0;
    for (CALayer *sub in root.sublayers) {
        if ([sub isKindOfClass:SGRExploreMotifLayer.class]) count++;
        count += countMotifLayersIn(sub);
    }
    return count;
}

static void checkCategoryCardDetectionAndGlassOffMotif(UIView *host) {
    // A. Real category-card detection: tall non-category list must NOT trigger Moods & genres heading.
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 390, 600)
                                                collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.accessibilityIdentifier = SGRSearchListIdentifier;
    list.contentSize = CGSizeMake(390, 900);

    UICollectionViewCell *promoCell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 220)];
    UIView *promoRoot = [[UIView alloc] initWithFrame:promoCell.bounds];
    promoRoot.accessibilityIdentifier = @"WatchFeedCarouselEntryPointElement";
    [promoCell.contentView addSubview:promoRoot];
    [list addSubview:promoCell];
    HARNESS_CHECK(!SGRExploreListHasVisibleCategoryCards(list, NO));

    // Collapsed 0-height CategoryCardBrowse cell must NOT trigger heading.
    UICollectionViewCell *collapsedCell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 177, 0)];
    UIControl *collapsedCard = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, 177, 108)];
    collapsedCard.accessibilityIdentifier = @"Components.UI.CategoryCardBrowse";
    [collapsedCell.contentView addSubview:collapsedCard];
    [list addSubview:collapsedCell];
    HARNESS_CHECK(!SGRExploreListHasVisibleCategoryCards(list, NO));

    // Visible non-collapsed CategoryCardBrowse cell triggers heading ONLY when hidesGenres == NO.
    UICollectionViewCell *catCell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(16, 240, 177, 108)];
    UIControl *control = [[UIControl alloc] initWithFrame:catCell.bounds];
    control.accessibilityIdentifier = @"Components.UI.CategoryCardBrowse";
    [catCell.contentView addSubview:control];
    [list addSubview:catCell];
    HARNESS_CHECK(SGRExploreListHasVisibleCategoryCards(list, NO));
    HARNESS_CHECK(!SGRExploreListHasVisibleCategoryCards(list, YES));

    // B. Real SearchCards.x hook: glass OFF + Explore ON must render dot-matrix motif and clean up when toggled OFF.
    HARNESS_CHECK(NSClassFromString(@"_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box") != nil);
    _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box *box =
        [[_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box alloc] initWithFrame:control.bounds];
    [control addSubview:box];
    CAShapeLayer *fill = [CAShapeLayer layer];
    fill.fillColor = [UIColor colorWithRed:0.06 green:0.36 blue:0.25 alpha:1.0].CGColor;
    [box.layer addSublayer:fill];
    UIView *content = [[UIView alloc] initWithFrame:box.bounds];
    content.clipsToBounds = YES;
    content.layer.cornerRadius = 4.0;
    [box addSubview:content];
    SPTEncoreLabel *holder = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(8, 8, 120, 20)];
    UILabel *nativeTitle = [[UILabel alloc] initWithFrame:holder.bounds];
    nativeTitle.text = @"COMMUTE";
    nativeTitle.textColor = UIColor.whiteColor;
    [holder addSubview:nativeTitle];
    [content addSubview:holder];
    [host addSubview:list];

    gGlassCards = NO;
    gExploreCards = YES;
    [box layoutSubviews];
    [content.layer layoutIfNeeded];
    HARNESS_CHECK(countMotifLayersIn(content.layer) == 1);
    HARNESS_CHECK(content.layer.cornerRadius == 4.0);
    HARNESS_CHECK(nativeTitle.alpha == 1.0);
    HARNESS_CHECK(imageHasPixelVariance(snapshotViewPinned2x(content)));

    // Toggling SGRKeySearchExploreCards OFF must remove the glass-off motif completely.
    gExploreCards = NO;
    [box layoutSubviews];
    HARNESS_CHECK(countMotifLayersIn(content.layer) == 0);

    // Turning both Glass ON and Explore ON keeps a single motif inside plate.layer (never duplicates).
    gGlassCards = YES;
    gExploreCards = YES;
    [box layoutSubviews];
    HARNESS_CHECK(countMotifLayersIn(content.layer) == 1);

    // Turning Explore OFF with Glass ON removes motif while preserving glass card.
    gExploreCards = NO;
    [box layoutSubviews];
    HARNESS_CHECK(countMotifLayersIn(content.layer) == 0);

    gGlassCards = YES;
    gExploreCards = YES;
    [list removeFromSuperview];
}

static void checkBrowseScrollInsetRegression(UIView *host) {
    SGRExploreHarnessScrollList *list = [[SGRExploreHarnessScrollList alloc] initWithFrame:CGRectMake(0, 0, 390, 844)
                                                                      collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentSize = CGSizeMake(390, 1800);
    list.contentInset = UIEdgeInsetsMake(112.0, 0, 100.0, 0);
    list.contentOffset = CGPointMake(0, -112.0);
    [host addSubview:list];

    UIView *explore = [[UIView alloc] initWithFrame:CGRectZero];

    // a) Initial commit captures raw baseline B=112 and commits H=580 -> top=692, snaps offset at rest.
    HARNESS_CHECK(SGRExploreApplyListInset(list, explore, 580.0));
    CGFloat committed = 0;
    HARNESS_CHECK(SGRExploreIsListInsetOwned(list, &committed) && fabs(committed - 580.0) < 0.5);
    HARNESS_CHECK(fabs(list.contentInset.top - 692.0) < 0.5);
    HARNESS_CHECK(fabs(list.contentOffset.y - (-692.0)) < 0.5);
    HARNESS_CHECK(explore.superview == list && fabs(explore.frame.origin.y - (-580.0)) < 0.5);

    // Simulate downward scroll (-692 -> +864.7) and reverse scroll (+864.7 -> -692) while Spotify
    // repeatedly writes raw baseline {112, 0, 100, 0}: top MUST stay 692 (never clamping reverse scroll)
    // and identical effective insets MUST short-circuit with 0 redundant %orig calls.
    NSUInteger callsBeforeScroll = list.origInsetCalls;
    const CGFloat scrollPositions[] = { -450.0, 0.0, 409.7, 554.7, 864.7, 400.0, -450.0, -692.0 };
    for (size_t i = 0; i < sizeof(scrollPositions) / sizeof(*scrollPositions); i++) {
        list.contentOffset = CGPointMake(0, scrollPositions[i]);
        list.contentInset = UIEdgeInsetsMake(112.0, 0, 100.0, 0);
        HARNESS_CHECK(fabs(list.contentInset.top - 692.0) < 0.5);
        HARNESS_CHECK(fabs(list.contentOffset.y - scrollPositions[i]) < 0.5);
    }
    HARNESS_CHECK(list.origInsetCalls == callsBeforeScroll);

    // b) Spotify updating bottom inset {112, 0, 160, 0} preserves top = B + H (692) while applying bottom = 160.
    list.contentInset = UIEdgeInsetsMake(112.0, 0, 160.0, 0);
    HARNESS_CHECK(list.origInsetCalls == callsBeforeScroll + 1);
    HARNESS_CHECK(fabs(list.contentInset.top - 692.0) < 0.5);
    HARNESS_CHECK(fabs(list.contentInset.bottom - 160.0) < 0.5);
    // Repeating {112, 0, 160, 0} short-circuits with 0 extra %orig calls.
    list.contentInset = UIEdgeInsetsMake(112.0, 0, 160.0, 0);
    HARNESS_CHECK(list.origInsetCalls == callsBeforeScroll + 1);

    // c) Height change (580 -> 620) arriving during active drag is deferred without mutating inset/offset
    //    and reconciles cleanly via kCFRunLoopDefaultMode observer once dragging ends (zero NSTimer).
    list.simulatedDragging = YES;
    list.contentOffset = CGPointMake(0, 300.0);
    HARNESS_CHECK(!SGRExploreApplyListInset(list, explore, 620.0));
    HARNESS_CHECK(SGRExploreHasDeferredInset(list));
    HARNESS_CHECK(fabs(list.contentInset.top - 692.0) < 0.5);
    HARNESS_CHECK(fabs(explore.frame.size.height - 580.0) < 0.5);
    HARNESS_CHECK(fabs(list.contentOffset.y - 300.0) < 0.5);

    list.simulatedDragging = NO;
    NSDate *settleDeadline = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while (SGRExploreHasDeferredInset(list) && [settleDeadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    HARNESS_CHECK(!SGRExploreHasDeferredInset(list));
    HARNESS_CHECK(fabs(explore.frame.size.height - 620.0) < 0.5);
    HARNESS_CHECK(fabs(explore.frame.origin.y - (-620.0)) < 0.5);
    HARNESS_CHECK(fabs(list.contentInset.top - 732.0) < 0.5); // B(112) + H(620)
    HARNESS_CHECK(fabs(list.contentOffset.y - 300.0) < 0.5);

    // d) List handoff & Explore OFF restore exact raw baseline B=112 once and release ownership.
    NSUInteger callsBeforeRelease = list.origInsetCalls;
    HARNESS_CHECK(SGRExploreReleaseListInset(list, explore));
    HARNESS_CHECK(list.origInsetCalls == callsBeforeRelease + 1);
    HARNESS_CHECK(fabs(list.contentInset.top - 112.0) < 0.5);
    HARNESS_CHECK(!SGRExploreIsListInsetOwned(list, NULL));
    HARNESS_CHECK(explore.superview == nil && explore.hidden);
    // Repeated release is a 0-call no-op and Spotify writes pass through directly afterward.
    HARNESS_CHECK(!SGRExploreReleaseListInset(list, explore));
    HARNESS_CHECK(list.origInsetCalls == callsBeforeRelease + 1);
    list.contentInset = UIEdgeInsetsMake(96.0, 0, 100.0, 0);
    HARNESS_CHECK(fabs(list.contentInset.top - 96.0) < 0.5);

    // Handoff to a second list owns & restores it independently.
    SGRExploreHarnessScrollList *list2 = [[SGRExploreHarnessScrollList alloc] initWithFrame:CGRectMake(0, 0, 390, 844)
                                                                       collectionViewLayout:[UICollectionViewFlowLayout new]];
    list2.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list2.contentInset = UIEdgeInsetsMake(112.0, 0, 100.0, 0);
    list2.contentOffset = CGPointMake(0, -112.0);
    [host addSubview:list2];
    HARNESS_CHECK(SGRExploreApplyListInset(list2, explore, 580.0));
    HARNESS_CHECK(fabs(list2.contentInset.top - 692.0) < 0.5);

    // e) Unavailable-layout teardown while list2 remains attached to a window and has a deferred height:
    //    cancel deferred observer + coalesced release must clear ownership, restore exact baseline B=112,
    //    and let subsequent Spotify setContentInset: calls pass through untouched.
    list2.simulatedDragging = YES;
    HARNESS_CHECK(!SGRExploreApplyListInset(list2, explore, 620.0));
    HARNESS_CHECK(SGRExploreHasDeferredInset(list2));
    list2.simulatedDragging = NO;
    HARNESS_CHECK(list2.window != nil);
    BOOL wantWhileUnavailable = SGRExploreShouldStayActive(YES, NO, YES, list2.window != nil, NO);
    HARNESS_CHECK(!wantWhileUnavailable);
    SGRExploreCancelDeferredInset(list2);
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!wantWhileUnavailable) SGRExploreReleaseListInset(list2, explore);
        drained = YES;
    });
    NSDate *drainDeadline = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while (!drained && [drainDeadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    HARNESS_CHECK(drained);
    HARNESS_CHECK(!SGRExploreIsListInsetOwned(list2, NULL));
    HARNESS_CHECK(!SGRExploreHasDeferredInset(list2));
    HARNESS_CHECK(fabs(list2.contentInset.top - 112.0) < 0.5);
    HARNESS_CHECK(explore.superview == nil && explore.hidden);
    list2.contentInset = UIEdgeInsetsMake(88.0, 0, 100.0, 0);
    HARNESS_CHECK(fabs(list2.contentInset.top - 88.0) < 0.5);

    [list2 removeFromSuperview];
    [list removeFromSuperview];
}

static void runExploreChecks(UIWindow *window) {
    NSCalendar *cal = utcCalendar();
    NSDate *now = utcDate(2027, 1, 2);
    CGFloat width = 390.0;

    checkCategoryCardDetectionAndGlassOffMotif(window.rootViewController.view);
    checkBrowseScrollInsetRegression(window.rootViewController.view);

    SGRExploreExperienceView *view = [[SGRExploreExperienceView alloc] initWithFrame:CGRectMake(0, 0, width, 1000)];
    view.referenceDate = now;
    view.calendar = cal;
    SGRExploreSnapshot *snapshot = makeTestSnapshot(now, cal);
    view.snapshot = snapshot;

    CGFloat totalH = [view preferredHeightForWidth:width];
    HARNESS_CHECK(totalH > 400.0);
    view.frame = CGRectMake(0, 0, width, totalH);
    [window.rootViewController.view addSubview:view];
    [view layoutIfNeeded];

    // 1. Stacked carousel geometry (LTR: front on leading, 2 peeking covers on trailing, progressively scaled).
    SGRExploreCarouselView *carousel = view.carouselView;
    HARNESS_CHECK(!carousel.hidden);
    UIView *front = carousel.frontCardView;
    UIView *peek1 = carousel.peekingCardViews[0];
    UIView *peek2 = carousel.peekingCardViews[1];
    HARNESS_CHECK(!front.hidden && !peek1.hidden && !peek2.hidden);
    HARNESS_CHECK(CGRectGetMaxX(peek1.frame) > CGRectGetMaxX(front.frame) + 10.0);
    HARNESS_CHECK(CGRectGetMaxX(peek2.frame) > CGRectGetMaxX(peek1.frame) + 10.0);
    HARNESS_CHECK(peek1.frame.size.width < front.frame.size.width);
    HARNESS_CHECK(peek2.frame.size.width < peek1.frame.size.width);

    // 2. Capsule + dots indicator: active dot elongated capsule > inactive circular dots.
    HARNESS_CHECK(carousel.pageDotViews.count == 3);
    UIView *dot0 = carousel.pageDotViews[0];
    UIView *dot1 = carousel.pageDotViews[1];
    UIView *dot2 = carousel.pageDotViews[2];
    HARNESS_CHECK(dot0.frame.size.width > dot1.frame.size.width * 2.5);
    HARNESS_CHECK(fabs(dot1.frame.size.width - dot2.frame.size.width) < 0.5);

    // 3. Track-level + context-level playback state matching via playingURIs.
    HARNESS_CHECK([carousel.playButton.configuration.title isEqualToString:@"Play"]);
    view.playingURIs = [NSSet setWithArray:@[@"spotify:playlist:otherContext", @"spotify:album:stack0"]];
    HARNESS_CHECK([carousel.playButton.configuration.title isEqualToString:@"Pause"]);
    view.playingURIs = [NSSet setWithObject:@"spotify:playlist:otherContext"];
    HARNESS_CHECK([carousel.playButton.configuration.title isEqualToString:@"Play"]);

    // 4. Metadata pills on card 0: 3 pills present.
    HARNESS_CHECK(carousel.metadataPillViews.count == 3);
    for (UIView *pill in carousel.metadataPillViews) {
        HARNESS_CHECK(pill.frame.size.width > 24.0 && pill.frame.size.height > 18.0);
    }

    // Advance to card 1 (missing date & genre -> only 1 pill; only 1 peeking card left).
    [carousel setCurrentIndex:1 animated:NO];
    [carousel layoutIfNeeded];
    HARNESS_CHECK(carousel.currentIndex == 1);
    HARNESS_CHECK(carousel.metadataPillViews.count == 1);
    HARNESS_CHECK(!peek1.hidden && peek2.hidden);
    HARNESS_CHECK(dot1.frame.size.width > dot0.frame.size.width * 2.5);

    // Advance to card 2 (last item, all metadata nil -> 0 pills, 0 peeking cards!).
    [carousel setCurrentIndex:2 animated:NO];
    [carousel layoutIfNeeded];
    HARNESS_CHECK(carousel.metadataPillViews.count == 0);
    HARNESS_CHECK(peek1.hidden && peek2.hidden);
    HARNESS_CHECK(dot2.frame.size.width > dot0.frame.size.width * 2.5);

    // 5. Reduce Motion behavior: advancing with animated:YES under Reduce Motion skips animation and keeps identity transform.
    gReduceMotion = YES;
    NSUInteger animBefore = gAnimatedCalls;
    [carousel setCurrentIndex:0 animated:YES];
    [carousel layoutIfNeeded];
    HARNESS_CHECK(gAnimatedCalls == animBefore);
    HARNESS_CHECK(CGAffineTransformIsIdentity(front.transform));
    gReduceMotion = NO;

    // 6. Dynamic ambient backdrop updates from real cover artwork via SGRPalette + bounded image retention.
    UIColor *initialAmbient = view.ambientColor;
    UIImage *vividCover = renderSolidSquare([UIColor colorWithRed:0.08 green:0.55 blue:0.88 alpha:1.0], CGSizeMake(120, 120));
    UIImage *altCover = renderSolidSquare([UIColor colorWithRed:0.75 green:0.20 blue:0.45 alpha:1.0], CGSizeMake(120, 120));
    [view setImage:vividCover forURI:@"spotify:album:stack0"];
    [view setImage:altCover forURI:@"spotify:album:stack1"];
    [view setImage:altCover forURI:@"spotify:track:hot1"];
    [view setImage:altCover forURI:@"spotify:artist:art1"];
    HARNESS_CHECK(view.retainedImageCount == 4);
    HARNESS_CHECK(carousel.retainedImageCount == 2);

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while (view.ambientColor == initialAmbient && [deadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    HARNESS_CHECK(view.ambientColor != nil && view.ambientColor != initialAmbient);

    // 7. What's hot chip tap filtering updates visible items & rows live.
    HARNESS_CHECK(view.hotChipButtons.count == 4);
    HARNESS_CHECK([view.selectedHotCategory isEqualToString:@"Hits"]);
    HARNESS_CHECK(view.visibleHotItems.count == 2);
    HARNESS_CHECK(view.hotRowViews.count == 2);

    UIButton *popChip = nil;
    for (UIButton *chip in view.hotChipButtons) {
        if ([chip.configuration.title isEqualToString:@"Pop"]) { popChip = chip; break; }
    }
    HARNESS_CHECK(popChip != nil);
    [popChip sendActionsForControlEvents:UIControlEventTouchUpInside];
    [view layoutIfNeeded];
    HARNESS_CHECK([view.selectedHotCategory isEqualToString:@"Pop"]);
    HARNESS_CHECK(popChip.selected);
    HARNESS_CHECK(view.visibleHotItems.count == 2);
    for (SGRExploreCardItem *item in view.visibleHotItems) {
        HARNESS_CHECK([item.genre isEqualToString:@"Pop"]);
    }

    UIButton *altChip = nil;
    for (UIButton *chip in view.hotChipButtons) {
        if ([chip.configuration.title isEqualToString:@"Alternative"]) { altChip = chip; break; }
    }
    HARNESS_CHECK(altChip != nil);
    [altChip sendActionsForControlEvents:UIControlEventTouchUpInside];
    [view layoutIfNeeded];
    HARNESS_CHECK(view.visibleHotItems.count == 1);
    HARNESS_CHECK(view.hotRowViews.count == 1);

    // 8. Top artists circular portraits: 1:1 square, clipsToBounds = YES, cornerRadius = side/2.
    HARNESS_CHECK(view.artistPortraitViews.count == 2);
    for (UIImageView *portrait in view.artistPortraitViews) {
        HARNESS_CHECK(portrait.clipsToBounds);
        HARNESS_CHECK(portrait.bounds.size.width >= 100.0);
        HARNESS_CHECK(fabs(portrait.bounds.size.width - portrait.bounds.size.height) < 0.5);
        HARNESS_CHECK(fabs(portrait.layer.cornerRadius - portrait.bounds.size.width * 0.5) < 0.5);
    }

    // 9. Moods & genres 2-column graphic tiles: motif rendering + non-clipping under long & RTL titles.
    HARNESS_CHECK(view.moodTileViews.count == 2);
    UIView *tile0 = view.moodTileViews[0];
    UIView *tile1 = view.moodTileViews[1];
    HARNESS_CHECK(fabs(tile0.frame.origin.y - tile1.frame.origin.y) < 0.5);
    HARNESS_CHECK(CGRectGetMinX(tile1.frame) > CGRectGetMaxX(tile0.frame));
    UIImage *tileShot = snapshotViewPinned2x(tile0);
    HARNESS_CHECK(imageHasPixelVariance(tileShot));

    for (UIView *tile in view.moodTileViews) {
        UILabel *label = nil;
        for (UIView *sub in tile.subviews) {
            if ([sub isKindOfClass:UILabel.class]) { label = (UILabel *)sub; break; }
        }
        HARNESS_CHECK(label != nil && label.text.length > 0);
        HARNESS_CHECK(CGRectContainsRect(tile.bounds, label.frame));
    }

    // Verify RTL layout mirrors carousel peeking side & keeps Moods & genres labels within bounds.
    view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    carousel.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    for (UIView *tile in view.moodTileViews) tile.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [view setNeedsLayout];
    [view layoutIfNeeded];
    [carousel layoutIfNeeded];
    HARNESS_CHECK(CGRectGetMinX(peek1.frame) < CGRectGetMinX(front.frame) - 10.0);
    HARNESS_CHECK(CGRectGetMinX(tile0.frame) > CGRectGetMaxX(tile1.frame));
    for (UIView *tile in view.moodTileViews) {
        for (UIView *sub in tile.subviews) {
            if ([sub isKindOfClass:UILabel.class]) {
                HARNESS_CHECK(CGRectContainsRect(tile.bounds, sub.frame));
            }
        }
    }

    // 10. URI-less items never expose dead Play/More buttons, and obsolete images are purged on snapshot swap & teardown.
    SGRExploreCardItem *uriLess = [SGRExploreCardItem new];
    uriLess.uri = nil;
    uriLess.title = @"Imported Track Without URI";
    uriLess.subtitle = @"Archive";
    uriLess.kind = SGRExploreItemKindTrack;
    uriLess.categoryTags = @[@"Hits"];
    SGRExploreSnapshot *sparse = SGRExploreBuildSnapshot(@[snapshot.carouselItems.firstObject, uriLess], @[uriLess], nil, nil, nil, now, cal);
    view.snapshot = sparse;
    [view layoutIfNeeded];
    HARNESS_CHECK(view.retainedImageCount == 1);
    HARNESS_CHECK(carousel.retainedImageCount == 1);
    // Stale image delivery for removed URI must be ignored.
    [view setImage:altCover forURI:@"spotify:album:stack1"];
    HARNESS_CHECK(view.retainedImageCount == 1);
    // URI-less What's hot row disables Play/Shuffle quick actions.
    HARNESS_CHECK(view.whatsHotPlayButton.hidden && !view.whatsHotPlayButton.enabled);
    HARNESS_CHECK(view.whatsHotShuffleButton.hidden && !view.whatsHotShuffleButton.enabled);
    // URI-less carousel item hides Play and More controls.
    [carousel setCurrentIndex:1 animated:NO];
    [carousel layoutIfNeeded];
    HARNESS_CHECK(carousel.playButton.hidden && !carousel.playButton.enabled);
    HARNESS_CHECK(carousel.moreButton.hidden && !carousel.moreButton.enabled);

    // Full teardown purges all retained images cleanly.
    [view purgeImages];
    view.snapshot = nil;
    HARNESS_CHECK(view.retainedImageCount == 0);
    HARNESS_CHECK(carousel.retainedImageCount == 0);

    NSLog(@"PASS explore-cards-sim");
    exit(0);
}

@interface ExploreHarnessSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation ExploreHarnessSceneDelegate
- (void)runChecks {
    runExploreChecks(self.window);
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    (void)session; (void)connectionOptions;
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    // Run on the main RunLoop (not inside a main GCD queue block) so nested NSRunLoop spins drain dispatch_get_main_queue().
    [self performSelector:@selector(runChecks) withObject:nil afterDelay:0];
}
@end

@interface ExploreHarnessAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation ExploreHarnessAppDelegate
- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
    options:(UISceneConnectionOptions *)options {
    (void)application; (void)options;
    UISceneConfiguration *cfg = [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:connectingSceneSession.role];
    cfg.delegateClass = ExploreHarnessSceneDelegate.class;
    return cfg;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(ExploreHarnessAppDelegate.class));
    }
}
