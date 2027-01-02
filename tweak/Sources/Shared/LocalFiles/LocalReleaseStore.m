#import <os/lock.h>
#import "Core/SGFileName.h"
#import "LocalReleaseStore.h"
#import "LocalMusicIndex.h"
#import "LocalFiles.h"

NSArray<NSString *> *SGLocalCreditRoles(void) {
    return @[@"performed", @"written", @"produced", @"samples", @"covers"];
}

NSArray<NSString *> *SGLocalShelves(void) {
    return @[@"appears", @"album", @"single", @"compilation", @"mixtape", @"hidden"];
}

static BOOL validPeople(id rows, NSString *kind) {
    if (![rows isKindOfClass:NSArray.class]) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class] || ![row[@"name"] isKindOfClass:NSString.class] ||
            ![row[@"name"] length] || row.count != 1 + !!row[@"uri"]) return NO;
        NSString *uri = row[@"uri"];
        if (uri && (!SGSpotifyValidURI(uri, kind) || [seen containsObject:uri])) return NO;
        if (uri) [seen addObject:uri];
    }
    return YES;
}

static BOOL validEntry(NSString *key, NSDictionary *entry) {
    BOOL album = SGRLocalAlbumKey(key) != nil;
    if (!album && (!SGLocalFileTags(key) || [key containsString:@"#"])) return NO;
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *field in entry) {
        id value = entry[field];
        if ([field isEqual:@"artists"]) {
            if (!validPeople(value, @"artist")) return NO;
        } else if ([field isEqual:(album ? @"saved" : @"explicit")]) {
            if (CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) return NO;
        } else if (!album) {
            BOOL recording = [field isEqual:@"samples"] || [field isEqual:@"covers"];
            if (![SGLocalCreditRoles() containsObject:field] || !validPeople(value, recording ? @"track" : @"artist")) return NO;
        } else if ([field isEqual:@"unlinked"]) {
            if (![value isKindOfClass:NSArray.class]) return NO;
            for (NSString *artist in value) if (!SGSpotifyValidURI(artist, @"artist")) return NO;
        } else if ([field isEqual:@"shelves"]) {
            if (![value isKindOfClass:NSDictionary.class]) return NO;
            for (NSString *artist in value)
                if (!SGSpotifyValidURI(artist, @"artist") || ![SGLocalShelves() containsObject:value[artist]]) return NO;
        } else if ([field isEqual:@"order"] || [field isEqual:@"members"]) {
            if (![value isKindOfClass:NSArray.class]) return NO;
            for (NSString *name in value) {
                if (![name isKindOfClass:NSString.class] || !name.length) return NO;
                if ([field isEqual:@"members"] && (!SGLocalFileTags(name) || [name containsString:@"#"])) return NO;
            }
            if ([field isEqual:@"order"] && [NSSet setWithArray:value].count != [value count]) return NO;
        } else if (![value isKindOfClass:NSString.class]) return NO;
        else if ([field isEqual:@"cover"]) {
            if (!SGIsFileName(value)) return NO;
        } else if ([field isEqual:@"type"]) {
            if (![SGRReleaseTypes() containsObject:value]) return NO;
        } else if ([field isEqual:@"date"]) {
            if ([value length] && !SGRReleaseDateValid(value)) return NO;
        } else if (![field isEqual:@"title"] && ![field isEqual:@"description"]) return NO;
    }
    return YES;
}

// The disk records and the live scan change independently. Publish whole immutable
// dictionaries, never a mutable index or a UIKit object, to player threads.
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static NSDictionary *records, *membership, *scan;
static NSUInteger loadedGeneration, scanGeneration;

static void recordOwner(NSMutableDictionary *owners, NSString *uri, NSString *key) {
    NSString *previous = owners[uri];
    if (!previous || [key compare:previous options:NSLiteralSearch] == NSOrderedAscending) owners[uri] = key;
}

