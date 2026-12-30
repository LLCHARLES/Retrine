#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <Network/Network.h>
#import "../harness-fail.h"
#define SecTaskCreateFromSelf fixtureTask
#define SecTaskCopyValueForEntitlement fixtureEntitlement
#import "App/About/Updater/SGUpdaterAccess.h"
#undef SecTaskCopyValueForEntitlement
#undef SecTaskCreateFromSelf

@interface OTAFixtureBundle : NSBundle
@end
@implementation OTAFixtureBundle
+ (NSBundle *)mainBundle { return [self new]; }
- (NSString *)bundleIdentifier { return @"net.example.app"; }
@end

static NSString *entitlement;
static NSData *stored;
static BOOL readOnly;
static NSData *reply;
static id anchor;
static NSArray *expected;
static NSDate *verifyDate;

SecTaskRef fixtureTask(CFAllocatorRef allocator) {
    return (SecTaskRef)CFRetain(kCFBooleanTrue);
}

CFTypeRef fixtureEntitlement(SecTaskRef task, CFStringRef name, CFErrorRef *error) {
    if (!CFEqual(name, CFSTR("application-identifier"))) {
        HARNESS_CHECK(CFEqual(name, CFSTR("com.apple.developer.team-identifier")) || CFEqual(name, CFSTR("keychain-access-groups")));
        return NULL;
    }
    return CFBridgingRetain(entitlement);
}

static void checkScope(CFDictionaryRef attributes) {
    NSDictionary *query = (__bridge NSDictionary *)attributes;
    HARNESS_CHECK(entitlement);
    HARNESS_CHECK([query[(__bridge id)kSecAttrAccessGroup] isEqual:@"TEAM012345.net.example.app"]);
    HARNESS_CHECK([query[(__bridge id)kSecAttrSynchronizable] isEqual:@NO]);
}

static OSStatus lookup(CFDictionaryRef query, CFTypeRef *out) {
    checkScope(query);
    if (!stored) return errSecItemNotFound;
    *out = CFBridgingRetain(stored);
    return errSecSuccess;
}

static OSStatus save(CFDictionaryRef query, CFDictionaryRef values, BOOL inserting) {
    checkScope(query);
    if (readOnly) return errSecInteractionNotAllowed;
    if (inserting && stored) return errSecDuplicateItem;
    if (!inserting && !stored) return errSecItemNotFound;
    NSDictionary *data = (__bridge NSDictionary *)values;
    HARNESS_CHECK([data[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly]);
    stored = data[(__bridge id)kSecValueData];
    return errSecSuccess;
}

static OSStatus discard(CFDictionaryRef query) {
    checkScope(query);
    stored = nil;
    return errSecSuccess;
}

@interface FixtureProtocol : NSURLProtocol
@end
@implementation FixtureProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    HARNESS_CHECK([self.request.URL.absoluteString isEqual:@"https://retrine.app/api/v1/loopback-tls.json"]);
    HARNESS_CHECK(reply);
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:reply.length ? 200 : 503
                                                           HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:reply];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

@interface NSURLSessionConfiguration (OTA)
+ (NSURLSessionConfiguration *)fixtureConfiguration;
@end
@implementation NSURLSessionConfiguration (OTA)
+ (NSURLSessionConfiguration *)fixtureConfiguration {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.protocolClasses = @[FixtureProtocol.class];
    return config;
}
@end

static BOOL supplyIssuer;

static OSStatus createTrust(CFArrayRef certificates, SecPolicyRef policy, SecTrustRef *trust) {
    NSArray *chain = (__bridge NSArray *)certificates;
    if (supplyIssuer) chain = [chain arrayByAddingObject:expected.lastObject];
    return SecTrustCreateWithCertificates((__bridge CFArrayRef)chain, policy, trust);
}

static bool evaluate(SecTrustRef trust, CFErrorRef *error) {
    if (anchor) HARNESS_CHECK(!SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef)@[anchor]));
    if (verifyDate) HARNESS_CHECK(!SecTrustSetVerifyDate(trust, (__bridge CFDateRef)verifyDate));
    bool valid = SecTrustEvaluateWithError(trust, error);
    if (supplyIssuer) HARNESS_CHECK(valid);
    return valid;
}

static nw_listener_t listenLocal(nw_parameters_t parameters) {
    HARNESS_CHECK(nw_parameters_get_required_interface_type(parameters) == nw_interface_type_loopback);
    nw_endpoint_t local = nw_parameters_copy_local_endpoint(parameters);
    HARNESS_CHECK(local);
    const char *address = nw_endpoint_get_hostname(local);
    HARNESS_CHECK(address && !strcmp(address, "127.0.0.1"));
    return nw_listener_create(parameters);
}

