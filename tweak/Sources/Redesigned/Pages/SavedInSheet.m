#import "SavedInSheet.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"

extern void SGRPlainCheckRefreshButton(UIButton *button);

static NSString *const kHeaderIdentifier = @"Components.UI.SavedInHeaderAddToPlaylist";
static NSString *const kNewPlaylistRowIdentifier = @"NewPlaylist.Row.AddToPlaylist";
static NSString *const kArtworkIdentifier = @"Encore.ImageView";
static NSString *const kTableIdentifier = @"AddToPlaylistTableView";
static NSString *const kTopNewPlaylistIdentifier = @"AddToPlaylist.TopBar.NewPlaylistButton";
static NSString *const kDoneButtonIdentifier = @"done-button";

// Spotify's icon box for a folder and New playlist is 48 pt; SGRRadiusThumb is the radius up to 64.
static const CGFloat kBoxSmallestSide = 40, kThumbLargestSide = 64;
// The "Default" line is set smaller than the title under it; Spotify's title and subtitle differ by less.
static const CGFloat kEyebrowShare = 0.85;
static const CGFloat kShownAlpha = 0.01;
// Spotify's divider is a line at most this many points thick, across at least this share of the list.
static const CGFloat kDividerThickest = 2, kDividerShare = 0.5;
// Spotify wraps the container in dark translucent washes (#1F1F1F@0.35) spanning the sheet width.
static const CGFloat kWashWidthShare = 0.85, kWashMaxWhite = 48.0 / 255.0;

static char kRowKey, kArtKey, kHeaderKey, kNewRowKey, kRowLineKey, kDividerKey, kDividerLineKey;
static char kAddButtonKey, kCurationButtonKey, kCurationIconKey, kAddBoxKey, kMainViewKey, kListKey;
static char kDoneHostKey, kDoneButtonKey, kLabelStyleKey, kLabelObservedKey;

@interface SGRSavedInLabelStyle : NSObject
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *ink;
@end
@implementation SGRSavedInLabelStyle @end

typedef struct {
    UIColor *primary, *secondary, *accent, *hairline;
} SGRSavedInInk;

// The sheet's palette when a theme paints it (a dark panel for sheets), else the redesign's tokens.
static SGRSavedInInk inkFor(UIView *view) {
    id<SGPageTheme> palette = SGRThemeForView ? SGRThemeForView(view) : nil;
    return (SGRSavedInInk){palette.primary ?: SGRPrimary(), palette.secondary ?: SGRSecondary(),
                           palette.accent ?: SGRAccent(), palette.hairline ?: SGRHairline()};
}

static Class atpMainViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    return cls;
}

static Class atpTableViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    return cls;
}

static Class atpDoneViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPDoneButtonView");
    return cls;
}

static NSSet<NSString *> *rowIdentifiers(void) {
    static NSSet<NSString *> *rows;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rows = [NSSet setWithObjects:@"Playlist.Row.AddToPlaylist", @"Folder.Row.AddToPlaylist", kNewPlaylistRowIdentifier,
                                     @"YourLibrary.Row.AddToPlaylist", nil];
    });
    return rows;
}

// Capped at the default text size: Spotify gives every row and the header a fixed height.
static UIFont *cappedFont(UIFontTextStyle style, UIFontWeight weight) {
    return SGCategoryCappedFont(style, weight, UIContentSizeCategoryLarge);
}

static CGFloat hairlineThickness(UIView *view) {
    return 1 / MAX(view.traitCollection.displayScale, 1);
}

static CGFloat effectivePointSize(UILabel *label) {
    if (label.attributedText.length) {
        UIFont *font = [label.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        if (font) return font.pointSize;
    }
    return label.font.pointSize;
}

// A label in sight under `root`, not one of a control's (the header's buttons, a row's saved mark).
static BOOL shownLabel(UIView *view, UIView *root) {
    if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha < kShownAlpha) return NO;
    UILabel *label = (UILabel *)view;
    if (!label.text.length && !label.attributedText.length) return NO;
    for (UIView *v = view.superview; v && v != root; v = v.superview)
        if (v.hidden || [v isKindOfClass:UIControl.class]) return NO;
    return YES;
}

static BOOL sg_dressingLabel = NO;

