#import "SGUpdaterOTA.h"
#import "SGUpdaterAccess.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <arpa/inet.h>
#import <netdb.h>

static NSString *const host = @"local.retrine.app";
static const char loopback[] = "127.0.0.1";
static const NSUInteger maxBundleBytes = 64 * 1024;
static const NSTimeInterval refreshMargin = 7 * 86400;

static NSData *xml(NSDictionary *plist) {
    return [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}

static NSDictionary *keyAttributes(void) {
    return @{(__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
             (__bridge id)kSecAttrKeySizeInBits: @256, (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPrivate};
}

static BOOL integer(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID()
        && !CFNumberIsFloatType((__bridge CFNumberRef)value);
}

static NSData *decode(id value) {
    return [value isKindOfClass:NSString.class] ? [[NSData alloc] initWithBase64EncodedString:value options:0] : nil;
}

static sec_identity_t trustedIdentity(NSData *data, BOOL *refresh) {
    if (!data.length || data.length > maxBundleBytes) return nil;
    NSDictionary *pair = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![pair isKindOfClass:NSDictionary.class] || !integer(pair[@"version"]) || ![pair[@"version"] isEqual:@1]
        || ![host isEqual:pair[@"host"]] || !integer(pair[@"expires_unix"])
        || ![pair[@"expires"] isKindOfClass:NSString.class]) return nil;
    NSISO8601DateFormatter *format = [NSISO8601DateFormatter new];
    NSDate *expires = [format dateFromString:pair[@"expires"]];
    if (!expires || expires.timeIntervalSince1970 != [pair[@"expires_unix"] doubleValue] || expires.timeIntervalSinceNow <= 0) return nil;
    NSData *raw = decode(pair[@"key"]);
    NSArray *intermediates = pair[@"intermediates"];
    if (raw.length != 97 || *(const uint8_t *)raw.bytes != 4 || ![intermediates isKindOfClass:NSArray.class]
        || !intermediates.count || !pair[@"leaf"]) return nil;
    NSMutableArray *chain = [NSMutableArray array];
    for (id encoded in [@[pair[@"leaf"]] arrayByAddingObjectsFromArray:intermediates]) {
        NSData *der = decode(encoded);
        if (!der.length) return nil;
        id cert = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)der));
        if (!cert) return nil;
        [chain addObject:cert];
    }
    SecCertificateRef leaf = (__bridge SecCertificateRef)chain.firstObject;
    id key = CFBridgingRelease(SecKeyCreateWithData((__bridge CFDataRef)raw, (__bridge CFDictionaryRef)keyAttributes(), NULL));
    id publicKey = CFBridgingRelease(SecCertificateCopyKey(leaf));
    if (!key || !publicKey) return nil;
    NSData *point = CFBridgingRelease(SecKeyCopyExternalRepresentation((__bridge SecKeyRef)publicKey, NULL));
    if (point.length != 65 || memcmp(point.bytes, raw.bytes, point.length)) return nil;
    // An imported X9.63 point alone doesn't prove the private scalar matches.
    SecKeyAlgorithm algorithm = kSecKeyAlgorithmECDSASignatureMessageX962SHA256;
    id signature = CFBridgingRelease(SecKeyCreateSignature((__bridge SecKeyRef)key, algorithm, (__bridge CFDataRef)data, NULL));
    if (!signature || !SecKeyVerifySignature((__bridge SecKeyRef)publicKey, algorithm, (__bridge CFDataRef)data,
                                              (__bridge CFDataRef)signature, NULL)) return nil;
    id policy = CFBridgingRelease(SecPolicyCreateSSL(true, (__bridge CFStringRef)host));
    SecTrustRef trust = NULL;
    if (!policy || SecTrustCreateWithCertificates((__bridge CFArrayRef)chain, (__bridge SecPolicyRef)policy, &trust)) return nil;
    BOOL trusted = !SecTrustSetNetworkFetchAllowed(trust, false) && SecTrustEvaluateWithError(trust, NULL);
    NSArray *path = trusted ? CFBridgingRelease(SecTrustCopyCertificateChain(trust)) : nil;
    if (trusted && refresh) {
        NSDate *threshold = [NSDate dateWithTimeIntervalSinceNow:refreshMargin];
        *refresh = [expires compare:threshold] != NSOrderedDescending ||
            SecTrustSetVerifyDate(trust, (__bridge CFDateRef)threshold) || !SecTrustEvaluateWithError(trust, NULL);
    }
    CFRelease(trust);
    if (path.count < 2 || ![path.firstObject isEqual:chain.firstObject]) return nil;
    // SecIdentity supplies the leaf. Require every non-anchor issuer in the bundle, not just the device cache.
    NSArray *issuers = [path subarrayWithRange:NSMakeRange(1, path.count - 2)];
    for (id cert in issuers) if (![chain containsObject:cert]) return nil;
    id identity = CFBridgingRelease(SecIdentityCreate(NULL, leaf, (__bridge SecKeyRef)key));
    return identity ? sec_identity_create_with_certificates((__bridge SecIdentityRef)identity, (__bridge CFArrayRef)issuers) : nil;
}

