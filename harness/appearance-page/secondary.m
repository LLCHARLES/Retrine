#import "../harness-fail.h"
#import "SGRGlass.h"
#import "Playlist.h"
#import "SGRSheetPopups.m"
#import "ProfilePlaylists.m"

@interface HarnessShareMenu : UIViewController @end
@implementation HarnessShareMenu @end
@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell : UICollectionViewCell @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell @end

@interface _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar @end

@interface BackPaneObserver : NSObject @end
@implementation BackPaneObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    UIView *pane = object;
    HARNESS_CHECK(CGPointEqualToPoint([pane.superview convertPoint:pane.center toView:pane.superview.superview], CGPointMake(32, 37)));
}
@end

void HarnessCheckBackButton(UIView *host) {
    UIView *bar = [[_TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar alloc] initWithFrame:CGRectMake(0, 0, 375, 812)];
    bar.traitOverrides.displayScale = 3;
    bar.accessibilityIdentifier = @"PremiumDestinationPage.HeaderNavigationBar";
    UIButton *button = [[UIButton alloc] initWithFrame:CGRectMake(0, 37, 48, 64)];
    button.accessibilityIdentifier = @"Components.Header.UI.BackButton";
    button.backgroundColor = UIColor.grayColor;
    button.clipsToBounds = YES;
    [bar addSubview:button];
    // HeaderToolbarActionBackgroundView: 8pt in from the button's leading edge, and 8pt further by its transform until
    // the header has collapsed.
    UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(8, 21, 32, 32)];
    disc.transform = CGAffineTransformMakeTranslation(8, 0);
    disc.layer.cornerRadius = 16;
    disc.userInteractionEnabled = NO;
    disc.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    [button addSubview:disc];
    UIImage *image = [UIImage systemImageNamed:@"chevron.left"];
    UIImageView *icon = [[UIImageView alloc] initWithImage:image];
    icon.frame = CGRectMake(8, 8, 16, 16);
    [disc addSubview:icon];
    [host addSubview:bar];
    [bar layoutIfNeeded];
    UIView *pane = disc.subviews.firstObject;
    HARNESS_CHECK(SGRIsGlassShape(pane) && CGSizeEqualToSize(pane.bounds.size, CGSizeMake(44, 44)));
    HARNESS_CHECK(CGPointEqualToPoint([disc convertPoint:pane.center toView:button], CGPointMake(32, 37)));
    HARNESS_CHECK([bar hitTest:CGPointMake(52, 74) withEvent:nil] == button);
    HARNESS_CHECK([bar hitTest:CGPointMake(55, 74) withEvent:nil] != button);
    HARNESS_CHECK([pane isKindOfClass:SGLegacyGlassView.class]);
    SGLegacyGlassView *glass = (id)pane;
    HARNESS_CHECK(glass.capsule && glass.cornerRadius == 22);
    HARNESS_CHECK(!button.clipsToBounds && !disc.clipsToBounds && !button.opaque && !disc.opaque);
    HARNESS_CHECK(!button.layer.backgroundColor || CGColorGetAlpha(button.layer.backgroundColor) == 0);
    HARNESS_CHECK(!disc.layer.backgroundColor || CGColorGetAlpha(disc.layer.backgroundColor) == 0);
    UIView *film = [UIView new];
    film.backgroundColor = UIColor.whiteColor;
    [glass.contentView addSubview:film];
    [disc insertSubview:icon atIndex:0];
    BackPaneObserver *observer = [BackPaneObserver new];
    [pane addObserver:observer forKeyPath:@"center" options:0 context:NULL];
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
    [pane removeObserver:observer forKeyPath:@"center"];
    HARNESS_CHECK(disc.subviews.firstObject == pane && CGPointEqualToPoint([disc convertPoint:pane.center toView:button], CGPointMake(32, 37)));
    for (NSNumber *rtl in @[@NO, @YES]) {
        CGFloat outward = rtl.boolValue ? -8 : 8, middle = rtl.boolValue ? 375 - 32 : 32, inner = rtl.boolValue ? -1 : 1;
        button.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        button.frame = CGRectMake(rtl.boolValue ? 375 - 48 : 0, 37, 48, 64);
        disc.transform = CGAffineTransformMakeTranslation(outward, 0);
        [bar setNeedsLayout];
        [bar layoutIfNeeded];
        // Collapsing and back, without a layout pass of the bar.
        for (NSNumber *step in @[@1, @0.75, @0.5, @0.25, @0, @0.5, @1]) {
            disc.transform = CGAffineTransformMakeTranslation(outward * step.doubleValue, 0);
            CGPoint circle = [disc convertPoint:pane.center toView:bar], chevron = [disc convertPoint:icon.center toView:bar];
            if (!CGPointEqualToPoint(circle, CGPointMake(middle, 74)) || !CGPointEqualToPoint(chevron, circle))
                HARNESS_FAIL(@"Back at step %@ RTL %@: circle %@, chevron %@", step, rtl, NSStringFromCGPoint(circle), NSStringFromCGPoint(chevron));
            HARNESS_CHECK([bar hitTest:CGPointMake(middle + inner * 20, 74) withEvent:nil] == button);
            HARNESS_CHECK([bar hitTest:CGPointMake(middle + inner * 23, 74) withEvent:nil] != button);
        }
    }
    HARNESS_CHECK([film.backgroundColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(icon.image == image && !icon.hidden && icon.alpha == 1 && icon.window == host.window);
    [bar removeFromSuperview];
}

// Reduce Transparency without Legacy glass: opaque gray over the artist's photo, the pale film on any other page.
void HarnessCheckSolidBackButton(UIView *host) {
    extern BOOL harnessSolidGlass;
    harnessSolidGlass = YES;
    HARNESS_CHECK(SGBelowiOS26() && SGGlassPaneKind() == SGPaneSystem);
    UIView *bar = [[_TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar alloc] initWithFrame:CGRectMake(0, 0, 375, 100)];
    bar.accessibilityIdentifier = @"PremiumDestinationPage.HeaderNavigationBar";
    UIButton *button = [[UIButton alloc] initWithFrame:CGRectMake(0, 36, 64, 64)];
    button.accessibilityIdentifier = @"Components.Header.UI.BackButton";
    [bar addSubview:button];
    UIView *other = [[UIView alloc] initWithFrame:host.bounds], *artist = [[UIView alloc] initWithFrame:host.bounds];
    artist.accessibilityIdentifier = @"creator-page";
    [host addSubview:other];
    [host addSubview:artist];
    for (UIView *page in @[other, artist, other]) {
        [page addSubview:bar];
        [bar setNeedsLayout];
        [bar layoutIfNeeded];
        UIView *circle = button.subviews.firstObject;
        CGFloat white = 0, alpha = 0;
        HARNESS_CHECK(SGRIsGlassShape(circle) && [circle.backgroundColor getWhite:&white alpha:&alpha]);
        if (fabs(white - (page == artist ? 0.18 : 1)) > 0.01 || fabs(alpha - (page == artist ? 1 : 0.16)) > 0.01)
            HARNESS_FAIL(@"Back on %@ is filled with white %.2f at %.2f", page == artist ? @"the artist's page" : @"another page", white, alpha);
    }
    [other removeFromSuperview];
    [artist removeFromSuperview];
    harnessSolidGlass = NO;
}

@interface _TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer : UIView @end
@implementation _TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer @end

// Spotify's query view: as tall as its text, four lines at the most while it is edited and one once it is submitted.
@interface HarnessQuery : UITextView @end
@implementation HarnessQuery {
    CGFloat _fits;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat fits = [self sizeThatFits:CGSizeMake(self.bounds.size.width, CGFLOAT_MAX)].height;
    if (fits == _fits) return;
    _fits = fits;
    [self invalidateIntrinsicContentSize];
}
- (CGSize)intrinsicContentSize {
    CGFloat insets = self.textContainerInset.top + self.textContainerInset.bottom, line = self.font.lineHeight, text = _fits;
    return CGSizeMake(UIViewNoIntrinsicMetric, MIN(line * (self.scrollEnabled ? 4 : 1) + insets, MAX(line + insets, text)));
}
@end

static UITextView *searchText(Class cls, NSString *identifier, UIView *parent) {
    UITextView *text = [cls new];
    text.accessibilityIdentifier = identifier;
    text.font = [UIFont systemFontOfSize:16];
    text.textContainerInset = UIEdgeInsetsMake(5, 0, 5, 0);
    text.textContainer.lineFragmentPadding = 0;
    text.scrollEnabled = NO;
    text.textContainer.maximumNumberOfLines = 1;
    text.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:text];
    return text;
}