static void publish(NSDictionary *values, NSUInteger generation, BOOL replacing) {
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    for (NSString *key in values)
        for (NSString *uri in values[key][@"members"]) recordOwner(map, uri, key);
    os_unfair_lock_lock(&lock);
    if (generation == SGLocalProtectedDataGeneration() && (replacing || generation != loadedGeneration)) {
        records = values;
        membership = [map copy];
        loadedGeneration = generation;
    }
    os_unfair_lock_unlock(&lock);
}

static NSDictionary *snapshot(NSString *uri, NSString **album, NSDictionary **live) {
    NSUInteger generation = SGLocalProtectedDataGeneration();
    if (!generation) return nil;
    os_unfair_lock_lock(&lock);
    BOOL cold = generation != loadedGeneration;
    os_unfair_lock_unlock(&lock);
    if (cold) {
        NSDictionary *values = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyLocalReleases] ?: @{};
        if (![values isKindOfClass:NSDictionary.class]) return nil;
        for (NSString *key in values) if (!validEntry(key, values[key])) return nil;
        publish(values, generation, NO);
    }
    os_unfair_lock_lock(&lock);
    NSDictionary *result = loadedGeneration == generation ? records : nil;
    if (uri && result) {
        NSDictionary *row = generation == scanGeneration ? scan[uri] : nil;
        if (live) *live = row;
        if (album) *album = row ? row[@"id"] : membership[uri];
    }
    os_unfair_lock_unlock(&lock);
    return generation == SGLocalProtectedDataGeneration() ? result : nil;
}

NSDictionary *SGLocalRelease(NSString *identifier) {
    return identifier ? snapshot(nil, NULL, NULL)[identifier] : nil;
}

