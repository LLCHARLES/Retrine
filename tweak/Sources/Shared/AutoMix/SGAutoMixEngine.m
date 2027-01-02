#include "SGAutoMixEngine.h"
#include "SGAutoMixAnalysis.h"
#include "SGAutoMixEffects.h"
#include <stdatomic.h>
#include <string.h>

enum { maxOverlap = SGAutoMixMaxRate * (SGAutoMixSongSeconds + 1), capacity = maxOverlap + SGAutoMixMaxRate,
       phaseBits = 3, phaseMask = (1 << phaseBits) - 1 };
static float deck[2][capacity];
static uint32_t readAt, held, overlap, cycle, silentTail;
static uint64_t remaining;
typedef struct {
    uint64_t delay;
    double rate;
    UInt32 source, destination;
    SGAutoMixBlendPlan blend;
} Schedule;
static Schedule slots[2], current;
static _Atomic unsigned reading;
static _Atomic uint64_t recent;
static UInt32 origin, pulse, skipped, join, mixed, releaseAt;
static UInt32 incoming, bridgeEnd;
static double coverAt;
static bool stalled;
static float last[2], bridgeFrom[2];
static bool gathered;
static bool gatheringPull;
static uint64_t emitted;
static _Atomic double progress;
// A single publication prevents a late render from acknowledging a replacement plan.
static _Atomic uint64_t command;

SGAutoMixPhase SGAutoMixEnginePhase(void) {
    return atomic_load(&command) & phaseMask;
}

bool SGAutoMixGatherPull(void) {
    return gatheringPull;
}

uint64_t SGAutoMixEngineRecent(void) {
    return atomic_load(&recent);
}

void SGAutoMixEngineGather(UInt32 frames, uint64_t delayFrames, const SGAutoMixPlan *plan, double rate) {
    if (!frames || frames > maxOverlap) return;
    uint64_t before = atomic_load(&command);
    if ((before & phaseMask) != SGAutoMixIdle) return;
    uint64_t generation = (before >> 32) + 1;
    // Single main-thread writer. A render pins its slot before validating the generation.
    unsigned slot = 1 - atomic_load(&reading);
    Schedule s = {.delay = delayFrames, .rate = rate};
    if (plan && plan->blend.technique) {
        s.blend = plan->blend;
        s.source = llround(s.blend.sourceSeconds * rate);
        s.destination = llround(plan->seconds * rate);
        if (!s.source || s.source > frames || !s.destination) return;
    }
    slots[slot] = s;
    uint64_t after = (generation << 32) | ((uint64_t)slot << 31) | ((uint64_t)frames << phaseBits)
                   | (delayFrames ? SGAutoMixScheduled : SGAutoMixGathering);
    atomic_compare_exchange_strong(&command, &before, after);
}

bool SGAutoMixEngineUnschedule(void) {
    uint64_t before = atomic_load(&command);
    return (before & phaseMask) == SGAutoMixScheduled &&
        atomic_compare_exchange_strong(&command, &before, before & ~(uint64_t)phaseMask);
}

static void advance(uint64_t before, SGAutoMixPhase next) {
    uint64_t after = (before & ~(uint64_t)phaseMask) | next;
    atomic_compare_exchange_strong(&command, &before, after);
}

void SGAutoMixEngineBegin(double rate, bool buffered) {
    uint64_t before = atomic_load(&command);
    const double decaySeconds = .15;
    uint64_t decay = (uint64_t)llround(decaySeconds * rate);
    while ((before & phaseMask) == SGAutoMixReady || (before & phaseMask) == SGAutoMixGathering) {
        atomic_store(&progress, buffered ? -1 : 0);
        uint64_t next = (before & ~UINT64_C(0x7fffffff)) | (decay << phaseBits) | SGAutoMixMixing;
        if (atomic_compare_exchange_strong(&command, &before, next)) break;
    }
}

double SGAutoMixEngineProgress(void) {
    return atomic_load(&progress);
}

bool SGAutoMixEngineFinish(uint64_t bufferedFrames) {
    uint64_t snapshot = atomic_load(&command);
    if ((snapshot & phaseMask) != SGAutoMixMixing || snapshot >> 32 != cycle || !emitted) return false;
    // Everything still in Sing is a suffix of the stream emitted since the first overlap sample.
    if (emitted <= bufferedFrames) return false;
    uint64_t audible = emitted - bufferedFrames;
    UInt32 end = stalled ? overlap : MAX(overlap, bridgeEnd);
    if (audible >= end) {
        advance(snapshot, SGAutoMixIdle);
        return true;
    }
    return atomic_exchange(&progress, (double)audible / end) < 0;
}

