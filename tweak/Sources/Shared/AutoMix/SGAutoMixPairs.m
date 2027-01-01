#import "Core/SGPrefs.h"
#import "AutoMix.h"
#import "SGAutoMixPairs.h"
#import "SGTransitionFactsInternal.h"
#import "SGAutoMixStructure.h"

static NSString *const pairs = @"spotifyglass.automix.pairs";

static NSString *pairKey(SPTPlayerTrack *track, SPTPlayerTrack *next) {
    NSString *from = SGURIString(track.URI), *to = SGURIString(next.URI);
    NSString *prefix = @"spotify:track:";
    if (![from hasPrefix:prefix] || ![to hasPrefix:prefix]) return nil;
    return [NSString stringWithFormat:@"%@>%@", [from substringFromIndex:prefix.length], [to substringFromIndex:prefix.length]];
}

NSString *SGAutoMixPairKey(SPTPlayerState *state) {
    return state.options.repeatingTrack ? nil : pairKey(state.track, SGTransitionNext(state));
}

BOOL SGAutoMixPairStored(NSString *key, SGAutoMixPair *pair) {
    NSArray *saved = key ? [NSUserDefaults.standardUserDefaults dictionaryForKey:pairs][key] : nil;
    if (![saved isKindOfClass:NSArray.class] || saved.count < 2 ||
        ![saved[0] isKindOfClass:NSNumber.class] || ![saved[1] isKindOfClass:NSNumber.class]) return NO;
    *pair = (SGAutoMixPair){[saved[0] doubleValue], [saved[1] doubleValue]};
    return isfinite(pair->exit) && isfinite(pair->entry) && pair->exit >= 0 && pair->entry >= 0;
}

void SGAutoMixPairSave(NSString *key, const SGAutoMixPair *pair) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *saved = [[defaults dictionaryForKey:pairs] mutableCopy] ?: [NSMutableDictionary dictionary];
    saved[key] = pair ? @[@(pair->exit), @(pair->entry)] : nil;
    [defaults setObject:saved forKey:pairs];
    [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
}

static double number(id value) {
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return NAN;
    NSScanner *scan = [NSScanner scannerWithString:[value description]];
    double n;
    return [scan scanDouble:&n] && scan.isAtEnd && isfinite(n) ? n : NAN;
}

double SGAutoMixNextDuration(SPTPlayerState *state) {
    SPTPlayerTrack *next = SGTransitionNext(state);
    double duration = number(next.metadata[@"duration"]) / 1000;
    return duration > 0 ? duration : SGAutoMixMap(SGURIString(next.URI)).duration;
}

static BOOL planPair(SPTPlayerState *state, const SGAutoMixPair *draft, double position,
                     uint64_t recent, SGAutoMixPlan *plan) {
    SGTransitionSettings settings;
    if (!SGFlag(SGKeyAutoMix, NO) || !SGTransitionSettingsRead(&settings) || settings.crossfade || settings.automix ||
        SGAutoMixCurrentStyle() != SGAutoMixLocal || !SGPlayerPlaybackIsLocal() || state.options.repeatingTrack) return NO;
    NSString *key = SGAutoMixPairKey(state);
    if (!key) return NO;
    SPTPlayerTrack *next = SGTransitionNext(state);
    SGAutoMixPair saved;
    if (!draft && SGAutoMixPairStored(key, &saved)) draft = &saved;
    double duration = SGAutoMixNextDuration(state);
    double seconds = settings.milliseconds / 1000.;
    if (!draft && isfinite(position) && SGFlag(SGKeyAutoMixSongAware, YES)) {
        id following = state.future.count > 1 ? state.future[1] : nil;
        // Sing can hold six seconds ahead, plus time for skip and seek to land.
        const double reserveSeconds = 8;
        BOOL earlyExit = [following isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] &&
            SGAutoMixPairStored(pairKey(next, following), &saved) && saved.exit - seconds <= duration / 3 + reserveSeconds;
        if (!earlyExit && SGAutoMixSongPlan(SGURIString(state.track.URI), SGURIString(next.URI),
                state.duration, duration, recent, plan) &&
            plan->pair.exit - position >= plan->blend.sourceSeconds) return YES;
    }
    NSDictionary *out = state.track.metadata, *in = next.metadata;
    SGAutoMixStructure a = {state.duration, number(out[@"automix.fade_out_cuepoint.position"]) / 1000, number(out[@"automix.fade_out_cuepoint.tempo"])};
    SGAutoMixStructure b = {duration, number(in[@"automix.fade_in_cuepoint.position"]) / 1000, number(in[@"automix.fade_in_cuepoint.tempo"])};
    SGAutoMixSongMap *old = SGAutoMixMap(SGURIString(state.track.URI)), *fresh = SGAutoMixMap(SGURIString(next.URI));
    if (!draft && old && fresh) {
        SGAutoMixStructure left = [old structureForExit:YES seconds:seconds], right = [fresh structureForExit:NO seconds:seconds];
        SGAutoMixPair cues = {left.cue, right.cue};
        if (SGAutoMixPlanFor(a, b, seconds, &cues, plan)) return YES;
    }
    return SGAutoMixPlanFor(a, b, seconds, draft, plan);
}

BOOL SGAutoMixPlanCurrent(SPTPlayerState *state, const SGAutoMixPair *draft, SGAutoMixPlan *plan) {
    return planPair(state, draft, NAN, 0, plan);
}

BOOL SGAutoMixPlaybackPlan(SPTPlayerState *state, double position, uint64_t recent, SGAutoMixPlan *plan) {
    return planPair(state, NULL, position, recent, plan);
}
