#include "YBDopRing.h"

#include <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// The ring stores two DSD payload bytes for each channel per DoP frame.
// Markers are inserted by the output callback so an underrun cannot desync them.
struct YBDopRing {
    uint8_t *bytes;
    size_t capacity;
    _Atomic size_t readIndex;
    _Atomic size_t writeIndex;
    _Atomic uint64_t renderedFrames;
    _Atomic int eof;
    uint8_t marker;
};

YBDopRing *yb_dop_ring_create(size_t capacity) {
    capacity -= capacity % 4;
    if (capacity < 16) return NULL;
    YBDopRing *ring = calloc(1, sizeof(*ring));
    if (!ring) return NULL;
    ring->bytes = malloc(capacity);
    if (!ring->bytes) {
        free(ring);
        return NULL;
    }
    ring->capacity = capacity;
    ring->marker = 0x05;
    return ring;
}

void yb_dop_ring_destroy(YBDopRing *ring) {
    if (!ring) return;
    free(ring->bytes);
    free(ring);
}

size_t yb_dop_ring_available(const YBDopRing *ring) {
    if (!ring) return 0;
    size_t read = atomic_load_explicit(&ring->readIndex, memory_order_acquire);
    size_t write = atomic_load_explicit(&ring->writeIndex, memory_order_acquire);
    size_t available = write >= read ? write - read : ring->capacity - read + write;
    return available - available % 4;
}

size_t yb_dop_ring_write(YBDopRing *ring, const uint8_t *bytes, size_t count) {
    if (!ring || !bytes) return 0;
    count -= count % 4;
    size_t write = atomic_load_explicit(&ring->writeIndex, memory_order_relaxed);
    size_t read = atomic_load_explicit(&ring->readIndex, memory_order_acquire);
    size_t used = write >= read ? write - read : ring->capacity - read + write;
    size_t freeBytes = ring->capacity - 4 - used;
    if (count > freeBytes) count = freeBytes - freeBytes % 4;
    size_t first = count < ring->capacity - write ? count : ring->capacity - write;
    first -= first % 4;
    memcpy(ring->bytes + write, bytes, first);
    memcpy(ring->bytes, bytes + first, count - first);
    atomic_store_explicit(&ring->writeIndex, (write + count) % ring->capacity, memory_order_release);
    return count;
}

void yb_dop_ring_set_eof(YBDopRing *ring) {
    if (ring) atomic_store_explicit(&ring->eof, 1, memory_order_release);
}

int yb_dop_ring_is_eof(const YBDopRing *ring) {
    return ring && atomic_load_explicit(&ring->eof, memory_order_acquire);
}

uint64_t yb_dop_ring_rendered_frames(const YBDopRing *ring) {
    return ring ? atomic_load_explicit(&ring->renderedFrames, memory_order_relaxed) : 0;
}

OSStatus yb_dop_render_callback(void *refCon,
                                AudioUnitRenderActionFlags *flags,
                                const AudioTimeStamp *timestamp,
                                UInt32 busNumber,
                                UInt32 frameCount,
                                AudioBufferList *bufferList) {
    (void)flags;
    (void)timestamp;
    (void)busNumber;
    YBDopRing *ring = (YBDopRing *)refCon;
    if (!ring || !bufferList || bufferList->mNumberBuffers != 1 ||
        !bufferList->mBuffers[0].mData) return kAudio_ParamError;

    AudioBuffer *buffer = &bufferList->mBuffers[0];
    uint8_t *output = (uint8_t *)buffer->mData;
    size_t required = (size_t)frameCount * 6;
    if (buffer->mDataByteSize < required) return kAudio_ParamError;

    size_t read = atomic_load_explicit(&ring->readIndex, memory_order_relaxed);
    size_t write = atomic_load_explicit(&ring->writeIndex, memory_order_acquire);
    size_t available = write >= read ? write - read : ring->capacity - read + write;
    available -= available % 4;
    size_t framesFromRing = available / 4;
    if (framesFromRing > frameCount) framesFromRing = frameCount;

    for (UInt32 frame = 0; frame < frameCount; ++frame) {
        uint8_t marker = ring->marker;
        ring->marker = marker == 0x05 ? 0xFA : 0x05;
        size_t outputOffset = (size_t)frame * 6;
        output[outputOffset] = marker;
        output[outputOffset + 3] = marker;
        if (frame < framesFromRing) {
            size_t source = (read + (size_t)frame * 4) % ring->capacity;
            output[outputOffset + 1] = ring->bytes[source];
            output[outputOffset + 2] = ring->bytes[source + 1];
            output[outputOffset + 4] = ring->bytes[source + 2];
            output[outputOffset + 5] = ring->bytes[source + 3];
        } else {
            // 0x69 is the DoP DSD silence pattern. PCM zeroes can be decoded
            // as arbitrary DSD bits by a DAC while the marker remains valid.
            output[outputOffset + 1] = output[outputOffset + 2] = 0x69;
            output[outputOffset + 4] = output[outputOffset + 5] = 0x69;
        }
    }

    atomic_store_explicit(&ring->readIndex,
                          (read + framesFromRing * 4) % ring->capacity,
                          memory_order_release);
    atomic_fetch_add_explicit(&ring->renderedFrames, framesFromRing, memory_order_relaxed);
    buffer->mDataByteSize = (UInt32)required;
    return noErr;
}
