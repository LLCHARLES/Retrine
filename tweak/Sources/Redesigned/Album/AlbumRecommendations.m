#import "AlbumRecommendations.h"
#import "Album.h"
#import "AlbumRadio.h"
#import "Core/SGCore.h"
#import "Redesigned/Artist/ReleaseCard.h"
#import "Redesigned/ContextMenu/PageURI.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Navigation/Links.h"

static char pageKey, shelfKey;

@interface SGRAlbumShelf : UIView <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *items;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGRAlbumShelf {
    UILabel *_heading;
    UICollectionView *_rail;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _heading = [UILabel new];
    _heading.font = [UIFont boldSystemFontOfSize:20];
    _heading.text = SGL(@"album.recommendations.heading", @"You might like");
    _heading.textColor = SGRPrimary();
    _heading.numberOfLines = 0;
    _heading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self addSubview:_heading];
    _rail = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[SGRDiscFlow new]];
    _rail.backgroundColor = UIColor.clearColor;
    _rail.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _rail.showsHorizontalScrollIndicator = NO;
    [_rail registerClass:SGRReleaseCard.class forCellWithReuseIdentifier:@"release"];
    _rail.dataSource = self;
    _rail.delegate = self;
    [self addSubview:_rail];
    return self;
}
- (CGFloat)heightForWidth:(CGFloat)width {
    CGFloat room = MAX(1, width - 2 * SGRSideMargin);
    CGFloat heading = ceil([_heading sizeThatFits:CGSizeMake(room, CGFLOAT_MAX)].height) + 2 * SGRGrid;
    return MAX(SGRReleaseHeadingHeight, heading) + SGRReleaseCoverSide + SGRReleaseCaptionHeight;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, rail = SGRReleaseCoverSide + SGRReleaseCaptionHeight;
    CGFloat heading = self.bounds.size.height - rail;
    _heading.frame = CGRectMake(SGRSideMargin, 0, MAX(0, width - 2 * SGRSideMargin), heading);
    _rail.frame = CGRectMake(0, heading, width, rail);
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _items.count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    SGRReleaseCard *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    SGSpotifyRelease *item = _items[path.item];
    NSString *detail = item.date.length >= 4 ? [NSString stringWithFormat:@"%@ · %@", item.artists, [item.date substringToIndex:4]] : item.artists;
    [cell display:item detail:detail];
    return cell;
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    SGOpenSpotifyURI([NSURL URLWithString:_items[path.item].uri]);
}
@end

@interface SGRAlbumSuggestions : UIView
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, strong) SGRAlbumShelf *shelf;
@property (nonatomic, strong) SGRAlbumRadio *radio;
- (void)start;
@end

@implementation SGRAlbumSuggestions
- (void)didMoveToWindow {
    [super didMoveToWindow];
    _radio.paused = !self.window;
}
- (void)start {
    SGAccountScope *account = SGAccountScope.current;
    if (!account) return;
    __weak SGRAlbumSuggestions *weakSelf = self;
    _radio = [SGRAlbumRadio new];
    [_radio load:_uri finished:^(NSArray *items) {
        SGRAlbumSuggestions *owner = weakSelf;
        UIView *page = owner.superview;
        owner.radio = nil;
        if (!items.count || !page || account != SGAccountScope.current || !SGHidden(SGRKeyAlbumRecommendations) ||
            ![(SGRCreativeWorkURI(page) ?: SGRAlbumCoverURI(owner)) isEqual:owner.uri]) return;
        owner.shelf = [SGRAlbumShelf new];
        owner.shelf.items = items;
        SGRAlbumFooterChanged(page, ^CGFloat(CGFloat width) {
            return [owner.shelf heightForWidth:width];
        });
    }];
}
@end

void SGRAlbumRecommendationsUpdate(UIView *page, NSString *uri) {
    SGRAlbumSuggestions *owner = objc_getAssociatedObject(page, &pageKey);
    if (!SGHidden(SGRKeyAlbumRecommendations)) uri = nil;
    if ((!owner && !uri) || [owner.uri isEqual:uri]) return;
    BOOL hadShelf = owner.shelf != nil;
    owner.radio.paused = YES;
    [owner.shelf removeFromSuperview];
    [owner removeFromSuperview];
    owner = uri ? [SGRAlbumSuggestions new] : nil;
    objc_setAssociatedObject(page, &pageKey, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (owner) {
        owner.uri = uri;
        owner.hidden = YES;
        [page addSubview:owner];
        [owner start];
    }
    if (hadShelf && !owner.shelf) SGRAlbumFooterChanged(page, ^CGFloat(CGFloat width) { return 0; });
}

CGFloat SGRAlbumRecommendationsHeight(UICollectionViewCell *cell, CGFloat width) {
    SGRAlbumShelf *shelf = nil;
    if (SGHidden(SGRKeyAlbumRecommendations) && SGRFindByIdentifier(cell.contentView, @"Album.Copyright", NULL)) {
        SGRAlbumSuggestions *owner = objc_getAssociatedObject(SGRAlbumPageOf(cell), &pageKey);
        shelf = owner.shelf;
    }
    if (objc_getAssociatedObject(cell, &shelfKey) != shelf) {
        SGRAlbumRecommendationsForget(cell);
        objc_setAssociatedObject(cell, &shelfKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (shelf && shelf.superview != cell) [cell addSubview:shelf];
    return [shelf heightForWidth:width];
}

void SGRAlbumRecommendationsLayout(UICollectionViewCell *cell) {
    SGRAlbumShelf *shelf = objc_getAssociatedObject(cell, &shelfKey);
    if (shelf.superview == cell) {
        CGFloat width = cell.bounds.size.width;
        shelf.frame = CGRectMake(0, 0, width, [shelf heightForWidth:width]);
    }
}

void SGRAlbumRecommendationsForget(UICollectionViewCell *cell) {
    UIView *shelf = objc_getAssociatedObject(cell, &shelfKey);
    if (!shelf) return;
    if (shelf.superview == cell) [shelf removeFromSuperview];
    objc_setAssociatedObject(cell, &shelfKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