@interface SGOTAFetch : NSObject <NSURLSessionDataDelegate>
@property NSMutableData *data;
@property dispatch_semaphore_t done;
@end

@implementation SGOTAFetch
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    if ([response isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)response statusCode] == 200 &&
        response.expectedContentLength <= (int64_t)maxBundleBytes) _data = [NSMutableData data];
    completion(_data ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length > maxBundleBytes - _data.length) {
        _data = nil;
        [task cancel];
    } else [_data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error) _data = nil;
    dispatch_semaphore_signal(_done);
}
@end

static NSData *fetchBundle(NSProgress *progress) {
    SGOTAFetch *fetch = [SGOTAFetch new];
    fetch.done = dispatch_semaphore_create(0);
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil;
    config.URLCredentialStorage = nil;
    config.HTTPCookieStorage = nil;
    config.timeoutIntervalForResource = 15;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:fetch delegateQueue:nil];
    NSURL *url = [NSURL URLWithString:@"https://retrine.app/api/v1/loopback-tls.json"];
    NSURLSessionDataTask *task = [session dataTaskWithURL:url];
    progress.cancellationHandler = ^{ [task cancel]; };
    if (progress.cancelled) [task cancel];
    [task resume];
    dispatch_semaphore_wait(fetch.done, DISPATCH_TIME_FOREVER);
    progress.cancellationHandler = nil;
    [session finishTasksAndInvalidate];
    return fetch.data;
}

static sec_identity_t credentials(NSProgress *progress, BOOL forceRefresh) {
    NSString *group = SGUpdaterAccessGroup();
    NSMutableDictionary *query = group.length ? [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                                    (__bridge id)kSecAttrAccessGroup:group,
                                    (__bridge id)kSecAttrSynchronizable:@NO,
                                    (__bridge id)kSecAttrService:@"app.retrine.local-install",
                                    (__bridge id)kSecAttrAccount:NSBundle.mainBundle.bundleIdentifier,
                                    (__bridge id)kSecReturnData:@YES} mutableCopy] : nil;
    CFTypeRef result = NULL;
    if (query) SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    [query removeObjectForKey:(__bridge id)kSecReturnData];
    NSData *saved = CFBridgingRelease(result);
    BOOL refresh = NO;
    sec_identity_t cached = trustedIdentity(saved, &refresh);
    if (cached && !refresh && !forceRefresh) return cached;
    if (saved && !cached) SecItemDelete((__bridge CFDictionaryRef)query);
    NSData *data = fetchBundle(progress);
    sec_identity_t fresh = trustedIdentity(data, NULL);
    if (!fresh) return cached ? trustedIdentity(saved, NULL) : nil;
    if (query) {
        NSDictionary *values = @{(__bridge id)kSecValueData:data,
                                 (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
        if (SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values) == errSecItemNotFound) {
            [query addEntriesFromDictionary:values];
            SecItemAdd((__bridge CFDictionaryRef)query, NULL);
        }
    }
    return fresh;
}

