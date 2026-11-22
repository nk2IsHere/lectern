# Native mixer: the audio render off the Dart heap

Status: decided 2026-10-16; built 2026-10-16/17 in three revisions (Rust with no C of ours; libraries and Windows/Linux; an allocation-free render), extended since (cross-architecture bits, FMOD polyphony, instance volume, stream jumps, 3D audio).

## Decision

Decided 2026-10-16: the whole per-block audio render moves to native code, in Rust, running in the output device's callback.

Why: audible underruns came from stalls of the whole Dart isolate group (shared-heap GC, CPU contention), not from loading.
The Dart render isolate could run only ~23 ms ahead, because a command must land FMOD's 4096-frame ring (85.3 ms) after the audio position it was issued at; any longer stall was an underrun.

Rulings:

- **Cut at the render, not at the event logic's surface.** Timeline and trigger logic read sample state at frame resolution, so everything the Dart `AudioEngine` did per block is native; Dart keeps the Telltale bridge, the commands and the model.
- **Exactly the Dart mixer's output.** Rust mirrors the Dart float-operation order (f64 where Dart computes, f32 where Dart stores, no fused multiply-adds, the same maths library); the Dart engine stays as the reference (`--mixer=dart`).
  Dart's quirks are kept, not fixed (a sidechain tap hands one buffer to every keyless target compressor).
- **Real-time rules:** the render thread allocates and frees nothing, takes no lock shared with Dart and makes no system calls.
  Everything it uses is built before it runs, as FMOD's Studio thread builds instances its mixer only plays.
- **No allocator of our own** (decided 2026-10-17): a hand-written arena allocator caused both native memory bugs so far; the render is allocation-free by design and everything else uses the system allocator.
- **Established libraries for infrastructure** (rings, collector, device), our own code for the game's formats.
- **No C of ours; `unsafe` only at the FFI edge**, each block with a `// SAFETY:` comment.

Alternatives considered: keeping the render in a Dart isolate with a larger lead (impossible: FMOD's ring bounds the lead); a hand-written CoreAudio FFI (replaced by `cpal` once it needed no build-time bindgen); a TLSF arena (`rlsf`, dropped with the allocator).

## Current design

- **Crate:** `packages/mcsm_audio_out/native/mixer` (Rust), built by the package's hook through `packages/mcsm_cargo` for macOS, Windows (MSVC) and Linux.
  It holds the engine (event instances, timelines, triggers, scatterers, nested events, voices, resampling, AHDSR, fades, pitch, polyphony), bus strips and DSPs, the mixer graph and snapshots, 3D panning, the decoded-audio cache, streams and the decoders (vendored minimp3 and stb_vorbis, built with `cc`).
- **Dependencies:** `cpal` (CoreAudio / WASAPI / ALSA with real-time priority), `crossbeam-queue` (bounded lock-free command ring, many producers), `crossbeam-utils`, `basedrop` (shared and owned pointers whose last drop on the render thread goes to a collector), `rtrb` (the Dart mixer's PCM push into the same device), `libm` (pinned; portable maths), `libc` and `windows-sys` (the decode threads' roles), `assert_no_alloc` (debug builds abort on any allocation inside a render).
- **Real time:** the engine renders in the device callback (48 kHz float32 stereo, 1024-frame buffers when the device allows); `consumed` = frames handed to the device; commands land at `consumed + 4096`.
- **Commands:** any isolate posts with the frame it applies at; the render drains the ring each callback and applies due commands at their exact frames.
- **Built by the poster:** a start's event instance (`Inst::build`: strips with buffers and DSPs, sound slots, playlists, timelocked slots, the resampler when pitch can move, the send map, a pool per nested-event instrument) and snapshot instances; the render only starts them (`Inst::init`).
  The engine builds buses, sidechain key buffers, tables, the command queue and one read buffer up front.
- **Limits:** passes ≤ 1024 frames (FMOD's block); pools of 256 instances, 64 snapshots, 64 sounds per instance; a full pool refuses with a problem text.
  FMOD's polyphony rules (fail or steal the oldest) run inside the pools (docs/formats/telltale/fmod-runtime.md "Polyphony").
- **Samples:** the poster binds an event's waveforms (cache references, or a stream in real time) and waits for voice lines before posting (`OP_BIND`); a scene change retires older generations; finished sources and instances go to the collector thread.
  Stream reads take that stream's mutex, shared only with its feeder thread.
- **Capture:** the same engine in lockstep (`render(n)` called synchronously), so captures stay deterministic.
- **Portable bits:** the decoders build without fused multiply-adds and the maths come from the `libm` crate (Dart: its port in `packages/mcsm_math`), so decoded PCM and the mix are identical on every OS and architecture (docs/memory/decisions.md, portable float).
- **Checks:** `test/native_mixer_test.dart`; `packages/mcsm_audio/tool/native_parity.dart` and `native/mixer/examples/parity.rs` (every event of an episode, bit-identical to the Dart engine); a synthetic slice without game data (`packages/mcsm_audio/tool/synthetic_slice.dart`); clippy with `undocumented_unsafe_blocks` denied; Miri on the unit tests.
  CI workflows for these exist (`.github/workflows/native.yml`) but CI is paused, so the local gate is what runs them.
- **Against FMOD:** a capture with `MCSM_AUDIO_SESSION=1` writes the bridge's commands; `packages/mcsm_audio/tool/session_levels.dart` replays them through our engine and `research/2026-10-18/session-oracle/render_session.py` through the game's FMOD 1.06.

## Links

- docs/areas/audio.md
- docs/formats/telltale/fmod-bank.md, docs/formats/telltale/fmod-runtime.md, docs/formats/telltale/audio.md, docs/formats/telltale/sound-runtime.md
- docs/memory/decisions.md (native code in Rust, portable float, libraries), docs/memory/rules.md (SAFETY comments, no allocator of our own)
- research/2026-10-10/sp3d/oracle/, research/2026-10-18/
