#import <Foundation/Foundation.h>

static inline NSString *SGLyricsDecodeEntities(NSString *text) {
    if (![text containsString:@"&"]) return text;
    static NSDictionary<NSString *, NSString *> *named;
    static NSRegularExpression *entities;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        named = @{@"quot": @"\"", @"apos": @"'", @"lt": @"<", @"gt": @">", @"nbsp": @" ", @"amp": @"&"};
        entities = [NSRegularExpression regularExpressionWithPattern:@"&([a-z]+|#(?:[xX][0-9a-fA-F]+|[0-9]+));"
            options:0 error:nil];
    });
    NSMutableString *out = [NSMutableString string];
    NSUInteger cursor = 0;
    for (NSTextCheckingResult *match in [entities matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *key = [text substringWithRange:[match rangeAtIndex:1]];
        NSString *value = named[key];
        if ([key hasPrefix:@"#"]) {
            BOOL hex = [key hasPrefix:@"#x"] || [key hasPrefix:@"#X"];
            unsigned long code = strtoul([key substringFromIndex:hex ? 2 : 1].UTF8String, NULL, hex ? 16 : 10);
            if (!code || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) continue;
            UTF32Char scalar = (UTF32Char)code;
            value = [[NSString alloc] initWithBytes:&scalar length:sizeof(scalar) encoding:NSUTF32LittleEndianStringEncoding];
        }
        if (!value) continue;
        [out appendString:[text substringWithRange:NSMakeRange(cursor, match.range.location - cursor)]];
        [out appendString:value];
        cursor = NSMaxRange(match.range);
    }
    if (!cursor) return text;
    [out appendString:[text substringFromIndex:cursor]];
    return out;
}
