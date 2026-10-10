# FMOD Studio `.bank` open-source landscape: research report (2026-10-10)

> **Provenance.** This is a research agent's web survey, kept for the record. Its implications are folded into `docs/formats/audio.md` ("Open-source landscape"). Last-activity dates were read on 2026-10-10. None of the tools were built or run.

Our banks:
- **S1:** `FMT ` FileVersion/CompatVersion **0x3F/0x3B** (63/59).
- **S2:** **0x58/0x56** (88/86).

Sources: FModBankParser `Metadata/FFormatInfo.cs`; Salt `FormatChunk.cs`.

## Headline

- **No written spec exists anywhere**: no wiki, Kaitai `.ksy`, ImHex pattern or 010 template documents the FMOD Studio bank event model. What is known lives only in code.
- **No open-source runtime plays bank events.** The two FMOD reimplementations both rely on hand-made JSON manifests mapping events to files, and both have been abandoned since 2021.

## Candidates

### Event-model parsers

**FModBankParser** (Masusder) — https://github.com/Masusder/FModBankParser
- Apache-2.0, C#. Last activity 2026-08; v1.2.0 2026-03.
- Covers events, timelines, instruments, playlists, parameters, transitions, buses, effects, snapshots, VCAs, modulators and curves. Reads are gated by file version.
- Covers versions 0x2C–0x92. **Tested on 0x58 (our S2) and on 0x3E/0x40 (either side of our S1 0x3F).**
- About 130 chunk FourCCs are catalogued in `Enums/ERIFFID.cs`.
- The event→sample resolver is in `Utils/EventNodesResolver.cs`.
- Its version enum names the steps:
  - 0x3B `CHANNELLAYOUT`
  - 0x3F `SPAWNINGINSTRUMENT_CHANNELFORMAT_FIX`
  - 0x56 `INSTRUMENT_VOLUME_DOUBLE_FIX`
  - 0x58 `LOOPING_SOUND_IN_MULTISOUND_CUTOFF_FIX`
- Format changes between 0x3F and 0x58: 0x41 top-level event count, 0x43 multiple transition conditions, 0x44 transition-timeline skip-unused, 0x45 VCA property owner, 0x46 waveform loading mode, 0x47 left trim, 0x48 seek percent, 0x49 master-bus routable, 0x4D sound names, 0x4E event cooldown, 0x50 autopitch-at-minimum, 0x51 loose waveforms, 0x53 envelope-follower removal, 0x55 modulator property owner, 0x57 AHDSR curve-shape fix.
- Known weaknesses:
  - For versions below 0x6A (both of ours), `Nodes/ParameterLayoutNode.cs` reads the legacy trigger-box Position and Length, then **discards them**.
  - `ParseNodes` re-syncs on a 0x00 byte, which suggests padding isn't fully understood.
  - Property indices and flags are kept as raw numbers.
  - The version is a static global.
  - Open issue #3: duplicate tracks get overwritten.

**CUE4Parse `UE4/FMod`** — https://github.com/FabianFG/CUE4Parse/tree/master/CUE4Parse/UE4/FMod
- Apache-2.0. A copy of FModBankParser; the author upstreams changes here. Used by FModel.

**Salt** (neptuwunium/yretenai) — https://github.com/neptuwunium/Salt
- MIT, C#. Last activity 2024-05. An independent second implementation.
- Covers EVTB, timelines, waveforms, playlists, properties, controllers and all instruments.
- Missing: buses, effects, snapshots, parameters, curves, transitions.

**FSB5BankParser** — https://github.com/burnedpopcorn/FSB5BankParser
- **No license.** Parses by heuristic pattern matching.
- Useful only as notes, e.g. its TRNB type guesses: 0x00 transition region, 0x01 transition marker, 0x02 loop region, 0x10 magnet. Observed on 2.0x banks; **unverified for 1.x**.

**FmodBankGUIDReplacer** — https://github.com/TheHorscht/FmodBankGUIDReplacer
- MIT, C++. Handles event GUIDs only.

### Tools that wrap the proprietary FMOD runtime

