# Pause and audio: what S1 does to music, ambience, emitters and chore sounds

Tags: [EXE addr] read in the GameApp.exe disassembly; [LOCAL] slice data or repo files; [INFERRED] when one link was not traced. Scratch (off-repo): `/Volumes/external/mcsm-data/research/2026-10-13/pause-audio/` (fn_799610, fn_799180, fn_798c90, fn_78f820, fn_9d7110, fn_796f00, fn_misc).

This corrects REPORT-pause (sp4e) lines 22, 35 and 48: "music and ambience ignore pause" was an inference, and it is wrong.

## Headlines

1. **The game pause has no audio-specific code.**
   - `Pause(true)` [LOCAL Game.lua:201] only calls `SceneSetTimeScale(scene, 0)`. `Menu_Open` then hides the paused scenes [LOCAL Menu_Pause.lua:183–218]. No pause-menu Lua touches sound.
   - There is no bus pause, mixer suspend or snapshot for the game pause.
   - The engine's `PauseSystem` (0x9e24c0: master `Bus::setPaused` and `System::mixerSuspend`) fires only on an OS suspend: WM_POWERBROADCAST → 0x403d50 → 0x5232b0.
2. **Music and ambience follow the bottom scene.**
   - Every sound frame, the music manager (0x799610) and the ambience manager (0x799180) pause the track of every scene that is not the bottom scene, or whose time scale is exactly 0.
   - They resume it in place when both conditions clear. Nothing is stopped, restarted or faded.
   - The bottom scene is the first visible scene in the active list, i.e. the lowest render priority (0x4949e0).
   - Under the pause menu the treehouse is both at time scale 0 and hidden, so its music (`audio_music_interface_adv_forestTreehouse`) and its ambience are paused. `ui_bgMusic_menuPause` (priority −1) becomes the bottom scene and plays.
3. **Event emitters and chore sounds pause through their controller's bound scene time scale.** The channel update (0x9d7110) pauses at S < 0.01. Hidden or bottom status does not matter for them.
4. **Snapshots never pause.** The `EventSnapshotChannel` pause slot is a no-op (0x43e100, `ret 4`). Snapshot emitters, chore snapshot resources and the uncontrolled reverb snapshot keep applying under the pause menu.
5. **The pause-menu music carries over between openings.**
   - When `ui_bgMusic_menuPause` is removed, its track is not stopped, because its "Don't Drift Across Scene Loads" is false. It becomes a paused orphan.
   - The next menu opening's track adopts it (same event), so the pause music continues where it left off.
   - This is a code path; it was not observed in the game.

## 1. Music manager (0x799610, sound frame step 3)

The sound main-thread update 0x792770 runs at frame step 4 (0x522f90; REPORT-engine Q1). That is before the scene processor (step 8) and the scripts (step 11), so it sees the previous frame's Lua state.

**Tracks.** There is one track per scene: a 0x48-byte entry in manager+0x0 [EXE 0x798c90, 0x795c50].

| Offset | Field |
|---|---|
| +0x0 | Key: the scene name Symbol (scene+0x38, 0x4941b0) |
| +0x8 | Scene priority (scene+0xb8, 0x4941c0); entries are sorted by it |
| +0xc | Channel id |
| +0x10..+0x30 | Desired event |
| +0x38 | The `<agent> - Music` controller (0x78e830) |
| +0x3c | Drift flag |
| +0x3d | Orphan flag |
| +0x40 | Fade Time |
| +0x44 | Don't Drift |

- Scene+0x3c0 is the name of the scene's music-interface agent [0x799716, 0x78f878].
- The agent module's Play and Event Name callbacks push the desired event to the track of agent+0x54, the agent's scene [0x7ea1f4 → 0x522ee0 → 0x78fb40 → 0x795c50].

**Per-frame rule, for each track whose scene is active** [EXE 0x7998b0–0x799a6c]:

- **bottom**: the track key equals the name of `SceneGetBottomScene()` [0x799640–0x799677].
  - 0x4949e0 returns the first scene in list 0xdd5810 whose byte +0x31 is 0.
  - `SceneHide` sets +0x31 (0x73aee0 → 0x4941d0).
  - With no bottom scene, no track is bottom.
- **paused**: scene+0x20 (Scene Time Scale) == 0.0 exactly (`ucomiss` then `lahf` / `test ah,0x44`) [0x7999af–0x7999c8]. Note the channel update uses < 0.01 instead.
- **With a controller** (music always has one):

  | Track state | Action |
  |---|---|
  | bottom and paused | `PlaybackController::Pause` 0x5fc2f0 (flags \|= 0x24) [0x7999f9] |
  | bottom and not paused | If flag 0x20 is set, `Resume` 0x5fc2d0 (flags \|= 4, &= ~0x20) [0x799a00–0x799a0e] |
  | not bottom, drift flag +0x3c == 0 | `Pause` [0x799a15–0x799a1e] |
  | not bottom, drift flag set | Controller \|= 0x8000 and the track orphans: key cleared, +0x8 = −1, +0x3d = 1. It keeps playing [0x799a25–0x799a42] |

