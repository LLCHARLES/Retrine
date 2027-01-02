// AMLL (amll.dev): the community's Apple Music-style TTML, word-timed, from the library Apple's own
// timing is transcribed into.
//
// Two ways in, asked at once when both are there. Spotify's own id is exact and needs no name, but
// most sheets in the library were keyed by the Chinese catalogues they were transcribed from and
// carry no Spotify id at all — of the popular tracks sampled, only one in three did — so the name
// search usually has to run anyway, and asking it after the id miss spends a second of the walk's
// five on a 404 before the search and the sheet fetch that follow it. Each way runs on its own
// child context, so a network failure on one neither blocks nor stains the other: the first sheet
// either brings back is taken, and failure is only reported when neither brought anything. A sheet
// found by name is taken only when SGLyricsRecordFit reads it as the track — the bare title the
// same, Traditional folded to Simplified, and an artist matching or written in the other script
// (Eason Chan for 陈奕迅) — or it is another recording and nothing is taken: a miss stays a miss.
//
// The search is asked the bare, Simplified title, and the lead artist only when the two are written
// in the same script: "孤勇者 Eason Chan" finds nothing in a library that files the song under
// 陈奕迅, where "孤勇者" alone finds it. A search that comes back genuinely empty sets
// emptyNameSearch, so the walk's name retries (bare and Simplified variants) ask again by name
// only, never repeating the id lookup; a retry whose term was already asked is answered empty
// without another request, and a retry after a search that carried the artist drops the artist.
//
// The API answers {"status":200,"data":{"lyrics":"<ttml>…"}} for a sheet and 404 when the library has
// nothing; the TTML is the same shape BiniLyrics and Unison serve, so SGTTMLResult reads it,
// with the metadata beside it carrying the lyricists the sheet credits.
// Registered under the "amll" key.
#import "Core/SGCore.h"
#import "LyricsSources.h"

static NSString *const kAMLLAPI = @"https://api.amll.dev/v1/lyrics";
static NSString *const kAMLLAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";
// Every lookup goes through the walk's request context, so changing the source or the track cancels
// an outstanding request instead of letting a late answer land on the wrong song.

// Upstream's remembered misses: a definite miss is not re-asked for an hour unless the user
// asks again or the track's lyrics are cleared (SGAMLLForget).
static const NSInteger kAMLLLengthSlackSeconds = 4;
static const NSTimeInterval kAMLLMissSeconds = 3600;
static NSCache<NSString *, NSDate *> *amllMisses(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = NSCache.new;
        cache.countLimit = 200;
    });
    return cache;
}
void SGAMLLForget(NSString *trackID) {
    if (trackID.length) [amllMisses() removeObjectForKey:trackID];
}

