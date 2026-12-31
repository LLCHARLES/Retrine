#import "SGRLibraryFilter.h"
#import "SGRLibraryHelpers.h"
#import "SGPinOrder.h"
#import "Shared/AdBlock/Protobuf.h"

// YourLibraryRequestHeader (field 1 of StreamAll request).
enum { kLibraryHeaderRemaining = 9, kLibraryHeaderSkip = 11, kLibraryHeaderLength = 12, kLibraryHeaderFilters = 14,
       kLibraryHeaderTag = 24, kLibraryHeaderCurated = 29 };
// YourLibraryFilters.Filter.
enum { kLibraryFilterAlbum = 0, kLibraryFilterDownloaded = 100 };
// YourLibraryDecoratedEntity, YourLibraryEntityInfo, YourLibraryAlbumExtraInfo and its Type.
enum { kLibraryEntityInfo = 1, kLibraryEntityAlbum = 2, kLibraryInfoPinned = 7, kLibraryAlbumType = 3, kLibraryTypeSingle = 1 };
// Spotify keeps at most 10,000 songs on a device, so no more downloaded albums than that.
static const uint64_t kLibraryMostDownloads = 10000;
// YourLibraryResponseHeader (field 1 of StreamAll response).
enum { kLibraryRespRemaining = 9, kLibraryRespTotalCount = 17, kLibraryRespPinnedCount = 18 };

@implementation SGRLibraryRemovals {
    NSMutableDictionary<NSData *, NSMutableDictionary<NSNumber *, NSNumber *> *> *_lists;
}

- (uint64_t)beforeSkip:(uint64_t)skip list:(NSData *)key {
    NSDictionary<NSNumber *, NSNumber *> *pages = _lists[key];
    uint64_t total = 0;
    for (NSNumber *start in pages)
        if (start.unsignedLongLongValue < skip) total += pages[start].unsignedLongLongValue;
    return total;
}

- (void)record:(NSUInteger)count atSkip:(uint64_t)skip priorRemoved:(uint64_t)prior list:(NSData *)key {
    // A live stream can still answer for an offset superseded by an earlier page refresh.
    if ([self beforeSkip:skip list:key] != prior) return;
    NSMutableDictionary *pages = _lists[key];
    if ([pages[@(skip)] unsignedIntegerValue] == count) return;
    for (NSNumber *start in pages.allKeys)
        if (start.unsignedLongLongValue > skip) [pages removeObjectForKey:start];
    if (!count) {
        [pages removeObjectForKey:@(skip)];
        if (!pages.count) [_lists removeObjectForKey:key];
        return;
    }
    if (!_lists) _lists = [NSMutableDictionary dictionary];
    if (!pages) _lists[key] = pages = [NSMutableDictionary dictionary];
    pages[@(skip)] = @(count);
}
@end

static NSArray<SGPBField *> *pbInside(SGPBField *field) {
    return field.wire == 2 ? SGPBParse(field.payload) : nil;
}

NSData *SGRLibraryFilterListKey(NSData *request) {
    NSArray<SGPBField *> *header = pbInside(SGPBFirst(SGPBParse(request), 1));
    if (!header.count) return nil;
    NSMutableArray<SGPBField *> *filtered = [NSMutableArray arrayWithCapacity:header.count];
    for (SGPBField *field in header) {
        if (field.number != kLibraryHeaderSkip && field.number != kLibraryHeaderLength) {
            [filtered addObject:field];
        }
    }
    return SGPBSerialize(filtered);
}

uint64_t SGRLibraryRequestSkip(NSData *request) {
    NSArray<SGPBField *> *header = pbInside(SGPBFirst(SGPBParse(request), 1));
    return SGPBFirst(header, kLibraryHeaderSkip).varint;
}