void SGAutoMixEngineCancel(bool discontinuity) {
    if (discontinuity) {
        atomic_fetch_and(&command, ~(uint64_t)phaseMask);
        return;
    }
    uint64_t before = atomic_load(&command);
    while ((before & phaseMask) != SGAutoMixIdle &&
           !atomic_compare_exchange_strong(&command, &before, (before & ~(uint64_t)phaseMask) | SGAutoMixDraining)) {}
}

static float dry(int c, UInt32 i) {
    float x = deck[c][(readAt + i) % capacity];
    return x * ramp((held - i) / (.015 * current.rate));
}

static float sampleAt(int c, double offset) {
    offset = fmin(current.source - 1, offset);
    UInt32 index = (UInt32)offset, at = (origin + index) % capacity;
    float x = deck[c][at];
    return x + (deck[c][(at + 1) % capacity] - x) * (offset - index);
}

static void alignLanding(void) {
    SGAutoMixBlendPlan *p = &current.blend;
    origin = (readAt + capacity - (current.source - held)) % capacity;
    pulse = skipped = 0;
    join = MIN(held, (UInt32)llround(.015 * current.rate));
    overlap = current.destination;
    if (!p->pulses) {
        overlap = MIN(overlap, held);
        origin = readAt;
        return;
    }
    // Ready played into the deck while the command landed. Splice onto the closest
    // whole shared bar, then follow the two actual grids, never the player's clock.
    double late = (current.source - held) / current.rate;
    for (unsigned i = p->perBar; i < p->pulses; i += p->perBar) {
        if (fabs(p->beats[i].source - late) < fabs(p->beats[skipped].source - late)) skipped = i;
    }
    if (skipped) overlap = llround(p->beats[p->pulses - skipped].destination * current.rate);
}

static double sourceFrame(unsigned at, double *loop, float *splice) {
    SGAutoMixBlendPlan *p = &current.blend;
    if (!p->pulses) return at;
    double time = at / current.rate;
    SGAutoMixBeat *beat = p->beats;
    while (pulse + 1 < p->pulses - skipped && time >= beat[pulse + 1].destination) pulse++;
    double period = beat[pulse + 1].destination - beat[pulse].destination;
    double phase = (time - beat[pulse].destination) / period;
    unsigned k = skipped + pulse;
    if (p->technique == SGAutoMixBuild && pulse >= (p->pulses - skipped) / 2) {
        unsigned first = (p->pulses - skipped) / 2;
        k = skipped + first;
        unsigned step = 1u << (3 * (pulse - first) / first);
        double width = (beat[k + 1].source - beat[k].source) / step;
        double part = phase * step;
        if (part >= 1 || pulse > first) {
            double lastWidth = width;
            if (part < 1) lastWidth = (beat[k + 1].source - beat[k].source) / (1u << (3 * (pulse - first - 1) / first));
            *loop = (beat[k].source + lastWidth + (part - floor(part)) * width) * current.rate;
            *splice = ramp((part - floor(part)) * period / (.005 * step));
        }
        return (beat[k].source + (part - floor(part)) * width) * current.rate;
    }
    return (beat[k].source + phase * (beat[k + 1].source - beat[k].source)) * current.rate;
}

