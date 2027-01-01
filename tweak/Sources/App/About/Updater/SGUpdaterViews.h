#import <UIKit/UIKit.h>

UILabel *SGUpdateLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color);
UIStackView *SGUpdateStack(NSArray<UIView *> *views, CGFloat spacing);
UIView *SGUpdateRule(void);
void SGUpdateGlass(UIView *host, CGFloat radius);
UIButton *SGUpdateClose(id target, SEL action);
UIColor *SGUpdateFill(void);   // a neutral control on a card or the page, the page's ink thinned

// The installer's rows and cards, measured like the pages' own cells: a gray tile, a title over a line of detail, and
// a value that gives way to the title. At accessibility sizes the value goes under the title. -restyle reads the page
// theme again.
@interface SGUpdateRow : UIView
@property (nonatomic, copy) NSString *title, *subtitle, *value, *symbol;
@property (nonatomic) NSLineBreakMode truncation;     // of the value, on its one line
@property (nonatomic, strong) UIColor *titleColor;    // nil for the page's own ink
@property (nonatomic, strong) UIColor *valueColor;    // nil for the page's gray
@property (nonatomic, strong) UIColor *statusColor;   // a heading: its symbol and detail wear this, without a tile
@property (nonatomic) BOOL enabled;
@property (nonatomic, readonly) UIView *end;
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol end:(UIView *)end;
- (void)restyle;
@end

@interface SGUpdateButton : UIButton
@property (nonatomic, readonly) SGUpdateRow *row;
@property (nonatomic) BOOL opens;   // off, the row only shows what it holds
- (instancetype)initWithRow:(SGUpdateRow *)row;
@end

@interface SGUpdateCard : UIStackView
- (instancetype)initWithRows:(NSArray<UIView *> *)rows;
- (void)restyleWithSeparator:(UIColor *)color;   // the table's own
@end

// A line under a card, led by a symbol in `mark`; no text hides it.
@interface SGUpdateNote : UIView
- (void)showText:(NSString *)text symbol:(NSString *)symbol mark:(UIColor *)mark ink:(UIColor *)ink;
@end

@interface SGInstallSlider : UISlider
@property (nonatomic, copy) NSString *title;
- (void)restyle;
@end
