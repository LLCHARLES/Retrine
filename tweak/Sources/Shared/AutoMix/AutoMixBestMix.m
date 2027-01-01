#import "AutoMix.h"
#import "SGAutoMixOrder.h"
#import "SGAutoMixAttributes.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Player/PlayerVoice.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

@protocol SGMixQueue <NSObject, NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, readonly) NSString *revision;
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *nextTracks;
@end
@protocol SGMixOptions <NSObject>
- (void)setOverrideRestrictions:(BOOL)allow;
@end
@protocol SGMixTask <NSObject>
- (id)addCallback:(void (^)(id))callback;
- (id)addErrorCallback:(void (^)(NSError *))callback;
@end
@protocol SGMixPlayer <SPTPlayer>
- (void)fetchQueue:(void (^)(id<SGMixQueue>))callback on:(dispatch_queue_t)queue;
- (id<SGMixTask>)setQueue:(id<SGMixQueue>)queue options:(id<SGMixOptions>)options;
@end

static BOOL fits(void) {
    NSDictionary *required = @{
        @"SPTPlayerQueueImplementation": @[@"copyWithZone:", @"track", @"nextTracks", @"setNextTracks:", @"revision"],
        @"SPTPlayerTrack": @[@"URI", @"UID", @"provider", @"metadata", @"artistURI", @"artistName"],
        @"SPTPlayerState": @[@"track", @"contextURI", @"options"],
        @"SPTCommandOptions": @[@"setOverrideRestrictions:"],
        @"SPTask": @[@"addCallback:", @"addErrorCallback:"]
    };
    for (NSString *name in required) for (NSString *method in required[name])
        if (![NSClassFromString(name) instancesRespondToSelector:NSSelectorFromString(method)]) return NO;
    return YES;
}

static NSString *notEnough(void) {
    return SGL(@"settings.automix.insufficient", @"Not enough songs with tempo data.");
}

@interface SGAutoMixRequest : NSObject
- (void)start;
@end

static SGAutoMixRequest *running;

@implementation SGAutoMixRequest {
    SGAccountScope *_account;
    id<SGMixPlayer> _player;
    NSString *_context, *_uid, *_uri, *_revision;
    SGAutoMixOrder *_order;
    NSMutableDictionary *_values;
    NSUInteger _command;
}

- (void)finish:(NSString *)message {
    if (running != self) return;
    running = nil;
    [SGGlassNotice showIn:SGTopController().view.window title:SGL(@"settings.automix.best", @"Best mix")
        detail:message symbol:@"arrow.triangle.merge"];
}

- (void)failed {
    [self finish:SGL(@"settings.automix.failed", @"Couldn’t reorder the queue. Try again.")];
}

// Spotify can leave a queue command unanswered, as in Vitrine DJ's queue keeper.
- (void)awaitCommand {
    NSUInteger command = ++_command;
    __weak SGAutoMixRequest *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGAutoMixRequest *request = weak;
        if (request && request->_command == command) [request failed];
    });
}

- (BOOL)current {
    if (running != self) return NO;
    SPTPlayerState *state = _player.state;
    if (![state.options respondsToSelector:@selector(modes)]) { [self failed]; return NO; }
    NSString *jam = state.options.modes[@"jam"];
    if (!_account || _account != SGAccountScope.current || _player != SGPublishedPlayer() || !SGHidden(SGKeyAutoMix) ||
        ![_uid isEqual:SGTrackUID(state.track)] || ![_uri isEqual:SGURIString(state.track.URI)] ||
        ![_context isEqual:SGURIString(state.contextURI)] || !SGPlayerPlaybackIsLocal() ||
        (![_context hasPrefix:@"spotify:playlist:"] && ![_context hasPrefix:@"spotify:album:"]) ||
        SGPlayerVoice() || SGIsDJSession(state) || (jam && ![jam isEqual:@"off"])) {
        [self finish:SGL(@"settings.automix.unavailable", @"Play a playlist or album on this device, outside a Jam or DJ session.")];
        return NO;
    }
    return YES;
}

