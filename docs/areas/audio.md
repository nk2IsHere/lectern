# Audio: banks, the event player, the mixer and the bridge

## What it is

Audio reproduces S1's sound as the shipped game hears it: Telltale's sound rules feeding FMOD Studio 1.06's event and mixer semantics, matched bit for bit by our own code.
No FMOD runtime is used; the game's FMOD DLLs serve only as a dev-time oracle.
The mix renders in Rust in the output device's callback; the Dart engine is the reference it must equal.
Format and behaviour facts are in [audio](../formats/telltale/audio.md), [sound-runtime](../formats/telltale/sound-runtime.md), [fmod-bank](../formats/telltale/fmod-bank.md) and [fmod-runtime](../formats/telltale/fmod-runtime.md).

## Code

- `packages/fmod_bank` — bank parser and rebuilder, FSB5, the event model and `resolveEvents` ([pipeline](pipeline.md)).
- `packages/mcsm_audio` (pure Dart) — `EventPlayer` and `EventInstance` over `events.json` (`lib/src/events/`), the master-bank mixer (`MixerGraph`, buses, DSPs, snapshots; `lib/src/mixer/`), `AudioEngine` (commands at exact frames), the session, lockstep render, sources, prefetch and bank order (`lib/src/engine/`), `AudioBridge` (the exe's sound rules over the runtime: `lib/src/bridge/` with `bridge.dart`, `bridge_chores.dart`, `bridge_sources.dart`, `bridge_space.dart`, tested per part in `test/bridge_*_test.dart`), `WavWriter`.
- `packages/mcsm_audio_out` (Flutter) — the native mixer crate `native/mixer` (the render in `engine/`, one module per mcsm_audio file it mirrors, and the DSPs in `dsp/`; decoders for the vendored minimp3 and stb_vorbis, the decoded-audio cache, streams, the `cpal` device, the push ring for `--mixer=dart`), `NativeAudioEngine`, `PcmPushStream`.
- `packages/mcsm_cargo` — builds the Rust crates from package hooks.
- `packages/mcsm_math` — `libm.dart`, the Dart port of the Rust `libm` crate (its parts in `lib/src/libm/`).
- `apps/mcsm_player/lib/src/sim/audio_preload.dart` — the scene-scoped preload of decoded audio.

## How it works

### The bridge (Telltale's side)

- Chore sound and voice resources, emitters, music, ambience and Lua sound calls become bridge commands at exact frames.
- The listener is the camera, or the listener interface's `Sound Listener - Listener Agent`, or the camera's `Audio Listener Override`; a player origin moves sounds along the camera's direction unless the event ignores it.
- A channel sounds at its record's agent (chore agent or emitter); music and ambience sit at the world origin; positions come from the world model in the Telltale frame, never the mirrored render frame.
- `SetSpatial` carries azimuth, distance and the cone angle; FMOD's auto-distance parameters, rolloffs, extent and panning follow 1.06 ([fmod-runtime](../formats/telltale/fmod-runtime.md) "3D events").
- Volume set before the first play is the start volume, as the exe's setVolume-before-start.
- A speaker without a Dialog Event plays its voice through the low-level path on `bus:/Voice`.
- Music drifts between scenes on `SoundStartMusicDriftForSceneChange`; picture and sound switch together at scene changes.

### The event player and mixer (FMOD's side)

- Events resolve to timelines, parameter sheets, instruments and samples; automation, modulators, transitions, scatterers, nested events and timelocked boxes (repeated to fill the box) play as 1.06 does.
- Polyphony limits fail or steal as FMOD's behaviour modes say; snapshots blend volumes in linear gain.
- The EventInstance volume is the master track's fader gain, so post-fader sends follow it.
- The DSPs (lowpass, three-EQ, pan, limiter, tremolo, compressor, reverb, echo, sidechains) were rebuilt from oracle measurements; a sidechain tap feeding several keyless compressors is bug-compatible on purpose.
- Real time hears each command FMOD's default ring (4096 frames) after its game time, as the original does.

### The native mixer

- The render runs in the `cpal` callback (48 kHz stereo, 1024-frame periods when the device allows); commands reach it through a lock-free ring.
- The render allocates nothing: the poster builds each start's instance (strips, DSPs, sound slots, nested-event pools) and the engine builds buses and pools up front; a full pool refuses with a problem text; finished instances go to `basedrop`'s collector.
- Limits: 256 instances, 64 snapshots, 64 sounds per instance, 2 instances per nested instrument.
- `unsafe` exists only at the FFI edge (`lib.rs`, `decode/ffi.rs`, the C calls), each block documented; clippy denies undocumented ones; Miri runs the unit tests.
- Maths come from the `libm` crate (`dmath.rs`; clippy forbids `f64`'s own transcendentals and `mul_add`), mirrored in `libm.dart`; vendored C builds with `-ffp-contract=off` (`/fp:precise` on MSVC) and stb_vorbis's maths are renamed to the crate's.
- Decoded PCM, the mix and `audio.wav` are therefore identical on macOS, Linux and Windows, arm64 and x86-64.
- `--mixer=dart` renders the Dart engine on a render isolate and pushes its PCM into the same device.

### Preload and streams

- Preload signals from the game (ScenePreload, the dialog lookahead) fill a native, scene-scoped cache of decoded audio before it is needed.
- A jump about to land in a streamed sound gets a stream tap prefetched at its destination; captures don't stream.

## How to check it

- Parity: `dart run packages/mcsm_audio/tool/native_parity.dart` and `cargo run --example parity` in `native/mixer` must be bit-identical (every Ep101 event, the spatial session, Ep102, Ep104, the synthetic slice); a deliberate change to the synthetic render updates its stored checksum.
- `cargo clippy -- -D clippy::undocumented_unsafe_blocks`, `cargo +nightly miri test`, `cargo test` in the crate; `test/native_mixer_test.dart` in `mcsm_audio_out`.
- The D1 capture's `audio.wav` is part of the D1 reference ([testing](testing.md)).
- Against FMOD: a capture with `MCSM_AUDIO_SESSION=1` writes the bridge's commands to `audio_session.jsonl`; `mcsm_audio/tool/session_levels.dart` replays it per bus and event, and `research/2026-10-18/session-oracle/render_session.py` renders the same session through the game's FMOD 1.06 in the CrossOver bottle (dialog-free, exit cleanly); a level wrong while these agree is the bridge's, checked against the exe's own FMOD calls through the oracle.
- `packages/mcsm_game/tool/route_audio.dart` produces a route's audio session headless.
- `--audio=mute` keeps the clock but silences output for unattended runs.

## Open items

- Blends between 0 and 1 of the 3D parameters, discrete stereo in 3D, and the emitter record's agent field are inferred.
- Stream reads still take the stream's mutex (shared only with its feeder).
- A mixer restart after a fast-forward or snapshot resyncs playing sounds at their positions, not sample-exact.
- WASAPI and ALSA output have not been heard on real hardware.
- S2: FMOD 1.09's channelmix, objectpan and multiband EQ DSPs and timelocked multi instruments (S2e).
