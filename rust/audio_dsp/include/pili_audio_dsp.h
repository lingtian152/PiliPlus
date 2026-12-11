#ifndef PILI_AUDIO_DSP_H
#define PILI_AUDIO_DSP_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AudioDsp AudioDsp;

/*
 * Create one DSP instance for an interleaved f32 PCM stream.
 * The instance is stateful and process() must be called serially from one
 * audio thread. The handle must outlive all in-flight process() calls.
 */
AudioDsp *pili_audio_dsp_create(uint32_t sample_rate, uint32_t channels);

/* Set the ten EQ band gains in dB. Each value is clamped to [-12, +12]. */
bool pili_audio_dsp_set_gains(AudioDsp *handle, const float *gains, size_t length);

/* Process frames of interleaved f32 PCM in place. */
bool pili_audio_dsp_process(AudioDsp *handle, float *pcm, size_t frames);

/* Destroy after the audio callback has stopped using the handle. */
void pili_audio_dsp_destroy(AudioDsp *handle);

#ifdef __cplusplus
}
#endif

#endif /* PILI_AUDIO_DSP_H */