// The header of the full screen search as 9.2.10 constrains it before iOS 26, over the filter chips.
void HarnessCheckSearchHeader(UIView *host) {
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 375, 812)];
    page.traitOverrides.displayScale = 3;
    [host addSubview:page];
    UIView *container = [_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer new];
    container.accessibilityIdentifier = @"SearchBarSearch";
    UIView *row = [UIView new], *field = [UIView new], *chips = [UIView new];
    field.accessibilityIdentifier = @"SearchBarSearch.SearchField";
    field.layer.cornerRadius = 14;
    field.backgroundColor = UIColor.darkGrayColor;
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom], *clear = [UIButton buttonWithType:UIButtonTypeCustom];
    cancel.accessibilityIdentifier = @"SearchBarSearch.CancelButton";
    cancel.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [cancel setTitle:@"Cancel" forState:UIControlStateNormal];
    for (NSNumber *axis in @[@(UILayoutConstraintAxisHorizontal), @(UILayoutConstraintAxisVertical)]) {
        [cancel setContentHuggingPriority:axis.integerValue ? 1 : 1000 forAxis:axis.integerValue];
        [cancel setContentCompressionResistancePriority:axis.integerValue ? 1 : 1000 forAxis:axis.integerValue];
    }
    [page addSubview:container];
    [page addSubview:chips];
    [container addSubview:row];
    [row addSubview:field];
    [row addSubview:cancel];
    UITextView *query = searchText(HarnessQuery.class, @"SearchBarSearch.TextField", field);
    [field addSubview:clear];
    UITextView *placeholder = searchText(UITextView.class, @"SearchBarSearch.Placeholder", container);
    UITextView *suffix = searchText(UITextView.class, @"SearchBarSearch.Suffix", container);
    placeholder.text = @"What do you want to listen to?";
    placeholder.userInteractionEnabled = suffix.userInteractionEnabled = NO;
    [placeholder setContentCompressionResistancePriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    [suffix setContentCompressionResistancePriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    suffix.hidden = YES;
    for (UIView *view in @[container, row, field, chips, cancel, clear]) view.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [container.topAnchor constraintEqualToAnchor:page.topAnchor constant:50],
        [container.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:16],
        [container.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-16],
        [chips.topAnchor constraintEqualToAnchor:container.bottomAnchor constant:8],
        [chips.leadingAnchor constraintEqualToAnchor:page.leadingAnchor], [chips.trailingAnchor constraintEqualToAnchor:page.trailingAnchor],
        [chips.heightAnchor constraintEqualToConstant:32],
        [row.topAnchor constraintEqualToAnchor:container.topAnchor], [row.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:container.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [field.leadingAnchor constraintEqualToAnchor:row.leadingAnchor], [field.topAnchor constraintEqualToAnchor:row.topAnchor],
        [field.heightAnchor constraintEqualToAnchor:row.heightAnchor],
        [cancel.leadingAnchor constraintEqualToAnchor:field.trailingAnchor constant:14],
        [cancel.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [query.topAnchor constraintEqualToAnchor:field.topAnchor], [query.heightAnchor constraintEqualToAnchor:field.heightAnchor],
        [query.leadingAnchor constraintEqualToAnchor:field.leadingAnchor constant:8],
        [query.trailingAnchor constraintEqualToAnchor:clear.leadingAnchor],
        [clear.trailingAnchor constraintEqualToAnchor:field.trailingAnchor],
        [clear.widthAnchor constraintEqualToConstant:44], [clear.heightAnchor constraintEqualToConstant:44],
        [clear.centerYAnchor constraintEqualToAnchor:placeholder.centerYAnchor],
        [query.heightAnchor constraintGreaterThanOrEqualToAnchor:placeholder.heightAnchor],
        [placeholder.topAnchor constraintEqualToAnchor:query.topAnchor], [placeholder.leadingAnchor constraintEqualToAnchor:query.leadingAnchor],
        [placeholder.trailingAnchor constraintEqualToAnchor:query.trailingAnchor],
        [suffix.topAnchor constraintEqualToAnchor:query.topAnchor], [suffix.leadingAnchor constraintEqualToAnchor:query.leadingAnchor],
        [suffix.trailingAnchor constraintEqualToAnchor:query.trailingAnchor], [suffix.heightAnchor constraintEqualToAnchor:query.heightAnchor],
        [cancel.heightAnchor constraintEqualToAnchor:placeholder.heightAnchor],
        [cancel.firstBaselineAnchor constraintEqualToAnchor:placeholder.firstBaselineAnchor],
    ]];
    NSString *longQuery = @"a search long enough to run over the end of the first line of the field";
    for (NSString *title in @[@"Cancel", @"취소", @"Abbrechen", @"Bekor qilish va chiqish"]) {
        [cancel setTitle:title forState:UIControlStateNormal];
        for (NSArray *state in @[@[@"", @YES], @[@"aespa", @YES], @[longQuery, @YES], @[longQuery, @NO], @[@"aespa", @NO], @[@"", @YES]]) {
            BOOL editing = [state[1] boolValue], wraps = editing && state[0] == longQuery;
            query.text = state[0];
            query.scrollEnabled = editing;
            query.textContainer.maximumNumberOfLines = editing ? 0 : 1;
            query.contentOffset = CGPointZero;
            [query setNeedsLayout];
            [query invalidateIntrinsicContentSize];
            placeholder.hidden = [state[0] length] != 0;
            // The pass gives the text its room once the header is laid out, and the room lays it out again.
            for (int pass = 0; pass < 3; pass++) {
                [container setNeedsLayout];
                [page layoutIfNeeded];
            }
            CGRect box = [field convertRect:field.bounds toView:page], word = [cancel convertRect:cancel.bounds toView:page];
            CGFloat line = CGRectGetMinY(box) + word.size.height / 2;
            if (word.size.height < 36 || word.size.height > 44 || (wraps ? box.size.height < word.size.height + 15 : fabs(box.size.height - word.size.height) > 0.5))
                HARNESS_FAIL(@"Search \"%@\" editing %d: field %@, Cancel %@", state[0], editing, NSStringFromCGRect(box), NSStringFromCGRect(word));
            HARNESS_CHECK(fabs(CGRectGetMidY(word) - line) <= 2 && CGRectGetMinX(word) - CGRectGetMaxX(box) >= 8 && CGRectGetMaxX(word) <= 359.5);
            CGRect label = cancel.titleLabel.frame;
            HARNESS_CHECK(CGRectGetMinX(label) >= 10 && CGRectGetMaxX(label) <= cancel.bounds.size.width - 10);
            HARNESS_CHECK(label.size.width >= floor([cancel.titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 40)].width));
            CGRect caret = [query convertRect:[query caretRectForPosition:query.beginningOfDocument] toView:page];
            HARNESS_CHECK(fabs(CGRectGetMidY(caret) - line) <= 2);
            HARNESS_CHECK(fabs([field convertPoint:clear.center toView:page].y - line) <= 1);
            HARNESS_CHECK(CGRectGetMinY(chips.frame) >= CGRectGetMaxY(box));
            for (UIView *drawn in @[field, cancel]) {
                UIView *glass = drawn.subviews.firstObject;
                HARNESS_CHECK(SGRIsGlassShape(glass) && CGRectEqualToRect(glass.frame, drawn.bounds));
            }
            HARNESS_CHECK([page hitTest:CGPointMake(CGRectGetMinX(word) + 2, CGRectGetMidY(word)) withEvent:nil] == cancel);
            HARNESS_CHECK([page hitTest:CGPointMake(CGRectGetMaxX(word) - 2, CGRectGetMidY(word)) withEvent:nil] == cancel);
            HARNESS_CHECK([[page hitTest:CGPointMake(CGRectGetMinX(box) + 60, CGRectGetMinY(box) + 2) withEvent:nil] isDescendantOfView:query]);
        }
    }
    [page removeFromSuperview];
}

