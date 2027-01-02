#import "ExploreModel.h"
#import "Core/SGLocalize.h"
#include <math.h>

static const NSUInteger kExploreMaxCarouselItems = 8;
static const NSUInteger kExploreMaxHotItems = 24;
static const NSUInteger kExploreMaxTopArtists = 12;
static const NSUInteger kExploreMaxCategories = 8;
static const NSInteger kExploreNewThisWeekDays = 7;

static NSString *trimmedString(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : nil;
}

static NSCalendar *gregorianCalendar(NSCalendar *calendar) {
    if (calendar) return [calendar copy];
    NSCalendar *fallback = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    fallback.timeZone = NSTimeZone.localTimeZone;
    return fallback;
}

static NSString *dedupKeyForCard(SGRExploreCardItem *item) {
    NSString *uri = trimmedString(item.uri).lowercaseString;
    if (uri.length) return uri;
    NSString *title = trimmedString(item.title).lowercaseString ?: @"";
    NSString *subtitle = trimmedString(item.subtitle).lowercaseString ?: @"";
    return [NSString stringWithFormat:@"%@\x1F%@", title, subtitle];
}

static NSString *dedupKeyForArtist(SGRExploreArtistItem *artist) {
    NSString *uri = trimmedString(artist.uri).lowercaseString;
    if (uri.length) return uri;
    return trimmedString(artist.name).lowercaseString ?: @"";
}

static NSUInteger stableHash(NSString *text, double r, double g, double b) {
    uint64_t h = 1469598103934665603ULL;
    const char *utf8 = (text ?: @"").UTF8String;
    for (const unsigned char *p = (const unsigned char *)utf8; p && *p; p++) {
        h ^= (uint64_t)(*p);
        h *= 1099511628211ULL;
    }
    uint64_t rgb = ((uint64_t)llround(fmax(0.0, fmin(1.0, r)) * 255.0) << 16)
                 | ((uint64_t)llround(fmax(0.0, fmin(1.0, g)) * 255.0) << 8)
                 | ((uint64_t)llround(fmax(0.0, fmin(1.0, b)) * 255.0));
    h ^= rgb;
    h *= 1099511628211ULL;
    return (NSUInteger)h;
}

@implementation SGRExploreCardItem
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _title = @"";
    _categoryTags = @[];
    return self;
}
@end

@implementation SGRExploreArtistItem
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _name = @"";
    return self;
}
@end

@implementation SGRExploreMoodTile
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _title = @"";
    _alpha = 1.0;
    return self;
}
@end

@implementation SGRExploreSnapshot
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _carouselItems = @[];
    _hotItems = @[];
    _hotCategories = @[];
    _topArtists = @[];
    _moodTiles = @[];
    return self;
}

- (BOOL)isEmpty {
    return !self.carouselItems.count && !self.hotItems.count && !self.topArtists.count && !self.moodTiles.count;
}

- (NSArray<SGRExploreCardItem *> *)hotItemsForCategory:(NSString *)category {
    NSString *wanted = trimmedString(category);
    if (!wanted.length) return self.hotItems;
    NSMutableArray<SGRExploreCardItem *> *matched = [NSMutableArray array];
    for (SGRExploreCardItem *item in self.hotItems) {
        BOOL hit = NO;
        for (NSString *tag in item.categoryTags) {
            if ([tag caseInsensitiveCompare:wanted] == NSOrderedSame) {
                hit = YES;
                break;
            }
        }
        if (!hit && item.genre.length && [item.genre caseInsensitiveCompare:wanted] == NSOrderedSame) {
            hit = YES;
        }
        if (hit) [matched addObject:item];
    }
    return matched;
}
@end

BOOL SGRExploreIsActionableURI(NSString *uri) {
    NSString *clean = trimmedString(uri);
    if (![clean hasPrefix:@"spotify:"]) return NO;
    NSArray<NSString *> *parts = [clean componentsSeparatedByString:@":"];
    if (parts.count < 3) return NO;
    return parts[1].length > 0 && parts[2].length > 0;
}

BOOL SGRExploreURIMatchesPlayback(NSString *itemURI, NSString *contextURI, NSString *trackURI, BOOL isPaused) {
    if (isPaused) return NO;
    NSString *target = trimmedString(itemURI);
    if (!target.length) return NO;
    NSString *ctx = trimmedString(contextURI);
    if (ctx.length && [target isEqualToString:ctx]) return YES;
    NSString *trk = trimmedString(trackURI);
    if (trk.length && [target isEqualToString:trk]) return YES;
    return NO;
}

