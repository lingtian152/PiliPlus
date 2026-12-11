# PiliPlus Rust Audio DSP

This crate provides the PCM-processing core for the planned native Rust audio path.

## C ABI

- pili_audio_dsp_create(sample_rate, channels)
- pili_audio_dsp_set_gains(handle, gains, 10)
- pili_audio_dsp_process(handle, interleaved_f32, frames)
- pili_audio_dsp_destroy(handle)

The DSP is a ten-band RBJ peaking-EQ bank with center frequencies from 31.25 Hz
through 16 kHz, Q=1, and gain limited to +/-12 dB. It processes interleaved
32-bit float PCM in place. Parameter updates use atomics; the processing path
does not allocate memory or take a mutex. Coefficients ramp across each block
to reduce clicks during live adjustments.

## Integration status

This crate does not itself intercept audio from mpv. PiliPlus currently plays
through media_kit/libmpv, so the next integration step must add a native
audio-output/filter hook in the PiliPlus media-kit fork and call this API from
the decoded PCM callback. Calling this library from Dart or setting mpv's af
property alone would not constitute native PCM DSP.

The existing Android loudness-normalization path remains separate. No
compressor, adaptive loudness, or automatic gain control is included.
