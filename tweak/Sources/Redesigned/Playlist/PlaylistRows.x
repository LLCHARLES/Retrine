// Playlist redesign: the track rows on the field, the way the Music app has them -- no surface of their own,
// artwork with rounded corners, and a hairline from the text's edge between one row and the next.
//
// Tree (trees/clean/playlist/02.txt:164-247): a cell id=Playlist.ItemCell holds an Encore.ListRow painted the
// base surface, and in it Encore.ImageView 48x48 (the artwork), Track.Row.Content.Title,
// Track.Row.Content.Subtitle and, at the trailing edge, Components.UI.ContextMenuButton. The row's own paint
// is cleared here rather than left to the Kit's repaint hook, which only hears about a color when Spotify
// sets it and not when a reused cell already carries one.
//
// Spotify measures the text; only the space above and below the cover changes.
//
// Liked Songs rows come without a saved control for the Kit to paint over, so the Saved mark (Appearance) is drawn
// here, where the glyph stands on the rows of the other playlists.
//
// The pills over the first row (own-playlist/01.txt:33) are a cell of the list: Add, Mix, Notes, Video,
// Edit, Sort and Name & details. Unless switched off (SGRKeyPlaylistHideCuration), the row is closed up -- ListUXPlatform_LayoutKit.ListLayout gives every
// item its height, so the cell can only close up where the layout asks it how tall it wants to be -- and
// Sort and Mix are put on the ⋯ sheet instead (PlaylistMenu.x), where the rest of the row already is. The
// cell is handed over as it lays out, so the sheet has Spotify's own buttons to fire.
//
// Not every cell of the list is a track row. Under the tracks Spotify puts the extender -- Recommended
// songs, its rows and Refresh (ListUXPlatformConsumers_PlaylistExtenderImpl) -- and its heading and its
// Refresh cell paint the base surface over the field, where the black made bands of them (device,
// trees/continuous/2.txt 2026-09-20). So the paint comes off every cell of the page, the Kit's way, and
// only the row below is a row.
#import "Core/SGCore.h"
#import <objc/message.h>
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Kit/SGRPress.h"
#import "Playlist.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Redesigned/Kit/SGRLeadingStar.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Settings/SGSavedBadge.h"
#import "Shared/LikedSongs/LikedMarks.h"

// Under the text rather than the whole row, as the Music app draws it; the trailing end clears the page margin.
static const CGFloat kHairline = 0.5, kHairlineGap = 12;
static const CGFloat kArtSide = 48, kMixPadding = 8;
// From the saved glyph to ⋯ on a row with Spotify's own control (9.2.10: 314..330, and ⋯ from 350).
static const CGFloat kSavedMarkGap = 20;
const CGFloat SGRPlaylistTrackHeight = kArtSide + 2 * SGRTrackArtPadding;

@interface SGRMeasuredRow : NSObject
@property (nonatomic, weak) UIView *row;
@property (nonatomic) CGFloat width;
@property (nonatomic) CGFloat height;
@property (nonatomic) BOOL footer;
@property (nonatomic, copy) UIContentSizeCategory textSize;
@end
@implementation SGRMeasuredRow
@end
static char kMeasuredKey;

static char kRowKey, kPartsKey, kLineKey, kToolbarKey, kSavedMarkKey, kLeadingStar;
static char kHiddenRowViewsKey, kShiftedViewsKey, kLikedOrigSubKey, kLikedAppliedSubKey, kHiddenPillsCellKey;
static NSHashTable<UICollectionView *> *sg_playlistLists;
// Encore's label around each text line of a row with the saved mark, and the row's cell.
static NSMapTable<UIView *, UIView *> *sg_markedLines;

static NSUInteger playlistRowPrefsMask(void) {
    return (SGHidden(SGRKeyPlaylistHideRowCovers) ? 1u : 0u) |
           (SGHidden(SGRKeyPlaylistHideAddedByPicture) ? 2u : 0u) |
           (SGHidden(SGRKeyLikedHideRowCovers) ? 4u : 0u) |
           (SGHidden(SGRKeyLikedHideChecks) ? 8u : 0u) |
           (SGHidden(SGRKeyLikedHidePills) ? 16u : 0u) |
           (SGHidden(SGRKeyLikedFindStays) ? 32u : 0u) |
           ((NSUInteger)SGRLikedRowLineNow() << 6);
}

