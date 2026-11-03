# FMOD Studio 1.x bank metadata

The metadata in a bank's `RIFF FEV ` chunk: events, timelines, instruments, parameters, automation, transitions, buses, effects and snapshots, as S1 (FileVersion 0x3F) and S2 (0x58) store them.
The container, strings bank and FSB5 samples are in [audio.md](audio.md); how FMOD 1.06 plays this model is in [fmod-runtime.md](fmod-runtime.md).

## Sources

- All 30 S1 banks (FileVersion 0x3F) decode exactly with every field accounted for: 321,494 chunks, 0 failures. [LOCAL research/2026-10-10/audio/fev_events.py]
- With version gates the same parser decodes S2 (0x58) `204.bank` and `Master Bank.bank`. [LOCAL research/2026-10-10/audio/fev_events.py]
- Field layouts and version gates follow FModBankParser, re-proven on our bytes. [SRC FModBankParser]
- One field name comes from Salt. [SRC Salt]
- Where our bytes disagree with FModBankParser the bytes win; the three cases are marked below (snapshot entry order, curve X type, legacy parameter boxes). [LOCAL]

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

### Collections [LOCAL]

- Every `LIST xxxS` is `[LCNT u32 n]` followed by n items; an empty collection has no LCNT.
- `LIST PRPS` (a property owner) is `[LCNT, PROP*]` or empty.
- RIFF odd sizes are padded with one 0x00 byte, always zero.
  That pad byte is what FModBankParser's resync-on-zero hack skips. [SRC FModBankParser]

### Primitives [LOCAL]

- **X16 count:** a u16 `v`; if `v & 0x8000`, the value is `(v & 0x7FFF) | (u16 << 15)`.
- **String:** an X16 length, then UTF-8 bytes, with no NUL.
- **Fixed list:** X16 `(n<<1)|1`, then (only if n > 0) a u16 element size, then the elements.
  Each element consumes exactly the element size.
- **Versioned list:** X16 `(n<<1)|0`, then per element a u16 size and the element.
- **Sized struct:** a u16 size followed by a struct of exactly that many bytes.
- **GUID:** 16 bytes, Windows layout.
- **Ordering:** every table is sorted by GUID bytes.

## Record layouts at 0x3F [LOCAL] [SRC FModBankParser]

Gate notation: `<0xNN` means the field exists only below NN, so it is present at 0x3F and removed later; `≥0xNN` means it was added at NN.
Everything listed is byte-exact on all S1 banks.

### Event and timeline

**EVTB** (event, at least 107 bytes)
- GUID guid
- GUID snapshot (→ SNAB, or zero)
- GUID timeline (→ TLNB)
- GUID input_bus (→ IBUS; zero for snapshots)
- GUID master_track (→ MBUS)
- i32 max_polyphony (2147483647 = no limit; see [fmod-runtime.md](fmod-runtime.md) "Polyphony")
- i32 priority
- u8 legacy (always 0; FModBankParser overwrites it)
- i32 scheduling_mode
- fixed list<GUID> parameter_layouts (→ PMLO)
- versioned list<{string name, f32}> user floats (e.g. `IgnorePlayerOrigin` = 1)
- versioned list<{string, string}> user strings
- f32 doppler_scale (≥0x30)
- i32 polyphony_limit_behavior (≥0x34)

The dummy list after the layouts exists only below 0x3C, so it is absent at 0x3F.
Added after 0x3F: cooldown 0x4E, flags 0x61, tracks 0x6B, parameter IDs 0x76, event-triggered instruments 0x83, min/max distance 0x89.