NSData *SGRLibraryShiftRequestSkip(NSData *request, uint64_t delta) {
    if (!delta || !request.length) return nil;
    uint64_t skip = SGRLibraryRequestSkip(request);
    if (!skip) return nil;
    return SGPBEdit(request, @[@1], ^NSData *(NSData *inner) {
        NSMutableArray<SGPBField *> *header = SGPBParse(inner);
        SGPBField *field = SGPBFirst(header, kLibraryHeaderSkip);
        if (!field || !field.varint) return inner;
        field.varint += delta;
        return SGPBSerialize(header);
    });
}

// Downloaded and Albums and nothing else, in either order, packed or not.
static BOOL asksDownloadedAlbums(NSArray<SGPBField *> *header) {
    BOOL albums = NO, downloaded = NO;
    for (SGPBField *field in pbInside(SGPBFirst(header, kLibraryHeaderFilters))) {
        if (field.number != 1) continue;
        // Both values fit one byte of a packed list, and a byte of a longer value is neither.
        const uint8_t *packed = field.wire == 2 ? field.payload.bytes : NULL;
        NSUInteger count = field.wire == 2 ? field.payload.length : 1;
        for (NSUInteger i = 0; i < count; i++) {
            uint64_t filter = packed ? packed[i] : field.varint;
            if (filter == kLibraryFilterAlbum) albums = YES;
            else if (filter == kLibraryFilterDownloaded) downloaded = YES;
            else return NO;
        }
    }
    return albums && downloaded;
}

NSData *SGRLibrarySinglesRequest(NSData *request, SGRLibraryWindow *window) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(request);
    SGPBField *outer = SGPBFirst(fields, 1);
    NSArray<SGPBField *> *header = pbInside(outer);
    if (!asksDownloadedAlbums(header) || SGPBFirst(header, kLibraryHeaderTag).payload.length ||
        SGPBFirst(header, kLibraryHeaderCurated).payload.length) return nil;
    NSMutableArray<SGPBField *> *whole = [NSMutableArray arrayWithCapacity:header.count + 1];
    for (SGPBField *field in header)
        if (field.number != kLibraryHeaderSkip && field.number != kLibraryHeaderLength) [whole addObject:field];
    [whole addObject:SGPBVarint(kLibraryHeaderLength, kLibraryMostDownloads)];
    outer.payload = SGPBSerialize(whole);
    NSData *asked = SGPBSerialize(fields);
    // A search, a folder and a list without pins are other lists (SGPinOrder.m).
    if (SGPinListOf(asked) != SGPinListFiltered) return nil;
    *window = (SGRLibraryWindow){SGPBFirst(header, kLibraryHeaderSkip).varint, SGPBFirst(header, kLibraryHeaderLength).varint,
                                 SGPBFirst(header, kLibraryHeaderRemaining).varint != 0};
    return asked;
}

NSData *SGRLibrarySinglesAnswer(NSData *answer, SGRLibraryWindow window, BOOL *typed) {
    NSArray<SGPBField *> *fields = SGPBParse(answer);
    if (!fields.count) return nil;
    NSMutableArray<SGPBField *> *kept = [NSMutableArray arrayWithCapacity:fields.count];
    uint64_t singles = 0, shown = 0, droppedPins = 0;
    BOOL items = NO, named = NO;
    for (SGPBField *field in fields) {
        if (field.number == 2 || field.number == 3) {
            NSArray<SGPBField *> *entity = pbInside(field);
            uint64_t type = SGPBFirst(pbInside(SGPBFirst(entity, kLibraryEntityAlbum)), kLibraryAlbumType).varint;
            items = YES;
            named |= type != 0;
            if (type != kLibraryTypeSingle) {
                if (field.number == 3 || SGPBFirst(pbInside(SGPBFirst(entity, kLibraryEntityInfo)), kLibraryInfoPinned).varint) droppedPins++;
                continue;
            }
            if (field.number == 2) {
                uint64_t place = singles++;
                if (place < window.skip || (window.length && place - window.skip >= window.length)) continue;
                shown++;
            }
        }
        [kept addObject:field];
    }
    *typed = named || !items;

    SGPBField *outer = SGPBFirst(kept, 1);
    NSMutableArray<SGPBField *> *header = outer ? SGPBParse(outer.payload) : nil;
    if (header.count) {
        SGPBField *total = SGPBFirst(header, kLibraryRespTotalCount), *pins = SGPBFirst(header, kLibraryRespPinnedCount);
        SGPBField *remaining = SGPBFirst(header, kLibraryRespRemaining);
        // The page drops a filter whose total is 0 and asks for Downloaded again. With 1 and no rows it keeps the filter
        // and shows its empty page.
        if (total) total.varint = singles ?: MIN(total.varint, 1);
        if (pins) pins.varint = pins.varint > droppedPins ? pins.varint - droppedPins : 0;
        if (remaining) [header removeObject:remaining];
        uint64_t after = singles > window.skip ? singles - window.skip - shown : 0;
        if (window.remaining && after) [header insertObject:SGPBVarint(kLibraryRespRemaining, after) atIndex:0];
        outer.payload = SGPBSerialize(header);
    }
    return SGPBSerialize(kept);
}

