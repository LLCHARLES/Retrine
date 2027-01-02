#import "LyricsWriters.h"
#import "LyricsSources.h"

static void sgAddWriter(NSMutableOrderedSet<NSString *> *names, id value) {
    NSString *name = SGLyricsWriterName(value);
    if (name && names.count < SGLyricsMaxWriters) [names addObject:name];
}

static NSArray<NSString *> *sgSplitWriters(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 8192) return @[];
    static NSCharacterSet *separators;
    static NSRegularExpression *missing;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        separators = [NSCharacterSet characterSetWithCharactersInString:@"/／、,，;；\r\n"];
        missing = [NSRegularExpression regularExpressionWithPattern:@"(?:^|(?<=[/／、,，;；\\r\\n]))\\h*N\\h*[/／]\\h*A\\h*(?=$|[/／、,，;；\\r\\n])"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    text = [missing stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    for (NSString *part in [text componentsSeparatedByCharactersInSet:separators]) sgAddWriter(names, part);
    return names.array;
}

NSArray<NSString *> *SGLyricsWriterNamesExact(id value) {
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) sgAddWriter(names, item);
    } else sgAddWriter(names, value);
    return names.array;
}

NSArray<NSString *> *SGLyricsWriterNames(id value) {
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    NSArray *items = [value isKindOfClass:NSArray.class] ? (NSArray *)value : @[value ?: NSNull.null];
    for (id item in items) {
        if ([item isKindOfClass:NSString.class]) {
            for (NSString *name in sgSplitWriters(item)) {
                if (names.count >= SGLyricsMaxWriters) break;
                [names addObject:name];
            }
        } else sgAddWriter(names, item);
        if (names.count >= SGLyricsMaxWriters) break;
    }
    return names.array;
}

NSArray<NSString *> *SGLyricsMetadataWriters(id metadata) {
    id value = SGLyricsField(metadata, @"lyricists") ?: SGLyricsField(metadata, @"lyricist");
    return [value isKindOfClass:NSArray.class] ? SGLyricsWriterNamesExact(value) : SGLyricsWriterNames(value);
}

NSString *SGLyricsWritersJoined(NSArray<NSString *> *names, NSString *language) {
    names = SGLyricsWriterNamesExact(names);
    if (!names.count) return nil;
    if (names.count == 1) return names.firstObject;
    NSString *separator = [language.lowercaseString hasPrefix:@"zh"] ? @"、" : @", ";
    return [names componentsJoinedByString:separator];
}

static const NSUInteger kOpeningRows = 24;

