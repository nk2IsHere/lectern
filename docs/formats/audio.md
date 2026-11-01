# Audio: FMOD banks, FSB5 voice, event symbols

Tags as in [ttarch2.md](ttarch2.md). Findings are from research on 2026-10-10; the derived GUID→path tables were kept in the scratchpad, not the repo.

## What ships

- **FMOD Studio `.bank`** (RIFF `FEV `): FMOD Studio API **1.06.02** in S1 and **1.09.04** in S2.
  - The `SND ` chunk holds an FSB5. Its `SNDH` = `{u32 0x00080003, u32 fsbOffset, u32 fsbSize}`.
  - `Master Bank.strings.bank` has a `STDT` table (radix tree + GUID array + label pool): 8,799 strings in S1 (8,498 events) and 5,342 in S2. [LOCAL]
- **Voice `.wav`**: single-sample **FSB5 v1**. S1 is MPEG-1 Layer III, 48 kbps mono, 44.1 kHz (a few at 48 kHz). S2 is Vorbis. [LOCAL]

## Strings bank `STDT` [LOCAL; research/2026-10-10/REPORT-fmod-stdt.md]

A serialized 24-bit radix tree. Every region carries its size, so there is no scanning, and both seasons are consumed exactly.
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
- **Cross-checks:** every bank's `BNKI` GUID maps to `bank:/<file>`; all S1 event GUIDs appear in some bank's `EVTB`; and 1,298 S2 `SoundEventName` pairs agree with 0 conflicts.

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

**Trailing bytes (S1 voice):** 1,806 of 19,998 files end in a cut-off frame header (3 bytes) or a sync with an unusable header. The stream ends there; those bytes belong to no frame. [LOCAL]
- Counting the truncated last frame as well, 145 of the treehouse slice's 199 voice files have trailing bytes, 3–31 each. In every file the whole frames still cover the header's sample count; the converter checks this. [LOCAL]
- An mp3 can't say where the audio ends inside its last frame, so the slice manifest records each voice file's `numSamples`, `rate`, `channels` and `trailingBytes`. [LOCAL]

**Implemented in `packages/fmod_bank`**, and swept over every voice file and bank sample of both seasons with 0 failures (`docs/reports/2026-10-10-sp2e-audio.md`). 17 setup CRCs are in use, all regenerated from stock libVorbis 1.3.7.

**Vorbis (S2 voice, all bank samples) → Ogg**
- Packets are stored as `[u16 size][data]`.
- Rebuild the Ogg stream from an identification header, a comment header, the setup packet (looked up by CRC32) and then the packets.
  - The id header's channels and rate come from the FSB5 sample. Its blocksizes come from the setup's table entry: 256/2048 for all 17 setups in use.
