#import "SGTimingCache.h"
#import "Core/SGFileHash.h"
#import "Core/SGFolderLimit.h"

@implementation SGTimingCache {
    NSURL *_directory;
    long long _limit;
}
- (instancetype)initWithDirectory:(NSURL *)directory byteLimit:(long long)limit {
    if (!(self = [super init])) return nil;
    _directory = directory;
    _limit = limit;
    return self;
}

- (NSURL *)url:(NSString *)track digest:(NSString *)digest {
    NSString *name = [NSString stringWithFormat:@"%@-%@.timing", SGDataSHA256([track dataUsingEncoding:NSUTF8StringEncoding]), digest];
    return [_directory URLByAppendingPathComponent:name];
}

- (NSData *)load:(NSString *)track digest:(NSString *)digest {
    NSURL *url = [self url:track digest:digest];
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil];
    if (data) SGFileUsed(url);
    return data;
}

- (BOOL)save:(NSString *)track digest:(NSString *)digest clocks:(NSData *)data {
    if (!data.length || data.length > (NSUInteger)_limit) return NO;
    if (![NSFileManager.defaultManager createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    [_directory setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    NSURL *url = [self url:track digest:digest];
    if (![data writeToURL:url options:NSDataWritingAtomic error:nil]) return NO;
    SGFolderTrim(_directory, _limit, ^BOOL(NSURL *file) { return [file.lastPathComponent isEqual:url.lastPathComponent]; });
    return YES;
}

- (BOOL)remove:(NSString *)track digest:(NSString *)digest {
    NSError *error;
    return [NSFileManager.defaultManager removeItemAtURL:[self url:track digest:digest] error:&error] || error.code == NSFileNoSuchFileError;
}

- (long long)bytesClearing:(BOOL)clear {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *keys = @[NSURLFileSizeKey];
    long long bytes = 0;
    for (NSURL *url in [fm contentsOfDirectoryAtURL:_directory includingPropertiesForKeys:keys options:0 error:nil]) {
        if (![url.pathExtension isEqual:@"timing"]) continue;
        if (clear && [fm removeItemAtURL:url error:nil]) continue;
        bytes += [[url resourceValuesForKeys:keys error:nil][NSURLFileSizeKey] longLongValue];
    }
    return bytes;
}
@end