NSString *SGRExploreResolveReleaseGenre(
    NSString *releaseURI,
    NSSet<NSString *> *editions,
    NSSet<NSString *> *artistIDs,
    NSString *artistName,
    NSDictionary<NSString *, NSString *> *artistURIsByReleaseURI,
    NSDictionary<NSString *, NSString *> *artistURIsByLowerName,
    NSDictionary<NSString *, NSString *> *artistGenresByURI) {
    if (!artistGenresByURI.count) return nil;

    for (NSString *artistID in artistIDs) {
        NSString *cleanID = trimmedString(artistID);
        if (!cleanID.length) continue;
        NSString *artistURI = [cleanID hasPrefix:@"spotify:artist:"]
            ? cleanID
            : [@"spotify:artist:" stringByAppendingString:cleanID];
        NSString *genre = trimmedString(artistGenresByURI[artistURI]);
        if (genre.length) return genre;
    }

    NSString *cleanRelease = trimmedString(releaseURI);
    if (cleanRelease.length) {
        NSString *artistURI = artistURIsByReleaseURI[cleanRelease];
        NSString *genre = artistURI.length ? trimmedString(artistGenresByURI[artistURI]) : nil;
        if (genre.length) return genre;
    }
    for (NSString *editionURI in editions) {
        NSString *artistURI = artistURIsByReleaseURI[editionURI];
        NSString *genre = artistURI.length ? trimmedString(artistGenresByURI[artistURI]) : nil;
        if (genre.length) return genre;
    }

    NSString *cleanName = trimmedString(artistName);
    if (cleanName.length) {
        NSString *artistURI = artistURIsByLowerName[cleanName.lowercaseString];
        NSString *genre = artistURI.length ? trimmedString(artistGenresByURI[artistURI]) : nil;
        if (genre.length) return genre;
    }
    return nil;
}

NSArray<SGRExploreArtistItem *> *SGRExploreSelectTopArtists(
    NSArray<SGRExploreArtistItem *> *playedArtists,
    NSArray<SGRExploreArtistItem *> *followedArtists,
    NSString *playedSubtitle,
    NSString **outSubtitle) {
    NSMutableArray<SGRExploreArtistItem *> *validPlayed = [NSMutableArray array];
    for (SGRExploreArtistItem *artist in playedArtists) {
        if (trimmedString(artist.name).length) [validPlayed addObject:artist];
    }
    if (validPlayed.count) {
        if (outSubtitle) *outSubtitle = trimmedString(playedSubtitle);
        return validPlayed;
    }
    NSMutableArray<SGRExploreArtistItem *> *validFollowed = [NSMutableArray array];
    for (SGRExploreArtistItem *artist in followedArtists) {
        if (trimmedString(artist.name).length) [validFollowed addObject:artist];
    }
    if (outSubtitle) *outSubtitle = nil;
    return validFollowed;
}

NSDate *SGRExploreParseReleaseDate(NSString *isoDate, NSCalendar *calendar) {
    NSString *clean = trimmedString(isoDate);
    if (clean.length != 10) return nil;
    if ([clean characterAtIndex:4] != '-' || [clean characterAtIndex:7] != '-') return nil;
    for (NSUInteger i = 0; i < 10; i++) {
        if (i == 4 || i == 7) continue;
        unichar c = [clean characterAtIndex:i];
        if (c < '0' || c > '9') return nil;
    }
    NSInteger year = [[clean substringWithRange:NSMakeRange(0, 4)] integerValue];
    NSInteger month = [[clean substringWithRange:NSMakeRange(5, 2)] integerValue];
    NSInteger day = [[clean substringWithRange:NSMakeRange(8, 2)] integerValue];
    if (year < 1900 || year > 9999 || month < 1 || month > 12 || day < 1 || day > 31) return nil;

    BOOL leap = (year % 4 == 0) && (year % 100 != 0 || year % 400 == 0);
    static const NSInteger kMonthDays[12] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    NSInteger maxDay = (month == 2 && leap) ? 29 : kMonthDays[month - 1];
    if (day > maxDay) return nil;

    NSCalendar *cal = gregorianCalendar(calendar);
    NSDateComponents *parts = [NSDateComponents new];
    parts.year = year;
    parts.month = month;
    parts.day = day;
    parts.hour = 12;
    return [cal dateFromComponents:parts];
}

