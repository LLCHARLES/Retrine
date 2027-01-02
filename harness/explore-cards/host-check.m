// Host unit checks for ExploreModel: zero-fake-data guarantees, release date parsing & relative formatting,
// metadata pill omission, What's hot category chip derivation/filtering, and Moods & genres motif spec.
#import <Foundation/Foundation.h>
#import "../harness-fail.h"
#import "ExploreModel.h"

// Deterministic English localization stub for host checks.
NSString *SGL(NSString *key, NSString *english) {
    (void)key;
    return english;
}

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

static void checkZeroFakeData(void) {
    NSCalendar *cal = utcCalendar();
    NSDate *now = utcDate(2027, 1, 2);

    SGRExploreSnapshot *empty = SGRExploreBuildSnapshot(nil, nil, nil, @"Most played", nil, now, cal);
    HARNESS_CHECK(empty.isEmpty);
    HARNESS_CHECK(empty.carouselItems.count == 0);
    HARNESS_CHECK(empty.hotItems.count == 0);
    HARNESS_CHECK(empty.hotCategories.count == 0);
    HARNESS_CHECK(empty.topArtists.count == 0);
    HARNESS_CHECK(empty.topArtistsSubtitle == nil);
    HARNESS_CHECK(empty.moodTiles.count == 0);

    // Blank/whitespace-only records must be discarded, never turned into placeholders.
    SGRExploreCardItem *blankCard = [SGRExploreCardItem new];
    blankCard.title = @"   ";
    blankCard.uri = @"spotify:album:blank";
    SGRExploreArtistItem *blankArtist = [SGRExploreArtistItem new];
    blankArtist.name = @"\n\t ";
    SGRExploreMoodTile *blankTile = [SGRExploreMoodTile new];
    blankTile.title = @"";

    SGRExploreSnapshot *discarded = SGRExploreBuildSnapshot(@[blankCard], @[blankCard], @[blankArtist], @"Subtitle", @[blankTile], now, cal);
    HARNESS_CHECK(discarded.isEmpty);
    HARNESS_CHECK(discarded.topArtistsSubtitle == nil);
}

static void checkReleaseDateParsingAndFormatting(void) {
    NSCalendar *cal = utcCalendar();
    NSDate *now = utcDate(2027, 1, 2);

    // Strict parsing rejects partial, malformed, or impossible dates.
    HARNESS_CHECK(SGRExploreParseReleaseDate(nil, cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2026", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2026-12", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2026-13-01", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2026-02-30", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2025-02-29", cal) == nil);
    HARNESS_CHECK(SGRExploreParseReleaseDate(@"2024-02-29", cal) != nil);

    HARNESS_CHECK(SGRExploreRelativeReleaseText(nil, now, cal) == nil);
    HARNESS_CHECK(SGRExploreRelativeReleaseText(utcDate(2027, 1, 2), nil, cal) == nil);
    HARNESS_CHECK(SGRExploreRelativeReleaseText(utcDate(2027, 1, 5), now, cal) == nil);

    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2027-01-02", cal), now, cal) isEqualToString:@"Out today"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2027-01-01", cal), now, cal) isEqualToString:@"Out 1 day ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2026-12-27", cal), now, cal) isEqualToString:@"Out 6 days ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2026-12-26", cal), now, cal) isEqualToString:@"Out 1 week ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2026-11-14", cal), now, cal) isEqualToString:@"Out 7 weeks ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2026-10-02", cal), now, cal) isEqualToString:@"Out 3 months ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2026-01-02", cal), now, cal) isEqualToString:@"Out 1 year ago"]);
    HARNESS_CHECK([SGRExploreRelativeReleaseText(SGRExploreParseReleaseDate(@"2025-01-02", cal), now, cal) isEqualToString:@"Out 2 years ago"]);
}

