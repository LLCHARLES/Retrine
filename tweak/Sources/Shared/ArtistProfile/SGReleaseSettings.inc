#import "SGReleaseDetails.h"

static SGModRow *SGReleaseDetailsRow(void) {
    SGModRow *details = SGChoiceRow(SGL(@"settings.artist.releases.details", @"Release details"),
        SGL(@"settings.artist.releases.scope", @"Full discography and Appears on only. Artist previews keep the release date."),
        SGRKeyReleaseDetails, @[SGL(@"settings.artist.disc.date", @"Release date"),
          SGL(@"settings.artist.disc.type", @"Release type"),
          SGL(@"settings.artist.releases.both", @"Date and type"),
          SGL(@"settings.artist.releases.type_year", @"Type • Year")], SGRReleaseDate);
    details.chosen = ^(NSInteger index) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRReleasePresentationDidChange object:nil];
    };
    return SGAppliesAtOnce(details);
}