NSString *SGRExploreRelativeReleaseText(NSDate *releaseDate, NSDate *referenceDate, NSCalendar *calendar) {
    if (!releaseDate || !referenceDate) return nil;
    NSCalendar *cal = gregorianCalendar(calendar);
    NSDate *startRelease = [cal startOfDayForDate:releaseDate];
    NSDate *startNow = [cal startOfDayForDate:referenceDate];
    if (!startRelease || !startNow) return nil;

    NSDateComponents *dayDiff = [cal components:NSCalendarUnitDay fromDate:startRelease toDate:startNow options:0];
    NSInteger days = dayDiff.day;
    if (days < 0) return nil;
    if (days == 0) return SGL(@"explore.release.today", @"Out today");
    if (days == 1) return SGL(@"explore.release.one_day", @"Out 1 day ago");
    if (days < 7) {
        return [NSString stringWithFormat:SGL(@"explore.release.days_ago", @"Out %ld days ago"), (long)days];
    }
    if (days < 14) return SGL(@"explore.release.one_week", @"Out 1 week ago");
    if (days < 60) {
        return [NSString stringWithFormat:SGL(@"explore.release.weeks_ago", @"Out %ld weeks ago"), (long)(days / 7)];
    }
    if (days < 365) {
        NSDateComponents *monthDiff = [cal components:NSCalendarUnitMonth fromDate:startRelease toDate:startNow options:0];
        NSInteger months = MAX(2, MIN(11, monthDiff.month > 0 ? monthDiff.month : (NSInteger)llround((double)days / 30.0)));
        return [NSString stringWithFormat:SGL(@"explore.release.months_ago", @"Out %ld months ago"), (long)months];
    }
    NSDateComponents *yearDiff = [cal components:NSCalendarUnitYear fromDate:startRelease toDate:startNow options:0];
    NSInteger years = MAX(1, yearDiff.year);
    if (years == 1) return SGL(@"explore.release.one_year", @"Out 1 year ago");
    return [NSString stringWithFormat:SGL(@"explore.release.years_ago", @"Out %ld years ago"), (long)years];
}

NSString *SGRExploreKindLabel(SGRExploreItemKind kind) {
    switch (kind) {
        case SGRExploreItemKindAlbum: return SGL(@"explore.kind.album", @"Album");
        case SGRExploreItemKindSingle: return SGL(@"explore.kind.single", @"Single");
        case SGRExploreItemKindEP: return SGL(@"explore.kind.ep", @"EP");
        case SGRExploreItemKindPlaylist: return SGL(@"explore.kind.playlist", @"Playlist");
        case SGRExploreItemKindTrack: return SGL(@"explore.kind.track", @"Song");
        case SGRExploreItemKindArtist: return SGL(@"explore.kind.artist", @"Artist");
        case SGRExploreItemKindUnknown:
        default:
            return nil;
    }
}

NSArray<NSString *> *SGRExploreMetadataPills(SGRExploreCardItem *item, NSDate *referenceDate, NSCalendar *calendar) {
    if (!item) return @[];
    NSMutableArray<NSString *> *pills = [NSMutableArray arrayWithCapacity:3];
    NSString *kind = SGRExploreKindLabel(item.kind);
    if (kind.length) [pills addObject:kind];
    NSString *release = SGRExploreRelativeReleaseText(item.releaseDate, referenceDate, calendar);
    if (release.length) [pills addObject:release];
    NSString *genre = trimmedString(item.genre);
    if (genre.length) [pills addObject:genre];
    return pills;
}

SGRExploreSetterResult SGRExploreInterceptContentInset(
    SGRExploreInsetOwnership state,
    SGRExploreInsets currentInset,
    SGRExploreInsets incomingInset) {
    SGRExploreSetterResult result = { incomingInset, NO };
    if (state.writing || !state.active || state.committedHeight <= 0.5) {
        return result;
    }
    SGRExploreInsets effective = incomingInset;
    effective.top = fmax(0.0, state.baseTop + state.committedHeight);
    BOOL sameTop = fabs(currentInset.top - effective.top) < 0.5;
    BOOL sameOther = (fabs(currentInset.left - effective.left) < 0.01 &&
                      fabs(currentInset.bottom - effective.bottom) < 0.01 &&
                      fabs(currentInset.right - effective.right) < 0.01);
    result.effectiveInset = effective;
    result.shouldSkipOrig = (sameTop && sameOther);
    return result;
}

