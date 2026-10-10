# FMOD Studio 1.x bank event model (S1, FileVersion 0x3F): research note, 2026-10-10

Research subagent report for plan 2g, saved verbatim apart from the file paths at the end.

## Summary

- **Parser runs clean on every S1 bank.** `research/2026-10-10/audio/fev_events.py` parses all 30 S1 banks. Every metadata chunk is decoded field by field and consumed exactly: 321,494 chunks of 37 types, with 0 failed assertions.
- **Every reference resolves.** 41 cross-reference checks pass, with 0 failures.
- **Count correction.** S1 ships banks 101–108, not 101–105: 8 episodes × {main, Streaming, Music}, plus Common, Common Streaming, Menu, Menu Streaming, Master Bank and Master Bank.strings.
- **Events.** There are 8,967 unique event GUIDs:
  - 8,305 resolve entirely to FSB5 waveforms.
  - 462 resolve every waveform and also hold a programmer instrument, whose sound is supplied at runtime.
  - 6 are programmer-only.
  - 194 have no instruments: 175 snapshots, 16 nested, 3 top-level.
  - 0 are unresolved.
- **Field layouts.** These follow FModBankParser (FBP) @b7cfcfc, gated at 0x3F. Every one was re-proven on our bytes.
- **Corrections to FBP.** Two layouts differ from FBP, and one field FBP throws away is recovered:
  - Snapshot entry field order.
  - Curve X is a u32 when the controller's input is the timeline.
  - The legacy parameter trigger-box start/length, which FBP reads and then discards, is decoded and used.
- **S2 (0x58).** With version gates added, the parser decodes S2 `204.bank` and S2 `Master Bank.bank` exactly too.

## 1. Chunk tree (S1, 0x3F)

```
RIFF 'FEV '
├ FMT                       {u32 FileVersion=0x3F, u32 CompatVersion=0x3B}
├ LIST PROJ   (children in this order)
│ ├ BNKI
│ ├ LIST IBSS → IBUS{IBSB, BUS , PRPS}     event input buses
│ ├ LIST GBSS → GBUS{GBSB, BUS , PRPS}     event audio tracks (+ mixer groups in Master Bank)
│ ├ LIST RBSS → RBUS{RBSB, BUS , PRPS}     return buses
│ ├ LIST MBSS → MBUS{MBSB, BUS , PRPS}     event master tracks (+ the mixer master bus:/)
│ ├ LIST BEFX → BEFF{BEFB, PMEF, PRPS}     built-in effects
│ ├ LIST PEFX → PEFF{PEFB, PMEF, PRPS}     plugin effects
│ ├ LIST SEFX → SEFF{SEFB, PRPS}           send effects
│ ├ LIST SCFX → SCEF*                      sidechains (bare chunks)
│ ├ LIST VCAS → 'VCA '*                    VCAs (bare chunks)
│ ├ LIST EVTS → EVNT{EVTB, PRPS}
│ ├ LIST TLNS → TMLN{TLNB, LIST TRNS → TRAN{TRNB, TRTL}, CTRO}
│ ├ LIST PMLS → PMLO{PMLB, CTRO}           parameter layouts
│ ├ LIST PRMS → PARM{PRMB, PRPS}           parameters
│ ├ LIST CTRS → CTRL*    LIST CRVS → CURV*    LIST MPGS → 'MAP '*
│ ├ LIST MUIS → MUIT{MUIB, PLST, INST, PRPS}   multi instrument
│ ├ LIST SPIS → SPIT{SPIB, PLST, INST, PRPS}   scatterer
│ ├ LIST PRIS → PRIT{PRIB, INST, PRPS}         programmer
│ ├ LIST EVIS → EVIT{EVIB, INST, PRPS}         event instrument
│ ├ LIST WAIS → WAIT{WAIB, INST, PRPS}         single (waveform) instrument
│ ├ LIST EFIS (always empty)   LIST WAVS → 'WAV '*   LIST SNAS → SNAP{SNAB, PRPS}   LIST MODS → MODU*
│ └ SNDH, STDT, STBL         (STDT/STBL size 0, except STDT in the strings bank; SNDH size 0 in Master Bank)
└ SND                        the FSB5 sits at SNDH.offset, after zero padding, and ends with the chunk
```

