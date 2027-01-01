#import <Foundation/Foundation.h>

enum { SGAutoMixAttributesKind = 222 };
typedef struct {
    double bpm;
    int camelot;
    BOOL minor;
} SGAutoMixAttributes;

SGAutoMixAttributes SGAutoMixDecodeAttributes(NSData *value);
NSDictionary<NSString *, NSDictionary<NSNumber *, NSData *> *> *SGAutoMixMetadataValues(NSData *reply);
double SGAutoMixDiscord(SGAutoMixAttributes a, SGAutoMixAttributes b, double semitones);