BOOL SGRExploreShouldStayActive(
    BOOL enabled,
    BOOL disappeared,
    BOOL layoutUnavailable,
    BOOL hasWindow,
    BOOL activelySearching) {
    return enabled && !disappeared && !layoutUnavailable && hasWindow && !activelySearching;
}

BOOL SGRExploreIsAtTopRest(
    SGRExploreInsetOwnership state,
    double currentAdjustedTop,
    double autoTopInset,
    double contentOffsetY,
    BOOL isScrolling) {
    if (isScrolling) return NO;
    double safeAuto = (isfinite(autoTopInset) && autoTopInset > 0) ? autoTopInset : 0.0;
    double effectivePrevTop = (state.active && state.hasBase && state.committedHeight > 0.5)
        ? (state.baseTop + state.committedHeight + safeAuto)
        : currentAdjustedTop;
    return contentOffsetY <= -effectivePrevTop + 2.0;
}

SGRExploreCommitDecision SGRExploreCommitHeight(
    SGRExploreInsetOwnership state,
    double currentTop,
    double desiredHeight,
    BOOL isScrolling,
    BOOL atTopRest) {
    if (!isfinite(currentTop) || currentTop < 0) currentTop = 0;
    if (!isfinite(desiredHeight) || desiredHeight < 0) desiredHeight = 0;

    SGRExploreCommitDecision decision = { state, currentTop, state.active ? state.committedHeight : 0.0, NO, NO };

    // 1. Release / teardown (desiredHeight == 0): clear ownership and restore raw baseline B once.
    if (desiredHeight <= 0.5) {
        if (!state.active && !state.hasBase) {
            state.hasPendingHeight = NO;
            state.pendingHeight = 0;
            decision.nextState = state;
            decision.targetTop = currentTop;
            decision.effectiveHeight = 0;
            decision.shouldWriteInset = NO;
            decision.shouldSnapOffsetToTop = NO;
            return decision;
        }
        double restoreTop = fmax(0.0, state.hasBase ? state.baseTop : currentTop);
        state.active = NO;
        state.hasBase = NO;
        state.baseTop = 0;
        state.committedHeight = 0;
        state.hasPendingHeight = NO;
        state.pendingHeight = 0;
        decision.nextState = state;
        decision.targetTop = restoreTop;
        decision.effectiveHeight = 0;
        decision.shouldWriteInset = fabs(currentTop - restoreTop) >= 0.5;
        decision.shouldSnapOffsetToTop = NO;
        return decision;
    }

    // 2. Active scrolling: record pendingHeight without mutating contentInset or contentOffset mid-motion.
    if (isScrolling) {
        if (!state.active || fabs(desiredHeight - state.committedHeight) >= 0.5) {
            state.hasPendingHeight = YES;
            state.pendingHeight = desiredHeight;
        } else {
            state.hasPendingHeight = NO;
            state.pendingHeight = 0;
        }
        decision.nextState = state;
        decision.targetTop = currentTop;
        decision.effectiveHeight = state.active ? state.committedHeight : 0.0;
        decision.shouldWriteInset = NO;
        decision.shouldSnapOffsetToTop = NO;
        return decision;
    }

    // 3. Idle activate or height update: capture raw baseline B once before activation.
    if (!state.active) {
        state.baseTop = currentTop;
        state.hasBase = YES;
        state.active = YES;
    }
    state.committedHeight = desiredHeight;
    state.hasPendingHeight = NO;
    state.pendingHeight = 0;

    double targetTop = fmax(0.0, state.baseTop + state.committedHeight);
    BOOL needsWrite = fabs(currentTop - targetTop) >= 0.5;
    decision.nextState = state;
    decision.targetTop = targetTop;
    decision.effectiveHeight = state.committedHeight;
    decision.shouldWriteInset = needsWrite;
    decision.shouldSnapOffsetToTop = needsWrite && atTopRest;
    return decision;
}

