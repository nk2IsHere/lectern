# SP3d research: the Telltale → FMOD bridge (treehouse D1)

Research subagent report, to be saved by the executor (subagents can't write report files). It closes REPORT-audio.md open question 3 (engine semantics). Everything was read from `GameApp.exe` (S1) using the full `.text` listing. Game-derived outputs and helper scripts are off-repo in `/Volumes/external/mcsm-data/research/2026-10-10/sp3d/bridge/`.

Tags:
- **PROVEN**: read from code (address given) and, where stated, checked on slice data.
- **INFERRED**: consistent with code and data, but one link was not traced.

## Summary: the rules

1. **Architecture (PROVEN).** Game code never calls FMOD directly.
   - A main-thread `SoundSystemInternal` scheduler keeps one *channel state* per playing sound and recomputes it every frame from a `PlaybackController`.
   - Dirty fields go as messages to an audio thread: `PlaySoundEventData`, `StopChannel`, `PauseChannel`, `ChangeChannelParameter` (id 1 = time, 2 = volume, 4 = resync tolerance), `ChangeChannelEventParameter`, and others.
   - On the audio thread, `EventChannel`, `EventDialogChannel`, `EventSnapshotChannel` and `AmbienceChannel` objects call FMOD Studio.
2. **Chore sounds start on block entry (PROVEN).** This covers SoundEventData, LanguageRes voices and SoundEventSnapshotData.
   - A sound starts when the parent chore's time t satisfies `start ≤ t < end` and the chore's effective contribution is > 0.
   - Each block triggers once. The block index stays remembered until t leaves the block, so a sound never retriggers inside one block.
3. **Start offset (PROVEN).** The desired start position is the resource controller's time, `Time(t)·mResLength`.
   - The audio thread seeks only if that value is > 0.5 s (the resync tolerance) and > 0.1 s, and the event is longer than 0.5 s. Otherwise the event starts at 0.
   - So a block that starts up to 0.5 s before 0 plays from its beginning; one that starts earlier seeks.
4. **Chore sounds stop (PROVEN).**
   - SoundEventData and LanguageRes are **not** stopped at block end; one-shots run out.
   - SoundEventSnapshotData **is** stopped when t passes the block end.
   - All three stop when the resource controller stops or is deactivated (chore end or kill).
   - All three also stop when t jumps back before the block start, or when the controller is paused while t is outside the block.
5. **What a stop does on the audio thread (PROVEN).**
   - A one-shot event with less than 0.5 s left is allowed to finish.
   - Otherwise, if the event has a `Stop Trigger` parameter, it is set to 1.0 and the event is **not** stopped.
   - Otherwise, cue 0 is triggered if there is one; failing that, `stop(ALLOWFADEOUT)`.
   - `IMMEDIATE` is used only for a paused channel, or for a one-shot during an audio-thread stall.
   - Snapshots always stop, because their `IsLooping` is true.
6. **Volume (PROVEN).** It is linear and multiplicative, applied with `EventInstance::setVolume`.
   - `vol = ctrl.soundVolume × contribution_eff × ChoreVolumeSlot × LangResVolume × scale × 10^(SoundData dB/20)`, and `vol < 0.01` becomes 0.
   - `contribution_eff` is the resource's contribution curve times every parent contribution. If it is still 0 at a block start, the engine looks ahead 1/30 s and 1/15 s.
   - The audio side multiplies in its own dB fades, as `10^(ΣdB/20)`.
   - "Lang Respect Volume Contribution" is dead in this exe: its flag is written but never read. Contribution therefore always applies to voices.
7. **Event parameters (PROVEN).**
   - Every control curve on the chore resource becomes a parameter of the same Symbol, except `time`, `contribution`, `LangRes Volume`, `Stop Trigger` and `LangRes Trigger`.
   - Curves are evaluated at **chore time**, each frame, sent only when they change, and passed raw (no scaling). An empty curve sends 1.0.
   - The audio thread matches by Symbol (case-insensitive) against the event's game-controlled parameters, so `pAN` drives `Pan`. Unknown names are ignored.
   - `Audio Logic Properties` and `Audio Agent Properties` (Set<Symbol>) add parameters. Their values are the same-named float properties of the `logic_game` agent and of the chore agent, respectively.
8. **Voices (PROVEN).**
   - A LanguageRes plays through the SoundEventData path, so rules 2–7 apply as-is.
   - The event is the agent's `Voice Speaker - Dialog Event`. `- 3D Dialog Event` is used only when the resource's `Sound Data: Play in 3d On Chore Agent` is set.
   - The voice file is supplied as the programmer sound (FMOD callback type 8).
   - No code ever writes `LangRes Trigger`, so it stays at its FMOD default of 0.
9. **Event emitters are edge-triggered (PROVEN).**
   - A change of `Play`, `Event is Looping` or `Event Name` marks the emitter dirty.
   - When processed: if looping or Play is false, all its instances stop. If Play is true, a new instance starts on a fresh PlaybackController. The controller's length is the event length, and it loops if `Event is Looping` is set.
   - `Volume` becomes the controller's contribution, so it is a linear gain, updated on every change.
   - Every other float property of the emitter agent becomes an event parameter of the same name. Volume and Min/Max Distance are excluded.
   - The sound stops when Play goes false, or when a non-looping controller reaches its end.
10. **Music interface (PROVEN).** There is one track per music agent.
    - The desired event is `Event Name` while `Play` is true, otherwise nothing.
    - When the desired event changes, the old channel gets `FadeOut(Fade Time)` if Fade Time > 0, otherwise `StopChannel`. On events that have it, `StopChannel` sets `Stop Trigger` to 1.
    - The new event starts immediately from 0, with no fade-in.
    - Every frame:
      - the volume is set to `Sound Music - Volume` (linear);
      - `Event is Looping` sets controller flags 0x8040;
      - every non-module float property of the agent (SECTION, Stop Trigger, track N vol, …) is sent as an event parameter.
11. **Ambience interface (PROVEN).**
    - `Play` plus `Definition` start an `AmbienceChannel`. `Volume` is a linear gain on all its sub-events, applied every frame.
    - Each EventContext has a timer that starts at 0. On every expiry the engine rolls `chance ≥ U·100`:
      - **Success:** pick a volume U(volume dB range). Keep a running instance with a dB fade over U(fade range), or start a new one with every game-controlled parameter randomized in [min, max]. The next timer is U(play range).
      - **Failure:** stop the instance; the next timer is U(silent range).
    - The RNG is xorshift128.
12. **Reverb interface (PROVEN).**
    - The scene's reverb snapshot is the active camera's `Audio Reverb Event Snapshot Override` if set (no slice camera sets it), otherwise the reverb-interface agent's `Sound Reverb - Snapshot`.
    - It plays uncontrolled. Its `Intensity` parameter is min + (max − min) × `Sound Reverb - Intensity`, re-read every frame.
    - A change of name stops the old snapshot and starts the new one.
13. **Snapshot emitters (PROVEN).** They use the emitter logic with looping forced on (a 0.5 s looping controller).
    - `Active` plays the role of Play.
    - `Intensity` (0..1) becomes the controller contribution, which sets FMOD `Intensity` to min + (max − min) × vol.
    - For all four slice snapshots that range is 0..100, so FMOD Intensity = 100 × intensity, with values below 0.01 becoming 0.
14. **Scene Audio Master/Music/SFX/Voice/Ambient (PROVEN).** These only feed the user-bus volumes in low-level (non-Studio) mode.
    - In Studio mode, user buses 0 and 1 get one pref value each (globals 0xd89260 / 0xd8926c) and the other buses get 1.0 (`0x78dad0`).
    - Every value involved is 1.0 in the treehouse, so none of this has any effect there.
15. **Property tracks before their first key (PROVEN for SoundEventName, via `0x8b080e` → `0x8b0ca8`, and for bool, per SP3c).** A track outputs its first key's value before that key's time.
    - So in D1, the music, the jesseTreehouse reverb and the SFX Mix EQ High snapshot are on from frame 0 of `cs_treeHouse_1`, not from their first key times.

---

## 1. Architecture

**Main-thread per-frame order (`0x792770`), PROVEN:**
1. Read messages from the audio thread (`0x790080`).
2. Process the dirty property-module lists: Sound3d, snapshot emitters and event emitters (`0x797820`, `0x797b40`, `0x797e60`).
3. Update the ambience manager (`+0x24`, `0x799180`) and the music manager (`+0x44`, `0x799610`).
4. Run block watchers for all scheduled chore sounds (`0x78ed50` → `0x7b1650`).
5. Update every channel state (`0x78f410` → `0x9d7110`).
6. Update the reverb (`0x791b60` in Studio mode, `0x9d5b30` otherwise).
7. Update user buses (`0x78dad0`).
8. Flush dirty channel fields as messages (`0x78f570`).

**Classes (RTTI):**

| Class | Vtable |
|---|---|
| `AudioThread::EventChannel` | `0xc640bc` |
| `EventDialogChannel` | `0xc6412c` |
| `EventSnapshotChannel` | `0xc6419c` |
| `AmbienceChannel` | `0xc64304` |

The audio-thread message handler table is at `0xc64450`. Its main entries:

| Message | Handler |
|---|---|
| PlaySoundEventData | `0x9e2070` |
| StopChannel | `0x9e20b0` |
| ChangeChannelParameter | `0x9e22f0` |
| ChangeChannelEventParameter | `0x9e2160` |

**Main-thread channel state (setters `0x7b0950`..`0x7b0fc0`):**

| Offset | Field |
|---|---|
| +0x04 | dirty bits: 1 play, 2 stop, 4 time, 8 volume, 0x800 pause, 0x1000 looped, 0x800000 tolerance |
| +0x10 | desired time |
| +0x14 | predicted time |
| +0x18 | volume |
| +0x20 | resync tolerance |
| +0x24 | stopped |
| +0x25 | paused |
| +0x26 | looped |
| +0x78 | dirty parameter names |
| +0x8c | parameter map |
| +0x9c | record |

**Record (0x1f8 bytes, constructor `0x9d7b70`).**
- The play parameters start at +0x8:

  | Param offset | Field |
  |---|---|
  | +0x30 | resource controller (rc) |
  | +0x34 | rc.parent, the chore controller (`0x7b1c90` via `0x40aab0`) |
  | +0x38 | ChoreResource |
  | +0x68 | volume scale, default 1 |
  | +0x6d | is-language flag |
  | +0x6f | uncontrolled flag |
  | +0x78 | blocks |
  | +0x88 | play immediately (scheduler entry) |
  | +0x89 | stop at block end (scheduler entry) |

- Named slots: "volume" at +0x98 and "LangRes Volume" at +0xb8, then pan, Surround Direction, Surround Extent, LFE Send, pitch, Reverb Wet Level, and Low/High Pass Filter Cutoff.
- Generic curve-to-parameter slots live at +0x1d8; the static logic/agent parameter map at +0x1e8.

Messages are queued per frame and handled asynchronously on the audio thread. A deterministic port can apply them on the same frame (INFERRED).

## 2. SoundEventData chore resources

**Instancing (PROVEN, `0x7afa60` = SoundEventData meta-op 3).**
- `0x7b1c90` builds the parameters from the ChoreResource, the scene agent, rc and the event name.
  - Blocks are copied as (mStartTime, mEndTime) pairs from `mBlocks` (`+0x8c` / `+0x94`, stride 0x14).
  - The play-immediately and stop-at-block-end flags are both 0 (`0x7b1cd5`).
- The result is scheduled through `0x524300` → `0x791790`. Disabled resources are never instanced (`0x6ed24f`).
- `0x791790` binds:
  - `contribution` to rec+0x90 and `LangRes Volume` to rec+0xb8;
  - every other curve to a parameter slot at rec+0x1d8, except names filtered by `0x7af8a0` (time/contribution/LangRes Volume) and by `0x7b1f10` (Stop Trigger / LangRes Trigger; table `0xe0d5f8..0xe0d608`);
  - an rc stop callback, `0x7b19b0` on `rc+0x90`.

**Block watcher (PROVEN, `0x7b1650`, runs every frame).**
- It returns early if rc is not ACTIVE (0x1000000).
- It also returns if the chore's time-scale object (root controller `+0x7c` → `+0x20`; INFERRED to be the scene time scale) is ≤ 0.01.
- Otherwise, with t = chore controller `+0x18` and c = chore controller `+0x1c` (effective contribution), it loops over the blocks:

```
for each block i:
    if start ≤ t < end and c > 0:
        if i not in triggered:
            triggered[i] = StartChannel()                      // 0x791150
    elif i in triggered:
        if channel gone:
            erase
        elif start > t or paused or (stopAtBlockEnd and t > end):
            Stop(); erase                                      // 0x7b0950
```

**Channel update (PROVEN, `0x9d7110`, at start and then every frame).**

```
speed  = timeScaleObj(rc)?.+0x20 ?? 1                    // 0x5fcf30
paused = parentPaused || rc.flags & 0x20
vol    = rc.+0x24                                       // sound volume, default 1 (0x5fc8e0)
       × contribFactor()                                // 0x9d69d0
       × slot("volume")                                 // 0x9d7610: curve at chore time, empty → 1,
                                                        //   × chore-level "Chore Volume"/"Chore Sfx|Language Volume" (0x791560)
       × slot("LangRes Volume")
       × params.+0x68
volM   = vol × 10^(0.05·"Sound Data: Volume dB")         // 0xa039b0; key absent → ×1
tol    = (0.9 ≤ speed < 1) ? 0.625/speed : 0.5           // 0x7b0c50; only ever raised
if speed < 0.01: paused = true
SetVolume(volM < 0.01 ? 0 : volM)                        // dirty if |Δ| > 1e-6
UpdateEventParams()                                     // 0x9d6e50
if !(rc.flags & 0x8000): SetTime(rc.+0x18, force)        // force = flag 0x100000 || paused; 0x7b0ae0
SetPaused(paused)
if !rc.ACTIVE: Stop()
```

- **contribFactor** is rc's effective contribution (`+0x1c`). If that is 0 and rc time is < 1/15 s, it returns curve(t + 1/30) when |curve(t + 1/30) − curve(t + 1/15)| ≤ 1e-6 (`0x9d6a10`..`0x9d6aa5`).
- **SetTime** dead-reckons the predicted time in real time. It resends the time only when forced or when |pred − t| ≥ tol.

**Audio-thread start (PROVEN, `0x9dbcc3`..`0x9dbd66` → `EventChannel::Play` at `0x9dab80`).**
- The offset is `(desired > tol && desired > 0.1 && len > tol) ? desired : 0`. The engine calls `setTimelinePosition(ms)` only when the offset is > 0.
- If the offset is past the event's length, the channel doesn't play (jump-table state, INFERRED to mean "finished").
- It then sets all parameters, `setVolume(10^(ΣdB/20) × vol)`, `setPaused`, and calls `start()`.
- After start, an `EventChannel` never seeks: its slot +0x18 is a no-op (`0x894280`), and nothing in the sound code calls slot +0x60.

**Stop (PROVEN).**
- `StopChannel` (`0x9e20b0`): `ringOut = !IsLooping() && tol > len − pos`, where IsLooping is `!isOneshot` (`0x9d9c30`). If `immediate || !ringOut`, it calls `Stop(false)`.
- `Stop(false)` (`0x9d99a0`):

```
if immediate:                 stop(IMMEDIATE)
elif has param "Stop Trigger": setValue(1.0)      // no stop() call
elif has cue 0:               trigger()
else:                         stop(ALLOWFADEOUT)
```

- `immediate` (`0x9db6d0`) means the channel is paused, or it's a one-shot while the stall flag `0xe206d4` is set. That flag is set when the main-thread heartbeat times out (`0x7a8ad7`).
- A near-zero volume message is ignored for a one-shot that is ringing out (`0x9e234b`).

**Parameters (PROVEN, `0x9d6e50`, every frame).**
- Curve slots are evaluated at chore time (`0x9d7610`); an empty curve gives 1.0. Changes go on the dirty list via `0x7b0fc0`.
- `Audio Logic Properties` reads floats from the agent named `logic_game`, found by Symbol through `0x4ec9d0`. That this is the Lua `LogicSet` store is INFERRED.
- `Audio Agent Properties` reads floats from the chore's scene agent.
- Both go into the static parameter map (`0x9d6c30`). If a key is missing nothing is sent, so the FMOD default stays.
- On the audio side (`0x9da3c0`), `getParameterByIndex` runs over the event's type-0 (game-controlled) parameters and matches `Symbol(desc.name)`, i.e. crc64 of the lowercased name. The value is set raw.

**Not used by events:**
- the Time curve, except as the start offset;
- the named pan/pitch/LFE/filter slots, which are only for low-level SoundData (`0xa04000`).

## 3. LanguageRes (voice)

**Path (PROVEN).** `0x626e20` is the LanguageRes meta-op 3.
- It gets the event name from `0x7afe90`:
  - normally the agent's `Voice Speaker - Dialog Event` (`0xdd5500`);
  - `- 3D Dialog Event` (`0xdd5508`) if the resource property `Sound Data: Play in 3d On Chore Agent` (`0xe022a0`) is true and the 3D name is non-empty.
- `0x7afd10` resolves that name to a SoundEventData. Then **SoundEventData's meta-op 3 is called with the LanguageRes info block** (`0x62790f`..`0x62796d`).
- So voice timing, stopping, volume and parameters follow section 2 exactly, using the resource's own blocks and curves.
- Inside `0x7afa60`, a LanguageRes object sets params+0x6d = 1 (the language volume slot) and attaches the voice data (`0x6262e0`). The result is an `EventDialogChannel`.

**Programmer sound (PROVEN).**
- The callback `0x9da2f0` answers CREATE_PROGRAMMER_SOUND (type 8) for dialog channels (channel type 4) with the line's sound (`0x9d9d90`). It also handles type 0x10.
- `LangRes Trigger` only ever appears as a reserved name, so the instrument on [0, 1) plays from the start of the event.

**Volume (PROVEN).**
- `contribution × LangRes Volume`, with the curve read at chore time. It is linear and may exceed 1 (e.g. 1.4).
- The pref flag behind "Lang Respect Volume Contribution", byte `0xdd3ccc`, is written by `0x402f30` and never read.

**Langs curves (PROVEN from the rules plus data).**
- `Langs EQ Low/Mid/High`, `Langs Low Pass` and `Langs Reverb` match Character 2D parameters.
- `pAN`, `pitch`, `Surround *` and the filters don't match anything on that event. Character 2D's pan parameter is `Langs Pan`, which no D1 resource keys.

**End (PROVEN).**
- A voice runs until its sound ends.
- A chore stop or end sends `StopChannel`, but the line rings out. Blocks equal mResLength, and the wav files are only 0–51 ms longer, so less than 0.5 s remains.

## 4. SoundEventSnapshotData (PROVEN)

- `0x7b0370` builds the same parameters but with **stop-at-block-end = 1** (`0x7b0409`), and schedules them as in section 2.
- FMOD `Intensity` = min + (max − min) × volM, where volM is contribution × the other factors (`0x9da5d0`, reached via the snapshot's slot +0x54, `0x9da8f0`). There is no Time curve, so rc is time-synced to the chore.
- For `Reuben Verb` that means Intensity = 100 × contribution.
- `0x9da850` sets Intensity before `start()`.

## 5. Agent modules

**Callbacks (PROVEN).**
- Property callbacks fire only when the value actually changes. They mark the module dirty, and the SoundSystem update does the work.
- Registration addresses (dirty level in brackets):

  | Module | Registration | Handlers |
  |---|---|---|
  | Event emitter | `0x7ec9d0` | Event Name `0x7ec3d0` (3), Volume `0x7ecff0` (1), Looping `0x7ed060` (2), Play `0x7ed0c0` (2) |
  | Snapshot emitter | `0x7edc00` | Event `0x7edab0` (3), Intensity `0x7edf10` (1), Active `0x7edf80` (2) |
  | Music | `0x7ea590` | see below |
  | Ambience | `0x7eb3b0` | see below |
  | Reverb | `0x6b0520` | see below |

- Initial values are pushed when the agent is created; `0x42c6a0` is called after registration (INFERRED).

**Event emitter (PROVEN, processed in `0x797e60`).**
- Dirty level 3 stops all instances, then falls through to level 2.
- Level 2:
  - if looping or not Play, stop all instances (`0x797230` sets 0x8, "ended", on each controller);
  - if Play, start a new instance via `0x524360` → `0x52bbb0`.
- Starting an instance:
  - creates a new controller whose length is the event length (`0x7af820`: cached, or 1000 s plus an async query via `0x526810`);
  - sets the contribution to Volume if Volume < 1, sets looping flag 0x40, plays, and schedules it as play-immediately (`0x7b1b10`).
- Level 1, for each controller:
  - `0x7ed120` sends every float key on the agent, parents included, as an event parameter, and watches it for changes. Volume and Min/Max Distance are skipped.
  - It then calls `SetContribution(Volume)` and sets or clears looping.
- So Volume ends up as a linear gain through contribFactor.

**Music (PROVEN).**
- `Event Name` (`0x7ea020`) and `Play` (`0x7ea130`) push the desired event to the music manager (`0x522ee0` → `0x795c50`). `Volume` (`0x7e9f90`) and `Fade Time` (`0x7e9fb0`) only store values.
- Track update (`0x798c90`):
  - If the event changed or became invalid, the old channel gets `FadeOut(fade)` (`0x5fd110`) when fade > 0, otherwise `StopChannel` (`0x523990`).
  - A new valid event gets a new channel with a controller named `<agent> - Music` (`0x78e830`) and plays immediately.
- Per-frame refresh (`0x78f820`):
  - routes to bus `/Music`;
  - sends every float property that isn't a module key (filter `0x793a50`) as an event parameter;
  - applies `SetVolume(Music Volume)` and sets params+0x68 to the same value;
  - sets controller flags 0x8040 when looping.
- Cross-scene drift (`0x7936e0`) is irrelevant within one scene.

**Ambience (PROVEN).**
- `Definition` (`0x7eafe0`) and `Play` (`0x7eb110`) go to the ambience manager (`0x78fb20`).
- Every frame `0x78eb80` routes to bus `/Ambience` and calls `SetVolume(Ambience Volume)`.
- `AmbienceChannel::Play` (`0x9df150`) creates one slot per EventContext with its timer at 0. The scheduler of rule 11 runs in `0x9dea00`. `SetVolume` (`0x9de910`) is passed on to every sub-channel.
- EventContext fields:

  | Offset | Field |
  |---|---|
  | +0x18 | chance |
  | +0x1c | silent range |
  | +0x24 | play range |
  | +0x2c | volume dB range |
  | +0x34 | fade range |

  This matches the order in the `forestStage.ambience` type.
- Ranges are sampled as min + (max − min)·u, with u = xorshift128 output / 2³² (`0x9f1650`, `0x640aa0`).
- Parameters of a newly started instance are randomized the same way, over game-controlled parameters only, skipping reserved names (`0x7b1f50`).
- The RNG seed comes from a global RNG (`0x7a9459`), so runs aren't reproducible (INFERRED).

**Reverb (PROVEN).**
- `Snapshot` (`0x6b0430`) is stored at interface+0x8; `Intensity` is handled by `0x6b0410`.
- Every frame (`0x791b60`):
  - name = `0x49a530(scene)`: the camera override (`0x5f40f0`) if set, otherwise the interface snapshot;
  - intensity = the `Sound Reverb - Intensity` property of the agent named at scene+0x3c8;
  - same name as before → only the scale changes; a new name → stop the old snapshot and play the new one as type 4, uncontrolled (`0x791d4b`).
- An uncontrolled channel takes its volume straight from the scale (`0x9d7148`). For jesseTreehouse that gives Intensity = 30.

**Snapshot emitter (PROVEN).**
- Same as the event emitter, with looping forced to 1 (`0x7edc4f`), `Active` used as Play, and Intensity used as the contribution.
- The controller length is 0.5 s (`0x7b01a0`).
- Active going true→false stops the snapshot; false→true restarts it.

**Scene Audio floats (PROVEN).**
- `0x403950`, `0x403a50`, `0x403b50`, `0x403c50` and the Master callback `0x494270` only feed `0x78d980`.
- `0x78dad0` calls `0x78d980` only when neither +0x1c7 nor +0x1c8 (Studio mode) is set.
- That MCSM runs in Studio mode is INFERRED (see unknown 1).
- `SetAudioPrefs(1,1,1,1,1)` sets every Volume / Audio Mix pref to 1.0 (Project.lua line 153).

**Not needed for D1:**
- the listener: all events are 2D;
- footsteps: still not modelled. Only `Footsteps2 - Volume` is keyed (Olivia 0.0 at cs_1 6.554; Reuben 0.5 at cs_7 22.077);
- event preload;
- emitters that D1 never keys: the Reuben, Punch and Jesse event emitters, and the snapshot emitters SFX Mix EQ Low, MUS Mix EQ High/Mid and VOX Mix Vol Raise.

## 6. Treehouse D1 consequences

**Assumptions.**
- Absolute times come from SP3c run3: cs_1 at 0, cs_6 at 13.483, cs_5 at 20.483, cs_7 from 24.233 to 50.383.
- Property values persist after a chore ends (mcsm_runtime ruling). So music, ambience, the Amb emitter and the reverb carry on through cs_6, cs_5 and cs_7.
- The blocker chore has no audio.
- The full list of 85 triggers is in `bridge/d1_timeline.txt`.

| Abs (s) | Chore time | What | Parameters / volume |
|---|---|---|---|
| 0.000 | cs_1 0.0 | **mus_autoChickenFarm** starts at offset 0; Play, Event Name, Looping and Volume all hold their first keys from frame 0 | Volume 0.1333 (linear). `track 1 vol` = 1 (key at 5.401, held). track 2–4 vol = 0 and Stop Trigger = 0 (agent props). Skip Intro, Pan and LowPass CutOff at FMOD default 0. Controller loops. |
| 0.000 | cs_1 0.0 | **snapshot jesseTreehouse** on (keys at 3.681 / 3.752, held) | Intensity 30 |
| 0.000 → 8.259 | cs_1 | **SFX Mix EQ High** on (Active key at 2.254 held; off at 8.259) | Intensity 100 |
| ≈0.045 | cs_1 0.045 | **ambience forestStage** (Play False at 0.0 → True at 0.045); AMB_ForestWindLeaves starts on the first tick | Gain = Ambience Volume: 0 → 0.2578 at 0.309, held, then 0.0878 (8.344 → 9.061), held after. Context is 0 dB with chance 100, so it never goes silent. Timers are U(10, 15) s; the running instance is kept, or a new one starts. |
| 2.344 … 11.722 | cs_1 | 25 SFX one-shots at block starts, offset 0 | Gain = contribution (e.g. 0.2, 0.1316, 0.6). `pAN` / `LowPass CutOff` = 0. NV grunts take `Langs EQ *` at chore time (EQ High 0.8 at 4.625, 0.212 at 8.522). **logic_genderSFX = logic_game value: must be 0.0 for male Jesse [WRONG, corrected 2026-10-13: 1.0 is male, 0.0 female; see docs/formats/audio.md]; the FMOD default 1.0 is the female track.** |
| 6.030 | cs_1 | Olivia **367345665** (Character 2D) | gain 1.4 (LangRes Volume); Langs EQ, Low Pass and Reverb = 0 |
| 8.682 | cs_1 | **AMB_IntJesseTreehouse** (Amb emitter Play edge; looping; event name held from frame 0) | gain ≈ 0.049, rising linearly to 0.5 at 9.061, then 0.5 |
| 13.483 | cs_1 end | Every cs_1 sound still playing gets `StopChannel`; the voice rings out | — |
| 13.483 → 19.980 | cs_6 0 → 6.497 | **SFX Mix Vol** | Intensity 40 → 53.3 (linear) |
| 14.007 … 18.999 | cs_6 | 12 SFX one-shots; Olivia **367345666** at 14.230 and **367345667** at 18.075 | voices at gain 1 |
| 21.525 | cs_5 1.042 | Olivia **367345711** | gain 1 |
| 24.233 → 37.193 | cs_7 0 → 12.96 | **SFX Mix EQ High** | Intensity 56.7, ramping to 0 between 10.643 and 11.33 |
| 27.611 → 34.677 | cs_7 3.378 → 10.444 | **SFX Mix Vol** | Intensity ≈ 59.7, rising toward 100; ≈ 83.6 when it stops |
| 24.233 … 46.138 | cs_7 | 9 voices: 367345668 (24.233), 669, 670, 671, 675, **676** (37.082, gain 1.4667), 677, **678** (40.634, gain 1.6667), 679 (42.621; the chore end cuts its block at 26.1, but it rings out). 34 SFX one-shots, including Reuben's NV grunts. | Gain per contribution. `sfx_draw_sword_wood` starts at gain 0 and ramps up; NV_Reuben_DisagreeingOink_04 starts silent at 19.188 and fades in from 19.444. |
| 38.332 → 50.333 | cs_7 14.098 → end | **snapshot Reuben Verb** (SoundEventSnapshotData) | Intensity 5.43; its block end (33.07) lies past the chore end, so it stops at chore end |

## 7. Unknowns

1. **Studio-mode flag (INFERRED).** Nothing found writes scheduler byte +0x1c8. If it were 0, the legacy `ChangeReverb` path and the Scene Audio floats would apply instead. All the data points to Studio mode.
2. **logic_genderSFX value (INFERRED).** It comes from the `logic_game` agent. PlayerChoice.lua `OnLogicReady` sets 0 or 1 from save slot `Player Choice` (≤ 3 gives 0). Our runtime must supply 0.0 for JesseMale. [Corrected 2026-10-13: choices 1–3 are female, 4–6 male, so JesseMale is 1.0; the bridge reads logic_game's live value.]
3. **Time-scale object (INFERRED).** The object behind root controller +0x7c (→ +0x20) was not identified. It is 1 in normal play.
4. **Ambience sub-channel initial volume (INFERRED).** It is copied from the ambience channel's state (`0x792a00`), which was not traced field by field.
5. **Tolerance in the PlaySoundEventData payload (INFERRED).** I assume state +0x20 (0.5) arrives at audio-side +0x40.
6. **FadeOut curve shape (`0x5fd520`).** Not traced. It is unused in D1 (Fade Time = 0).
7. **Same frame vs next frame (INFERRED).** Whether a module change takes effect the same frame depends on update order outside the sound system, which I didn't trace. Use same-frame.
8. **Cross-scene music drift.** `0x7936e0` and `0x799610` were only partly read.

## Files (off-repo, `/Volumes/external/mcsm-data/research/2026-10-10/sp3d/bridge/`)

| File | Contents |
|---|---|
| `tool.py` | fstart / xref / callers over the listing (caches `asm.pkl`) |
| `d.sh` | wraps `sp2h/dis.py` with `names.tsv` (Lua registrations, Symbol globals, FMOD thunks) |
| `vt.py`, `rtti.py`, `rtti_sound.tsv` | vtable and RTTI listing |
| `fn_*.asm` | dump of every function cited; `fn_misc.asm` holds the small ones |
| `d1_audio.py` → `d1_audio.txt` | every audio resource and track in the D1 chores |
| `d1_timeline.py` → `d1_timeline.txt` | the trigger timeline |
| `scene_audio_agents.txt` | the scene's audio agents |
