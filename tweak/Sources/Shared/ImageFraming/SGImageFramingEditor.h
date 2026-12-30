#import "SGImageFraming.h"

NSString *SGImageFramingTitle(void);

@interface SGImageFramingCanvas : UIView
@property (nonatomic, strong) UIImage *image;
@property (nonatomic) SGImageFraming framing;
@property (nonatomic, copy) void (^changed)(SGImageFraming);
@property (nonatomic) CGFloat headerAspect;
@property (nonatomic) BOOL circle;
@property (nonatomic, strong) UIImage *designedPreview;
@end

@interface SGImageFramingEditor : UIViewController
- (instancetype)initWithImage:(UIImage *)image kind:(SGImageFramingKind)kind uri:(NSString *)uri;
@property (nonatomic, readonly) SGImageFramingCanvas *canvas;
@property (nonatomic, copy) BOOL (^canSave)(void);
@property (nonatomic, copy) dispatch_block_t saved;
- (void)presentFrom:(UIViewController *)presenter;
@end