static void rememberHiddenView(UIView *cell, UIView *view) {
    if (!view || view.hidden) return;
    NSHashTable<UIView *> *hiddenViews = objc_getAssociatedObject(cell, &kHiddenRowViewsKey);
    if (!hiddenViews) {
        hiddenViews = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(cell, &kHiddenRowViewsKey, hiddenViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    view.hidden = YES;
    [hiddenViews addObject:view];
}

static void restoreRowCustomizations(UIView *cell) {
    NSHashTable<UIView *> *hiddenViews = objc_getAssociatedObject(cell, &kHiddenRowViewsKey);
    for (UIView *v in hiddenViews.allObjects) v.hidden = NO;
    objc_setAssociatedObject(cell, &kHiddenRowViewsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    NSMapTable<UIView *, NSValue *> *shifted = objc_getAssociatedObject(cell, &kShiftedViewsKey);
    for (UIView *v in shifted.keyEnumerator.allObjects) {
        NSValue *orig = [shifted objectForKey:v];
        if (orig) v.transform = orig.CGAffineTransformValue;
    }
    objc_setAssociatedObject(cell, &kShiftedViewsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if ([objc_getAssociatedObject(cell, &kHiddenPillsCellKey) boolValue]) {
        if ([cell isKindOfClass:UICollectionViewCell.class]) ((UICollectionViewCell *)cell).contentView.hidden = NO;
        cell.accessibilityElementsHidden = NO;
        objc_setAssociatedObject(cell, &kHiddenPillsCellKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void restoreLikedSubtitle(UILabel *label) {
    if (!label) return;
    NSString *orig = objc_getAssociatedObject(label, &kLikedOrigSubKey);
    NSString *applied = objc_getAssociatedObject(label, &kLikedAppliedSubKey);
    if (orig && applied && (!label.text || [label.text isEqualToString:applied])) {
        label.text = orig;
    }
    objc_setAssociatedObject(label, &kLikedOrigSubKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kLikedAppliedSubKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void showSavedMark(UIView *row, BOOL shown) {
    UIImageView *mark = objc_getAssociatedObject(row, &kSavedMarkKey);
    if (!mark || mark.hidden != shown) return;
    mark.hidden = !shown;
    // The stream count is fitted to what the row shows in the row's own pass (Shared/SongStats).
    [row setNeedsLayout];
}

static void shiftViewHorizontally(UIView *cell, UIView *view, CGFloat dx) {
    if (!view || fabs(dx) < 0.5) return;
    NSMapTable<UIView *, NSValue *> *shifted = objc_getAssociatedObject(cell, &kShiftedViewsKey);
    if (!shifted) {
        shifted = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(cell, &kShiftedViewsKey, shifted, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![shifted objectForKey:view]) {
        [shifted setObject:[NSValue valueWithCGAffineTransform:view.transform] forKey:view];
    }
    CGAffineTransform base = [shifted objectForKey:view].CGAffineTransformValue;
    view.transform = CGAffineTransformTranslate(base, dx, 0);
}

static BOOL isLikedGenrePillsCell(UIView *cell) {
    static Class nestedChips, edgeFade, chipView;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nestedChips = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView");
        edgeFade = NSClassFromString(@"_TtC28CollectionSongs_PlaylistImpl24HorizontalEdgeFadingView");
        chipView = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView");
    });
    return SGFirstView(cell, ^BOOL(UIView *v) {
        return (nestedChips && [v isKindOfClass:nestedChips]) ||
               (edgeFade && [v isKindOfClass:edgeFade]) ||
               (chipView && [v isKindOfClass:chipView]);
    }) != nil;
}

static BOOL smallAvatar(UIImageView *view) {
    CGSize size = view.bounds.size;
    return view.image && !view.image.isSymbolImage && size.width >= 12 && size.width <= 28 &&
        fabs(size.width - size.height) <= 2 &&
        (view.layer.cornerRadius >= size.width / 2 - 2 || view.superview.layer.cornerRadius >= size.width / 2 - 2);
}

static NSString *probeRowMetaString(UIView *cell, UIView *row, NSArray<NSString *> *selectors) {
    for (id target in @[cell, row]) {
        for (NSString *selName in selectors) {
            SEL sel = NSSelectorFromString(selName);
            if (![target respondsToSelector:sel]) continue;
            id val = ((id (*)(id, SEL))objc_msgSend)(target, sel);
            if ([val isKindOfClass:NSString.class] && ((NSString *)val).length) return val;
            if ([val isKindOfClass:NSDate.class]) {
                static NSDateFormatter *fmt;
                static dispatch_once_t once;
                dispatch_once(&once, ^{
                    fmt = [NSDateFormatter new];
                    fmt.dateStyle = NSDateFormatterMediumStyle;
                    fmt.timeStyle = NSDateFormatterNoStyle;
                });
                return [fmt stringFromDate:(NSDate *)val];
            }
        }
    }
    return nil;
}

static void applyLikedRowSubtitle(UIView *cell, UIView *row, UILabel *detail, BOOL liked) {
    if (!detail) return;
    SGRLikedRowLine mode = liked ? SGRLikedRowLineNow() : SGRLikedRowLineArtist;
    if (mode == SGRLikedRowLineArtist) {
        restoreLikedSubtitle(detail);
        return;
    }
    NSString *applied = objc_getAssociatedObject(detail, &kLikedAppliedSubKey);
    NSString *orig = (applied && [detail.text isEqualToString:applied])
        ? (objc_getAssociatedObject(detail, &kLikedOrigSubKey) ?: detail.text)
        : detail.text;
    if (!orig.length) return;
    NSString *album = mode == SGRLikedRowLineArtistAlbum ? probeRowMetaString(cell, row, @[@"albumName", @"albumTitle"]) : nil;
    NSString *dateAdded = mode == SGRLikedRowLineArtistDate ? probeRowMetaString(cell, row, @[@"addedAt", @"dateAdded", @"addTime", @"addedDate"]) : nil;
    NSString *formatted = SGRLikedFormatSubtitle(orig, album, dateAdded, mode);
    if (!formatted.length || [formatted isEqualToString:orig]) {
        restoreLikedSubtitle(detail);
        return;
    }
    objc_setAssociatedObject(detail, &kLikedOrigSubKey, orig, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(detail, &kLikedAppliedSubKey, formatted, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (![detail.text isEqualToString:formatted]) detail.text = formatted;
}
static char kFooterKey, kBodyKey, kMetadataKey, kChipKey, kExtenderKey;

// Whether the curation pills close up (SGRKeyPlaylistHideCuration), read at launch.
static BOOL sg_hideCuration;

BOOL SGRPlaylistClosesCuration(void) {
    return sg_hideCuration;
}

static BOOL inMixedPlaylist(UIView *cell, UIView *row) {
    NSNumber *cached = objc_getAssociatedObject(cell, &kMetadataKey);
    if (cached) return cached.boolValue;
    UIView *slot = SGFirstView(row, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"TrackRowElement.Trailing.SecondaryAction"]; });
    BOOL mixed = SGClassEndsWith(slot.subviews.firstObject.class, @"MixingMetadataStackView");
    objc_setAssociatedObject(cell, &kMetadataKey, @(mixed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return mixed;
}

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

// `leading`: how far in from the row's leading edge the line starts; it ends SGRSideMargin short of the trailing edge,
// both mirrored right to left.
static void applyHairline(UIView *cell, UIView *row, CGFloat leading, BOOL rtl) {
    CALayer *line = objc_getAssociatedObject(row, &kLineKey);
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(row, &kLineKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    line.backgroundColor = SGRHairline().CGColor;
    if (line.superlayer != row.layer) [row.layer addSublayer:line];
    CGRect bounds = row.bounds;
    CGFloat width = inMixedPlaylist(cell, row) ? 0 : MAX(0, cell.bounds.size.width - leading - SGRSideMargin);
    CGRect frame = CGRectMake(rtl ? SGRSideMargin : leading, bounds.size.height - kHairline, width, kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

// A playlist's row is an Encore.ListRow; the songs liked by one artist have a Track.Row of the same kit.
static UIView *rowIn(UIView *cell) {
    return SGFindRemembered(cell, &kRowKey, ^BOOL(UIView *view) {
        NSString *identifier = view.accessibilityIdentifier;
        return [identifier isEqual:@"Encore.ListRow"] || [identifier isEqual:@"Track.Row"];
    });
}

static BOOL showsFooter(UIView *row) {
    UIView *footer = SGRFindByIdentifier(row, @"TrackRowElement.FooterWrapper", &kFooterKey);
    return footer && !footer.hidden;
}

static BOOL showsNote(UIView *row) {
    UIView *body = SGRFindByIdentifier(row, @"TrackRowElement.BodyWrapper", &kBodyKey);
    return body && !body.hidden;
}

static UIView *extenderContent(UIView *cell) {
    UIView *holder = [cell isKindOfClass:UICollectionViewCell.class] ? ((UICollectionViewCell *)cell).contentView : cell;
    for (UIView *content in holder.subviews) {
        if (strstr(class_getName(content.class), "ListExtenderTrackElement")) return content;
    }
    return nil;
}

static void fitExtender(UIView *content) {
    UIView *row = SGRFindByIdentifier(content, @"PlaylistExtender.Row", &kExtenderKey);
    UIView *holder = row.subviews.firstObject.subviews.firstObject;
    if (holder) SGRSetRowPadding(holder, SGRTrackArtPadding);
}

@interface SGRPlaylistTextFit : NSObject
@property(nonatomic, weak) UILabel *label;
@property(nonatomic) CGRect original, fitted;
@end
@implementation SGRPlaylistTextFit
@end

static char kTitleFit, kSubtitleFit;

static void restoreFit(UIView *cell, const void *key) {
    SGRPlaylistTextFit *fit = objc_getAssociatedObject(cell, key);
    if (!fit) return;
    if (CGRectEqualToRect(fit.label.frame, fit.fitted)) fit.label.frame = fit.original;
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UILabel *fitLabel(UIView *row, UIView *line) {
    UILabel *label = (id)SGFirstView(line, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return NO;
        for (UIView *p = v; p && p != row; p = p.superview)
            if ([p.accessibilityIdentifier isEqual:@"Components.UI.ExplicitIcon"] ||
                [p.accessibilityIdentifier isEqual:@"Components.UI.19andOverIcon"]) return NO;
        return YES;
    });
    return label;
}

@interface SGRPlaylistRowParts : NSObject
@property(nonatomic, weak) UIView *row;
@property(nonatomic, strong) UIView *cover, *art, *title, *subtitle, *menu, *secondary, *explicitIcon, *age, *indicator, *rank;
@property(nonatomic, strong) UILabel *main, *detail;
// Where the row's last pass lets the text run, from the leading edge, and whether Encore's own passes keep to it.
@property(nonatomic) CGFloat textLeading, textEnd;
@property(nonatomic) BOOL holdsText;
@property(nonatomic, strong) NSMutableArray<UIView *> *avatars, *checks;
@property(nonatomic, strong) NSMutableArray<UIImageView *> *images;
- (instancetype)initWithRow:(UIView *)row;
- (BOOL)matchesRow:(UIView *)row;
@end

@implementation SGRPlaylistRowParts {
    NSMutableArray<UIView *> *_nodes;
    NSMutableArray<NSArray<UIView *> *> *_children;
}

- (instancetype)initWithRow:(UIView *)row {
    if (!(self = [super init])) return nil;
    _row = row;
    _nodes = [NSMutableArray array];
    _children = [NSMutableArray array];
    _avatars = [NSMutableArray array];
    _checks = [NSMutableArray array];
    _images = [NSMutableArray array];
    SGForEachView(row, ^(UIView *view) {
        [self->_nodes addObject:view];
        [self->_children addObject:[view.subviews copy]];
        NSString *key = view.accessibilityIdentifier;
        if (!self->_art && SGClassEndsWith(view.class, @"ImageViewHolder")) self->_art = view;
        if (!self->_cover && [key isEqual:@"Encore.ImageView"]) self->_cover = view;
        if (!self->_rank && [key isEqual:@"TrackRowElement.Leading"]) self->_rank = view;
        if (!self->_title && [key isEqual:@"Track.Row.Content.Title"]) self->_title = view;
        if (!self->_subtitle && [key isEqual:@"Track.Row.Content.Subtitle"]) self->_subtitle = view;
        if (!self->_secondary && [key isEqual:@"TrackRowElement.Trailing.SecondaryAction"]) self->_secondary = view;
        if ([key hasPrefix:@"Components.UI.ContextMenuButton"]) {
            if (!self->_menu) self->_menu = view;
            return;
        }
        if ([key isEqual:@"Components.UI.PlayIndicator"]) {
            if (!self->_indicator) self->_indicator = view;
            return;
        }
        if ([key isEqual:@"Components.UI.ExplicitIcon"]) {
            if (!self->_explicitIcon) self->_explicitIcon = view;
            return;
        }
        if ([key isEqual:@"Components.UI.19andOverIcon"]) {
            if (!self->_age) self->_age = view;
            return;
        }
        NSString *lower = key.lowercaseString;
        if ([key isEqual:@"Components.UI.AddToButton"] || [key isEqual:@"Components.UI.AddedToButton"] ||
            [key isEqual:@"Components.UI.CurationButton"] || [key isEqual:@"Components.UI.CurateUndoButton"] ||
            [lower containsString:@"addedtolibrary"] || [lower containsString:@"savedcheck"]) [self->_checks addObject:view];
        if ([key isEqual:@"Components.UI.AddToButton"]) return;
        if (SGClassNamed(view.class, @"FacepileView") || SGClassNamed(view.class, @"AvatarView") ||
            [lower containsString:@"addedby"] || [lower containsString:@"avatar"]) [self->_avatars addObject:view];
        else if ([view isKindOfClass:UIImageView.class]) [self->_images addObject:(UIImageView *)view];
    });
    if (_cover) _art = _cover;
    _main = fitLabel(row, _title);
    _detail = fitLabel(row, _subtitle);
    return self;
}

- (BOOL)matchesRow:(UIView *)row {
    if (row != _row) return NO;
    // A previously empty nested wrapper may gain a badge without changing the row's direct children.
    NSUInteger i = 0;
    for (UIView *node in _nodes) if (![node.subviews isEqualToArray:_children[i++]]) return NO;
    return YES;
}
@end

static SGRPlaylistRowParts *rowParts(UIView *cell) {
    UIView *row = rowIn(cell);
    if (row && UIContentSizeCategoryIsAccessibilityCategory(cell.traitCollection.preferredContentSizeCategory))
        [row layoutIfNeeded];
    SGRPlaylistRowParts *parts = objc_getAssociatedObject(cell, &kPartsKey);
    if ([parts matchesRow:row]) return parts;
    if (parts) restoreLikedSubtitle(parts.detail);
    if (parts.row && parts.row != row) showSavedMark(parts.row, NO);
    if (row || parts) {
        parts = row ? [[SGRPlaylistRowParts alloc] initWithRow:row] : nil;
        objc_setAssociatedObject(cell, &kPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &kMetadataKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return parts;
}

static void fitLine(UIView *cell, SGRPlaylistRowParts *parts, UILabel *label) {
    if (!CGAffineTransformIsIdentity(label.transform)) return;
    const void *key = label == parts.main ? &kTitleFit : &kSubtitleFit;
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *row = parts.row;
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat leading = parts.textLeading, end = parts.textEnd;
    UIView *marks[] = {parts.explicitIcon, parts.age, parts.indicator};
    CGRect box = [label convertRect:label.bounds toView:row];
    CGFloat width = row.bounds.size.width;
    CGFloat start = rtl ? width - CGRectGetMaxX(box) : CGRectGetMinX(box);
    CGFloat stop = start + box.size.width;
    for (NSUInteger i = 0; i < sizeof(marks) / sizeof(*marks); i++) {
        UIView *mark = marks[i];
        if (!mark || !SGRVisibleThroughRow(mark, row)) continue;
        CGRect badge = [mark convertRect:mark.bounds toView:row];
        if (CGRectGetMaxY(badge) <= CGRectGetMinY(box) || CGRectGetMinY(badge) >= CGRectGetMaxY(box)) continue;
        CGFloat edge = rtl ? width - CGRectGetMaxX(badge) : CGRectGetMinX(badge);
        if (edge < (start + stop) / 2) leading = MAX(leading, edge + badge.size.width + SGRGrid / 2);
        else end = MIN(end, edge - SGRGrid / 2);
    }
    CGFloat from = MAX(start, leading), to = MIN(stop, end);
    if ((from == start && to == stop) || to <= from) return;
    box.origin.x = rtl ? width - to : from;
    box.size.width = to - from;
    SGRPlaylistTextFit *fit = [SGRPlaylistTextFit new];
    fit.label = label;
    fit.original = label.frame;
    label.frame = [row convertRect:box toView:label.superview];
    fit.fitted = label.frame;
    objc_setAssociatedObject(cell, key, fit, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void roundThumb(UIView *view, CGFloat radius) {
    if (view.layer.cornerRadius == radius) return;
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
}

static BOOL isTrackRow(UIView *cell, SGRPlaylistRowParts *parts) {
    return [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"] && [parts.row.accessibilityIdentifier isEqual:@"Encore.ListRow"];
}

// Not for the songs liked by one artist: that table lists albums after the songs.
static BOOL wantsSavedMark(UIView *cell, SGRPlaylistRowParts *parts, BOOL liked) {
    if (!liked || SGRSavedMarkChosen() == SGRSavedMarkSpotify || SGHidden(SGRKeyLikedHideChecks) || !isTrackRow(cell, parts)) return NO;
    UICollectionView *list = (UICollectionView *)cell.superview;
    // No URI for the songs Spotify recommends among the liked ones.
    return [list isKindOfClass:UICollectionView.class] && SGListRowURI(list, cell, NULL) != nil;
}

static BOOL showsSpotifySaved(SGRPlaylistRowParts *parts) {
    for (UIView *check in parts.checks) if (SGRVisibleThroughRow(check, parts.row)) return YES;
    return NO;
}

static CGFloat leadingEdge(UIView *view, UIView *row, BOOL rtl) {
    CGRect frame = [view convertRect:view.bounds toView:row];
    return rtl ? row.bounds.size.width - CGRectGetMaxX(frame) : CGRectGetMinX(frame);
}

// Answers the mark's leading edge.
static CGFloat placeSavedMark(SGRPlaylistRowParts *parts, BOOL rtl) {
    UIView *row = parts.row, *menu = parts.menu, *secondary = parts.secondary;
    UIImageView *mark = objc_getAssociatedObject(row, &kSavedMarkKey);
    if (!mark) {
        mark = SGSavedBadge();
        mark.contentMode = UIViewContentModeCenter;
        mark.tintColor = SGRAccent();
        mark.accessibilityIdentifier = SGRPlainCheckIdentifier;
        mark.hidden = YES;
        objc_setAssociatedObject(row, &kSavedMarkKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [row addSubview:mark];
    }
    CGFloat edge = leadingEdge(menu, row, rtl);
    // A hidden song's button stands in the place the saved control has on other playlists.
    if (secondary && SGRVisibleThroughRow(secondary, row)) edge = MIN(edge, leadingEdge(secondary, row, rtl));
    CGFloat side = SGStatusBadgeSize, start = edge - kSavedMarkGap - side;
    CGFloat middle = CGRectGetMidY([menu convertRect:menu.bounds toView:row]);
    CGRect frame = CGRectMake(rtl ? row.bounds.size.width - start - side : start, middle - side / 2, side, side);
    if (!CGRectEqualToRect(mark.frame, frame)) mark.frame = frame;
    showSavedMark(row, YES);
    return start;
}

// YES when the cell holds a track row.
static BOOL applyRow(UIView *cell, SGRPlaylistRowParts *parts) {
    parts.holdsText = NO;
    restoreRowCustomizations(cell);
    restoreFit(cell, &kTitleFit);
    restoreFit(cell, &kSubtitleFit);
    clearSurface(cell);
    UIView *row = parts.row;
    // The Music app's highlight under the finger (SGRPress.h), on the rows only: not the pills or a heading.
    SGRPressRow(cell, row != nil);
    if (!row) {
        SGRForgetLeadingStar(cell, &kLeadingStar);
        return NO;
    }
    clearSurface(row);

    BOOL liked = SGRPlaylistPageIsLiked(cell);
    BOOL hideCovers = liked ? SGHidden(SGRKeyLikedHideRowCovers) : SGHidden(SGRKeyPlaylistHideRowCovers);
    BOOL marked = wantsSavedMark(cell, parts, liked);
    // Spotify places ⋯ and sizes the text after this pass, which would leave the mark nowhere and undo the fit.
    BOOL leadingStar = SGRLeadingStarOn() && (liked ? marked : isTrackRow(cell, parts));
    if (marked || (leadingStar && parts.rank)) [row layoutIfNeeded];
    if (leadingStar && !SGRLeadingStarFits(row, parts.rank)) leadingStar = NO;
    SGRSetLeadingStar(cell, &kLeadingStar, leadingStar ? row : nil, liked);

    // From the leading edge: right to left the artwork is on the right and the text ends at its left edge.
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat leading = SGRSideMargin + kArtSide + kHairlineGap;
    UIView *cover = parts.cover, *art = parts.art;
    CGFloat coverShift = 0;
    if (art) {
        CGRect frame = [row convertRect:art.bounds fromView:art];
        if (frame.size.width > 0) leading = (rtl ? row.bounds.size.width - CGRectGetMinX(frame) : CGRectGetMaxX(frame)) + kHairlineGap;
        if (hideCovers) {
            UIView *artBox = art;
            for (UIView *p = art.superview; p && p != row; p = p.superview) {
                if (fabs(p.bounds.size.width - art.bounds.size.width) <= 4 && fabs(p.bounds.size.height - art.bounds.size.height) <= 4) artBox = p;
                else break;
            }
            rememberHiddenView(cell, artBox);
            coverShift = MAX(0, leading - SGRSideMargin);
            leading = SGRSideMargin;
        } else {
            CGFloat radius = SGRFocus() ? 5 : SGRRadiusThumb;
            if (SGCurrentVisualMode()) SGRModeFinishCover(art);
            else if (cover.subviews.count) {
                // Rounding the image and placeholder separately avoids offscreen compositing of the holder while scrolling.
                for (UIView *part in cover.subviews) roundThumb(part, radius);
            } else {
                roundThumb(art, radius);
            }
        }
    }

    if (!liked && SGHidden(SGRKeyPlaylistHideAddedByPicture)) {
        for (UIView *v in parts.avatars)
            if (!art || (![v isDescendantOfView:art] && ![art isDescendantOfView:v])) rememberHiddenView(cell, v);
        for (UIImageView *v in parts.images)
            if ((!art || (![v isDescendantOfView:art] && ![art isDescendantOfView:v])) && smallAvatar(v)) rememberHiddenView(cell, v);
    }
    if (liked && SGHidden(SGRKeyLikedHideChecks)) {
        for (UIView *v in parts.checks) if (!art || ![v isDescendantOfView:art]) rememberHiddenView(cell, v);
    }

    UIView *subtitle = parts.subtitle, *title = parts.title;
    if (hideCovers && coverShift > 0.5) {
        CGFloat dx = rtl ? coverShift : -coverShift;
        UIView *contentParent = title.superview;
        if (contentParent && contentParent != row && (!subtitle || [subtitle isDescendantOfView:contentParent]) &&
            (!art || ![art isDescendantOfView:contentParent])) {
            shiftViewHorizontally(cell, contentParent, dx);
        } else {
            shiftViewHorizontally(cell, title, dx);
            shiftViewHorizontally(cell, subtitle, dx);
        }
    }
    UIView *menu = parts.menu;
    if (menu) SGRRowPlaceMore(row, title);
    BOOL menuShown = menu && SGRVisibleThroughRow(menu, row);
    CGFloat end = row.bounds.size.width - SGRSideMargin;
    if (menuShown) end = leadingEdge(menu, row, rtl) - SGRGrid;
    BOOL holds = !leadingStar && marked && menuShown && !showsSpotifySaved(parts);
    if (holds) end = placeSavedMark(parts, rtl) - SGRGrid;
    else showSavedMark(row, NO);
    if (!art) leading = SGRSideMargin;
    UILabel *main = CGAffineTransformIsIdentity(parts.main.transform) ? parts.main : nil;
    UILabel *detail = CGAffineTransformIsIdentity(parts.detail.transform) ? parts.detail : nil;
    applyLikedRowSubtitle(cell, row, detail, liked);
    if (detail && ![detail.textColor isEqual:SGRPageSecondary()]) detail.textColor = SGRPageSecondary();
    parts.textLeading = leading;
    parts.textEnd = end;
    UILabel *labels[] = {main, detail};
    for (NSUInteger i = 0; i < sizeof(labels) / sizeof(*labels); i++) {
        UILabel *label = labels[i];
        if (!label) continue;
        if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail)
            label.lineBreakMode = NSLineBreakByTruncatingTail;
        fitLine(cell, parts, label);
        if (!holds) continue;
        if (!sg_markedLines) sg_markedLines = [NSMapTable weakToWeakObjectsMapTable];
        [sg_markedLines setObject:cell forKey:label.superview];
    }
    parts.holdsText = holds;

    if (!SGRFocus()) applyHairline(cell, row, leading, rtl);
    return YES;
}

static void forgetRowParts(UIView *cell) {
    SGRForgetLeadingStar(cell, &kLeadingStar);
    SGRPlaylistRowParts *parts = objc_getAssociatedObject(cell, &kPartsKey);
    if (SGCurrentVisualMode() && parts.art) SGRModeRemoveReflection(parts.art);
    restoreLikedSubtitle(parts.detail);
    if (parts.row) showSavedMark(parts.row, NO);
    objc_setAssociatedObject(cell, &kPartsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &kRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void updateBars(UIView *cell, SGRPlaylistRowParts *parts) {
    static char barsKey;
    UIView *row = parts.title ? parts.row : nil;
    BOOL liked = SGRPlaylistPageIsLiked(cell);
    BOOL hideCovers = liked ? SGHidden(SGRKeyLikedHideRowCovers) : SGHidden(SGRKeyPlaylistHideRowCovers);
    if ([SGRExtraCovers() watch:cell]) {
        UIView *art = hideCovers || !row ? nil : parts.art;
        [SGRExtraCovers() trackRow:cell artwork:art track:nil valid:nil];
    }
    if (!row) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    SGRWatchBarsRow(cell, SGRBarsPlaylist);
    UIView *wrapper = parts.indicator;
    UIView *bars = nil;
    if (SGRPlayingBarsEnabled() && !hideCovers) {
        UIView *art = parts.art;
        SGRObserveIndicator(cell, wrapper, row, nil, nil, nil);
        SGRArtworkBars(cell, row, art, wrapper);
        if (SGRHasMountedBars(cell)) bars = SGFindRemembered(row, &barsKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:SGRPlayingBarsView.class];
        });
    } else SGRWithdrawBars(cell);
    SGRFieldStyleTrack(cell, parts.main, wrapper, bars, row, SGRPlaylistResolvedColor(cell));
}

@interface SGRPlaceholderPaint : NSObject
@property(nonatomic, strong) UIColor *original, *applied;
@end
@implementation SGRPlaceholderPaint @end

static char kPlaceholderPaintKey;

// UILabel can draw its background into its contents without setting the layer's background.
static UIColor *placeholderBackground(UIView *view, BOOL *bound) {
    CGColorRef color = view.layer.backgroundColor;
    if (!color && [view isKindOfClass:UILabel.class]) color = view.backgroundColor.CGColor;
    if (!color) return nil;
    UIColor *source = SGRThemeEnabled() ? SGRThemeBackgroundSource(view, color) : nil;
    if (bound) *bound = source != nil;
    return source ?: [UIColor colorWithCGColor:color];
}

static void restorePlaceholder(UIView *cell) {
    NSMapTable<UIView *, SGRPlaceholderPaint *> *paints = objc_getAssociatedObject(cell, &kPlaceholderPaintKey);
    if (!paints) return;
    for (UIView *view in paints) {
        SGRPlaceholderPaint *paint = [paints objectForKey:view];
        if ([placeholderBackground(view, NULL) isEqual:paint.applied]) view.backgroundColor = paint.original;
    }
    objc_setAssociatedObject(cell, &kPlaceholderPaintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void paintPlaceholder(UICollectionViewCell *cell) {
    UIColor *stock = SGRStockHairline(), *themed = stock;
    if (SGRThemeEnabled()) {
        SGRThemePalette *palette = SGRThemeForView ? SGRThemeForView(cell) : SGRThemeForPage(@"detail");
        themed = [palette ?: SGRThemeForPage(nil) pressInkWithAlpha:CGColorGetAlpha(stock.CGColor)];
    }
    NSMapTable<UIView *, SGRPlaceholderPaint *> *paints = objc_getAssociatedObject(cell, &kPlaceholderPaintKey);
    if (!paints) {
        paints = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(cell, &kPlaceholderPaintKey, paints, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGForEachView(cell.contentView, ^(UIView *view) {
        if (view.bounds.size.width >= cell.bounds.size.width) return;
        BOOL bound = NO;
        UIColor *current = placeholderBackground(view, &bound);
        if (!current) return;
        // A bound view maps translucent white to primary ink and restores that white when the theme leaves.
        UIColor *fill = bound ? stock : themed;
        SGRPlaceholderPaint *paint = [paints objectForKey:view];
        if ([current isEqual:paint.applied]) {
            if ([current isEqual:fill]) return;
        } else {
            // Encore uses the same opaque #1F1F1F view background for the artwork and both labels.
            CGFloat r, g, b, a;
            if (![current getRed:&r green:&g blue:&b alpha:&a] || a != 1 ||
                lround(r * 255) != 31 || lround(g * 255) != 31 || lround(b * 255) != 31) return;
            paint = [SGRPlaceholderPaint new];
            paint.original = current;
            [paints setObject:paint forKey:view];
        }
        paint.applied = fill;
        view.backgroundColor = fill;
    });
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    BOOL playlist = SGRPlaylistHeaderOf(cell) != nil;
    if (!playlist) SGRForgetLeadingStar(cell, &kLeadingStar);
    if (playlist && [cell.reuseIdentifier isEqual:@"SPTFreeTierPlaylistPlaceholderCellIdentifier"]) {
        updateBars(cell, nil);
        SGRClearCellPaint(cell);
        SGRPressRow(cell, NO);
        paintPlaceholder(cell);
        return;
    }
    restorePlaceholder(cell);
    if (!playlist) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    if ([cell.superview isKindOfClass:UICollectionView.class]) [sg_playlistLists addObject:(UICollectionView *)cell.superview];
    SGRPlaylistRowParts *parts = rowParts(cell);
    updateBars(cell, isTrackRow(cell, parts) ? parts : nil);
    SGRClearCellPaint(cell);
    // A track row is not the curation row, so only the other cells are searched for its toolbar.
    if (!applyRow(cell, parts)) {
        if (SGRPlaylistPageIsLiked(cell) && SGHidden(SGRKeyLikedHidePills) && isLikedGenrePillsCell(cell)) {
            cell.contentView.hidden = YES;
            cell.clipsToBounds = YES;
            cell.accessibilityElementsHidden = YES;
            objc_setAssociatedObject(cell, &kHiddenPillsCellKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        SGRPlaylistTakeCuration(cell);
        SGRLiftGrays(cell);
    }
}

- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UIView *cell = (UIView *)self;
    UIContentSizeCategory size = cell.traitCollection.preferredContentSizeCategory;
    UIView *extender = extenderContent(cell);
    if (extender && !UIContentSizeCategoryIsAccessibilityCategory(size)) {
        fitExtender(extender);
        if (fabs(attributes.size.height - SGRPlaylistTrackHeight) < 0.5) return attributes;
        UICollectionViewLayoutAttributes *fitted = [attributes copy];
        fitted.size = CGSizeMake(fitted.size.width, SGRPlaylistTrackHeight);
        return fitted;
    }
    UIView *row = SGRListRowIn(cell);
    BOOL footer = row && showsFooter(row);
    BOOL padded = row && SGRSetRowPadding(row, footer ? kMixPadding : SGRTrackArtPadding);
    BOOL offered = !padded && row && !showsNote(row) && !UIContentSizeCategoryIsAccessibilityCategory(size);
    SGRMeasuredRow *measured = objc_getAssociatedObject(cell, &kMeasuredKey);
    if (offered && measured.row == row && fabs(measured.width - attributes.size.width) < 0.5 &&
        fabs(measured.height - attributes.size.height) < 0.5 && [measured.textSize isEqualToString:size] &&
        measured.footer == footer) return attributes;
    UICollectionViewLayoutAttributes *result = %orig;
    BOOL track = row && rowIn(cell);
    footer = row && showsFooter(row);
    BOOL settled = footer ? result.size.height > kArtSide + 2 * kMixPadding + 0.5 : fabs(result.size.height - SGRPlaylistTrackHeight) < 0.5;
    SGRMeasuredRow *now = nil;
    if (track && settled) {
        now = [SGRMeasuredRow new];
        now.row = row;
        now.width = result.size.width;
        now.height = result.size.height;
        now.footer = footer;
        now.textSize = size;
    }
    objc_setAssociatedObject(cell, &kMeasuredKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!track && SGRPlaylistPageIsLiked(cell) && SGHidden(SGRKeyLikedHidePills) && isLikedGenrePillsCell(cell)) {
        result.size = CGSizeMake(result.size.width, 0);
        ((UICollectionViewCell *)self).contentView.hidden = YES;
        ((UIView *)self).clipsToBounds = YES;
        ((UIView *)self).accessibilityElementsHidden = YES;
        objc_setAssociatedObject(cell, &kHiddenPillsCellKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return result;
    }
    if (!sg_hideCuration || track || !SGRFindByIdentifier(cell, SGRPlaylistCurationIdentifier, &kToolbarKey)) return result;
    result.size = CGSizeMake(result.size.width, 0);
    ((UIView *)self).clipsToBounds = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign playlist: curation pills asked for a height, answered 0"); });
    return result;
}

- (void)didMoveToWindow {
    %orig;
    SGRBarsRowMoved((UIView *)self);
}
- (void)prepareForReuse {
    restorePlaceholder((UIView *)self);
    forgetRowParts((UIView *)self);
    objc_setAssociatedObject(self, &kMeasuredKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    restoreRowCustomizations((UIView *)self);
    objc_setAssociatedObject(self, &kMetadataKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    restoreFit((UIView *)self, &kTitleFit);
    restoreFit((UIView *)self, &kSubtitleFit);
    SGRFieldForgetTrack((UIView *)self);
    [SGRExtraCovers() forget:(UIView *)self];
    SGRForgetBarsRow((UIView *)self, SGRBarsPlaylist);
    %orig;
}
%end

// Encore pins a line's label to the four edges of this view, so each pass of it, and narrowing the label asks for one,
// puts the label back at full width.
%hook SPTEncoreLabel
- (void)layoutSubviews {
    %orig;
    UIView *line = (UIView *)self, *cell = [sg_markedLines objectForKey:line];
    if (!cell) return;
    SGRPlaylistRowParts *parts = objc_getAssociatedObject(cell, &kPartsKey);
    if (!parts.holdsText) return;
    if (parts.main.superview == line) fitLine(cell, parts, parts.main);
    else if (parts.detail.superview == line) fitLine(cell, parts, parts.detail);
}
%end

#pragma mark - Spotify's chip row

#import "Redesigned/Kit/SGRRestyle.h"
#import "Core/SGPrefs.h"
#import "Shared/LikedSongs/LikedSearch.h"

static char kFindPull;
static const CGFloat kFindStartTolerance = 8, kFindPullDistance = 80;

@interface SGRFindPull : NSObject
@property(nonatomic, weak) UIScrollView *list;
@property(nonatomic, weak) UIView *field;
@property(nonatomic) CGFloat start, maximumPull;
@property(nonatomic) BOOL armed;
@end

static BOOL findAvailable(UIScrollView *list) {
    UIWindow *window = list.window;
    return window && SGEnabled(SGKeyLikedPullSearch) && !SGFirstView(window, ^BOOL(UIView *view) {
        if ([view.accessibilityIdentifier isEqual:@"PL.SearchViewController.SearchBar"]) return YES;
        return [view conformsToProtocol:@protocol(UITextInput)] &&
            (view.isFirstResponder || [(id<UITextInput>)view markedTextRange] != nil);
    });
}

@implementation SGRFindPull
- (void)pan:(UIPanGestureRecognizer *)pan {
    // FTP moves the list's recognizer onto a plain ancestor so header drags scroll too.
    UIScrollView *list = _list;
    if (pan.state == UIGestureRecognizerStateBegan) {
        CGFloat rest = SGRPlaylistRestingOffset(list);
        _start = list.contentOffset.y;
        _armed = _field && isfinite(rest) && _start <= rest + kFindStartTolerance &&
            _start >= -list.adjustedContentInset.top - kFindStartTolerance && findAvailable(list);
        _start = MIN(_start, rest);
        _maximumPull = 0;
        return;
    }
    if (!_armed) return;
    _maximumPull = MAX(_maximumPull, _start - list.contentOffset.y);
    if (pan.state == UIGestureRecognizerStateChanged) return;
    _armed = NO;
    if (pan.state != UIGestureRecognizerStateEnded || _maximumPull < kFindPullDistance) return;
    UIView *field = _field;
    UIWindow *window = list.window;
    if (!window || field.window != window || !findAvailable(list)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *owner = (id)SGRPlaylistPageOf(list).nextResponder;
        if (self.field != field || list.window != window || field.window != window ||
            ![owner isKindOfClass:UIViewController.class] || owner.presentedViewController ||
            owner.transitionCoordinator || !findAvailable(list)) return;
        // Encore can decline toolbar editing while handing focus to FTPSearchViewController.
        if ([field isKindOfClass:UITextField.class]) {
            if (((UITextField *)field).enabled) [field becomeFirstResponder];
        } else SGRActivate(field);
    });
}
@end

void SGRPlaylistBindFind(UIScrollView *list, UIView *field) {
    if (![list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) return;
    SGRFindPull *pull = objc_getAssociatedObject(list, &kFindPull);
    if (!pull && field) {
        pull = [SGRFindPull new];
        pull.list = list;
        objc_setAssociatedObject(list, &kFindPull, pull, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list.panGestureRecognizer addTarget:pull action:@selector(pan:)];
    }
    if (pull.field != field) {
        pull.armed = NO;
        pull.field = field;
    }
}

@protocol SGRPlaylistHeaderContent <NSObject>
@property(nonatomic, readonly) CGPoint snapOffset;
@end

@protocol SGRPlaylistHeaderMetrics <NSObject>
@property(nonatomic, readonly) id<SGRPlaylistHeaderContent> contentViewController;
@property(nonatomic, readonly) CGFloat minimumHeight;
@end

static id<SGRPlaylistHeaderMetrics> scrollHeader(UIScrollView *list) {
    static char headerKey;
    UIView *header = SGFindRemembered(list.superview, &headerKey, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"PL.Header"];
    });
    return (id)header.nextResponder;
}

%group PlaylistFindSnap
%hook SGRPlaylistScrollController
- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity targetContentOffset:(CGPoint *)target {
    CGFloat proposed = target ? target->y : NAN;
    %orig;
    if (!target || target->y == proposed || ![scroll.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) return;
    // FTP rounds a release inside Find to either end of the accessory. Keep UIKit's
    // projected stop there, leaving overscroll and other delegate adjustments alone.
    id<SGRPlaylistHeaderMetrics> header = scrollHeader(scroll);
    if (![header respondsToSelector:@selector(contentViewController)]) return;
    id<SGRPlaylistHeaderContent> content = header.contentViewController;
    if (![content respondsToSelector:@selector(snapOffset)]) return;
    CGFloat top = -scroll.contentInset.top, rest = content.snapOffset.y;
    if (SGRPlaylistPageIsLiked(scroll) && SGHidden(SGRKeyLikedFindStays) && proposed <= rest && target->y == rest) {
        target->y = top;
        return;
    }
    if (proposed > top && proposed < rest && (target->y == top || target->y == rest)) target->y = proposed;
}
%end
%end

// Spotify 9.2.0 gives the playlists it makes itself (the mixes, the charts) a row of chips over the first track --
// Video, Duplicate, Sort, Select (ListUXPlatformConsumers_DefaultToolbarImpl's DefaultToolbarElement: a view of the
// page's beside the list, placed by its frame, not a cell of the list) -- and holds it under the navigation bar once
// the list has scrolled past it. The redesign has no bar there, so the held row stood over the rows going by under
// it, across their names, with nothing behind it. It goes with the list instead: held, it fades over the first
// kChipFade of scroll past where it was held and takes no touch, and comes back as the list brings its place back.
// Duplicate and Select are nowhere else, so the row itself stays whatever Hide the curation pills says.
static const CGFloat kChipFade = 24;
// FTP places the free toolbar 8pt below content zero, the pinned one 4pt below
// the collapsed header. Its sibling frame may still belong to the previous offset.
static const CGFloat kChipPinInset = 8 - 4;
static char kChipRowKey, kChipFadedKey;

@interface SGRWeakChipRow : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation SGRWeakChipRow
@end

static void followChipRow(UIScrollView *list) {
    UIView *superview = list.superview;
    if (!superview) return;
    SGRWeakChipRow *cached = objc_getAssociatedObject(list, &kChipRowKey);
    UIView *row = cached.view;
    if (!row || row.superview != superview) {
        row = nil;
        for (UIView *sibling in superview.subviews) {
            if (SGClassNamed(sibling.class, @"DefaultToolbarElement")) { row = sibling; break; }
        }
        if (row) {
            if (!cached) {
                cached = [SGRWeakChipRow new];
                objc_setAssociatedObject(list, &kChipRowKey, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            cached.view = row;
        } else if (cached) {
            objc_setAssociatedObject(list, &kChipRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!row) return;
    id<SGRPlaylistHeaderMetrics> header = scrollHeader(list);
    if (![header respondsToSelector:@selector(minimumHeight)]) return;
    CGFloat past = list.contentOffset.y + header.minimumHeight - kChipPinInset;
    CGFloat alpha = past <= 0 ? 1 : MAX(0, 1 - past / kChipFade);
    // Spotify's own alpha is left alone until the row has been faded here.
    BOOL faded = objc_getAssociatedObject(row, &kChipFadedKey) != nil;
    if (alpha >= 1 && !faded) return;
    if (row.alpha != alpha) row.alpha = alpha;
    row.userInteractionEnabled = alpha >= 1;
    row.accessibilityElementsHidden = alpha <= 0;
    if (faded != (alpha < 1)) objc_setAssociatedObject(row, &kChipFadedKey, alpha < 1 ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Both playlist list classes report dragging, deceleration and programmatic
// scrolling here, regardless of which content-offset setter UIKit uses.
%group PlaylistChips
%hook SGRPlaylistCollectionDelegate
- (void)scrollViewDidScroll:(UIScrollView *)list {
    %orig;
    if ([list.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier]) followChipRow(list);
}
%end
%end

static void installChipRow(void) {
    Class controller = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController");
    if ([controller instancesRespondToSelector:@selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:)]) {
        %init(PlaylistFindSnap, SGRPlaylistScrollController = controller);
    }
    Class delegate = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPCollectionViewDelegate");
    if ([delegate instancesRespondToSelector:@selector(scrollViewDidScroll:)]) {
        %init(PlaylistChips, SGRPlaylistCollectionDelegate = delegate);
    }
}

// The rows of the songs liked by one artist are another cell (a UITableView's, Track.Row painted the base surface)
// with the same row kit in it, so they get the playlist's row: no paint, rounded artwork, the hairline.
%hook SPTEncoreSwipeableTableViewCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (!sgr_playlistRoot || !SGIsInside(cell, sgr_playlistRoot)) { SGRFieldForgetTrack(cell); SGRForgetBarsRow(cell, SGRBarsPlaylist); return; }
    SGRPlaylistRowParts *parts = rowParts(cell);
    updateBars(cell, [parts.row.accessibilityIdentifier isEqual:@"Track.Row"] ? parts : nil);
    SGRClearCellPaint(cell);
    applyRow(cell, parts);
}
- (void)didMoveToWindow {
    %orig;
    SGRBarsRowMoved((UIView *)self);
}
- (void)prepareForReuse {
    forgetRowParts((UIView *)self);
    restoreRowCustomizations((UIView *)self);
    objc_setAssociatedObject(self, &kMetadataKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    restoreFit((UIView *)self, &kTitleFit);
    restoreFit((UIView *)self, &kSubtitleFit);
    SGRFieldForgetTrack((UIView *)self);
    [SGRExtraCovers() forget:(UIView *)self];
    SGRForgetBarsRow((UIView *)self, SGRBarsPlaylist);
    %orig;
}
%end

%group SGRMixChip
%hook MixingTransitionCustomButton
- (void)layoutSubviews {
    %orig;
    UIView *chip = (UIView *)self;
    CGSize size = chip.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    SGRHoldClear(chip);
    if (chip.backgroundColor) chip.backgroundColor = nil;
    if (chip.layer.cornerRadius != size.height / 2) chip.layer.cornerRadius = size.height / 2;
    chip.layer.cornerCurve = kCACornerCurveContinuous;
    SGRGlassCapsuleInside(chip, &kChipKey, size, NO);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_hideCuration = SGEnabled(SGRKeyPlaylistHideCuration);
    sg_playlistLists = [NSHashTable weakObjectsHashTable];
    __block NSUInteger lastMask = playlistRowPrefsMask();
    SGObservePrefs(^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NSUInteger mask = playlistRowPrefsMask();
            if (mask == lastMask) return;
            lastMask = mask;
            for (UICollectionView *list in sg_playlistLists.allObjects) {
                for (UICollectionViewCell *cell in list.visibleCells) {
                    restoreRowCustomizations(cell);
                    [cell setNeedsLayout];
                }
                [list.collectionViewLayout invalidateLayout];
            }
        });
    });
    if (SGBelowiOS26() || SGHidden(SGRKeyPlaylistGlassChips)) {
        Class chip = NSClassFromString(@"_TtC25PlaylistMixing_ElementKit28MixingTransitionCustomButton") ?: NSClassFromString(@"PlaylistMixing_ElementKit.MixingTransitionCustomButton");
        if (chip) %init(SGRMixChip, MixingTransitionCustomButton = chip);
    }
    installChipRow();
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell", @"SPTEncoreSwipeableTableViewCell", @"SPTEncoreLabel"]);
}
