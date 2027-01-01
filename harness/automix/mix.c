#include "Shared/AutoMix/SGAutoMixEngine.h"
#include "Shared/AutoMix/SGAutoMixAnalysis.h"
#include <assert.h>
#include <stdio.h>

static OSStatus pull(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    int *position = context;
    for (UInt32 i = 0; i < frames; i++) {
        float x = ++*position / 128.f;
        ((float *)data->mBuffers[0].mData)[i] = x;
        ((float *)data->mBuffers[1].mData)[i] = -x;
    }
    if (sounding) *sounding = frames;
    return noErr;
}

static OSStatus shortPull(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    return pull(context, 6, data, sounding);
}

enum { slice = 509 };
static float left[slice], right[slice];
static struct { AudioBufferList list; AudioBuffer more; } stereo =
    {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
static struct { unsigned at, beat, limit; bool incoming; } track;

static OSStatus music(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    if (track.limit && frames > track.limit) frames = track.limit;
    for (unsigned i = 0; i < frames; ++i, ++track.at) {
        float x = track.beat ? (track.at % track.beat ? 0 : .8f) : track.incoming ? -.47f : .81f;
        for (int c = 0; c < 2; ++c)
            ((float *)data->mBuffers[c].mData)[i] = track.beat && c != track.incoming ? 0 : x;
    }
    if (sounding) *sounding = frames;
    return noErr;
}

static unsigned render(unsigned frames) {
    UInt32 got;
    assert(!SGAutoMixEngineStage(frames, &stereo.list, &got, music, NULL));
    return got;
}

static void play(unsigned frames) {
    while (frames) {
        unsigned want = frames < slice ? frames : slice;
        assert(render(want) == want);
        frames -= want;
    }
}

static void gather(SGAutoMixTechnique technique, unsigned rate, bool clicks, unsigned lag) {
    SGAutoMixPlan plan = {.seconds = 3.84, .blend = {
        .technique = technique, .sourceSeconds = 4, .beatSeconds = .48, .pulses = 8, .perBar = 4}};
    for (unsigned i = 1; i <= 8; ++i) plan.blend.beats[i] = (SGAutoMixBeat){i * .50f, i * .48f};
    track = (typeof(track)){.beat = clicks ? rate / 2 : 0};
    SGAutoMixEngineGather(4 * rate, 0, &plan, rate);
    play(4 * rate);
    assert(SGAutoMixEnginePhase() == SGAutoMixReady);
    play(lag);
    track = (typeof(track)){.incoming = true, .beat = clicks ? rate * 48 / 100 : 0};
    SGAutoMixEngineBegin(rate, true);
}

static void checkBeats(unsigned lag) {
    gather(SGAutoMixSmooth, 48000, true, lag);
    unsigned beats = lag > 48000 ? 4 : 8;
    for (unsigned beat = 0; beat < beats; ++beat) {
        assert(render(1) == 1);
        if (beat) assert(left[0] > .12f && right[0] > .12f);
        play(23039);
    }
    assert(SGAutoMixEngineFinish(4800) && SGAutoMixEnginePhase() == SGAutoMixMixing);
    assert(SGAutoMixEngineProgress() > .9 && SGAutoMixEngineProgress() < 1);
    assert(SGAutoMixEngineFinish(0) && SGAutoMixEnginePhase() == SGAutoMixIdle);
}

static void checkRunway(void) {
    SGAutoMixPlan plan = {.seconds = 4, .blend = {
        .technique = SGAutoMixSmooth, .sourceSeconds = 4, .beatSeconds = .5, .pulses = 8, .perBar = 4}};
    for (unsigned i = 1; i <= 8; ++i) plan.blend.beats[i] = (SGAutoMixBeat){i * .5f, i * .5f};
    track = (typeof(track)){.beat = 4000};
    SGAutoMixEngineGather(36000, 23, &plan, 8000);
    play(36200);
    assert(track.at == 72023 && SGAutoMixEnginePhase() == SGAutoMixReady);
    track = (typeof(track)){.incoming = true, .beat = 4000};
    SGAutoMixEngineBegin(8000, true);
    play(3823);
    assert(!track.at && !SGAutoMixEngineFinish(0));
    play(4000);
    assert(render(1) == 1 && right[0] > .12f);
    SGAutoMixEngineCancel(true);
}

static OSStatus unavailable(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    *sounding = 0;
    return *(OSStatus *)context;
}

static void checkStall(bool direct, unsigned before) {
    gather(SGAutoMixSmooth, 8000, false, 0);
    play(before);
    float previous = before ? left[(before - 1) % slice] : .81f;
    for (unsigned part = 0; part < 4; ++part) {
        UInt32 got = 0;
        OSStatus error = part == 2 ? kAudio_ParamError : noErr;
        track.limit = part ? 0 : 7;
        SGAutoMixPull source = part == 1 || part == 2 ? unavailable : music;
        assert(!SGAutoMixEngineStage(slice, &stereo.list, direct ? NULL : &got, source, &error));
        assert(direct || got == slice);
        for (unsigned i = 0; i < slice; ++i) {
            assert(left[i] == right[i] && fabsf(left[i] - previous) < .02f);
            previous = left[i];
        }
        if (part < 3) assert(previous == .81f && track.at == before + 7);
    }
    assert(track.at == before + 516 && previous < .80f);
    SGAutoMixEngineFinish(4 * slice);
    if (before) assert(fabs(SGAutoMixEngineProgress() - 8000. / 30720) < 1e-6);
    else assert(SGAutoMixEngineProgress() < 0);
    play(30720 - before - 4 * slice);
    assert(track.at == 29200 && SGAutoMixEnginePhase() == SGAutoMixMixing);
    SGAutoMixEngineFinish(1);
    assert(SGAutoMixEnginePhase() == SGAutoMixMixing);
    assert(SGAutoMixEngineFinish(0) && SGAutoMixEnginePhase() == SGAutoMixIdle);
}

static void checkResumedBeat(void) {
    gather(SGAutoMixSmooth, 8000, true, 0);
    play(4800);
    OSStatus error = kAudio_ParamError;
    assert(!SGAutoMixEngineStage(slice, &stereo.list, NULL, unavailable, &error));
    play(2880);
    assert(render(1) == 1 && left[0] > .6f && right[0] > .3f);
    SGAutoMixEngineCancel(true);
}

static void checkEffect(SGAutoMixTechnique fx) {
    unsigned rate = 96000, frames = 368640;
    gather(fx, rate, false, 8000);
    float previous = .81f;
    while (frames) {
        unsigned n = frames > slice ? slice : frames;
        assert(render(n) == n);
        for (unsigned i = 0; i < n; i++) {
            assert(left[i] == right[i] && fabsf(left[i]) <= 1);
            assert(fabsf(left[i] - previous) < .02f);
            previous = left[i];
        }
        frames -= n;
    }
    assert(previous == -.47f && render(slice) == slice && left[0] == -.47f && right[slice - 1] == -.47f);
    SGAutoMixEngineFinish(0);
    assert(SGAutoMixEnginePhase() == SGAutoMixIdle);
    gather(fx, 8000, false, 0);
    play(16000);
    track.limit = 7;
    assert(render(slice) == slice && fabsf(left[7] - left[6]) < .02f && right[slice - 1] == .81f);
    track.limit = 0;
    SGAutoMixEngineCancel(false);
    assert(render(slice) == slice && SGAutoMixEnginePhase() == SGAutoMixIdle && left[slice - 1] == -.47f);
}

int main(void) {
    float quiet[5] = {0}, right[5] = {0, .05f, -.05f, .001f, 0};
    assert(SGAutoMixSoundEnd(quiet, right, 5) == 3);
    SGAutoMixPlan plan;
    SGAutoMixStructure a = {180, 170, 120}, b = {200, 12, 120};
    assert(SGAutoMixPlanFor(a, b, 8, NULL, &plan) && plan.pair.exit == 166 && plan.pair.entry == 8);
    assert(!SGAutoMixPlanFor(a, b, 5, &(SGAutoMixPair){NAN, 1}, &plan));
    assert(!SGAutoMixPlanFor(a, b, 5, &(SGAutoMixPair){150, 200}, &plan));
    assert(fabsf(SGAutoMixBlend(.5f, 0, .5f) - .35355339f) < 1e-6f);
    assert(SGAutoMixBlend(1, 1, .5f) == 1);
    float l[8], r[8];
    struct { AudioBufferList list; AudioBuffer more; } buffers = {{2, {{1, sizeof l, l}}}, {1, sizeof r, r}};
    int cursor = 0;
    UInt32 got = 0;
    SGAutoMixEngineGather(8, 0, NULL, 48000);
    assert(!SGAutoMixEngineStage(8, &buffers.list, &got, pull, &cursor));
    assert(got == 8 && l[7] == .0625f && r[0] == -1.f / 128 && SGAutoMixEnginePhase() == SGAutoMixReady);
    SGAutoMixEngineBegin(48000, false);
    cursor = 56;
    assert(!SGAutoMixEngineStage(8, &buffers.list, &got, pull, &cursor));
    assert(fabsf(l[3] - .39774756f) < 1e-6f && fabsf(r[7] + .5f) < 1e-6f);
    SGAutoMixEngineFinish(0);
    assert(SGAutoMixEnginePhase() == SGAutoMixIdle);
    cursor = 0;
    SGAutoMixEngineGather(4, 0, NULL, 48000);
    assert(!SGAutoMixEngineStage(4, &buffers.list, NULL, pull, &cursor));
    SGAutoMixEngineCancel(false);
    assert(!SGAutoMixEngineStage(8, &buffers.list, &got, pull, &cursor));
    assert(got == 8 && l[0] == 5.f / 128 && l[7] == 12.f / 128);
    SGAutoMixEngineGather(UINT32_MAX, 0, NULL, 48000);
    assert(SGAutoMixEnginePhase() == SGAutoMixIdle);
    cursor = 0;
    SGAutoMixEngineGather(8, 0, NULL, 48000);
    assert(!SGAutoMixEngineStage(4, &buffers.list, &got, shortPull, &cursor));
    assert(got == 4 && SGAutoMixEnginePhase() == SGAutoMixDraining);
    assert(!SGAutoMixEngineStage(8, &buffers.list, &got, pull, &cursor));
    assert(l[0] == 5.f / 128 && r[7] == -12.f / 128);
    checkBeats(0);
    checkBeats(6576);
    checkBeats(62400);
    checkRunway();
    checkStall(false, 0);
    checkStall(false, 8000);
    checkStall(true, 0);
    checkStall(true, 8000);
    checkResumedBeat();
    for (int fx = SGAutoMixSmooth; fx < SGAutoMixTechniqueCount; ++fx) checkEffect(fx);
    assert((SGAutoMixEngineRecent() >> 32) == SGAutoMixWash);
    puts("PASS AutoMix cues, stereo gains, deck handoff, pressure and lossless drain");
}
