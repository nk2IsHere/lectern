# Audio: FMOD banks, FSB5 voice, event symbols

This file covers the audio files S1 and S2 ship (FMOD Studio banks, the strings bank, FSB5 voice), how their samples convert losslessly, and how Telltale's resources name FMOD events.
The bank event model is in [fmod-bank.md](fmod-bank.md), FMOD's runtime behaviour in [fmod-runtime.md](fmod-runtime.md) and Telltale's sound runtime in [sound-runtime.md](sound-runtime.md).

## What ships [LOCAL]

- **FMOD Studio `.bank`** files are RIFF `FEV ` containers built with FMOD Studio API 1.06.02 in S1 and 1.09.04 in S2.
  The `FMT ` chunk holds FileVersion/CompatVersion: 0x3F/0x3B in S1 and 0x58/0x56 in S2.
  The `SND ` chunk holds an FSB5, and its `SNDH` is `{u32 0x00080003, u32 fsbOffset, u32 fsbSize}`.
- `Master Bank.strings.bank` has a `STDT` table (radix tree, GUID array, label pool): 8,799 strings in S1 (8,498 of them events) and 5,342 in S2.
- **Voice `.wav`** files are single-sample FSB5 v1.
  S1's are MPEG-1 Layer III, 48 kbps mono, 44.1 kHz (a few at 48 kHz).
  S2's are Vorbis.

## Strings bank `STDT` [LOCAL research/2026-10-10/audio/stdt_layout.py]

`STDT` is a serialized 24-bit radix tree.
Every region carries its size, so a reader needs no scanning, and the layout consumes both seasons' tables exactly.

- **X16 varint:** a u16 `v`; if `v & 0x8000`, the value is `(v & 0x7FFF) | (nextU16 << 15)`.
- **Layout, in order:**
  1. `u32 type` (= 1);
  2. `X16 (nodeCount<<1)|1`, then `u16 8`;
  3. `nodeCount × {u32 key = (lower(firstLabelByte)<<24)|labelOffset (0xFFFFFF = none), u32 child = (childCount<<24)|firstChild-or-stringIndex}`;
  4. `X16 (stringCount<<1)|1`, then `u16 16`;
  5. `stringCount × GUID` (Windows layout, sorted ascending);
  6. `X16 poolSize`, then the NUL-terminated label pool;
  7. `X16 n` + `u24 leafNode[stringCount]`;
  8. `X16 n` + `u24 parentNode[nodeCount]` (root = 0xFFFFFF).
- **Path for string i:** go up from `leafNode[i]` through `parentNode`, joining labels.
- **Location:** `STDT` is in `LIST(PROJ)`, between an empty `SNDH` and an empty `STBL`.
- **Counts:** S1 has 8,799 strings and S2 has 5,342.
- **Cross-checks:** every bank's `BNKI` GUID maps to `bank:/<file>`.
  All S1 event GUIDs appear in some bank's `EVTB`.
  1,298 S2 `SoundEventName` pairs agree with the table, with 0 conflicts.

## FSB5 layout (v1) [LOCAL] [SRC vgmstream fsb5.c]

The header is 0x3C bytes.
Each sample has a u64 mode word:

| Bits | Meaning |
|---|---|
| 0 | chunks follow |
| 1–4 | sample-rate index |
| 5–6 | channels |
| 7–33 | data offset / 32 |
| 34–63 | sample count |

- Chunk types seen: 11 = Vorbis (setup CRC32 and seek table), 13 = peak, 4 = comment, 14 = Vorbis intra-layers (u32 count).
- With chunk 14 the sample is one Vorbis stream of mode-word channels × layers channels: S2's `AMB_Cave_CreakyDirty` (201.bank #291, 205.bank #282, the only ones in S2's 13 banks) says 1 channel and 4 layers and is a 4-channel (quad) stream at about 900 kbit/s; its packets decode as 4 channels with the mono setup's codebooks (no coupling), and read as mono they decode to clicks [SRC vgmstream fsb5.c] [ORACLE fmod109 its quad capture] [LOCAL data/evidence/audio201].
- There are no loop chunks; loops live in the FMOD events.

## Lossless conversion paths [LOCAL]

Every voice file and bank sample of both seasons converts by these paths with 0 failures.

### S1 MPEG voice → `.mp3`

- Each MPEG frame is zero-padded to a multiple of 4 bytes.
- With the padding and the trailing partial frame stripped, ffmpeg reports exactly the header's sample count.
- 1,806 of the 19,998 S1 voice files end in a cut-off frame header (3 bytes) or a sync with an unusable header.
  The stream ends there; those bytes belong to no frame.
- Counting a truncated last frame as well, 145 of the treehouse slice's 199 voice files have trailing bytes, 3–31 each.
  In every file the whole frames still cover the header's sample count.
- An mp3 cannot say where the audio ends inside its last frame, so the sample count, rate and channels must be carried beside it.

### Vorbis (S2 voice, all bank samples) → Ogg

- Packets are stored as `[u16 size][data]`.
- The Ogg stream is rebuilt from an identification header, a comment header, the setup packet (looked up by its CRC32) and then the packets.
  The id header's channels and rate come from the FSB5 sample.
  Its blocksizes come from the setup's table entry: 256/2048 for all 18 setups in use.
- Granule position: `+= prev/4 + cur/4`, where blocksize = `(pkt[0] & 2) ? long : short`.
  Every setup in use has exactly two modes with blockflags [0, 1].
  The last granule is set to the sample count.