// Each places its children only in its own layout, the way ElementView and ImageViewHolder (fill) and Encore's stack
// view (tile at 16,8) do under Liked Songs' Add songs row: below the cell's layout, after its pass has returned.
@interface HarnessFillLayout : UIView @end
@implementation HarnessFillLayout
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *child in self.subviews) child.frame = self.bounds;
}
@end
@interface _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder : HarnessFillLayout @end
@implementation _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder @end
@interface HarnessAddElement : HarnessFillLayout @end
@implementation HarnessAddElement
- (void)layoutSubviews {
    [super layoutSubviews];
    self.subviews.firstObject.accessibilityIdentifier = @"PlaylistCuration.AddButton";
}
@end
@interface HarnessTileStack : UIView @end
@implementation HarnessTileStack
- (void)layoutSubviews {
    [super layoutSubviews];
    self.subviews.firstObject.frame = CGRectMake(16, 8, 48, 48);
}
@end

static UIView *addTile(UIView *holder) {
    UIView *tile = [UIView new];
    tile.backgroundColor = [UIColor colorWithWhite:0x1F / 255.0 alpha:1];
    UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"]];
    plus.frame = CGRectMake(12, 12, 24, 24);
    plus.tintColor = UIColor.whiteColor;
    [tile addSubview:plus];
    [holder addSubview:tile];
    return tile;
}