- (void)write:(NSArray<NSNumber *> *)positions queue:(id<SGMixQueue>)queue {
    NSArray *tracks = queue.nextTracks;
    if (![_revision isEqual:queue.revision] || positions.count != tracks.count) { [self failed]; return; }
    NSMutableArray *next = [NSMutableArray arrayWithCapacity:tracks.count];
    for (NSNumber *index in positions) [next addObject:tracks[index.unsignedIntegerValue]];
    id<SGMixQueue> copy = [queue copyWithZone:NULL];
    id<SGMixOptions> options = [NSClassFromString(@"SPTCommandOptions") new];
    if (!options || copy == queue || ![_revision isEqual:copy.revision]) { [self failed]; return; }
    copy.nextTracks = next;
    [options setOverrideRestrictions:YES];
    id<SGMixTask> task = [_player setQueue:copy options:options];
    if (![task respondsToSelector:@selector(addCallback:)] || ![task respondsToSelector:@selector(addErrorCallback:)]) {
        [self failed];
        return;
    }
    [self awaitCommand];
    __weak SGAutoMixRequest *weak = self;
    [task addCallback:^(id value) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weak finish:SGL(@"settings.automix.reordered", @"Queue reordered by tempo and key.")];
        });
    }];
    [task addErrorCallback:^(NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ [weak failed]; }); }];
}

- (void)readQueueForPositions:(NSArray<NSNumber *> *)positions {
    if (![self current]) return;
    [self awaitCommand];
    __weak SGAutoMixRequest *weak = self;
    [_player fetchQueue:^(id<SGMixQueue> queue) {
        SGAutoMixRequest *request = weak;
        if (![request current]) return;
        request->_command++;
        if (![queue isKindOfClass:NSClassFromString(@"SPTPlayerQueueImplementation")] ||
            ![queue.revision isKindOfClass:NSString.class] || !queue.revision.length ||
            ![request->_uid isEqual:SGTrackUID(queue.track)] || ![request->_uri isEqual:SGURIString(queue.track.URI)]) {
            [request failed];
            return;
        }
        Class trackClass = NSClassFromString(@"SPTPlayerTrack");
        for (id track in queue.nextTracks) if (![track isKindOfClass:trackClass]) { [request failed]; return; }
        if (positions) { [request write:positions queue:queue]; return; }
        request->_revision = queue.revision.copy;
        request->_order = [[SGAutoMixOrder alloc] initWithCurrent:queue.track upcoming:queue.nextTracks];
        if (!request->_order.requestedURIs.count) { [request finish:notEnough()]; return; }
        request->_values = [NSMutableDictionary dictionary];
        [request fetchFrom:0];
    } on:dispatch_get_main_queue()];
}

- (void)fetchFrom:(NSUInteger)start {
    if (![self current]) return;
    NSArray *uris = _order.requestedURIs;
    NSRange range = NSMakeRange(start, MIN(100, uris.count - start));
    NSArray *batch = [uris subarrayWithRange:range];
    SGSpotifyDJMetadata(SGSpotifyExtensionRequest(batch, @[@(SGAutoMixAttributesKind)]), ^(NSData *data, NSInteger status, NSError *error) {
        if (error || status != 200) { dispatch_async(dispatch_get_main_queue(), ^{ [self failed]; }); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSDictionary *values = SGAutoMixMetadataValues(data);
            for (NSString *uri in batch) self->_values[uri] = values[uri][@(SGAutoMixAttributesKind)];
            NSUInteger end = NSMaxRange(range);
            if (end < uris.count) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self fetchFrom:end]; });
                return;
            }
            NSArray *positions = [self->_order positionsWithValues:self->_values];
            BOOL changed = NO;
            for (NSUInteger i = 0; i < positions.count; i++) if ([positions[i] unsignedIntegerValue] != i) { changed = YES; break; }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!positions) [self finish:notEnough()];
                else if (!changed) [self finish:SGL(@"settings.automix.unchanged", @"The queue is already in the best order.")];
                else [self readQueueForPositions:positions];
            });
        });
    });
}

- (void)start {
    _player = (id<SGMixPlayer>)SGPublishedPlayer();
    if (![_player respondsToSelector:@selector(state)] || ![_player respondsToSelector:@selector(fetchQueue:on:)] ||
        ![_player respondsToSelector:@selector(setQueue:options:)] || !fits()) {
        [self finish:SGL(@"settings.automix.unsupported", @"Best mix isn’t available in this version of Spotify.")];
        return;
    }
    _account = SGAccountScope.current;
    SPTPlayerState *state = _player.state;
    _context = SGURIString(state.contextURI).copy;
    _uri = SGURIString(state.track.URI).copy;
    _uid = SGTrackUID(state.track).copy;
    [self readQueueForPositions:nil];
}
@end

void SGAutoMixBestMix(void) {
    if (running) return;
    running = [SGAutoMixRequest new];
    [running start];
}