- 18 setup CRCs are in use (S2's female voice sets add one, `632b1fac`, Ep202's line 386446147 alone), and all 18 setup packets are byte-identical to stock libvorbisenc 1.3.7 VBR output, so they can be regenerated without an FMOD-derived codebook table.
- A setup packet carries no sample rate. [LOCAL research/2026-10-10/audio/setup_rates.py]
  The table's (channels, rate, quality) only records where libvorbisenc emits that packet.
  With quality held fixed, 8 of the 18 setups also come out at other rates (32, 44.1 and 48 kHz give the same packet), while 10 come out only at the recorded rate.
  Channels must match, since the setup's mapping encodes the channel coupling.
- Re-encoding to Opus would be lossy.

## Telltale ↔ FMOD event mapping [LOCAL]

- A Telltale Symbol for an FMOD event is `crc64(lowercase("{event-guid}"))`.
  On the ForestTreehouse slice, 121 of 122 chore `SoundEventData` names and 37 of 37 `SoundEventName.mEventGuid` values resolve through the strings bank's GUID table.
  One handle is unmatched, and two values resolve to a `bus:/` GUID whose meaning is unknown.
- `SoundEventNameBase` is `{Symbol mEventGuid}` in S1.
  S2 adds `Symbol mEventDisplayName` = crc64 of the path without `event:`, checked on one sample.
- **What triggers sound:**
  - chore `SoundEventData` resources (one-shots on timed blocks);
  - chore property tracks on `audio_*_interface_*` and emitter agents (event, play, volume, ambience definition, reverb snapshot, music);
  - chore `LanguageRes` resources (voice).
- **Voice playback:** the speaker's `Voice Speaker - Dialog Event` is `event:/Langs/Character 2D`.
  That event holds a programmer instrument (Language Resource) on its `LangRes Trigger` parameter sheet, not on the timeline; see [fmod-bank.md](fmod-bank.md).
  The engine feeds it the line's `<id>.wav` (FSB5) as the programmer sound. [EXE]

### Voice decoding in FMOD 1.06

- FMOD 1.06's MPEG decoder does not trim the encoder delay. [ORACLE fmod]
- Its output lines up sample for sample with a non-gapless decode (minimp3, ffmpeg), so a line's first audible sample is about 1105 + lead-in samples into the file (1755 at 44.1 kHz for 367345665). [ORACLE fmod]
- Played as the programmer sound of `event:/Langs/Character 2D`, a mono line upmixes into the event's stereo master at 0.7071 per side. [ORACLE fmod]
- In 1.06 the event callback's type bits are 8 = CREATE_PROGRAMMER_SOUND (the third argument points at {name, sound, subsoundIndex}) and 16 = DESTROY; later FMOD versions moved them. [ORACLE fmod]

### Bank maps and load order

- **`.soundeventbankmap`** is Map<String, DCArray<String>>, the banks per resource set.
  S2 lists `20x Streaming` banks that do not exist.
- The exe loads every mounted map's banks (`mbLoadAllBanksGlobally`): `_Project`'s at boot (Master Bank, Master Bank.strings, Common, Common Streaming), then `Menu`'s (Menu, Menu Streaming), then the episode's (`Minecraft10<n>`: 10n, 10n Music, 10n Streaming). [ORACLE ep107 credits]
  That `_Project`'s banks load before `Menu`'s is inferred. [INF]
- In S2 the episode's map is its own set's only (`Minecraft20n`: 20n, 20n Music), also after a switch from another episode, so an event only another episode's banks hold never starts: Ep203's `cs_separated_1` keys two Prismarine stingers of 201 Music, and Minecraft2.exe starts every other sound of the chore and neither of them. [ORACLE2 ep203 Prison Cell Xara cs_tunnelTalk2 → cs_separated_1, plain and after Minecraft202]
- Some events the S2 data names are in no bank: `NV_Nurm_Running_alt`, `_alt1`, `_alt2` have strings-bank paths but no bank holds their GUIDs, and 14 chore sound resources' Symbols match no event GUID of any bank or strings bank. [LOCAL]
- Many events sit in several banks with different contents.
  Each episode's Music bank repeats the `event:/Music/101/…` themes, and `10n` and `10n Streaming` share events.
- FMOD 1.06 keeps the description from the first loaded bank that holds an event. [ORACLE fmod]
  `event:/Music/101/mus_noMoreCreeperslinear` (Ep107's closing-credits music) is an empty `no_instruments` stub in `107 Music` and the full piece in Common and Menu.
  With Master, strings, Common and 107 Music loaded in that order it plays at −42 dB; with 107 Music before Common it renders silence.
- **`.ambience`** is `DCArray<EventContext{SoundEventName<0>; f32 chance; 4 × TRange<f32>}>`.
- **`.bankwavemap`** (S1) is `{crc64("<id>.wav"), f32 seconds, String}`.
  Only 173 of its 2,599 entries ship as files.

## Later FMOD versions [SRC FMOD 2.03 docs]

- FMOD states that banks load in any later major version.
- FMOD 2.03.03 fixed loading of banks from 1.08 and older.
- FMOD 2.04.00 removed decoding of very old MPEG FSBs.
- Banks from unrelated projects are unsupported in one Studio system.

## Community bank readers [SRC FModBankParser] [SRC Salt]

- No written spec of the bank event model exists; parsers exist only as code.
- FModBankParser (Apache-2.0, C#; mirrored in CUE4Parse) is version-gated across 0x2C–0x92 and tested on 0x58 and on 0x3E/0x40.
  It covers events, timelines, instruments, playlists, parameters, transitions, buses, effects, snapshots, VCAs, modulators and curves.
  For versions below 0x6A (both seasons' banks) it discards the legacy parameter trigger-box position and length.
- Salt (MIT, C#) is an independent partial implementation.

## Open [INF]

- FSB chunk type 5, and header word 0x1C.
- What `.bankwavemap` is for.