static void checkMetadataPillsOmission(void) {
    NSCalendar *cal = utcCalendar();
    NSDate *now = utcDate(2027, 1, 2);

    SGRExploreCardItem *full = [SGRExploreCardItem new];
    full.title = @"Sample Album";
    full.kind = SGRExploreItemKindAlbum;
    full.releaseDate = SGRExploreParseReleaseDate(@"2026-12-27", cal);
    full.genre = @"Pop";
    NSArray<NSString *> *fullPills = SGRExploreMetadataPills(full, now, cal);
    HARNESS_CHECK(([fullPills isEqualToArray:@[@"Album", @"Out 6 days ago", @"Pop"]]));

    // Missing date and genre must omit those pills completely.
    SGRExploreCardItem *partial = [SGRExploreCardItem new];
    partial.title = @"No Date Album";
    partial.kind = SGRExploreItemKindSingle;
    partial.releaseDate = nil;
    partial.genre = @"   ";
    NSArray<NSString *> *partialPills = SGRExploreMetadataPills(partial, now, cal);
    HARNESS_CHECK(([partialPills isEqualToArray:@[@"Single"]]));

    // Unknown kind + missing metadata -> zero pills.
    SGRExploreCardItem *bare = [SGRExploreCardItem new];
    bare.title = @"Bare Item";
    bare.kind = SGRExploreItemKindUnknown;
    HARNESS_CHECK(SGRExploreMetadataPills(bare, now, cal).count == 0);

    // Future release date -> date pill omitted, kind & genre retained.
    SGRExploreCardItem *future = [SGRExploreCardItem new];
    future.title = @"Upcoming";
    future.kind = SGRExploreItemKindAlbum;
    future.releaseDate = utcDate(2027, 2, 1);
    future.genre = @"Hip-hop";
    HARNESS_CHECK(([SGRExploreMetadataPills(future, now, cal) isEqualToArray:@[@"Album", @"Hip-hop"]]));
}

static void checkCategoryFilteringAndDeduplication(void) {
    NSCalendar *cal = utcCalendar();
    NSDate *now = utcDate(2027, 1, 2);

    SGRExploreCardItem *t1 = [SGRExploreCardItem new];
    t1.uri = @"spotify:track:1";
    t1.title = @"Track One";
    t1.subtitle = @"Artist A";
    t1.kind = SGRExploreItemKindTrack;
    t1.categoryTags = @[@"Hits"];
    t1.genre = @"Pop";

    // Duplicate URI should collapse cleanly.
    SGRExploreCardItem *t1Dup = [SGRExploreCardItem new];
    t1Dup.uri = @"spotify:track:1";
    t1Dup.title = @"Track One";
    t1Dup.subtitle = @"Artist A";

    SGRExploreCardItem *t2 = [SGRExploreCardItem new];
    t2.uri = @"spotify:album:2";
    t2.title = @"Fresh Drop";
    t2.subtitle = @"Artist B";
    t2.kind = SGRExploreItemKindAlbum;
    t2.releaseDate = SGRExploreParseReleaseDate(@"2026-12-30", cal); // 3 days ago -> New this week
    t2.genre = @"Pop";

    SGRExploreCardItem *t3 = [SGRExploreCardItem new];
    t3.uri = @"spotify:album:3";
    t3.title = @"Alt Cut";
    t3.subtitle = @"Artist C";
    t3.kind = SGRExploreItemKindAlbum;
    t3.releaseDate = SGRExploreParseReleaseDate(@"2026-11-14", cal); // 7 weeks ago -> NOT New this week
    t3.genre = @"Alternative";

    SGRExploreArtistItem *a1 = [SGRExploreArtistItem new];
    a1.uri = @"spotify:artist:a";
    a1.name = @"Artist A";
    a1.playCount = 42;
    SGRExploreArtistItem *a1Dup = [SGRExploreArtistItem new];
    a1Dup.uri = @"spotify:artist:a";
    a1Dup.name = @"Artist A";

    SGRExploreSnapshot *snap = SGRExploreBuildSnapshot(@[t2, t3], @[t1, t1Dup, t2, t3], @[a1, a1Dup], @"Most played in your library", nil, now, cal);
    HARNESS_CHECK(!snap.isEmpty);
    HARNESS_CHECK(snap.carouselItems.count == 2);
    HARNESS_CHECK(snap.hotItems.count == 3);
    HARNESS_CHECK(snap.topArtists.count == 1);
    HARNESS_CHECK([snap.topArtistsSubtitle isEqualToString:@"Most played in your library"]);

    // Hits first, New this week second, Pop (2 items) before Alternative (1 item).
    HARNESS_CHECK(([snap.hotCategories isEqualToArray:@[@"Hits", @"New this week", @"Pop", @"Alternative"]]));
    HARNESS_CHECK([snap hotItemsForCategory:@"Hits"].count == 1);
    HARNESS_CHECK([snap hotItemsForCategory:@"New this week"].count == 1);
    HARNESS_CHECK([[snap hotItemsForCategory:@"New this week"].firstObject.uri isEqualToString:@"spotify:album:2"]);
    HARNESS_CHECK([snap hotItemsForCategory:@"pop"].count == 2);
    HARNESS_CHECK([snap hotItemsForCategory:@"Alternative"].count == 1);
    HARNESS_CHECK([snap hotItemsForCategory:@"Nonexistent"].count == 0);
    HARNESS_CHECK([snap hotItemsForCategory:nil].count == 3);
}