static BOOL isDarkSheetWash(UIColor *bg) {
    if (!bg) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([bg getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b));
        return a > 0 && hi <= kWashMaxWhite && (hi - lo) <= 0.04;
    }
    CGFloat w = 1;
    return [bg getWhite:&w alpha:&a] && a > 0 && w <= kWashMaxWhite;
}

static void applyLabelStyle(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink || sg_dressingLabel) return;
    sg_dressingLabel = YES;
    BOOL fontChanged = ![label.font isEqual:font];
    NSAttributedString *attributed = label.attributedText;
    if (attributed.length) {
        __block BOOL differs = NO;
        __block BOOL attrFontChanged = NO;
        NSRange full = NSMakeRange(0, attributed.length);
        [attributed enumerateAttributesInRange:full options:0 usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attrs, NSRange range, BOOL *stop) {
            UIFont *runFont = attrs[NSFontAttributeName];
            UIColor *runColor = attrs[NSForegroundColorAttributeName];
            if (![runFont isEqual:font]) {
                differs = YES;
                attrFontChanged = YES;
            }
            if (![runColor isEqual:ink]) differs = YES;
            if (differs && attrFontChanged) *stop = YES;
        }];
        if (differs) {
            NSMutableAttributedString *mapped = [attributed mutableCopy];
            [mapped addAttribute:NSFontAttributeName value:font range:full];
            [mapped addAttribute:NSForegroundColorAttributeName value:ink range:full];
            label.attributedText = mapped;
        }
        if (attrFontChanged) fontChanged = YES;
    }
    if (![label.font isEqual:font]) label.font = font;
    if (![label.textColor isEqual:ink]) label.textColor = ink;
    if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail) label.lineBreakMode = NSLineBreakByTruncatingTail;
    if (fontChanged) {
        [label invalidateIntrinsicContentSize];
        UIView *parent = label.superview;
        [parent invalidateIntrinsicContentSize];
        if (parent && SGClassIs(parent.class, @"SPTEncoreLabel")) [parent.superview invalidateIntrinsicContentSize];
    }
    sg_dressingLabel = NO;
}

// Updates both plain and attributedText (SPTEncoreLabel paints Encore.Label-internal through attributedText) and
// re-applies if SPTEncoreLabel writes new text after our layout pass.
static void dress(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink) return;
    SGRSavedInLabelStyle *style = objc_getAssociatedObject(label, &kLabelStyleKey);
    if (!style) {
        style = [SGRSavedInLabelStyle new];
        objc_setAssociatedObject(label, &kLabelStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    style.font = font;
    style.ink = ink;
    applyLabelStyle(label, font, ink);
    if (!objc_getAssociatedObject(label, &kLabelObservedKey)) {
        objc_setAssociatedObject(label, &kLabelObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveText(label, ^(UILabel *updated) {
            SGRSavedInLabelStyle *kept = objc_getAssociatedObject(updated, &kLabelStyleKey);
            if (kept) applyLabelStyle(updated, kept.font, kept.ink);
        });
    }
}

static UILabel *firstButtonLabel(UIView *button) {
    return (UILabel *)SGFirstView(button, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return NO;
        UILabel *l = (UILabel *)v;
        return l.text.length > 0 || l.attributedText.length > 0;
    });
}

static UIColor *contrastInkFor(UIColor *fill) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![fill getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([fill getWhite:&w alpha:&a]) r = g = b = w;
    }
    CGFloat luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luminance > 0.5 ? UIColor.blackColor : UIColor.whiteColor;
}