- **Without a controller**: the channel state's paused flag is set to `paused || !bottom` (0x7b0a40) [0x799a48–0x799a5d].
- **Every case** then runs the refresh 0x78f820: route to /Music, volume, parameters, Fade Time → +0x40, Don't Drift → +0x44, looping → flags 0x8040. **Volume and parameters keep updating while paused.**

**From the controller to FMOD.**

1. The channel update 0x9d7110 runs at step 5 of the same frame. It takes `paused` from controller flag 0x20 [0x9d71f5–0x9d71fb], and forces it when S < 0.01 [0x9d7316–0x9d7324].
2. `SetPaused` 0x7b0a40 marks dirty bit 0x800, and the flush sends PauseChannel [0x78f644].
3. On the audio thread: 0x9e2130 → 0x9db950 → vtable +0x58, which is 0x9d9970 (`EventInstance::setPaused`) for EventChannel and EventDialogChannel.
4. The pause is immediate, with no fade and no seek, so playback resumes at the same position.

Edge case: on unpause, if the channel reports that it is not playing (vfunc +0x14) and global [0xe206d4] is set, it stays paused [0x9db99b–0x9db9ae].

The music controller is never bound to a scene, so its S is 1. Only the manager's flag pauses it.

**When a track's scene is no longer active** [0x7998cb–0x799955]:

- **Don't Drift true** (+0x44, from "Sound Music - Don't Drift Across Scene Loads": handler 0x7e9fe0 → module+0x2e → 0x78fabd):
  - `FadeOut(Fade Time)` (0x5fd110) if Fade Time > 0;
  - otherwise `StopChannel` (0x523990).
- **Don't Drift false**: the track becomes an orphan. Its key is cleared and +0x3d is set to 1. The channel and controller live on in whatever pause state they had.
- **Orphan lifetime**:
  - Orphans are dropped only once their channel is gone (0x796f00).
  - When a new track starts a new channel, every orphan is faded or stopped [0x799085–0x7990d8].
  - Before that, a new track whose desired event equals an orphan's (0x9d5380) adopts the orphan's channel and controller (0x7936e0) [0x798ea9–0x798f8b]. The bottom rule then resumes it.
- **Exe quirk**: adoption also copies +0x3d = 1, and nothing resets it. An adopted track is therefore stopped the next time another new music track starts.

**Drift flag +0x3c.** Its only setter is `SoundStartMusicDriftForSceneChange` (0x773a80 → 0x78e6f0 → 0x7935f0, store at 0x793638). The other writes are the adoption copy (0x79375d) and a clear (0x798f32). Lua calls it only in EndScene [LOCAL Game.lua:398]. So during play and in the pause menu the flag is 0, and a non-bottom track is paused, not orphaned.

## 2. Ambience manager (0x799180)

It has the same shape: 0x40-byte entries keyed by scene, with scene+0x3b8 as the ambience-interface agent.

- **Rule**: the same bottom/paused rule as music, with the exact 0.0 compare and Pause/Resume via 0x5fc2f0 / 0x5fc2d0 [0x7994d5–0x799585].
- **No drift**: the drift branch exists but +0x3c is never set for ambience; the only writer, 0x793638, is in the music manager. So a non-bottom ambience is always paused.
- **Scene gone**: `StopChannel` immediately, with no fade and no drift [0x799437–0x79947c].
- **Pause on the audio thread**:
  - PauseChannel → 0x9db950 sets AmbienceChannel+0x45, then calls slot +0x58 = 0x9de960, which pauses every sub-event instance.
  - The scheduler 0x9dea00 returns immediately while +0x45 is set [0x9dea0e]. The slot timers freeze: no new instances, no stops, no dB fades.
  - On resume, everything continues from the same timer values.
- **Volume**: the per-frame `SetVolume(Ambience Volume)` (0x78eb80) still runs while paused.

## 3. Emitters, chore sounds, reverb

- **Event emitters**:
  - The instance controller is bound to the emitter agent's scene: 0x52bbb0 → SetScene 0x5fcec0 at 0x52bd2a, scene from agent+0x54 (REPORT-pause 0x797f72). The same holds for 0x52b8f0 and 0x52be90.
  - The channel pauses at S < 0.01 and unpauses at S ≥ 0.01 (0x9d7316). Hidden and bottom status are irrelevant.
  - The controller time freezes too, so a one-shot emitter does not end while paused.
  - The treehouse's looping `audio_event_emitter_Amb` pauses under the menu and resumes in place.
- **Snapshot emitters and chore SoundEventSnapshotData**: they take the same path, but `EventSnapshotChannel` vtable 0xc6419c slot +0x58 = 0x43e100 (`ret 4`). The snapshot stays active and keeps its Intensity.
- **Chore sounds and voices**: as in REPORT-pause and REPORT-bridge. The block watcher 0x7b1650 does nothing at S ≤ 0.01. The channel pauses at S < 0.01 via `EventInstance::setPaused`, and resumes in place.
- **Reverb snapshot** (0x791b60): uncontrolled; 0x9d7148 returns before the pause logic, so it is never paused.

