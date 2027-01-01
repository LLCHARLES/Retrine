#import "SGAutoMixAttributes.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static BOOL successful(NSArray *fields) {
    if (!SGPBFirst(fields, 1)) return YES;
    NSArray *header = SGTrackMessage(fields, 1);
    SGPBField *status = SGPBFirst(header, 1);
    return header && (!status || (!status.wire && status.varint == 200));
}

NSDictionary<NSString *, NSDictionary<NSNumber *, NSData *> *> *SGAutoMixMetadataValues(NSData *reply) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (SGPBField *group in SGTrackFields(SGPBParse(reply), 2, 2)) @autoreleasepool {
        NSArray *fields = SGPBParse(group.payload);
        SGPBField *kind = SGPBFirst(fields, 2);
        if (!kind.varint || kind.wire || !successful(fields)) continue;
        for (SGPBField *item in SGTrackFields(fields, 3, 2)) @autoreleasepool {
            NSArray *entry = SGPBParse(item.payload);
            NSString *uri = SGPBText(SGPBFirst(entry, 2));
            if (![uri hasPrefix:@"spotify:track:"] || !successful(entry)) continue;
            SGPBField *value = SGPBFirst(SGTrackMessage(entry, 3), 2);
            if (value.wire != 2) continue;
            if (!values[uri]) values[uri] = [NSMutableDictionary dictionary];
            values[uri][@(kind.varint)] = value.payload;
        }
    }
    return values;
}

SGAutoMixAttributes SGAutoMixDecodeAttributes(NSData *value) {
    SGAutoMixAttributes attributes = {0};
    NSArray *fields = SGPBParse(value);
    SGPBField *tempo = SGPBFirst(fields, 1);
    if (tempo.wire == 1 && tempo.payload.length == sizeof(double)) {
        double bpm;
        [tempo.payload getBytes:&bpm length:sizeof bpm];
        if (isfinite(bpm) && bpm > 0) attributes.bpm = bpm;
    }
    NSString *key = SGPBText(SGPBFirst(SGTrackMessage(SGTrackMessage(fields, 2), 3), 1));
    if (key.length < 2 || key.length > 3 || (![key hasSuffix:@"A"] && ![key hasSuffix:@"B"])) return attributes;
    int number = [key intValue];
    if (number >= 1 && number <= 12 && [[NSString stringWithFormat:@"%d", number] isEqual:[key substringToIndex:key.length - 1]]) {
        attributes.camelot = number;
        attributes.minor = [key hasSuffix:@"A"];
    }
    return attributes;
}

double SGAutoMixDiscord(SGAutoMixAttributes a, SGAutoMixAttributes b, double semitones) {
    if (!a.camelot || !b.camelot || !isfinite(semitones)) return 0.3;
    double whole = round(semitones);
    int steps = abs(b.camelot + 7 * (int)fmod(whole, 12) - a.camelot) % 12;
    steps = MIN(steps, 12 - steps);
    BOOL same = a.minor == b.minor;
    double cost = !steps ? 0 : steps == 1 ? (same ? 0.1 : 0.35) : steps == 2 && same ? 0.45 : 1;
    return MIN(1., cost + fabs(semitones - whole) * 0.8);
}