static void tintEncoreIcon(UIView *icon, UIColor *ink) {
    if (!icon || !ink) return;
    if (![icon.tintColor isEqual:ink]) icon.tintColor = ink;
    SEL setFg = @selector(setForegroundColor:);
    if ([icon respondsToSelector:setFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setFg, ink);
    SEL setActiveFg = @selector(setActiveForegroundColor:);
    if ([icon respondsToSelector:setActiveFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setActiveFg, ink);
}

static UIView *artworkIn(UIView *row) {
    Class icon = objc_getClass("SPTEncoreIconView");
    return SGFindRemembered(row, &kArtKey, ^BOOL(UIView *v) {
        if (v.hidden || v.alpha < kShownAlpha) return NO;
        if ([v.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) return YES;
        CGSize side = v.bounds.size;
        return icon && [v isMemberOfClass:UIView.class] && side.width == side.height && side.width >= kBoxSmallestSide &&
               side.width <= kThumbLargestSide && SGRChildOfClass(v, icon);
    });
}

static void applyThumbCorner(UIView *view) {
    if (!view) return;
    CALayer *layer = view.layer;
    if (layer.cornerRadius != SGRRadiusThumb) layer.cornerRadius = SGRRadiusThumb;
    if (![layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) layer.cornerCurve = kCACornerCurveContinuous;
    if (!view.clipsToBounds) view.clipsToBounds = YES;
}

static void roundArtwork(UIView *art) {
    if (!art) return;
    applyThumbCorner(art);
    if ([art.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) {
        for (UIView *child in art.subviews) {
            if ([child isKindOfClass:UIImageView.class]) applyThumbCorner(child);
        }
    }
}

static void styleNewPlaylistTile(UIView *row) {
    Class icon = objc_getClass("SPTEncoreIconView");
    if (!row || !icon) return;
    BOOL legacy = SGBelowiOS26();
    SGForEachView(row, ^(UIView *box) {
        if (![box isMemberOfClass:UIView.class] || !CGSizeEqualToSize(box.bounds.size, CGSizeMake(48, 48)) ||
            !SGRChildOfClass(box, icon)) return;
        if (box.backgroundColor && ![box.backgroundColor isEqual:UIColor.clearColor]) box.backgroundColor = UIColor.clearColor;
        if (box.opaque) box.opaque = NO;
        applyThumbCorner(box);
        if (legacy) SGRGlassFlatBox(box, NO);
        else SGRGlassAddBox(box, &kAddBoxKey, SGRRadiusThumb);
    });
}

static void refreshIndicator(UIView *row) {
    UIView *add = SGRFindByIdentifier(row, @"Components.UI.AddToButton", &kAddButtonKey);
    if ([add isKindOfClass:UIButton.class]) {
        SGRPlainCheckRefreshButton((UIButton *)add);
    } else if (add) {
        [add setNeedsLayout];
        [add layoutIfNeeded];
    }
    UIView *curation = SGRFindByIdentifier(row, @"Components.UI.CurationButton", &kCurationButtonKey);
    if (curation) {
        Class iconClass = objc_getClass("SPTEncoreIconView");
        UIView *icon = iconClass ? SGFindRemembered(curation, &kCurationIconKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:iconClass];
        }) : nil;
        if (icon) {
            [icon setNeedsLayout];
            [icon layoutIfNeeded];
        }
    }
}

// The row's title, for the hairline to start at.
static UILabel *styleRow(UIView *row, SGRSavedInInk ink) {
    roundArtwork(artworkIn(row));
    if ([row.accessibilityIdentifier isEqualToString:kNewPlaylistRowIdentifier]) styleNewPlaylistTile(row);
    refreshIndicator(row);
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(row, ^(UIView *v) { if (shownLabel(v, row)) [labels addObject:(UILabel *)v]; });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat top = CGRectGetMinY([a convertRect:a.bounds toView:row]), other = CGRectGetMinY([b convertRect:b.bounds toView:row]);
        return top < other ? NSOrderedAscending : top > other ? NSOrderedDescending : NSOrderedSame;
    }];
    UILabel *eyebrow = nil, *title = labels.firstObject, *subtitle = nil;
    if (labels.count >= 3) {
        eyebrow = labels[0];
        title = labels[1];
        subtitle = labels[2];
    } else if (labels.count == 2) {
        if (effectivePointSize(labels[0]) < effectivePointSize(labels[1]) * kEyebrowShare) {
            eyebrow = labels[0];
            title = labels[1];
        } else subtitle = labels[1];
    }
    dress(eyebrow, cappedFont(UIFontTextStyleCaption1, UIFontWeightSemibold), ink.secondary);
    dress(title, cappedFont(UIFontTextStyleBody, UIFontWeightRegular), ink.primary);
    dress(subtitle, cappedFont(UIFontTextStyleFootnote, UIFontWeightRegular), ink.secondary);
    return title;
}

// CGRectNull hides the line.
static void placeLine(UIView *host, const void *key, CGRect frame, UIColor *ink) {
    CALayer *line = objc_getAssociatedObject(host, key);
    BOOL shown = !CGRectIsEmpty(frame);
    if (!line && !shown) return;
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(host, key, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (line.superlayer != host.layer) [host.layer addSublayer:line];
    if (line.hidden == shown) line.hidden = !shown;
    if (shown) {
        if (!CGRectEqualToRect(line.frame, frame)) line.frame = frame;
        if (!CGColorEqualToColor(line.backgroundColor, ink.CGColor)) line.backgroundColor = ink.CGColor;
    }
    [CATransaction commit];
}

// From the title's leading edge to the trailing margin, mirrored right to left.
static CGRect rowLineFrame(UITableViewCell *cell, UILabel *title, CGFloat thickness) {
    if (!title) return CGRectNull;
    CGRect text = [title convertRect:title.bounds toView:cell];
    BOOL rtl = SGRRightToLeft(cell);
    CGFloat start = rtl ? SGRSideMargin : CGRectGetMinX(text);
    CGFloat end = rtl ? CGRectGetMaxX(text) : cell.bounds.size.width - SGRSideMargin;
    if (end <= start) return CGRectNull;
    return CGRectMake(start, cell.bounds.size.height - thickness, end - start, thickness);
}

// Spotify's full-width line between the sections gives way to a hairline across the margins. The search bar's header
// holds controls and is left alone.
static void styleDividers(UITableView *list, SGRSavedInInk ink, CGFloat thickness) {
    CGFloat width = list.bounds.size.width;
    for (UIView *header in list.subviews) {
        if ([header isKindOfClass:UITableViewCell.class]) continue;
        [header layoutIfNeeded];
        BOOL controls = SGFirstView(header, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; }) != nil;
        UIView *line = controls ? nil : SGFindRemembered(header, &kDividerKey, ^BOOL(UIView *v) {
            CGSize size = v.bounds.size;
            return v != header && !v.subviews.count && size.height > 0 && size.height <= kDividerThickest &&
                   size.width >= width * kDividerShare && v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > 0;
        });
        CGRect frame = CGRectNull;
        if (line) {
            SGRVanish(line);
            CGFloat y = CGRectGetMidY([line convertRect:line.bounds toView:header]) - thickness / 2;
            frame = CGRectMake(SGRSideMargin, y, MAX(0, header.bounds.size.width - 2 * SGRSideMargin), thickness);
        }
        placeLine(header, &kDividerLineKey, frame, ink.hairline);
    }
}

static void styleCellInList(UITableViewCell *cell, UITableView *list, SGRSavedInInk ink, CGFloat thickness) {
    SGRClearCellPaint(cell);
    NSSet<NSString *> *rows = rowIdentifiers();
    UIView *row = SGFindRemembered(cell, &kRowKey, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        return identifier && [rows containsObject:identifier];
    });
    UILabel *title = row ? styleRow(row, ink) : nil;
    NSIndexPath *path = [list indexPathForCell:cell];
    BOOL between = path && path.row + 1 < [list numberOfRowsInSection:path.section];
    placeLine(cell, &kRowLineKey, between ? rowLineFrame(cell, title, thickness) : CGRectNull, ink.hairline);
}