**Collections**
- Every `LIST xxxS` is `[LCNT u32 n] + n items` (asserted). An empty collection has no LCNT.
- `LIST PRPS` (property owner) is `[LCNT, PROP*]` or empty.
- RIFF odd sizes are padded with one 0x00 byte (asserted to be zero). That pad byte is why FBP has its "resync on 0x00" hack (`FModReader.cs` L92-99).

**Primitives**
- **X16 count:** a u16 `v`; if `v & 0x8000`, value = `(v & 0x7FFF) | (u16 << 15)`.
- **String:** X16 length, then UTF-8 bytes, with no NUL.
- **Fixed list:** X16 `(n<<1)|1`, then (only if n>0) u16 elemSize, then elements. Each element is checked to consume exactly elemSize.
- **Versioned list:** X16 `(n<<1)|0`, then per element `u16 size + element`.
- **Sized struct:** a u16 size followed by a struct of exactly that many bytes.
- **GUID:** 16 bytes, Windows layout.
- **Ordering:** every table is sorted by GUID bytes.

## 2. Record layouts at 0x3F

Gate notation: `<0xNN` means the field exists only below NN, so it is present at 0x3F and removed later. `≥0xNN` means it was added at NN. Everything listed is verified byte-exact on all S1 banks.

### Event and timeline

**EVTB** (event, minimum 107 bytes)
- GUID guid
- GUID snapshot (→SNAB, or zero)
- GUID timeline (→TLNB)
- GUID input_bus (→IBUS; zero for snapshots)
- GUID master_track (→MBUS)
- i32 max_polyphony
- i32 priority
- u8 legacy (always 0; FBP overwrites it)
- i32 scheduling_mode
- fixed list<GUID> parameter_layouts (→PMLO)
- versioned list<{string name, f32}> user floats (e.g. `IgnorePlayerOrigin`=1)
- versioned list<{string, string}> user strings
- f32 doppler_scale (≥0x30)
- i32 polyphony_limit_behavior (≥0x34)

Gates around 0x3F: the dummy list after the layouts is only <0x3C, so it is absent here. Absent at 0x3F, added later: cooldown 0x4E, flags 0x61, tracks 0x6B, parameter IDs 0x76, event-triggered instruments 0x83, min/max distance 0x89.

**TLNB** (timeline)
- GUID guid
- GUID parent_event (<0x6D; equals the owning EVTB)
- fixed list<TriggerBox 24> async instruments
- fixed list<TriggerBox 24> timelocked instruments
- fixed list<u32> legacy (<0x84; FBP "LegacyUIntArray", later replaced by sustain points)
- versioned list<{GUID, u32 position, string name}> named markers (length ≥0x79)
- fixed list<{GUID, u32 a, u32 b, u32 position, f32 bpm} 32> tempo markers

**TriggerBox** = {GUID instrument, u32 start, u32 length}. Units are timeline samples at 48 kHz (see §4).

**CTRO** = fixed list<GUID> of the controllers whose input is this timeline or parameter (checked).

**TRNB** (transition, 81 bytes)
- GUID guid
- GUID destination (→a named marker of the same timeline)
- u32 start, u32 end
- condition {GUID parameter, f32 min, f32 max} (<0x43 inline; 0x43–0x81 becomes a list)
- quantization {u32 unit, i32 multiplier}
- f32 chance %
- u32 flags
- u8 legacy bool (≥0x38, <0x7F)

**TRTL** (38 bytes)
- u32 length
- fixed list<{GUID, GUID}> (FBP calls it FadeOverrides)
- fixed list<TriggerBox> timelocked
- fixed list<TriggerBox> triggered
- u32 lead_in, u32 lead_out (≥0x3E)
- fixed list<{GUID bus, GUID curve}> ×2
- GUID curve_mapping

All 10,899 S1 TRTLs are empty or zero, so this layout is consumed exactly but never exercised with content.

### Parameters, automation and modulation