static void checkTileGlass(UIView *tile, BOOL solid) {
    HARNESS_CHECK(CGSizeEqualToSize(tile.bounds.size, CGSizeMake(48, 48)) && !SGIsVisibleColor(tile.layer.backgroundColor));
    HARNESS_CHECK(tile.subviews.count == 2 && SGRIsGlassShape(tile.subviews.firstObject) &&
                  [tile.subviews.lastObject isKindOfClass:UIImageView.class]);
    if (SGBelowiOS26()) return;
    HARNESS_CHECK(tile.layer.cornerRadius == 6);
    if (solid) return;
    if (@available(iOS 26, *)) {
        UIView *pane = tile.subviews.firstObject;
        HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && pane.window && !pane.hidden &&
                      CGRectEqualToRect(pane.frame, tile.bounds) &&
                      [((UIVisualEffectView *)pane).effect isKindOfClass:UIGlassEffect.class]);

        // The simulator doesn't refract glass. Check the transparent corner and visible + independently.
        enum { scale = 3, side = 48 * scale };
        uint8_t pixels[side][side][4] = {};
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(pixels, side, side, 8, sizeof pixels[0], rgb,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(rgb);
        HARNESS_CHECK(ctx);
        CGContextScaleCTM(ctx, scale, scale);
        [tile.layer renderInContext:ctx];
        CGContextRelease(ctx);
        HARNESS_CHECK(pixels[0][0][3] < 128 && pixels[side / 2][side / 2][0] > 200);
    }
}

