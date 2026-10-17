---
name: status-sp3d
description: SP3d (audio) is done — mcsm_audio (event player, mixer + DSPs, Telltale bridge) and mcsm_audio_out (decoders, render isolate, output) play D1 with S1's mix; measured against the game's FMOD 1.06 in a CrossOver oracle
type: project
---

As of 2026-10-11 on branch `sp3-runtime` (final review fixed: C1 EQ High snapshot, I1 stale fader, I2 voice stop, I3 real-time latency):
- **`packages/mcsm_audio`** (pure Dart):
  - the event player over `events.json`;
  - the Master Bank mixer with DSPs rebuilt from oracle measurements (lowpass, three-EQ, pan, limiter and tremolo exact; compressor and reverb statistical);
  - `AudioEngine` (commands at exact frames), `LockstepAudio`, `AudioClock`, `WavWriter`;
  - `AudioBridge`: GameApp.exe's sound rules over `mcsm_runtime` (research/2026-10-10/sp3d/REPORT-bridge.md).
- **`packages/mcsm_audio_out`** (Flutter): native decoders, `SliceSamples`, `RenderIsolate`, `AudioOutput` (flutter_soloud push stream; since fix-wincifix `PcmPushStream`, a ring into the native crate's cpal device).
- **`apps/mcsm_player`:**
  - capture writes `audio.wav` in lockstep;
  - real time paces the runtime by the audible clock and hears each command FMOD 1.06's default ring (4096 frames, 85.3 ms) after its runtime time, as the original does;
  - `--audio=on|off`.
- **Oracle** (`research/2026-10-10/sp3d/oracle/`): the bottle `mcsm-fmod` on the toolchain image runs the game's FMOD (Studio and low-level), with streams in `--realtime`, plus `compare.py`. Event-level matches are at +0.00 dB for music, rain under a snapshot, and voice.
- **D1:** 87 event starts, 0 problems, `SFX Mix EQ High` included; `audio.wav` = the 50.38 s played.
- **Snapshots:** volumes and dB effect parameters blend in linear gain (EQ gains measured); a snapshot without Intensity automation ignores its Intensity parameter.
- **Report:** `docs/reports/2026-10-10-sp3d-audio.md`.

- **Since 2026-10-16** the player mixes in the native mixer by default (`--mixer=native`, Rust: [[status-native-mixer]]), a port of this package's render that renders the same bits; `mcsm_audio`'s Dart engine stays the reference (`--mixer=dart`). A change to the Dart render must be ported to `mcsm_audio_out/native/mixer` (the parity test fails otherwise).

**Why:** 3f integrates the look (3e) and this audio for footage acceptance. SP4 drives the same runtime and bridge.

**How to apply:**
- Audio goes through `AudioBridge` → `AudioSink`; never call the player directly from game logic.
- Measure FMOD behaviour with the oracle before inferring it.
- Bus formats come from `inputChannelLayout`; every agent's scene-set props are in the manifest `keys` (slice converter tag `3d-r1`; re-slice older slices).
- Deferred: the review's minors M1–M12 and the short jesseTreehouse reverb tail (report "Final review").

Related: [[status-sp3c]], [[decision-sp3-runtime]].
