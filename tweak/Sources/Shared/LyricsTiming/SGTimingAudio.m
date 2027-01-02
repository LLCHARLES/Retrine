#import "SGTimingAudio.h"
#import <AudioToolbox/AudioToolbox.h>
#import <stdatomic.h>

NSData *SGTimingDecode(NSURL *file, SGTimingCancelled cancelled) {
    ExtAudioFileRef audio;
    if (!file.isFileURL || ExtAudioFileOpenURL((__bridge CFURLRef)file, &audio)) return nil;
    AudioStreamBasicDescription format = {
        .mSampleRate = SGTimingHz, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mFramesPerPacket = 1,
        .mChannelsPerFrame = 1, .mBitsPerChannel = 32, .mBytesPerPacket = 4, .mBytesPerFrame = 4
    };
    OSStatus status = ExtAudioFileSetProperty(audio, kExtAudioFileProperty_ClientDataFormat, sizeof(format), &format);
    NSMutableData *pcm = [NSMutableData data];
    float samples[4096];
    BOOL complete = NO;
    while (!status && !cancelled()) {
        UInt32 count = sizeof(samples) / sizeof(*samples);
        AudioBufferList buffer = {1, {{1, sizeof(samples), samples}}};
        status = ExtAudioFileRead(audio, &count, &buffer);
        if (status || pcm.length / sizeof(float) + count > SGTimingMaxSeconds * SGTimingHz) break;
        if (!count) { complete = YES; break; }
        [pcm appendBytes:samples length:count * sizeof(float)];
    }
    ExtAudioFileDispose(audio);
    return complete && pcm.length ? pcm : nil;
}

// Static lifetime: even a callback already admitted at teardown cannot touch freed memory.
enum { BlockSamples = 1024, BlockCount = 256 };
typedef struct {
    uint32_t count, rate;
    float samples[BlockSamples];
} SGTimingBlock;
static SGTimingBlock ring[BlockCount];
static _Atomic uint64_t head, tail, overruns;

void SGTimingPush(const float *samples, uint32_t count, double rate) {
    if (rate != 44100 && rate != 48000 && rate != 88200 && rate != 96000) return;
    uint64_t at = atomic_load_explicit(&head, memory_order_relaxed);
    while (count) {
        if (at - atomic_load_explicit(&tail, memory_order_acquire) == BlockCount) {
            atomic_fetch_add_explicit(&overruns, 1, memory_order_relaxed);
            break;
        }
        SGTimingBlock *b = &ring[at++ % BlockCount];
        b->rate = (uint32_t)rate;
        b->count = MIN(count, (uint32_t)BlockSamples);
        memcpy(b->samples, samples, b->count * sizeof(float));
        count -= b->count;
        samples += b->count;
    }
    atomic_store_explicit(&head, at, memory_order_release);
}

uint64_t SGTimingWritePosition(void) { return atomic_load_explicit(&head, memory_order_acquire); }

@implementation SGTimingCapture {
    NSMutableData *_pcm;
    NSMutableIndexSet *_covered;
    NSInteger _length, _next;
    uint64_t _overruns;
    uint32_t _rate, _phase;
    double _sum, _last;
    BOOL _playing;
}
- (instancetype)initWithDuration:(double)duration {
    if (!(self = [super init]) || !(duration > 0 && duration <= SGTimingMaxSeconds)) return nil;
    _length = llround(duration * SGTimingHz);
    if (!_length) return nil;
    _pcm = [NSMutableData dataWithLength:_length * sizeof(int16_t)];
    _covered = [NSMutableIndexSet indexSet];
    _overruns = atomic_load(&overruns);
    atomic_store(&tail, SGTimingWritePosition());
    return self;
}

- (void)drainTo:(uint64_t)end seconds:(double)seconds playing:(BOOL)playing {
    uint64_t start = atomic_load_explicit(&tail, memory_order_relaxed);
    if (end < start) return;
    uint64_t drops = atomic_load(&overruns);
    BOOL valid = playing && isfinite(seconds) && seconds >= 0 && seconds <= (double)_length / SGTimingHz;
    BOOL continuous = valid && _playing && drops == _overruns;
    double span = 0;
    for (uint64_t i = start; i < end; i++) {
        SGTimingBlock *block = &ring[i % BlockCount];
        if (_rate && _rate != block->rate) continuous = NO;
        _rate = block->rate;
        span += (double)block->count / _rate;
    }
    // Compare the clock with rendered time, not wall time. Drop the interval containing a seek.
    const double toleranceSeconds = 0.10;
    if (!continuous || fabs(seconds - _last - span) > toleranceSeconds ||
        fabs(seconds - span - (double)_next / SGTimingHz) > toleranceSeconds) {
        _next = valid ? llround(seconds * SGTimingHz) : 0;
        _phase = 0;
        _sum = 0;
    } else {
        NSInteger first = _next;
        int16_t *pcm = _pcm.mutableBytes;
        for (uint64_t i = start; i < end; i++) {
            SGTimingBlock *b = &ring[i % BlockCount];
            for (uint32_t j = 0; j < b->count && _next < _length; j++) {
                float value = b->samples[j];
                if (!isfinite(value)) value = 0;
                uint32_t used = MIN(_rate - _phase, (uint32_t)SGTimingHz);
                _sum += value * used;
                _phase += used;
                if (_phase == _rate) {
                    pcm[_next++] = (int16_t)lrint(fmax(-1, fmin(1, _sum / _rate)) * INT16_MAX);
                    _phase = SGTimingHz - used;
                    _sum = value * _phase;
                }
            }
        }
        [_covered addIndexesInRange:NSMakeRange(first, _next - first)];
    }
    _last = seconds;
    _playing = valid;
    _overruns = drops;
    atomic_store_explicit(&tail, end, memory_order_release);
}
- (double)coverage { return (double)_covered.count / _length; }
- (NSData *)completedPCM {
    // Leave room for the opening lookup and the handoff before the player advances.
    if (_length - _covered.count > (NSUInteger)MIN(3 * SGTimingHz, _length / 20)) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:_length * sizeof(float)];
    const int16_t *samples = _pcm.bytes;
    float *out = data.mutableBytes;
    for (NSInteger i = 0; i < _length; i++) out[i] = samples[i] / (float)INT16_MAX;
    return data;
}
@end