SGRExploreMotifSpec SGRExploreMotifForTile(NSString *title, double red, double green, double blue) {
    NSUInteger seed = stableHash(trimmedString(title).lowercaseString, red, green, blue);
    SGRExploreMotifSpec spec;
    spec.columns = 18;
    spec.rows = 11;
    spec.innerColumns = 7 + (seed % 3);       // 7..9 luminous inner dots wide
    spec.innerRows = 6 + ((seed >> 3) % 2);   // 6..7 luminous inner dots tall
    spec.patternStyle = (seed >> 5) % 3;
    double luma = 0.2126 * fmax(0.0, fmin(1.0, red))
                + 0.7152 * fmax(0.0, fmin(1.0, green))
                + 0.0722 * fmax(0.0, fmin(1.0, blue));
    // Keep dots subtle on bright fills and crisp on deep fills.
    spec.baseDotOpacity = luma > 0.55 ? 0.14 : 0.20;
    spec.accentDotOpacity = luma > 0.55 ? 0.42 : 0.62;
    return spec;
}

static SGRExploreCardItem *normalizedCard(SGRExploreCardItem *source, NSDate *referenceDate, NSCalendar *calendar) {
    NSString *title = trimmedString(source.title);
    if (!title.length) return nil;
    SGRExploreCardItem *copy = [SGRExploreCardItem new];
    copy.uri = trimmedString(source.uri);
    copy.title = title;
    copy.subtitle = trimmedString(source.subtitle);
    copy.kind = source.kind;
    copy.releaseDate = source.releaseDate;
    copy.genre = trimmedString(source.genre);
    copy.imageURL = source.imageURL;
    copy.rank = source.rank;

    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    NSMutableSet<NSString *> *seenTags = [NSMutableSet set];
    void (^addTag)(NSString *) = ^(NSString *raw) {
        NSString *clean = trimmedString(raw);
        if (!clean.length) return;
        NSString *lower = clean.lowercaseString;
        if ([seenTags containsObject:lower]) return;
        [seenTags addObject:lower];
        [tags addObject:clean];
    };
    for (NSString *tag in source.categoryTags) addTag(tag);
    if (copy.releaseDate && referenceDate) {
        NSDate *startRelease = [calendar startOfDayForDate:copy.releaseDate];
        NSDate *startNow = [calendar startOfDayForDate:referenceDate];
        NSInteger days = [calendar components:NSCalendarUnitDay fromDate:startRelease toDate:startNow options:0].day;
        if (days >= 0 && days <= kExploreNewThisWeekDays) {
            addTag(SGL(@"explore.filter.new_this_week", @"New this week"));
        }
    }
    if (copy.genre.length) addTag(copy.genre);
    copy.categoryTags = tags;
    return copy;
}

