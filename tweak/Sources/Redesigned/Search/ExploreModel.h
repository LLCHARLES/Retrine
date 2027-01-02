// Pure Foundation-only data extraction, formatting, filtering, and tile-motif rules for the redesigned
// Explore / Discover surface on Browse. Zero fake data: every section, pill, chip, and tile is derived
// strictly from real supplied Spotify feed/browse/listening records, and missing metadata is omitted.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SGRExploreItemKind) {
    SGRExploreItemKindUnknown = 0,
    SGRExploreItemKindAlbum,
    SGRExploreItemKindSingle,
    SGRExploreItemKindEP,
    SGRExploreItemKindPlaylist,
    SGRExploreItemKindTrack,
    SGRExploreItemKindArtist,
};

@interface SGRExploreCardItem : NSObject
@property (nonatomic, copy, nullable) NSString *uri;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic) SGRExploreItemKind kind;
@property (nonatomic, strong, nullable) NSDate *releaseDate;
@property (nonatomic, copy, nullable) NSString *genre;
@property (nonatomic, copy) NSArray<NSString *> *categoryTags;
@property (nonatomic, strong, nullable) NSURL *imageURL;
@property (nonatomic) NSUInteger rank;
@end

@interface SGRExploreArtistItem : NSObject
@property (nonatomic, copy, nullable) NSString *uri;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong, nullable) NSURL *imageURL;
@property (nonatomic) NSUInteger playCount;
@end

@interface SGRExploreMoodTile : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *uri;
@property (nonatomic) double red;
@property (nonatomic) double green;
@property (nonatomic) double blue;
@property (nonatomic) double alpha;
@property (nonatomic) NSUInteger motifSeed;
@property (nonatomic, strong, nullable) NSURL *imageURL;
@end

@interface SGRExploreSnapshot : NSObject
@property (nonatomic, copy) NSArray<SGRExploreCardItem *> *carouselItems;
@property (nonatomic, copy) NSArray<SGRExploreCardItem *> *hotItems;
@property (nonatomic, copy) NSArray<NSString *> *hotCategories;
@property (nonatomic, copy) NSArray<SGRExploreArtistItem *> *topArtists;
@property (nonatomic, copy, nullable) NSString *topArtistsSubtitle;
@property (nonatomic, copy) NSArray<SGRExploreMoodTile *> *moodTiles;
@property (nonatomic, readonly) BOOL isEmpty;
- (NSArray<SGRExploreCardItem *> *)hotItemsForCategory:(nullable NSString *)category;
@end

typedef struct {
    NSUInteger columns;
    NSUInteger rows;
    NSUInteger innerColumns;
    NSUInteger innerRows;
    NSUInteger patternStyle; // 0 framed grid, 1 stepped matrix, 2 diamond cluster
    double baseDotOpacity;
    double accentDotOpacity;
} SGRExploreMotifSpec;

typedef struct {
    BOOL active;
    BOOL hasBase;
    double baseTop;
    double committedHeight;
    BOOL hasPendingHeight;
    double pendingHeight;
    BOOL writing;
} SGRExploreInsetOwnership;

typedef struct {
    double top;
    double left;
    double bottom;
    double right;
} SGRExploreInsets;

typedef struct {
    SGRExploreInsets effectiveInset;
    BOOL shouldSkipOrig;
} SGRExploreSetterResult;

typedef struct {
    SGRExploreInsetOwnership nextState;
    double targetTop;
    double effectiveHeight;
    BOOL shouldWriteInset;
    BOOL shouldSnapOffsetToTop;
} SGRExploreCommitDecision;

// Pure setter-interception contract for -[UICollectionView setContentInset:] on an owned list:
// replaces incoming.top with (baseTop + committedHeight) while preserving left/bottom/right,
// and short-circuits before %orig when the effective inset already matches currentInset.
SGRExploreSetterResult SGRExploreInterceptContentInset(
    SGRExploreInsetOwnership state,
    SGRExploreInsets currentInset,
    SGRExploreInsets incomingInset);

// YES only when Explore is enabled, visible in a window, has valid Browse layout parts,
// and is not actively yielding to Search.
BOOL SGRExploreShouldStayActive(
    BOOL enabled,
    BOOL disappeared,
    BOOL layoutUnavailable,
    BOOL hasWindow,
    BOOL activelySearching);

