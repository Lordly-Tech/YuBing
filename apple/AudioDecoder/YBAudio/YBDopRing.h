#ifndef YB_DOP_RING_H
#define YB_DOP_RING_H

#include <stddef.h>
#include <stdint.h>
#include <AudioToolbox/AudioToolbox.h>

typedef struct YBDopRing YBDopRing;

YBDopRing *yb_dop_ring_create(size_t capacity);
void yb_dop_ring_destroy(YBDopRing *ring);
size_t yb_dop_ring_write(YBDopRing *ring, const uint8_t *bytes, size_t count);
size_t yb_dop_ring_available(const YBDopRing *ring);
void yb_dop_ring_set_eof(YBDopRing *ring);
int yb_dop_ring_is_eof(const YBDopRing *ring);
uint64_t yb_dop_ring_rendered_frames(const YBDopRing *ring);
OSStatus yb_dop_render_callback(void *refCon,
                                AudioUnitRenderActionFlags *flags,
                                const AudioTimeStamp *timestamp,
                                UInt32 busNumber,
                                UInt32 frameCount,
                                AudioBufferList *bufferList);

#endif