static void HarnessAddSongsFirstLoad(UIView *host, BOOL stock, BOOL solid, BOOL lateMount) {
    UICollectionViewCell *add = [[_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell alloc]
        initWithFrame:CGRectMake(0, 0, 390, 64)];
    add.traitOverrides.displayScale = 3;
    if (lateMount) {
        [host addSubview:add];
        [add layoutIfNeeded];
    }
    UIView *element = [[HarnessAddElement alloc] initWithFrame:add.contentView.bounds];
    UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
    if (!lateMount) row.accessibilityIdentifier = @"PlaylistCuration.AddButton";
    row.backgroundColor = UIColor.blackColor;
    [element addSubview:row];
    UIView *stack = [[HarnessTileStack alloc] initWithFrame:CGRectZero];
    stack.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [row addSubview:stack];
    Class holderClass = lateMount ? _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder.class : HarnessFillLayout.class;
    UIView *holder = [[holderClass alloc] initWithFrame:CGRectZero];
    holder.clipsToBounds = YES;
    [stack addSubview:holder];
    UIView *tile = addTile(holder);
    if (lateMount && !stock) {
        [row addObserver:element forKeyPath:@"tag" options:0 context:NULL];
        HARNESS_CHECK(object_getClass(row) != row.class);
    }
    [add.contentView addSubview:element];
    if (lateMount) {
        // The already visible cell gets no second layout before its newly mounted content draws.
        [element layoutIfNeeded];
    } else {
        [host addSubview:add];
        [add layoutIfNeeded];
    }
    HARNESS_CHECK(CGSizeEqualToSize(row.bounds.size, add.bounds.size));
    if (stock) {
        HARNESS_CHECK(SGIsVisibleColor(tile.layer.backgroundColor) && tile.subviews.count == 1);
        [add removeFromSuperview];
        return;
    }
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    checkTileGlass(tile, solid);

    [tile removeFromSuperview];
    tile = addTile(holder);
    row.backgroundColor = UIColor.blackColor;
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    checkTileGlass(tile, solid);
    if (lateMount) [row removeObserver:element forKeyPath:@"tag"];
    [add removeFromSuperview];
}