static NSString *amllTrack(SGLyricsQuery *query) {
    return [query.trackID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

static void amllRememberMiss(SGLyricsQuery *query) {
    NSString *track = amllTrack(query);
    if (track.length) [amllMisses() setObject:[NSDate dateWithTimeIntervalSinceNow:kAMLLMissSeconds] forKey:track];
}

static NSDictionary<NSString *, NSString *> *amllHeaders(void) {
    return @{@"Accept": @"application/json", @"User-Agent": kAMLLAgent};
}

// Asks the library for a sheet by one of its own keys: "spotifyId", or the "id" a search returned.
// The sheet's metadata rides along, so the result can carry the lyricists it credits.
static void amllAsk(SGLyricsRequestContext *context, NSDictionary<NSString *, NSString *> *params, NSString *what,
                    void (^done)(NSString *ttml, id metadata)) {
    NSURL *url = SGLyricsURL([kAMLLAPI stringByAppendingPathComponent:@"get"], params);
    SGLyricsGetJSONReplyIn(context, url, amllHeaders(), ^(id root, NSHTTPURLResponse *response) {
        NSDictionary *data = [root isKindOfClass:NSDictionary.class] ? root[@"data"] : nil;
        NSString *ttml = [data isKindOfClass:NSDictionary.class] ? data[@"lyrics"] : nil;
        if (![ttml isKindOfClass:NSString.class] || !ttml.length) {
            SGLog(@"amll: no sheet for %@ (answered %ld)", what, (long)response.statusCode);
            done(nil, nil);
            return;
        }
        done(ttml, data[@"metadata"] ?: root[@"metadata"]);
    });
}

// The entry the library has for a named track, the best fitting first: a record whose artist is
// named as Spotify names it goes before one whose artist is only written in the other script, and
// a title that cannot be read as the track's is never taken.
static NSDictionary *amllEntry(NSArray *items, SGLyricsQuery *query) {
    NSArray<NSDictionary *> *fitting = SGLyricsBestFirst(items, SGLyricsFitRead, ^SGLyricsFit(NSDictionary *item) {
        if (![item isKindOfClass:NSDictionary.class] || !item[@"id"]) return SGLyricsFitNone;
        NSArray *names = [item[@"musicNames"] isKindOfClass:NSArray.class] ? item[@"musicNames"] : nil;
        NSArray *artists = [item[@"artistNames"] isKindOfClass:NSArray.class] ? item[@"artistNames"] : nil;
        NSPredicate *strings = [NSPredicate predicateWithBlock:^BOOL(id name, NSDictionary *bindings) {
            return [name isKindOfClass:NSString.class];
        }];
        names = [names filteredArrayUsingPredicate:strings];
        artists = [artists filteredArrayUsingPredicate:strings];
        if (!names.count || (query.artist.length && !artists.count)) return SGLyricsFitNone;
        return SGLyricsRecordFit(names, artists ?: @[], query.title, query.artist);
    }, nil);
    return fitting.firstObject;
}

static SGLyricsResult *amllResult(NSString *ttml, id metadata, NSString *track, NSInteger seconds) {
    // SGTTMLResult reads the same lines SGTTMLLines did and hangs the metadata's lyricists on
    // the result; the duration guard and the word-timed reading below stay this source's own.
    SGLyricsResult *lyrics = SGTTMLResult(ttml, NO, metadata);
    NSArray<SGKaraokeLine *> *lines = lyrics.karaokeLines;
    if (!lines.count) {
        SGLog(@"amll: %@ returned a sheet with no lines", track);
        return nil;
    }
    // Upstream's duration guard: a sheet that runs well past the track is another recording.
    NSInteger end = [[lines valueForKeyPath:@"@max.end"] integerValue];
    if (seconds > 0 && seconds < SGKaraokeMaxTimeMs / 1000 && end > (seconds + kAMLLLengthSlackSeconds) * 1000) {
        SGLog(@"amll: %@ sheet runs to %ldms for a %lds track, not this recording", track, (long)end, (long)seconds);
        return nil;
    }
    // AMLL is a word-timed library; a sheet that only times lines still reads line by line.
    BOOL words = NO;
    for (SGKaraokeLine *line in lines) {
        if (line.words.count > 1) {
            words = YES;
            break;
        }
    }
    lyrics.synced = YES;
    lyrics.wordTimed = words;
    SGLog(@"amll: %@ — %lu %@ line(s)", track, (unsigned long)lines.count, words ? @"word timed" : @"line timed");
    return lyrics;
}

// What the library is searched for: the bare title in Simplified, and the lead artist beside it
// only when title and artist are written in the same script, since the library files a Chinese
// song under its Chinese artist and a Latin name in the term empties the search. `titleOnly` is a
// retry after such a search came back empty with the artist in it.
static NSString *amllSearchTerm(SGLyricsQuery *query, BOOL titleOnly, BOOL *withArtist) {
    NSString *bare = SGLyricsBareTitle(query.title ?: @"");
    NSString *title = SGLyricsHansTitle(bare.length ? bare : query.title ?: @"");
    NSString *lead = SGLyricsLeadArtist(query.artist ?: @"");
    BOOL artist = !titleOnly && lead.length &&
        !SGLyricsOtherScript(title, lead) && !SGLyricsOtherScript(lead, title);
    if (withArtist) *withArtist = artist;
    NSString *term = artist ? [NSString stringWithFormat:@"%@ %@", title, lead] : title;
    return [term stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// One name search and, when it finds the track's entry, that entry's sheet. `empty` in the answer
// is a search that succeeded and found nothing at all, which is what may be retried under another
// name; a search that found other songs, or a sheet that is not this recording, is a plain miss.
// A term already in `tried` is answered empty without asking again, so the walk's retries move on
// to the next name instead of repeating a request inside the same five seconds.
static void amllNameSearch(SGLyricsQuery *query, SGLyricsRequestContext *context, NSSet<NSString *> *tried,
                           BOOL titleOnly,
                           void (^done)(SGLyricsResult *result, BOOL empty, NSString *term, BOOL withArtist)) {
    BOOL withArtist = NO;
    NSString *term = amllSearchTerm(query, titleOnly, &withArtist);
    if (!term.length) {
        done(nil, NO, term, withArtist);
        return;
    }
    if ([tried containsObject:term]) {
        SGLog(@"amll: \"%@\" already searched, not asking again", term);
        done(nil, YES, term, withArtist);
        return;
    }
    SGLyricsGetJSONReplyIn(context,
                         SGLyricsURL([kAMLLAPI stringByAppendingPathComponent:@"search"], @{@"q": term}),
                         amllHeaders(), ^(id found, NSHTTPURLResponse *response) {
        NSDictionary *data = [found isKindOfClass:NSDictionary.class] ? found[@"data"] : nil;
        NSArray *items = [data isKindOfClass:NSDictionary.class] ? data[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) {
            // A 404 is the library saying it has nothing; a 200 without items is not an answer
            // that can be remembered as a miss.
            if (response.statusCode >= 200 && response.statusCode < 300) [context noteFailure:YES];
            SGLog(@"amll: search for \"%@\" answered %ld with no items", term, (long)response.statusCode);
            done(nil, NO, term, withArtist);
            return;
        }
        if (!items.count) {
            SGLog(@"amll: nothing under \"%@\"", term);
            done(nil, YES, term, withArtist);
            return;
        }
        NSDictionary *entry = amllEntry(items, query);
        if (!entry) {
            SGLog(@"amll: nothing reads as \"%@\" among %lu found", term, (unsigned long)items.count);
            done(nil, NO, term, withArtist);
            return;
        }
        SGLog(@"amll: %@ found by name as \"%@\"", amllTrack(query), [entry[@"musicNames"] firstObject]);
        amllAsk(context, @{@"id": [entry[@"id"] description]}, [NSString stringWithFormat:@"entry %@", entry[@"id"]], ^(NSString *sheet, id metadata) {
            done(sheet ? amllResult(sheet, metadata, amllTrack(query), query.seconds) : nil, NO, term, withArtist);
        });
    });
}

// The end of an ask that settled: a sheet, or a miss the library actually answered, which is
// remembered. A failure or an empty search never reaches here; those are answered by the caller,
// which knows whether a retry may still find the song.
static void amllFinish(SGLyricsQuery *query, void (^done)(SGLyricsResult *), SGLyricsResult *result) {
    if (result) SGAMLLForget(amllTrack(query));
    else {
        amllRememberMiss(query);
        query.requestContext.definiteMiss = YES;
    }
    done(result);
}

// What a child context learned about the host, carried back to the walk's context. Failure itself
// is the caller's to report, and only when nothing was found: a sheet in hand is not a failure
// because the other way in stumbled.
static void amllMergeChild(SGLyricsRequestContext *parent, SGLyricsRequestContext *child) {
    if (child.rateLimitUntil > parent.rateLimitUntil) parent.rateLimitUntil = child.rateLimitUntil;
    if (child.originUnavailable) parent.originUnavailable = YES;
    if (child.recoveryUnavailable) parent.recoveryUnavailable = YES;
    if (child.timedOut) parent.timedOut = YES;
}

static void amllAskByName(SGLyricsQuery *query, void (^done)(SGLyricsResult *), NSSet<NSString *> *tried, BOOL titleOnly);

// The continuation an empty search leaves behind: by name only, under the walk's next name for the
// track, and without the artist when the empty search carried it.
static SGLyricsAsk amllNameRetry(NSSet<NSString *> *tried, BOOL titleOnly) {
    return ^(SGLyricsQuery *again, void (^answer)(SGLyricsResult *)) {
        amllAskByName(again, answer, tried, titleOnly);
    };
}

// An empty search is remembered as a miss even though a retry may still find the song — the retry
// answers through here, not through the remembered-miss gate, and a sheet it brings back forgets
// the miss again — but it is not a definite miss while the walk may yet ask under another name.
static void amllEmptySearch(SGLyricsQuery *query, void (^done)(SGLyricsResult *),
                            NSSet<NSString *> *tried, NSString *term, BOOL withArtist, BOOL titleOnly) {
    amllRememberMiss(query);
    query.requestContext.emptyNameSearch =
        amllNameRetry([tried setByAddingObject:term], withArtist || titleOnly);
    done(nil);
}

static void amllAskByName(SGLyricsQuery *query, void (^done)(SGLyricsResult *), NSSet<NSString *> *tried, BOOL titleOnly) {
    SGLyricsRequestContext *parent = query.requestContext;
    SGLyricsRequestContext *child = [SGLyricsRequestContext childOf:parent];
    [parent onCancel:^{ [child cancelRequests]; }];
    amllNameSearch(query, child, tried, titleOnly, ^(SGLyricsResult *result, BOOL empty, NSString *term, BOOL withArtist) {
        amllMergeChild(parent, child);
        [child finishRequests];
        if (result) {
            amllFinish(query, done, result);
        } else if (child.failed) {
            // Not a catalog miss, and not remembered as one: an earlier empty search in this
            // chain may have remembered it, and a transient failure takes that back.
            SGAMLLForget(amllTrack(query));
            [parent noteFailure:YES];
            done(nil);
        } else if (empty) {
            amllEmptySearch(query, done, tried, term, withArtist, titleOnly);
        } else {
            amllFinish(query, done, nil);
        }
    });
}

SGLyricsAsk SGAMLLAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    NSString *track = amllTrack(query);
    if (!track.length && !query.title.length) {
        SGLog(@"amll: no Spotify id or name to ask with");
        query.requestContext.definiteMiss = YES;
        done(nil);
        return;
    }
    if (track.length && !query.requestContext.userInitiated &&
        [amllMisses() objectForKey:track].timeIntervalSinceNow > 0) {
        query.requestContext.definiteMiss = YES;
        done(nil);
        return;
    }
    if (!SGLyricsIsSpotifyTrackID(track)) {
        // No usable Spotify id (a local file, say): the name search is the only way in.
        if (!query.title.length) { amllFinish(query, done, nil); return; }
        amllAskByName(query, done, NSSet.set, NO);
        return;
    }
    if (!query.title.length) {
        amllAsk(query.requestContext, @{@"spotifyId": track}, [NSString stringWithFormat:@"Spotify id %@", track], ^(NSString *ttml, id metadata) {
            SGLyricsResult *result = ttml ? amllResult(ttml, metadata, track, query.seconds) : nil;
            if (result || !query.requestContext.failed) amllFinish(query, done, result);
            else done(nil);
        });
        return;
    }
    // Both ways in at once, each on its own child context: the first sheet either brings back is
    // the answer and the other request is let go, and neither way's failure keeps the other from
    // answering. Main queue throughout, as the transport delivers there.
    SGLyricsRequestContext *parent = query.requestContext;
    SGLyricsRequestContext *byID = [SGLyricsRequestContext childOf:parent];
    SGLyricsRequestContext *byName = [SGLyricsRequestContext childOf:parent];
    [parent onCancel:^{
        [byID cancelRequests];
        [byName cancelRequests];
    }];
    __block BOOL settled = NO, idDone = NO, nameDone = NO, nameEmpty = NO, nameWithArtist = NO;
    __block NSString *nameTerm = nil;
    void (^settle)(SGLyricsResult *) = ^(SGLyricsResult *result) {
        if (settled) return;
        settled = YES;
        [byID cancelRequests];
        [byName cancelRequests];
        amllMergeChild(parent, byID);
        amllMergeChild(parent, byName);
        amllFinish(query, done, result);
    };
    void (^bothMissed)(void) = ^{
        if (settled || !idDone || !nameDone) return;
        settled = YES;
        amllMergeChild(parent, byID);
        amllMergeChild(parent, byName);
        [byID finishRequests];
        [byName finishRequests];
        if (byID.failed || byName.failed) {
            // One way in never got an answer, so this is not a miss to remember, and no name
            // retry is offered: the walk does not retry a failed source under another name.
            [parent noteFailure:YES];
            done(nil);
        } else if (nameEmpty) {
            amllEmptySearch(query, done, NSSet.set, nameTerm, nameWithArtist, NO);
        } else {
            amllFinish(query, done, nil);
        }
    };
    amllAsk(byID, @{@"spotifyId": track}, [NSString stringWithFormat:@"Spotify id %@", track], ^(NSString *ttml, id metadata) {
        SGLyricsResult *result = ttml ? amllResult(ttml, metadata, track, query.seconds) : nil;
        if (result) settle(result);
        else {
            // No sheet by id, a sheet for another recording, or no answer at all: the name
            // search, already running, is the way in that remains.
            idDone = YES;
            bothMissed();
        }
    });
    amllNameSearch(query, byName, NSSet.set, NO, ^(SGLyricsResult *result, BOOL empty, NSString *term, BOOL withArtist) {
        if (result) settle(result);
        else {
            nameDone = YES;
            nameEmpty = empty;
            nameTerm = term;
            nameWithArtist = withArtist;
            bothMissed();
        }
    });
};
