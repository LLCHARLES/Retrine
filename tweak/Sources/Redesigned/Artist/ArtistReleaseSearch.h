#import <Foundation/Foundation.h>

static inline NSString *SGRFoldReleaseText(NSString *text) {
    return [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
}

static inline NSArray<NSString *> *SGRReleaseTokens(NSString *query) {
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *part in [SGRFoldReleaseText(query) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (part.length) [tokens addObject:part];
    return tokens;
}

static inline BOOL SGRReleaseContainsTokens(NSString *folded, NSArray<NSString *> *tokens) {
    for (NSString *token in tokens) if (![folded containsString:token]) return NO;
    return YES;
}

static inline NSString *SGRHiddenReleaseTitle(NSString *title, NSString *uri) {
    return title.length ? title : uri;
}

static inline BOOL SGRHiddenReleaseMatches(NSString *title, NSString *detail, NSArray<NSString *> *tokens) {
    return SGRReleaseContainsTokens(SGRFoldReleaseText(detail.length ? [NSString stringWithFormat:@"%@ %@", title, detail] : title), tokens);
}