NSData *SGRLibraryFilterAnswer(NSData *answer,
                               BOOL hideLikedSongs,
                               BOOL hideYourEpisodes,
                               BOOL hideLocalFiles,
                               uint64_t priorRemovedMain,
                               NSUInteger *removedMain,
                               NSUInteger *removedPins) {
    if (removedMain) *removedMain = 0;
    if (removedPins) *removedPins = 0;
    if (!answer.length || (!hideLikedSongs && !hideYourEpisodes && !hideLocalFiles && !priorRemovedMain)) {
        return nil;
    }
    NSMutableArray<SGPBField *> *fields = SGPBParse(answer);
    if (!fields.count) return nil;

    NSUInteger headerIndex = NSNotFound;
    NSUInteger droppedMain = 0;
    NSUInteger droppedPins = 0;
    NSMutableIndexSet *drop = [NSMutableIndexSet indexSet];

    for (NSUInteger i = 0; i < fields.count; i++) {
        SGPBField *field = fields[i];
        if (field.number == 1) {
            headerIndex = i;
            continue;
        }
        if (field.number != 2 && field.number != 3) continue;
        NSArray<SGPBField *> *info = pbInside(SGPBFirst(pbInside(field), 1));
        NSString *uri = SGPBText(SGPBFirst(info, 3));
        if (!SGRLibraryShouldHideURI(uri, hideLikedSongs, hideYourEpisodes, hideLocalFiles)) continue;
        [drop addIndex:i];
        if (field.number == 2) {
            droppedMain++;
            if (SGPBFirst(info, 7).varint) droppedPins++;
        } else {
            droppedPins++;
        }
    }

    if (removedMain) *removedMain = droppedMain;
    if (removedPins) *removedPins = droppedPins;
    if (!drop.count && !priorRemovedMain) return nil;

    if (drop.count) [fields removeObjectsAtIndexes:drop];
    if (headerIndex != NSNotFound) {
        NSMutableArray<SGPBField *> *header = SGPBParse(fields[headerIndex].payload);
        if (header.count) {
            uint64_t totalDrop = (uint64_t)droppedMain + priorRemovedMain;
            if (totalDrop) {
                SGPBField *total = SGPBFirst(header, kLibraryRespTotalCount);
                if (total) total.varint = total.varint > totalDrop ? total.varint - totalDrop : 0;
            }
            if (droppedPins) {
                SGPBField *pinned = SGPBFirst(header, kLibraryRespPinnedCount);
                if (pinned) pinned.varint = pinned.varint > droppedPins ? pinned.varint - droppedPins : 0;
            }
            fields[headerIndex].payload = SGPBSerialize(header);
        }
    }
    return SGPBSerialize(fields);
}
