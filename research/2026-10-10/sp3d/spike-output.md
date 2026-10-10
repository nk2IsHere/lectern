# SP3d P0 spike A: Dart PCM → flutter_soloud push stream (2026-10-10)

**Setup:** `packages/mcsm_audio_out/example` (release build on the APFS toolchain image).
- flutter_soloud 5.2.0, `init(48000 Hz, buffer 1024, stereo)`.
- `setBufferStream(f32le, stereo, 48 kHz, released, bufferingTimeNeeds 0.05 s)`.
- A 5 ms timer pushes 20 ms blocks to keep 100 ms ahead of `getStreamTimeConsumed`.
- At 30 s the push stalls for 300 ms (the injected render stall).
- It plays at volume 0, so it is silent, and runs for 60 s.

**Result:**

| Measure | Value |
|---|---|
| Startup (play → first consumed) | 7 ms |
| Lead median / p1 | 111 ms / 100 ms |
| Buffering events (underruns) | 2: the start fill, and the injected 300 ms stall |
| Pushed / consumed | 59.90 s / 59.80 s |

**Decision:** the push buffer works. The output path is flutter_soloud's buffer stream fed about 100 ms ahead. A render stall longer than the lead pauses the stream into buffering until 50 ms are queued again.
- The audio clock is `consumed − output latency`, which is monotonic.
- An underrun shows as a pause, not a jump back.
- The pull-callback fallback (FFI) isn't needed.

Still to do in Task 7: the render isolate (rather than a main-isolate timer), and measuring CPU with the real mixer.
