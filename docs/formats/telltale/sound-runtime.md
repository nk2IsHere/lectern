# Telltale's sound runtime

This file covers how S1's exe turns chores, agent modules and scenes into FMOD calls: chore sounds, volume, parameters, voice, the sound modules, latency, the 3D listener and emitters, footsteps, pause, preloading, streamed sounds and the montage dig sounds.
The files and event symbols are in [audio.md](audio.md); FMOD's own behaviour is in [fmod-runtime.md](fmod-runtime.md).

## Sound system calls [EXE]

- `SoundPlayEventByName` is 0x774540 → 0x773d10 → 0x773b20. [EXE 0x774540, 0x773d10, 0x773b20]
- The channel play path calls FMOD's `getEventByID` at 0x9d9cb0 (channel = edi − 0xd4; createInstance's out = channel + 0xd8). [EXE 0x9d9cb0]
- The exe's FMOD Studio calls go through its import thunks at 0xb4da…; `EventInstance::setVolume` is 0xb4dab8 and `EventInstance::start` is 0xb4db36. [EXE 0xb4dab8, 0xb4db36]
- The other thunks: `EventInstance::stop` 0xb4dac4 (mode 0 allow fade-out, 1 immediate), `setPaused` 0xb4dabe, `set3DAttributes` 0xb4daa6, `getParameter` 0xb4dad6, `ParameterInstance::setValue` 0xb4dad0, `EventDescription::createInstance` 0xb4db3c, `System::getBus` 0xb4db54, `Bus::setFaderLevel` 0xb4db5a, `Bus::setMute` 0xb4db60, and the low-level `System::playSound` 0xb4d9e0 and `System::createSound` 0xb4d902. [EXE 0xb4dac4, 0xb4dabe, 0xb4daa6, 0xb4dad6, 0xb4dad0, 0xb4db3c, 0xb4db54, 0xb4db5a, 0xb4db60, 0xb4d9e0, 0xb4d902]
- A channel's instance is at +0xd8; `EventChannel::Play` (0x9dab80) holds the channel in edi and its Stop (0x9d99a0) in esi when they call the thunks. [EXE 0x9dab80, 0x9d99a0]
- `StopChannel` (0x9e20b0, audio thread) takes a message whose first dword is the channel handle. [EXE 0x9e20b0]
  At its ring-out decision (0x9e210b) esi is the channel, bl the ring-out flag, `[ebp+8]` the position (float bits) when not looping, `[esi+0x40]` the resync tolerance, `[esi+0x158]` a dialog channel's sound length and `[esi+0x18]` the state. [EXE 0x9e210b]
  A ring-out skips `Stop(false)`, so no FMOD stop follows it.

## Chore sounds [EXE]

