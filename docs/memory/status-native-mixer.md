---
name: status-native-mixer
description: The audio mix runs in a Rust mixer (mcsm_audio_out/native/mixer) in the output device's callback, bit-identical to mcsm_audio's Dart engine (kept as --mixer=dart); underruns from isolate stalls are gone
type: project
---

As of 2026-10-16 on branch `fix-mixer`. Spec `docs/superpowers/specs/2026-10-16-native-mixer-design.md` (rulings R1–R8), plan with results `docs/superpowers/plans/2026-10-16-native-mixer.md`.

- **What:** `packages/mcsm_audio_out/native/mixer` (Rust, no dependencies) ports `AudioEngine`, `EventPlayer`, `EventInstance` (voices, nested events, scatterers, pitched output), `SourceReader`, `BusStrip`, the DSPs, `MixerGraph` and snapshots, in the Dart code's float order. Dart keeps the bridge and the commands; the model reaches Rust as a blob Dart writes (`nativeModelBlob`, mcsm_audio).
- **Real time:** renders in CoreAudio's IO callback (1024-frame periods); commands from any isolate go through a lock-free ring at `consumed + 4096` as before; the render thread allocates only from its arena (the crate's global allocator); samples are read from the C decoded-audio cache by pointer and released by a service thread. flutter_soloud is not used with it.
- **Capture:** `NativeAudioEngine` in lockstep; `audio.wav` is byte-identical to the Dart engine's (treehouse D1 51 s; Ep101 route 0–240 s).
- **Build:** the package hook runs cargo through `packages/mcsm_cargo` (`buildCargoLibrary`: clean environment, rustc's deployment target, header padding for Flutter's install-name rewrite). macOS app builds need `rustup target add x86_64-apple-darwin` (universal).
- **Checks:** `test/native_mixer_test.dart` (300 treehouse events with the real decoders, bits and problems); `mcsm_audio/tool/native_parity.dart` + `native/mixer/examples/parity.rs` (every Ep101 event plus voice ducking, 628 s, identical).
- **Measured** (release, unattended, `--audio=mute`, same build): underrun warnings treehouse 3 / Wilderness 33 / TownFairHall 20 → 0 / 0 / 0; native callbacks max 6–7 ms of a 21.3 ms period, none late, callback gaps ≤ 21.9 ms while UI frame gaps reached 9 s.

**Why:** the Dart render isolate could only run ~23 ms ahead (FMOD's ring bounds the lead), so any isolate-group stall (shared-heap GC, CPU) was an underrun.

**How to apply:**
- A change to the Dart render (mcsm_audio events/mixer) must be made in the Rust mixer too, in the same float order; run the parity test (and `examples/parity.rs` for breadth).
- New Rust crates use `mcsm_cargo` from their package's hook ([[decision-native-rust]]).
- Bug-compatible on purpose: a sidechain tap hands one buffer to every target compressor without a key, so a second tap adds into it once per target (Voice/Langs and Langs_Side both duck `bus:/SFX`); the parity sessions cover it.
- Open: Windows/Linux output backends (device.rs); stream reads still take the C stream's mutex (shared with its feeder only).

Related: [[status-sp3d]], [[status-perf]], [[decision-native-rust]].
