# Audio loading in S1 (FMOD Studio 1.06) and a plan for mcsm_audio_out

2026-10-13, read-only research. Harnesses: `research/2026-10-13/oracle/{latency,loopcheck,defaults,onset}.py` (the game's `fmod.dll` / `fmodstudio.dll` 1.06.02 in the `mcsm-fmod` CrossOver bottle), `research/2026-10-13/{wav_stats,used}.py` (slice statistics); renders stay off-repo.

Tags: [LOCAL] our converted data/code; [EXE addr] GameApp.exe (`research/2026-10-10/sp2h/dis.py` + the full-text listing); [ORACLE] the bottle's DLLs; [DOC] FMOD's published docs and changelog (mirror: `/Volumes/external/mcsm-data/research/2026-10-10/narrative/audio-web/docs/`); [INFERRED].

## Summary

- **What marks a stream:** S1's single instrument (WAIB) `legacyLoadingMode`: 0 = in-memory sample data, 2 = stream (1 never occurs). Per instrument, not per bank; the "Streaming" banks are only Telltale's split (`101 Streaming` holds both modes, `Common Streaming` is empty).
- **The treehouse stalls are streamed files** (`mus_autoChickenFarm` stems, the wind and interior ambiences, all mode 2) decoded whole at first play.
- **The game:** banks with `loadBankFile(flags 0)` (blocking, metadata only); non-streamed data ahead of time per event with `EventDescription::loadSampleData` from Telltale's preload pump (≤ 10 events per frame); streams never preloaded; no FMOD advanced settings (defaults everywhere).
- **FMOD 1.06 behaviour [ORACLE]:** an in-memory event whose data isn't loaded starts its timeline at once and plays from sample 0 about 40 ms late; a streamed event holds its timeline at 0 for ~0.17–0.2 s while the stream opens; streamed loops restart sample-exactly.
- **Recommendation:** decode the scene's in-memory waveforms to float32 off the render thread at scene open (~20 MB for the treehouse); stream mode-2 waveforms through a native ring filled by a feeder thread, pre-rolling loop/transition destinations; the render never decodes; when data isn't ready, 1.06's rules (late start; stream hold).

## 1. Streamed vs in-memory in our bank model

**The field [LOCAL].** WAIB `u32 loading_mode` (file versions < 0x46) → `legacyLoadingMode` in `model.json`, copied by `events.json` onto each single instrument. Per instrument:

| Bank | Mode 0 | Mode 2 |
|---|---|---|
| 101 | 1,079 | 18 |
| 101 Music | 13 | 211 |
| 101 Streaming | 93 | 60 |
| Common | 2,324 | 22 |

Four 101 waveforms (town-fair applause one-shots) are used by instruments of both modes, so a waveform's mode is read from the instrument that triggers it. In S2 (bank version 0x58) the mode is a u32 in the WAV record (`fmod-bank.md`).

**Mapping to FMOD.**
- Mode 0: non-streaming sample data, loaded by `loadSampleData` or `createInstance` and kept compressed (low level `CREATECOMPRESSEDSAMPLE`; decompress-at-load arrived in 1.06.05 [DOC], and the game passes flags 0 [EXE]), decoded per voice in the mixer.
- Mode 2: one stream per playing instrument, fed by FMOD's stream thread.
- Mode 1 would be "decompress into memory" [INFERRED from the low-level order]; never occurs.
- The oracle agrees: mode-2 events hold their timeline while the stream opens, mode-0 events don't.

**Sizes [LOCAL]** (distinct `.ogg` files; f32 = decoded float32):

| Bank | Mode 0 (in memory) | Mode 2 (stream) |
|---|---|---|
| 101 | 780 files, 25.5 MB, 35.8 min, 635 MB f32 | 13 files, 2.1 MB, 3.5 min, 56 MB (+4 mixed: 0.4 MB, 7.5 MB f32) |
| 101 Music | 11 files, 3.7 MB, 2.1 min, 49 MB | 161 files, 221.5 MB, 131 min, 3,027 MB |
| 101 Streaming | 52 files, 4.7 MB, 5.1 min, 83 MB | 51 files, 40.3 MB, 36.4 min, 673 MB |
| Common | 1,880 files, 35.0 MB, 42.9 min, 653 MB | 21 files, 22.9 MB, 24.3 min, 556 MB |

- All 111 files of 1 MB or more are streamed except `101 Music/Ivor_090_D` (1.73 MB, 53 s). The largest, `noMoreCreepersLinear126_01` (12.36 MB, 377 s), is streamed. Streaming isn't decided by length (short music hits are streamed; `Amb_Wind_Howly_01`, 27.8 s, is in memory).
- **What the treehouse played** (two real-time runs, 70 distinct events): in memory, 98 waveforms, 1.32 MB ogg, 95 s, **19.8 MB f32**; streamed, the stingers plus the sound-module music and ambience (`mus_autoChickenFarm`'s 4 stems of 56–61 s and 2 stings, `AMB_ForestWindLeaves` 61.8 s, `AMB_Int_Wind_Creak_LP` 27.3 s): 10 waveforms, 9.2 MB ogg, 357 s, 137 MB if decoded whole (what the current code builds).
- Full preloads in f32: every in-memory waveform of the slice's banks ≈ 1.43 GB; the game's `/Common` + `/Music` folder preload ≈ 702 MB (38.7 MB Vorbis).

## 2. When the game loads sample data, and what happens if it's late

**FMOD's model [DOC].** Bank loads load metadata only. Non-streaming data loads asynchronously, reference-counted, through `Bank::loadSampleData`, `EventDescription::loadSampleData` (1.03.02+) or `createInstance`. Streams are streamed on demand. Before 1.08.00 events did not wait for their sample data (1.08.00: "Played events will stay in STARTING until their sample data has loaded"), and there was no idle pool. 1.06.06 mentions streams in a "not ready" state that Studio waits on.

**GameApp.exe.**
- Setup `0x7a60a0`: `Studio::System::create` with header 0x00010608; `0x9dd240` → `System::setFileSystem` (open/close/read/seek `0x9dd010`/`0x9dd120`/`0x9dd190`/`0x9dce60`, no async callbacks, blockalign −1); `setCallback(0x7a6050, 7)`; `setSoftwareFormat(rate, STEREO, …)`; `Studio::System::initialize(maxchannels [0xdab9e8], studioflags 0, flags 4 = 3D_RIGHTHANDED)` (Studio asynchronous; streams on the core's stream thread). No `setAdvancedSettings`, `setStreamBufferSize`, `setDSPBufferSize` or `Bank::loadSampleData` import.
- Banks: `loadBankFile(path, 0, &bank)` for Master Bank (`7a61fa`) and its strings (`7a6230`); `0x79a490` loads every bank of the bank map (`79a4dc`); also `79ec86`. The treehouse's `_Project.soundeventbankmap` maps "Minecraft" to Master Bank, strings, Common and Common Streaming, `mbLoadAllBanksGlobally` [LOCAL].
- Event sample data: the only `EventDescription::loadSampleData` call is `79ae2a`, in the preload pump `0x79ad30`, called with 10 at `79ea78` (≤ 10 events per update). Queue entries (0x18 bytes): Symbol, start time, end time, frame stamp; resolved to a GUID (`0x7a6dd0`), `getEventByID`, `loadSampleData`. Unload in `0x79af20` when the window ends or the entry wasn't refreshed (`unloadSampleData`/`getSampleLoadingState` at `79afd9`/`79afe9`, also `79a81c`, `79b15d`).
- The queue is fed by `QueueSoundEventDataForPreload` (name at `0xc55a98`; message to the sound thread `0x5252c0`; static wrapper `0x523060`) from the generic resource preloader `0x5817a0` with a window [now + start, now + end] — the PreloadPackage path driven by `DlgPreload`/`ScenePreload` (Preload.lua "Preload - Seconds of Content", default 5 s).
- Folder preload: `common_sound_event_preload.prop` sets "Sound Event Preload - Common Folders" (crc 667ee5f2a0ed2918) = ["/Common", "/Music"] and "Scene Folders" (651ea2d222899c0a) = []; handler `0x7e9090` (filter `0x7e8ea0`) marks the sound system dirty (`0x522f60`, byte +0x1c4). The consumer wasn't found; presumably it preloads every event under `event:/Common` and `event:/Music` [INFERRED].
- Telltale SoundData (voice and legacy sounds): a second pump `0x79f150(10)` (`79ea6f`) pre-opens with `createSound(0x12080)` = CREATESTREAM | OPENONLY | NONBLOCKING (`79f2f7`); ≥ 10,000 ms → stream, else compressed sample (`79f1d1`–`79f1df`); `0x79eea0` creates the real sound (`79f0b3`) with LOWMEM | IGNORETAGS | NONBLOCKING | CREATECOMPRESSEDSAMPLE (or CREATESTREAM) | 2D | LOOP_NORMAL [flag names INFERRED]. The programmer-sound path `0x9d9d90` loops on `getSubSound` while it returns NOTREADY (0x2e): a voice line never starts half-loaded.

**The oracle [ORACLE]** (Studio asynchronous, core stream thread, real-time WAVWRITER, 60 Hz updates; one run each, ±20 ms):
- In-memory event, not preloaded (`NV_Reuben_SadWhine_05`, 3.0 s mono): STARTING ~2 frames, then PLAYING with data LOADING and the timeline at 0; next frame LOADED with the timeline at 21 ms; audio 117 ms after `start()` vs 75 ms preloaded — 42 ms late, from its first sample (cross-correlation).
- Streamed stinger (`mus_stinger_synth03`, 3.8 s stereo): PLAYING at ~38 ms, timeline held at 0 until ~0.2 s; audio 0.27–0.34 s after `start()` (0.28 s even after `loadSampleData`); from sample 0.
- Streamed music (`mus_autoChickenFarm`, 4 streamed stems): timeline held ~0.17 s at start; at the loop end (2,690,803 samples, 56.058 s) the timeline jumps 56,042 ms → 5 ms and the second pass matches the first at offset 0, r = 1.000 — streamed loops are sample-exact (fits the ~0.46–0.50 s transition lookahead in `fmod-bank.md`, INFERRED link).
- `getSampleLoadingState` stayed LOADING after `loadSampleData` through 3 s and flipped on the first frame after `createInstance`, although the data was loaded — don't poll it.

## 3. Stream buffers [ORACLE]

`System::getStreamBufferSize` = 16384, unit 8 (RAWBYTES); `defaultDecodeBufferSize` = 400 ms; stream thread stack 64 KB; DSP buffers 1024 × 4. The game changes none [EXE imports]. FMOD's stream thread wakes about every 10 ms [INFERRED].

## 4. Recommended design for mcsm_audio_out

- **The render isolate never decodes or reads files**; it reads PCM already in memory. Capture (lockstep) loads synchronously so `audio.wav` is unchanged. A real-time command reaches the render head only ~1,000–2,000 frames before it applies, so preloading, not on-demand loading, must hide decode time.
- **In-memory waveforms (mode 0): a SampleStore on a loader isolate.** At scene open (Telltale's preload package and `WaitForPreloads`) the bridge collects the scene's events — chores' and dialog chores' SoundEventData/SnapshotData, the agents' sound-module properties (emitters, music, ambience, reverb snapshots, scene-set `keys`), nested event instruments — and the loader decodes their mode-0 waveforms to float32 (~20 MB for the treehouse played, 2–3× for the closure). At event start a missing waveform is requested; the instrument starts late from sample 0 when it arrives (the 1.06 rule) and is logged with its delay. Reference counts plus an LRU cap. Don't decode the `/Common` + `/Music` folder preload (702 MB f32); keep Ogg bytes if needed.
- **Voice lines:** decode the dialog's upcoming lines on the loader (the `DlgPreload` "5 s of content" equivalent); a line not ready waits and starts from sample 0, never truncated.
- **Streams (mode 2): a native feeder.** One stream per playing instrument; stb_vorbis pull decode over the file's Ogg bytes; a single-producer single-consumer float32 ring per stream (C11 atomics; `mcsm_stream_open/available/read/seek/close`); a native feeder thread every ~10 ms keeping each ring ≥ 400 ms ahead (target 1 s); ~384 KB per stereo stream-second (treehouse peak ~6 streams ≈ 2.3 MB vs 137 MB today). Start/seek: until the first block, the instance's timeline holds at its start (as 1.06); a ~0.5 s head of each mode-2 waveform in the scene's set is pre-decoded so the hold is about one block. Loop and transition jumps: when committed (within 0.5 s, or at the quantization decision), open the destination stream and switch at the jump frame. A mid-stream underrun writes zeros and keeps advancing, logged [FMOD's exact behaviour INFERRED].
- **Interfaces:** `InstrumentDef` parses `legacyLoadingMode` (S2: the WAV's mode); `PcmSource` gains readiness/short reads (`SourceReader` handles them); `EventInstance` gains the start hold, pending voices and pre-roll hooks.

## Implementation checklist

1. `mcsm_audio` model: `legacyLoadingMode` per single instrument (S2 per WAV); a waveform's streaming flag resolved per instrument.
2. Engine: pending in-memory instruments start late from sample 0; the timeline keeps running.
3. Engine: timelocked streams hold the instance's timeline at its start until their first block.
4. Engine: late starts and holds logged as problems with their durations.
5. Engine: pre-roll hooks for committed loop/transition jumps; switch at the jump frame.
6. `PcmSource`: readiness and short reads; `SourceReader` updated.
7. Native (`mcsm_audio_out/src`): streaming Vorbis (open/seek/read/close over memory), SPSC float32 ring, feeder pthread (10 ms, ≥ 400 ms ahead, target 1 s); build hook and `native.dart` exports.
8. `SampleStore` (replacing `SliceSamples`): loader isolate for in-memory files and voice lines, Ogg bytes for streams; transferable float32; refcounts + LRU; synchronous in capture.
9. Scene preload API at scene open: the scene's events → mode-0 waveforms + a 0.5 s head of mode-2 ones; capture waits; real time waits up to a budget and logs the rest.
10. Voice preload of upcoming lines; a line not ready waits.
11. Render isolate: no decode path; keep the slow-block warning; problems for underruns and late starts.
12. Tests: a 12 MB stream plays with no slow render block; `mus_autoChickenFarm`'s loop sample-exact against a whole-file reference; D1 capture `audio.wav` bit-identical; a real-time treehouse run without underruns after scene open.
13. Docs: `fmod-bank.md` (loading_mode semantics and the oracle facts), `audio.md` (Telltale's loading model and FMOD defaults), a status memory.
14. Optional: the consumer of the folder-preload dirty flag (+0x1c4; settings copy constructor `0x4cc895`).
