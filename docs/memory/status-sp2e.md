---
name: status-sp2e
description: SP2e (audio stage 1) is done — pure-Dart fmod_bank remuxes all S1+S2 voice and bank samples losslessly and reads the strings bank; the slice now carries voice, bank samples and an event table
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `packages/fmod_bank` (pure Dart) provides `Fsb5`, `mpegToMp3`, `vorbisToOgg`, `FevBank` and `StringTable`. In memory, every voice file and bank sample of both seasons converts with 0 failures: S1 has 19,998 voice files and 12,405 bank samples; S2 has 11,499 and 6,382.

`mcsm slice` writes:
- `audio/voice/*.mp3`;
- `audio/banks/<bank>/` (samples plus `bank.json` with named events);
- `audio/events.json` (GUID → path) and `audio/event_symbols.json` (`hex64(crc64("{guid}"))` → path);
- per voice asset in the manifest: `numSamples`, `rate`, `channels`, `trailingBytes` (an mp3 can't mark where its audio ends).

A bank with sample errors is `partial` and counts as failed. Final review done; fixes in `7f786f9`, `9576186` and `e4c6c63`.

Manifest sound-event references get their `event` path (126/128 in the treehouse). Report: `docs/reports/2026-10-10-sp2e-audio.md`.

**Why:** these are D5 = A stage 1: editable audio, and the event names the runtime needs to trigger FMOD events.

**How to apply:**
- The Vorbis setup table is generated (`packages/fmod_bank/tool/gen_vorbis_setups.py`, Homebrew libvorbis). If a new game or season brings a new setup CRC, add it to `tool/setup_crcs.txt` and regenerate.
- A Telltale sound-event symbol is `crc64("{guid}")` (`telltaleEventSymbol` in `tools/mcsm`).
- Still open: the event model (plan 2g), and whether FMOD 2.03 actually loads these 1.0x banks.

Related: [[status-sp2d1]], [[decision-sp2-converters]].