void HarnessAddSongs(UIView *host, BOOL solid) {
    BOOL stock = [NSProcessInfo.processInfo.arguments containsObject:@"expect-stock-tile"];
    HarnessAddSongsFirstLoad(host, stock, solid, NO);
    HarnessAddSongsFirstLoad(host, stock, solid, YES);
    if (stock) return;
    UICollectionViewCell *add = [[_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell alloc]
        initWithFrame:CGRectMake(0, 0, 390, 64)];
    add.traitOverrides.displayScale = 3;
    UIView *row = [[UIView alloc] initWithFrame:add.bounds];
    row.backgroundColor = UIColor.blackColor;
    [add.contentView addSubview:row];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    holder.accessibilityIdentifier = @"PlaylistCuration.AddButton";
    UIView *box = [[UIView alloc] initWithFrame:holder.bounds];
    box.backgroundColor = UIColor.grayColor;
    [holder addSubview:box];
    UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"]];
    [box addSubview:plus];
    [row addSubview:holder];
    [host addSubview:add];
    [add setNeedsLayout];
    [add layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    [add prepareForReuse];
    holder.accessibilityIdentifier = nil;
    row.accessibilityIdentifier = @"Components.UI.AddMediaRow";
    UIBackgroundConfiguration *paint = UIBackgroundConfiguration.clearConfiguration;
    paint.backgroundColor = UIColor.blackColor;
    add.backgroundConfiguration = paint;
    row.backgroundColor = UIColor.blackColor;
    box.backgroundColor = UIColor.grayColor;
    [add setNeedsLayout];
    [add layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    UIColor *configured = add.backgroundConfiguration.backgroundColor;
    HARNESS_CHECK(!configured || CGColorGetAlpha(configured.CGColor) == 0);
    UIView *pane = box.subviews.firstObject;
    HARNESS_CHECK(!SGIsVisibleColor(box.layer.backgroundColor) && box.subviews.count == 2 &&
                  SGRIsGlassShape(pane) && box.subviews.lastObject == plus && plus.window);
    if (solid) HARNESS_CHECK([pane isMemberOfClass:UIView.class] && pane.backgroundColor && !pane.subviews.count);
    [add removeFromSuperview];
}

void HarnessSecondarySurfaces(UINavigationController *nav, UIViewController *visibility) {
    UIView *host = visibility.view;
    CGRect bounds = host.bounds;
    extern BOOL harnessSolidGlass;
    harnessSolidGlass = YES;
    HARNESS_CHECK(SGGlassPaneKind() == SGPaneSystem);
    HarnessAddSongs(host, YES);
    harnessSolidGlass = NO;
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetMaxY(bounds) - 94, bounds.size.width, 94)];
    plate.backgroundColor = UIColor.blackColor;
    [host addSubview:plate];
    UIButton *action = [[UIButton alloc] initWithFrame:CGRectInset(plate.frame, 32, 0)];
    action.frame = CGRectMake(32, plate.frame.origin.y + 8, action.bounds.size.width, 48);
    [host addSubview:action];
    selectionPlate(plate);
    HARNESS_CHECK(!plate.layer.backgroundColor || CGColorGetAlpha(plate.layer.backgroundColor) == 0);
    CGPoint center = CGPointMake(CGRectGetMidX(action.frame), CGRectGetMidY(action.frame));
    HARNESS_CHECK([host hitTest:center withEvent:nil] == action);
    UIView *painted = nil;
    for (UIView *view in host.subviews) {
        if (view.userInteractionEnabled || view == plate || view.frame.size.width != bounds.size.width) continue;
        if (CGRectGetMinY(view.frame) == CGRectGetMinY(plate.frame) - 30 &&
            CGRectGetMaxY(view.frame) == CGRectGetMaxY(plate.frame)) painted = view;
    }
    if (!painted || painted.window != host.window)
        HARNESS_FAIL(@"profile selection %@ button %@ backings %@", NSStringFromCGRect(plate.frame), NSStringFromCGRect(action.frame), host.subviews);
    [painted updateTraitsIfNeeded];
    HARNESS_CHECK(painted.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    [plate removeFromSuperview];
    selectionPlate(plate);
    HARNESS_CHECK(!painted.superview && CGColorEqualToColor(plate.layer.backgroundColor, UIColor.blackColor.CGColor));

    HarnessShareMenu *share = [HarnessShareMenu new];
    [nav pushViewController:share animated:NO];
    [nav.view layoutIfNeeded];
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 120, 328, 110)];
    [share.view addSubview:scroll];
    UIButton *row = [[UIButton alloc] initWithFrame:scroll.bounds];
    [scroll addSubview:row];
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectMake(256, 8, 56, 56)];
    [row addSubview:glyph];
    shareAction(glyph, HarnessShareMenu.class);
    UIView *backing = nil;
    for (UIView *view in scroll.subviews) {
        if (!view.userInteractionEnabled && CGRectEqualToRect(view.frame, glyph.frame)) backing = view;
    }
    HARNESS_CHECK(backing && backing.window == scroll.window);
    [backing updateTraitsIfNeeded];
    HARNESS_CHECK(backing.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK([scroll hitTest:CGPointMake(284, 36) withEvent:nil] == row);
    [glyph removeFromSuperview];
    shareAction(glyph, HarnessShareMenu.class);
    HARNESS_CHECK(!backing.superview);
}