- SoundEventData, LanguageRes and SoundEventSnapshotData start when the chore's time enters one of the resource's `mBlocks` with its contribution > 0, once per block.
- A chore played backwards (ControllerSetTimeScale −1, as WeaponRanged's AttackRelease does on a bow draw released early) runs back through the block it is in without entering it, so nothing restarts. [INF]

### The block watcher [EXE 0x7b1650, 0x791150, 0x7b0950]

- The block watcher (0x7b1650) runs per resource controller each frame, over each block (start, end) in chore time, with the controller's time (rc +0x18) and contribution (+0x1c).
- Inside a block (start ≤ t < end, contribution > 0) with no entry for that block index in its map (+0x1c), it starts the channel (0x791150) and adds the entry.
- Inside a block with an entry, it does nothing.
- Outside a block with an entry: if the channel is gone, the entry is dropped.
- Outside a block with an entry, when t is before the block's start, or the watcher's stop flag is set, or (flag +9, snapshots) t is past the end, it stops the channel (0x7b0950) and drops the entry.
- Otherwise the one-shot plays on.
- Neither the resource's own `Time` nor its contribution outside a block starts anything.
- Ep101 `env_townFairHall_cs_kickedOut_1`'s cut 2 keys `WLA_HallCrowd_applause_4`'s `Time` from 1 back to 0 (and its contribution from 1 to 0) between its blocks (11.29–20.76 s and 59.00–68.47 s), and the channel starts once per block: FMOD `start` of applause_4 (GUID 08f79710…) at 11.39 s and 59.13 s and none between. [ORACLE ep101 env_townFairHall_cs_kickedOut_1]
- 210 sound resources across S1 have a falling `Time` under a live contribution. [LOCAL]
- A LanguageRes with an empty `mBlocks` never sounds: 0x7b1c90 copies no block and the block watcher (0x7b1650) has none to enter; its subtitle still shows. [EXE 0x7b1c90, 0x7b1650]
  Ep101 has six, all in `env_wildernessMine_cs_tunnelPassage_34` (e.g. Jesse's "Oh, here we go! Jackpot."). [LOCAL]

### When a chore's sounds first start

- A nested chore's sound resources wait for the parent's resource. [ORACLE ep104 env_farlandsSwamp_cs_fightOutro_1]
  `env_farlandsSwamp_cs_fightOutro_1` nests `fightOutro_4` from 3.31 s, whose LanguageRes ("Watch out for her potions!") has its block at nested time 0.
  The exe starts the line's `Langs/Character 2D` channel with the line, 3.4 s into fightOutro_1, not at the parent's start.
- A chore's sounds start only once its resources have been updated. [ORACLE ep107 env_badlandsTownExcavated_cs_secondJump_1]
  A chore that Lua plays after the frame's chore update holds its resource controllers at their defaults (time 0, contribution 1) until its first update, and the block watcher starts nothing before then.
  On the next frame the channel starts from the resource's real time (the desired position, see "The start position").
  Ep107 `env_badlandsTownExcavated_cs_secondJump_1`, played by ChorePlay at frame 277, starts `VR_Migrate` (block −0.97–1.05 s, `Time` 0 → 1 over it) at frame 278 and sends no zero volume at the block end, so the exe plays its last 1.05 s.

### A line's subtitle window [EXE 0x6d9fe0]

- A line's subtitle window (the Subtitle periodic 0x6d9fe0) opens when the LanguageRes controller's contribution (+0x1c) rises above 0 and closes when it falls to 0 again; time plays no part.

### The start position [EXE 0x9dbcc3–0x9dbd66]

- The start position is the resource time, used only past the 0.5 s resync tolerance.
- A desired position past the tolerance and past the channel's length does not play at all.
- Otherwise the offset is the desired position when the channel is longer than the tolerance and the position is past 0.1 s, else 0.
- A voice's length is its sound's (`Sound::getLength` in ms × 0.001, 0x9da640 → +0x158), not `Character 2D`'s 0-long timeline. [EXE 0x9da640]
- So when a master cut's next clip enters a line's block after the line's sound is over, the line stays silent: Ep101 `cs_amblinMomentTM_1`'s "Ghasts" line has its block at 6.636 s and a 5.956 s sound, and is entered at 6.378 s.
- The offset goes to `setTimelinePosition`.
  On `Character 2D` that moves only the (empty) timeline: the programmer instrument on the `LangRes Trigger` sheet plays the whole line from its start.
  `367124924.wav` with offsets 0, 3000 and 6378 ms renders identically. [ORACLE fmod]

### Stops at block end

- One-shots are not stopped at block end; snapshot resources are.

### The contribution curve trims a voice [EXE 0x9d69d0, 0x9d7110, 0x5fce10]

- The channel volume follows the resource controller's effective contribution every frame (0x9d69d0 reads rc +0x1c, used by 0x9d7110; the rc's contribution is the `contribution` curve at chore time, 0x5fce10).
- So a voice whose curve falls to 0 before its sound ends goes silent there, and its line (subtitle) ends at the same moment.
- S1 relies on this for pickups, re-recorded lines whose blocks and `mResLength` were updated but whose `Time`/`contribution` keys were not.
  Ep101 has 25 LanguageRes, every one a `[pickup…]` line, whose contribution ends before the block. [LOCAL]
- The prologue narrator's pickup 367071342 (`env_theEnd_cs_orderOfTheStone_2`) goes silent at 8.43 s of its 11.36 s, and the separate line 367071260 "To put it simply: lies." plays instead. [FOOTAGE ep101-gamezard-0-10m]
- A line whose curve ends with less than 0.5 s of its sound left is not cut, since the zero volume is dropped (next section).
  Petra's "Sorry, Jesse." (`env_wildernessMine_cs_bridgeEscape_16`, contribution to 0.689 s of 1.097 s) plays out with no volume change. [ORACLE ep101 env_wildernessMine_cs_bridgeEscape_16]
  Jesse's "Whoa!" (`tunnelPassage_33`, 0.72 s of 1.36 s) is cut.

### A zero volume near the end is dropped [EXE 0x9e234b, 0xc42c90, 0xc33cb0]

- The audio thread ignores a volume message with |v| ≤ 1e-6 (the constants at 0xc42c90/0xc33cb0) for a channel that is not looping and has less than its tolerance (+0x40, 0.5 s) left.
  Time left is length − position, a voice's measured on its sound, as StopChannel measures (StopChannel 0x9e20f4, the volume message 0x9e2373). [EXE 0x9e20f4, 0x9e2373]
- FMOD's position trails the game: at the wall clock the harness read 4–43 ms (mean 22 ms, over 11 kills of a playing line) less than the time since the instance started, about one 1024-frame mix block. [ORACLE harness]
- Lines that end within a frame or two of the threshold go either way from run to run in the exe: Ep103 `cs_calmBeforeTheWitherstorm_5`'s "This is gonna suck.", 0.49 s longer than its block, is muted in 3 of 5 plays. [ORACLE ep103 cs_calmBeforeTheWitherstorm_5]
- At Ep104 `cs_rideOn_1`'s master cut the next clip jumps the nested chore 0.6 s into Jesse's 0.94 s "Oh, no!" block and starts Lukas's line, and the game sends no volume change for Jesse's voice. [ORACLE ep104 cs_rideOn_1]
- With more left the line is muted: in Ep102 `cs_mapActivated_10` the male "Who is that? Oh no... it's..." (3.76 s in a 2.94 s block) goes to volume 0 at the block end and gets `stop` at the chore end. [ORACLE ep102 cs_mapActivated_10]
  The chores are timed for the female recordings (2.95 s here), so longer male lines are trimmed in the shipped game.

### A channel starts with its volume [EXE 0x9dab80]

- The audio thread's start sets every parameter, calls `EventInstance::setVolume` with the channel's volume and then `start()`, so a muted start never sounds.
- The zero-volume drop above applies only to volume messages for a channel already playing.
- Every instance gets a setVolume (0xb4dab8) just before its start (0xb4db36). [ORACLE ep108 amb_takeOutYellowMember_1]
- In Ep108's lava race `amb_takeOutYellowMember_1`, the clone `Dialog_TransitionToTime` makes (sound volume 0) starts its `NV_Lukas_Pain_2` (0.249 s) after `setVolume(0.0)` and gets no later volume. [ORACLE ep108 amb_takeOutYellowMember_1]

### A choice waits for the running line [EXE] [LOCAL Master Bank]

- GameDialog.lua's `ActivateChoice` holds `DlgSelectChoice` while the current subtitle belongs to the running dialog (see [engine-api/dialog.md](engine-api/dialog.md) "Subtitles"), so the line ends before the choice jump retires its Exchange (Stop + Kill, see [dialog-runtime.md](dialog-runtime.md) "Choices").
- The exe's voice then gets its StopChannel with nothing left.
- In Ep102 `cs_mapActivated`, a choice taken during Lukas's line takes effect on the frame after the line ends. [ORACLE ep102 cs_mapActivated]
- Only a choice with `Choice - Interrupt` cuts the line: the voice gets a Telltale stop with more than 0.5 s left.
  `Character 2D` has no `Stop Trigger` and no AHDSR, so `stop(ALLOWFADEOUT)` ends it without a fade.
- FMOD 1.06 cuts a programmer line on `stop(ALLOWFADEOUT)` within a block. [ORACLE fmod]

#### Overlapping lines end the wait early

- The wait is on the subtitle that was current when the choice was made, and S1's Subtitle.lua makes each newly created subtitle current.
- So when the exchange's next line starts while the current one still plays, the choice goes through and both lines are cut.
- Ep105 `cs_comeWithMe` (male Jesse): choosing "[Go with Milo]" as Ivor's "Hey! Unhand me! This is completely unnecessary!" (4.75 s) starts, Milo's "Come with me!" starts 2.08 s later (the chore overlaps them), both lines end the next frame, and Ivor's voice gets StopChannel at 2.13 s with no ring-out. [ORACLE ep105 cs_comeWithMe]
- Channels started after that scene's QTE slow-down (scene time scale 0.9) had their tolerance (+0x40) at 0.694 instead of 0.5, so there Milo's 0.668 s left rang out; at time scale 1 the tolerance is 0.5 and the line is stopped. [ORACLE ep105 cs_comeWithMe]
  That the tolerance scales with the time scale is inferred. [INF]
- Ep106 `cs_tippedArrows_6` idle (the "Seen them used like this?" round): picked at idle time 4.43 s during Ivor's "Using potions to make arrows..." (block 2.10–7.82 s), the choice waits until Lukas's "Would you stop pointing that thing all over the place?…" starts at 6.97 s, overlapping Ivor's block. [ORACLE ep106 cs_tippedArrows_6]
  Both lines then end on the next frame.
  Ivor's voice is stopped at 5.227 s of 5.72 s and rings out (0.493 s left, under the 0.5 s tolerance).
  Lukas's is stopped at 0.021 s of 3.265 s without a ring-out, and his subtitle shows one typed letter ("W") before it goes.
- See [Q-dialog-choice-cuts-overlapping-lines](../../quirks/Q-dialog-choice-cuts-overlapping-lines.md) and [Q-ep106-tipped-arrows-line-cut](../../quirks/Q-ep106-tipped-arrows-line-cut.md).

### Chore end or kill [EXE 0xc6412c, 0x9da210, 0x9da200]

- A chore end or kill sends a Telltale stop:
  - a one-shot with less than 0.5 s left rings out;
  - otherwise `Stop Trigger` = 1, if the event has it;
  - otherwise `stop(ALLOWFADEOUT)`.
- A dialog channel (a voice) measures its length and position on its sound, not the event's timeline.
  EventDialogChannel overrides them: vtable 0xc6412c slots 2/3 = 0x9da210/0x9da200, length = `Sound::getLength(ms)` × 0.001.
  `Character 2D`'s timeline length is 0.
- At the end of Ep107 `env_portalHallway_cs_Enter_1`'s master cut, its `mus_107CreditsTimelock` (no AHDSR, no Stop Trigger) gets StopChannel with pos 90.99 s and ring_out false, then FMOD `stop` mode 0 (ALLOWFADEOUT), which cuts it at once. [ORACLE ep107 env_portalHallway_cs_Enter_1]
  See [Q-ep107-timelock-music-cut](../../quirks/Q-ep107-timelock-music-cut.md).

## Volume [EXE 0x9d7240]

- Volume is linear: the resource controller's sound volume (+0x24, read at 0x9d7240) × contribution × `LangRes Volume` × 10^(`Sound Data: Volume dB`/20), and 0 below 0.01.
- `Lang Respect Volume Contribution` is dead code.
- The sound volume is `ControllerSetSoundVolume`'s value × every parent's (see [engine-api/scenes.md](engine-api/scenes.md) "Controllers").
- A muted chore still starts its channels, at volume 0.

### The volume prefs [EXE 0x402e80, 0x402ee0, 0x78d800, 0x78d99c] [EXE2 0x140044a00, 0x14004cde0, 0x14004cdf0, 0x14056c850, 0x14055f700]

- Both exes register a change callback on each of the prefs `Volume Master`, `Volume Music`, `Volume Sound`, `Volume Voice` and `Volume Ambient` (the Options menus' sliders write the first two); each callback only stores the float in a global.
- Every frame S2's sound system works out a gain per category from those globals (0x14056c850) and sends it to the category's bus when it moved by more than 1e-6 (0x14055f700, five buses); S1 reads the same globals per category (0x78d800, 0x78d99c).
- Category 0 is the master: its gain is a product with `Volume Master`; category 1 is the music: a product with `Volume Music`. The gains are linear.
- The five categories are the mixer's five top buses, `bus:/` and `bus:/Music`, `bus:/SFX`, `bus:/Voice`, `bus:/Ambience` [INF: one category per pref and per top bus in both seasons' Master Banks]. The port scales `bus:/` by `Volume Master` and `bus:/Music` by `Volume Music` with a mix state applied after the game's snapshots (`mcsm_audio` `player_volume.dart`): at 50 % a capture's audio is exactly half of D1's [LOCAL D1 capture with a store at Volume Master 0.5].

## Parameters [EXE]

- Every resource curve except Time, contribution, LangRes Volume, Stop Trigger and LangRes Trigger is a parameter of the same Symbol, at chore time.
- An empty curve sends 1.0.
- `Audio Logic Properties` read `logic_game` floats (the agent found by name, 0x4ec9d0); `Audio Agent Properties` read the chore agent's floats. [EXE 0x4ec9d0]
- `logic_genderSFX` is 1 for male Jesse: PlayerChoice.lua `OnLogicReady` sets 1 when `Player Choice` > 3 and 0 for female. [LOCAL PlayerChoice.lua]
  The NV_Jesse events play their NV_Jesse_* group at 1 and NV_JesseF_* at 0. [LOCAL]

## Voice [EXE]

- The speaker's `Voice Speaker - Dialog Event` plays, with the line as its programmer sound.
- A voice line never starts half-loaded: the programmer sound callback waits while its sound is NOTREADY. [EXE 0x9d9d90]
- In Minecraft2.exe a line with no recording in the voice bank (no `mhVoiceData` and no `<id>` sample, or an `mhVoiceData` the bank lacks) starts no voice event; its block still runs its length and a line with text still shows its subtitle. [ORACLE2 ep202 Wonderland Forest 386352678, Wonderland 386195768 and 386195800–386195805, the hub 386360422, the spire 386397235: no `Character 2D` start at the line's frame, the lines before and after on the port's frames; `$MCSM_DATA/evidence/ep202x/voiceless.py`]

### Empty Dialog Event: a low-level channel [EXE 0x7afe90, 0x627883, 0x627988, 0x6262e0, 0x410f30, 0x6278a0]

- An agent whose Dialog Event is empty still speaks, as a low-level FMOD channel.
- 0x7afe90 has no default, but its caller, the LanguageRes meta-op 3 (0x627883), branches on the empty name to a fallback (0x627988: the voice data 0x6262e0 played through another meta class, 0x410f30) instead of the SoundEventData path (0x6278a0).
- At the line's block the sound system calls `System::playSound` (0x9e0730: no channel group, paused), then `setMode` 8 = 2D, the loop count, volume = the channel volume × +0x38, and pitch +0x3c. [EXE 0x9e0730]
- It moves the channel into the channel group of the Studio bus its group record names (0x9e0580 → 0x9e06de: the record's Symbol at +0x10; `Bus::getChannelGroup` 0x9dd8d3; `Channel::setChannelGroup` 0x9e06f0). [EXE 0x9e0580, 0x9e06de, 0x9dd8d3, 0x9e06f0]
- For a voice that record is `bus:/Voice` (Symbol 3f1ba5aa5f3c9eef = crc64 of its GUID `{968d8fc0-918c-4599-9054-7f11cd30763e}`), not `bus:/Voice/Langs`, so these lines skip the Langs bus and its sidechain.
- Ep107 `use_buttonGreeter2` (Greeter1–3 have only `speaker.prop`) takes the fallback for its three LanguageRes and calls `playSound` at each line start (frames 731, 1022, 1229, the line_start frames), with no Studio event. [ORACLE ep107 use_buttonGreeter2] [LOCAL private/oracle/wine/gdb/lowlevel_voice.gdb]
- The Ep102 Next Time On narrator (only `module_voicespeaker.prop`) does the same for 367198799 and 367198802 (frames 377, 585). [ORACLE ep102 Next Time On]
- Volume, ring-out and stop follow the chore channel rules; the channel is the same kind, and its length is the sound's.

## Modules (agent properties) [EXE]

- `Sound Event Emitter -` and `Sound Snapshot -` are edge-triggered; Volume or Intensity is the gain, and other floats become parameters.
- `Sound Ambience -`: Definition and Play run the `.ambience` EventContexts on xorshift timers (the exe's xorshift128 at 0x9f1650). [EXE 0x9f1650]
- Property tracks hold their first key before its time, so module state is set from the chore's first frame.
- A snapshot emitter's `Sound Snapshot - Snapshot Event` may be set only in the scene's agent props (the treehouse's `SFX Mix EQ High`). [LOCAL]

### Music [EXE 0x5fd110, 0x798e41, 0x7990b5, 0x79990a, 0x5fd520]

- `Sound Music -` plays its Event Name while Play is set; a change lets the old track go and starts the new one from 0; Volume is linear.
- A track let go (a new desired event, its scene gone with Don't Drift, an orphan or adopted track when a new channel starts) gets `PlaybackController::FadeOut(Fade Time, 0)` (0x5fd110; call sites 0x798e41, 0x7990b5, 0x79990a) when its Fade Time (track +0x40, refreshed just before) is > 0, else a Telltale stop.
  The > 0 test reads its constant at 0xc2c7f8. [EXE 0xc2c7f8]
  The scene-gone path is 0x7998cb–0x799955 (its fade at 0x7998fb), and the orphan and adopted tracks are let go at 0x799085–0x7990d8. [EXE 0x7998cb–0x799955, 0x7998fb, 0x799085–0x7990d8]
- The fade is linear (mode 0 of the fade step 0x5fd520 in the controller update, on the unscaled frame dt): contribution moves by (target − start) / Fade Time × dt, and the fade is done when it reaches the target, not when the elapsed fade time reaches Fade Time; the controller is removed on the next update. [ORACLE s2g1 cw16]
- At 0 the controller ends (flag 8) and the channel stops.
- The channel volume follows the music controller's contribution (0 below 0.01), read from the chore channel's 0x9d69d0. [INF] [EXE 0x9d69d0]
- The new channel fades in over the same Fade Time when it is > 0: `PlaybackController::FadeIn(Fade Time, 0)` (0x5fd080, called at 0x78ea48 when the track's +0x40 > 0, else `Play` 0x5fc2d0). [EXE 0x5fd080, 0x78ea48, 0x5fc2d0]
  Contribution rises linearly from 0 and the channel volume (Volume × contribution) with it, so a change of track crossfades.
- Ep102 `cs_reubenFalters_1` (Fade Time 0.667 s, a transient key) starts `mus_actionSuspense3section` at volume 0 and reaches 0.3 after 0.69 s. [ORACLE ep102 cs_reubenFalters_1]
- With Fade Time 0, `cs_sorenHall_9`'s `mus_oak3section` starts at its volume at once. [ORACLE ep102 cs_sorenHall_9]
- A track replaced with Fade Time 0 gets the Telltale stop, which on a music event with `Stop Trigger` only sets that parameter, so the event plays its own ending.
  Ep102 `cs_sorenHall_9` keys `mus_mapRoomEnter` and 0.73 s later `mus_oak3section`, and the exe sends no stop and no volume change to the first. [ORACLE ep102 cs_sorenHall_9]
  FMOD 1.06 plays it on for about 35 s to its loud last phrase and end (Stop Trigger = 1 at 0.97 s). [ORACLE fmod]

### Reverb [EXE 0x791b60, 0x7928d5, 0x78dcc0]

- `Sound Reverb -`: the snapshot plays with Intensity = min + (max − min) × Intensity.
- The interface used is the bottom scene's reverb interface (0x791b60, called from the sound frame 0x7928d5 with the same scene as the listener update 0x78dcc0).
- The scene keeps that agent's Symbol at +0x3c8 (the listener interface is +0x3d0).
- An episode has one per scene; when the bottom scene has none (and the camera sets no override), the playing reverb snapshot stops.
- The exe starts `snapshot:/102 Reverbs/magnusVillage` as Ep102 `adv_magnusCourtyard` opens, and its free walk keys `magnusCourtyardFreewalk` (wet −12.3 dB, dry −20 dB, high cut 760 Hz). [ORACLE ep102 adv_magnusCourtyard]

## Latency [ORACLE fmod]

- GameApp.exe never calls `System::setDSPBufferSize`. [EXE]
- FMOD 1.06's default DSP ring is 1024 × 4 frames, read from the game's `fmod.dll`. [LOCAL research/2026-10-10/sp3d/oracle/dspbuf.py]
- FMOD 1.06's output ring is 4096 frames (85.3 ms at 48 kHz), so commands are heard that long after their game time. [ORACLE fmod]

## 3D [EXE]

FMOD's side of 3D events is in [fmod-runtime.md](fmod-runtime.md) "3D events".

- **FMOD calls:** `EventInstance::set3DAttributes` is called from `EventChannel` (0x9d98a0, vtable slot 20; 0x9dac0e at the channel's start), only when `EventDescription::is3D`. [EXE 0x9d98a0, 0x9dac0e]
  The attributes are all zero except the position (forward, up and velocity zero: 0x9d98e5). [EXE 0x9d98e5]
  `Studio::System::setListenerAttributes(0, …)` (0x9e2700) gets the position, forward = q·(0,0,1), up = q·(0,1,0) and zero velocity. [EXE 0x9e2700]
  Positions are the Telltale world's, unconverted.
  The low-level `ChannelControl::set3DAttributes` is the legacy `Sound3d` module's (low-level sounds); S1's chores use events.
- **Which position:** a channel's record holds an agent (params +0x2c) or an explicit position (+0x74 flag, +0x60). [EXE 0x9d6940, 0x9d6e50, 0x7b0ca0]
  Each frame (0x9d6940; 0x9d6e50 at the start) the position is that agent's node world position, sent when it moved more than 1e-3 (distance² > 1e-6, 0x7b0ca0).
  Chore sounds and voices (SoundEventData/LanguageRes, 0x7b1c90 via 0x7afa60) use the chore agent's scene agent. [EXE 0x7b1c90, 0x7afa60]
  Event emitters use their own agent; the emitter path's record is not traced to the field. [INF]
  Music, ambience and snapshots have no agent, so their events sit at the world origin.

### The listener [EXE 0x78dcc0, 0x49a740, 0x499cf0, 0x49aa10, 0x675830]

- The listener updates in 0x78dcc0, each sound frame after the channels, on the bottom scene.
- Listener agent: the camera's `Audio Listener Override`, else the scene's override (+0x154, no Lua API sets it), else the listener interface agent's `Sound Listener - Listener Agent`, else the camera agent (0x49a740).
- The camera is the bottom scene's (`Scene::GetCamera` 0x499cf0: a chore's Active Camera, else the Lua camera layer's top).
- Player origin: the camera's `Audio Player Origin Override`, else +0x158, else the interface's `Sound Listener - Player Origin`, else none (0x49aa10).
- A move of more than 1e-2 (distance² > 1e-4) or a rotation component change over 0.001 updates the listener.
- With `Sound Listener - Max Move Distance Before Lerp` > 0, a longer move glides over 0.25 s (real time, dt capped at 0.05 s; position lerp, rotation blend 0x675830); otherwise it snaps.
- In Ep101 every listener interface leaves all three empty or 0, except `audio_listener_interface_adv_townFair` (Listener Agent = `Jesse`). [LOCAL]
  15 Ep101 chores key `Listener Agent` (wilderness burning costume, nether station, hall backstage, shady deal…).
  No camera sets either override.

### Player origin [EXE 0x7a63c0, 0x9da4a0]

- On the audio thread, for each position (0x7a63c0), unless the event's user property `IgnorePlayerOrigin` is set (0x9da4a0; S1's footstep events), the position moves to listener + normalize(position − listener) × |origin − position|.
- So the sound is heard from the camera's direction at the player's distance.
- No Ep101 scene sets an origin. [LOCAL]

### Property names [LOCAL]

- These exe strings are CRC64-checked against the props: `Sound Listener - Listener Agent` (f9f63d1837f89571), `- Player Origin` (efb56c4c46135577), `- Max Move Distance Before Lerp` (d2ce4d7bc971e3f2).
- The emitter's `Min/Max Distance (Legacy)`, `Play in 3d (Legacy)` and `Show 3d Spheres` are for low-level sounds and the editor.

### Ep101's 3D events [LOCAL]

- Ep101's 3D events are mostly scene emitters: the temple interior's four torches (`sfx_TempleInt_Torch_lp`–`lp4` on `fx_torchFireEmitter*`), redstone torch, lamp and enchanting table.
- The town fair has `ChickenBooth_distance` (trap-door booth), `mus_DJsearch` (DJ booth) and `RainbowBeaconMixed`.
- The hall backstage has two waterfalls.
- The wilderness has five pigs, the burning tree, `obj_wildernessBushReuben_chicken` and the dragon wings' `sfx_smolder_burn_costume_lp`.
- Footsteps, `sfx_slime_bounce` (`obj_blockSlime`) and the iron golem's chore sounds are 3D too.

## Footsteps (Footsteps2) [EXE] [ORACLE ep102 adv_magnusCourtyard]

- **Who:** every agent whose props inherit `module_footsteps2.prop` (`character.prop` and the zombie, pigman and creeper props) gets a Footsteps2 at agent setup (0x805810, from AgentModules_Setup 0x56ea89, just before the WalkAnimator). [EXE 0x805810, 0x56ea89]
  It is a Periodic (ctor 0x8051f0, vtable 0xc58a44, Update slot 1 = 0x804fb0), so it updates in the frame's Periodic step, newest first, before the render step poses the skeletons: it reads the last drawn pose. [EXE 0x8051f0, 0xc58a44, 0x804fb0]
- **Keys** (callbacks registered in 0x805450): [EXE 0x805450]
  - `Footsteps2 - Min Height` → +0x10 (module 0.05);
  - `- Max Height` → +0x14 (0.075);
  - `- Volume` → +0x18 (module 1.0, `character.prop` 0.5; chores key it, e.g. the treehouse's Olivia 0.0 then 0.2);
  - `- Selected Footstep Bank` → +0x20 (Symbol);
  - `- Foot Nodes` → monitors (`character.prop`: `heel_l`, `heel_r` by Symbol);
  - `- Default Footstep Bank` → +0x38;
  - `- Footstep Banks` → map at +0x6c (Symbol → FootstepBank).
- A Foot Nodes change rebuilds the monitors (0x804fe0), one per node the agent has (0x4eeed0), each starting down. [EXE 0x804fe0, 0x4eeed0]
- **Step detection** (0x804b10, per monitor): nothing happens while frame dt × the agent's scene time scale (agent +0x54 → +0x20) < 1e-6. [EXE 0x804b10, 0x4ebdf0]
  The foot's world position is taken into the agent node's world frame (conj(q)·(p − t), 0x4ebdf0), and h is its y.
  A down foot goes up when h > Max Height; an up foot steps when Min Height > h: it goes down and plays (0x804940) at the foot's world position.
  Detection samples once per frame, so at a low frame rate (about 25 fps under the debugger) the exe misses short heel dips. [ORACLE ep101 treehouse]
- **Bank and event** (0x8046a0): the Footstep Banks entry of the selected Symbol when the map has it, else the default bank. [EXE 0x8046a0, 0x805bd0, 0x6c56a0]
  With a walk-box material other than 1 (the scene's `Footstep Walk Boxes` triangle under the agent, 0x805bd0 / 0x6c56a0; 1 without one), the bank's `mMaterialMap` entry is used, falling back to material 1.
  Material 1 plays the bank's `mEventName`.
  An event Symbol of 0 plays nothing: Griefer6/7/11 in the Magnus courtyard step every 0.2 s in the exe but have empty banks.
- **The material** (0x804940): from the agent node's world position (0x4eba70, the agent root, not the foot), the walk boxes' nearest-point query runs (0x6c50b0 with radius 0.1 and height −1). [EXE 0x804940, 0x4eba70, 0x6c50b0, 0x804ab1]
  Only when that lands exactly on a tri does FindTri (0x6c56a0) pick the tri there, whose first field (`mFootstepMaterial`, tris of 0x8c bytes at walk boxes +0x28) is the material (0x804ab1); otherwise the material is 1.
- No bank in Ep101 or Ep102 has material entries, but Ep105–108 scenes carry `<scene>_Footsteps.wbox` (the scene agent's `Footstep Walk Boxes`) and banks with them. [LOCAL]
  Ep107's Jesse/Ivor/Petra map material 17 (glass) to `fs_glass_*` and 3 to another event, so in Harper's lab and the headset scenes their steps are glass.
  `Town Excavated - Freewalk` plays `fs_glass_Jesse`/`fs_glass_Ivor` in the lab shots and `FS_Zombie-Grass` for ZombieJesse in the town. [ORACLE ep107 BadlandsTownExcavated]
- **Play** (0x804811–0x8048e8): a one-shot through the sound system with the module volume (play params +0x24), the agent's scene and the foot position (3D only when the event is; S1's FS events carry `IgnorePlayerOrigin`). [EXE 0x804811–0x8048e8]
  The handle is dropped at once (0x8048e1), so nothing stops it. [EXE 0x8048e1]
- **Checked** with breakpoints at 0x804f74 and 0x8047ac in the Magnus courtyard opening (debug entry) and the treehouse opening. [EXE 0x804f74, 0x8047ac]
  Magnus courtyard: Griefer5 plays `FS_Stone_Walk_multi_03` (its scene default bank) at 0.5 every 0.2 s, heels alternating, and Jesse's free-walk steps play `FS_Stone_Walk_multi_01`, material 1. [ORACLE ep102 adv_magnusCourtyard]
  Treehouse: Jesse, Olivia and Reuben step with volumes Jesse 0.2, Olivia 0.0 then 0.2, Reuben 0.5. [ORACLE ep101 treehouse]
- A new monitor starts down, so a foot first has to rise above Max Height before it can step. [EXE 0x8050fd]
- The step detection's paused-scene test (frame dt × scene time scale below 1e-6) is at 0x804b4b. [EXE 0x804b4b]

## Pause [EXE]

- The game pause has no audio code of its own: `Pause(true)` sets the paused scenes' time scale to 0, and the pause menu hides them.
- **Music and ambience** (managers 0x799610 / 0x799180, each sound frame): [EXE 0x799610, 0x799180, 0x4949e0]
  - a track pauses while its scene's time scale is exactly 0, or while its scene is not the bottom scene (`SceneGetBottomScene` 0x4949e0, the first visible active scene);
  - otherwise it resumes in place: nothing is stopped, restarted or faded;
  - volume and parameters keep updating while paused (0x78f820); [EXE 0x78f820]
  - ambience timers freeze while paused: the scheduler (0x9dea00) holds them. [EXE 0x9dea00]
- **Pause-menu music:** under the menu, `ui_bgMusic_menuPause` (render priority −1) is the bottom scene, so its music plays.
- **When a music track's scene goes:**
  - with `Sound Music - Don't Drift Across Scene Loads` set, the channel fades or stops;
  - without it, the channel becomes an orphan that a later track with the same event adopts, and the next new music channel stops all orphans.
  - Adoption (0x7936e0) takes the orphan's channel and pause state, and its orphan flag comes along, so the next new channel stops the adopted track too. [EXE 0x7936e0]
- Ep105's throne room night music (`Don't Drift` false, Play true, volume 0.167) gets no stop and no volume change when `LoadScript("NewWorld.lua")` opens adv_newWorld, and its channels go on unpaused. [ORACLE ep105 throne room night to adv_newWorld]
  So a fight's music plays on into the next scene until that scene starts music of its own, which then fades it out over its Fade Time.
- `SoundStartMusicDriftForSceneChange(scene)` takes the scene handle Game.lua's EndScene passes (`mScene`, from SceneFind), not a name. [LOCAL Game.lua]
  A scene change from a dialog's `Game - Load Script On End` therefore lets the old music play on until the next scene's new track fades or stops it.
- **Event emitters, chore sounds and voices** pause when their bound scene's time scale is below 0.01.
- **Snapshots** never pause (`EventSnapshotChannel` pause slot 0x43e100 is a no-op), the reverb snapshot included. [EXE 0x43e100]
- `SoundStartMusicDriftForSceneChange` (0x773a80 → 0x7935f0) sets the scene's music track to drift (+0x3c) until the scene is gone. [EXE 0x773a80, 0x7935f0]

## Preloading [EXE 0x523060, 0x79ad30, 0x79f150]

- The game's preload package loads the sample data of the sound events in its window: `QueueSoundEventDataForPreload` (0x523060) → the pump (0x79ad30) → `EventDescription::loadSampleData`.
- It pre-opens the voice lines' SoundData (0x79f150).
- FMOD streams are never preloaded.

## Streamed sounds [ORACLE fmod]

- A streamed waveform is one with WAIB loading mode 2; see [fmod-bank.md](fmod-bank.md). [LOCAL]
- Each FMOD stream instance has its own decoder, so sounds playing the same streamed waveform at different positions do not share a read position. [INF]
- FMOD 1.06 holds a streamed sound that is not ready and plays it from its position when it is: a streamed stinger's timeline held about 0.2 s at its start. [ORACLE fmod]

## Montage dig sounds [LOCAL]

- The collectathon scrubber chores key `audio_event_emitter_Punch`'s `Sound Event Emitter - Event Name` / `- Play` / `- Volume` directly (CRC64 `1f371fd7af0a33e4`, `f557bb62ada9d56c`, `50ba87b892893148`).
- No Lua and no material parameter is involved; the dig events expose only `LowPass CutOff` and `Pan`.
- Per beat:
  - `collectaton1_1` (sand blocks) → `DIG_source_multi_stone`;
  - `collectaton2-2_1` (stone, with the pickaxe) → `DIG_source_multi_gravel` (`744eab47d7fa0851` = crc64 of GUID `{415d68d4-…}`, waveforms `source_dig_gravel1–4`);
  - `collectaton2-3_1` (sugar cane) → `DIG_source_multi_grass`;
  - `punchThatTree_2` → `DIG_source_multi_wood`;
  - `pickingUpFlowers_1` → `101 SFX/02_env_forestStage/PunchingBushes`.
- So S1 itself plays gravel on stone (and stone on sand).
- The emitter's Event Name callback (0x7ec3d0) and Play callback (0x7ed0c0) only store values. [EXE 0x7ec3d0, 0x7ed0c0, 0x797e60, 0x7ec6c0]
  The event is resolved later in the sound update (0x797e60 → 0x7ec6c0), so their order within a frame cannot swap events.
- Each scrubber has exactly one step-valued Event Name key.
- The game's own FMOD 1.06 resolves both GUIDs to the same paths, and every hit it renders matches the `source_dig_gravel1–4` / `source_dig_stone1–4` samples. [ORACLE fmod]
- Gravel is what Minecraft uses for dirt, so the stone beat sounds like dirt.
  `DIG_source_multi_stone` is Telltale's general block-building sound (28 S1 chores), and `_sand` is used only for real sand (6 chores).
- Open: whether the exe fires a keyed `Play` pulse that a scrubber time jump crosses. [INF]

## Preloading

- S1's preload package queues the sound event data of a chore's sound resources (`QueueSoundEventDataForPreload`, 0x523060) and opens their voice lines; the SoundData pump (0x79f150) loads them. [EXE 0x523060, 0x79f150]
