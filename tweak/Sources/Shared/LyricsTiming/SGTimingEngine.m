#import "SGTimingEngine.h"
#import <Accelerate/Accelerate.h>
#import <unistd.h>
#if TARGET_OS_IPHONE
#import <os/proc.h>
#endif

enum { Channels = 1024, Rows = 24, Width = 3216, Depth = 5,
       Window = (Rows - 1) * SGTimingHz + Width * Depth,
       HiddenCount = Channels * SGTimingFrames };

FILE *SGTimingScratch(void) {
    NSString *template = [NSTemporaryDirectory() stringByAppendingPathComponent:@"lyrics-timing.XXXXXX"];
    char path[PATH_MAX];
    if (![template getFileSystemRepresentation:path maxLength:sizeof(path)]) return NULL;
    int fd = mkstemp(path);
    if (fd < 0) return NULL;
    FILE *stream = unlink(path) == 0 ? fdopen(fd, "w+b") : NULL;
    if (!stream) close(fd);
    return stream;
}

NSRange SGTimingFrameRange(NSInteger chunk, NSInteger totalFrames) {
    NSInteger margin = (SGTimingFrames - SGTimingStride) / 2;
    NSInteger first = chunk ? margin : 0, left = totalFrames - chunk * SGTimingStride;
    NSInteger end = left > SGTimingFrames ? SGTimingFrames - margin : left;
    return NSMakeRange(first, MAX(0, end - first));
}

MLMultiArray *SGTimingRows(const float *pcm, NSInteger count) {
    if (count <= 0) return nil;
    count = MIN(count, Window);
    double sum = 0, squares = 0;
    for (NSInteger i = 0; i < count; ++i) {
        double value = pcm[i];
        sum += value;
        squares += value * value;
    }
    if (!isfinite(squares)) return nil;
    double mean = sum / Window, scale = 1 / sqrt(MAX(0, squares / Window - mean * mean) + 1e-7);
    MLMultiArray *input = [[MLMultiArray alloc] initWithShape:@[@1, @(Depth), @(Rows), @(Width)]
        dataType:MLMultiArrayDataTypeFloat16 error:nil];
    [input getMutableBytesWithHandler:^(void *bytes, NSInteger length, NSArray<NSNumber *> *strides) {
        NSInteger channel = strides[1].integerValue, row = strides[2].integerValue, col = strides[3].integerValue;
        _Float16 *out = bytes;
        for (int r = 0; r < Rows; r++) {
            for (int w = 0; w < Width; w++) {
                for (int c = 0; c < Depth; c++) {
                    int i = r * SGTimingHz + w * Depth + c;
                    out[c * channel + r * row + w * col] = ((i < count ? pcm[i] : 0) - mean) * scale;
                }
            }
        }
    }];
    return input;
}

static void transfer(_Float16 *packed, _Float16 *tensor, NSArray<NSNumber *> *strides, BOOL read) {
    NSInteger channel = strides[1].integerValue, frame = strides[3].integerValue;
    for (int c = 0; c < Channels; c++) {
        for (int t = 0; t < SGTimingFrames; t++) {
            _Float16 *p = packed + c * SGTimingFrames + t;
            _Float16 *q = tensor + c * channel + t * frame;
            if (read) *p = *q;
            else *q = *p;
        }
    }
}

static BOOL sparseScores(MLMultiArray *logits, SGTimingTranscript *text, NSRange range, float *out) {
    int n = (int)text.vocabulary;
    int columns = (int)text.columns.count;
    NSMutableData *scratch = [NSMutableData dataWithLength:n * (sizeof(float) + sizeof(int))];
    float *values = scratch.mutableBytes;
    int *map = (int *)(values + n);
    for (int i = 0; i < n; i++) map[i] = -1;
    for (int i = 0; i < columns; i++) map[text.columns[i].intValue] = i;
    for (NSArray<NSNumber *> *pair in text.lower) map[pair[0].intValue] = map[pair[1].intValue];
    NSInteger channel = logits.strides[1].integerValue, frame = logits.strides[3].integerValue;
    __block BOOL valid = YES;
    [logits getBytesWithHandler:^(const void *bytes, NSInteger size) {
        const _Float16 *src = bytes;
        for (NSUInteger t = range.location; t < NSMaxRange(range); t++) {
            float *row = out + t * columns;
            for (int i = 0; i < n; i++) values[i] = src[i * channel + t * frame];
            float peak, sum;
            vDSP_maxv(values, 1, &peak, n);
            peak = -peak;
            vDSP_vsadd(values, 1, &peak, values, 1, n);
            vvexpf(values, values, &n);
            vDSP_sve(values, 1, &sum, n);
            if (!(sum > 0 && isfinite(sum))) { valid = NO; break; }
            memset(row, 0, columns * sizeof(float));
            for (int i = 0; i < n; i++) if (map[i] >= 0) row[map[i]] += values[i];
            for (int i = 0; i < columns; i++) row[i] = logf(fmaxf(FLT_MIN, row[i] / sum));
        }
    }];
    return valid;
}