NSArray<NSString *> *SGLyricsWritersFromLRC(NSString *lrc) {
    if (![lrc isKindOfClass:NSString.class] || !lrc.length || lrc.length > 1024 * 1024) return @[];
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    NSMutableArray *opening = [NSMutableArray array];
    for (NSString *raw in [lrc componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *row = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([row hasPrefix:@"\ufeff"]) row = [row substringFromIndex:1];
        NSUInteger pos = 0;
        // Several ID tags can share one line ("[ti:…][ar:…][lr:…]"), so walk every bracket
        // before the first timestamp/lyric rather than reading only the first tag.
        while (pos < row.length && names.count < SGLyricsMaxWriters) {
            unichar c = [row characterAtIndex:pos];
            if ([NSCharacterSet.whitespaceCharacterSet characterIsMember:c]) { pos++; continue; }
            BOOL fullWidth = c == 0x3010;   // 【
            if (c != '[' && !fullWidth) break;
            NSRange search = NSMakeRange(pos + 1, row.length - pos - 1);
            NSRange close = [row rangeOfString:fullWidth ? @"】" : @"]" options:0 range:search];
            if (close.location == NSNotFound || close.location - pos > 2048) break;
            NSString *tag = [row substringWithRange:NSMakeRange(pos + 1, close.location - pos - 1)];
            pos = NSMaxRange(close);
            NSRange colon = [tag rangeOfString:@":"];
            if (colon.location == NSNotFound) colon = [tag rangeOfString:@"："];
            if (colon.location == NSNotFound) continue;
            NSString *key = [[tag substringToIndex:colon.location]
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
            // [au:] is the song's author and may be its composer; only [lr:] is the lyricist.
            if (![key isEqual:@"lr"]) {
                if ([key rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound &&
                    ![@[@"ti", @"ar", @"au", @"by", @"al", @"offset", @"length", @"re", @"ve"] containsObject:key]) {
                    pos = search.location - 1;
                    break;
                }
                continue;
            }
            NSString *value = [tag substringFromIndex:NSMaxRange(colon)];
            for (NSString *name in SGLyricsWriterNames(value)) {
                if (names.count >= SGLyricsMaxWriters) break;
                [names addObject:name];
            }
        }
        if (pos < row.length && opening.count < kOpeningRows) [opening addObject:[row substringFromIndex:pos]];
    }
    return names.count ? names.array : SGLyricsWritersFromCredits(opening, NSMakeRange(NSNotFound, 0));
}

static NSRegularExpression *sgCreditLabels(void) {
    static NSRegularExpression *labels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Only the first capture names lyricists. Other roles end the preceding list.
        labels = [NSRegularExpression regularExpressionWithPattern:
            @"(?:^|[\\s/／（(,，、;；])(?:(lyrics(?:\\s+by)?|lyricists?|words\\s+by|(?:words|lyrics)\\s*(?:and|&)\\s*music(?:\\s+by)?|music\\s*(?:and|&)\\s*(?:lyrics|words)(?:\\s+by)?|作[词詞]作曲|[词詞]曲(?:作者)?|作[词詞][人家者]?|[词詞]作[者家]|填[词詞]人?|[詞词]|작사)"
            @"|written\\s+by|composers?|composed\\s+by|music(?:\\s+by)?|producers?|produced\\s+by|arrangers?|arranged\\s+by|作曲|曲|編曲|编曲|演唱|歌手|작곡|편곡)\\s*[:：]"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    return labels;
}

NSArray<NSString *> *SGLyricsWritersFromLines(NSArray *lines) {
    NSMutableArray *rows = [NSMutableArray array];
    for (id item in lines) {
        if (rows.count == kOpeningRows) break;
        [rows addObject:SGKaraokeLineText(item) ?: @""];
    }
    return SGLyricsWritersFromCredits(rows, NSMakeRange(NSNotFound, 0));
}

NSArray<NSString *> *SGLyricsWritersFromCredits(NSArray<NSString *> *rows, NSRange sung) {
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    BOOL stripped = sung.location != NSNotFound;
    BOOL mayBeTitle = YES;
    for (NSUInteger index = 0; index < rows.count && names.count < SGLyricsMaxWriters; index++) {
        if (stripped && NSLocationInRange(index, sung)) continue;
        NSString *row = rows[index];
        NSString *text = [row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length) continue;
        // A credit row can be wrapped in brackets by some LRC producers.
        if ((text.length > 2) && (([text hasPrefix:@"["] && [text hasSuffix:@"]"]) || ([text hasPrefix:@"【"] && [text hasSuffix:@"】"])))
            text = [[text substringWithRange:NSMakeRange(1, text.length - 2)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSArray<NSTextCheckingResult *> *labels = [sgCreditLabels() matchesInString:text options:0 range:NSMakeRange(0, text.length)];
        // A provider's stripped rows can start with other roles we don't need to recognize.
        if (!stripped && (!labels.count || labels.firstObject.range.location)) {
            if ([text rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location == NSNotFound) continue;
            if (!mayBeTitle) break;
            mayBeTitle = NO;
            continue;
        }
        mayBeTitle = NO;
        for (NSUInteger i = 0; i < labels.count; i++) {
            if ([labels[i] rangeAtIndex:1].location == NSNotFound) continue;
            NSUInteger start = NSMaxRange(labels[i].range);
            NSUInteger end = i + 1 < labels.count ? labels[i + 1].range.location : text.length;
            NSString *value = [text substringWithRange:NSMakeRange(start, end - start)];
            for (NSString *name in SGLyricsWriterNames(value)) {
                if (names.count >= SGLyricsMaxWriters) break;
                [names addObject:name];
            }
        }
    }
    return names.array;
}

static NSString *sgRoleKey(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [(NSString *)value lowercaseString];
    NSMutableString *key = [NSMutableString stringWithCapacity:text.length];
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if ([NSCharacterSet.letterCharacterSet characterIsMember:c]) [key appendFormat:@"%C", c];
    }
    return key;
}

static BOOL sgNamesLyricist(NSString *value) {
    NSString *key = sgRoleKey(value);
    if (!key.length) return NO;
    return [key rangeOfString:@"lyric"].location != NSNotFound ||
        [key rangeOfString:@"作词"].location != NSNotFound ||
        [key rangeOfString:@"作詞"].location != NSNotFound ||
        [key rangeOfString:@"填词"].location != NSNotFound ||
        [key rangeOfString:@"填詞"].location != NSNotFound ||
        [key rangeOfString:@"词作"].location != NSNotFound ||
        [key rangeOfString:@"詞作"].location != NSNotFound ||
        [key rangeOfString:@"词曲"].location != NSNotFound ||
        [key rangeOfString:@"詞曲"].location != NSNotFound ||
        [key rangeOfString:@"작사"].location != NSNotFound;
}

NSArray<NSString *> *SGLyricsWritersFromSpotifyCredits(id root) {
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    id candidates[] = {root, [root isKindOfClass:NSDictionary.class] ? root[@"credits"] : nil,
        [root isKindOfClass:NSDictionary.class] ? root[@"trackCredits"] : nil,
        [root isKindOfClass:NSDictionary.class] ? root[@"body"] : nil};
    for (NSUInteger i = 0; i < sizeof(candidates) / sizeof(*candidates); i++) {
        id container = candidates[i];
        if (![container isKindOfClass:NSDictionary.class]) continue;
        NSArray *roles = [container[@"roleCredits"] isKindOfClass:NSArray.class] ? container[@"roleCredits"] : nil;
        if (!roles) continue;
        for (id rawRole in roles) {
            NSDictionary *role = [rawRole isKindOfClass:NSDictionary.class] ? rawRole : nil;
            if (![role isKindOfClass:NSDictionary.class]) continue;
            // Spotify groups writers under a broad "Writers" role and puts the fine-grained
            // "composer" / "lyricist" role on each artist's subroles. The Spotify UI shows that
            // subrole, so a person can read "Lyricist" there while the group title is only
            // "Writers". Fall back to roleTitle only when subroles do not decide the artist.
            BOOL roleIsLyricist = sgNamesLyricist(role[@"roleTitle"]);
            id artists = role[@"artists"];
            for (id artist in [artists isKindOfClass:NSArray.class] ? (NSArray *)artists : @[]) {
                BOOL writer = roleIsLyricist;
                if (!writer && [artist isKindOfClass:NSDictionary.class]) {
                    id subroles = artist[@"subroles"];
                    for (id subrole in [subroles isKindOfClass:NSArray.class] ? (NSArray *)subroles : @[]) {
                        if (sgNamesLyricist(subrole)) { writer = YES; break; }
                    }
                }
                if (!writer) continue;
                id name = [artist isKindOfClass:NSDictionary.class] ? (artist[@"name"] ?: artist[@"displayName"]) : artist;
                sgAddWriter(names, name);
                if (names.count >= SGLyricsMaxWriters) break;
            }
        }
        if (names.count) break;   // the first shape that carried credits is the answer
    }
    return names.array;
}