NSDictionary *SGLocalLegacyReleaseDetails(void) {
    NSUInteger generation = SGLocalProtectedDataGeneration();
    if (!generation) return nil;
    NSDictionary *legacy = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyArtistReleaseOverrides];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSMutableSet *conflicts = [NSMutableSet set];
    for (NSString *artist in [legacy.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *page = legacy[artist];
        if (!SGSpotifyValidURI(artist, @"artist") || ![page isKindOfClass:NSDictionary.class] ||
            ![page[@"local"] isKindOfClass:NSArray.class]) continue;
        for (NSString *key in page[@"local"]) {
            if (!SGRLocalAlbumKey(key)) continue;
            NSMutableDictionary *entry = result[key];
            if (!entry) result[key] = entry = [@{@"links":[NSMutableOrderedSet orderedSet]} mutableCopy];
            [entry[@"links"] addObject:artist];
            if ([conflicts containsObject:key] || ![page[@"releases"] isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *details = page[@"releases"][key];
            if (![details isKindOfClass:NSDictionary.class] ||
                (details[@"type"] && ![SGRReleaseTypes() containsObject:details[@"type"]]) ||
                (details[@"date"] && !SGRReleaseDateValid(details[@"date"]))) continue;
            if (entry[@"details"] && ![entry[@"details"] isEqual:details]) {
                [conflicts addObject:key];
                [entry removeObjectForKey:@"details"];
            } else entry[@"details"] = details;
        }
    }
    for (NSMutableDictionary *entry in result.allValues) {
        NSDictionary *details = entry[@"details"];
        entry[@"type"] = details[@"type"];
        entry[@"date"] = details[@"date"];
        [entry removeObjectForKey:@"details"];
        entry[@"links"] = [entry[@"links"] array];
    }
    return generation == SGLocalProtectedDataGeneration() ? result : nil;
}

NSArray<NSDictionary *> *SGLocalLegacyArtists(NSDictionary *details, NSString *tagArtist) {
    NSMutableArray *people = [NSMutableArray array];
    for (NSString *uri in details[@"links"]) {
        NSString *name = !people.count && tagArtist.length ? tagArtist : uri;
        [people addObject:@{@"uri":uri, @"name":name}];
    }
    return [people copy];
}

NSDictionary *SGLocalTrack(NSString *uri) {
    return SGLocalFileIs(uri) ? snapshot(nil, NULL, NULL)[uri] : nil;
}

NSArray<NSDictionary *> *SGLocalSongArtists(NSArray *performers, NSString *tagArtist, NSArray *releaseArtists) {
    if (!releaseArtists.count) return performers;
    if (!performers.count) return releaseArtists;
    NSMutableArray *combined = [releaseArtists mutableCopy];
    for (NSDictionary *credit in performers) {
        NSString *name = credit[@"name"];
        NSString *uri = credit[@"uri"];
        if (!uri && tagArtist.length && [tagArtist caseInsensitiveCompare:name] == NSOrderedSame) continue;
        NSUInteger match = [combined indexOfObjectPassingTest:^BOOL(NSDictionary *other, NSUInteger index, BOOL *stop) {
            if (uri && other[@"uri"]) return [uri isEqual:other[@"uri"]];
            return [name caseInsensitiveCompare:other[@"name"]] == NSOrderedSame;
        }];
        if (match == NSNotFound) [combined addObject:credit];
        else if (uri && !combined[match][@"uri"]) combined[match] = credit;
    }
    return combined;
}

static NSArray *artistsFor(NSDictionary *all, NSString *uri, NSString *album, NSDictionary *live) {
    if (!all) return nil;
    NSArray *people = (album ? all[album][@"artists"] : nil) ?: live[@"legacyArtists"];
    NSString *tag = live[@"tagArtist"];
    if (!people && !live) {
        NSDictionary *tags = SGLocalFileInfo(uri);
        tag = tags[@"artist"];
        NSString *key = album ?: SGRLocalAlbumID(@[[tags[@"album"] lowercaseString] ?: @"", tag.lowercaseString ?: @""]);
        if (key && !all[key][@"artists"]) people = SGLocalLegacyArtists(SGLocalLegacyReleaseDetails()[key], tag);
    }
    if (!tag && people.count) tag = SGRLocalAlbumKey(album).lastObject;
    return SGLocalSongArtists(all[uri][@"artists"] ?: live[@"performers"], tag, people);
}

NSArray<NSDictionary *> *SGLocalArtists(NSString *uri) {
    if (!SGLocalFileIs(uri)) return nil;
    NSString *album;
    NSDictionary *live;
    NSDictionary *all = snapshot(uri, &album, &live);
    return artistsFor(all, uri, album, live);
}

NSArray<NSDictionary *> *SGLocalAlbumArtists(SGLocalMusicGroup *album) {
    NSArray *people = SGLocalRelease(album.releaseID)[@"artists"] ?: album.legacyArtists;
    if (people.count) return people;
    return album.tagArtist.length ? @[@{@"name":album.tagArtist}] : @[];
}

NSString *SGLocalReleaseTitle(SGLocalMusicGroup *album, NSString *type) {
    NSString *title = SGLocalRelease(album.releaseID)[@"title"];
    if (title.length) return title;
    if (album.songs.count == 1 || [type isEqual:@"single"]) return album.songs.firstObject.title;
    return album.tagName;
}

void SGLocalPublishAlbums(NSArray<SGLocalMusicGroup *> *albums) {
    NSUInteger generation = SGLocalProtectedDataGeneration();
    if (!generation) return;
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    for (SGLocalMusicGroup *group in albums) {
        if (!group.releaseID) continue;
        NSMutableArray *members = [NSMutableArray array];
        for (SGLocalMusicSong *song in group.songs) if (song.metadataURI) [members addObject:song.metadataURI];
        NSArray *uris = [members copy];
        for (SGLocalMusicSong *song in group.songs) {
            if (!song.metadataURI) continue;
            map[song.metadataURI] = @{@"id":group.releaseID, @"title":group.tagName ?: @"",
                                      @"songTitle":song.title, @"tagArtist":group.tagArtist,
                                      @"legacyArtists":group.legacyArtists,
                                      @"members":uris, @"performers":song.tagPerformers};
        }
    }
    os_unfair_lock_lock(&lock);
    scan = [map copy];
    scanGeneration = generation;
    os_unfair_lock_unlock(&lock);
}

static NSString *shelfFor(NSDictionary *all, NSDictionary *release, NSString *artist, NSDictionary *legacy) {
    if ([release[@"unlinked"] containsObject:artist]) return nil;
    NSString *placement = release[@"shelves"][artist];
    NSUInteger index = 0;
    for (NSDictionary *credit in release[@"artists"] ?: SGLocalLegacyArtists(legacy, nil)) {
        if ([artist isEqual:credit[@"uri"]]) return !index && ![placement isEqual:@"hidden"] ? @"primary" : placement ?: @"appears";
        ++index;
    }
    for (NSString *uri in release[@"members"])
        for (NSDictionary *credit in all[uri][@"artists"])
            if ([artist isEqual:credit[@"uri"]]) return placement ?: @"appears";
    return nil;
}

NSString *SGLocalShelf(NSString *identifier, NSString *artist) {
    NSDictionary *all = snapshot(nil, NULL, NULL);
    if (!identifier || !artist || !all) return nil;
    NSDictionary *release = all[identifier];
    NSDictionary *legacy = release[@"artists"] ? nil : SGLocalLegacyReleaseDetails()[identifier];
    return shelfFor(all, release, artist, legacy);
}

NSArray<NSString *> *SGLocalArtistReleases(NSString *artist) {
    NSDictionary *all = snapshot(nil, NULL, NULL);
    if (!all || !artist) return @[];
    NSDictionary *legacy = SGLocalLegacyReleaseDetails();
    NSMutableSet *keys = [NSMutableSet setWithArray:all.allKeys];
    if (legacy.count) [keys addObjectsFromArray:legacy.allKeys];
    NSMutableArray *ids = [NSMutableArray array];
    for (NSString *key in keys) {
        if (![key hasPrefix:SGRLocalAlbumPrefix]) continue;
        NSString *shelf = shelfFor(all, all[key], artist, legacy[key]);
        if (shelf && ![shelf isEqual:@"hidden"]) [ids addObject:key];
    }
    return [ids sortedArrayUsingSelector:@selector(compare:)];
}

static BOOL commitRecords(NSDictionary *before, NSDictionary *all, NSUInteger generation) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (generation != SGLocalProtectedDataGeneration() ||
        ![before isEqual:[defaults objectForKey:SGKeyLocalReleases] ?: @{}]) return NO;
    [defaults setObject:all forKey:SGKeyLocalReleases];
    NSDictionary *stored = [defaults dictionaryForKey:SGKeyLocalReleases];
    if (![all isEqual:stored]) return NO;
    publish(stored, generation, YES);
    return YES;
}

BOOL SGLocalSetArtistLinks(NSString *artist, NSArray<NSString *> *albums, BOOL linked, BOOL *changed) {
    *changed = NO;
    if (!albums.count) return YES;
    NSUInteger generation = SGLocalProtectedDataGeneration();
    if (!NSThread.isMainThread || !generation || !SGSpotifyValidURI(artist, @"artist")) return NO;
    NSDictionary *before = snapshot(nil, NULL, NULL);
    if (!before) return NO;
    NSMutableDictionary *all = [before mutableCopy];
    for (NSString *key in albums) {
        if (!SGRLocalAlbumKey(key)) return NO;
        NSMutableDictionary *release = [before[key] mutableCopy];
        if (!release) continue;
        NSMutableOrderedSet *unlinked = [NSMutableOrderedSet orderedSetWithArray:release[@"unlinked"] ?: @[]];
        if (linked) {
            [unlinked removeObject:artist];
            // Only guests can choose Hidden. Older unlinks also wrote it for primary and legacy-only links.
            NSArray *people = release[@"artists"];
            BOOL primary = [people.firstObject[@"uri"] isEqual:artist];
            BOOL legacyOnly = !people && !shelfFor(before, release, artist, nil);
            if ([release[@"shelves"][artist] isEqual:@"hidden"] && (primary || legacyOnly)) {
                NSMutableDictionary *shelves = [release[@"shelves"] mutableCopy];
                [shelves removeObjectForKey:artist];
                release[@"shelves"] = shelves.count ? shelves : nil;
            }
        } else {
            // A manual link disappears with the legacy page. Only automatic credits need suppression.
            NSString *shelf = shelfFor(before, release, artist, nil);
            if (shelf && ![shelf isEqual:@"hidden"]) [unlinked addObject:artist];
        }
        release[@"unlinked"] = unlinked.count ? unlinked.array : nil;
        all[key] = release;
    }
    if ([all isEqual:before]) return YES;
    if (!commitRecords(before, all, generation)) return NO;
    *changed = YES;
    return YES;
}

BOOL SGLocalAdoptVerifiedURIs(NSDictionary<NSString *, NSString *> *verified, NSUInteger generation, BOOL *changed) {
    *changed = NO;
    if (!NSThread.isMainThread || !generation || generation != SGLocalProtectedDataGeneration()) return NO;
    for (NSString *source in verified) {
        NSString *destination = verified[source];
        if (!SGLocalFileTags(source) || !SGLocalFileTags(destination) || [destination containsString:@"#"] ||
            verified[destination]) return NO;
    }
    NSDictionary *before = snapshot(nil, NULL, NULL);
    if (!before) return NO;
    NSMutableSet *releaseSources = [NSMutableSet set];
    NSMutableDictionary *sourceOwners = [NSMutableDictionary dictionary];
    for (NSString *key in before) {
        if (verified[key]) [releaseSources addObject:key];
        for (NSString *uri in before[key][@"members"]) {
            if (!verified[uri]) continue;
            [releaseSources addObject:uri];
            NSString *owner = key;
            // Older snapshots could retain a previous group. Prefer the scan for disputed membership.
            if (sourceOwners[uri] && ![sourceOwners[uri] isEqual:key]) snapshot(uri, &owner, NULL);
            sourceOwners[uri] = owner;
        }
    }
    return SGLocalFileMoveEdits(verified, releaseSources, generation, changed, ^BOOL(NSDictionary *owned) {
        NSMutableDictionary *all = [before mutableCopy];
        for (NSString *source in owned) {
            if (!before[source]) continue;
            NSString *destination = owned[source];
            NSMutableDictionary *merged = [all[destination] mutableCopy] ?: [NSMutableDictionary dictionary];
            [merged addEntriesFromDictionary:before[source]];
            all[destination] = merged;
            [all removeObjectForKey:source];
        }
        NSSet *destinations = [NSSet setWithArray:owned.allValues];
        NSMutableDictionary *targets = [NSMutableDictionary dictionary];
        for (NSString *source in sourceOwners) recordOwner(targets, owned[source], sourceOwners[source]);
        for (NSString *key in before) {
            NSArray *members = before[key][@"members"];
            if (!members.count) continue;
            NSMutableOrderedSet *updated = [NSMutableOrderedSet orderedSet];
            BOOL affected = NO;
            for (NSString *uri in members) {
                if ([destinations containsObject:uri]) { affected = YES; continue; }
                NSString *replacement = owned[uri];
                if (replacement) {
                    affected = YES;
                    if (![targets[replacement] isEqual:key]) continue;
                    [targets removeObjectForKey:replacement];
                }
                [updated addObject:replacement ?: uri];
            }
            if (!affected) continue;
            NSMutableDictionary *release = [before[key] mutableCopy];
            release[@"members"] = updated.array;
            all[key] = release;
        }
        // A live owner need not have been edited yet, so it may not have a persisted member list.
        for (NSString *destination in targets) {
            NSString *key = targets[destination];
            NSMutableDictionary *release = [all[key] mutableCopy] ?: [NSMutableDictionary dictionary];
            release[@"members"] = [(release[@"members"] ?: @[]) arrayByAddingObject:destination];
            all[key] = release;
        }
        if ([all isEqual:before]) return YES;
        if (!commitRecords(before, all, generation)) return NO;
        *changed = YES;
        return YES;
    });
}

static void assignMembers(NSMutableDictionary *all, NSString *owner, NSMutableDictionary *release, NSArray *members) {
    NSOrderedSet *claimed = [NSOrderedSet orderedSetWithArray:members];
    release[@"members"] = claimed.array;
    if (!claimed.count) return;
    for (NSString *key in all.allKeys) {
        if ([key isEqual:owner]) continue;
        NSArray *previous = all[key][@"members"];
        NSIndexSet *moved = [previous indexesOfObjectsPassingTest:^BOOL(NSString *uri, NSUInteger index, BOOL *stop) {
            return [claimed containsObject:uri];
        }];
        if (!moved.count) continue;
        NSMutableArray *remaining = [previous mutableCopy];
        [remaining removeObjectsAtIndexes:moved];
        NSMutableDictionary *other = [all[key] mutableCopy];
        other[@"members"] = remaining;
        all[key] = other;
    }
}

static BOOL update(NSString *identifier, SGLocalMusicGroup *album, NSString *field, id value) {
    if (!NSThread.isMainThread || !identifier || !field) return NO;
    NSUInteger generation = SGLocalProtectedDataGeneration();
    NSDictionary *live;
    NSString *owner;
    NSDictionary *before = snapshot(identifier, &owner, &live);
    if (!generation || !before) return NO;
    NSMutableDictionary *all = [before mutableCopy];
    NSMutableDictionary *entry = [before[identifier] mutableCopy] ?: [NSMutableDictionary dictionary];
    entry[field] = value;
    if (album) {
        // An explicit empty artist list supersedes legacy links, unlike an untouched release.
        if ([field isEqual:@"artists"] && !value) entry[field] = @[];
        if ([field isEqual:@"shelves"] && !entry[@"artists"] && album.legacyArtists.count)
            entry[@"artists"] = album.legacyArtists;
        NSMutableArray *members = [NSMutableArray array];
        for (SGLocalMusicSong *song in album.songs) if (song.metadataURI) [members addObject:song.metadataURI];
        assignMembers(all, identifier, entry, members);
    } else if (owner && [field isEqual:@"artists"]) {
        NSMutableDictionary *release = [before[owner] mutableCopy] ?: [NSMutableDictionary dictionary];
        NSArray *inherited = release[@"artists"] ?: live[@"legacyArtists"];
        if (inherited.count && [value isKindOfClass:NSArray.class]) {
            NSMutableArray *songOnly = [value mutableCopy];
            [songOnly removeObjectsInArray:inherited];
            entry[field] = songOnly.count ? songOnly : nil;
        }
        assignMembers(all, owner, release, live[@"members"] ?: release[@"members"]);
        all[owner] = release;
    }
    if (!validEntry(identifier, entry)) return NO;
    if (album && entry[@"unlinked"] && ([field isEqual:@"artists"] || [field isEqual:@"shelves"])) {
        NSMutableArray *unlinked = [entry[@"unlinked"] mutableCopy];
        for (NSString *artist in entry[@"unlinked"]) {
            if ([field isEqual:@"artists"]) {
                if (![[before[identifier][@"artists"] valueForKey:@"uri"] containsObject:artist] &&
                    [[entry[@"artists"] valueForKey:@"uri"] containsObject:artist]) [unlinked removeObject:artist];
            } else if (entry[@"shelves"][artist] && ![entry[@"shelves"][artist] isEqual:before[identifier][@"shelves"][artist]]) {
                [unlinked removeObject:artist];
            }
        }
        entry[@"unlinked"] = unlinked.count ? unlinked : nil;
    }
    all[identifier] = entry.count ? entry : nil;
    if (!commitRecords(before, all, generation)) return NO;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFileEditsDidChangeNotification object:album ? nil : identifier];
    return YES;
}

