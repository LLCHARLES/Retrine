#import <Foundation/Foundation.h>

#define SGRKeyReleaseDetails @"spotifyglass.redesign.artist.releaseDetails"
#define SGRReleasePresentationDidChange @"app.retrine.artist.releasePresentation"

typedef NS_ENUM(NSInteger, SGRReleaseDetails) {
    SGRReleaseDate, SGRReleaseType, SGRReleaseDateAndType, SGRReleaseTypeAndYear
};