// Computes whether the list is resting at the top against the effective previous top inset
// (baseTop + committedHeight + autoTopInset while owned, else currentAdjustedTop).
BOOL SGRExploreIsAtTopRest(
    SGRExploreInsetOwnership state,
    double currentAdjustedTop,
    double autoTopInset,
    double contentOffsetY,
    BOOL isScrolling);

// Pure height-commit / teardown contract: captures raw baseline B once before activation,
// defers new heights during active scrolling, and restores raw baseline B cleanly on release.
SGRExploreCommitDecision SGRExploreCommitHeight(
    SGRExploreInsetOwnership state,
    double currentTop,
    double desiredHeight,
    BOOL isScrolling,
    BOOL atTopRest);

// Strictly parses an ISO YYYY-MM-DD release date; returns nil for partial, malformed, or impossible dates.
NSDate * _Nullable SGRExploreParseReleaseDate(NSString * _Nullable isoDate, NSCalendar * _Nullable calendar);

// YES when `uri` is a usable spotify:<type>:<id> URI capable of playback/navigation actions.
BOOL SGRExploreIsActionableURI(NSString * _Nullable uri);

// Matches an item's URI against both active playback context URI and active track URI.
BOOL SGRExploreURIMatchesPlayback(NSString * _Nullable itemURI,
                                  NSString * _Nullable contextURI,
                                  NSString * _Nullable trackURI,
                                  BOOL isPaused);

// Resolves a release's real genre from artist IDs, release->artist URI mapping (incl. editions),
// or primary artist name fallback. Returns nil when Spotify provides no genre.
NSString * _Nullable SGRExploreResolveReleaseGenre(
    NSString * _Nullable releaseURI,
    NSSet<NSString *> * _Nullable editions,
    NSSet<NSString *> * _Nullable artistIDs,
    NSString * _Nullable artistName,
    NSDictionary<NSString *, NSString *> * _Nullable artistURIsByReleaseURI,
    NSDictionary<NSString *, NSString *> * _Nullable artistURIsByLowerName,
    NSDictionary<NSString *, NSString *> * _Nullable artistGenresByURI);

// Selects Top artists without ever mixing unplayed followed artists under a "Most played" subtitle.
NSArray<SGRExploreArtistItem *> *SGRExploreSelectTopArtists(
    NSArray<SGRExploreArtistItem *> * _Nullable playedArtists,
    NSArray<SGRExploreArtistItem *> * _Nullable followedArtists,
    NSString * _Nullable playedSubtitle,
    NSString * _Nullable * _Nullable outSubtitle);

// Localized relative release text ("Out today", "Out 6 days ago", "Out 7 weeks ago", etc.).
// Returns nil when releaseDate or referenceDate is nil or when releaseDate is in the future.
NSString * _Nullable SGRExploreRelativeReleaseText(NSDate * _Nullable releaseDate,
                                                   NSDate * _Nullable referenceDate,
                                                   NSCalendar * _Nullable calendar);

// Localized kind pill label, or nil for SGRExploreItemKindUnknown.
NSString * _Nullable SGRExploreKindLabel(SGRExploreItemKind kind);

// Metadata pills for a carousel card in display order: [kind, relative release, genre].
// Strictly omits any nil or empty element.
NSArray<NSString *> *SGRExploreMetadataPills(SGRExploreCardItem * _Nullable item,
                                             NSDate * _Nullable referenceDate,
                                             NSCalendar * _Nullable calendar);

// Deterministic geometric dot-matrix motif specification derived from real tile title & RGB color.
SGRExploreMotifSpec SGRExploreMotifForTile(NSString * _Nullable title, double red, double green, double blue);

// Builds a deduplicated, normalized snapshot strictly from supplied real records.
// Empty inputs yield empty sections with zero invented placeholders.
SGRExploreSnapshot *SGRExploreBuildSnapshot(NSArray<SGRExploreCardItem *> * _Nullable rawCarousel,
                                            NSArray<SGRExploreCardItem *> * _Nullable rawHot,
                                            NSArray<SGRExploreArtistItem *> * _Nullable rawArtists,
                                            NSString * _Nullable artistsSubtitle,
                                            NSArray<SGRExploreMoodTile *> * _Nullable rawMoodTiles,
                                            NSDate * _Nullable referenceDate,
                                            NSCalendar * _Nullable calendar);

NS_ASSUME_NONNULL_END