static void clearSheetWashes(UIView *view, UIView *stopAt, CGFloat sheetWidth) {
    if (!view || view == stopAt || sheetWidth <= 0 || SGIsGlassSurface(view) ||
        SGClassIs(view.class, @"SGRSurfacePlate") || [view isKindOfClass:UIControl.class] || SGKeepsColor(view)) return;
    if (view.bounds.size.width >= sheetWidth * kWashWidthShare && isDarkSheetWash(view.backgroundColor)) {
        view.backgroundColor = UIColor.clearColor;
        view.opaque = NO;
    }
    for (UIView *child in view.subviews) clearSheetWashes(child, stopAt, sheetWidth);
}

static void styleTopBar(UIView *container, UIView *mainView, SGRSavedInInk ink) {
    CGFloat mid = CGRectGetWidth(container.bounds) * 0.5;
    BOOL rtl = SGRRightToLeft(container);
    UIFont *newPlaylistFont = cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold);
    UIFont *cancelFont = cappedFont(UIFontTextStyleBody, UIFontWeightRegular);
    UIFont *doneFont = cappedFont(UIFontTextStyleBody, UIFontWeightSemibold);
    for (UIView *child in container.subviews) {
        if (child == mainView || (mainView && [child isDescendantOfView:mainView])) continue;
        SGForEachView(child, ^(UIView *v) {
            if (![v isKindOfClass:UIControl.class]) return;
            NSString *identifier = v.accessibilityIdentifier;
            UILabel *label = firstButtonLabel(v);
            if (!label) return;
            if ([identifier isEqualToString:kTopNewPlaylistIdentifier]) {
                dress(label, newPlaylistFont, ink.accent);
                if (![v.tintColor isEqual:ink.accent]) v.tintColor = ink.accent;
            } else if ([identifier isEqualToString:@"Encore.Button.Tertiary"] || SGClassEndsWith(v.class, @"8Tertiary")) {
                CGFloat centerX = CGRectGetMidX([v convertRect:v.bounds toView:container]);
                BOOL leading = rtl ? centerX >= mid : centerX < mid;
                dress(label, leading ? cancelFont : doneFont, leading ? ink.primary : ink.accent);
            }
        });
    }
}

