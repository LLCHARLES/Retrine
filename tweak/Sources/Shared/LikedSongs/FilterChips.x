#import "FilterChips.h"
#import "Core/SGCore.h"

static char chipsKey;
static Class rowClass, nestedClass, pillClass, secondaryClass;
static void (^glassLayout)(UIView *, dispatch_block_t);
static void (^glassButton)(UIButton *);

@interface SGFilterChipButton : UIButton
@end

@implementation SGFilterChipButton
- (void)layoutSubviews {
    [super layoutSubviews];
    // UIButton can insert its title or image at index zero during layout.
    if (glassButton) glassButton(self);
}
@end

@implementation SGFilterChips {
    __weak UIView *_list;
    __weak UIScrollView *_scroll;
    CGFloat _base, _extended;
    BOOL _present;
}

+ (void)useGlassLayout:(void (^)(UIView *, dispatch_block_t))layout styleButton:(void (^)(UIButton *))style {
    glassLayout = [layout copy];
    glassButton = [style copy];
}

+ (BOOL)selected:(UIView *)pill {
    CGColorRef paint = pill.layer.backgroundColor;
    if (!paint || CGColorGetAlpha(paint) <= 0.3) return NO;
    const CGFloat *c = CGColorGetComponents(paint);
    size_t n = CGColorGetNumberOfComponents(paint);
    if (n == 2) return c[0] > 0.35;
    return n >= 3 && (c[0] > 0.35 || fabs(c[0] - c[1]) >= 0.03 || fabs(c[1] - c[2]) >= 0.03);
}

- (void)attach:(UIView *)list actions:(NSArray<UIAction *> *)actions menus:(NSArray<UIMenu *> *)menus {
    _list = list;
    objc_setAssociatedObject(list, &chipsKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.accessibilityIdentifier = @"Retrine.Liked.FilterChips";
    for (UIView *child in self.subviews) [child removeFromSuperview];
    for (NSUInteger i = 0; i < actions.count; i++) {
        UIButton *button = [SGFilterChipButton buttonWithType:UIButtonTypeSystem primaryAction:actions[i]];
        if (i < menus.count) button.menu = menus[i];
        else {
            button.accessibilityLabel = actions[i].title;
            [button setTitle:nil forState:UIControlStateNormal];
        }
        [self addSubview:button];
    }
    UIView *row = SGFirstView(list, ^BOOL(UIView *v) { return [v isKindOfClass:rowClass]; });
    if (row) [row setNeedsLayout];
}
- (void)detach {
    objc_setAssociatedObject(_list, &chipsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self removeFromSuperview];
    if (_scroll.contentSize.width == _extended && _base < _extended)
        _scroll.contentSize = CGSizeMake(_base, _scroll.contentSize.height);
    _scroll = nil;
}
- (void)present:(BOOL)present {
    if (_present == present) return;
    _present = present;
    if (self.visibilityChanged) self.visibilityChanged(present);
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self present:NO];
    else [self.superview.superview setNeedsLayout];
}
+ (void)layoutRow:(UIView *)row {
    SGFilterChips *chips = nil;
    for (UIView *v = row; v && !chips; v = v.superview) chips = objc_getAssociatedObject(v, &chipsKey);
    if (chips) [chips layoutIn:row];
}
- (void)layoutIn:(UIView *)row {
    UIScrollView *scroll = (id)SGFirstView(row, ^BOOL(UIView *view) { return [view isKindOfClass:UIScrollView.class]; });
    UIView *last = nil;
    BOOL picked = NO;
    for (UIView *item in scroll.subviews) {
        if (item.hidden || item.alpha <= 0.01 || item.bounds.size.width <= 1) continue;
        if ([item isMemberOfClass:secondaryClass]) picked = YES;
        if (![item isMemberOfClass:nestedClass]) continue;
        UIView *pill = SGFirstView(item, ^BOOL(UIView *v) { return [v isMemberOfClass:pillClass]; });
        if ([SGFilterChips selected:pill]) picked = YES;
        if (!last || CGRectGetMaxX(item.frame) > CGRectGetMaxX(last.frame)) last = item;
    }
    BOOL present = row.window && SGShownUnder(row, _list) && row.bounds.size.height > 0 && (last || picked);
    if (!present || picked) {
        if (!self.hidden) self.hidden = YES;
        if (_scroll == scroll && scroll.contentSize.width == _extended && _base < _extended)
            scroll.contentSize = CGSizeMake(_base, scroll.contentSize.height);
        [self present:present];
        return;
    }
    if (self.superview != scroll) {
        _scroll = scroll;
        [scroll addSubview:self];
    }
    [self present:YES];
    if (self.hidden) self.hidden = NO;
    UILabel *label = (id)SGFirstView(last, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
    UIView *pill = SGFirstView(last, ^BOOL(UIView *v) { return [v isMemberOfClass:pillClass]; });
    CGFloat gap = 8, height = last.bounds.size.height, x = gap;
    for (UIButton *button in self.subviews) {
        if (label) {
            if (!button.menu) {
                [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithFont:label.font]
                                         forImageInState:UIControlStateNormal];
            } else if (![button.titleLabel.font isEqual:label.font]) button.titleLabel.font = label.font;
            button.tintColor = label.textColor;
        }
        CGFloat width = button.menu ? ceil(button.titleLabel.intrinsicContentSize.width) + 32 : height;
        CGRect frame = CGRectMake(x, 0, width, height);
        if (!CGRectEqualToRect(button.frame, frame)) button.frame = frame;
        if (!glassButton) {
            button.backgroundColor = pill.backgroundColor ?: [UIColor.whiteColor colorWithAlphaComponent:0.14];
            button.layer.cornerRadius = height / 2;
        }
        x += width + gap;
    }
    _base = CGRectGetMaxX(last.frame);
    CGRect frame = CGRectMake(_base, CGRectGetMinY(last.frame), x - gap, height);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    _extended = CGRectGetMaxX(frame);
    if (scroll.contentSize.width != _extended) scroll.contentSize = CGSizeMake(_extended, scroll.contentSize.height);
}
@end

%group LikedGenres
%hook SGLikedGenreRow
- (void)layoutSubviews {
    if (glassLayout) glassLayout((UIView *)self, ^{
        %orig;
    });
    else {
        %orig;
    }
    [SGFilterChips layoutRow:(UIView *)self];
}
%end
%end

%ctor {
    rowClass = SGFindClass(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView");
    nestedClass = SGFindClass(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView");
    pillClass = SGFindClass(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView");
    secondaryClass = SGFindClass(@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button9Secondary");
    if (rowClass && nestedClass && pillClass) {
        %init(LikedGenres, SGLikedGenreRow = rowClass);
    }
}