static void checkMoodMotifDerivation(void) {
    SGRExploreMotifSpec dark = SGRExploreMotifForTile(@"Commute", 0.05, 0.32, 0.24);
    SGRExploreMotifSpec darkAgain = SGRExploreMotifForTile(@"  commute  ", 0.05, 0.32, 0.24);
    HARNESS_CHECK(dark.columns == darkAgain.columns && dark.innerColumns == darkAgain.innerColumns && dark.patternStyle == darkAgain.patternStyle);
    HARNESS_CHECK(dark.columns >= 12 && dark.innerColumns >= 7 && dark.innerColumns <= 9);
    HARNESS_CHECK(dark.innerRows >= 6 && dark.innerRows <= 7);
    HARNESS_CHECK(dark.patternStyle <= 2);

    SGRExploreMotifSpec bright = SGRExploreMotifForTile(@"Feel Good", 0.92, 0.86, 0.35);
    HARNESS_CHECK(bright.accentDotOpacity < dark.accentDotOpacity);
    HARNESS_CHECK(bright.baseDotOpacity < dark.baseDotOpacity);
}

static void checkFollowedReleaseGenreResolution(void) {
    NSDictionary<NSString *, NSString *> *genres = @{
        @"spotify:artist:a1": @"Pop",
        @"spotify:artist:a2": @"Hip-Hop",
        @"spotify:artist:a3": @"Electronic",
    };
    NSDictionary<NSString *, NSString *> *owners = @{
        @"spotify:album:rel1": @"spotify:artist:a1",
        @"spotify:album:rel2_ed": @"spotify:artist:a2",
    };
    NSDictionary<NSString *, NSString *> *byName = @{
        @"echo district": @"spotify:artist:a3",
    };

    // Live following: path leaves artistIDs nil -> resolves via release->artist URI map.
    NSString *g1 = SGRExploreResolveReleaseGenre(@"spotify:album:rel1", nil, nil, @"Unknown", owners, byName, genres);
    HARNESS_CHECK([g1 isEqualToString:@"Pop"]);

    // Resolves via alternate edition URI when primary URI differs.
    NSString *g2 = SGRExploreResolveReleaseGenre(@"spotify:album:rel2", [NSSet setWithObject:@"spotify:album:rel2_ed"], nil, nil, owners, byName, genres);
    HARNESS_CHECK([g2 isEqualToString:@"Hip-Hop"]);

    // Falls back to artist name match when release URI isn't indexed.
    NSString *g3 = SGRExploreResolveReleaseGenre(@"spotify:album:rel3", nil, nil, @"Echo District", owners, byName, genres);
    HARNESS_CHECK([g3 isEqualToString:@"Electronic"]);

    // Uses artistIDs directly when present.
    NSString *g4 = SGRExploreResolveReleaseGenre(@"spotify:album:rel4", nil, [NSSet setWithObject:@"a2"], nil, nil, nil, genres);
    HARNESS_CHECK([g4 isEqualToString:@"Hip-Hop"]);

    // Returns nil when Spotify provides no genre (never invents one).
    NSString *gNone = SGRExploreResolveReleaseGenre(@"spotify:album:rel5", nil, [NSSet setWithObject:@"a999"], @"No Genre Artist", owners, byName, genres);
    HARNESS_CHECK(gNone == nil);
}