**TLNB** (timeline)
- GUID guid
- GUID parent_event (<0x6D; equals the owning EVTB)
- fixed list<TriggerBox 24> async instruments
- fixed list<TriggerBox 24> timelocked instruments
- fixed list<u32> legacy (<0x84; FModBankParser's LegacyUIntArray, later replaced by sustain points)
- versioned list<{GUID, u32 position, string name}> named markers (length ≥0x79)
- fixed list<{GUID, u32 a, u32 b, u32 position, f32 bpm} 32> tempo markers

**TriggerBox** = {GUID instrument, u32 start, u32 length}, in timeline samples at 48 kHz (see [fmod-runtime.md](fmod-runtime.md) "Timing and units").

**CTRO** = fixed list<GUID> of the controllers whose input is this timeline or parameter.

**TRNB** (transition, 81 bytes)
- GUID guid
- GUID destination (→ a named marker of the same timeline)
- u32 start, u32 end
- condition {GUID parameter, f32 min, f32 max} (inline below 0x43; a list from 0x43 to 0x81)
- quantization {u32 unit, i32 multiplier}
- f32 chance %
- u32 flags
- u8 legacy bool (≥0x38, <0x7F)

**TRTL** (38 bytes)
- u32 length
- fixed list<{GUID, GUID}> (FModBankParser's FadeOverrides)
- fixed list<TriggerBox> timelocked
- fixed list<TriggerBox> triggered
- u32 lead_in, u32 lead_out (≥0x3E)
- fixed list<{GUID bus, GUID curve}> ×2
- GUID curve_mapping

All 10,899 S1 TRTLs are empty or zero, so this layout is consumed exactly but never carries content.

### Parameters, automation and modulation

**PMLB** (parameter layout)
- GUID guid (== the parameter GUID)
- GUID parameter
- GUID parent_event (<0x6D)
- fixed list<{GUID instrument, f32 start, f32 length} 24> parameter-sheet instruments (the legacy form below 0x6A, in parameter units)

FModBankParser reads these boxes and then zeroes them; our bytes need them (the voice instruments sit there). [SRC FModBankParser] [LOCAL]

**PRMB** (parameter)
- GUID
- u8 (0) (<0x70)
- u32 type: 0 game-controlled, 1 auto distance, 2 cone angle (FModBankParser's enum)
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

The point's x is an f32 parameter value, or a u32 sample position when the controller's input is a timeline; FModBankParser reads it as a float. [LOCAL]

**MAP** = GUID, then fixed list<{f32 x, f32 y}>: the mapping from UI value to property units.

**PROP** = u32 index, u16 method, u16 type (1 = volume-type), GUID mapping (→ MAP or zero), fixed list<GUID> controllers (→ CTRL), fixed list<GUID> modulators (→ MODU).

**MODU** = GUID, GUID owner, i32 property_index, i32 type, then a u16 size (<0x55) followed by the body:
- random (type 1): {f32 min, f32 max}
- AHDSR (type 0): 10 × f32
- envelope and LFO bodies follow FModBankParser but never occur in S1.

S1 has 1,009 random modulators and 1 AHDSR modulator record. [LOCAL]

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
- **WAIB** (36): GUID, u32 loading_mode (<0x46; 0 in memory, 2 stream), GUID waveform (→ WAV).
- **MUIB** (16): GUID only.
- **PLST:** i32 play_mode, i32 selection_mode, fixed list<{GUID instrument, f32 weight} 20>.
- **SPIB** (44): GUID, i32 max_spawn_polyphony, i32 spawn_count, f32 ×2 spawn interval, f32 ×2 legacy (<0x68), i32 spawn_polyphony_behavior (≥0x39).
- **PRIB:** GUID, string name.
  All 468 S1 programmer instruments are named "Language Resource". [LOCAL]
- **EVIB:** GUID, GUID event (→ EVTB in the same bank), f32 snapshot_intensity, fixed list<{u32 stub_index, GUID parameter, f32 initial} 24>.

**WAV** (26 bytes) = GUID, u16 size 8, i32 SND index, i32 FSB subsound index.

### Buses, effects and mixer

- **IBSB / GBSB / RBSB** (42) = GUID + Routable.
- **MBSB** (16) = GUID only; Routable is added at 0x49.
- **BUS** = u8 flags, u32 input_layout, fixed list<GUID> pre-fader effects, fixed list<GUID> post-fader effects, MixerStrip {u16 8, f32 volume, f32 pitch}.
  - input_layout is an FMOD_SPEAKERMODE: 2 mono, 3 stereo. [LOCAL]
  - In Common and 101, 1,165 events with only mono waveforms have a mono master track and 644 stereo ones a stereo master; 230 mono-only events (and `event:/Langs/Character 2D`) have a stereo master. [LOCAL]
  - Master Bank has 85 stereo and 2 mono buses. [LOCAL]
- **BEFB** (25) = GUID, u32 layout, u32 dsp_type, u8 bypass.
- **PEFB** = GUID, u32 layout, string plugin, string name, u8 bypass.
- **SEFB** (41) = GUID, u32 layout, GUID return, f32 level, u8 bypass.
- **PMEF** = i32 n, then n × {i32 type, value}.
  The types are `FMOD_DSP_PARAMETER_TYPE`: an f32 for type 0 (FLOAT), an i32 for type 1 (INT), a u8 for type 2 (BOOL), and X16 + bytes for type 3 (DATA).
  - Read as i32, every S1 type-1 value is in {0, 1, 2, 3, 4, 255, 4095} (about 64.7k values; S2 about 38.4k). [LOCAL]
  - Type 1 sits only at PAN (dsp 27) indices {0, 6, 9, 11, 14, 18, 20} and THREE_EQ (dsp 28) index 5: FMOD's INT parameters (pan, stereo, extent and surround modes, speakers, rolloff, LFE upmix; the EQ crossover slope). [LOCAL]
  - Read as f32 these values are denormals. [LOCAL]
- **SCEF** = GUID, u8 active, fixed list<GUID>.
  In S1 Master Bank the targets are compressor BEFFs (dsp 18), whose last PMEF parameter is the type-3 sidechain blob (`01000000` / `00000000`). [LOCAL]
- **VCA** = GUID, fixed list<GUID> strips, MixerStrip.
- **SNAB** = GUID, i32 priority, fixed list<{u32 id, GUID target, u32 property_index, f32 value} 28>, u8, u32, f32.
  The entry's GUID is at offset 4, after the id: only then do the targets resolve (to BEFF, SEFF, GBUS or RBUS, with property indices 0 and 1000+). [LOCAL]
  FModBankParser reads the GUID first, which does not resolve. [SRC FModBankParser]

### SNDH

SNDH = fixed list<{u32 absolute FSB offset, u32 size}>.
In S1 there is always exactly one SND. [LOCAL]

## Relationships [LOCAL]

All 41 cross-checks below pass on all 30 S1 banks.

### Event wiring

- `EVTB.timeline` → TLNB, and `TLNB.parent_event` == that EVTB.
- `EVTB.parameter_layouts[]` → PMLO, whose GUID is also the PRMB GUID; `PMLB.parent_event` == that EVTB.
- `EVTB.master_track` → MBUS.
  The event's tracks are the GBUSes whose Routable output == that MBUS.
  - Its return tracks are the RBUSes whose Routable output == that MBUS, fed by SEFF sends on its tracks.
    S1 101 has 2 (the Echo returns of `sfx_bigGhast_moan` / `_scream`), and 102 has 3; S2 has none.
  - The mixer bank (Master Bank) is the one with an MBUS that no event uses as its master track (the mixer master `bus:/`).
    Its snapshot entries all target objects inside it (S1 2,352/2,352: BEFF 1,717, GBUS 219, SEFF 312, RBUS 104; S2 691/691).
    Snapshots in other banks (S1 107; S2 201, 201 Music, 205) target Master Bank objects.
- `EVTB.input_bus` → IBUS, whose Routable output is a mixer bus in Master Bank (e.g. `bus:/SFX/101 SFX/101 Foley`).
- `EVTB.snapshot` → SNAB.

### Instrument wiring

- TLNB lists, PMLB boxes and PLST entries all reference instruments by GUID, and each instrument is referenced exactly once (17,227/17,227).
- `INST.timeline` == the placing TLNB, or zero.
- `INST.Routable.output` → a track or master track of the same event.
- `WAIB.waveform` → WAV → (SND index, subsound index) → FSB5 sample.
- `EVIB.event` → an EVTB in the same bank: 224 nested, 49 named events, 2 snapshots (107's InVR/OutOfVR).
- EVIB stub parameters → the nested event's PRMB.
  `stub_index` is used as the PROP/CTRL property index on the EVIT, so automation drives the nested event's parameter.

### Automation and modulation

- `PRPS(owner).PROP.controllers` → CTRL, with `CTRL.property_owner` == owner, `CTRL.property_index` == PROP.index, and a CURV sharing the CTRL GUID.
- `PROP.modulators` → MODU, with `MODU.owner` == owner.

### Transitions

- `TRNB.destination` → a named marker.
- **Loop region:** `TRNB.guid` == destination == an unnamed marker at the loop start, and TRNB start == end == loop end.
- **Transition region:** start < end, with a parameter condition, quantization and a destination marker.
- **Transition marker:** start == end, legacy bool = 1.

## S2 (0x58) differences [LOCAL]

Byte-exact on S2 `204.bank` and S2 `Master Bank.bank`:
- BNKI gains an i32 top-level event count and an i32 export flags field (32 bytes).
- EVTB gains an f32 trigger cooldown.
- INST gains u32 left trim, f32 seek % and f32 autopitch-at-minimum (123 bytes).
- WAIB loses loading mode; WAV's sized block grows to 12 bytes (u32 loading mode).
- MBSB gains Routable.
- BUS gains 2 × i32 polyphony fields.
- TRNB's condition becomes a list (at most 1 entry seen).
- TRTL can be size 0 (the 0x44 skip-unused form).
- PRMB gains an f32 seek-down and a u8.
- MODS holds `LIST MODU{MODB, PRPS}`.
  MODB = u16 header size (44), then {GUID, owner, i32 property, i32 type, i32 property type}, then the body (Random = f32 amount).
  The header size excludes the body.
- SPIB gains an f32 spawn rate.
- An empty `LIST LWVS` appears.
- Semantic differences:
  - multi instruments can sit on the timelocked list;
  - timelocked singles use loop_count −1 with flags 0;
  - the event-instrument PROP method is 3.

## S2 specifics [LOCAL]

- All 14 S2 banks (FileVersion 0x58) decode with the 0x58 gates and rebuild byte-exact.
  Every TRTL is empty (size 0, the 0x44 skip-unused form); there are no SCEF or VCA chunks.
- The runtime is FMOD 1.9.4 build 86084 (the fmod64/fmodstudio64 version resources).
- **Trigger conditions [INF]:** a parameter's legacy boxes (PMLB) can list an instrument that also sits on the event's timeline, with `INST.timeline` = that timeline.
  This happens twice, both in `201 Music` (`MUS_Beacontown_126_C (Nell)`, "Distance" [0, 35], boxes [0, 30) and [0, 25)).
  They read as play-while-the-parameter-is-in-range conditions on the timeline placement.
  S1 never does this: all 472 of its parameter-box instruments have `INST.timeline` = zero. [LOCAL]
- **What S2's events use that S1's don't** [LOCAL fmod_bank inventory tool]; how 1.09 plays them is in [fmod-runtime.md](fmod-runtime.md) "FMOD 1.09 (S2)":
  - 5.1 strips (input layout 6): 22 of the 27 Master Bank buses, 60 event tracks, 34 master tracks and 704 input buses; 2 tracks are quad (layout 4);
  - 760 surround panners with a 5.1 target (PAN mode 2, parameter 20 = 6) and 1 with a 3D blend;
  - built-in DSP type 33 (channelmix in 1.09's FMOD_DSP_TYPE) on 6 Master Bank mixer buses (Ambience, Music Score, SFX Episode …);
  - DSP 35 (objectpan) on 7 Ep205 crowd-walla events;
  - DSP 36 (multiband EQ) on 6 events (e.g. `201/310_seaTempleExterior/SFX/sfx_temple_door_shut_1`) and 9 Master Bank buses;
  - the compressor's Linked parameter off once (`bus:/Voice/Langs ALT`);
  - timelocked multi instruments: 197 uses in 150 events (e.g. `201/110_beaconTown/SFX/sfx_slime_bounce_1`);
  - left trims on 187 timelocked placements in 156 events;
  - loop count −1 on 1,459 timelocked singles (S1: only 5 async instruments).
- Built-in tremolo (22) and distortion (9) replace S1's "FMOD Tremolo" and "FMOD Distortion" plugins; every other S2 DSP, instrument kind and modulator is one S1 already uses [LOCAL fmod_bank inventory tool].
- **Empty single instruments:** 168 WAIBs (156 in `Common.bank`) have the zero waveform GUID.
  In every S2 bank every WAV is referenced and the WAV count equals the FSB5 sample count, so these instruments carry no audio.

## Still unknown [INF]

- PROP.method (values 0, 1, 2, 4).
- TRNB.flags and its legacy bool.
- TRTL content (always empty in S1).
- EVTB's legacy u8 and scheduling_mode.
- SPIB's legacy floats and interval units.
- The TLNB legacy u32 list.
- SNAB's id, blend and resolution fields.
- The `{guid}` in FSB sample names.
- Envelope and LFO modulator layouts.
- Runtime unknowns (property 5/6/7's exact law, AHDSR shapes, scatterer clocks) are listed in [fmod-runtime.md](fmod-runtime.md) "Still unknown".
