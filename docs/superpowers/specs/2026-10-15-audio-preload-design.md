# Audio preload: decode ahead into a scene-scoped cache

2026-10-15. Status: rulings taken without a check-in (feedback-autonomy); plan `docs/superpowers/plans/2026-10-15-audio-preload.md`.

## The ask

The user (2026-10-15): "loading times are very good, as almost for all scenes only fadeout is enough … Audio is still an issue though, if there is a way to start pre-decoding beforehand on background thread (with scanning dialog, lua and chores that play them) even if it will take more memory - i think it is worth it. then we can GC it on scene swap; same can be done with other resources really for even faster load times, with memory being as a trade off."

## What the game does (sourced)

From `research/2026-10-13/REPORT-audio-loading.md` §2 [EXE, ORACLE]:
- The preload package (`DlgPreload`/`ScenePreload`, Preload.lua "Preload - Seconds of Content") queues the sound events of the coming content (`QueueSoundEventDataForPreload` 0x523060). A pump (0x79ad30, ≤ 10 events per frame) calls `EventDescription::loadSampleData` for each, so in-memory sample data (WAIB loading mode 0) is loaded before the event plays.
- Voice SoundData is pre-opened by a second pump (0x79f150), and a programmer sound never starts half-loaded (0x9d9d90 waits on NOTREADY).
- Streams (mode 2) are never preloaded; FMOD opens them at play and holds the timeline ~0.2 s.
- An in-memory event whose data isn't loaded starts ~40 ms late, from its first sample.

So in the original, the dialog's sounds and lines are in memory when they play. Ours decided at play time: an in-memory waveform started a native decode then (late start); a voice line decoded synchronously on the render isolate; both copied the PCM into the Dart heap that every isolate shares.

## Design

- **A native, process-wide decoded-audio cache** (`packages/mcsm_audio_out/src/mcsm_pcm_cache.c`, Dart `PcmCache`/`CachedPcmSource`): whole-file decodes (the same minimp3/stb_vorbis calls as `decodeAudioFile`) to float32 in native memory, keyed by path, on two native threads at utility QoS. The sim asks (`want`); the render isolate takes (`acquire`, a reference released by a `NativeFinalizer`); reads copy only the frames asked for from a view on native memory. No PCM is ever on the Dart heap, and no isolate message carries audio.
- **The signals are the game's own:** the `Preloader` (perf B) already walks DlgPreload's and ScenePreload's node chains, played chores and their nested chores. It now reports each chore's sound resources (`onAudio`: soundEvent, languageRes), also for chores it reached before or that were already parsed. The sim (`SimAudioPreload`) resolves them as the bridge does (`slice.eventPath`, `event_symbols.json`, `slice.line`) and `AudioPrefetch` (mcsm_audio) turns an event into its mode-0 waveform files (singles, multis, scatterers, nested events) and a line into its `.mp3`.
- **Scene audio:** at ScenePreload and when the shown 3D scene changes, the scene's sound-module agents (event emitters, music, ambience: the bridge's modules) ask for the events their values and props name, ambience definitions included.
- **Scene scope:** a change of the first active 3D scene is the cache's scene change. Entries nobody holds and nobody wanted since the change before are dropped (the scene left and the next scene's preloads live through one change). The render isolate then forgets its cached sources; playing instances keep theirs.
- **The render isolate** plays from the cache when `--preload=on` (the default in real time): a waveform not decoded yet moves to the front of the queue and starts late (FMOD 1.06's rule, unchanged); a voice line not decoded yet is decoded or waited for in place (unchanged rule: never half-loaded).

## Rulings

- **R1. Native memory, native threads.** Perf B showed that Dart workers share the heap with the UI isolate and their garbage costs frames. Decoding is C anyway, so the cache lives in C. Cross-isolate use needs no transfer: every isolate calls the same library.
- **R2. Budget 512 MB of decoded float32**, least recently used unheld entries dropped above it. The treehouse's played in-memory set is ~20 MB, a scene's closure 2–3×; a full Ep101 in-memory set would be 1.43 GB (REPORT-audio-loading §1). Entries held by playing sources are never dropped.
- **R3. Streams are not preloaded** (the exe doesn't; the feeder opens them at play and the timeline holds as FMOD 1.06's does). The `/Common` + `/Music` folder preload (702 MB f32) is not decoded.
- **R4. The preload window is the Preloader's** (32 nodes of the dialog chain, played chores, nested chores), not the exe's "5 seconds of content": chore lengths aren't known before loading (as perf B).
- **R5. Captures never preload** and keep the old synchronous decode path, so `audio.wav` is unchanged. `--preload=off` keeps the old real-time path for A/B measurements.
- **R6. Nothing asked during a fast-forward** (what it passes never plays); the first frame after asks for its scene.
- **R8. Command lookahead.** The render isolate asks the cache for a start's files when its command arrives, FMOD's ring (4096 frames, 85 ms) before it applies, so a sound no preload signal reached still has its decode started early. This can only make data ready sooner. INFERRED fidelity argument: the exe's folder preload (`common_sound_event_preload.prop`: `/Common`, `/Music`; consumer not traced) keeps most SFX loaded, so on-time starts are closer to the original than 1.06's 40 ms late start.
- **R7. Measuring:** `--profile` writes the render isolate's `audio.jsonl` (each block's render time and the lead it started with, each load: kind, file, ms on the render thread, preload hit, wait until ready; the cache's state each second and at each scene change), and frames carry a wall-clock stamp to line it up with frame gaps.

## Other resources (part 3 of the ask)

Measured first, built only where it helps (plan, Task 6). The player's scene hosts already load a scene's meshes and textures on `ScenePreload` (episode M0b); chores and clips come from the Preloader.