| Tool | License | What it does |
|---|---|---|
| FMOD-Decompiler (doggywatty) | GPL-3.0 | Rebuilds `.fspro` projects through `fmodstudio.dll` |
| FMOD-Decompiler-GUI | GPL-3.0 | The same, with a GUI |
| fevlist | no license | Lists event paths |
| transistor-breach | no license | Renders Transistor events |
| FSB-BANK-Extractor-Rebuilder | GPL-3.0 | Extracts and rebuilds FSBs and banks |

### Open-source runtimes (no event-data interpretation)

| Runtime | License | Status |
|---|---|---|
| openfmod (moon-chilled) | BSD-3 | 2021. A stub for Celeste that needs pre-extracted FSB5 plus JSON manifests |
| fmoad-cailin (rfht) | ISC | 2021. An OpenAL fork of the same idea; Celeste only partially |

No Godot, Rust or source-port implementation was found. `fmod-oxide` is just bindings.

### Sample extractors

| Tool | Notes |
|---|---|
| vgmstream (`src/meta/fsb5_fev.c`) | ISC-style. Walks RIFF → `LIST PROJ BNKI` → `SNDH` → FSB5. Known versions 0x28–0x86 |
| Fmod5Sharp | MIT |
| python-fsb5 | MIT |
| fsbex | Rust, Apache-2.0 |
| fsb5_split | MIT |
| fmod_bank_decoder | Rust, MIT |
| fmod-bank-to-fsb5 | Unlicense |
| Fmod-Bank-Tools | GPL-3.0, links FMOD |
| FenixProFmod | MIT, ships FMOD |
| UnityPy / fmod_toolkit | Bundles proprietary FMOD |
| quickbms / fsbext | Mirror GPL-2.0 |
| **Telltale Music Extractor** (bgbennyboy) | GPL-2.0. **Supports MCSM S1 and S2.** Scans banks for FSB5 and dumps samples through FMOD `fmodL.dll`. No event data |

### Older FMOD Designer `.fev` (FEV1), for comparison

xoreos `src/sound/fmodeventfile.cpp` (GPL-3.0). It has a completely different chunk tree and doesn't help with Studio banks.

## What nobody has documented

- A written spec of the Studio bank format.
- Semantic tables:
  - property indices (`PROP.Index`, `CTRL.PropertyIndex`, snapshot entry/target indices);
  - instrument, event and transition flag bits;
  - curve shapes;
  - modulator maths (Random, AHDSR, LFO);
  - multi-instrument "smart random" and "global sequential" algorithms;
  - scatterer spawning;
  - quantization and tempo-marker beat maths;
  - the legacy sustain/cue array (<0x84);
  - parameter seek behaviour;
  - polyphony and stealing;
  - snapshot, VCA, bus and send maths;
  - built-in DSP parameter indices.
- How loop regions, magnets and transition markers are encoded in 1.x banks.
- Any Telltale/MCSM-specific analysis beyond sample dumping.
- Any open-source playback of bank event graphs.

FMOD's public docs describe behaviour from the authoring side, from 2.00 onwards.

## Licensing (what the text says; not legal advice)

The current FMOD EULA (https://www.fmod.com/legal) **has no reverse-engineering clause**. The relevant clauses:

| Clause | Says |
|---|---|
| 1.1 | Studio is for creating content for the FMOD Engine and is not redistributed |
| 1.2 | Free Engine use is limited to personal, educational or non-commercial projects, or small commercial ones |
| 1.3 | SDK files are not distributed, except the runtime libraries |
| 1.4 | Example media (including bank and FSB files) is not redistributed |
| 4 | Firelight owns the Software and its IP |

The EULAs shipped with Studio 1.06/1.09, and the game EULAs, were not checked.

For us, under the reference-only policy:
- FModBankParser and CUE4Parse (Apache-2.0) and Salt and Fmod5Sharp (MIT) are fine to read.
- FMOD-Decompiler, Fmod-Bank-Tools and the Telltale Music Extractor (GPL) are reference only.
- FSB5BankParser has no license, so treat it as notes.
