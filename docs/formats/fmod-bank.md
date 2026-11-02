# FMOD Studio 1.x bank metadata: the event model

The metadata in a bank's `RIFF FEV ` chunk: events, timelines, instruments, parameters, automation, transitions, buses, effects and snapshots. For the container, strings bank and FSB5 samples, see `audio.md`.

**Sources**
- [LOCAL]: `research/2026-10-10/REPORT-fmod-events.md` and its parser, `research/2026-10-10/audio/fev_events.py`. That parser decodes all 30 S1 banks (FileVersion 0x3F) exactly: 321,494 chunks, every field, 0 failures. With version gates it also decodes S2 (0x58) `204.bank` and `Master Bank.bank`.
- [SRC]: FModBankParser (FBP, Apache-2.0) @b7cfcfc for the field layouts and version gates, re-proven on our bytes. Salt @19f2df0 for one field name. The research report lists file and line citations.
- Where our bytes disagree with FBP, the bytes win; the three cases are marked below (snapshot entry order, curve X type, legacy parameter boxes).

## Chunk tree (S1, 0x3F) [LOCAL]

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

## Record layouts at 0x3F [LOCAL; layouts after FBP @b7cfcfc, see the citations in the research report]

Gate notation: `<0xNN` means the field exists only below NN, so it is present at 0x3F and removed later. `≥0xNN` means it was added at NN. Everything listed is verified byte-exact on all S1 banks.

### Event and timeline

**EVTB** (event, minimum 107 bytes)
- GUID guid
- GUID snapshot (→SNAB, or zero)
- GUID timeline (→TLNB)
- GUID input_bus (→IBUS; zero for snapshots)
- GUID master_track (→MBUS)
- i32 max_polyphony (2147483647 = no limit; see "Polyphony")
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
  - [LOCAL] input_layout is an FMOD_SPEAKERMODE: 2 mono, 3 stereo. In Common and 101, 1,165 events with only mono waveforms have a mono master track and 644 stereo ones a stereo master; 230 mono-only events (and `event:/Langs/Character 2D`) have a stereo master. Master Bank has 85 stereo and 2 mono buses. `events.json` carries it as `inputChannelLayout` (converter tag `3d`).
- **BEFB** (25) = GUID, u32 layout, u32 dsp_type, u8 bypass.
- **PEFB** = GUID, u32 layout, string plugin, string name, u8 bypass.
- **SEFB** (41) = GUID, u32 layout, GUID return, f32 level, u8 bypass.
- **PMEF** = i32 n, then n × {i32 type, value}. The types are `FMOD_DSP_PARAMETER_TYPE`: an f32 for type 0 (FLOAT), an i32 for type 1 (INT), a u8 for type 2 (BOOL), and X16 + bytes for type 3 (DATA).
  - [LOCAL] Read as i32, every S1 type-1 value is in {0, 1, 2, 3, 4, 255, 4095} (~64.7k; S2 ~38.4k).
  - [LOCAL] Type 1 sits only at PAN (dsp 27) indices {0, 6, 9, 11, 14, 18, 20} and THREE_EQ (28) index 5: FMOD's INT parameters (pan/stereo/extent/surround modes, speakers, rolloff, LFE upmix; EQ crossover slope). As f32 they read as denormals.
- **SCEF** = GUID, u8 active, fixed list<GUID>. [LOCAL] In S1 Master Bank the targets are compressor BEFFs (dsp 18), whose last PMEF parameter is the type-3 sidechain blob (`01000000` / `00000000`).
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

## Relationships [LOCAL; 41 cross-checks pass on all 30 S1 banks]

**Event wiring**
- `EVTB.timeline` → TLNB, and `TLNB.parent_event` == that EVTB.
- `EVTB.parameter_layouts[]` → PMLO, whose GUID is also the PRMB GUID; `PMLB.parent_event` == that EVTB.
- `EVTB.master_track` → MBUS. The event's tracks are the GBUSes whose Routable output == that MBUS.
  - [LOCAL] Its return tracks are the RBUSes whose Routable output == that MBUS, fed by SEFF sends on its tracks. S1 101 has 2 (the Echo returns of `sfx_bigGhast_moan` / `_scream`), and 102 has 3. S2 has none.
  - [LOCAL] The mixer bank (Master Bank) is the one with an MBUS that no event uses as its master track (the mixer master `bus:/`). Its snapshot entries all target objects inside it (S1 2,352/2,352: BEFF 1,717, GBUS 219, SEFF 312, RBUS 104; S2 691/691). Snapshots in other banks (S1 107; S2 201, 201 Music, 205) target Master Bank objects.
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

## Semantics (P = proven by checks or bytes, O = measured with the game's FMOD 1.06.02 (the SP3d oracle, `research/2026-10-10/sp3d/oracle/`), I = inferred)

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
  - 5, 6 and 7 are a spawned instrument's direction, elevation and distance (maps 0..1→±180, 0..1→±90 and a log 0..10000 scale); see "Event instruments, scatterers and modulators".
  - 9 is the start offset in ms (O: see "Property 9" below).
