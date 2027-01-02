#import "Core/SGCore.h"
#import "Shared/LikedSongs/LikedMarks.h"
#import "Shared/Player/TrackArtists.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "LocalReleaseStore.h"
#import "LocalFiles.h"

static char bindingKey;

@interface SGLocalPlaylistBinding : NSObject
@property (nonatomic, weak) UIView *cell;
@property (nonatomic, weak) UILabel *title, *subtitle;
@property (nonatomic, copy) NSAttributedString *originalTitle, *originalSubtitle;
@property (nonatomic, copy) NSString *uri, *shownTitle, *shownSubtitle, *path;
@property (nonatomic, strong) UIImageView *overlay;
@end

static void clearBinding(UIView *cell) {
    SGLocalPlaylistBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (!binding) return;
    if (binding.originalTitle && [binding.title.text isEqual:binding.shownTitle]) binding.title.attributedText = binding.originalTitle;
    if (binding.originalSubtitle && [binding.subtitle.text isEqual:binding.shownSubtitle]) binding.subtitle.attributedText = binding.originalSubtitle;
    [binding.overlay removeFromSuperview];
    objc_setAssociatedObject(cell, &bindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@implementation SGLocalPlaylistBinding
- (void)changed:(NSNotification *)note {
    if (!note.object || [note.object isEqual:self.uri]) {
        UIView *cell = self.cell;
        clearBinding(cell);
        [cell setNeedsLayout];
    }
}
@end

static UILabel *labelIn(UIView *view) {
    return (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UILabel.class]; });
}

static void applyLocalRow(UIView *cell, BOOL artist) {
    if (!cell.window) return;
    UIScrollView *list = (id)cell.superview;
    while (list && ![list isKindOfClass:UIScrollView.class]) list = (id)list.superview;
    BOOL supported = artist ? [list isKindOfClass:UITableView.class] && [list.accessibilityIdentifier isEqual:@"CollectionArtistView.tableView"] :
        [list isKindOfClass:UICollectionView.class] && [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"];
    NSString *uri = supported ? SGListRowURI(list, cell, NULL) : nil;
    SGLocalPlaylistBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (binding && ![binding.uri isEqual:uri]) { clearBinding(cell); binding = nil; }
    if (!SGLocalFileIs(uri)) return;
    static char titleKey, subtitleKey, imageKey;
    UILabel *title = labelIn(SGFindIdentifier(cell, @"Track.Row.Content.Title", &titleKey));
    UILabel *subtitle = labelIn(SGFindIdentifier(cell, @"Track.Row.Content.Subtitle", &subtitleKey));
    UIView *art = SGFindIdentifier(cell, @"Encore.ImageView", &imageKey);
    if (binding && (binding.title != title || binding.subtitle != subtitle ||
        (binding.overlay && binding.overlay.superview != art))) { clearBinding(cell); binding = nil; }
    if (!binding) {
        NSDictionary *meta = SGLocalTrackMetadata(nil, uri, YES);
        if (!meta.count) return;
        binding = [SGLocalPlaylistBinding new];
        binding.cell = cell;
        binding.uri = uri;
        binding.title = title;
        binding.subtitle = subtitle;
        binding.shownTitle = meta[@"title"] ?: title.text;
        if ([meta[@"is_explicit"] isEqual:@"true"] && binding.shownTitle.length)
            binding.shownTitle = [@"[E]  " stringByAppendingString:binding.shownTitle];
        NSString *names = SGTrackArtists(nil, meta) ?: meta[@"artist_name"] ?: subtitle.text;
        binding.shownSubtitle = [meta[@"album_title"] length] && names.length ?
            [NSString stringWithFormat:@"%@ · %@", names, meta[@"album_title"]] : names;
        binding.path = SGLocalFileCoverInURL(meta[@"image_url"]);
        objc_setAssociatedObject(cell, &bindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:SGLocalFileEditsDidChangeNotification object:nil];
    }
    if (binding.shownTitle.length && ![title.text isEqual:binding.shownTitle]) {
        binding.originalTitle = title.attributedText;
        title.text = binding.shownTitle;
    }
    if (binding.shownSubtitle.length && ![subtitle.text isEqual:binding.shownSubtitle]) {
        binding.originalSubtitle = subtitle.attributedText;
        subtitle.text = binding.shownSubtitle;
    }
    if (binding.path && art && !binding.overlay) {
        UIImageView *image = [[UIImageView alloc] initWithFrame:art.bounds];
        image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.clipsToBounds = YES;
        [art addSubview:image];
        binding.overlay = image;
        __weak SGLocalPlaylistBinding *weak = binding;
        SGLocalLoadCoverPath(binding.path, ^(UIImage *cover) { weak.overlay.image = cover; });
    }
}

%group LocalPlaylistRows
%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    applyLocalRow((id)self, NO);
}
- (void)prepareForReuse {
    clearBinding((id)self);
    %orig;
}
%end
%end

%group LocalArtistRows
%hook SPTEncoreSwipeableTableViewCell
- (void)layoutSubviews {
    %orig;
    applyLocalRow((id)self, YES);
}
- (void)prepareForReuse {
    clearBinding((id)self);
    %orig;
}
%end
%end

static BOOL supportsCell(Class cls, Class base) {
    return [cls isSubclassOfClass:base] && SGWGMethodMatches(class_getInstanceMethod(cls, @selector(layoutSubviews)), "v", @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(prepareForReuse)), "v", @[]);
}
%ctor {
    if (supportsCell(NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell"), UICollectionViewCell.class)) {
        %init(LocalPlaylistRows);
    }
    if (supportsCell(NSClassFromString(@"SPTEncoreSwipeableTableViewCell"), UITableViewCell.class)) {
        %init(LocalArtistRows);
    }
}