**PMLB** (parameter layout)
- GUID guid (== the parameter GUID)
- GUID parameter
- GUID parent_event (<0x6D)
- fixed list<{GUID instrument, f32 start, f32 length} 24> parameter-sheet instruments (<0x6A legacy form, in parameter units). FBP reads these and then zeroes them (`ParameterLayoutNode.cs` L41-51).

**PRMB** (parameter)
- GUID
- u8 (0) (<0x70)
- u32 type: 0 game-controlled, 1 auto distance, 2 cone angle (per FBP enum)
- string name
- f32 min, f32 max, f32 default, f32 velocity
- f32 seek_speed (<0x8F)
- u8 (0) (<0x70)
- fixed list<GUID> (<0x60; always [itself])

**CTRL** (68 bytes)
- GUID guid
- GUID property_owner
- GUID input (<0x5A): a PRMB, or a TLNB for timeline automation
- GUID curve (== guid)
- i32 property_index

**CURV**
- GUID (== the CTRL GUID)
- GUID owner (== self)
- fixed list<{x, f32 y, f32 shape, u32 type} 16>
- **x is an f32 parameter value, or a u32 sample position when the controller's input is a timeline.** FBP reads it as a float.

**MAP** = GUID, then fixed list<{f32 x, f32 y}>: the mapping from UI value to property units.

**PROP** = u32 index, u16 method, u16 type (1 = volume-type), GUID mapping (→MAP or zero), fixed list<GUID> controllers (→CTRL), fixed list<GUID> modulators (→MODU).

**MODU** = GUID, GUID owner, i32 property_index, i32 type, then a u16 size (<0x55) followed by the body:
- random (type 1): {f32 min, f32 max}
- AHDSR (type 0): 10 × f32
- Envelope and LFO follow FBP but never occur in S1. S1 has 1,009 random and 1 AHDSR.

### Instruments and waveforms

**INST** (common instrument body, 111 bytes)

| Offset | Field |
|---|---|
| 0x00 | GUID timeline: the TLNB it is placed on; zero in playlists and on parameter sheets |
| 0x10 | f32 volume (dB) |
| 0x14 | f32 pitch (semitones) |
| 0x18 | i32 loop_count |
| 0x1C | u8 flags (<0x82) |
| 0x1D | f32 offset_3d_distance |
| 0x21 | f32 trigger_chance % |
| 0x25 | f32 ×2 trigger_delay (ms) |
| 0x2D | quantization {u32, i32} |
| 0x35 | GUID control_parameter |
| 0x45 | f32 autopitch_reference |
| 0x49 | f32 initial_seek_position |
| 0x4D | i32 max_polyphony |
| 0x51 | Routable {u16 24, GUID output, u32 channel_layout, u32 channel_mask}; output → GBUS track or MBUS, zero for playlist entries |
| 0x6B | i32 polyphony_limit_behavior (≥0x35) |

Absent at 0x3F: left trim (0x47), seek % (0x48), autopitch-at-minimum (0x50), evaluators (0x82).

**Instrument-specific bodies**
- **WAIB** (36): GUID, u32 loading_mode (<0x46; 0 in memory, 2 stream), GUID waveform (→WAV).
- **MUIB** (16): GUID only.
- **PLST:** i32 play_mode, i32 selection_mode, fixed list<{GUID instrument, f32 weight} 20>.
- **SPIB** (44): GUID, i32 max_spawn_polyphony, i32 spawn_count, f32 ×2 spawn interval, f32 ×2 legacy (<0x68), i32 spawn_polyphony_behavior (≥0x39).
- **PRIB:** GUID, string name. All 468 are "Language Resource".
- **EVIB:** GUID, GUID event (→EVTB in the same bank), f32 snapshot_intensity, fixed list<{u32 stub_index, GUID parameter, f32 initial} 24>.

**WAV** (26 bytes) = GUID, u16 size 8, i32 SND index, i32 FSB subsound index.

### Buses, effects and mixer