- **I – volume and pitch.** INST volume is dB and pitch is semitones (from values and MAPs).
- **O – automation.** A curve's y is in the property's UI units. It is interpolated there, then put through the MAP piecewise-linearly. `mus_autoChickenFarm` `track 1 vol` (0 → −42, 1 → 0.39) measures −10.60 dB and −10.94 dB for 1 → 0.75 → 0.5, against −10.60 / −10.93 predicted; interpolating in dB would give about −20 dB each.
- **O – curve shape.** A point's `shape` s bends the segment it starts: y = y0 + (y1 − y0)·(e^{k·s·t} − 1)/(e^{k·s} − 1), with k ≈ 7. s = 0 is linear. `AMB_templeHubInterior` `Location` fits k·s = 6.97 for s = 1.0 and −2.38 for s = −0.333, within 1% of the span over t = 0.2–0.9. `type` is always 0.
- **O – random modulators** (uniform, one draw per trigger):
  - **Volume:** [min, max] in dB. `Bush_Rustle_multi` −3..0 spreads 3.55 dB over 12 starts; a percent-of-span reading would give 1.56 dB.
  - **Pitch:** ±value % of the 48-semitone UI span. `Fol_chest_creak_open_RAND` ±4.1667 gives −1.8..+1.6 st over 12 starts, i.e. ±2 st.
  - Indices 5–7 follow pitch's rule by analogy [I].
- **Trigger delay** is in ms (values such as 50..2000 and 5000..20000); see below.
- **I – looping.** loop_count −1 = loop forever; there are 5 such cases in S1. All other looping is done with loop regions.
- **I – flags bit 0 is "cutoff" (stop when untriggered), not "loop".**
  - In S1, flags=1 only co-occurs with loop −1 (async loopers).
  - In S2, the 39 snapshot event-instruments have flags=1 and loop 0.
  - Salt names this field "Cutoff" (`InstrumentBodyChunk.cs` L14).
- **I – trimming at 0x3F.** There is no left-trim field. A timelocked waveform plays from offset 0 at box start and is cut at box end: 386 shorter boxes, 71 longer ones.
- **O – a timelocked waveform repeats to fill a longer box** (loop_count 0, no FSB loop chunk; 2026-10-23, `render_session.py`): `104 Common/Com SFX/SFX_Waterfall` (a 3.00 s `Waterfall_lp` on a 10.21 s box with a loop region) renders without a gap at a steady level (1 s windows within 0.4 dB over 15 s); `101 SFX/…/SFX_metal_move_1` repeats its 0.41 s sound 3.4 times over its 1.41 s box, then stops. 50 such placements in the S1 episode slices (ambience beds like `AMB_Wilderness_Forest_Param`, 61 s on a 91 s box; minecart rattles; the Ep104 maze waterfalls). Before 2026-10-23 `mcsm_audio` played them once with silence to the box end.

**Placement lists**
- **P (S1 only) – the two TLNB lists:**
  - List 1 is async: 722 multi, 118 scatterer, 63 event, 1 looping single.
  - List 2 is timelocked: 11,217 singles only.