static OSStatus perform(UInt32 frames, AudioBufferList *data, UInt32 *sounding,
                        SGAutoMixPull pull, void *context, uint64_t snapshot) {
    bool draining = (snapshot & phaseMask) == SGAutoMixDraining;
    UInt32 prefix = held > current.source ? MIN(frames, held - current.source) : 0;
    struct { AudioBufferList list; AudioBuffer more; } input;
    input.list.mNumberBuffers = 2;
    for (int c = 0; c < 2; ++c) {
        float *out = data->mBuffers[c].mData;
        for (UInt32 i = 0; i < prefix; ++i) out[i] = dry(c, i);
        input.list.mBuffers[c] = (AudioBuffer){1, (frames - prefix) * sizeof(float), out + prefix};
    }
    held -= prefix;
    readAt = (readAt + prefix) % capacity;
    UInt32 fresh = 0;
    OSStatus status = prefix == frames ? noErr : pull(context, frames - prefix, &input.list, &fresh);
    if (status) fresh = 0;
    if (!mixed && !fresh && prefix < frames) {
        UInt32 tail = MIN(held, frames - prefix);
        for (int c = 0; c < 2; ++c) {
            float *out = input.list.mBuffers[c].mData;
            for (UInt32 i = 0; i < tail; i++) out[i] = dry(c, i);
        }
        held -= tail;
        readAt = (readAt + tail) % capacity;
        prefix += tail;
        if (!held) advance(snapshot, SGAutoMixIdle);
    }
    if (!mixed && fresh) {
        alignLanding();
        if (snapshot == atomic_load(&command))
            atomic_store(&recent, ((atomic_load(&recent) << 8) | current.blend.technique)
                & ((UINT64_C(1) << (8 * SGAutoMixHistory)) - 1));
    }
    UInt32 release = MAX(1, (UInt32)llround(.015 * current.rate));
    if (draining && !releaseAt) releaseAt = mixed + release;
    // Covered frames advance the audible envelope, but only real incoming frames
    // advance the beat grid. A resumed pull thus rejoins on its own beat.
    UInt32 tail = mixed + fresh < overlap ? MIN(frames - prefix - fresh, overlap - mixed - fresh) : 0;
    for (UInt32 i = 0; i < fresh + tail && (mixed < overlap || (!stalled && mixed < bridgeEnd)); ++i, ++mixed) {
        bool gap = i >= fresh;
        double loop = 0;
        float splice = 1;
        if (gap != stalled) {
            stalled = gap;
            bridgeEnd = mixed + release;
            if (gap) coverAt = sourceFrame(incoming, &loop, &splice);
            for (int c = 0; c < 2; ++c) bridgeFrom[c] = last[c];
        }
        double frame = gap ? coverAt : mixed < overlap ? sourceFrame(incoming, &loop, &splice) : 0;
        float blend = mixed < bridgeEnd ? ramp(1 - (float)(bridgeEnd - mixed - 1) / release) : 1;
        for (int c = 0; c < 2; c++) {
            float *out = input.list.mBuffers[c].mData;
            float sample;
            if (mixed < overlap) {
                float old = sampleAt(c, frame);
                if (splice < 1) old = splice * old + (1 - splice) * sampleAt(c, loop);
                if (mixed < join) {
                    float f = ramp((float)mixed / join);
                    old = (1 - f) * dry(c, mixed) + f * old;
                }
                // Keep filter and delay history contiguous even during dry cover.
                sample = mixFX(&current.blend, c, old, gap ? 0 : out[i], mixed, overlap, current.rate);
                if (gap) sample = fminf(1, fmaxf(-1, old));
                else if (draining) sample = out[i] + (sample - out[i]) * ramp(((double)releaseAt - mixed) / release);
            } else {
                sample = out[i];
            }
            if (blend < 1) sample = (1 - blend) * bridgeFrom[c] + blend * sample;
            if (gap) sample *= ramp((float)(overlap - mixed) / release);
            out[i] = last[c] = sample;
        }
        if (gap) coverAt += (double)current.source / current.destination;
        else ++incoming;
    }
    if (draining && (mixed >= releaseAt || mixed >= overlap || !fresh)) advance(snapshot, SGAutoMixIdle);
    if (mixed) emitted += fresh + tail;
    UInt32 produced = prefix + fresh + tail;
    if (sounding) *sounding = produced;
    if (produced < frames) for (int c = 0; c < 2; c++)
        memset((float *)data->mBuffers[c].mData + produced, 0, (frames - produced) * sizeof(float));
    return produced ? noErr : status;
}

