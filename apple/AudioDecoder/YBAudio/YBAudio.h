#pragma once
#include <stdint.h>
#include "YBDopRing.h"

// Input and output must be separate, absolute local paths. 0 means success.
int yb_convert(const char *input, const char *output, const char *cover, const char *lyrics);
int yb_convert_for_watch(const char *input, const char *output);
int yb_probe(const char *input, double *duration, char *title, int titleCapacity,
             char *artist, int artistCapacity, char *album, int albumCapacity);
int yb_probe_audio_info(const char *input, int *sampleRate, int *bitDepth,
                        int64_t *bitrate, int *isDSD, int *isLossless);