**Event instruments, scatterers and modulators (O unless marked; `mcsm_audio` plays them)**
- **Inventory** (`packages/fmod_bank/tool/inventory.dart s1`, all 30 banks): event instruments 63 async + 221 playlist entries in 49 events (41 with parameter stubs, 13 events); scatterers 117 in 89 events; AHDSR on master volume 170 events (+1 on a scatterer's pitch, `amb_Wool`: see "Pitch AHDSR on a scatterer"); random modulators on master volume 6 / pitch 24, on effect parameters 60 (18 events: tremolos), on instrument properties 5/6/7 ~40 (scatter spawns) and 9 once (`SFX_Building_Explosions`: see "Property 9"); an initial seek position once (`108 AMB/05_arenaLavaRaceAction/SFX_ambience_lava_oneshot`, 3,300 ms on a timelocked single); trigger chance < 100 on 66 and delay on 81 instruments; parameter type 1 (auto distance) on 180 events and type 2 (cone angle) once — FMOD computes these from the event's and listener's 3D attributes (see "3D events"; `mcsm_audio` models distance, not the cone angle).
- **Event instrument:** the nested event plays into the instrument's output bus from the instrument's trigger, with the instrument's volume and pitch (and their random modulators) on top. Its parameter stubs start at their initial values; automation on the instrument's property `stubIndex` drives them. A nested event (`kind: nested`) has its own input bus with a zero output. An event instrument on a snapshot applies the snapshot instead (see "Snapshot instruments").
- **Scatterer:** spawns its playlist entry (S1: always one multi) at once when triggered, then after uniform intervals in **seconds** (`Pig_Idle_Multi_Close`, 2.8–4.6: 17 spawns in 60 s, 2.88–4.26 s apart; the first ~40 ms after the start). A region the cursor leaves and re-enters (a loop end one sample past it) re-triggers it (`SFX_Bat_Scatter` spawns at each 2.5 s loop pass). spawnCount 0 = no limit; at maxSpawnPolyphony live spawns a new spawn is skipped [I]. Spawned sounds play on when it stops [I].
- **Spawn position (properties 5, 6, 7) [I, fitted]:** 5 = direction (UI 0–1 → ±180°), 6 = elevation (±90°), 7 = distance (log map, base = INST `offset3dDistance`), each randomised by percent. In a 2D event the spawns are panned (oracle `SFX_Bat_Scatter`, 140 spawns over 300 s: balances spread evenly left to right, independent of level) and quieter: their levels form the source samples' two clusters ~15.5 dB below a centred mono sound. `mcsm_audio` pans by direction (folded from behind, linear in angle, constant power) at 0.5·min(1, 1/distance) with the distance's draw a percentage of the distance: mean level −41.4 vs the oracle's −41.7 dB, sd 5.7 vs 5.6. Drawing the distance over the UI span smears the clusters; a fixed 1/distance is 6 dB loud.
- **Trigger delay** is in ms, uniform in [min, max] (the portal emitter's 0–2000); **trigger chance** in %.
- **AHDSR** (MODU type 0): initial/peak/sustain in the property's UI units (volume: the fader map, so −42 = −80 dB), attack/hold/decay/release in **seconds**, linear in UI units. The release runs on a fading stop, then the event ends: `AMB_FieldNightLoop` (attack 1, release 1) and `AMB_templeHubInterior` (release 5.93: −21 dB halfway, as UI-linear predicts) match the oracle to ~1 dB per 50 ms.
- **Random modulators** on a property with a MAP add percent of the UI span to the UI position (pitch: ±4.1667 % → ±2 st); volume adds dB directly. Master-track and effect-parameter modulators are drawn once per start [I: by analogy].

**Playlists, quantization and tempo**
- **I – playlist modes.** play_mode is 2 on 838 of 840 multis and 0 on scatterers; selection_mode is always 1. FBP's names (`EPlaylistPlayMode.cs`: 2 = smart random) are not proven for 1.06.
- **O – quantization** {unit, multiplier}: the interval is multiplier × unit, unit 1 = bar and unit 2 = eighth note (FBP's names). S1 uses (2,4), (1,1), (1,2), (2,3), (2,2).
  - The oracle proves (2,4) = a half bar (2 beats in 4/4). `mus_autoChickenFarm` (137 bpm) with Stop Trigger set at timeline beats 16.37–20.02 jumps to its outro only on even beats (18, 20, 22).
  - **Lookahead:** a quantization point is taken only if the condition holds at least L before it, with L in (0.459 s, 0.502 s]. A trigger 1.147 beats ahead makes the point; one 1.049 beats ahead waits for the next. Measured at 137 bpm on streamed stems; whether L is time or beats is unproven.
- **Unproven – time signature.** It is two u32s (4, 4); only 4/4 occurs, so the field order is unproven.

## Polyphony (O: fmod.dll/fmodstudio.dll 1.06.02 with patched banks, 2026-10-18)

Measured with `research/2026-10-18/fmod-leftovers/render_poly.py` (starts several instances and logs each one's playback state) on copies of `101.bank` whose fields `packages/fmod_bank/tool/patch_bank.dart` changed (the rebuild is byte-exact, so only those fields differ). Implemented in `mcsm_audio` (`EventPlayer._admit`, `EventInstance._admit`, `_Scatter`) and the Rust mixer (`Core::admit`, `Inst::admit`, the scatterer branch), bit-identical.

- **Event (EVTB `max_polyphony`, `polyphony_limit_behavior`).** With max live instances, a new `start`:
  - **0** fails: the new instance reports STOPPED at once and never sounds (`Start` still returns OK).
  - **2** steals the oldest: the oldest instance plays on through the mix block the new one starts in and is cut at the next block boundary (the new start at block B, the old one silent from block B+1 after a fade of a few hundred samples). Measured on `Destr_Wood_LightDebris_01` patched to max 2, starts 0.2 s apart: #2 cuts #0, #3 cuts #1, by least squares over 100 ms windows (coefficients 1.000/0.000).
  - **1** keeps every instance PLAYING but silences the quietest (by `setVolume`: of volumes 1, 0.25, 0.5, 1 at max 2, the 0.25 and then the 0.5 one fell silent; a virtualise mode). **3** behaved as no limit. S1 uses neither with a limit.
  - S1: every event has 2147483647 (behaviour 1) except `101 AMB/09_env_townFairDestroyed/SFX_Building_Explosions` (max 4, behaviour 2). `mcsm_audio` cuts a stolen instance 1024 frames after the new start with its 64-frame declick [I: FMOD's own fade shape not modelled].
- **Instrument (INST `max_polyphony`, `polyphony_limit_behavior`) counts per event instance.** A limit of 2 (behaviours 0, 1 and 2) on `Destr_Wood_LightDebris_01`'s timelocked single and on `fS_source_multi_stone_Axel`'s async multi left four overlapping instances bit-identical to the unpatched bank. It can only act when one instance re-triggers the instrument (a loop re-entering an async placement, a parameter sheet re-entered, a scatterer's spawns); `mcsm_audio` applies it there with the event's rules (0 fails, 2 fades the oldest sound out over 64 frames) [I]. S1: playlist entries 32 (behaviour 0), `AMB_TempleHub` and five copies 1 (2, a timelocked single), stone footstep multis 10 (2); none re-trigger in Ep101.
- **Scatterer (SPIB `spawn_polyphony_limit_behavior`).** At `max_spawn_polyphony` live spawns a new spawn is **skipped (0)** or **stops the oldest spawn (2)**: `WLA_Crowd_Laugh_soft_disperse` patched to max 1 and a 1 s interval kept one channel playing to its end (0) or started a new channel each second while the old one ended within 2–3 blocks (2); the stolen spawn fades out over ~128 samples. `mcsm_audio` fades it over 64 frames from the new spawn's frame [I: linear]. S1 uses 2 on `108 AMB/04_arenaLavaRace/amb_lavarace_walla` (16) and `104 SFX/07_env_farlandsMaze/SFX_RockWaterfall` (8); every other scatterer 0.
- **Low-level channels.** GameApp.exe initializes Studio with 128 channels (`[0xdab9e8]` = 128, 0x7a6120; low-level flags 4) and never calls `setSoftwareChannels`, so 64 play for real and the quietest past 64 go virtual. Not modelled; `EventPlayer.peakChannels` counts them (the capture report prints it with `--mixer=dart`): treehouse D1 12, TownFairHall 1120–1150 s 18, Wilderness 1445–1475 s 16 (run 20261015-185315), far from 64, so virtualisation does not act there.

## Property 9: the start offset (O: fmod.dll/fmodstudio.dll 1.06.02 with patched banks, 2026-10-18)

Property 9 is an instrument's start offset in **ms** (map 0..1 → 0..10000 ms). Its base is the INST `initial_seek_position` (ms); a random modulator adds percent of the UI span to the UI position (as pitch's), clamped to the map's range. The sound starts that far in, **modulo the waveform's length** (a seek past the end wraps).

Measured on `SFX_Building_Explosions`' ricochet multi (`render_poly.py` with a marker event at t = 0 for alignment) with the other instruments' chance 0, the multi's volume and pitch modulators zeroed, every playlist weight but `Destr_Sweet_Rico_11` (65,536 frames) zeroed (PLST `entries[n].weight`), and the property 9 modulator fixed (min = max): +30, +45 and +60 started the take 12,927, 19,393 and 25,833 samples in (= 144,000, 216,000, 288,000 mod 65,536 to ±25); +5 and +20 matched 24,000 and 30,441 (= 96,000 mod 65,536); at +10 (48,000: the quiet tail) and +90 (432,000 mod 65,536 = 39,936) the take was barely or not heard in the window; −10 rendered identically to 0 (clamped). The two instances of each run agreed to a sample. Implemented in `mcsm_audio` (`EventInstance._startOffset`, `_seekFrames`; async and timelocked singles, a multi's offset carried to its entry) and the Rust mixer (`start_offset`, `seek_frames`), bit-identical.

## Pitch AHDSR on a scatterer (O: fmodstudio.dll 1.06.02 with patched banks, 2026-10-18)

The one S1 use is `103 AMB/06_env_theEndMansion/amb_Wool`'s scatterer (pitch 0.4, random pitch ±4, AHDSR initial −100 / peak 22.2 / sustain 51.1 %, attack 0.59 s, hold 1, decay 41.7, release 7.16, shapes −0.42/−0.30/−1.0; trigger chance 40.5 %, delay 180–940 ms; its region 0–2 s inside a 3.02 s loop). Measured with `render_poly.py --poslog` (every low-level channel's PCM position after each 1,024-frame update: a playback rate per block, so a pitch to 0.01 st) on copies of `103.bank` with the random modulators zeroed and the AHDSR's fields patched:
- **Levels** are percent of the pitch's UI span (48 st): constant −50 / −25 / +25 / +50 % played at −23.6 / −11.6 / +12.4 / +24.0 st with the instrument's 0.4 on top; the sum stays within the property's range (±24). Unpatched, the spawn sat at −24 (−47.6 clamped), rose at 99.6 st/s (58.67 st over 0.589 s) and held at +11.07.
- **Linear:** −50 → +50 % over 1.5 s rose at 31.9 st/s (32 predicted); an attack shape of −0.42 rendered identically to 0.
- **It moves the live spawns** as they play (the pitch is the scatterer's, under its sounds).
- **Release:** leaving the region (the cursor at 2.0 s) releases the level **to 0** (not to the initial level) over the release time, and the scatterer spawns on meanwhile: the wool's second spawn 3 s into the release played at +6.6 st falling 1.56 st/s (22.2 % → 0 over 7.16 s predicts +6.55, −1.49); a constant +25 % fell at 1.68 st/s.
- **The spawn clock runs at the pitch:** spawns 7.2–9.6 s apart came after 3.8–4.6 s at +11 to +12 st.
- Re-entering the region re-triggers it as any async instrument (subject to its trigger chance: the wool's passes were triggered, skipped, triggered), with a new envelope.
Implemented in `mcsm_audio` (`_Scatter._renderEnv`, `_Voice.bend`) and the Rust mixer (`render_scatter_env`, `ScatEnv`), bit-identical; our render of the unpatched event holds −24 then rises at 98.6 st/s to +11.1 and releases at −1.56 st/s.

## Snapshot instruments (O: fmodstudio.dll 1.06.02, 2026-10-18)

An event instrument whose event is a snapshot (S1: `107`'s `SnapshotEvent_InVR` / `OutOfVR`, each an async looping cutoff instrument on `snapshot:/107 Snapshots/InVR` / `OutOfVR`, intensity 100, a stub on the snapshot's own Distance parameter) applies that snapshot to the mixer while it plays, at its snapshot intensity (percent) times the snapshot's own intensity curve. Its stubs start at their initial values and follow their automation; the snapshot's automatic parameters come from the event's 3D position (InVR's Distance [99, 100], curve 99 → 1, 100 → 0: full within 99 m). It stops when the instrument is cut or its event ends. InVR's entries put `bus:/Ambience` and a bus under it at −80 dB: `WLA_HallCrowd_coMP_clapping_lp` (on `bus:/Ambience/101 AMB/101 Walla`) rendered −36.1 dB alone, and with `SnapshotEvent_InVR` started at the same time −44.8 dB against −45.0 dB for `SnapshotEvent_InVR` alone (the crowd gone). `OutOfVR` has no entries. Implemented in `mcsm_audio` (`_SnapshotSound`, `SnapshotInstance.scale`/`setParameterGuid`/`setAuto`, `MixerGraph.startSnapshotDef`) and the Rust mixer (`Body::Snapshot`, `SnapOp`, two prebuilt snapshot instances per instrument), bit-identical.

## Runtime DSP and mixer semantics (O: the SP3d oracle)

Measured by playing our own synthetic signals through the game's `fmod.dll` 1.06.02 built-in DSPs (`research/2026-10-10/sp3d/oracle/render_dsp.py`), and whole events through `fmodstudio.dll`. The renders stay off-repo. Implemented in `packages/mcsm_audio` (`lib/src/mixer/`).

| DSP | Rule | Match |
|---|---|---|
| 3 lowpass (cutoff, resonance) | Two RBJ low-pass biquads with the 4th-order Butterworth Qs (0.541, 1.307), each × resonance; −3.01 dB at the cutoff. Bypassed at cutoff 22000. | exact (16-bit) |
| 28 three-EQ (low/mid/high dB, crossovers, slope) | Slope 1 = Linkwitz-Riley 24 dB/oct in parallel: low = LR4 low-pass at f1, mid = LR4 high-pass f1 then low-pass f2, high = LR4 high-pass f2, summed with their gains. No allpass compensation, so flat gains ripple 0.11 dB. Slopes 0/2 are 12/48 dB/oct. | exact |
| 27 pan, 2D (stereo position) | Mono input: L = cos θ, R = sin θ, θ = (p+100)/200·π/2. Stereo input: L·√2 cos θ, R·√2 sin θ, no cross-feed (unity at the centre). | exact |
| 27 pan, 3D (surround mode, 3D pan blend 1) | See "3D events" below. | 0.0004 over 165 Studio positions |
| 11 limiter (release, ceiling, maximizer, mode) | No lookahead. The gain drops at once to ceiling/\|x\|, then recovers by e^(1/(release·fs)) per sample (8.686 dB per release time). A new limiter starts at the ceiling's gain. Mode 0 limits each channel alone. | exact |
| 18 compressor (threshold, ratio, attack, release, make-up, sidechain blob) | The detector is Σ channels x² through a one-pole attack/release follower; GR = (1 − 1/ratio)·(10·log10 env − threshold). Stereo L = R reads +3 dB over one channel. 1.06 has no LINKED parameter. The sidechain blob's first int enables an external key. | static ±0.05 dB; transients ~0.6 dB (time constants fit at attack/2, release/2, plus 2 ms gain smoothing) |
| 19 SFX reverb (13 I3DL2 parameters) | The wet input is L + R. Early reflections start at EarlyDelay as a diffused burst that builds over 30 ms, holds ~60 ms, then falls ~5 dB / 10 ms whatever the decay time. The late tail starts at Early + Late delay and decays at DecayTime (scaled by HF ratio at the HF reference). The early/late mix is constant-power; each part carries +4.5 dB per channel for an impulse in both channels, independent of the decay time. HighCut is a gentle one-pole. | statistical (onsets, energy ±1.1 dB, 50 ms envelope ±2 dB) |
| 5 highpass (cutoff, resonance) | One RBJ high-pass biquad, Q = resonance. No bypass. | exact (16-bit) |
| 6 echo (delay ms, feedback %, dry dB, wet dB) | out = dry·x + wet·line; line[n] = x[n−D] + feedback·line[n−D], D = delay·48 samples exactly (460 ms → 22,080). dB −80 = off. Each channel alone. | exact (16-bit) |
| 8 flange (mix %, depth, rate Hz) | out = (1−mix)·x + mix·x[n−d], linear interpolation; d = 480·(1 − cos 2πφ) samples (0–20 ms), φ a **float32** phase from 0 at the DSP's start, += f32(rate/48000) per sample, wrapped at 1 (the float32 rounding drifts the LFO; a float64 phase misses by up to 40 samples after 10 s). **Depth changes nothing** in 1.06.02 (depth 1, 0.4, 0.05 render bit-identically). | delay to 0.1 sample over 10 s; −49 dB rms on a 1 kHz tone (the oracle's two impulse taps occasionally sum a few % over linear interpolation) |
| 9 distortion (level), also Studio's "FMOD Distortion" plugin | y = (1+k)·x/(1+k·\|x\|), k = 2·level/(1−level) | exact (16-bit) |
| 12 parameq (centre Hz, bandwidth, gain dB) | One RBJ peaking biquad with **A = 10^(gain/20)** (the centre moves by twice the gain: +6 → +12 dB) and **Q = 1/bandwidth**. | exact (16-bit) |
| 22 tremolo (Studio "FMOD Tremolo" = the built-in) | gain = 1 − depth + depth·lfo; the LFO starts its rise at phase 0. Duty d ≥ 0.5 is a trapezoid: rise over (1−d) of the period, hold for (2d−1), fall over (1−d). Spread puts L ahead and R behind by spread/4 of the period. | exact on the measured trace |

**14 chorus** (5 S1 uses, episodes 104 and 107; mix/rate/depth 83/0.07/70, 100/0.07/88.5, 70.5/4.6/67.5) is transcribed from fmod.dll (P: disassembly; description 0x10192e30, create 0x1005b1c0 → 0x1005af50, reset 0x1005ae90 → 0x1005a6f0, read 0x1005aeb0 → 0x1005a860, setparameter 0x1005aee0: 0 mix → +0x818c, 1 rate → +0x8190, 2 depth → +0x8188; defaults 100 / 0.8 / 3 (O)):
- **Create:** an 8,192-entry quarter-**cosine** table, T[i] = cosf(f32(i·f32(π/2))·2⁻¹³) (the CRT's SSE2 cosf at 0x101108fa; its small-argument path returns 1 − x²); a delay line of (trunc(rate·120)/1000 / block + 1)·block frames (6,144 at 48 kHz, 1,024-frame blocks) of **int16** per channel; tap phase offsets 0, 0.25, 0.5.
- **Reset** (at create and when the effect starts, after its stored parameters are set: O, the first impulse already sits at the full delay): phase 0, write position 0, line zeroed; dry = 200/(mix + 200); tap weights w0 = clamp(2·mix, 0, 100)·0.01·dry, w1 = clamp(4·mix − 200, 0, 100)·0.01·dry, w2 = clamp(4·mix − 300, 0, 100)·0.01·dry; D = rate_hz·depth·depth·1e-4·1e-3·100 (48,000·depth²·1e-5 samples: 300 at depth 25, 1,200 at 50, 4,800 at 100); the live D = D; phase step = rate/48000. All float32 (SSE).
- **Read** (per block): a changed mix, rate or depth recomputes the weights and step, and a changed depth only the target D. The whole block is written to the line first as trunc(x·16384) (wrapping 16 bits). Per frame: the live D moves 1/32 sample toward the target (or takes it within 1/32); channel c (of the input's 1 or 2; taps cycle per channel) reads the LFO v = ±T[…] at quadrant (trunc(32768·(offset_c + phase)) & 0x7fff) >> 13 (a full cosine over phase 0..1), the read position R = ((v + 1)·0.5·D − D) + block start + frame on the x87 at 53 bits, then rounded to float32 and wrapped into the line; out = ((s0/16384·(1 − frac) + s1/16384·frac)·w_c) + x·dry with s0, s1 the int16 samples at trunc(R) and trunc(R + 1). After the channels the phase steps (wrapping above 1); after the block the write position advances (wrapping at the line's end).
- So the left channel gets the tap that swings 0 → D, the right one a quarter period ahead and only above mix 50, a mono input only tap 0.
- **Match** (`render_dsp.py` vs `tool/render_dsp.dart`, 4 s of stereo noise at mix/rate/depth 83/0.07/70, 100/0.07/88.5, 70.5/4.6/67.5, 30/1/25, mono noise, impulse trains at defaults and at 100/0/50): every sample within 16-bit rounding (max 1.5e-5). Implemented in `mcsm_audio` (`Chorus`) and the Rust mixer (`chorus.rs`), bit-identical.

**Event lifetime [O]:** an event plays on after its timeline and sounds end while its tracks' effects ring out: the Echo return of `sfx_bigGhast_moan` repeats for 4 s after its sound in the oracle; `mcsm_audio` ends an event once every strip's last 64 frames are silent and no delay line holds sound.

**Mixer**
- A bus's `inputChannelLayout` (2 mono, 3 stereo) sets its format. A mono signal into a stereo bus upmixes at 0.7071 per side; the voice chain confirms this.
- Event outputs and sends land on Master Bank buses by path.
- **The EventInstance volume is the master track's fader** [O, 2026-10-23, `render_session.py`]: it scales what comes after the fader, post-fader sends included, and not pre-fader sends or a track's own sends. `SFX_Waterfall` (post-fader master send to `bus:/Reverb` at −6 dB) at volume 0.04 renders 28.0 dB under volume 1 in total, every second; `SFX_batSquak_Multi` (pre-fader master send) only 7 dB under; `101 AMB/…/AMB_town_FairStart` (a track send to `bus:/Reverb`) about 24 dB under (ours 24.3–24.9). `mcsm_audio` applied the volume after the master track and the input bus, so a quiet emitter's reverb kept its full level (the Ep104 maze waterfall's reverb at −27 dB RMS, as loud as the rest of the mix, run 20261023-230126). The master's random volume and AHDSR go with it; the stop declick stays on the event's output.
- **Snapshots:** entries on volume-type targets (bus volume, send level) interpolate in linear gain by the snapshot's intensity. So do dB effect parameters: three-EQ gains measure −6.0 / −7.24 dB on the high band at Intensity 50 / 56.7 of `SFX Mix EQ High` (−78 dB entry; `super_wither_lp_1`, 12–20 kHz) [O]; by the same rule the limiter ceiling/maximizer, compressor threshold/make-up and SFX reverb low-shelf/wet/dry levels [I]. Other parameters interpolate linearly [I]. A snapshot without automation on its intensity property ignores its `Intensity` parameter: `jesseTreehouse` renders bit-identically at 30 and 100 in FMOD and in `mcsm_audio` [O]. The intensity property (index 3) is a curve on its `Intensity` parameter (0..100), times the snapshot's own intensity %. Only non-treehouse snapshots carry an AHDSR on it (1 ms).

**Whole events against `mcsm_audio`**

| Event | Level | 50 ms envelope r |
|---|---|---|
| `mus_autoChickenFarm` (3 stem levels) | +0.00 dB | 1.000 |
| Common rain under `SFX Mix Vol` (3 intensities) | +0.00 dB | 1.000 |
| `AMB_templeHubInterior` (tremolo) | +0.3 dB | ≥ 0.97 |
| A voice line via `Character 2D` | +0.00 dB | 1.000 |

The sword multi's random takes match as distributions over 12 starts.

## 3D events (O: the oracle with `research/2026-10-10/sp3d/oracle/render_3d.py` and `render_pan.py`; fmod.dll 1.06.02 traced)

Implemented in `packages/mcsm_audio` (`lib/src/mixer/spatial.dart`, `Pan`, `EventInstance.setSpatial`) and the Rust mixer (`src/spatial.rs`). How Telltale feeds the positions is in `audio.md` ("3D").

- **Which events.** `EventDescription::is3D` is true for nearly every S1 event (even `sfx_sword_swing_swish_wood`, whose master panner is 2D), so it says nothing; what makes position audible is an automatic parameter or a 3D panner. Ep101's banks: 47 events with an auto-distance parameter (no other automatic type), 2 of them with a 3D panner too (`sfx_smolder_burn_costume_lp`, mono master, linear 3–18 m; `sfx_chicken_cluck_idle`, stereo master, linear-squared 3–15 m). All of S1: 180 auto-distance, 1 cone angle, ~35 3D panners (rolloffs 0/1/4, extent modes auto and user).
- **Auto distance:** the parameter is the distance between the event and the listener, clamped to its range, applied at once (`sfx_TempleInt_Torch_lp`, [0, 10]: 0.5, 1, 2, 3, 5, 8, then 10 for 11–30 m). Its automation curves do the rest (the temple torches: +10 dB within 5 m, 0 dB at 8.65, −42 at 10).
- **The relative position.** FMOD Studio puts the event in the listener's frame with x along forward × up (as a right-handed cross product): with the listener at the origin facing +z, up +y, a source at +x plays **left**; a listener facing +x hears +z on the right. Direction = atan2(x, z) in degrees, distance = the vector's length. The event's own forward/up don't matter for a mono source (zero vectors are accepted: GameApp.exe sends them). A source exactly above or below keeps its previous direction (0x100ed5c0 skips atan2 when x = z = 0).
- **PAN DSP 3D parameters** (FMOD_DSP_PAN, state offsets traced): 11 rolloff, 12/13 min/max distance, 14 extent mode, 15 sound size, 16 min extent, 17 3D pan blend; 3D panning happens only in surround mode (0 = 2) with blend > 0 (0x100ec740). Blend 1 replaces the 2D pan; S1 uses blends 0 and 1 only.
- **Rolloff** (0x100fb120; the system rolloff scale stays 1): 1 inside the min distance; 0 linear-squared ((max − d)/(max − min))²; 1 linear (max − d)/(max − min); both 0 from the max on; 2 inverse min/min(d, max); 3 inverse-tapered min(linear², inverse); 4 custom = 1.
- **Extent** (0x100eda40), in degrees: auto (mode 0) uses a sound size s = 2 × min distance, user (1) the sound size, at least the min extent; extent = 360 / (1 + 4d²/s²) while s > 0 and 5s > d, else 0. Off (2): 0. So a source inside its min distance spreads around the listener and narrows to a point far off (smolder: 324° at 1 m, 180° at 3, 72° at 6, 21° at 12).
- **Mono source on stereo speakers:** s = sin(direction)·sinc(extent/2) (the mean lateral position over the arc), L = (√(2 − s²) − s)/2, R = (√(2 − s²) + s)/2, times the attenuation (constant power; a point source ahead or behind is centred at 0.7071, as the 2D pan). Exact to 0.001° over 42 low-level cases (extent 0–270°, direction 0–150°) and 0.0004 in gain over 165 Studio positions (0.25–15 m × 0–180°).
- **Stereo source** (0x100fcea0, distributed): each input channel fills half the extent; with rel = wrap(rotation − direction), the left channel is one arc at direction + (rel − 90)·k (k = extent/360) when rel ≥ 0, else two arcs (weights (rel+180)/180 and −rel/180) joined at unit power; the right channel mirrors it. The rotation is the event's forward azimuth in the listener frame: Telltale's zero forward never sets it, so it stays 0 and a stereo image keeps its left on the listener's left wherever the source is. Within 0.001 of 24 low-level cases and of the Studio chicken at 1–14 m.
- **Event cone angle (parameter type 2)** is the angle between the event's forward and its direction to the listener, in degrees, clamped to the parameter's range. GameApp.exe's zero forward counts as FMOD's default +z: `SFX_furnaceFire_3D` (`103`, the one S1 user) reads 180 for the event 3 m along +z of a listener at the origin, 90 at +x or +y, 0 at −z, 135 at (−2, 0, 2), 149.50 at (5, 1, 7) from (1, 0, 0), the same with a unit forward (`render_3d.py --banks=…`). The bridge computes it from the world positions it sends (`SetSpatial`'s third value).
- **Not modelled:** doppler (S1's events have doppler scale 0 and Telltale sends no velocity), 3D blends between 0 and 1, stereo mode 1 (discrete) in 3D (the 3D path always passes mode 0).

## S2 specifics [LOCAL; packages/fmod_bank sweep, 2026-10-10]

- **All 14 S2 banks** (FileVersion 0x58) decode with the 0x58 gates above and rebuild byte-exact. Every TRTL is empty (size 0, the 0x44 "skip unused" form); there are no SCEF or VCA chunks.
- **Trigger conditions [I]:** a parameter's legacy boxes (PMLB) can list an instrument that also sits on the event's timeline, with `INST.timeline` = that timeline. This happens twice, both in `201 Music` (`MUS_Beacontown_126_C (Nell)`, "Distance" [0, 35], boxes [0, 30) and [0, 25)). They read as "play while the parameter is in range" conditions on the timeline placement. S1 never does this: all 472 of its parameter-box instruments have `INST.timeline` = zero.
- **What S2's events use that S1's don't** [LOCAL 2026-11-02, `packages/fmod_bank/tool/inventory.dart s2`, output in `data/evidence/s2survey/fmod_inventory_s2.txt`]:
  - built-in DSP types 33 (channelmix in 1.09's FMOD_DSP_TYPE) on 6 Master Bank mixer buses (Ambience, Music Score, SFX Episode …);
  - DSP 35 (objectpan) on 7 Ep205 crowd-walla events;
  - DSP 36 (multiband EQ) on 15 events (e.g. `201/310_seaTempleExterior/SFX/sfx_temple_door_shut_1`);
  - **timelocked multi instruments**: 197 uses in 150 events, e.g. `201/110_beaconTown/SFX/sfx_slime_bounce_1`.
  - The runtime is FMOD 1.9.4 build 86084 (fmod64/fmodstudio64 version resources).
- **Empty single instruments:** 168 WAIBs (156 in `Common.bank`) have the zero waveform GUID. In every S2 bank every WAV is referenced and WAV count == FSB5 samples, so these instruments carry no audio.

## Implementation

`packages/fmod_bank/lib/src/model/`:
- `schema.dart`: the field-layout language plus the exact reader and writer;
- `chunks.dart`: these layouts as data;
- `bank_model.dart`: the strict tree and the byte-exact rebuild;
- `events.dart`: the resolver.

The resolver's `events.json` (one per converted bank):
- `events[]`: each has `masterTrack`, `tracks` (GBUS), `returns` (RBUS) and `inputBus`, plus parameters, timeline and instruments. A snapshot event also has `snapshot` {`priority`, `entries` [{`id`, `target`, `propertyIndex`, `value`}], `blending`, `resolutionMethod`, `intensity`, `properties`}.
- `mixer`: `buses` (every GBUS/RBUS/MBUS that isn't an event's master track, track or return), `vcas` [{`guid`, `strips`, `volume`, `pitch`}] and `sidechains` [{`guid`, `active`, `targets`}].
- A bus is {`guid`, `kind`, `output`, `outputPath`, `volume`, `pitch`, `effects`, `sends` [{`returnBus`, `returnPath`, `level`}], `properties`}.
- An effect is `builtin` (`dspType`), `plugin` (`plugin`, `name`), `send` or `sidechain`, with `bypass`, `prefader`, `properties` (automation/modulation) and `parameters` [{`type`, `value`}]. A type-3 parameter carries `data` (hex) instead of `value`.

Report: `docs/reports/2026-10-10-sp2g-bank-events.md`.

## Still unknown

PROP.method (0/1/2/4); property 5/6/7's exact law (fitted above); whether a scatterer's spawn clock runs at its pitch when it has no pitch envelope (only measured with one; `mcsm_audio` keeps those unpitched) and whether a scatterer's random pitch modulator is drawn per trigger or per spawn (`mcsm_audio` draws per spawn); the decay and release shapes of an AHDSR (the attack shape is ignored); a snapshot instrument's snapshot AHDSR; TRNB.flags and its legacy bool; TRTL content (always empty in S1); EVTB legacy u8 and scheduling_mode; SPIB legacy floats and interval units; the TLNB legacy u32 list; SNAB id/blend/resolution fields; the `{guid}` in FSB sample names; and envelope/LFO modulator layouts. (Channel-layout codes 2/3 and the runtime algorithms the treehouse uses are now known: see the runtime sections above.)
