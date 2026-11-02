# Audio preload: decode ahead into a scene-scoped cache

Status: decided 2026-10-15; built 2026-10-16.
Superseded in part by the native mixer (2026-10-16/17): the cache is Rust (no C of ours), and samples are bound where a start is posted instead of by the render isolate's command lookahead.

## Decision

Decided 2026-10-15: sounds and voice lines are decoded ahead of play on background threads, found from the game's own preload signals, at the cost of memory, and dropped at scene changes.

What the exe does [EXE]:
- the preload package (`DlgPreload` / `ScenePreload`, Preload.lua "Preload - Seconds of Content") queues the coming content's sound events (`QueueSoundEventDataForPreload` 0x523060), and a pump (0x79ad30, ≤ 10 events a frame) loads their in-memory sample data;
- voice data is pre-opened by a second pump (0x79f150), and a programmer sound never starts half-loaded (0x9d9d90);
- streams are never preloaded; an in-memory event whose data isn't loaded starts ~40 ms late.

Rulings:

- **Native memory and native threads.** Dart workers share the heap with the UI isolate and their garbage costs frames; the decoders are native anyway.
- **Budget 512 MB of decoded float32**, least recently used unheld entries dropped above it; entries held by playing sources are never dropped.
- **Streams are not preloaded**, as in the exe; the `/Common` and `/Music` folder preload is not decoded.
- **The preload window is the Preloader's** (the dialog chain, played and nested chores), not the exe's "seconds of content": chore lengths aren't known before loading.
- **Captures never preload** and keep the synchronous decode, so `audio.wav` is unchanged; nothing is asked during a fast-forward.
- **Late-start rules are FMOD 1.06's:** a waveform not decoded yet starts late; a voice line is waited for, never started half-loaded.

## Current design

- **Cache:** process-wide, in the native mixer crate (`packages/mcsm_audio_out/native/mixer/src/decode/`: `cache.rs`, `jobs.rs`, `stream.rs`, `codec.rs` over the vendored minimp3 and stb_vorbis), keyed by path, decoded on background threads at low priority; Dart's view is `lib/src/decode/` (`PcmCache`, `CachedPcmSource`).
  No PCM is on the Dart heap and no isolate message carries audio.
- **Signals:** the `Preloader` reports each reached chore's sound resources (`onAudio`); `SimAudioPreload` resolves them as the bridge does, and `AudioPrefetch` (`packages/mcsm_audio/lib/src/engine/prefetch.dart`) turns an event into its in-memory waveform files (singles, multis, scatterers, nested events) and a line into its voice file.
  At `ScenePreload` and at each change of the shown 3D scene, the scene's sound modules (emitters, music, ambience) ask for their events.
- **Scene scope:** a change of the first active 3D scene is the cache's generation change; entries nobody holds and nobody wanted since the previous change are dropped.
- **Binding:** the thread that posts a start binds the event's reachable waveforms and waits for a voice line before posting (native mixer record, R4).
- **Flags:** `--preload=on|off` (on in real time); `--profile` writes `audio.jsonl` (render timing, loads, preload hits, cache state); `--audio=mute`.

## Links

- docs/areas/audio.md
- docs/formats/telltale/audio.md, docs/formats/telltale/sound-runtime.md, docs/formats/telltale/fmod-bank.md, docs/formats/telltale/fmod-runtime.md
- docs/superpowers/specs/2026-10-16-native-mixer-design.md, docs/superpowers/specs/2026-10-13-performance-design.md
- Code: `packages/mcsm_game/lib/src/preloader.dart`, `packages/mcsm_audio/lib/src/engine/prefetch.dart`, `packages/mcsm_audio_out/native/mixer/src/decode/`
