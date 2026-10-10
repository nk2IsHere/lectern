# SP2g: bank event model, audio stage 2 (2026-10-10)

`packages/fmod_bank` now reads the whole metadata of an FMOD Studio 1.x bank: events, timelines, instruments, parameters, automation, modulators, transitions, buses, effects, snapshots and VCAs. It proves the decode is complete by rebuilding every bank byte-for-byte.

| Piece | What it does |
|---|---|
| `schema.dart` | A small field-layout language (primitives, structs, sized structs, fixed/versioned/counted lists, blobs, switches, version gates) with one generic exact reader and writer |
| `chunks.dart` | One layout per chunk id (37 record types) for FileVersion 0x3F (S1) and 0x58 (S2), transcribed from `docs/formats/fmod-bank.md` |
| `BankModel` | A strict RIFF walk (pad bytes, LCNT, item child order, SNDH ↔ SND), every record decoded; `toBytes()` and `toJson()` |
| `resolveEvents` | Event → timeline / parameter sheets → instruments → WAV → FSB5 subsound; automation curves, modulators, buses; every broken reference or invariant becomes a problem string |

## Proof

| | Banks | Rebuilt byte-exact | Records decoded | Events (EVTB) | Problems |
|---|---:|---:|---:|---:|---:|
| S1 (0x3F) | 30 | 30 | 321,493 (the research's 321,494 minus the one STDT, kept raw and parsed by `StringTable`) | 9,875 | 0 |
| S2 (0x58) | 14 | 14 | 162,434 | 5,383 | 0 |

- **S1 matches the research sweep exactly** (`research/2026-10-10/audio/fev/summary_s1.txt`). The match covers:
  - every chunk type's record count;
  - the kind/status tally (8,929 `event|waveforms`, 461 `event|waveforms+programmer`, 208 nested, 177 snapshots, …);
  - the instrument kinds: 15,580 single, 791 multi, 113 scatterer, 468 programmer and 275 event instruments.
- **The Dart port agrees with the research parser it was transcribed from.** The layouts are shared, so this isn't an independent derivation. The independent evidence is the byte-exact rebuild of every bank, plus the cross-checks.
- **S2 (0x58):** the research verified only two banks; all 14 now parse and rebuild exactly with its gates, with no layout changes. S2 tally:

  | Kind/status | Events |
  |---|---:|
  | event, waveforms | 4,933 |
  | event, no audio instruments | 189 |
  | event, waveforms + programmer | 136 |
  | snapshot | 79 |
  | event, no instruments | 25 |
  | nested, no instruments | 8 |
  | event, programmer only | 6 |
  | nested, waveforms | 4 |
  | unnamed, waveforms | 3 |

- **Gamedata runs:** the round-trip test takes 14 s for both seasons; the resolver test takes 5 s.

## Treehouse slice

The slice runs clean from scratch: 2,750 converted, 0 failed, 18 s. Each bank directory now holds `model.json` (the chunk tree with every record lossless; the `SND ` and `STDT` chunks appear by size only, because the samples and strings have their own files) and `events.json` (the resolved events, each single pointing at its converted sample file), and `bank.json` gains an `eventModel` summary.

| Bank | Events | Problems | `model.json` | `events.json` |
|---|---:|---:|---:|---:|
| 101 | 696 | 0 | 8.3 MB | 3.2 MB |
| 101 Music | 124 | 0 | 2.8 MB | 1.1 MB |
| 101 Streaming | 58 | 0 | 0.9 MB | 0.4 MB |
| Master Bank | 180 (175 snapshots, 5 `Langs/*` programmer events) | 0 | 1.4 MB | 0.2 MB |

**Spot check:** `event:/101/101 SFX/03_env_wilderness/Water_Jump_Out` is one timelocked single at 0, length 67,200. It plays subsound 699 (`sfx_water_jump_out`, 67,200 frames, 48 kHz mono), and its `file` names the converted `.ogg`. That is the research's example, reproduced.

## Executor rulings

- **`resolveEvents` takes `pathOf(guid)`** rather than a `StringTable`, so tests can name events without a strings bank. The tool passes `strings?.pathOf`.
- **Trigger conditions.** In S2 `201 Music`, two timeline instruments of `MUS_Beacontown_126_C (Nell)` also appear in the legacy boxes of its "Distance" parameter ([0, 35]; boxes [0, 30) and [0, 25)). They are modelled as trigger conditions on the timeline placement (`parameterConditions`), not as second placements. This semantics is inferred; `model.json` keeps the raw boxes.
- **Empty singles.** S2 has 168 single instruments whose waveform is the zero GUID: 156 in `Common.bank` (Stella's vocal sounds), plus some in 201, 202 and 205. Every WAV is used and WAV count == FSB samples in every S2 bank, so there is no hidden link: these instruments carry no audio. They resolve with `waveform: null`, and an event left with only these is `no_audio_instruments`.
- **The test fixture's SNDH** is empty when a bank has no sounds, as in the real Master Bank. The strict model rejects an SNDH that lists a sound without an SND chunk.

## Final review and fixes

A fresh reviewer read the whole branch. Its verdict was "ready to merge with fixes", with no Critical findings. It independently ran three checks:
- the JSON round-trip of all 483,927 records;
- f32 edge values;
- 6,000 mutated banks, which only ever parsed or threw `FormatException`.

One fix pass followed, each fix tested first:
- **Cycles:** a playlist that reaches its own instrument is now an `instrument cycle` problem, not a stack overflow.
- **Samples survive any model failure:** the tool turns any model-stage error into `modelError`, so the bank keeps its samples and is `partial`.
- **Canonical backstop:** every record is re-encoded and compared with its bytes. A non-canonical encoding (a long-form length, a string with a BOM) is a `FormatException`, so a successful parse guarantees a byte-exact rebuild.
- **No silent passes:**
  - a bank without an FSB checks its waveforms against an empty sample list;
  - a trigger-condition instrument that is never placed is a problem;
  - a repeated PROJ child is rejected.
- **New tests** pin the Review Focus: f32 through JSON text, malformed sizes, nesting deeper than 8, a partial bank keeping its samples, and a JSON → writer round-trip of every real record.

The gamedata suite now takes 21 s, up from 14 s because of the re-encode check.

## Not covered

- **Runtime behaviour:** playing events (timeline scheduling, playlists, automation, transitions, snapshots, mixing). That belongs to sub-project 4's own event player.
- **Still-unknown fields** are kept losslessly but not interpreted. The list is in `docs/formats/fmod-bank.md` "Still unknown".
- **Other bank versions:** only 0x3F and 0x58 are accepted; anything else is a format error.