@interface SGOTAResponse : NSObject
@property NSData *header;
@property NSData *body;
@property NSFileHandle *file;
@property NSUInteger remaining;
@end
@implementation SGOTAResponse
@end

@interface SGOTARoutes : NSObject
@property NSURL *install;
@property NSString *manifestPath;
@property NSString *payloadPath;
@property NSData *manifest;
@property NSURL *ipa;
@end

static BOOL byteIndex(NSString *text, NSUInteger *index) {
    NSScanner *scanner = [NSScanner scannerWithString:text];
    scanner.charactersToBeSkipped = nil;
    unsigned long long number;
    if (![scanner scanUnsignedLongLong:&number] || !scanner.isAtEnd || [text hasPrefix:@"-"]) return NO;
    *index = number;
    return YES;
}

static NSRange byteRange(NSString *value, NSUInteger size) {
    if (!value) return NSMakeRange(0, size);
    if (![value hasPrefix:@"bytes="]) return NSMakeRange(0, 0);
    NSArray<NSString *> *parts = [[value substringFromIndex:6] componentsSeparatedByString:@"-"];
    if (parts.count != 2) return NSMakeRange(0, 0);
    NSUInteger first = 0, last = size - 1;
    if (!parts.firstObject.length) {
        NSUInteger suffix;
        if (!byteIndex(parts.lastObject, &suffix)) return NSMakeRange(0, 0);
        first = size - MIN(suffix, size);
    } else if (!byteIndex(parts.firstObject, &first) ||
               (parts.lastObject.length && !byteIndex(parts.lastObject, &last))) {
        return NSMakeRange(0, 0);
    }
    last = MIN(last, size - 1);
    return first > last ? NSMakeRange(0, 0) : NSMakeRange(first, last - first + 1);
}