static void styleDoneButtonView(UIView *sheet, SGRSavedInInk ink) {
    Class doneCls = atpDoneViewClass();
    UIView *doneHost = SGFindRemembered(sheet, &kDoneHostKey, ^BOOL(UIView *v) {
        return (doneCls && [v isKindOfClass:doneCls]) || SGClassEndsWith(v.class, @"ATPDoneButtonView");
    });
    if (doneHost) {
        if (doneHost.backgroundColor && ![doneHost.backgroundColor isEqual:UIColor.clearColor]) doneHost.backgroundColor = UIColor.clearColor;
        if (doneHost.opaque) doneHost.opaque = NO;
        if ([doneHost.layer isKindOfClass:CAGradientLayer.class]) {
            CAGradientLayer *gradient = (CAGradientLayer *)doneHost.layer;
            if (gradient.colors.count) gradient.colors = nil;
        }
        for (CALayer *layer in doneHost.layer.sublayers) {
            if ([layer isKindOfClass:CAGradientLayer.class] && !layer.hidden) layer.hidden = YES;
        }
        for (UIView *sub in doneHost.subviews) {
            if ([sub isKindOfClass:UIControl.class]) continue;
            if ([sub.layer isKindOfClass:CAGradientLayer.class] || SGClassNamed(sub.class, @"Gradient")) {
                if (!sub.hidden) sub.hidden = YES;
            }
        }
    }
    UIView *done = SGRFindByIdentifier(doneHost ?: sheet, kDoneButtonIdentifier, &kDoneButtonKey);
    if (!done) return;
    CGFloat height = CGRectGetHeight(done.bounds);
    if (height > 0) {
        CGFloat radius = height / 2;
        if (done.layer.cornerRadius != radius) done.layer.cornerRadius = radius;
        if (![done.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) done.layer.cornerCurve = kCACornerCurveContinuous;
        if (!done.clipsToBounds) done.clipsToBounds = YES;
    }
    if (![done.backgroundColor isEqual:ink.accent]) done.backgroundColor = ink.accent;
    for (UIView *sub in done.subviews) {
        if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class] ||
            [sub isKindOfClass:UIStackView.class] || SGIsGlassSurface(sub)) continue;
        if (sub.backgroundColor && CGColorGetAlpha(sub.backgroundColor.CGColor) > 0 &&
            fabs(CGRectGetWidth(sub.bounds) - CGRectGetWidth(done.bounds)) <= 2) {
            sub.backgroundColor = UIColor.clearColor;
            sub.opaque = NO;
        }
    }
    UILabel *label = firstButtonLabel(done);
    dress(label, cappedFont(UIFontTextStyleBody, UIFontWeightSemibold), contrastInkFor(ink.accent));
}

void SGRSavedInStyleContainer(UIView *container) {
    if (!container.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"container")) SGLog(@"redesign saved in: styling container %@", NSStringFromClass(container.class));
    Class mainCls = atpMainViewClass();
    UIView *mainView = SGFindRemembered(container, &kMainViewKey, ^BOOL(UIView *v) {
        return (mainCls && [v isKindOfClass:mainCls]) || SGClassEndsWith(v.class, @"ATPMainView");
    });
    UIView *sheet = SGRSheetAround(container);
    UIView *surfaceRoot = sheet ?: container;
    CGFloat width = CGRectGetWidth(surfaceRoot.bounds);
    clearSheetWashes(surfaceRoot, mainView, width);
    if (SGBelowiOS26()) {
        if (sheet) SGRSheetPaneSurface(sheet);
        else if (width > 0) SGRSurfaceIn(container, container.layer.cornerRadius ?: 28);
    } else {
        SGRThemePalette *palette = SGRThemeForView ? SGRThemeForView(container) : nil;
        BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
        if (palette) {
            UIColor *fill = [palette respondsToSelector:@selector(glass)] ? palette.glass : nil;
            if (!fill && [palette respondsToSelector:@selector(card)]) fill = palette.card;
            if (fill) {
                UIColor *target = solid ? fill : [fill colorWithAlphaComponent:0.92];
                if (![container.backgroundColor isEqual:target]) container.backgroundColor = target;
            }
            if ([palette respondsToSelector:@selector(style)] && container.overrideUserInterfaceStyle != palette.style)
                container.overrideUserInterfaceStyle = palette.style;
        } else if (solid) {
            UIColor *target = [UIColor colorWithWhite:0.12 alpha:1];
            if (![container.backgroundColor isEqual:target]) container.backgroundColor = target;
        }
    }
    SGRSavedInInk ink = inkFor(container);
    styleTopBar(container, mainView, ink);
    if (mainView) SGRSavedInStyleSheet(mainView);
}