static void checkActionableURIsAndArtistSelection(void) {
    HARNESS_CHECK(SGRExploreIsActionableURI(@"spotify:track:abc123"));
    HARNESS_CHECK(SGRExploreIsActionableURI(@"spotify:album:xyz789"));
    HARNESS_CHECK(SGRExploreIsActionableURI(@"spotify:artist:art001"));
    HARNESS_CHECK(!SGRExploreIsActionableURI(nil));
    HARNESS_CHECK(!SGRExploreIsActionableURI(@""));
    HARNESS_CHECK(!SGRExploreIsActionableURI(@"   "));
    HARNESS_CHECK(!SGRExploreIsActionableURI(@"spotify:"));
    HARNESS_CHECK(!SGRExploreIsActionableURI(@"spotify:track:"));
    HARNESS_CHECK(!SGRExploreIsActionableURI(@"https://open.spotify.com/track/abc"));

    SGRExploreArtistItem *played = [SGRExploreArtistItem new];
    played.name = @"Played Artist";
    played.playCount = 12;
    SGRExploreArtistItem *followed = [SGRExploreArtistItem new];
    followed.uri = @"spotify:artist:f1";
    followed.name = @"Unplayed Followed";

    // When played artists exist, never append unplayed followed artists under "Most played".
    NSString *subtitle = nil;
    NSArray<SGRExploreArtistItem *> *selected = SGRExploreSelectTopArtists(@[played], @[followed], @"Most played in your library", &subtitle);
    HARNESS_CHECK(selected.count == 1 && [selected.firstObject.name isEqualToString:@"Played Artist"]);
    HARNESS_CHECK([subtitle isEqualToString:@"Most played in your library"]);

    // When no played artists exist, fall back to followed artists and omit the "Most played" subtitle.
    NSString *fallbackSub = @"stale";
    NSArray<SGRExploreArtistItem *> *fallback = SGRExploreSelectTopArtists(@[], @[followed], @"Most played in your library", &fallbackSub);
    HARNESS_CHECK(fallback.count == 1 && [fallback.firstObject.name isEqualToString:@"Unplayed Followed"]);
    HARNESS_CHECK(fallbackSub == nil);
}

static void checkPlaybackStateMatching(void) {
    // Track playing inside a playlist context must match BOTH context URI and track URI.
    HARNESS_CHECK(SGRExploreURIMatchesPlayback(@"spotify:playlist:pl1", @"spotify:playlist:pl1", @"spotify:track:t1", NO));
    HARNESS_CHECK(SGRExploreURIMatchesPlayback(@"spotify:track:t1", @"spotify:playlist:pl1", @"spotify:track:t1", NO));
    HARNESS_CHECK(!SGRExploreURIMatchesPlayback(@"spotify:track:t2", @"spotify:playlist:pl1", @"spotify:track:t1", NO));
    HARNESS_CHECK(!SGRExploreURIMatchesPlayback(@"spotify:track:t1", @"spotify:playlist:pl1", @"spotify:track:t1", YES));
    HARNESS_CHECK(!SGRExploreURIMatchesPlayback(nil, @"spotify:playlist:pl1", @"spotify:track:t1", NO));
}

