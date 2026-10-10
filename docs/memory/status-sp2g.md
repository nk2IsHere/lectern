---
name: status-sp2g
description: SP2g (bank event model) is done — fmod_bank decodes every metadata chunk of all S1 (0x3F) and S2 (0x58) banks, rebuilds them byte-exact, and resolves events to samples; the slice writes model.json + events.json per bank
type: project
---

As of 2026-10-10 on branch `sp2-converters`:
- **Decode:** `packages/fmod_bank/lib/src/model/` decodes every metadata chunk of every S1 bank (30, FileVersion 0x3F) and S2 bank (14, 0x58), with a schema-driven layout table and version gates.
- **Proof:** `BankModel.toBytes()` rebuilds each bank byte-for-byte. S1 counts and event tallies equal the independent research parser's exactly.
- **Resolve:** `resolveEvents` follows event → timeline / parameter sheets → instruments → WAV → FSB5 subsound, with automation curves, modulators, transitions and buses. Both seasons have 0 problems.
- **Slice:** `mcsm slice` writes `audio/banks/<bank>/model.json` (lossless tree) and `events.json` (resolved; each single names its converted sample file). A bank whose model fails, or that has event problems, is `partial` and counts as failed.

Report: `docs/reports/2026-10-10-sp2g-bank-events.md`. Format: `docs/formats/fmod-bank.md`.

**Why:** D5 = A ("event JSON + Ogg samples, and our own event player later"). The runtime's event player (sub-project 4) reads `events.json`. Nothing depends on the FMOD runtime.

**How to apply:**
- A new bank version needs its gates proven on bytes. Add it to `supportedBankVersions` only after the round-trip passes.
- Inferred semantics (property indices, trigger conditions, playlist modes) are marked [I] in `fmod-bank.md`. Confirm them before the player relies on them.
- Still open from this sub-project: the Flutter render proof (2f).

Related: [[status-sp2e]], [[decision-sp2-converters]].
