#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define BB_MAX_SLOTS 8
#define BB_MAX_VOICES 8

typedef struct {
    float *samples;
    size_t frames; /* stereo frames (2 floats per frame) */
} bb_clip;

typedef struct {
    _Atomic uint32_t active;
    _Atomic uint32_t slot;
    _Atomic uint64_t pos;
    _Atomic float gain;
} bb_voice;

static bb_clip g_clips[BB_MAX_SLOTS];
static bb_voice g_voices[BB_MAX_VOICES];
static _Atomic uint32_t g_next_voice = 0;
static _Atomic uint32_t g_running = 0;

#if defined(__APPLE__)
#include <AudioToolbox/AudioToolbox.h>

static AudioComponentInstance g_unit = NULL;

static OSStatus bb_render_cb(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
) {
    (void)inRefCon;
    (void)ioActionFlags;
    (void)inTimeStamp;
    (void)inBusNumber;

    if (!ioData || ioData->mNumberBuffers < 1) {
        return noErr;
    }

    float *out = (float *)ioData->mBuffers[0].mData;
    size_t frames = (size_t)inNumberFrames;
    memset(out, 0, frames * 2 * sizeof(float));

    if (!atomic_load_explicit(&g_running, memory_order_acquire)) {
        return noErr;
    }

    for (int v = 0; v < BB_MAX_VOICES; v++) {
        if (!atomic_load_explicit(&g_voices[v].active, memory_order_acquire)) {
            continue;
        }
        uint32_t slot = atomic_load_explicit(&g_voices[v].slot, memory_order_relaxed);
        if (slot >= BB_MAX_SLOTS || !g_clips[slot].samples || g_clips[slot].frames == 0) {
            atomic_store_explicit(&g_voices[v].active, 0, memory_order_release);
            continue;
        }

        size_t clip_frames = g_clips[slot].frames;
        const float *src = g_clips[slot].samples;
        uint64_t pos = atomic_load_explicit(&g_voices[v].pos, memory_order_relaxed);
        float gain = atomic_load_explicit(&g_voices[v].gain, memory_order_relaxed);

        size_t avail = (pos < clip_frames) ? (clip_frames - (size_t)pos) : 0;
        size_t n = (avail < frames) ? avail : frames;

        for (size_t i = 0; i < n; i++) {
            size_t si = ((size_t)pos + i) * 2;
            size_t di = i * 2;
            out[di] += src[si] * gain;
            out[di + 1] += src[si + 1] * gain;
        }

        pos += n;
        if (pos >= clip_frames) {
            atomic_store_explicit(&g_voices[v].active, 0, memory_order_release);
        } else {
            atomic_store_explicit(&g_voices[v].pos, pos, memory_order_relaxed);
        }
    }

    /* Soft clip to prevent digital overs if multiple chimes overlap */
    for (size_t i = 0; i < frames * 2; i++) {
        float s = out[i];
        if (s > 1.0f) s = 1.0f;
        else if (s < -1.0f) s = -1.0f;
        out[i] = s;
    }

    return noErr;
}

uint64_t bb_audio_load(uint32_t slot, const float *samples, size_t sample_count) {
    if (slot >= BB_MAX_SLOTS || !samples || sample_count < 2) {
        return 0;
    }
    if (atomic_load_explicit(&g_running, memory_order_acquire)) {
        return 0;
    }
    size_t frames = sample_count / 2;
    size_t bytes = frames * 2 * sizeof(float);
    float *copy = (float *)malloc(bytes);
    if (!copy) {
        return 0;
    }
    memcpy(copy, samples, bytes);
    free(g_clips[slot].samples);
    g_clips[slot].samples = copy;
    g_clips[slot].frames = frames;
    return 1;
}

