#import <UIKit/UIKit.h>

#define SGArtistProfileRowIdentifier @"spotifyglass.artistProfile"

void SGArtistProfileBind(UIView *header, UIView *area, UIView *host, UIView *exclude, UIImageView *photo, dispatch_block_t refresh);
void SGArtistProfileMarkSource(UIView *source);
void SGArtistProfileInstall(UIViewController *menu);
