# Native mixer — plan

Spec: `docs/superpowers/specs/2026-10-16-native-mixer-design.md`. Branch `fix-mixer`.

## Tasks

1. **Model blob (Dart, `mcsm_audio` `src/native/model_blob.dart`).** Writes the slice's banks as Dart parsed them: strings interned, events in `EventPlayer`'s lookup order, snapshots in `MixerGraph`'s, waveforms deduplicated by the player's sample key, curves/maps/tempo as sorted by Dart, the reverb's early taps. Small public getters on `Curve`, `PiecewiseMap` and `SfxReverb` expose what Dart computed.
2. **C engine (`mcsm_audio_out` `src/mcsm_mix*.c`).** A one-to-one port of `AudioEngine`, `EventPlayer`, `EventInstance` (+ voices, nested, scatterers, pitched output), `SourceReader`, `BusStrip`, `MixerGraph`, `SnapshotInstance`, the DSPs and `Rng`, with the float order of the Dart code (spec R2). An arena allocator, the command ring, the frame-sorted queue, bindings, the garbage ring and service thread (R3, R4), problem records.
3. **Device (`src/mcsm_mix_device.c`).** CoreAudio default output, render in the IO callback, consumed frames, pause, mute, per-callback timing records for the profile.
4. **Dart bindings (`mcsm_audio_out` `lib/src/native_mixer.dart`).** `NativeAudioEngine` (lockstep: `schedule`/`apply`/`render`/`position`/`problems`) and the real-time output behind `AudioOutput.start(mixer:)`; `RemoteAudioSink` posts straight into the ring from the sim isolate. `LockstepAudio` takes an `AudioRenderer` interface both engines implement.
5. **Player.** `--mixer=dart|native` (capture and real time), the profile's audio trace from the native records, problems polled.
6. **Equivalence.** Inner loop: a Dart tool writes the blob, a command script and the Dart render; a C driver renders the same and compares bits. Then a `flutter test` (slicedata) rendering every treehouse event plus a scripted command sequence through both engines; the D1 capture with both mixers (`audio.wav` compared with `cmp`).
7. **Measure** before (`--mixer=dart`) and after (`--mixer=native`), same build, release, unattended, `--audio=mute --profile`: the treehouse, Wilderness 1445–1505 s, TownFairHall 1120–1220 s of run 20261015-185315.
8. **Docs.** status-sp3d / status-perf / status-playtest notes, `docs/formats/audio.md` if a fact changes; results appended here.

## Results

(filled in at the end)