static BOOL runChunk(MLModel *model, NSInteger part, NSInteger chunk, NSData *audio, int fd,
                     SGTimingTranscript *text, float *scores, NSInteger frames, NSError **error) {
    off_t offset = chunk * HiddenCount * sizeof(_Float16);
    NSMutableData *buffer = [NSMutableData dataWithLength:HiddenCount * sizeof(_Float16)];
    _Float16 *packed = buffer.mutableBytes;
    MLMultiArray *input;
    if (!part) {
        NSInteger start = chunk * SGTimingStride * SGTimingHop;
        input = SGTimingRows((const float *)audio.bytes + start, audio.length / sizeof(float) - start);
    } else {
        if (pread(fd, packed, buffer.length, offset) != (ssize_t)buffer.length) return NO;
        input = [[MLMultiArray alloc] initWithShape:@[@1, @(Channels), @1, @(SGTimingFrames)]
            dataType:MLMultiArrayDataTypeFloat16 error:error];
        [input getMutableBytesWithHandler:^(void *bytes, NSInteger size, NSArray<NSNumber *> *strides) {
            transfer(packed, bytes, strides, NO);
        }];
    }
    if (!input) return NO;
    MLDictionaryFeatureProvider *features = [[MLDictionaryFeatureProvider alloc] initWithDictionary:
        @{part ? @"x" : @"rows": [MLFeatureValue featureValueWithMultiArray:input]} error:error];
    if (!features) return NO;
    id<MLFeatureProvider> result = [model predictionFromFeatures:features error:error];
    BOOL final = part == SGTimingStages - 1;
    MLMultiArray *output = [result featureValueForName:final ? @"logits" : @"y"].multiArrayValue;
    NSInteger channels = final ? text.vocabulary : Channels;
    if (output.dataType != MLMultiArrayDataTypeFloat16 || ![output.shape isEqual:@[@1, @(channels), @1, @(SGTimingFrames)]]) return NO;
    if (final) return sparseScores(output, text, SGTimingFrameRange(chunk, frames), scores + chunk * SGTimingStride * text.columns.count);
    [output getBytesWithHandler:^(const void *bytes, NSInteger size) {
        transfer(packed, (_Float16 *)bytes, output.strides, YES);
    }];
    return pwrite(fd, packed, buffer.length, offset) == (ssize_t)buffer.length;
}

static BOOL predict(NSURL *folder, NSData *audio, int fd, SGTimingTranscript *text, float *scores, NSInteger frames,
                    SGTimingCancelled cancelled, void (^progress)(NSInteger, double)) {
    NSURL *directory = [folder URLByAppendingPathComponent:@"model"];
    NSData *json = [NSData dataWithContentsOfURL:[directory URLByAppendingPathComponent:@"parts.json"]];
    NSArray *parts = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil][@"parts"] : nil;
    if (parts.count != SGTimingStages) return NO;
    NSInteger chunks = 1 + (MAX(0, frames - SGTimingFrames) + SGTimingStride - 1) / SGTimingStride;
    for (NSInteger part = 0; part < SGTimingStages; part++) {
        NSURL *url = [directory URLByAppendingPathComponent:[[parts[part] stringByDeletingPathExtension] stringByAppendingPathExtension:@"mlmodelc"]];
        NSInteger chunk = 0;
        // Each successful chunk overwrites only its own hidden state. CPU resumes at the failed prediction.
        for (int cpu = 0; cpu <= 1 && chunk < chunks; cpu++) @autoreleasepool {
            if (cancelled()) return NO;
#if TARGET_OS_IPHONE
            // Allow a float32 expansion of the largest 65 MB part plus activations and compiler workspace.
            if (os_proc_available_memory() < 512ull * 1024 * 1024) return NO;
#endif
            progress(part + 1, (part + (double)chunk / chunks) / SGTimingStages);
            MLModelConfiguration *config = [MLModelConfiguration new];
            config.computeUnits = cpu ? MLComputeUnitsCPUOnly : MLComputeUnitsCPUAndNeuralEngine;
            NSError *error = nil;
            MLModel *model = [MLModel modelWithContentsOfURL:url configuration:config error:&error];
            if (!model) continue;
            while (chunk < chunks) @autoreleasepool {
                if (cancelled()) return NO;
                if (!runChunk(model, part, chunk, audio, fd, text, scores, frames, &error)) {
                    if (!error) return NO;
                    break;
                }
                chunk++;
                progress(part + 1, (part + (double)chunk / chunks) / SGTimingStages);
            }
        }
        if (chunk != chunks) return NO;
    }
    return YES;
}

NSData *SGTimingInfer(NSURL *folder, NSData *pcm, SGTimingText *snapshot, NSString *language,
                      SGTimingCancelled cancelled, void (^progress)(NSInteger, double)) {
    NSInteger count = pcm.length / sizeof(float);
    if (!count || count > SGTimingMaxSeconds * SGTimingHz || cancelled()) return nil;
    NSInteger frames = (count + SGTimingHop - 1) / SGTimingHop;
    SGTimingTranscript *text;
    @autoreleasepool {
        NSData *tables = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"tables.json"]];
        text = [[SGTimingTranscript alloc] initWithTables:tables text:snapshot language:language];
    }
    if (text.vocabulary != 10288 || text.tokens.count > (NSUInteger)frames || cancelled()) return nil;
    NSUInteger bytes = frames * text.columns.count * sizeof(float);
    if (bytes > 96 * 1024 * 1024) return nil;
    NSMutableData *scores = [NSMutableData dataWithLength:bytes];
    FILE *hidden = SGTimingScratch();
    if (!hidden) return nil;
    BOOL ok = predict(folder, pcm, fileno(hidden), text, scores.mutableBytes, frames, cancelled, progress);
    fclose(hidden);
    if (!ok || cancelled()) return nil;
    return [text align:scores durationMs:count * 1000 / SGTimingHz cancelled:cancelled];
}