void SGRSavedInStyleSheet(UIView *sheet) {
    if (!sheet.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"sheet")) SGLog(@"redesign saved in: styling sheet %@", NSStringFromClass(sheet.class));
    if (isDarkSheetWash(sheet.backgroundColor)) {
        sheet.backgroundColor = UIColor.clearColor;
        sheet.opaque = NO;
    }
    SGRSavedInInk ink = inkFor(sheet);
    UIView *header = SGRFindByIdentifier(sheet, kHeaderIdentifier, &kHeaderKey);
    UILabel *title = (UILabel *)SGFirstView(header, ^BOOL(UIView *v) { return shownLabel(v, header); });
    dress(title, cappedFont(UIFontTextStyleTitle3, UIFontWeightBold), ink.primary);
    static char newPlaylistKey, manageKey;
    UIView *newPlaylist = SGRFindByIdentifier(sheet, @"SavedInHeaderAddToPlaylist.NewPlaylistButton", &newPlaylistKey);
    dress(firstButtonLabel(newPlaylist), cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold), ink.accent);
    UIView *manage = SGRFindByIdentifier(sheet, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton", &manageKey);
    if (manage) {
        dress(firstButtonLabel(manage), cappedFont(UIFontTextStyleSubheadline, UIFontWeightMedium), ink.secondary);
        if (![manage.tintColor isEqual:ink.secondary]) manage.tintColor = ink.secondary;
        Class iconClass = objc_getClass("SPTEncoreIconView");
        if (iconClass) {
            SGForEachView(manage, ^(UIView *v) {
                if ([v isKindOfClass:iconClass]) tintEncoreIcon(v, ink.secondary);
            });
        }
    }
    styleDoneButtonView(sheet, ink);
    UIView *row = SGRFindByIdentifier(sheet, kNewPlaylistRowIdentifier, &kNewRowKey);
    if (row) styleRow(row, ink);
    UIView *table = SGRFindByIdentifier(sheet, kTableIdentifier, &kListKey) ?: SGTableIn(sheet, 4);
    if ([table isKindOfClass:UITableView.class]) SGRSavedInStyleList((UITableView *)table);
}

void SGRSavedInStyleList(UITableView *list) {
    if (!list.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"list")) SGLog(@"redesign saved in: styling list %@ (%lu visible cells)", NSStringFromClass(list.class), (unsigned long)list.visibleCells.count);
    if (isDarkSheetWash(list.backgroundColor)) {
        list.backgroundColor = UIColor.clearColor;
        list.opaque = NO;
    }
    SGRSavedInInk ink = inkFor(list);
    CGFloat thickness = hairlineThickness(list);
    for (UITableViewCell *cell in list.visibleCells) {
        [cell layoutIfNeeded];
        styleCellInList(cell, list, ink, thickness);
    }
    styleDividers(list, ink, thickness);
}

void SGRSavedInStyleCell(UITableViewCell *cell) {
    if (!cell.window) return;
    Class tableCls = atpTableViewClass();
    UITableView *list = nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UITableView.class]) {
            if ([v.accessibilityIdentifier isEqualToString:kTableIdentifier] ||
                (tableCls && [v isKindOfClass:tableCls]) || SGClassEndsWith(v.class, @"ATPTableView")) {
                list = (UITableView *)v;
            }
            break;
        }
    }
    if (!list) return;
    styleCellInList(cell, list, inkFor(list), hairlineThickness(list));
}