static void verifyServer(sec_protocol_options_t options, const char *name) {
    HARNESS_CHECK(!strcmp(name, "local.retrine.app"));
    sec_protocol_options_set_tls_server_name(options, name);
    sec_protocol_options_set_verify_block(options,
        ^(sec_protocol_metadata_t metadata, sec_trust_t peer, sec_protocol_verify_complete_t complete) {
            NSMutableArray *sent = [NSMutableArray array];
            HARNESS_CHECK(sec_protocol_metadata_access_peer_certificate_chain(metadata, ^(sec_certificate_t cert) {
                [sent addObject:CFBridgingRelease(sec_certificate_copy_ref(cert))];
            }));
            HARNESS_CHECK([sent isEqual:expected]);
            SecTrustRef trust = sec_trust_copy_ref(peer);
            HARNESS_CHECK(trust && !SecTrustSetNetworkFetchAllowed(trust, false));
            HARNESS_CHECK(evaluate(trust, NULL));
            CFRelease(trust);
            complete(true);
        }, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0));
}

#define NSBundle OTAFixtureBundle
#define ephemeralSessionConfiguration fixtureConfiguration
#define SecTrustEvaluateWithError evaluate
#define SecTrustCreateWithCertificates createTrust
#define nw_listener_create listenLocal
#define sec_protocol_options_set_tls_server_name verifyServer
#define SecItemDelete discard
#define SecItemCopyMatching lookup
#define SecItemAdd(attributes, out) save(attributes, attributes, YES)
#define SecItemUpdate(query, values) save(query, values, NO)
#import "App/About/Updater/SGUpdaterOTA.m"
#undef SecItemDelete
#undef sec_protocol_options_set_tls_server_name
#undef nw_listener_create
#undef SecTrustEvaluateWithError
#undef SecTrustCreateWithCertificates
#undef ephemeralSessionConfiguration
#undef SecItemUpdate
#undef SecItemAdd
#undef SecItemCopyMatching
#undef NSBundle

void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"Unexpected presentation"); }

static NSDictionary *plist(NSData *data) {
    HARNESS_CHECK(data.length);
    return [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil];
}

static NSData *json(id value) {
    return [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
}

static void expiresIn(NSMutableDictionary *bundle, NSInteger days) {
    NSDate *date = [NSDate dateWithTimeIntervalSinceNow:days * 86400];
    bundle[@"expires"] = [[NSISO8601DateFormatter new] stringFromDate:date];
    bundle[@"expires_unix"] = @((long long)date.timeIntervalSince1970);
}

static id certificate(NSData *der) {
    id cert = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)der));
    HARNESS_CHECK(cert);
    return cert;
}

