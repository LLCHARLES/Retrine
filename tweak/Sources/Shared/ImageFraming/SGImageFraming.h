#import <UIKit/UIKit.h>

#define SGKeyImageFraming @"spotifyglass.artwork.framing"
#define SGImageFramingDidChange @"app.retrine.imageFraming.changed"

typedef NS_ENUM(NSInteger, SGImageFramingKind) { SGImageFramingArtist, SGImageFramingAlbum };
typedef struct { CGFloat x, y, scale; } SGImageFraming;
static const CGFloat SGImageFramingMinScale = 0.35, SGImageFramingMaxScale = 4;
static const SGImageFraming SGImageFramingDefault = {0.5, 0.5, 1};

BOOL SGImageFramingValid(id map);
NSDictionary *SGImageFramingExport(NSDictionary *map);
BOOL SGImageFramingRestore(NSUserDefaults *store, NSDictionary *map);
void SGImageFramingSetAlbumWriter(BOOL (*writer)(NSString *, SGImageFraming));
BOOL SGImageFramingHas(SGImageFramingKind kind, NSString *uri);
BOOL SGImageFramingHasAlbums(void);
SGImageFraming SGImageFramingGet(SGImageFramingKind kind, NSString *uri);
BOOL SGImageFramingSave(SGImageFramingKind kind, NSString *uri, SGImageFraming framing);
void SGImageFramingClear(SGImageFramingKind kind, NSArray<NSString *> *uris);
void SGImageFramingClearArtists(NSString *accountKey, NSArray<NSString *> *uris);
NSArray<NSString *> *SGImageFramingArtists(void);
void SGImageFramingBindAlbum(NSString *uri, NSString *digest);
NSString *SGImageFramingAlbumForDigest(NSString *digest);

CGRect SGImageFramingRect(CGSize image, CGSize container, SGImageFraming framing);
CGFloat SGImageFramingFitScale(CGSize image, CGSize container);
UIImage *SGImageFramingRender(UIImage *image, SGImageFraming framing, CGSize targetPixels);
void SGImageFramingDraw(UIImage *image, CGSize size, SGImageFraming framing);
void SGImageFramingPlace(CALayer *layer, CGSize image, CGSize container, SGImageFraming framing);

@interface SGImageFramingOverlay : UIView
+ (void)watchStockArtist:(UIImageView *)host uri:(NSString *)uri;
+ (void)stockImageChanged:(UIImageView *)host;
- (void)showImage:(UIImage *)image framing:(SGImageFraming)framing;
+ (void)applyTo:(UIImageView *)host image:(UIImage *)image kind:(SGImageFramingKind)kind uri:(NSString *)uri;
@end
