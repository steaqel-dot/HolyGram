#pragma once
#include <stdint.h>
#include <stddef.h>

typedef struct {
    float pitch, speed, bass, echo, room, drive, robot;
    float depth, flutter, chorus, cutoff, highpass, crush, glitch, tune, breath;
} HGVoiceParams;

// Mono signed PCM at 48 kHz. Allocate 2 * count samples for the output.
void *HGVoiceCreate(HGVoiceParams params);
void HGVoiceDestroy(void *state);
size_t HGVoiceProcess(void *state, const int16_t *input, size_t count, int16_t *output);