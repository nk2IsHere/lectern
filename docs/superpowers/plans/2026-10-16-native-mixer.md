# Native mixer — plan

Spec: `docs/superpowers/specs/2026-10-16-native-mixer-design.md`. Branch `fix-mixer`.

## Tasks

1. **Model blob (Dart, `mcsm_audio` `src/native/model_blob.dart`).** Writes the slice's banks as Dart parsed them: strings interned, events in `EventPlayer`'s lookup order, snapshots in `MixerGraph`'s, waveforms deduplicated by the player's sample key, curves/maps/tempo as sorted by Dart, the reverb's early taps. Small public getters on `Curve`, `PiecewiseMap` and `SfxReverb` expose what Dart computed.
2. **Rust engine (`mcsm_audio_out/native/mixer`, R7).** A one-to-one port of `AudioEngine`, `EventPlayer`, `EventInstance` (+ voices, nested, scatterers, pitched output), `SourceReader`, `BusStrip`, `MixerGraph`, `SnapshotInstance`, the DSPs and `Rng`, with the float order of the Dart code (spec R2). The arena allocator (the crate's global allocator), the command ring, the frame-sorted queue, bindings, the garbage ring and service thread (R3, R4), problem records. Built by the package hook through a reusable helper package, `mcsm_cargo`.
3. **Device (`src/device.rs`).** CoreAudio default output, render in the IO callback, consumed frames, pause, mute, per-callback timing records for the profile.
4. **Dart bindings (`mcsm_audio_out` `lib/src/native_mixer.dart`).** `NativeAudioEngine` (lockstep: `schedule`/`apply`/`render`/`position`/`problems`) and the real-time output behind `AudioOutput.start(mixer:)`; `RemoteAudioSink` posts straight into the ring from the sim isolate. `LockstepAudio` takes an `AudioRenderer` interface both engines implement.
5. **Player.** `--mixer=dart|native` (capture and real time), the profile's audio trace from the native records, problems polled.
6. **Equivalence.** Inner loop: a Dart tool (`mcsm_audio/tool/native_parity.dart`) writes the blob, a command script and the Dart render; a Rust example (`examples/parity.rs`) renders the same and compares bits. Then a `flutter test` (slicedata) rendering every treehouse event plus a scripted command sequence through both engines; the D1 capture with both mixers (`audio.wav` compared with `cmp`).
7. **Measure** before (`--mixer=dart`) and after (`--mixer=native`), same build, release, unattended, `--audio=mute --profile`: the treehouse, Wilderness 1445–1505 s, TownFairHall 1120–1220 s of run 20261015-185315.
8. **Docs.** status-sp3d / status-perf / status-playtest notes, `docs/formats/audio.md` if a fact changes; results appended here.

## Results

**Equivalence** (bits, float32):
- `examples/parity.rs` over every Ep101 event (2,393 events, 175 snapshots, the voice-ducking segment; 12,266 commands, 628 s; ffmpeg-decoded PCM on both sides): identical. (The first 602 s run: native 34 s vs Dart 235 s of render time on a shared machine.)
- `test/native_mixer_test.dart` (300 treehouse events, voices, resyncs, pauses, stops, snapshots, voice ducking; the real decoders): identical, problem sets equal.
- Player captures, `--mixer=dart` vs `native`: treehouse D1 `audio.wav` (51 s) and the Ep101 route 0–240 s `audio.wav`: byte-identical.
- One Dart quirk found by widening the session: a sidechain tap hands the same buffer object to every target compressor, so a second tap adds into it once per target (Voice/Langs and Langs_Side → `bus:/SFX`). The mixer now does the same; the session that plays both voice buses over SFX caught the earlier copy-per-target version (52,286 samples off).

**Real time** (release, unattended, `--audio=mute --profile`, one build, run 20261015-185315's route; Dart = render isolate + soloud stream, native = CoreAudio callback):

| Window | Underrun warnings dart → native | Dart render blocks > 20 ms (max) | Native callbacks: late, max render / 21.3 ms period, max callback gap | UI frames with gap > 50 ms (dart / native) |
|---|---|---|---|---|
| Treehouse 0–60 s | 3 → 0 | 3 (54.6 ms) | 0, 6.2 ms, 21.9 ms | 3 / 20 (shared machine; the mixer runs on its own thread) |
| Wilderness 1445–1505 s | 33 → 0 | 68 (373.9 ms) | 0, 7.1 ms, 21.7 ms | 132 / 37 |
| TownFairHall 1120–1220 s | 20 → 0 | 139 (126.4 ms) | 0, 6.6 ms, 21.6 ms | 34 / 28 |

The stalls are still there for the UI (frame gaps up to 9 s at the Wilderness fast-forward handoff, `loop.lag` > 30 ms on 274 frames), but the device's callback never waits on Dart: it ran every 21.3 ms (max 21.9) throughout. Two "stream underrun" warnings remain in TownFairHall on both paths: the streamed-music feeder (loading), not a stall.