static void checkAnswers(void) {
    struct sockaddr_in local = {.sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    struct sockaddr_in other = {.sin_addr.s_addr = htonl(0xc0000201)};
    struct sockaddr_in6 v6 = {0};
    struct addrinfo first = {.ai_family = AF_INET, .ai_addr = (struct sockaddr *)&local};
    struct addrinfo second = {.ai_family = AF_INET, .ai_addr = (struct sockaddr *)&other};
    HARNESS_CHECK(localAnswers(&first));
    first.ai_next = &second;
    HARNESS_CHECK(!localAnswers(&first));
    second.ai_family = AF_INET6;
    second.ai_addr = (struct sockaddr *)&v6;
    HARNESS_CHECK(inet_pton(AF_INET6, "64:ff9b::7f00:1", &v6.sin6_addr) == 1);
    HARNESS_CHECK(localAnswers(&first));
    HARNESS_CHECK(!localAnswers(&second));
    HARNESS_CHECK(inet_pton(AF_INET6, "::ffff:7f00:1", &v6.sin6_addr) == 1);
    HARNESS_CHECK(localAnswers(&first));
    HARNESS_CHECK(inet_pton(AF_INET6, "2001:db8::7f00:1", &v6.sin6_addr) == 1);
    HARNESS_CHECK(!localAnswers(&first));
}

static sec_identity_t checkCredentials(void) {
    NSData *leaf = [NSData dataWithContentsOfFile:@"leaf.der"];
    NSData *intermediate = [NSData dataWithContentsOfFile:@"intermediate.der"];
    expected = @[certificate(leaf), certificate(intermediate)];
    NSData *der = [NSData dataWithContentsOfFile:@"key.der"];
    // SEC1 ECPrivateKey: 32-byte private octet string followed by curve ID and uncompressed public point.
    HARNESS_CHECK(der.length == 121);
    NSMutableData *key = [[der subdataWithRange:NSMakeRange(56, 65)] mutableCopy];
    [key appendData:[der subdataWithRange:NSMakeRange(7, 32)]];
    NSMutableDictionary *bundle = [@{@"host":@"local.retrine.app", @"version":@1, @"key":[key base64EncodedStringWithOptions:0],
                                    @"leaf":[leaf base64EncodedStringWithOptions:0],
                                    @"intermediates":@[[intermediate base64EncodedStringWithOptions:0]]} mutableCopy];
    expiresIn(bundle, 45);
    NSData *valid = json(bundle);
    HARNESS_CHECK(!trustedIdentity(valid, NULL));
    NSData *root = [NSData dataWithContentsOfFile:@"root.der"];
    anchor = certificate(root);
    HARNESS_CHECK(trustedIdentity(valid, NULL));
    NSMutableDictionary *incomplete = [bundle mutableCopy];
    incomplete[@"intermediates"] = @[[root base64EncodedStringWithOptions:0]];
    supplyIssuer = YES;
    HARNESS_CHECK(!trustedIdentity(json(incomplete), NULL));
    supplyIssuer = NO;
    verifyDate = [NSDate dateWithTimeIntervalSinceNow:31 * 86400];
    HARNESS_CHECK(!trustedIdentity(valid, NULL));
    verifyDate = nil;
    ((uint8_t *)key.mutableBytes)[96] ^= 1;
    id other = CFBridgingRelease(SecKeyCreateRandomKey((__bridge CFDictionaryRef)keyAttributes(), NULL));
    HARNESS_CHECK(other);
    NSData *mismatch = CFBridgingRelease(SecKeyCopyExternalRepresentation((__bridge SecKeyRef)other, NULL));
    for (NSDictionary *change in @[@{@"version":@2}, @{@"version":@YES}, @{@"host":@"other.example"},
                                   @{@"expires":NSNull.null}, @{@"expires_unix":@"1"}, @{@"leaf":@[]},
                                   @{@"intermediates":@{}}, @{@"intermediates":@[NSNull.null]}, @{@"key":@1},
                                   @{@"key":[mismatch base64EncodedStringWithOptions:0]}, @{@"key":[key base64EncodedStringWithOptions:0]}]) {
        NSMutableDictionary *bad = [bundle mutableCopy];
        [bad addEntriesFromDictionary:change];
        HARNESS_CHECK(!trustedIdentity(json(bad), NULL));
    }
    HARNESS_CHECK(!trustedIdentity(json(@[]), NULL));
    NSProgress *progress = [NSProgress progressWithTotalUnitCount:1];
    reply = valid;
    HARNESS_CHECK(credentials(progress, NO) && !stored);
    entitlement = @"TEAM012345.net.example.app";
    readOnly = YES;
    HARNESS_CHECK(credentials(progress, NO) && !stored);
    readOnly = NO;
    stored = [NSPropertyListSerialization dataWithPropertyList:@{@"expires":NSDate.distantFuture, @"root":leaf}
                                                       format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    reply = NSData.data;
    HARNESS_CHECK(!credentials(progress, NO) && !stored);
    expiresIn(bundle, -1);
    stored = json(bundle);
    HARNESS_CHECK(!credentials(progress, NO) && !stored);
    NSMutableData *oversize = [valid mutableCopy];
    [oversize appendData:[[@"" stringByPaddingToLength:65536 withString:@" " startingAtIndex:0] dataUsingEncoding:NSUTF8StringEncoding]];
    reply = oversize;
    HARNESS_CHECK(!credentials(progress, NO) && !stored);
    expiresIn(bundle, 1);
    reply = json(bundle);
    HARNESS_CHECK(credentials(progress, NO) && [stored isEqual:reply]);
    reply = NSData.data;
    HARNESS_CHECK(credentials(progress, NO));
    reply = valid;
    HARNESS_CHECK(credentials(progress, NO) && [stored isEqual:valid]);
    reply = nil;
    HARNESS_CHECK(credentials(progress, NO));
    reply = json(bundle);
    HARNESS_CHECK(credentials(progress, YES) && [stored isEqual:reply]);
    return trustedIdentity(valid, NULL);
}

static NSString *headers(SGOTAResponse *response) {
    HARNESS_CHECK(response.header.length);
    return [[NSString alloc] initWithData:response.header encoding:NSASCIIStringEncoding];
}

static void checkRoutes(SGOTARoutes *routes, NSURL *install) {
    NSURLComponents *link = [NSURLComponents componentsWithURL:install resolvingAgainstBaseURL:NO];
    HARNESS_CHECK([link.scheme isEqual:@"itms-services"]);
    HARNESS_CHECK(link.queryItems.count >= 2);
    HARNESS_CHECK([link.queryItems[0].name isEqual:@"action"] && [link.queryItems[0].value isEqual:@"download-manifest"]);
    HARNESS_CHECK([link.queryItems[1].name isEqual:@"url"] && link.queryItems[1].value.length);
    NSURL *manifest = [NSURL URLWithString:link.queryItems[1].value];
    HARNESS_CHECK([manifest.scheme isEqual:@"https"] && [manifest.host isEqual:@"local.retrine.app"] && manifest.port.intValue);
    SGOTAResponse *response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", manifest.path]];
    NSDictionary *item = [plist(response.body)[@"items"] firstObject];
    NSDictionary *meta = item[@"metadata"];
    HARNESS_CHECK([meta[@"bundle-identifier"] isEqual:@"net.example.user"] && [meta[@"bundle-version"] isEqual:@"712"]);
    HARNESS_CHECK([meta[@"title"] isEqual:@"A & B"]);
    NSDictionary *asset = [item[@"assets"] firstObject];
    HARNESS_CHECK([asset[@"kind"] isEqual:@"software-package"] && [asset[@"url"] isKindOfClass:NSString.class]);
    NSURL *ipa = [NSURL URLWithString:asset[@"url"]];
    HARNESS_CHECK([ipa.scheme isEqual:@"https"] && [ipa.host isEqual:@"local.retrine.app"] && [ipa.port isEqual:manifest.port]);
    HARNESS_CHECK(![routes response:@"GET /signed.ipa HTTP/1.1\r\n\r\n"]);
    HARNESS_CHECK((![routes response:[NSString stringWithFormat:@"POST %@ HTTP/1.1\r\n\r\n", ipa.path]]));
    response = [routes response:[NSString stringWithFormat:@"HEAD %@ HTTP/1.1\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"Content-Length: 5\r\n"] && !response.file && !response.body);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\nRange: bytes=1-3\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"206 Partial Content"] && [headers(response) containsString:@"Content-Range: bytes 1-3/5"]);
    HARNESS_CHECK([[response.file readDataUpToLength:response.remaining error:nil] isEqual:[@"bcd" dataUsingEncoding:NSUTF8StringEncoding]]);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\nRange: bytes=5-\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"416 Range Not Satisfiable"] && !response.file);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"200 OK"] && response.remaining == 5);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        NSURL *dir = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *ipa = [dir URLByAppendingPathComponent:@"signed.ipa"];
        NSDictionary *info = @{@"CFBundleIdentifier":@"net.example.user", @"CFBundleVersion":@"712", @"CFBundleDisplayName":@"A & B"};
        HARNESS_CHECK([info writeToURL:[dir URLByAppendingPathComponent:@"Info.plist"] error:nil]);
        HARNESS_CHECK([@"abcde" writeToURL:ipa atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        checkAnswers();
        sec_identity_t identity = checkCredentials();
        HARNESS_CHECK(identity);
        dispatch_queue_t queue = dispatch_queue_create("ota-check", DISPATCH_QUEUE_SERIAL);
        SGOTAServer *server = [[SGOTAServer alloc] initWithQueue:queue];
        __weak SGOTAServer *weak = server;
        [server start:identity app:dir ipa:ipa ready:^(NSURL *url) {
            HARNESS_CHECK(url);
            [weak preflight:^(BOOL success) {
                HARNESS_CHECK(success);
                dispatch_async(queue, ^{
                checkRoutes(weak.routes, url);
                NSString *oldPath = weak.routes.payloadPath;
                [weak stop];
                dispatch_async(queue, ^{
                    HARNESS_CHECK(weak && !weak.listener && !weak.routes && !weak.connections.count);
                    SGOTAServer *next = [[SGOTAServer alloc] initWithQueue:queue];
                    [next start:identity app:dir ipa:ipa ready:^(NSURL *retry) {
                        HARNESS_CHECK(retry);
                        dispatch_async(queue, ^{
                            NSString *stale = [NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", oldPath];
                            HARNESS_CHECK(next.routes && ![next.routes response:stale]);
                            [next stop];
                            dispatch_async(queue, ^{
                                HARNESS_CHECK(!weak.listener && !next.listener);
                                puts("PASS: scoped Keychain and missing entitlement, trust, TLS listener, signed manifest, scoped IPA and range routing, cleanup and re-entry");
                                exit(0);
                            });
                        });
                    }];
                });
                });
            }];
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            HARNESS_FAIL(@"%@ listener did not complete", server.class);
        });
        dispatch_main();
    }
}