## 4. The treehouse pause, frame by frame

Render priorities [LOCAL scene props and prop chains]:

| Scene | Priority | Notes |
|---|---|---|
| ui_bgMusic_menuPause | −1 | |
| adv_forestTreehouse | 0 | |
| logic | 0 | Hidden |
| ui_dialog | 50 | |
| ui_subtitle | 70 | |
| ui_inventory | 90 | |
| ui_reticle | 100 | |
| ui_menuPause | 100 | |
| ui_notification | 120 | |
| ui_overlay | 150 | |

So in free walk and D1 the bottom scene is adv_forestTreehouse.

**Menu_Open:**

1. `Game_PushMode(eModeMenu)` → `Pause(true)` writes Scene Time Scale 0. The key callback 0x494be0 applies it at the next flush.
2. At the next sound frame:
   - treehouse music and ambience: bottom and paused, so they pause;
   - the Amb emitter, SFX and voices pause through S;
   - the reverb and snapshots stay on.
3. The script hides every paused scene (adv_forestTreehouse among them), then adds and unhides ui_bgMusic_menuPause, which becomes the bottom scene.
4. The bgMusic agent [LOCAL] has Play true, Looping true, Volume 0.2, track 1 vol 1, Fade Time 0 and Don't Drift false. It starts a new track from 0, or adopts the orphan from an earlier opening.

**Menu_Close:**

1. The script unhides the treehouse scenes. S is still 0, so they stay paused.
2. It hides and queues the removal of ui_menuPause and ui_bgMusic_menuPause.
3. At the next sound frame (step 4, before the step 8 removal), bgMusic is hidden, so it is not bottom and its track pauses. The frame after, the scene is gone and the track becomes a paused orphan.
4. Once ui_menuPause is inactive, `Game_PopMode` → `Pause(false)` sets S = 1.
5. At the next sound frame the treehouse is bottom and not paused, so Resume runs: music and ambience continue in place, and the emitters and chore sounds unpause through S.

## 5. What `packages/mcsm_audio/lib/src/bridge/bridge.dart` must change

The bridge needs three host hooks:
- each module agent's scene;
- that scene's time scale (`GameScene.timeScale`);
- the bottom scene (`game.scenes.bottomScene`, which already matches 0x4949e0).

The player currently passes only `agentLive`.

1. **`_updateMusic`**
   - Compute `paused = scene.timeScale == 0.0 || scene != bottomScene`.
   - Send `SetPaused(id, true)` on the rising edge.
   - Send `SetPaused(false)` only when the scene is bottom, S ≠ 0 and the track is currently paused.
   - Never stop, restart or fade on pause, and keep sending volume and parameters while paused.
   - Model the drift flag only when `SoundStartMusicDriftForSceneChange` is bound. When it is set, a non-bottom track orphans and keeps playing instead of pausing.
2. **Music scene removal** (replace "`_live` false → stop"):
   - Don't Drift true: `FadeOut(Fade Time)` if Fade Time > 0, otherwise stop.
   - Don't Drift false: keep the channel as an orphan in its current pause state.
   - When a new music track would start a channel, first adopt an orphan with the same event, keeping its channel and pause state. Otherwise start the new channel and stop all orphans.
   - With the player's order (`game.tick` then `bridge.update`), the bridge sees bgMusic hidden but still present for one update, because removal is queued to the next tick's processor. That matches the exe's step 4 before step 8.
3. **`_updateAmbience`**
   - Use the same paused rule, with no drift.
   - While paused: pause every running slot channel, do not advance the slot timers, and keep applying volume.
   - On resume: unpause the channels; the timers continue where they stopped.
   - Scene gone: stop immediately, with no fade.
4. **`_updateEmitter`**: keep a per-emitter paused state, `agent.scene.timeScale < 0.01`, and send `SetPaused` to its event instances on edges. Never pause snapshot instances.
5. **Chore sounds (`_Watch`)**: keep the per-rc S rule, but skip `SetPaused` for snapshot channels (0x43e100).
6. **Reverb**: no change; it is never paused.

The two thresholds differ:
- Music and ambience compare the scene S to exactly 0.0.
- Controller-driven channels (emitters, chore sounds) use S < 0.01.

## Confidence

- **High** (read in code):
  - the music/ambience bottom and paused rule and its Pause/Resume calls;
  - pause → `EventInstance::setPaused`, with no fade and no seek;
  - frozen ambience timers;
  - emitters and chore sounds pausing through S;
  - the snapshot pause no-op;
  - `PauseSystem` being OS-suspend only.
- **Medium-high**: the bgMusic orphan and adoption across menu openings. Each step is read in code, but the sequence was not observed in the game.
- **Not used**: footage and the CrossOver oracle; the code alone answers the question.

## Open

- What FMOD 1.06 does with the DSP tail (reverb sends) of a paused event was not traced. The port pauses the instance.
- The `[0xe206d4]` unpause guard in 0x9db950 is unidentified.
