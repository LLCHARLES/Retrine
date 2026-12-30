#import "SGAlbumFraming.h"
#import "SGImageFramingEditor.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"

void SGAlbumFramingEdit(UIViewController *presenter, NSString *uri, UIImage *cover) {
    NSError *error = nil;
    NSDictionary *choice = SGAlbumCoverChoice(uri, &error);
    if (error || !uri) return;
    NSURL *master = SGAlbumCoverPinImport(uri);
    NSURL *still = choice ? SGAlbumCoverStillURL(uri) : nil;
    NSString *digest = SGAlbumCoverDigest(cover);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = master ? SGCoverProfileStill(nil, master, nil) : nil;
        UIImage *source = data ? [UIImage imageWithData:data] : nil;
        if (!source && still) source = [UIImage imageWithContentsOfFile:still.path];
        if (!source && !choice) source = cover;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!source || !presenter.view.window || presenter.presentedViewController) return;
            SGImageFramingEditor *editor = [[SGImageFramingEditor alloc] initWithImage:source kind:SGImageFramingAlbum uri:uri];
            editor.canSave = ^BOOL{
                NSError *reason = nil;
                NSDictionary *current = SGAlbumCoverChoice(uri, &reason);
                return !reason && (choice ? [choice isEqual:current] : !current);
            };
            if (!choice) editor.saved = ^{ SGImageFramingBindAlbum(uri, digest); };
            [editor presentFrom:presenter];
        });
    });
}