@implementation SGOTARoutes
- (instancetype)initWithPort:(uint16_t)port app:(NSURL *)app ipa:(NSURL *)ipa {
    if (!(self = [super init])) return nil;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"] error:nil];
    NSString *bundle = info[@"CFBundleIdentifier"], *version = info[@"CFBundleVersion"];
    if (!port || ![bundle isKindOfClass:NSString.class] || !bundle.length ||
        ![version isKindOfClass:NSString.class] || !version.length || !ipa.isFileURL) return nil;
    _ipa = ipa;
    NSString *base = [NSString stringWithFormat:@"https://%@:%u", host, port];
    NSString *prefix = [@"/" stringByAppendingString:NSUUID.UUID.UUIDString];
    _manifestPath = [prefix stringByAppendingString:@"/manifest.plist"];
    _payloadPath = [prefix stringByAppendingString:@"/signed.ipa"];
    NSString *url = [[base stringByAppendingString:_manifestPath] stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    _install = [NSURL URLWithString:[@"itms-services://?action=download-manifest&url=" stringByAppendingString:url]];
    NSDictionary *asset = @{@"kind":@"software-package", @"url":[base stringByAppendingString:_payloadPath]};
    NSDictionary *meta = @{@"kind":@"software", @"bundle-identifier":bundle, @"bundle-version":version,
                           @"title":info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: bundle};
    _manifest = xml(@{@"items":@[@{@"assets":@[asset], @"metadata":meta}]});
    return _install && _manifest ? self : nil;
}

- (SGOTAResponse *)response:(NSString *)request {
    NSArray<NSString *> *lines = [request componentsSeparatedByString:@"\r\n"];
    NSArray<NSString *> *parts = [lines.firstObject componentsSeparatedByString:@" "];
    BOOL head = [parts.firstObject isEqual:@"HEAD"];
    if (parts.count != 3 || (!head && ![parts.firstObject isEqual:@"GET"])) return nil;
    SGOTAResponse *response = [SGOTAResponse new];
    NSString *status = @"200 OK", *extra = @"", *type;
    NSUInteger length;
    if ([parts[1] isEqual:_manifestPath]) {
        type = @"text/xml";
        length = _manifest.length;
        if (!head) response.body = _manifest;
    } else if ([parts[1] isEqual:_payloadPath]) {
        type = @"application/octet-stream";
        NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:_ipa error:nil];
        unsigned long long size;
        if (![file seekToEndReturningOffset:&size error:nil] || !size) return nil;
        NSString *range;
        for (NSString *line in lines) {
            if (!line.length) break;
            if ([line.lowercaseString hasPrefix:@"range:"]) {
                range = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                break;
            }
        }
        NSRange bytes = byteRange(range, size);
        length = bytes.length;
        extra = @"Accept-Ranges: bytes\r\n";
        if (!length) {
            status = @"416 Range Not Satisfiable";
            extra = [extra stringByAppendingFormat:@"Content-Range: bytes */%llu\r\n", size];
        } else {
            if (range) {
                status = @"206 Partial Content";
                extra = [extra stringByAppendingFormat:@"Content-Range: bytes %lu-%lu/%llu\r\n",
                         (unsigned long)bytes.location, (unsigned long)NSMaxRange(bytes) - 1, size];
            }
            if (!head) {
                if (![file seekToOffset:bytes.location error:nil]) return nil;
                response.file = file;
                response.remaining = length;
            }
        }
    } else return nil;
    NSString *header = [NSString stringWithFormat:@"HTTP/1.1 %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\n%@Cache-Control: no-store\r\nConnection: close\r\n\r\n",
                        status, type, (unsigned long)length, extra];
    response.header = [header dataUsingEncoding:NSASCIIStringEncoding];
    return response;
}
@end

static BOOL localAnswers(const struct addrinfo *addresses) {
    struct in6_addr mapped, nat64;
    inet_pton(AF_INET6, "::ffff:127.0.0.1", &mapped);
    inet_pton(AF_INET6, "64:ff9b::127.0.0.1", &nat64);
    BOOL local = NO;
    for (const struct addrinfo *item = addresses; item; item = item->ai_next) {
        if (item->ai_family == AF_INET) {
            if (((struct sockaddr_in *)item->ai_addr)->sin_addr.s_addr != htonl(INADDR_LOOPBACK)) return NO;
            local = YES;
        } else if (item->ai_family == AF_INET6) {
            const struct in6_addr *ip = &((struct sockaddr_in6 *)item->ai_addr)->sin6_addr;
            if (!IN6_ARE_ADDR_EQUAL(ip, &mapped) && !IN6_ARE_ADDR_EQUAL(ip, &nat64)) return NO;
        } else return NO;
    }
    return local;
}

static BOOL resolvesLocally(void) {
    struct addrinfo hints = {.ai_socktype = SOCK_STREAM}, *addresses = NULL;
    if (getaddrinfo(host.UTF8String, NULL, &hints, &addresses)) return NO;
    BOOL local = localAnswers(addresses);
    if (addresses) freeaddrinfo(addresses);
    return local;
}

@interface SGOTAServer : NSObject
@property dispatch_queue_t queue;
@property nw_listener_t listener;
@property nw_connection_t probe;
@property NSMutableSet<nw_connection_t> *connections;
@property SGOTARoutes *routes;
@end

@implementation SGOTAServer
- (instancetype)initWithQueue:(dispatch_queue_t)queue {
    if ((self = [super init])) {
        _queue = queue;
        _connections = [NSMutableSet set];
    }
    return self;
}

- (void)close:(nw_connection_t)connection {
    nw_connection_cancel(connection);
    [_connections removeObject:connection];
}