uint64_t bb_audio_open(uint32_t sample_rate) {
    if (g_unit != NULL) {
        return 1;
    }
    if (sample_rate == 0) {
        sample_rate = 48000;
    }

    AudioComponentDescription desc;
    memset(&desc, 0, sizeof(desc));
    desc.componentType = kAudioUnitType_Output;
    desc.componentSubType = kAudioUnitSubType_DefaultOutput;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent comp = AudioComponentFindNext(NULL, &desc);
    if (!comp) {
        return 0;
    }
    if (AudioComponentInstanceNew(comp, &g_unit) != noErr || !g_unit) {
        g_unit = NULL;
        return 0;
    }

    AudioStreamBasicDescription fmt;
    memset(&fmt, 0, sizeof(fmt));
    fmt.mSampleRate = (Float64)sample_rate;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    fmt.mFramesPerPacket = 1;
    fmt.mChannelsPerFrame = 2;
    fmt.mBitsPerChannel = 32;
    fmt.mBytesPerFrame = 2 * sizeof(float);
    fmt.mBytesPerPacket = 2 * sizeof(float);

    if (AudioUnitSetProperty(
            g_unit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input,
            0,
            &fmt,
            sizeof(fmt)
        ) != noErr) {
        AudioComponentInstanceDispose(g_unit);
        g_unit = NULL;
        return 0;
    }

    AURenderCallbackStruct cb;
    cb.inputProc = bb_render_cb;
    cb.inputProcRefCon = NULL;
    if (AudioUnitSetProperty(
            g_unit,
            kAudioUnitProperty_SetRenderCallback,
            kAudioUnitScope_Input,
            0,
            &cb,
            sizeof(cb)
        ) != noErr) {
        AudioComponentInstanceDispose(g_unit);
        g_unit = NULL;
        return 0;
    }

    if (AudioUnitInitialize(g_unit) != noErr) {
        AudioComponentInstanceDispose(g_unit);
        g_unit = NULL;
        return 0;
    }

    for (int v = 0; v < BB_MAX_VOICES; v++) {
        atomic_store_explicit(&g_voices[v].active, 0, memory_order_relaxed);
    }
    atomic_store_explicit(&g_running, 1, memory_order_release);

    if (AudioOutputUnitStart(g_unit) != noErr) {
        atomic_store_explicit(&g_running, 0, memory_order_release);
        AudioUnitUninitialize(g_unit);
        AudioComponentInstanceDispose(g_unit);
        g_unit = NULL;
        return 0;
    }
    return 1;
}

uint64_t bb_audio_play(uint32_t slot, float gain) {
    if (slot >= BB_MAX_SLOTS || !atomic_load_explicit(&g_running, memory_order_acquire)) {
        return 0;
    }
    if (!g_clips[slot].samples || g_clips[slot].frames == 0) {
        return 0;
    }
    if (gain <= 0.0f) {
        return 1;
    }
    if (gain > 1.0f) {
        gain = 1.0f;
    }

    /* Pick an idle voice, or steal round-robin if all voices are busy */
    int pick = -1;
    for (int i = 0; i < BB_MAX_VOICES; i++) {
        if (!atomic_load_explicit(&g_voices[i].active, memory_order_acquire)) {
            pick = i;
            break;
        }
    }
    if (pick < 0) {
        uint32_t idx = atomic_fetch_add_explicit(&g_next_voice, 1, memory_order_relaxed);
        pick = (int)(idx % BB_MAX_VOICES);
        atomic_store_explicit(&g_voices[pick].active, 0, memory_order_release);
    }

    atomic_store_explicit(&g_voices[pick].slot, slot, memory_order_relaxed);
    atomic_store_explicit(&g_voices[pick].pos, 0, memory_order_relaxed);
    atomic_store_explicit(&g_voices[pick].gain, gain, memory_order_relaxed);
    atomic_store_explicit(&g_voices[pick].active, 1, memory_order_release);
    return 1;
}

void bb_audio_close(void) {
    atomic_store_explicit(&g_running, 0, memory_order_release);
    if (g_unit != NULL) {
        AudioOutputUnitStop(g_unit);
        AudioUnitUninitialize(g_unit);
        AudioComponentInstanceDispose(g_unit);
        g_unit = NULL;
    }
    for (int v = 0; v < BB_MAX_VOICES; v++) {
        atomic_store_explicit(&g_voices[v].active, 0, memory_order_relaxed);
    }
    for (int s = 0; s < BB_MAX_SLOTS; s++) {
        free(g_clips[s].samples);
        g_clips[s].samples = NULL;
        g_clips[s].frames = 0;
    }
}

#else

uint64_t bb_audio_load(uint32_t slot, const float *samples, size_t sample_count) {
    (void)slot;
    (void)samples;
    (void)sample_count;
    return 0;
}

uint64_t bb_audio_open(uint32_t sample_rate) {
    (void)sample_rate;
    return 0;
}

uint64_t bb_audio_play(uint32_t slot, float gain) {
    (void)slot;
    (void)gain;
    return 0;
}

void bb_audio_close(void) {}

#endif