OSStatus SGAutoMixEngineStage(UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGAutoMixPull pull, void *context) {
    uint64_t snapshot = atomic_load(&command);
    SGAutoMixPhase phase = snapshot & phaseMask;
    if (phase == SGAutoMixIdle || !frames) return pull(context, frames, data, sounding);
    AudioBuffer *lanes = data->mBuffers;
    if (frames > SGAutoMixMaxRate || data->mNumberBuffers != 2 || !lanes[0].mData || !lanes[1].mData ||
        lanes[0].mNumberChannels != 1 || lanes[1].mNumberChannels != 1 || lanes[0].mData == lanes[1].mData ||
        lanes[0].mDataByteSize / sizeof(float) < frames || lanes[1].mDataByteSize / sizeof(float) < frames) {
        advance(snapshot, SGAutoMixIdle);
        return pull(context, frames, data, sounding);
    }
    if (cycle != snapshot >> 32) {
        unsigned slot = (snapshot >> 31) & 1;
        atomic_store(&reading, slot);
        if (snapshot != atomic_load(&command)) return pull(context, frames, data, sounding);
        current = slots[slot];
        cycle = snapshot >> 32;
        remaining = current.delay;
        emitted = 0;
        mixed = releaseAt = incoming = bridgeEnd = 0;
        stalled = false;
        gathered = false;
        readAt = held = overlap = silentTail = 0;
    }
    UInt32 extra = frames;
    if (phase == SGAutoMixScheduled) {
        if (remaining >= frames) {
            UInt32 got = 0;
            OSStatus status = pull(context, frames, data, &got);
            if (sounding) *sounding = status ? 0 : got;
            if (!status) remaining -= got;
            if (!remaining) advance(snapshot, SGAutoMixGathering);
            return status;
        }
        extra -= (UInt32)remaining;
        remaining = 0;
        uint64_t next = (snapshot & ~(uint64_t)phaseMask) | SGAutoMixGathering;
        if (!atomic_compare_exchange_strong(&command, &snapshot, next)) return pull(context, frames, data, sounding);
        snapshot = next;
        phase = SGAutoMixGathering;
    }
    UInt32 target = ((uint32_t)snapshot & 0x7fffffff) >> phaseBits;
    OSStatus status = noErr;
    bool shortPull = false, fullDeck = false;
    if (phase == SGAutoMixGathering) {
        // Read at most one extra slice, only until the handover is buffered.
        UInt32 want = frames + (target - held < extra ? target - held : extra);
        if (current.blend.technique && target - held <= extra) {
            // The rest of this slice already plays from the ready deck. Reading past
            // the exact grid endpoint shifts the origin and can hit the next song.
            want = frames - extra + 2 * (target - held);
            fullDeck = true;
        }
        if (want > capacity - held) want = capacity - held;
        while (want) {
            UInt32 at = (readAt + held) % capacity;
            UInt32 count = want < capacity - at ? want : capacity - at;
            struct { AudioBufferList list; AudioBuffer more; } part;
            part.list.mNumberBuffers = 2;
            for (int c = 0; c < 2; ++c)
                part.list.mBuffers[c] = (AudioBuffer){1, count * sizeof(float), deck[c] + at};
            UInt32 got = 0;
            gatheringPull = true;
            status = pull(context, count, &part.list, &got);
            gatheringPull = false;
            if (status) break;
            UInt32 end = SGAutoMixSoundEnd(deck[0] + at, deck[1] + at, got);
            silentTail = end ? got - end : silentTail + got;
            held += got;
            if (got < count) {
                shortPull = true;
                break;
            }
            want -= count;
        }
    }
    if (current.blend.technique && gathered && (phase == SGAutoMixMixing || (phase == SGAutoMixDraining && mixed)))
        return perform(frames, data, sounding, pull, context, snapshot);
    if (phase == SGAutoMixMixing && !overlap) {
        UInt32 decay = target;
        if (silentTail > decay) held -= silentTail - decay;
        overlap = held;
    }
    UInt32 old = frames < held ? frames : held, fresh = 0;
    if (phase == SGAutoMixMixing) {
        status = pull(context, frames, data, &fresh);
        if (status) fresh = 0;
    }
    for (int c = 0; c < 2; ++c) {
        float *out = lanes[c].mData;
        for (UInt32 i = 0; i < old; ++i) {
            float sample = deck[c][(readAt + i) % capacity];
            out[i] = i < fresh ? SGAutoMixBlend(sample, out[i], (float)(overlap - held + i + 1) / overlap) : sample;
        }
    }
    held -= old;
    if (silentTail > held) silentTail = held;
    readAt = (readAt + old) % capacity;
    UInt32 produced = old > fresh ? old : fresh;
    // An unanswered skip can exhaust the ready deck. Continue from the same decoder in this slice.
    if ((phase == SGAutoMixDraining || phase == SGAutoMixReady) && old < frames) {
        struct { AudioBufferList list; AudioBuffer more; } tail;
        tail.list.mNumberBuffers = 2;
        for (int c = 0; c < 2; ++c)
            tail.list.mBuffers[c] = (AudioBuffer){1, (frames - old) * sizeof(float), (float *)lanes[c].mData + old};
        status = pull(context, frames - old, &tail.list, &fresh);
        if (!status) produced += fresh;
    }
    if (produced < frames) for (int c = 0; c < 2; ++c)
        memset((float *)lanes[c].mData + produced, 0, (frames - produced) * sizeof(float));
    if (sounding) *sounding = produced;
    if (phase == SGAutoMixGathering) {
        if (shortPull || status) advance(snapshot, held ? SGAutoMixDraining : SGAutoMixIdle);
        else if (fullDeck || held == target) {
            gathered = true;
            advance(snapshot, SGAutoMixReady);
        }
    } else if (phase == SGAutoMixMixing) {
        emitted += sounding ? produced : frames;
    } else if (!held) advance(snapshot, SGAutoMixIdle);
    return produced ? noErr : status;
}