- (void)stop {
    dispatch_async(_queue, ^{
        if (self.probe) nw_connection_cancel(self.probe);
        self.probe = nil;
        if (self.listener) nw_listener_cancel(self.listener);
        self.listener = nil;
        self.routes = nil;
        for (nw_connection_t connection in self.connections) nw_connection_cancel(connection);
        [self.connections removeAllObjects];
    });
}

- (void)send:(SGOTAResponse *)response to:(nw_connection_t)connection {
    if (![_connections containsObject:connection]) return;
    NSData *data;
    if (response.header) {
        data = response.header;
        response.header = nil;
    } else if (response.body) {
        data = response.body;
        response.body = nil;
    } else if (response.remaining) {
        const NSUInteger chunkBytes = 256 * 1024;
        data = [response.file readDataUpToLength:MIN(chunkBytes, response.remaining) error:nil];
        response.remaining -= data.length;
    }
    if (!data.length) {
        [self close:connection];
        return;
    }
    BOOL final = !response.body && !response.remaining;
    dispatch_data_t chunk = dispatch_data_create(data.bytes, data.length, _queue, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(connection, chunk, final ? NW_CONNECTION_FINAL_MESSAGE_CONTEXT : NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT,
                       true, ^(nw_error_t error) {
        if (error || final) [self close:connection];
        else [self send:response to:connection];
    });
}

- (void)receive:(NSMutableData *)request from:(nw_connection_t)connection {
    const uint32_t maxHeaderBytes = 16384;
    nw_connection_receive(connection, 1, maxHeaderBytes - (uint32_t)request.length,
                          ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
        if (![self.connections containsObject:connection]) return;
        if (data) [request appendData:(NSData *)data];
        NSData *delimiter = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
        if ([request rangeOfData:delimiter options:0 range:NSMakeRange(0, request.length)].location != NSNotFound) {
            NSString *text = [[NSString alloc] initWithData:request encoding:NSISOLatin1StringEncoding];
            [self send:[self.routes response:text] to:connection];
        } else if (error || complete || request.length >= maxHeaderBytes) {
            [self close:connection];
        } else {
            [self receive:request from:connection];
        }
    });
}

- (void)preflight:(void (^)(BOOL))completion {
    dispatch_async(_queue, ^{
        if (!self.routes) return;
        NSString *port = @(nw_listener_get_port(self.listener)).stringValue;
        nw_endpoint_t endpoint = nw_endpoint_create_host(loopback, port.UTF8String);
        nw_parameters_t parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t tls) {
            sec_protocol_options_set_tls_server_name(nw_tls_copy_sec_protocol_options(tls), host.UTF8String);
        }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        if (parameters && endpoint) {
            nw_parameters_set_required_interface_type(parameters, nw_interface_type_loopback);
            self.probe = nw_connection_create(endpoint, parameters);
        }
        if (!self.probe) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); });
            return;
        }
        __weak SGOTAServer *weak = self;
        void (^finish)(BOOL) = ^(BOOL success) {
            SGOTAServer *server = weak;
            if (!server.probe) return;
            nw_connection_cancel(server.probe);
            server.probe = nil;
            dispatch_async(dispatch_get_main_queue(), ^{ completion(success); });
        };
        nw_connection_set_queue(self.probe, self.queue);
        nw_connection_set_state_changed_handler(self.probe, ^(nw_connection_state_t state, nw_error_t error) {
            if (state == nw_connection_state_ready) finish(YES);
            else if (state == nw_connection_state_failed || state == nw_connection_state_waiting) finish(NO);
        });
        nw_connection_start(self.probe);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), self.queue, ^{ finish(NO); });
    });
}