- Granule position: `+= prev/4 + cur/4`, where blocksize = `(pkt[0] & 2) ? long : short`. Every setup in use has exactly two modes with blockflags [0, 1]; the generator checks this with libvorbis. Set the last granule to the sample count.
- **All 17 setup packets in use are byte-identical to stock libvorbisenc 1.3.7 VBR output** (BSD). We can regenerate them ourselves, so we need no FMOD-derived codebook table.
- **A setup packet carries no sample rate.** The table's (channels, rate, quality) only records where libvorbisenc emits that packet. With quality held fixed, 7 of the 17 setups also come out at other rates (32, 44.1 and 48 kHz all give the same packet), while 10 come out only at the recorded rate (`research/2026-10-10/audio/setup_rates.py`). Channels must match: the setup's mapping encodes the channel coupling. [LOCAL]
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
- **Voice playback:** the speaker's `Voice Speaker - Dialog Event` = `event:/Langs/Character 2D`. That event holds a programmer instrument ("Language Resource") on its "LangRes Trigger" parameter sheet, not on the timeline [LOCAL, `fmod-bank.md`]. The engine feeds it the line's `<id>.wav` (FSB5) as the programmer sound [EXE, REPORT-bridge §3].
- **Voice decoding (SP3d oracle, the game's FMOD 1.06.02):** FMOD's MPEG decoder doesn't trim the encoder delay. Its output lines up sample for sample with a non-gapless decode (minimp3, ffmpeg), so a line's first audible sample is ~1105 + lead-in samples into the file (1755 at 44.1 kHz for 367345665). Played as the programmer sound of `event:/Langs/Character 2D`, the mono line upmixes into the event's stereo master at 0.7071 per side, and the whole chain to `bus:/` matches `mcsm_audio` at +0.00 dB (50 ms envelope r 1.000). [O]
- **Programmer sounds in 1.06:** the event callback's type bits are 8 = CREATE_PROGRAMMER_SOUND (the third argument points at {name, sound, subsoundIndex}) and 16 = DESTROY (traced; later FMOD versions moved them). [O]
- **`.soundeventbankmap`** = Map<String, DCArray<String>>, the banks per set. **Load order and duplicate events** [ORACLE 2026-11-01, fix-ep107b]: the exe loads every mounted map's banks (`mbLoadAllBanksGlobally`), `_Project`'s at boot (Master Bank, Master Bank.strings, Common, Common Streaming), `Menu`'s (Menu, Menu Streaming), then the episode's (`Minecraft10<n>`: 10n, 10n Music, 10n Streaming) [_Project before Menu INFERRED]. Many events sit in several banks with different contents (each episode's Music bank repeats `event:/Music/101/…` themes; `10n` and `10n Streaming` share events). FMOD 1.06 keeps the description of the first loaded bank holding an event: the game's FMOD under Wine (workstation, `render_event.py`) plays `event:/Music/101/mus_noMoreCreeperslinear` (Ep107's closing-credits music; an empty `no_instruments` stub in `107 Music`, the full piece in Common and Menu) at −42 dB with Master, strings, Common, 107 Music loaded in that order, and renders silence with 107 Music before Common. mcsm_audio's SliceAudio orders the banks so and every lookup (player, bridge, native model, snapshots) takes the first; until fix-ep107b the banks went by folder name and the bridge took the last, so Ep107's credits were silent (run 20261101-181456 dump 15, "no sound on credits") and other episodes played their Music bank's copy of the 101 themes rather than Common's. S2 lists "20x Streaming" banks that don't exist.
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

## Open-source landscape for banks (survey 2026-10-10; full report in `research/2026-10-10/REPORT-fmod.md`)

- **Bank versions:** the `FMT ` chunk holds FileVersion/CompatVersion. Ours are **S1 0x3F/0x3B** and **S2 0x58/0x56**.
- **Event-model parsers exist only as code; there's no written spec.**
  - **FModBankParser** (Apache-2.0, C#; mirrored in CUE4Parse) is version-gated across 0x2C–0x92 and tested on 0x58 and on 0x3E/0x40. It covers events, timelines, instruments, playlists, parameters, transitions, buses, effects, snapshots, VCAs, modulators and curves.
    - Known gap: for versions below 0x6A (both of ours) it **discards** the legacy parameter trigger-box position and length.
  - **Salt** (MIT, C#) is an independent partial implementation, useful for cross-checking.
- **No open-source runtime plays bank events.** openfmod and fmoad-cailin (both 2021) only play hand-made JSON manifests.
- **Not documented anywhere:**
  - property-index and flag semantics, curve shapes and modulator maths;
  - multi-instrument random/sequential algorithms;
  - quantization and tempo;
  - how loop regions, magnets and transition markers are encoded in 1.x (now decoded for 0x3F: `fmod-bank.md`);
  - snapshot, bus and VCA maths;
  - polyphony.
- **Licensing:** the current FMOD EULA has no reverse-engineering clause.

**What this means for us** ([[feedback-own-the-tooling]]): our own bank reader is feasible.
- Structure: write our own Dart parser, using FModBankParser and Salt as reference only, and validate against all S1/S2 banks with block-exact checks.
- Behaviour: our own player for what the slice's events actually use, built up event by event.
- Optionally, the official FMOD 1.06/1.09 runtime could serve as a dev-time oracle for checking behaviour, never shipped. Whether those builds can still be downloaded is unverified.

## Open

- ~~The bank-internal event → instrument → wave mapping~~: solved, see `fmod-bank.md` (event → timeline/parameter sheet → instrument → `WAV ` → FSB5 subsound).
- FSB chunk types 5 and 14, and header word 0x1C.
- ~~LAME encoder delay for the MP3s~~: FMOD 1.06 keeps it (see "Voice decoding" above). [O]
- What `.bankwavemap` is for.

## Telltale's sound runtime [EXE: `research/2026-10-10/sp3d/REPORT-bridge.md`; implemented in `packages/mcsm_audio` `AudioBridge`]

- **Chore sounds:**
  - SoundEventData, LanguageRes and SoundEventSnapshotData start when the chore's time enters one of the resource's `mBlocks` with its contribution > 0, once per block. A chore played backwards (ControllerSetTimeScale −1: WeaponRanged's AttackRelease on a bow draw released early) runs back through the block it is in without entering it, so nothing restarts [INFERRED from the block watcher 0x7b1650].
  - **The block watcher** (0x7b1650, per resource controller each frame): for each block (start, end) in chore time, with the controller's time (rc +0x18) and contribution (+0x1c): inside (start ≤ t < end, contribution > 0) and no entry for that block index in its map (+0x1c) → start the channel (0x791150) and add the entry; inside with an entry → nothing. Outside with an entry: the channel gone → the entry is dropped; t before the block's start, or the watcher's stop flag, or (flag +9, snapshots) t past the end → stop (0x7b0950) and drop the entry; otherwise the one-shot plays on. Neither the resource's own `Time` nor its contribution outside a block starts anything. [EXE] Ep101 `env_townFairHall_cs_kickedOut_1`'s cut 2 keys `WLA_HallCrowd_applause_4`'s `Time` from 1 back to 0 (and its contribution from 1 to 0) between its blocks (11.29–20.76 and 59.00–68.47 s): the channel starts once per block [ORACLE 2026-10-27, VM 1: the TownFairHall debug start's FMOD `start` of applause_4 (GUID 08f79710…) at 11.39 and 59.13 s into kickedOut_1 and none between; the port's log now shows 11.40 and 59.10]. Until 2026-10-27 the port's chore engine (the event log's `sound` lines, not the bridge, which already watched blocks) restarted a resource whenever its time fell, so the log showed the applause stopping and starting every frame for 38 s; 210 sound resources across S1 have a falling `Time` under a live contribution.
  - **A line's subtitle window** (the Subtitle periodic 0x6d9fe0) opens when the LanguageRes controller's contribution (+0x1c) rises above 0 and closes when it falls to 0 again; time plays no part. [EXE]
  - The start position is the resource time, used only past the 0.5 s resync tolerance. [EXE 0x9dbcc3–0x9dbd66] A desired position past the tolerance and past the channel's length doesn't play at all; otherwise the offset is the desired position when the channel is longer than the tolerance and the position is past 0.1 s, else 0. A voice's length is its sound's (`Sound::getLength` in ms × 0.001, 0x9da640 → +0x158), not `Character 2D`'s 0-long timeline. So when a master cut's next clip enters a line's block after the line's sound is over (Ep101 `cs_amblinMomentTM_1`, the "Ghasts" line: block 6.636 s, sound 5.956 s, entered at 6.378 s), it stays silent.
  - The offset goes to `setTimelinePosition`. On `Character 2D` that moves only the (empty) timeline: the programmer instrument on the `LangRes Trigger` sheet plays the whole line from its start. [O: the game's FMOD 1.06 under CrossOver, `367124924.wav` with offsets 0, 3000 and 6378 ms render identically]
  - One-shots aren't stopped at block end; snapshot resources are.
  - **A nested chore's sound resources wait for the parent's resource** [EXE harness 2026-10-24, VM 2]: Ep104 `env_farlandsSwamp_cs_fightOutro_1` nests `fightOutro_4` (from 3.31 s), whose LanguageRes ("Watch out for her potions!") has its block at nested time 0. The exe starts the line's `Langs/Character 2D` channel with the line, 3.4 s into fightOutro_1. The port's bridge watched the nested chore in the frame the dialog played its parent (step 10, after `ChoreInst::UpdateAll`), when the nested controller still held its default contribution 1, so it started the voice at the parent's start, muted it a frame later and unmuted a finished voice at the block (run 20261023-230126 dump 7: no voice). The bridge now looks into a nested chore only once its resource in the parent has been updated.
  - **A chore's sounds start only once its resources have been updated** [ORACLE 2026-11-01, fix-ep107b]: a chore that Lua plays after the frame's chore update holds its resource controllers at their defaults (time 0, contribution 1) until its first update, and the block watcher starts nothing before then; on the next frame the channel starts from the resource's real time (the desired position, §"resync"). Ep107 `env_badlandsTownExcavated_cs_secondJump_1` played by ChorePlay at frame 277 starts `VR_Migrate` (block −0.97–1.05 s, `Time` 0 → 1 over it) at frame 278 and sends no zero volume at the block end, so the exe plays its last 1.05 s; the port started it the same frame from 0 and muted it 0.94 s before its end (run 20261101-181456 dump 4, "migrate sound effects cut off and play out of order"). The bridge now skips a binding until its first update, as it already did for nested chores.
  - A LanguageRes with an empty `mBlocks` never sounds: 0x7b1c90 copies no block and the block watcher (0x7b1650) has none to enter; its subtitle still shows. [EXE] Ep101 has six, all in `env_wildernessMine_cs_tunnelPassage_34` (e.g. Jesse's "Oh, here we go! Jackpot.").
  - **The contribution curve trims a voice.** The channel volume follows the resource controller's effective contribution every frame (0x9d69d0 reads rc +0x1c, used by 0x9d7110; the rc's contribution is the `contribution` curve at chore time, 0x5fce10), so a voice whose curve falls to 0 before its sound ends goes silent there, and its line ends (subtitle) at the same moment. [EXE] S1 does this on purpose for pickups (re-recorded lines whose blocks and `mResLength` were updated but whose `Time`/`contribution` keys were not): Ep101 has 25 LanguageRes, every one a `[pickup…]` line, whose contribution ends before the block. The prologue narrator's pickup 367071342 (`env_theEnd_cs_orderOfTheStone_2`) goes silent at 8.43 of its 11.36 s and the separate line 367071260 "To put it simply: lies." plays instead [footage `ep101-gamezard-0-10m`: 367071260 at 163.19 s, normalized correlation 0.85; the pickup's own tail at the same place 0.01, while its head matches at 0.89]. A line whose curve ends with less than 0.5 s of its sound left is not cut, though (the zero volume is dropped, next point): Petra's "Sorry, Jesse." (`env_wildernessMine_cs_bridgeEscape_16`, contribution to 0.689 s of 1.097 s) plays out in the exe [ORACLE 2026-10-23: no volume change]; Jesse's "Whoa!" (`tunnelPassage_33`, 0.72 s of 1.36 s) is cut.
  - **A zero volume near the end is dropped** [EXE 0x9e234b; ORACLE 2026-10-23]: the audio thread ignores a volume message with |v| ≤ 1e-6 (the constants at 0xc42c90/0xc33cb0) for a channel that isn't looping and has less than its tolerance (+0x40, 0.5 s) left (length − position, a voice's on its sound, as StopChannel measures). FMOD's position trails the game: at the wall clock the harness read 4–43 ms (mean 22 ms, 11 kills of a playing line) less than the time since the instance started, about one 1024-frame mix block, so the port adds 1024/48000 s to the time left in both rules. Lines that end within a frame or two of the threshold go either way from run to run in the exe (Ep103 `cs_calmBeforeTheWitherstorm_5`, "This is gonna suck." 0.49 s longer than its block: muted in 3 of 5 plays). So a line whose contribution ends with under 0.5 s of its sound left plays out at its volume. The harness shows it at Ep104 `cs_rideOn_1`'s master cut: the next clip jumps the nested chore past Jesse's "Oh, no!" block 0.6 s into its 0.94 s and starts Lukas's line, and the game sends no volume change for Jesse's voice. With more left the line is muted: Ep102 `cs_mapActivated_10`, the male "Who is that? Oh no... it's..." (3.76 s in a 2.94 s block) goes to volume 0 at the block end and gets `stop` at the chore end; the chores are timed for the female recordings (2.95 s here), so longer male lines are trimmed in the shipped game too.
  - **A choice waits for the running line**: GameDialog.lua's `ActivateChoice` holds `DlgSelectChoice` while the current subtitle belongs to the running dialog (engine-api.md "Subtitles"), so the line ends before the choice jump retires its Exchange (Stop + Kill, dialog-runtime.md "Choices"); the exe's voice then gets its StopChannel with nothing left. Only a choice with `Choice - Interrupt` cuts the line: then the voice gets a Telltale stop with more than 0.5 s left, and `Character 2D` has no `Stop Trigger` and no AHDSR, so `stop(ALLOWFADEOUT)` ends it without a fade. [EXE; ORACLE 2026-10-23 Ep102 `cs_mapActivated`: the choice taken during Lukas's line takes effect on the frame after it ends; LOCAL Master Bank; O: FMOD 1.06 cuts a programmer line on `stop(ALLOWFADEOUT)` within a block]
    - **Overlapping lines end the wait early** [ORACLE 2026-10-28, VM 1 harness, Ep105 `cs_comeWithMe`, male Jesse]: the wait is on the subtitle current when the choice was made, and S1's Subtitle.lua makes each newly created subtitle current, so when the exchange's next line starts while the current one still plays, the choice goes through and both are cut. Choosing "[Go with Milo]" as Ivor's "Hey! Unhand me! This is completely unnecessary!" (4.75 s) starts: Milo's "Come with me!" starts 2.08 s later (the chore overlaps them), both lines end the next frame, and Ivor's voice gets StopChannel at 2.13 s with no ring-out. The port does the same (run 20261027-213511 dump 20: Ivor cut at 1.91 s, Milo's line at once). In that VM run the channels' tolerance (+0x40) read 0.694 instead of 0.5 for channels started after its QTE slow-down (scene time scale 0.9 then), so there Milo's 0.668 s left rang out; at time scale 1 (the user's run) 0.5 applies and it is stopped [the tolerance's scaling INFERRED]. Again in Ep106's `cs_tippedArrows_6` idle (the "Seen them used like this?" round) [ORACLE 2026-11-01, Wine harness, subtitles on]: picked at idle time 4.43 s during Ivor's "Using potions to make arrows..." (block 2.10–7.82 s), the choice waits until Lukas's "Would you stop pointing that thing all over the place?…" starts at 6.97 s (overlapping Ivor's block), then both lines end on the next frame; Ivor's voice is stopped at 5.227 of 5.72 s and rings out (0.493 s left, under the 0.5 tolerance), Lukas's at 0.021 of 3.265 s without a ring-out, and his subtitle shows one typed letter ("W") before it goes. The port does the same (run 20261101-111530 dump 2: Lukas's line 17 ms long; mods rows 31, 66).
  - A chore end or kill sends a Telltale stop:
    - a one-shot with less than 0.5 s left rings out. A dialog channel (a voice) measures its length and position on its sound, not the event's timeline (EventDialogChannel overrides them: vtable 0xc6412c slots 2/3 = 0x9da210/0x9da200, length = `Sound::getLength(ms)` × 0.001); `Character 2D`'s timeline length is 0;
    - otherwise `Stop Trigger` = 1 if the event has it;
    - otherwise `stop(ALLOWFADEOUT)`.
    - Checked at a master cut's end [ORACLE 2026-11-01, Wine harness, Ep107 `env_portalHallway_cs_Enter_1`]: its `mus_107CreditsTimelock` (no AHDSR, no Stop Trigger) gets StopChannel with pos 90.99 s, ring_out false, then FMOD `stop` mode 0 (ALLOWFADEOUT), which cuts it at once; the port does the same at the same frame (mods row 80).
- **Volume** is linear: the resource controller's sound volume (+0x24, read at 0x9d7240) × contribution × `LangRes Volume` × 10^(`Sound Data: Volume dB`/20), and 0 below 0.01. "Lang Respect Volume Contribution" is dead code. The sound volume is `ControllerSetSoundVolume`'s value × every parent's (see engine-api.md "Controllers"); a muted chore still starts its channels, at volume 0. [EXE]
- **Parameters:** every resource curve except Time, contribution, LangRes Volume, Stop Trigger and LangRes Trigger is a parameter of the same Symbol, at chore time. An empty curve sends 1.0.
  - `Audio Logic Properties` read `logic_game` floats (`logic_genderSFX` is **1 for male Jesse**: PlayerChoice.lua `OnLogicReady` sets 1 when `Player Choice` > 3, 0 for female; the NV_Jesse events play their NV_Jesse_* group at 1 and NV_JesseF_* at 0 [LOCAL]. Corrected 2026-10-13: SP3d had it backwards and shipped female grunts); `Audio Agent Properties` read the chore agent's floats.
- **Voice:** the speaker's `Voice Speaker - Dialog Event` plays, with the line as its programmer sound. **An agent whose Dialog Event is empty still speaks, as a low-level FMOD channel** [EXE; ORACLE 2026-11-01, fix-ep107b]: 0x7afe90 has no default, but its caller, the LanguageRes meta-op 3 (0x627883), branches on the empty name to a fallback (0x627988: the voice data 0x6262e0 played through another meta class, 0x410f30) instead of the SoundEventData path (0x6278a0). At the line's block the sound system calls `System::playSound` (0x9e0730: no channel group, paused; then `setMode` 8 = 2D, loop count, volume = the channel volume × +0x38, pitch +0x3c) and moves the channel into the channel group of the Studio bus its group record names (0x9e0580 → 0x9e06de: the record's Symbol at +0x10; `Bus::getChannelGroup` 0x9dd8d3; `Channel::setChannelGroup` 0x9e06f0). For a voice that record is **`bus:/Voice`** (Symbol 3f1ba5aa5f3c9eef = crc64 of its GUID `{968d8fc0-918c-4599-9054-7f11cd30763e}`), not `bus:/Voice/Langs`, so these lines skip the Langs bus and its sidechain. Wine harness + gdb (`tools/oracle/wine/gdb/lowlevel_voice.gdb`): Ep107 `use_buttonGreeter2` (Greeter1–3 have only `speaker.prop`) takes the fallback for its three LanguageRes and calls `playSound` at each line start (frames 731, 1022, 1229 = the line_start frames), with no Studio event; the Ep102 "Next Time On" Narrator (only `module_voicespeaker.prop`) does the same for 367198799/367198802 (frames 377, 585). The 2026-10-23 conclusion that these play nothing was read off the harness's Studio events alone (`fmod` start), which can't see a low-level channel. The port plays such a line as the synthetic event `event:/~low-level/Voice` (mcsm_audio `addLowLevelVoice`): Character 2D's programmer instrument with no effects, sends or parameters, its input bus on `bus:/Voice`; volume, ring-out and stop follow the chore channel rules as before (the channel is the same kind, its length the sound's).
- **Modules (agent properties):**
  - `Sound Event Emitter -` and `Sound Snapshot -` are edge-triggered; Volume or Intensity is the gain, and other floats become parameters.
  - `Sound Music -`: Event Name while Play; a change lets the old track go and starts the new one from 0; Volume is linear. A track let go (a new desired event, its scene gone with Don't Drift, an orphan or adopted track when a new channel starts) gets `PlaybackController::FadeOut(Fade Time, 0)` (0x5fd110; call sites 0x798e41, 0x7990b5, 0x79990a) when its Fade Time (track +0x40, refreshed just before) is > 0, else a Telltale stop. The fade is linear (mode 0 of the fade step 0x5fd520 in the controller update, on the unscaled frame dt): contribution falls from 1 by dt / Fade Time; the channel volume follows it (0 below 0.01); at 0 the controller ends (flag 8) and the channel stops. [EXE 2026-10-19; the volume following the music controller's contribution is INFERRED from the chore channel's 0x9d69d0]
    - **The new channel fades in** over the same Fade Time when it is > 0: `PlaybackController::FadeIn(Fade Time, 0)` (0x5fd080, called at 0x78ea48 when the track's +0x40 > 0, else `Play` 0x5fc2d0): contribution rises linearly from 0, the channel volume (Volume × contribution) with it, so a change of track crossfades. [EXE; ORACLE 2026-10-23: Ep102 `cs_reubenFalters_1` (Fade Time 0.667 s, a transient key) starts `mus_actionSuspense3section` at volume 0 and reaches 0.3 after 0.69 s; with Fade Time 0, `cs_sorenHall_9`'s `mus_oak3section` starts at its volume at once.] This corrects REPORT-bridge's "the new event starts immediately".
    - A track replaced with Fade Time 0 gets the Telltale stop, which on a music event with `Stop Trigger` only sets that parameter: the event plays its own ending. Ep102 `cs_sorenHall_9` keys `mus_mapRoomEnter` and 0.73 s later `mus_oak3section`; the exe sends no stop and no volume change to the first (harness), and FMOD 1.06 plays it on for about 35 s to its loud last phrase and end (oracle render with Stop Trigger = 1 at 0.97 s), as the port does.
  - `Sound Ambience -`: Definition and Play run the `.ambience` EventContexts on xorshift timers.
  - `Sound Reverb -`: the snapshot plays with Intensity = min + (max − min) × Intensity.
    - **Which interface** [EXE 0x791b60, called from the sound frame 0x7928d5 with the same scene as the listener update 0x78dcc0; ORACLE 2026-10-18]: the **bottom scene's** reverb interface, whose agent Symbol the scene keeps at +0x3c8 (the listener interface is +0x3d0). An episode has one per scene; when the bottom scene has none (and the camera sets no override), the playing reverb snapshot stops. Under cdb the exe starts `snapshot:/102 Reverbs/magnusVillage` as Ep102 `adv_magnusCourtyard` opens; its free walk keys `magnusCourtyardFreewalk` (wet −12.3 dB, dry −20 dB, high cut 760 Hz). Until 2026-10-18 the port kept the slice's first reverb interface for every scene.
- **Property tracks hold their first key** before its time, so module state is set from the chore's first frame.
- **Scene-set agent props count:** a snapshot emitter's `Sound Snapshot - Snapshot Event` may be set only in the scene's agent props (the treehouse's `SFX Mix EQ High`), so the slice manifest carries every agent's scene-local props as `keys` (converter 3d-r1).
- **Latency:** GameApp.exe never calls `System::setDSPBufferSize`, so FMOD 1.06's default DSP ring (1024 × 4 frames at 48 kHz, read from the game's `fmod.dll`: `research/2026-10-10/sp3d/oracle/dspbuf.py`) sits between a command and the ear: about 85 ms. `mcsm_audio_out` reproduces it in real time by scheduling each command 4096 frames after its runtime time; capture mode stays exact. [O]


### 3D [EXE: GameApp.exe traced 2026-10-16; implemented in `AudioBridge` (`_updateListener`, `_spatial`); FMOD's side in `fmod-bank.md` "3D events"]

- **FMOD calls.** `EventInstance::set3DAttributes` from `EventChannel` (0x9d98a0, vtable slot 20; 0x9dac0e at the channel's start), only when `EventDescription::is3D`. The attributes are all **zero except the position** (forward, up and velocity zero: 0x9d98e5). `Studio::System::setListenerAttributes(0, …)` (0x9e2700): position, forward = q·(0,0,1), up = q·(0,1,0), velocity zero. Positions are the Telltale world's, unconverted. The low-level `ChannelControl::set3DAttributes` is the legacy `Sound3d` module's (low-level sounds; S1's chores use events).
- **Which position.** A channel's record holds an agent (params +0x2c) or an explicit position (+0x74 flag, +0x60); each frame (0x9d6940; 0x9d6e50 at the start) the position is that agent's node world position, sent when it moved more than 1e-3 (distance² > 1e-6, 0x7b0ca0). Chore sounds and voices (SoundEventData/LanguageRes, 0x7b1c90 via 0x7afa60) use the chore agent's scene agent; event emitters their own agent [I: the emitter path's record isn't traced to the field]; music, ambience and snapshots have no agent, so their events sit at the world origin.
- **The listener** (0x78dcc0, each sound frame after the channels, on the bottom scene):
  - listener agent: the camera's `Audio Listener Override`, else the scene's override (+0x154, no Lua API sets it), else the listener interface agent's `Sound Listener - Listener Agent`, else the camera agent (0x49a740); The camera is the bottom scene's (`Scene::GetCamera` 0x499cf0: a chore's Active Camera, else the Lua camera layer's top). Before 2026-10-24 the port's bridge read the runtime's camera director, which follows no camera in an episode, so in every episode the listener stayed at the world origin and each 3D sound played at its distance from the origin (Ep104 run 20261024-201458 dump 3: Jesse's maze-top footsteps 56–61 m away instead of 12, the maze waterfalls fixed at their distance from the start); the game host now names the camera (`AudioScenes.camera`). [EXE; LOCAL]
  - player origin: the camera's `Audio Player Origin Override`, else +0x158, else the interface's `Sound Listener - Player Origin`, else none (0x49aa10);
  - a move of more than 1e-2 (distance² > 1e-4) or a rotation component change over 0.001 updates it. With `Sound Listener - Max Move Distance Before Lerp` > 0, a longer move glides over 0.25 s (real time, dt capped at 0.05 s; position lerp, rotation blend 0x675830); otherwise it snaps.
  - Ep101 data: every listener interface leaves all three empty or 0, except `audio_listener_interface_adv_townFair` (Listener Agent = `Jesse`); 15 chores key `Listener Agent` (wilderness burning costume, nether station, hall backstage, shady deal…). No camera sets either override.
- **Player origin** (0x7a63c0, on the audio thread for each position): unless the event's user property `IgnorePlayerOrigin` is set (0x9da4a0; S1's footstep events), the position moves to listener + normalize(position − listener) × |origin − position|: heard from the camera's direction at the player's distance. No Ep101 scene sets an origin.
- Property names (exe strings, CRC64-checked against the props): `Sound Listener - Listener Agent` (f9f63d1837f89571), `- Player Origin` (efb56c4c46135577), `- Max Move Distance Before Lerp` (d2ce4d7bc971e3f2); the emitter's `Min/Max Distance (Legacy)`, `Play in 3d (Legacy)`, `Show 3d Spheres` are for low-level sounds and the editor.
- **Ep101's 3D events** are mostly scene emitters: the temple interior's four torches (`sfx_TempleInt_Torch_lp`–`lp4` on `fx_torchFireEmitter*`), redstone torch, lamp and enchanting table; the town fair's `ChickenBooth_distance` (trap-door booth), `mus_DJsearch` (DJ booth), `RainbowBeaconMixed`; the hall backstage's two waterfalls; the wilderness's five pigs, burning tree, `obj_wildernessBushReuben_chicken` and the dragon wings' `sfx_smolder_burn_costume_lp`; plus footsteps, `sfx_slime_bounce` (`obj_blockSlime`) and the iron golem's chore sounds.

### Footsteps (Footsteps2) [EXE: GameApp.exe traced 2026-10-19; ORACLE: VM 3; implemented in `mcsm_game` `footsteps.dart` and `AudioBridge._playFootsteps`]

- **Who:** every agent whose props inherit `module_footsteps2.prop` (`character.prop` and the zombie, pigman and creeper props) gets a Footsteps2 at agent setup (0x805810, from AgentModules_Setup 0x56ea89, just before the WalkAnimator). It is a Periodic (ctor 0x8051f0, vtable 0xc58a44, Update slot 1 = 0x804fb0), so it updates in the frame's Periodic step, newest first, before the render step poses the skeletons: it reads the last drawn pose.
- **Keys** (callbacks registered in 0x805450): `Footsteps2 - Min Height` → +0x10 (module 0.05), `- Max Height` → +0x14 (0.075), `- Volume` → +0x18 (module 1.0, `character.prop` 0.5; chores key it, e.g. the treehouse's Olivia 0.0 then 0.2), `- Selected Footstep Bank` → +0x20 (Symbol), `- Foot Nodes` → monitors (`character.prop`: `heel_l`, `heel_r` by Symbol), `- Default Footstep Bank` → +0x38, `- Footstep Banks` → map at +0x6c (Symbol → FootstepBank). A Foot Nodes change rebuilds the monitors (0x804fe0), one per node the agent has (0x4eeed0), each starting **down**.
- **Step detection** (0x804b10, per monitor): nothing while frame dt × the agent's scene time scale (agent +0x54 → +0x20) < 1e-6. The foot's world position is taken into the agent node's world frame (conj(q)·(p − t), 0x4ebdf0); h is its y. A down foot goes up when h > Max Height; an up foot steps when Min Height > h: it goes down and plays (0x804940) at the foot's world position.
- **Bank and event** (0x8046a0): the Footstep Banks entry of the selected Symbol when the map has it, else the default bank. With a walk-box material other than 1 (the scene's `Footstep Walk Boxes` triangle under the agent, 0x805bd0 / 0x6c56a0; 1 without one) the bank's `mMaterialMap` entry, else back to material 1; material 1 plays the bank's `mEventName`. An event Symbol of 0 plays nothing (Griefer6/7/11 in the Magnus courtyard step every 0.2 s in the exe but have empty banks). How the material is found (0x804940) [EXE 2026-11-01, fix-ep107b]: from the agent node's world position (0x4eba70, the agent root, not the foot), the walk boxes' nearest-point query (0x6c50b0 with radius 0.1 and height −1); only when that lands exactly on a tri does FindTri (0x6c56a0) pick the tri there, whose first field (`mFootstepMaterial`, tris of 0x8c bytes at walk boxes +0x28) is the material (0x804ab1); otherwise material 1. No bank in Ep101/Ep102 has material entries, but Ep105–108 scenes carry `<scene>_Footsteps.wbox` (the scene agent's `Footstep Walk Boxes`) and banks with them: Ep107's Jesse/Ivor/Petra map material 17 (glass) to `fs_glass_*` and 3 to another event, so in Harper's lab and the headset scenes their steps are glass [ORACLE 2026-11-01: the Wine harness's `Town Excavated - Freewalk` plays `fs_glass_Jesse`/`fs_glass_Ivor` in the lab shots and `FS_Zombie-Grass` for ZombieJesse in the town]. Until fix-ep107b the port always played `mEventName` (run 20261101-181456 dump 3, "no glass jumping sounds").
- **Play** (0x804811–0x8048e8): a one-shot through the sound system with the module volume (play params +0x24), the agent's scene and the foot position (3D only when the event is; S1's FS events carry `IgnorePlayerOrigin`); the handle is dropped at once, so nothing stops it.
- **Checked** [ORACLE, 2026-10-19]: breakpoints at 0x804f74 and 0x8047ac in the Magnus courtyard opening (debug entry) and the treehouse opening. Magnus: Griefer5 plays `FS_Stone_Walk_multi_03` (its scene default bank) at 0.5 every 0.2 s, heels alternating, as the port; Jesse's free-walk steps play `FS_Stone_Walk_multi_01`, material 1. Treehouse: the exe's Jesse/Olivia/Reuben step times line up with the port's to within a frame after one offset, with the same volumes (Jesse 0.2, Olivia 0.0 then 0.2, Reuben 0.5); under the debugger (~25 fps) the exe misses a few short heel dips the port's 60 fps sees.

### Pause [EXE: `research/2026-10-13/REPORT-pause-audio.md`]

- The game pause has no audio code of its own: `Pause(true)` sets the paused scenes' time scale to 0, and the pause menu hides them.
- **Music and ambience** (managers 0x799610 / 0x799180, each sound frame):
  - A track pauses while its scene's time scale is exactly 0, or while its scene is not the bottom scene (`SceneGetBottomScene` 0x4949e0, the first visible active scene).
  - Otherwise it resumes in place. Nothing is stopped, restarted or faded.
  - Volume and parameters keep updating while paused.
  - Ambience timers freeze while paused.
- **Pause-menu music:** under the menu, `ui_bgMusic_menuPause` (render priority −1) is the bottom scene, so its music plays.
- **When a music track's scene goes:**
  - with "Sound Music - Don't Drift Across Scene Loads" set, the channel fades or stops;
  - without it, the channel becomes an orphan that a later track with the same event adopts. The next new music channel stops all orphans. [ORACLE 2026-10-28, VM 1 harness: Ep105 throne room night's music (`Don't Drift` false, Play true, volume 0.167) gets no stop and no volume change when `LoadScript("NewWorld.lua")` opens adv_newWorld; its channels go on unpaused.] So a fight's music plays on into the next scene until that scene starts music of its own: the run 20261027-213511's `mus_ivorFight4section` played 40 s into adv_newWorld (4777.99 → 4817.18, when `mus_minecart5section` started and it faded out over its Fade Time; dump 36).
  - `SoundStartMusicDriftForSceneChange(scene)` takes the scene handle Game.lua's EndScene passes (`mScene`, from SceneFind). Until 2026-10-25 the port looked the argument up only as a name, so no track ever drifted: every scene change from a dialog's "Game - Load Script On End" paused the old music the moment EndScene hid its scene, an abrupt cut (Ep104 run 20261025-082517 dump 10, SorenCourtyard104Destroyed → VillagePyramidBeacon). Now it plays on and is faded or stopped by the next scene's new track. [LOCAL]
- **Event emitters, chore sounds and voices** pause when their bound scene's time scale is below 0.01.
- **Snapshots** never pause (`EventSnapshotChannel` pause slot 0x43e100 is a no-op). This includes the reverb snapshot.
- This corrects REPORT-pause (sp4e), which had inferred that music ignores pause.

### Real-time streams [LOCAL: the native mixer, `decode/stream.rs`, `engine.rs` `reader_tap`/`stream_ready_at`; run 20261027-213511 replays]
- A streamed waveform (WAIB loading mode 2, `fmod-bank.md`) plays from native streams, each with its own Vorbis decoder, a 0.5 s head decoded at open and a 2 s ring a feeder thread keeps ahead. **Each playing sound reads a stream ("tap") of its own** (up to 6 per waveform), as each FMOD stream instance has its own decoder. Until 2026-10-28 sounds shared a waveform's taps by position: the layers of a walla loop, each starting at its own random offset (`townfairhall_crowd quiet confused murmuring_loop_mix` around 29.8 s at 3586.8 s in Ep105's speakeasy), seeked each other's rings away and all read silence for about half a second (the run's "audio stream underrun" bursts of 12–39 k frames). Real-time replays of the user's route from 3190 to 3600 s: 44 underrun reports with shared taps (the walla burst at 3586.8 s as in the user's run), 4 with a tap per sound (two section starts, ~15 and ~7 ms).
- **A streamed sound starts once its stream holds its start position** (a sound's first frames, the event's first timelocked sound): FMOD 1.06 holds a stream that isn't ready and plays it from its position when it is [ORACLE 2026-10-10: a streamed stinger's timeline held ~0.2 s at its start]. A start offset past the head (a loop's random start) read silence until the feeder got there.
- A timeline jump about to land in a stream (a loop end, a latched transition, a marker, ≤ 0.5 s ahead) cues a free tap at its destination, which the jumping sound then reads; so does a timelocked region the jump or the cursor reaches within the lookahead before it is entered (at the instrument's own start; one with a random start offset can't be foreseen). Music sections beginning mid-file had read ~1,000 frames of silence (`ActionSus_139_C` at 55.25 s, `Milo_126_G` at 60.95 s in Ep105).
- The feeder runs at the audio threads' priority (macOS user-interactive QoS); it had the class of whichever Dart thread first opened a stream.
- An underrun is reported with its stream, tap, first silent frame and where the ring was ("audio stream <file> tap n: N frames silent from t s (ring a–b s, seeking, head 0.5 s)"); a voice start whose post waited for its decode is reported with how long (`RemoteAudioSink`). `MCSM_AUDIO_TAP=<file>` records what the device is handed (raw f32 stereo 48 kHz) to listen to a real-time run.

### Montage dig sounds [LOCAL: scrubber chores, Common bank; test `bridge_data_test` "montage scrubber …"]

- The collectathon scrubber chores key `audio_event_emitter_Punch`'s `Sound Event Emitter - Event Name` / `- Play` / `- Volume` directly (CRC64 `1f371fd7af0a33e4`, `f557bb62ada9d56c`, `50ba87b892893148`). No Lua and no material parameter is involved; the dig events expose only `LowPass CutOff` and `Pan`.
- Per beat: `collectaton1_1` (sand blocks) → `DIG_source_multi_stone`; `collectaton2-2_1` (stone, with the pickaxe) → **`DIG_source_multi_gravel`** (`744eab47d7fa0851` = crc64 of GUID `{415d68d4-…}`, waveforms `source_dig_gravel1–4`); `collectaton2-3_1` (sugar cane) → `DIG_source_multi_grass`; `punchThatTree_2` → `DIG_source_multi_wood`; `pickingUpFlowers_1` → `101 SFX/02_env_forestStage/PunchingBushes`.
- So S1 itself plays gravel on stone (and stone on sand). This is not a port bug. It was re-verified on 2026-10-13 after a second play-test report:
  - [EXE] The emitter's Event Name callback (0x7ec3d0) and Play callback (0x7ed0c0) only store values. The event is resolved later in the sound update (0x797e60 → 0x7ec6c0), so their order within a frame can't swap events.
  - [LOCAL] Each scrubber has exactly one step-valued Event Name key.
  - [ORACLE] The game's own FMOD 1.06 (CrossOver bottle) resolves both GUIDs to the same paths, and every hit it renders matches our `source_dig_gravel1–4` / `source_dig_stone1–4` samples.
  - Context: gravel is what Minecraft uses for dirt, so the stone beat sounds like dirt. `DIG_source_multi_stone` is Telltale's general block-building sound (28 S1 chores), and `_sand` is used only for real sand (6 chores).
- Open: whether the exe fires a keyed `Play` pulse that a scrubber time jump crosses. We evaluate the value at the current time, so a jump past a pulse is silent.
