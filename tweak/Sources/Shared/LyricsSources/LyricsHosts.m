#import "LyricsHosts.h"
#import <arpa/inet.h>

NSString *const SGLrcLibDefaultBase = @"https://lrclib.net";

static BOOL allowedIPv4(struct in_addr address, BOOL secure) {
    uint32_t ip = ntohl(address.s_addr);
    return ip && (secure || ip >> 24 == 127 || ip >> 24 == 10 ||
        ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8 || ip >> 22 == 0x191);
}

static BOOL allowedHost(NSString *host, BOOL secure) {
    if (!host.length || host.length > 253) return NO;
    struct in_addr v4;
    struct in6_addr v6;
    if ([host hasPrefix:@"["] && [host hasSuffix:@"]"])
        host = [host substringWithRange:NSMakeRange(1, host.length - 2)];
    if (inet_pton(AF_INET6, host.UTF8String, &v6) == 1) {
        if (IN6_IS_ADDR_V4MAPPED(&v6)) {
            memcpy(&v4, v6.s6_addr + 12, sizeof(v4));
            return allowedIPv4(v4, secure);
        }
        return !IN6_IS_ADDR_UNSPECIFIED(&v6) && (secure || IN6_IS_ADDR_LOOPBACK(&v6) || (v6.s6_addr[0] & 0xfe) == 0xfc);
    }
    if (inet_pton(AF_INET, host.UTF8String, &v4) == 1) return allowedIPv4(v4, secure);
    if (!secure && ![host isEqual:@"localhost"] && ![host hasSuffix:@".local"]) return NO;
    if ([host rangeOfString:@"^[0-9.]+$" options:NSRegularExpressionSearch].location != NSNotFound) return NO;
    for (NSString *label in [host componentsSeparatedByString:@"."])
        if (!label.length || label.length > 63 || [label hasPrefix:@"-"] || [label hasSuffix:@"-"] ||
            [label rangeOfString:@"[^a-z0-9-]" options:NSRegularExpressionSearch].location != NSNotFound) return NO;
    return YES;
}