BOOL SGLocalUpdateRelease(SGLocalMusicGroup *album, NSString *key, id value) {
    return update(album.releaseID, album, key, value);
}

BOOL SGLocalUpdateTrack(NSString *uri, NSString *key, id value) {
    return SGLocalFileIs(uri) && update(uri, nil, key, value);
}

void SGLocalSetReleaseCover(SGLocalMusicGroup *album, NSData *cover, void (^done)(BOOL)) {
    SGLocalWriteCover(cover, ^BOOL(NSString *name, NSString **retired) {
        NSString *old = SGLocalFileCoverPath(SGLocalRelease(album.releaseID));
        if (!SGLocalUpdateRelease(album, @"cover", name)) return NO;
        *retired = old;
        return YES;
    }, done);
}

NSString *SGLocalTrackCoverPath(NSString *uri) {
    if (!SGLocalFileIs(uri)) return nil;
    NSString *album;
    NSDictionary *all = snapshot(uri, &album, NULL);
    return SGLocalFileCoverPath(SGLocalFileEditFor(uri)) ?: (album ? SGLocalFileCoverPath(all[album]) : nil);
}

NSDictionary *SGLocalTrackMetadata(NSDictionary *original, NSString *uri, BOOL covers) {
    if (!SGLocalFileIs(uri) || (original && ![original isKindOfClass:NSDictionary.class])) return original;
    NSString *identifier;
    NSDictionary *live;
    NSDictionary *all = snapshot(uri, &identifier, &live);
    NSDictionary *release = identifier ? all[identifier] : nil;
    NSDictionary *edit = SGLocalFileEditFor(uri), *song = all[uri];
    if (!edit && !release && !song && !live) return original;
    NSMutableDictionary *result = [original mutableCopy] ?: [NSMutableDictionary dictionary];
    if ([edit[@"title"] length]) result[@"title"] = edit[@"title"];
    else if (!result[@"title"] && live[@"songTitle"]) result[@"title"] = live[@"songTitle"];
    NSArray *people = artistsFor(all, uri, identifier, live);
    if (people.count) {
        for (id key in result.allKeys) {
            if (![key isKindOfClass:NSString.class]) continue;
            if ([key isEqual:@"artist_uri"] || [key hasPrefix:@"artist_uri:"] || [key hasPrefix:@"artist_name:"])
                [result removeObjectForKey:key];
        }
        NSUInteger i = 0;
        for (NSDictionary *person in people) {
            NSString *suffix = i ? [NSString stringWithFormat:@":%lu", (unsigned long)i] : @"";
            result[[@"artist_name" stringByAppendingString:suffix]] = person[@"name"];
            result[[@"artist_uri" stringByAppendingString:suffix]] = person[@"uri"];
            ++i;
        }
    } else if ([edit[@"artist"] length]) result[@"artist_name"] = edit[@"artist"];
    NSString *title = release[@"title"];
    if (!title.length && [(live ?: release)[@"members"] count] == 1)
        title = edit[@"title"] ?: live[@"songTitle"] ?: SGLocalFileTags(uri)[@"title"];
    if (!title.length && [release[@"type"] isEqual:@"single"]) {
        NSString *first = [(live ?: release)[@"members"] firstObject];
        title = SGLocalFileEditFor(first)[@"title"] ?: SGLocalFileTags(first)[@"title"];
    }
    if (!title.length) title = live[@"title"] ?: edit[@"album"];
    if (title.length) result[@"album_title"] = title;
    if (song[@"explicit"]) result[@"is_explicit"] = [song[@"explicit"] boolValue] ? @"true" : @"false";
    NSString *cover = covers ? SGLocalFileCoverURL(SGLocalFileCoverPath(edit) ?: SGLocalFileCoverPath(release)) : nil;
    if (cover) for (NSString *key in @[@"image_small_url", @"image_url", @"image_large_url", @"image_xlarge_url"])
        result[key] = cover;
    return result;
}

BOOL SGLocalSongMatches(SGLocalMusicSong *song, NSString *query) {
    if (!query.length || [song.title localizedStandardContainsString:query] ||
        [song.performer localizedStandardContainsString:query] || [song.artist localizedStandardContainsString:query]) return YES;
    NSDictionary *track = SGLocalTrack(song.metadataURI);
    for (NSString *role in SGLocalCreditRoles())
        for (NSDictionary *row in track[role]) if ([row[@"name"] localizedStandardContainsString:query]) return YES;
    return NO;
}