- (void)start:(sec_identity_t)identity app:(NSURL *)app ipa:(NSURL *)ipa ready:(void (^)(NSURL *))ready {
    dispatch_async(_queue, ^{
        nw_parameters_t parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t tls) {
            sec_protocol_options_set_local_identity(nw_tls_copy_sec_protocol_options(tls), identity);
        }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        nw_endpoint_t endpoint = nw_endpoint_create_host(loopback, "0");
        if (parameters && endpoint) {
            nw_parameters_set_local_endpoint(parameters, endpoint);
            nw_parameters_set_required_interface_type(parameters, nw_interface_type_loopback);
            self.listener = nw_listener_create(parameters);
        }
        if (!self.listener) {
            dispatch_async(dispatch_get_main_queue(), ^{ ready(nil); });
            return;
        }
        nw_listener_set_queue(self.listener, self.queue);
        __weak SGOTAServer *weak = self;
        nw_listener_set_new_connection_handler(self.listener, ^(nw_connection_t connection) {
            SGOTAServer *server = weak;
            // Bound outstanding TLS handshakes from unrelated local clients.
            const NSUInteger maxConnections = 8;
            if (!server.routes || server.connections.count >= maxConnections) {
                nw_connection_cancel(connection);
                return;
            }
            [server.connections addObject:connection];
            nw_connection_set_queue(connection, server.queue);
            nw_connection_start(connection);
            [server receive:[NSMutableData data] from:connection];
        });
        nw_listener_set_state_changed_handler(self.listener, ^(nw_listener_state_t state, nw_error_t error) {
            SGOTAServer *server = weak;
            if (!server.listener) return;
            if (state == nw_listener_state_ready) {
                if (server.routes) return;
                server.routes = [[SGOTARoutes alloc] initWithPort:nw_listener_get_port(server.listener) app:app ipa:ipa];
            } else if (state != nw_listener_state_failed && state != nw_listener_state_waiting) return;
            NSURL *url = state == nw_listener_state_ready ? server.routes.install : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ ready(url); });
        });
        nw_listener_start(self.listener);
    });
}
@end

@interface SGOTAHandoff : UIViewController
@property NSURL *app;
@property NSURL *ipa;
@property (copy) void (^finished)(void);
@property dispatch_queue_t queue;
@property SGOTAServer *server;
@property UIBackgroundTaskIdentifier task;
@property UILabel *message;
@property NSProgress *pending;
@property BOOL forceRefresh;
@property UIButton *install;
@property UIButton *share;
@property UIButton *done;
@end

@implementation SGOTAHandoff
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithConfiguration:UIButtonConfiguration.tintedButtonConfiguration primaryAction:nil];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.numberOfLines = 0;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _task = UIBackgroundTaskInvalid;
    _queue = dispatch_queue_create("app.retrine.local-install", DISPATCH_QUEUE_SERIAL);
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _message = [UILabel new];
    _message.numberOfLines = 0;
    _message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _message.adjustsFontForContentSizeCategory = YES;
    _install = [self button:SGL(@"update.ota.install", @"Install on this device") action:@selector(requestInstall)];
    _share = [self button:SGL(@"update.ota.share", @"Share signed IPA") action:@selector(exportIPA)];
    _done = [self button:SGL(@"common.done", @"Done") action:@selector(finish)];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_message,_install,_share,_done]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:32],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-32]
    ]];
    [self ready];
}

- (void)ready {
    _install.enabled = YES;
    _message.text = SGL(@"update.ota.ready", @"Your IPA is signed. Request installation through a temporary HTTPS server on this device, or share the file.");
}

- (void)stop {
    [_pending cancel];
    _pending = nil;
    [_server stop];
    _server = nil;
    if (_task != UIBackgroundTaskInvalid) {
        [UIApplication.sharedApplication endBackgroundTask:_task];
        _task = UIBackgroundTaskInvalid;
    }
}

- (void)cleanup {
    if (!_finished) return;
    void (^callback)(void) = _finished;
    _finished = nil;
    if (!_queue) {
        dispatch_async(dispatch_get_main_queue(), callback);
        return;
    }
    [self stop];
    dispatch_async(_queue, ^{ dispatch_async(dispatch_get_main_queue(), callback); });
}

