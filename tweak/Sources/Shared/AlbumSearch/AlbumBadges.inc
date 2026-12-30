@protocol SGAlbumStateProvider <NSObject>
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(id<SGRCollectionState>, NSError *))completion;
@end

@protocol SGAlbumOfflineTransport <NSObject>
- (id)callStream:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(BOOL (^)(NSData *))next;
@end

@protocol SGAlbumLifetime <NSObject>
- (void)acquire;
- (void)cancel;
@end

static NSString *const offlineService = @"spotify.offline_esperanto.proto.Offline";
static __weak id<SGAlbumOfflineTransport> offlineTransport;

@interface SGAlbumBadgeWatch : NSObject
@property (nonatomic, strong) id<SGAlbumLifetime> collection, offline;
@end

@implementation SGAlbumBadgeWatch
- (void)dealloc {
    if ([_collection respondsToSelector:@selector(cancel)]) [_collection cancel];
    if ([_offline respondsToSelector:@selector(cancel)]) [_offline cancel];
}
@end

@interface SGAlbumBadges : UIView <SGEffectiveAccentConsumer>
@property (nonatomic, weak) UITableViewCell *cell;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, strong) UIButton *more;
@property (nonatomic, strong) UIImageView *download, *saved;
@property (nonatomic, strong) SGAlbumBadgeWatch *watch;
@property (nonatomic) SGAccentReader accent;
@end

// Keep the text width stable while Spotify resolves both states. During selection the
// menu's 44 points stay reserved for SGLikedMark, which sits above the whole row.
static const CGFloat badgePitch = 24, menuSide = 44;

@implementation SGAlbumBadges
- (instancetype)initWithURI:(NSString *)uri cell:(UITableViewCell *)cell more:(UIButton *)more {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 2 * badgePitch + menuSide, menuSide)])) return nil;
    _uri = [uri copy];
    _cell = cell;
    _more = more;
    _download = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"]];
    _saved = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"]];
    _download.accessibilityIdentifier = @"Retrine.Album.Search.Downloaded";
    _saved.accessibilityIdentifier = @"Retrine.Album.Search.Saved";
    for (UIImageView *icon in @[_download, _saved]) {
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.isAccessibilityElement = NO;
        icon.hidden = YES;
        [self addSubview:icon];
    }
    if (more) [self addSubview:more];
    self.userInteractionEnabled = more != nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGEffectiveAccentRequested object:self];
    [self accentChanged:nil];
    return self;
}
- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification {
    self.accent = reader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accentChanged:) name:notification object:nil];
}
- (void)accentChanged:(NSNotification *)note {
    NSInteger rgb = self.accent ? self.accent() : -1;
    self.download.tintColor = self.saved.tintColor = rgb < 0 ? SGGreen() : SGColorRGB(rgb);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = rtl ? 0 : self.bounds.size.width - menuSide;
    self.more.frame = CGRectMake(x, 0, menuSide, menuSide);
    x = rtl ? menuSide : x;
    for (UIImageView *icon in @[self.saved, self.download]) {
        if (icon.hidden) continue;
        icon.frame = CGRectInset(CGRectMake(rtl ? x : x - badgePitch, 0, badgePitch, menuSide), 2, 12);
        x += rtl ? badgePitch : -badgePitch;
    }
}
- (void)showStatus {
    [self setNeedsLayout];
    UITableViewCell *cell = self.cell;
    if (cell.accessoryView != self) return;
    NSMutableArray *values = [NSMutableArray array];
    if (!self.download.hidden) [values addObject:SGL(@"album.search.downloaded", @"Downloaded")];
    if (!self.saved.hidden) [values addObject:SGL(@"album.search.saved", @"Saved to Your Library")];
    cell.accessibilityValue = values.count ? [values componentsJoinedByString:@", "] : nil;
    for (UIView *view in cell.subviews)
        if ([view isKindOfClass:SGLikedMark.class]) view.accessibilityValue = cell.accessibilityValue;
}
- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (!newSuperview && !self.more) {
        for (UIView *view in self.cell.subviews)
            if ([view isKindOfClass:SGLikedMark.class]) view.accessibilityValue = nil;
    }
    [super willMoveToSuperview:newSuperview];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    self.watch = nil;
    self.download.hidden = self.saved.hidden = YES;
    [self showStatus];
    if (!self.window) return;
    SGAlbumBadgeWatch *watch = self.watch = [SGAlbumBadgeWatch new];
    __weak SGAlbumBadgeWatch *current = watch;
    __weak typeof(self) weak = self;
    NSString *uri = self.uri;
    id<SGAlbumStateProvider> provider = SGTrackCollectionProvider();
    NSInteger mask = SGCollectionSavedMask();
    if (mask && [provider respondsToSelector:@selector(subscribeCollectionStateForURL:completion:)]) {
        watch.collection = [provider subscribeCollectionStateForURL:[NSURL URLWithString:uri] completion:^(id<SGRCollectionState> state, NSError *error) {
            BOOL saved = !error && [state respondsToSelector:@selector(rawValue)] && (state.rawValue & mask) == mask;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGAlbumBadges *view = weak;
                if (!current || view.watch != current) return;
                view.saved.hidden = !saved;
                [view showStatus];
            });
        }];
    }
    id<SGAlbumOfflineTransport> transport = offlineTransport;
    if (![transport respondsToSelector:@selector(callStream:method:payload:onResponse:)]) return;
    NSData *request = SGPBSerialize(@[SGPBString(1, uri)]);
    watch.offline = [transport callStream:offlineService method:@"SubscribeItems" payload:request onResponse:^BOOL(NSData *data) {
        if (!current || ![data isKindOfClass:NSData.class]) return NO;
        for (SGPBField *item in SGPBParse(data)) {
            if (item.number != 1 || item.wire != 2) continue;
            NSArray *fields = SGPBParse(item.payload);
            if (![SGPBText(SGPBFirst(fields, 1)) isEqual:uri]) continue;
            enum { offlineItemDownloaded = 3 };
            BOOL downloaded = SGPBFirst(fields, 2).varint == offlineItemDownloaded;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGAlbumBadges *view = weak;
                if (!current || view.watch != current) return;
                view.download.hidden = !downloaded;
                [view showStatus];
            });
        }
        return YES;
    }];
    if ([watch.offline respondsToSelector:@selector(acquire)]) [watch.offline acquire];
}
@end

static void configureBadges(SGTrackSearchResults *panel) {
    if (!SGFlag(SGKeyAlbumSearchBadges, NO)) {
        panel.albumBadges = nil;
        return;
    }
    panel.albumBadges = ^UIView *(NSString *uri, UITableViewCell *cell, UIButton *more) {
        return [[SGAlbumBadges alloc] initWithURI:uri cell:cell more:more];
    };
}
