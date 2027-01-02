#import "LyricsSources.h"

static inline BOOL SGLyricsBackingOpener(unichar c) {
    return c == '(' || c == 0xFF08;
}

static inline SGKaraokeLine *SGLyricsCleanBacking(SGKaraokeLine *line) {
    NSString *first = line.words.firstObject.text;
    if (!first.length || !SGLyricsBackingOpener([first characterAtIndex:0])) return line;
    NSString *text = SGKaraokeLineText(line);
    NSMutableArray<NSNumber *> *stack = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSNumber *> *pairs = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (SGLyricsBackingOpener(c)) [stack addObject:@(i)];
        else if (c == ')' || c == 0xFF09) {
            NSNumber *open = stack.lastObject;
            if (!open || [text characterAtIndex:open.unsignedIntegerValue] != c - 1) return line;
            pairs[open] = @(i);
            [stack removeLastObject];
        }
    }
    if (stack.count) return line;

    // Keep the innermost group, even if it covers just the start of the backing lyric.
    NSUInteger start = 0, end = text.length;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    while ([pairs[@(start)] isEqual:@(end - 1)]) {
        NSUInteger inner = start + 1;
        while (inner < end - 1 && [space characterIsMember:[text characterAtIndex:inner]]) inner++;
        if (!pairs[@(inner)]) break;
        start = inner;
        end--;
        while ([space characterIsMember:[text characterAtIndex:end - 1]]) end--;
    }
    if (!start) return line;
    NSRange kept = NSMakeRange(start, end - start);
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSUInteger cursor = 0;
    for (SGKaraokeWord *word in line.words) {
        if (cursor && !word.joined) cursor++;
        NSRange token = NSMakeRange(cursor, word.text.length);
        cursor = NSMaxRange(token);
        NSRange overlap = NSIntersectionRange(token, kept);
        if (!overlap.length) continue;
        if (overlap.length != token.length) word.text = [text substringWithRange:overlap];
        [words addObject:word];
    }
    words.firstObject.joined = NO;
    line.words = words;
    return line;
}