- (void)dealloc {
    [self cleanup];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || !self.presentingViewController) [self cleanup];
}

- (void)finish {
    [self stop];
    [self dismissViewControllerAnimated:YES completion:^{ [self cleanup]; }];
}

- (void)exportIPA {
    if (_pending) {
        [self stop];
        [self ready];
    }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[_ipa] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = _share;
    sheet.popoverPresentationController.sourceRect = _share.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)fail:(NSString *)message {
    [self stop];
    _install.enabled = YES;
    _message.text = message;
}

- (void)unreachable {
    [self fail:SGL(@"update.ota.unreachable", @"Could not connect securely to local.retrine.app on this device. Try another network or check your DNS filters, or share the signed IPA.")];
}

- (void)serve:(sec_identity_t)identity {
    _forceRefresh = YES;
    _server = [[SGOTAServer alloc] initWithQueue:_queue];
    __weak SGOTAServer *session = _server;
    __weak SGOTAHandoff *weak = self;
    void (^expire)(void) = ^{
        SGOTAHandoff *owner = weak;
        if (owner.server && owner.server == session)
            [owner fail:SGL(@"update.ota.unavailable", @"Local installation is unavailable or the request expired. Check the Home Screen before retrying, or share the signed IPA.")];
    };
    _task = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:expire];
    const int64_t lifetimeSeconds = 120;
    dispatch_after(dispatch_walltime(NULL, lifetimeSeconds * NSEC_PER_SEC), dispatch_get_main_queue(), expire);
    [_server start:identity app:_app ipa:_ipa ready:^(NSURL *url) {
        SGOTAHandoff *owner = weak;
        if (!owner.server || owner.server != session) return;
        if (!url) {
            expire();
            return;
        }
        [session preflight:^(BOOL success) {
            SGOTAHandoff *current = weak;
            if (!current.server || current.server != session || current.isBeingDismissed) return;
            if (!success) {
                [current unreachable];
                return;
            }
            current.pending = nil;
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted) {
                if (!current.server || current.server != session) return;
                if (!accepted) {
                    expire();
                    return;
                }
                current.message.text = SGL(@"update.ota.requested", @"Request sent, not confirmed. Keep this screen open during transfer. Check the Home Screen for installation. Done stops sharing locally.");
            }];
        }];
    }];
}

- (void)requestInstall {
    _install.enabled = NO;
    _message.text = SGL(@"update.ota.checking", @"Checking the local installation connection…");
    NSProgress *attempt = _pending = [NSProgress progressWithTotalUnitCount:1];
    BOOL forceRefresh = _forceRefresh;
    __weak SGOTAHandoff *weak = self;
    dispatch_async(_queue, ^{
        sec_identity_t identity = credentials(attempt, forceRefresh);
        if (attempt.cancelled) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL local = identity && resolvesLocally();
            dispatch_async(dispatch_get_main_queue(), ^{
                SGOTAHandoff *owner = weak;
                if (owner.pending != attempt || owner.isBeingDismissed) return;
                if (!identity) {
                    [owner fail:SGL(@"update.ota.certificate", @"Could not download or verify the installation certificate. Check your internet connection and try again, or share the signed IPA.")];
                } else if (!local) [owner unreachable];
                else [owner serve:identity];
            });
        });
    });
}
@end

void SGUpdaterDeliver(UIViewController *presenter, NSURL *ipa, NSURL *app, void (^finished)(void)) {
    SGOTAHandoff *handoff = [SGOTAHandoff new];
    handoff.app = app;
    handoff.ipa = ipa;
    handoff.finished = finished;
    handoff.modalInPresentation = YES;
    SGPresentDark(handoff);
    [presenter presentViewController:handoff animated:YES completion:nil];
}
