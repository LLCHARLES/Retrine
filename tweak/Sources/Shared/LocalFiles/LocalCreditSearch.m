#import "LocalCreditSearch.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSArray<NSDictionary *> *SGLocalSearchCredits(NSData *answer, NSString *kind) {
    NSMutableArray *rows = [NSMutableArray array];
    for (SGPBField *entity in SGPBParse(answer)) {
        if (entity.number != 1 || entity.wire != 2) continue;
        NSArray *fields = SGPBParse(entity.payload);
        NSString *uri = SGPBText(SGPBFirst(fields, 1));
        NSString *name = SGPBText(SGPBFirst(fields, 2));
        if (!name.length || !SGSpotifyValidURI(uri, kind)) continue;
        if ([kind isEqual:@"track"]) {
            NSMutableArray *artists = [NSMutableArray array];
            for (SGPBField *credit in SGPBParse(SGPBFirst(fields, 5).payload)) {
                if (credit.number != 4 || credit.wire != 2) continue;
                NSString *artist = SGPBText(SGPBFirst(SGPBParse(credit.payload), 2));
                if (artist.length) [artists addObject:artist];
            }
            if (artists.count) name = [NSString stringWithFormat:@"%@ · %@", name, [artists componentsJoinedByString:@", "]];
        }
        [rows addObject:@{@"uri":uri, @"name":name}];
    }
    return rows;
}