NSString *SGLrcLibNormalizeBase(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 2048) return nil;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || [text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound ||
        [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound || [text containsString:@"\\"]) return nil;
    NSURLComponents *url = [NSURLComponents componentsWithString:text];
    NSString *scheme = url.scheme.lowercaseString;
    BOOL secure = [scheme isEqual:@"https"];
    if ((!secure && ![scheme isEqual:@"http"]) || !url.URL || !url.host.length ||
        url.user || url.password || url.query || url.fragment) return nil;
    NSString *authority = [[text substringFromIndex:scheme.length + 3] componentsSeparatedByString:@"/"].firstObject;
    if ([authority containsString:@"%"] || [authority hasSuffix:@":"] ||
        (url.port && (url.port.integerValue < 1 || url.port.integerValue > 65535))) return nil;
    NSString *host = url.host.lowercaseString;
    if (!allowedHost(host, secure)) return nil;
    NSString *path = url.percentEncodedPath;
    while ([path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
    if ([path containsString:@"//"]) return nil;
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        NSString *decoded = part.stringByRemovingPercentEncoding;
        if (!decoded || [decoded isEqual:@"."] || [decoded isEqual:@".."] ||
            [decoded rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\%"]].location != NSNotFound ||
            [decoded rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [decoded rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return nil;
    }
    url.scheme = scheme;
    url.host = host;
    url.percentEncodedPath = path;
    if (url.port.integerValue == (secure ? 443 : 80)) url.port = nil;
    return url.string.length <= 2048 ? url.string : nil;
}

NSString *SGLrcLibMirror(void) {
    NSString *base = SGLrcLibNormalizeBase([NSUserDefaults.standardUserDefaults objectForKey:SGKeyLrcLibBaseURL]);
    return [base isEqual:SGLrcLibDefaultBase] ? nil : base;
}

BOOL SGLrcLibMirrorURL(NSURL *url) {
    NSString *base = SGLrcLibMirror();
    if (!base || url.fragment || url.user || url.password) return NO;
    NSString *prefix = [base stringByAppendingString:@"/api/"];
    NSString *address = [url.absoluteString componentsSeparatedByString:@"?"].firstObject;
    if (![address hasPrefix:prefix]) return NO;
    NSString *route = [address substringFromIndex:prefix.length];
    return [route rangeOfString:@"^(get(-cached|/[0-9]+)?|search)$" options:NSRegularExpressionSearch].location != NSNotFound;
}

static NSString *const kBiniFileHost = @"lrc.red";
static NSString *const kLyricsRequestOrigin = @"Retrine.Lyrics.RequestOrigin";
// ALSong is the only built-in plain HTTP provider.
static NSString *const kAlsongHost = @"lyrics.alsong.co.kr";

static BOOL builtInURL(NSURL *url) {
    NSString *scheme = url.scheme.lowercaseString, *host = url.host.lowercaseString;
    if (!host || url.user || url.password) return NO;
    if ([scheme isEqualToString:@"http"])
        return [host isEqualToString:kAlsongHost] && (!url.port || url.port.integerValue == 80);
    return [scheme isEqualToString:@"https"] && (!url.port || url.port.integerValue == 443) &&
        [SGLyricsProviderHosts() containsObject:host];
}
BOOL SGLyricsProviderURLAllowed(NSURL *url) {
    return builtInURL(url) || SGLrcLibMirrorURL(url);
}
void SGLyricsMarkRequest(NSMutableURLRequest *request) {
    [NSURLProtocol removePropertyForKey:kLyricsRequestOrigin inRequest:request];
    if (SGLyricsProviderURLAllowed(request.URL))
        [NSURLProtocol setProperty:request.URL.absoluteString forKey:kLyricsRequestOrigin inRequest:request];
}
BOOL SGLyricsRequestIsMarked(NSURLRequest *request) {
    return [[NSURLProtocol propertyForKey:kLyricsRequestOrigin inRequest:request] isEqual:request.URL.absoluteString] &&
        SGLyricsProviderURLAllowed(request.URL);
}
BOOL SGLrcLibLocalRequest(NSURLRequest *request) {
    return [request.URL.scheme isEqual:@"http"] &&
        [[NSURLProtocol propertyForKey:kLyricsRequestOrigin inRequest:request] isEqual:request.URL.absoluteString] &&
        allowedHost(request.URL.host.lowercaseString, NO);
}
BOOL SGLyricsBiniFileURLAllowed(NSURL *url) {
    return builtInURL(url) && [url.host.lowercaseString isEqualToString:kBiniFileHost];
}

NSSet<NSString *> *SGLyricsBlockedProviderHosts(void) {
    // Genius.m and SGGeniusSearchURL: search and song embeds share this host.
    static NSSet *hosts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ hosts = [NSSet setWithObject:@"genius.com"]; });
    return hosts;
}

NSArray<NSString *> *SGLyricsPlusHosts(void) {
    return @[@"lyricsplus.binimum.org", @"lyricsplus.prjktla.my.id", @"lyrics.geeked.wtf"];
}

static NSDictionary<NSString *, NSArray<NSString *> *> *providerHosts(void) {
    static NSDictionary *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalog = @{
            @"binilyrics": @[kBiniFileHost, @"lyrics-api.binimum.org"],
            @"amll": @[@"api.amll.dev"],
            @"lyricsplus": SGLyricsPlusHosts(),
            @"bugs": @[@"music.bugs.co.kr", @"m.bugs.co.kr"],
            @"alsong": @[kAlsongHost, @"itunes.apple.com"],
            @"deezer": @[@"auth.deezer.com", @"pipe.deezer.com", @"api.deezer.com"],
            @"genie": @[@"www.genie.co.kr", @"dn.genie.co.kr"],
            @"kugou": @[@"krcs.kugou.com", @"lyrics.kugou.com"],
            @"lrclib": @[@"lrclib.net"],
            @"open-lyrics": @[@"itunes.apple.com", @"api.liriqo-alfarrizi.my.id", @"api.lrcmux.dev", @"lyrics.paxsenix.org"],
            @"musixmatch": @[@"apic-appmobile.musixmatch.com"],
            @"netease": @[@"music.163.com"],
            @"petitlyrics": @[@"p1.petitlyrics.com"],
            @"qqmusic": @[@"c.y.qq.com", @"u.y.qq.com"],
            @"spicylyrics": @[@"api.spicylyrics.org"],
            @"unison": @[@"unison.boidu.dev"],
            @"genius": SGLyricsBlockedProviderHosts().allObjects,
        };
    });
    return catalog;
}

NSArray<NSString *> *SGLyricsHostsForProvider(NSString *key) {
    NSArray *hosts = providerHosts()[key];
    if ([key isEqual:@"lrclib"]) {
        NSString *base = SGLrcLibMirror();
        NSString *mirror = base ? [NSURL URLWithString:base].host.lowercaseString : nil;
        if (mirror) return [hosts arrayByAddingObject:[SGLyricsProviderHosts() containsObject:mirror] ? base : mirror];
    }
    return hosts;
}

NSSet<NSString *> *SGLyricsProviderHosts(void) {
    static NSSet *hosts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet *all = [NSMutableSet set];
        for (NSArray *group in providerHosts().allValues) [all addObjectsFromArray:group];
        hosts = [all copy];
    });
    return hosts;
}