SGRExploreSnapshot *SGRExploreBuildSnapshot(NSArray<SGRExploreCardItem *> *rawCarousel,
                                            NSArray<SGRExploreCardItem *> *rawHot,
                                            NSArray<SGRExploreArtistItem *> *rawArtists,
                                            NSString *artistsSubtitle,
                                            NSArray<SGRExploreMoodTile *> *rawMoodTiles,
                                            NSDate *referenceDate,
                                            NSCalendar *calendar) {
    NSCalendar *cal = gregorianCalendar(calendar);
    NSDate *now = referenceDate ?: NSDate.date;
    SGRExploreSnapshot *snapshot = [SGRExploreSnapshot new];

    // 1. Carousel items (deduplicated, real titles only).
    NSMutableArray<SGRExploreCardItem *> *carousel = [NSMutableArray array];
    NSMutableSet<NSString *> *seenCarousel = [NSMutableSet set];
    for (SGRExploreCardItem *raw in rawCarousel) {
        if (carousel.count >= kExploreMaxCarouselItems) break;
        SGRExploreCardItem *item = normalizedCard(raw, now, cal);
        if (!item) continue;
        NSString *key = dedupKeyForCard(item);
        if ([seenCarousel containsObject:key]) continue;
        [seenCarousel addObject:key];
        [carousel addObject:item];
    }
    snapshot.carouselItems = carousel;

    // 2. What's hot items + real category filter chips derived strictly from items.
    NSMutableArray<SGRExploreCardItem *> *hot = [NSMutableArray array];
    NSMutableSet<NSString *> *seenHot = [NSMutableSet set];
    NSMutableDictionary<NSString *, NSNumber *> *tagCounts = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *tagDisplay = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *tagOrder = [NSMutableArray array];
    for (SGRExploreCardItem *raw in rawHot) {
        if (hot.count >= kExploreMaxHotItems) break;
        SGRExploreCardItem *item = normalizedCard(raw, now, cal);
        if (!item) continue;
        NSString *key = dedupKeyForCard(item);
        if ([seenHot containsObject:key]) continue;
        [seenHot addObject:key];
        if (!item.rank) item.rank = hot.count + 1;
        [hot addObject:item];
        for (NSString *tag in item.categoryTags) {
            NSString *lower = tag.lowercaseString;
            if (!tagDisplay[lower]) {
                tagDisplay[lower] = tag;
                [tagOrder addObject:lower];
            }
            tagCounts[lower] = @(tagCounts[lower].unsignedIntegerValue + 1);
        }
    }
    snapshot.hotItems = hot;

    if (hot.count && tagOrder.count) {
        NSString *hitsLower = SGL(@"explore.filter.hits", @"Hits").lowercaseString;
        NSString *newWeekLower = SGL(@"explore.filter.new_this_week", @"New this week").lowercaseString;
        NSArray<NSString *> *sortedLower = [tagOrder sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            BOOL aHits = [a isEqualToString:hitsLower], bHits = [b isEqualToString:hitsLower];
            if (aHits != bHits) return aHits ? NSOrderedAscending : NSOrderedDescending;
            BOOL aNew = [a isEqualToString:newWeekLower], bNew = [b isEqualToString:newWeekLower];
            if (aNew != bNew) return aNew ? NSOrderedAscending : NSOrderedDescending;
            NSUInteger ca = tagCounts[a].unsignedIntegerValue;
            NSUInteger cb = tagCounts[b].unsignedIntegerValue;
            if (ca != cb) return ca > cb ? NSOrderedAscending : NSOrderedDescending;
            return [tagOrder indexOfObject:a] < [tagOrder indexOfObject:b] ? NSOrderedAscending : NSOrderedDescending;
        }];
        NSMutableArray<NSString *> *chips = [NSMutableArray array];
        for (NSString *lower in sortedLower) {
            if (chips.count >= kExploreMaxCategories) break;
            [chips addObject:tagDisplay[lower]];
        }
        snapshot.hotCategories = chips;
    }

    // 3. Top artists (deduplicated, real names only).
    NSMutableArray<SGRExploreArtistItem *> *artists = [NSMutableArray array];
    NSMutableSet<NSString *> *seenArtists = [NSMutableSet set];
    for (SGRExploreArtistItem *raw in rawArtists) {
        if (artists.count >= kExploreMaxTopArtists) break;
        NSString *name = trimmedString(raw.name);
        if (!name.length) continue;
        SGRExploreArtistItem *copy = [SGRExploreArtistItem new];
        copy.uri = trimmedString(raw.uri);
        copy.name = name;
        copy.imageURL = raw.imageURL;
        copy.playCount = raw.playCount;
        NSString *key = dedupKeyForArtist(copy);
        if ([seenArtists containsObject:key]) continue;
        [seenArtists addObject:key];
        [artists addObject:copy];
    }
    snapshot.topArtists = artists;
    snapshot.topArtistsSubtitle = artists.count ? trimmedString(artistsSubtitle) : nil;

    // 4. Moods & genres tiles (deduplicated by title, deterministic visual motif seed).
    NSMutableArray<SGRExploreMoodTile *> *tiles = [NSMutableArray array];
    NSMutableSet<NSString *> *seenTiles = [NSMutableSet set];
    for (SGRExploreMoodTile *raw in rawMoodTiles) {
        NSString *title = trimmedString(raw.title);
        if (!title.length) continue;
        NSString *lower = title.lowercaseString;
        if ([seenTiles containsObject:lower]) continue;
        [seenTiles addObject:lower];
        SGRExploreMoodTile *copy = [SGRExploreMoodTile new];
        copy.title = title;
        copy.uri = trimmedString(raw.uri);
        copy.red = fmax(0.0, fmin(1.0, raw.red));
        copy.green = fmax(0.0, fmin(1.0, raw.green));
        copy.blue = fmax(0.0, fmin(1.0, raw.blue));
        copy.alpha = raw.alpha > 0 ? fmax(0.0, fmin(1.0, raw.alpha)) : 1.0;
        copy.motifSeed = stableHash(lower, copy.red, copy.green, copy.blue);
        copy.imageURL = raw.imageURL;
        [tiles addObject:copy];
    }
    snapshot.moodTiles = tiles;
    return snapshot;
}