- **IBSB / GBSB / RBSB** (42) = GUID + Routable. **MBSB** (16) = GUID only; Routable is added at 0x49.
- **BUS** = u8 flags, u32 input_layout, fixed list<GUID> pre-fader effects, fixed list<GUID> post-fader effects, MixerStrip {u16 8, f32 volume, f32 pitch}.
- **BEFB** (25) = GUID, u32 layout, u32 dsp_type, u8 bypass.
- **PEFB** = GUID, u32 layout, string plugin, string name, u8 bypass.
- **SEFB** (41) = GUID, u32 layout, GUID return, f32 level, u8 bypass.
- **PMEF** = i32 n, then n × {i32 type, value}: an f32 for types 0/1, a u8 for type 2, X16 + bytes for type 3.
- **SCEF** = GUID, u8 active, fixed list<GUID>.
- **VCA** = GUID, fixed list<GUID> strips, MixerStrip.
- **SNAB** = GUID, i32 priority, fixed list<{u32 id, GUID target, u32 property_index, f32 value} 28>, u8, u32, f32.
  - FBP (`FSnapshot.cs` L12-15) reads the GUID first. That is wrong: the targets only resolve (to BEFF/SEFF/GBUS/RBUS, with property indices 0 and 1000+) with the GUID at offset 4.

### SNDH

SNDH = fixed list<{u32 absolute FSB offset, u32 size}>. In S1 there is always exactly one SND.

### S2 (0x58) differences

Verified byte-exact on S2 `204.bank` and S2 `Master Bank.bank`:
- BNKI gains i32 top-level event count and i32 export flags (32 bytes).
- EVTB gains f32 trigger cooldown.
- INST gains u32 left trim, f32 seek %, f32 autopitch-at-minimum (123 bytes).
- WAIB loses loading mode; WAV's sized block grows to 12 bytes (u32 loading mode).
- MBSB gains Routable.
- BUS gains 2 × i32 polyphony fields.
- TRNB's condition becomes a list (at most 1 entry seen).
- TRTL can be size 0 (0x44 "skip unused").
- PRMB gains f32 seek-down and a u8.
- **MODS holds `LIST MODU{MODB, PRPS}`.** MODB = u16 header size (44), then {GUID, owner, i32 property, i32 type, i32 property type}, then the body (Random = f32 amount). The header size excludes the body, which FBP's comment does not make clear.
- SPIB gains f32 spawn rate. An empty `LIST LWVS` appears.
- **Semantic differences:**
  - Multi instruments can sit on the timelocked list.
  - Timelocked singles use loop_count −1 with flags 0.
  - Event-instrument PROP method is 3.

## 3. Relationships

**Event wiring**
- `EVTB.timeline` → TLNB, and `TLNB.parent_event` == that EVTB.
- `EVTB.parameter_layouts[]` → PMLO, whose GUID is also the PRMB GUID; `PMLB.parent_event` == that EVTB.
- `EVTB.master_track` → MBUS. The event's tracks are the GBUSes whose Routable output == that MBUS.
- `EVTB.input_bus` → IBUS. Its Routable output is a mixer bus in Master Bank (e.g. `bus:/SFX/101 SFX/101 Foley`).
- `EVTB.snapshot` → SNAB.