static void checkTopInsetStateMachine(void) {
    SGRExploreInsetOwnership state = { 0 };

    // 1. Initial commit captures raw baseline B=112 and commits H=580 -> targetTop=692, snaps offset at rest.
    HARNESS_CHECK(SGRExploreIsAtTopRest(state, 112.0, 0.0, -112.0, NO));
    SGRExploreCommitDecision d = SGRExploreCommitHeight(state, 112.0, 580.0, NO, YES);
    HARNESS_CHECK(d.shouldWriteInset);
    HARNESS_CHECK(d.shouldSnapOffsetToTop);
    HARNESS_CHECK(fabs(d.targetTop - 692.0) < 0.01);
    HARNESS_CHECK(fabs(d.effectiveHeight - 580.0) < 0.01);
    HARNESS_CHECK(d.nextState.active && d.nextState.hasBase && fabs(d.nextState.baseTop - 112.0) < 0.01);
    state = d.nextState;

    // 2. Setter interception on repeated Spotify baseline writes {112, 0, 100, 0} while current is {692, 0, 100, 0}:
    //    replaces top with B+H=692 and short-circuits BEFORE %orig (0 redundant writes!).
    SGRExploreInsets current = { 692.0, 0.0, 100.0, 0.0 };
    SGRExploreInsets spotifyBaseline = { 112.0, 0.0, 100.0, 0.0 };
    for (int i = 0; i < 6; i++) {
        SGRExploreSetterResult r = SGRExploreInterceptContentInset(state, current, spotifyBaseline);
        HARNESS_CHECK(r.shouldSkipOrig);
        HARNESS_CHECK(fabs(r.effectiveInset.top - 692.0) < 0.01);
        HARNESS_CHECK(fabs(r.effectiveInset.bottom - 100.0) < 0.01);
    }

    // 3. Spotify updates bottom inset {112, 0, 160, 0}: preserves top=B+H (692) and forwards bottom=160.
    SGRExploreInsets spotifyBottom = { 112.0, 0.0, 160.0, 0.0 };
    SGRExploreSetterResult rBottom = SGRExploreInterceptContentInset(state, current, spotifyBottom);
    HARNESS_CHECK(!rBottom.shouldSkipOrig);
    HARNESS_CHECK(fabs(rBottom.effectiveInset.top - 692.0) < 0.01);
    HARNESS_CHECK(fabs(rBottom.effectiveInset.bottom - 160.0) < 0.01);

    // 4. Re-entrancy guard: when state.writing == YES, incoming inset passes straight through.
    SGRExploreInsetOwnership writingState = state;
    writingState.writing = YES;
    SGRExploreSetterResult rWrite = SGRExploreInterceptContentInset(writingState, current, spotifyBaseline);
    HARNESS_CHECK(!rWrite.shouldSkipOrig);
    HARNESS_CHECK(fabs(rWrite.effectiveInset.top - 112.0) < 0.01);

    // 5. Partial-scroll top-rest check uses effective top (112 + 580 = 692), never snapping from -450.
    HARNESS_CHECK(!SGRExploreIsAtTopRest(state, 112.0, 0.0, -450.0, NO));
    HARNESS_CHECK(SGRExploreIsAtTopRest(state, 112.0, 0.0, -692.0, NO));

    // 6. Active scrolling defers height change 580 -> 620 without mutating inset or offset.
    d = SGRExploreCommitHeight(state, 692.0, 620.0, YES, NO);
    HARNESS_CHECK(!d.shouldWriteInset && !d.shouldSnapOffsetToTop);
    HARNESS_CHECK(fabs(d.effectiveHeight - 580.0) < 0.01);
    HARNESS_CHECK(d.nextState.hasPendingHeight && fabs(d.nextState.pendingHeight - 620.0) < 0.01);
    state = d.nextState;

    // Settled commit applies pending height 620 -> 112 + 620 = 732 without snapping offset while scrolled.
    d = SGRExploreCommitHeight(state, 692.0, state.pendingHeight, NO, NO);
    HARNESS_CHECK(d.shouldWriteInset && !d.shouldSnapOffsetToTop);
    HARNESS_CHECK(fabs(d.targetTop - 732.0) < 0.01);
    HARNESS_CHECK(!d.nextState.hasPendingHeight);
    state = d.nextState;

    // 7. Release / Explore OFF restores exact raw baseline B=112 once and releases ownership.
    d = SGRExploreCommitHeight(state, 732.0, 0.0, NO, NO);
    HARNESS_CHECK(d.shouldWriteInset && !d.shouldSnapOffsetToTop);
    HARNESS_CHECK(fabs(d.targetTop - 112.0) < 0.01);
    HARNESS_CHECK(!d.nextState.active && !d.nextState.hasBase && fabs(d.nextState.committedHeight) < 0.01);
    state = d.nextState;

    // Subsequent release is a 0-write no-op, and setter passes through raw Spotify insets untouched.
    d = SGRExploreCommitHeight(state, 112.0, 0.0, NO, NO);
    HARNESS_CHECK(!d.shouldWriteInset);
    SGRExploreSetterResult rAfter = SGRExploreInterceptContentInset(state, spotifyBaseline, (SGRExploreInsets){ 96.0, 0.0, 100.0, 0.0 });
    HARNESS_CHECK(!rAfter.shouldSkipOrig && fabs(rAfter.effectiveInset.top - 96.0) < 0.01);

    // 8. Activity gate: layoutUnavailable == YES forces inactive even while enabled and still in a window.
    HARNESS_CHECK(SGRExploreShouldStayActive(YES, NO, NO, YES, NO));
    HARNESS_CHECK(!SGRExploreShouldStayActive(YES, NO, YES, YES, NO));
    HARNESS_CHECK(!SGRExploreShouldStayActive(NO, NO, NO, YES, NO));
    HARNESS_CHECK(!SGRExploreShouldStayActive(YES, YES, NO, YES, NO));
    HARNESS_CHECK(!SGRExploreShouldStayActive(YES, NO, NO, NO, NO));
    HARNESS_CHECK(!SGRExploreShouldStayActive(YES, NO, NO, YES, YES));
}

int main(void) {
    @autoreleasepool {
        checkZeroFakeData();
        checkReleaseDateParsingAndFormatting();
        checkMetadataPillsOmission();
        checkCategoryFilteringAndDeduplication();
        checkMoodMotifDerivation();
        checkFollowedReleaseGenreResolution();
        checkActionableURIsAndArtistSelection();
        checkPlaybackStateMatching();
        checkTopInsetStateMachine();
        NSLog(@"PASS explore-cards-host");
    }
    return 0;
}
