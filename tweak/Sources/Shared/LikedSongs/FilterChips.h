#import <UIKit/UIKit.h>

@interface SGFilterChips : UIView
@property (nonatomic, copy) void (^visibilityChanged)(BOOL visible);
- (void)attach:(UIView *)list actions:(NSArray<UIAction *> *)actions menus:(NSArray<UIMenu *> *)menus;
- (void)detach;
+ (void)layoutRow:(UIView *)row;
+ (void)useGlassLayout:(void (^)(UIView *row, dispatch_block_t original))layout
           styleButton:(void (^)(UIButton *button))style;
+ (BOOL)selected:(UIView *)pill;
@end
