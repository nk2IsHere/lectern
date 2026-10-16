---
name: status-native-mixer
description: The audio mix runs in a Rust mixer (mcsm_audio_out/native/mixer) in the output device's callback, bit-identical to mcsm_audio's Dart engine (kept as --mixer=dart); underruns from isolate stalls are gone; since fix-rust the same crate holds the decoders, cache and streams (no C of ours) and its render code has no unsafe
type: project
---

As of 2026-10-16 on branch `fix-mixer`. Spec `docs/superpowers/specs/2026-10-16-native-mixer-design.md` (rulings R1–R8), plan with results `docs/superpowers/plans/2026-10-16-native-mixer.md`.

- **What:** `packages/mcsm_audio_out/native/mixer` (Rust) ports `AudioEngine`, `EventPlayer`, `EventInstance` (voices, nested events, scatterers, pitched output), `SourceReader`, `BusStrip`, the DSPs, `MixerGraph` and snapshots, in the Dart code's float order. Dart keeps the bridge and the commands; the model reaches Rust as a blob Dart writes (`nativeModelBlob`, mcsm_audio).
- **Real time:** renders in CoreAudio's IO callback (1024-frame periods); commands from any isolate go through a lock-free ring at `consumed + 4096` as before; the render thread allocates only from its arena (the crate's global allocator); samples are read from the decoded-audio cache (Rust, `src/decode/`, same library) without its lock; sources are `Arc`s whose last share is dropped by a service thread, never the render thread. flutter_soloud is not used with it.
- **Capture:** `NativeAudioEngine` in lockstep; `audio.wav` is byte-identical to the Dart engine's (treehouse D1 51 s; Ep101 route 0–240 s).
- **Build:** the package hook runs cargo through `packages/mcsm_cargo` (`buildCargoLibrary`: clean environment, rustc's deployment target, header padding for Flutter's install-name rewrite). macOS app builds need `rustup target add x86_64-apple-darwin` (universal).
- **fix-rust (2026-10-16):** our C is gone: `src/decode/` (codec.rs wraps the vendored minimp3/stb_vorbis that build.rs compiles; cache.rs, jobs.rs, stream.rs; ffi.rs keeps Dart's C entry points), `mcsm_mix_create` has no function-pointer table. `unsafe` only in lib.rs/ffi.rs (C ABI), codec.rs/os.rs/device.rs (C calls) and alloc.rs, every block with a SAFETY comment; engine/source/model/dsp have none (was 52 there plus the ring's 10). Dependencies: `crossbeam-queue` (rings), `atomic_refcell` (sounds; the render core is `Send` without an unsafe impl), `cc`. Spec revision at the end of the design doc. Verified: decoded PCM of all 5,310 Ep101 slice files (2,337 mp3, 2,973 ogg; 1.08 G frames) byte-identical to the C library; Ep101 parity session identical; D1 capture identical between `--mixer=native` and `--mixer=dart` (frames, events, audio.wav); Miri clean (it found the allocator reading a block header through the caller's pointer: now through the reservation's).
- **Checks:** `cargo clippy -- -D clippy::undocumented_unsafe_blocks` (denied in Cargo.toml too), `cargo +nightly miri test` (unit tests: allocator, source lifetime, command ring, cache); `test/native_mixer_test.dart` (300 treehouse events with the real decoders, bits and problems); `mcsm_audio/tool/native_parity.dart` + `native/mixer/examples/parity.rs` (every Ep101 event plus voice ducking, 628 s, identical).
- **Measured** (release, unattended, `--audio=mute`, same build): underrun warnings treehouse 3 / Wilderness 33 / TownFairHall 20 → 0 / 0 / 0; native callbacks max 6–7 ms of a 21.3 ms period, none late, callback gaps ≤ 21.9 ms while UI frame gaps reached 9 s.

**Why:** the Dart render isolate could only run ~23 ms ahead (FMOD's ring bounds the lead), so any isolate-group stall (shared-heap GC, CPU) was an underrun.

**How to apply:**
- A change to the Dart render (mcsm_audio events/mixer) must be made in the Rust mixer too, in the same float order; run the parity test (and `examples/parity.rs` for breadth).
- New Rust crates use `mcsm_cargo` from their package's hook ([[decision-native-rust]]).
- Bug-compatible on purpose: a sidechain tap hands one buffer to every target compressor without a key, so a second tap adds into it once per target (Voice/Langs and Langs_Side both duck `bus:/SFX`); the parity sessions cover it.
- Open: Windows/Linux output backends (device.rs); stream reads still take the stream's mutex (shared with its feeder only).

Related: [[status-sp3d]], [[status-perf]], [[decision-native-rust]].
