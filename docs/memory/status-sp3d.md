---
name: status-sp3d
description: SP3d (audio) is done — mcsm_audio (event player, mixer + DSPs, Telltale bridge) and mcsm_audio_out (decoders, render isolate, output) play D1 with S1's mix; measured against the game's FMOD 1.06 in a CrossOver oracle
type: project
---

As of 2026-10-10 on branch `sp3-runtime`:
- **`packages/mcsm_audio`** (pure Dart):
  - the event player over `events.json`;
  - the Master Bank mixer with DSPs rebuilt from oracle measurements (lowpass, three-EQ, pan, limiter and tremolo exact; compressor and reverb statistical);
  - `AudioEngine` (commands at exact frames), `LockstepAudio`, `AudioClock`, `WavWriter`;
  - `AudioBridge`: GameApp.exe's sound rules over `mcsm_runtime` (research/2026-10-10/sp3d/REPORT-bridge.md).
- **`packages/mcsm_audio_out`** (Flutter): native decoders, `SliceSamples`, `RenderIsolate`, `AudioOutput` (flutter_soloud push stream).
- **`apps/mcsm_player`:**
  - capture writes `audio.wav` in lockstep;
  - real time paces the runtime by the audible clock;
  - `--audio=on|off`.
- **Oracle** (`research/2026-10-10/sp3d/oracle/`): the bottle `mcsm-fmod` on the toolchain image runs the game's FMOD (Studio and low-level), with streams in `--realtime`, plus `compare.py`. Event-level matches are at +0.00 dB for music, rain under a snapshot, and voice.
- **D1:** 87 event starts, 0 problems; `audio.wav` = the 50.38 s played.
- **Report:** `docs/reports/2026-10-10-sp3d-audio.md`.

**Why:** 3f integrates the look (3e) and this audio for footage acceptance. SP4 drives the same runtime and bridge.

**How to apply:**
- Audio goes through `AudioBridge` → `AudioSink`; never call the player directly from game logic.
- Measure FMOD behaviour with the oracle before inferring it.
- Bus formats come from `inputChannelLayout` (slice converter tag `3d`).

Related: [[status-sp3c]], [[decision-sp3-runtime]].
