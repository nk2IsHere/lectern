# Audio: FMOD banks, FSB5 voice, event symbols

Tags as in [ttarch2.md](ttarch2.md). Findings are from research on 2026-10-10; the derived GUID→path tables were kept in the scratchpad, not the repo.

## What ships

- **FMOD Studio `.bank`** (RIFF `FEV `): FMOD Studio API **1.06.02** in S1 and **1.09.04** in S2.
  - The `SND ` chunk holds an FSB5. Its `SNDH` = `{u32 0x00080003, u32 fsbOffset, u32 fsbSize}`.
  - `Master Bank.strings.bank` has a `STDT` table (radix tree + GUID array + label pool): 8,799 strings in S1 (8,498 events) and 5,342 in S2. [LOCAL]
- **Voice `.wav`**: single-sample **FSB5 v1**. S1 is MPEG-1 Layer III, 48 kbps mono, 44.1 kHz (a few at 48 kHz). S2 is Vorbis. [LOCAL]

## FSB5 layout (v1) [LOCAL; matches vgmstream `fsb5.c` L488-700]

0x3C-byte header. Each sample has a u64 mode word:

| Bits | Meaning |
|---|---|
| 0 | chunks follow |
| 1–4 | sample-rate index |
| 5–6 | channels |
| 7–33 | data offset / 32 |
| 34–63 | sample count |

- Chunk types seen: 11 = Vorbis (setup CRC32 + seek table), 13 = peak, 4 = comment.
- There are no loop chunks; loops live in FMOD events.

## Lossless conversion paths [LOCAL]

**S1 MPEG voice → `.mp3`**
- Each MPEG frame is zero-padded to 4 bytes.
- Strip the padding and the trailing partial frame. ffmpeg then reports the exact header sample count.

**Vorbis (S2 voice, all bank samples) → Ogg**
- Packets are stored as `[u16 size][data]`.
- Rebuild the Ogg stream from an identification header (blocksizes 256/2048), a comment header, the setup packet (looked up by CRC32) and then the packets.
- Granule position: `+= prev/4 + cur/4`, where blocksize = `(pkt[0] & 2) ? 2048 : 256`. Set the last granule to the sample count.
- **All 16 setup packets in use are byte-identical to stock libvorbisenc 1.3.7 VBR output** (BSD). We can regenerate them ourselves, so we need no FMOD-derived codebook table.
- Re-encoding to Opus would be lossy, so it isn't recommended.

## Telltale ↔ FMOD event mapping [LOCAL]

- **A Telltale Symbol for an FMOD event is `crc64(lowercase("{event-guid}"))`.**
  - On the ForestTreehouse slice, 121/122 chore `SoundEventData` names and 37/37 `SoundEventName.mEventGuid` values resolve through the strings-bank GUID table.
  - One handle is unmatched. Two values resolve to a `bus:/` GUID, whose meaning is unknown.
- `SoundEventNameBase` is `{Symbol mEventGuid}` in S1. S2 adds `Symbol mEventDisplayName` = crc64(path without `event:`), checked on one sample.
- **What triggers sound:**
  - chore `SoundEventData` resources (one-shots on timed blocks);
  - chore property tracks on `audio_*_interface_*` and emitter agents (event, play, volume, ambience definition, reverb snapshot, music);
  - chore `LanguageRes` resources (voice).
- **Voice playback:** the speaker's `Voice Speaker - Dialog Event` = `event:/Langs/Character 2D`. That is a programmer instrument the engine most likely feeds with `<id>.wav`. [INF]
- **`.soundeventbankmap`** = Map<String, DCArray<String>>, the banks per set. S2 lists "20x Streaming" banks that don't exist.
- **`.ambience`** = `DCArray<EventContext{SoundEventName<0>; f32 chance; 4 × TRange<f32>}>`.
- **`.bankwavemap`** (S1) = `{crc64("<id>.wav"), f32 seconds, String}`. Only 173 of 2,599 entries ship as files; purpose unknown.

## Playing it in our engine [SRC]

**Bank compatibility**
- FMOD states that banks load in any later major version: the 2.03 glossary, and staff posts on qa.fmod.com t/14365 and t/16889 ("runtime migration").
- **2.03.03** fixed loading of banks from 1.08 and older.
- **2.04.00** removed decoding of very old MPEG FSBs.
- **Pin FMOD 2.03.03–2.03.x.** Use one Studio system per season, because banks from unrelated projects are unsupported in one system.

**`flutter_scene_fmod` 0.1.3** (MIT)
- Verified against FMOD Engine 2.03.14, with the SDK supplied by the user.
- It exposes bank load, events/instances, parameters, buses and `createSound`.
- It does **not** expose programmer-sound callbacks or getEventByID.
- So convert voice offline and play it directly. Keep the original banks for music and SFX through FMOD.
- FMOD licensing requires the Firelight credit.

**Not yet tested on a machine:** an actual FMOD 2.03 load of these banks, including whether 2.03 decodes the 1.0x MPEG FSB5 inside them.

## Open

- The bank-internal event → instrument → wave mapping (the `WAV ` chunk has the subsong index at +22).
- FSB chunk types 5 and 14, and header word 0x1C.
- LAME encoder delay for the MP3s.
- What `.bankwavemap` is for.
