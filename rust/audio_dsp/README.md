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

## Linking from a native player

The application Rust cdylib includes this source module directly from
`rust/http_engine/src/lib.rs`. This keeps the DSP symbols in the already
packaged `libpiliplus_http_engine.so` / `piliplus_http_engine.dll`, rather
than introducing a second runtime library. The C declarations are in
`include/pili_audio_dsp.h`.

A native mpv audio filter can link against this ABI and own one
`AudioDsp` handle per filter instance. It must pass decoded interleaved
`f32` PCM, keep calls serialized on the audio thread, and destroy the handle
only after the callback is quiescent. The filter must convert planar or
integer PCM to interleaved f32 and convert back if required by the selected
mpv audio format.

**This commit only exports and packages the DSP ABI. It does not yet install
an mpv audio filter or route live playback PCM through it.** That final step
requires changes in the custom media-kit/libmpv source and its native build
pipeline. The currently configured media-kit fork is
`My-Responsitories/media-kit`; the active GitHub connection has read-only
permissions for that repository, so those upstream integration changes cannot
be pushed from this session.
