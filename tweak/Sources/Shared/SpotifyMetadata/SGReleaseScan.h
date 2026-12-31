#import "SGSpotifyReleases.h"

@interface SGScanSong : NSObject
@property (nonatomic, copy) NSString *title, *recording;
@property (nonatomic) NSUInteger milliseconds;
@property (nonatomic) BOOL credited, explicitLyrics;
@end

@interface SGScanGroup : NSObject
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *members; // Keeper first.
@property (nonatomic) BOOL similar;
@end

@interface SGScanResult : NSObject
@property (nonatomic, copy) NSArray<SGScanGroup *> *groups;
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *compilations;
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<SGScanSong *> *> *songs;
// Absent for incomplete compilations or unmatched songs with unresolved references.
@property (nonatomic, copy) NSDictionary<NSString *, NSSet<SGScanSong *> *> *exclusive;
@property (nonatomic) NSUInteger unchecked, remaining, retryable;
@property (nonatomic) BOOL limited;
@end

// Main queue. Pass the projected shelf (featured) and type (kind) in catalogue order.
@interface SGReleaseScan : NSObject
- (instancetype)initWithArtist:(NSString *)artist releases:(NSArray<SGSpotifyRelease *> *)items hidden:(NSSet *)hidden;
- (void)readNextRetrying:(BOOL)retry progress:(void (^)(NSUInteger requests))progress
                 finished:(void (^)(SGScanResult *result))finished;
- (void)cancel;
@end