**Instrument wiring**
- TLNB lists, `PMLB` boxes and `PLST` entries all reference instruments by GUID. Each instrument is referenced exactly once (17,227/17,227).
- `INST.timeline` == the placing TLNB, or zero.
- `INST.Routable.output` → a track or master track of the same event.
- `WAIB.waveform` → WAV → (SND index, subsound index) → FSB5 sample.
- `EVIB.event` → an EVTB in the same bank: 224 nested, 49 named events, 2 snapshots (107's InVR/OutOfVR).
- EVIB stub parameters → the nested event's PRMB. `stub_index` is used as the PROP/CTRL property index on the EVIT, so automation drives the nested event's parameter.

**Automation and modulation**
- `PRPS(owner).PROP.controllers` → CTRL, with `CTRL.property_owner` == owner, `CTRL.property_index` == PROP.index, and CURV sharing the CTRL GUID.
- `PROP.modulators` → MODU, with `MODU.owner` == owner.

**Transitions**
- `TRNB.destination` → a named marker.
- **Loop region:** `TRNB.guid` == destination == an unnamed marker at the loop start, and TRNB start == end == loop end.
- **Transition region:** start < end, with a parameter condition, quantization and a destination marker.
- **Transition marker:** start == end, legacy bool = 1.

## 4. Semantics (P = proven by checks or bytes, I = inferred)

**Timing and units**
- **P – timeline unit.** Box start/length are u32 samples at 48 kHz.
  - 10,761 of 11,218 timelocked single placements have length == FSB frame count ±1.
  - Music loop points fall on whole 4/4 bars at the tempo marker's BPM, e.g. `mus_wither_Track2` at 159 bpm loops at 2,318,491 = 32.000 bars, and `mus_ivorCon2section` at 90 bpm ends its region at 4,096,000 = 32 bars, matching the waveform name `Ivor_090_32BARS`.
  - All S1 waveforms are 48 kHz, so "fixed 48 k" cannot be told apart from "waveform rate".
- **P – timeline curve X.** A u32 sample position: all 484 fade curves lie inside their placement (15 end 1 sample past it).
- **P – parameter-sheet units.** Box start/length are f32 in parameter units, e.g. LangRes Trigger [0, 1.00001).

**Voice**
- **P – voice event.** `event:/Langs/Character 2D` etc. carry the programmer instrument on the "LangRes Trigger" parameter sheet, not on the timeline. This refines the [INF] in `audio.md`.

**Instrument properties**
- **I – property indices:**
  - 0 = volume (PROP type 1, dB fader map −42→−80…10)
  - 1 = pitch (map ±1→±24)
  - 4 = fade gain (timeline-driven 0..1 curves, method 4)
  - 1000+n = effect parameter n
  - EVIT stub IDs = nested-event parameters
  - 5, 6 and 7 are unknown: maps 0..1→±180, 0..1→±90 and a log 0..10000 scale; random-modulated on multis.
  - 9 is unknown.
- **I – volume and pitch.** INST volume is dB and pitch is semitones (from values and MAPs).
- **I – trigger delay** is in ms (values such as 50..2000 and 5000..20000).
- **I – looping.** loop_count −1 = loop forever; there are 5 such cases in S1. All other looping is done with loop regions.
- **I – flags bit 0 is "cutoff" (stop when untriggered), not "loop".**
  - In S1, flags=1 only co-occurs with loop −1 (async loopers).
  - In S2, the 39 snapshot event-instruments have flags=1 and loop 0.
  - Salt names this field "Cutoff" (`InstrumentBodyChunk.cs` L14).
- **I – trimming at 0x3F.** There is no left-trim field. A timelocked waveform plays from offset 0 at box start and is cut at box end: 386 shorter boxes, 71 longer ones (silence after the end).

**Placement lists**
- **P (S1 only) – the two TLNB lists:**
  - List 1 is async: 722 multi, 118 scatterer, 63 event, 1 looping single.
  - List 2 is timelocked: 11,217 singles only.

**Playlists, quantization and tempo**
- **I – playlist modes.** play_mode is 2 on 838 of 840 multis and 0 on scatterers; selection_mode is always 1. FBP's names (`EPlaylistPlayMode.cs`: 2 = smart random) are not proven for 1.06.
- **Unproven – quantization** unit 1/2 meanings (FBP: bar / eighth note).
- **Unproven – time signature.** It is two u32s (4, 4); only 4/4 occurs, so the field order is unproven.

## 5. Coverage (S1, 30 banks)

**Decoding**
- All metadata chunks decode exactly: 321,494 chunks.
- Not decoded: SND sample bodies (only FSB5 headers and names are read), and size-0 SNDH/STDT/STBL. The strings bank's STDT is decoded by `stdt_layout`.
- Absent in S1: SLNI (≥0x81), CMDI (≥0x77), effect instruments (EFIS is always empty), LWAV.

**Events.** 9,875 EVTB chunks = 8,967 unique GUIDs (289 music GUIDs repeat across Music banks).

| Kind | Status (unique GUIDs) |
|---|---|
| Named events (8,498) | waveforms only 8,028; waveforms + programmer 461; programmer only 6 (5 `Langs/*` + `Templates/2D NV Jesse Template`); no instruments 3 |
| Nested (224) | waveforms 208; empty 16 |
| Unnamed: path-less and unreferenced (70; 62 of them in 105.bank) | waveforms 69; waveforms + programmer 1 |
| Snapshots | 175 |
| Unresolved references | 0 |

Four music GUIDs are empty stubs in `107 Music` but full in other banks.

**Instrument objects**
- 15,580 single, 791 multi, 113 scatterer, 468 programmer, 275 event, 0 silence.
- Placements: 472 instruments sit on parameter sheets.

**Waveforms**
- 12,405 WAV entries = 12,405 FSB subsounds (26 FSBs, all Vorbis, 48 kHz).
- Each bank's WAV indices are an exact permutation of its samples; every WAV is used; the SND index is always 0.
- There are no cross-bank waveform references. "Streaming" banks are self-contained banks with their own events, and Common/Menu Streaming are empty.

**Remaining**
- PROP.method (0/1/2/4) and property indices 5/6/7/9.
- TRNB.flags (values 0–26) and the exact meaning of the legacy bool (it is 1 exactly on point transition markers).
- TRTL content (never non-empty).
- EVTB legacy u8 and scheduling_mode (0/1/2).
- SPIB legacy floats and interval units.
- The TLNB legacy u32 list (one value, on VR Blips; likely a sustain point).
- Channel-layout codes (2/mask 1 for mono, 3/mask 3 for stereo; 10 mono samples are routed as stereo).
- The DSP type enum.
- SNAB id, blending and resolution fields.
- The "{guid}" in FSB sample names (it is not the WAV GUID).
- Envelope/LFO modulator layouts (only seen in FBP).
- All runtime algorithms.

## 6. Cross-checks

**All pass**

| Check | Count |
|---|---|
| WAIB→WAV→existing FSB5 subsound | 16,198 |
| EVTB→TLNB/IBUS/MBUS | ~10,169 / 9,990 / 10,169 |
| TLNB.parent == event | 10,169 |
| PMLB.parent == event | 18,446 |
| INST.timeline == placing timeline | 17,918 |
| Instrument output → own event's track | 12,121 |
| IBUS output → Master Bank mixer bus | 9,532 |
| CTRL owner / index / input / curve | 1,581 each |
| MODU owner / index | 1,010 |
| TRNB destination → marker | 10,924 |
| TRNB condition → event parameter | 10,924 |
| EVIB → event in the same bank | 294 |
| Stubs → nested parameter | 80 |
| BNKI → `bank:/` path | 30/30 |

The full list (41 checks with counts, plus observation tallies) is `audio/fev/summary_s1.txt`.

**Strings**
- All 8,498 `event:/` GUIDs and all 175 `snapshot:/` GUIDs exist as EVTBs.
- No EVTB maps to a bus/vca/bank string.
- 294 EVTBs have no string: 224 nested and 70 unnamed. The likely reason for the unnamed ones is that the strings bank comes from the final PC_108_Proj build (inferred).

**Musical sense**
- **Name matches.** Of 7,014 events made of a single waveform, the sample name equals the event leaf in 5,930, one contains the other in 259, and they differ in 825 (e.g. `mus_stinger_badPlay01` → `badPlayStinger01`).
- **One-shot example.** `event:/101/101 SFX/03_env_wilderness/Water_Jump_Out` is one timelocked single at 0, length 67,200. It plays `sfx_water_jump_out` (101.bank subsound 699, 67,200 frames, mono).
- **Multi example.** `Bush_Rustle_multi_lp` is a multi over `sfx_bush_rustle_01..07` with weight 1.
- **Loop example.** `rumble_destruction_debres_lp_1` has its loop end at 1,056,000 = the frame count, with the start marker at 0.
- **Whole bars at 48 kHz.** Of the music boundaries, these land on whole bars:

| Boundary | On a whole bar |
|---|---|
| Loop starts | 1,911/2,040 |
| Loop ends | 1,767/2,040 |
| Named markers | 2,895/3,149 |
| Region ends | 6,194/7,577 |

## 7. Citations (FBP @b7cfcfc, `FModBankParser/`)

| Topic | File:lines |
|---|---|
| Chunk IDs | `Enums/ERIFFID.cs` L11-137 |
| Version names | `Enums/EFModVersion.cs` L23-53 |
| Node dispatch | `FModReader.cs` L111-295 |
| X16, string, fixed/versioned lists | `FModReader.cs` L690-765 |
| Format info, bank info | `Metadata/FFormatInfo.cs` L13-23; `Metadata/FBankInfo.cs` L18-25 |
| Event | `Nodes/EventNode.cs` L38-73 |
| Timeline | `Nodes/TimelineNode.cs` L19-42; `Objects/FTriggerBox.cs` L9-14; `FTimelineNamedMarker.cs` L16-26; `FTimelineTempoMarker.cs` L16-22 |
| Instrument body | `Nodes/Instruments/InstrumentNode.cs` L32-82; `Objects/FRoutable.cs` L15-21; `FQuantization.cs` L10-22; `FTriggerDelay.cs` L8-12 |
| Waveform instrument and WAV | `WaveformInstrumentNode.cs` L17-25; `Nodes/WaveformResourceNode.cs` L18-29 |
| Multi, playlist | `MultiInstrumentNode.cs` L15-18; `Nodes/PlaylistNode.cs` L17-23; `FPlaylistEntry.cs` L8-12 |
| Scatterer, programmer, event instrument | `ScattererInstrumentNode.cs` L21-61; `ProgrammerInstrumentNode.cs` L15-19; `EventInstrumentNode.cs` L17-23; `FEventParameterStub.cs` L15-20 |
| Parameter layout (legacy boxes) | `Nodes/ParameterLayoutNode.cs` L19-53; `FLegacyTriggerBox.cs` L15-20 |
| Parameter | `Nodes/ParameterNode.cs` L25-46 |
| Controllers, curves, mappings, properties | `ControllerNode.cs` L17-24; `ControllerOwnerNode.cs` L14-17; `CurveNode.cs` L16-21; `FCurvePoint.cs` L16-22; `MappingNode.cs` L15-19; `PropertyNode.cs` L20-28 |
| Modulators | `ModulatorNode.cs` L18-62; `ModulatorSubnodes/RandomModulatorNode.cs` L15-25; `ADSRModulatorNode.cs` L24-41 |
| Transitions | `Nodes/Transitions/TransitionRegionNode.cs` L23-61; `TransitionTimelineNode.cs` L22-43; `FLegacyParameterConditions.cs` L15-20 |
| Buses | `Nodes/Buses/BusNode.cs` L27-64; `BaseBusNode.cs` L16-20; `MasterBusNode.cs` L9; `FMixerStrip.cs` L15-25 |
| Effects | `Effects/BuiltInEffectNode.cs` L18-28; `PluginEffectNode.cs` L17-29; `SendEffectNode.cs` L17-28; `SideChainEffectNode.cs` L19-27; `ParameterizedEffectNode.cs` L15-28; `FEffectParameter.cs` L15-43 |
| Snapshot, VCA | `SnapshotNode.cs` L20-28; `FSnapshot.cs` L10-16 (wrong order, see §2); `VCANode.cs` L16-21 |
| SNDH | `Metadata/SoundDataInfo.cs` L13-28 |
| FBP's resolver (it wrongly treats INST.timeline as a sub-timeline) | `Utils/EventNodesResolver.cs` L26-123 |
| Salt @19f2df0 | `Chunk/Instruments/InstrumentBodyChunk.cs` L10-28 ("Cutoff" naming); `Models/EventParameterStub.cs` (field order disagrees with our bytes; FBP's order is correct) |

## Files

- **Parser:** `research/2026-10-10/audio/fev_events.py`
  - `python3 -I fev_events.py --strings <strings.bank> --out DIR <bank> [Master Bank]`
  - `python3 -I fev_events.py --summarize DIR --strings <strings.bank>`
- **Probe and sweep scripts:** `research/2026-10-10/audio/fev/` (`sweep.sh`, `xcheck.py`, the per-topic probes, `summary_s1.txt`). `sweep.sh` was written against a scratch build of `mcsm` and scratch paths; adjust before re-running.
- **Outputs** (game-derived, so on the external drive): `/Volumes/external/mcsm-data/research/2026-10-10/fev-events/`
  - `out/<bank>.events.json` and `out/<bank>.summary.json`: per-bank JSON (S1, 56 MB);
  - `out2/`: S2 output;
  - `sweep.log`.
