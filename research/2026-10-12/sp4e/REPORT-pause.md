# SP4e research: pause and scene time scale (S1 GameApp.exe)

Tags: [EXE addr] proven in the disassembly; [LOCAL file] repo or extracted data; [INFERRED]. Scratch (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/P/`.

## Headlines

1. **No `SceneSetTimeScale` / `SceneGetTimeScale` binding.** Both are Lua helpers (Utilities.lua 408/426) over the scene agent's "Scene Time Scale" property; the only exe strings are "Scene Time Scale" (0xc37c20) and `SetTimeScale`.
2. **Pausing is per controller, through the root's bound scene (root +0x7c).** Binders: `ControllerSetScene`; every `Chore::Play` (the first found chore agent's scene, if unbound); Exchange and Chore dialog nodes (the bottom scene, before Play); subtitle display agents; WalkAnimator / PathMover; agent sound interfaces. Unbound controllers never pause.
3. **DlgManager, ScriptManager threads, `Sleep`, `GetFrameTime` and linear fades are not scaled.** The dialog freezes only because its Exchange controller freezes.
4. `Pause(true)` runs before `ui_menuPause` is added, so the menu scenes stay at 1; `Menu_Open` then hides the paused scenes, which changes `SceneGetBottomScene()` while the menu is open.

## Q1. SceneSetTimeScale / SceneGetTimeScale

- Lua [LOCAL Utilities.pseudo.lua; `kTimeScale = "Scene Time Scale"`]: `SceneGetTimeScale(scene)` = `SceneGetSceneAgent(scene or SceneGetBottomScene()).mProps["Scene Time Scale"]` (nil without a scene agent); `SceneSetTimeScale(scene, s)` writes it (nothing without a scene agent). Float, module_scene.prop default 1.0 (crc 858450279e0cafe3); the write lands in R [INFERRED].
- Scene-agent setup (0x49fd10 from 0x4a3246) registers key callbacks on the scene agent's X [EXE 0x49fd75–0x49fd9b]; "Scene Time Scale" → **0x494be0** (this = Scene) [EXE 0x4a01ab–0x4a0226]: exact-equal compare with scene+0x20 skips; else store (float32) and set flag 0x100000 on every controller in the global list 0xdd5974 whose root-bound scene (0x5fcf30) is this scene [EXE 0x494be0–0x494c2e].
- Timing: a key callback, so scene+0x20 changes at the next property flush [INFERRED].

## Q2. What reads the scene time scale

- **PlaybackController::Update 0x5fd790**: `t += timeScale(+0x44) × (flag 0x8000 ? rawDt : dt) × S`, S = root(+0x7c)→scene+0x20, 1 if unbound [EXE 0x5fd7d6–0x5fd85e]; resolved through the root (0x40ab00 → +0x7c, 0x5fcf30) [EXE 0x5fcf60–0x5fcf67]. At S = 0 Update still runs (length-Kill, fade step, SetTime of an unchanged t). Fade step 0x5fd520: linear mode 0 uses **unscaled** frame dt [EXE 0x5fd5dd–0x5fd5f4]; eased mode 1 uses controller time [EXE 0x5fd560–0x5fd5db]. The fresh-flag clear ignores S.
- **Writers of root +0x7c** (only `SetScene` 0x5fcec0): ControllerSetScene 0x74dc89 (overwrites); **AnimationManager::AddAnimation 0x95fae0** — the agent's scene, only if the root is unbound [EXE 0x95fb2b–0x95fb5b], called by `ChoreInst::CreateAgents` 0x7de43c in `Chore::Play` per found chore agent in chore order (the first found agent's scene wins), also from WalkAnimator, PathMover 0x9c8a0c, NavCam 0x815828, Lua anim bindings 0x77a5c0; DlgNodeInstanceExchange 0x96e0c0 and DlgNodeInstanceChore 0x969730 — `SceneGetBottomScene()` 0x4949e0 before `Chore::Play` [EXE 0x96e286/0x96e29e, 0x96e408/0x96e420, 0x96994b/0x969963]; Subtitle::SetDisplayAgent 0x6da180 (if unbound) [EXE 0x6da2c9–0x6da3ad]; PathMover 0x9c7d60 / 0x9c83d0; the sound helpers 0x52b8f0/0x52bbb0/0x52be90 (agent sound-interface managers pass agent+0x54 and flag 0x8000) [EXE 0x797932, 0x797c52, 0x797f72].
- Never bound (never paused): a Lua `ChorePlay` whose agents don't resolve; the music track controller "<agent> - Music" (0x78e830); ambience [INFERRED]. IdleManager slots bind through `Chore::Play` (0x9e4685/0x9e4751).
- ChoreInst / AnimationManager (steps 15–16) read no dt: poses freeze with controller time.
- Agents reading agent+0x54→+0x20: WalkAnimator::Update 0x6db930 (`dt × [0xd892e4] × S`, returns at S == 0) [EXE 0x6db93f–0x6db970]; Mover 0x7daf10 [EXE 0x7daf91–0x7dafbb]; NavCam 0x8115f0 (S ≤ 0 → return; smoothing `dt × S` 0x812d57); PathMover 0x9c7bc0 [EXE 0x9c7bd9–0x9c7bec]; look-at 0x826c50 [EXE 0x826cc7–0x826ccf]; FootSteps 0x80a0e0; agent sound component 0x804b10.
- Unscaled: ScriptManager `Sleep` (0x6f5c40), `GetFrameTime` (0x74eb00), LipSync 0x63d160, LipSync2 0x7fa4e0 fades, scene particle world (0x495380, skipped while the scene is hidden; INFERRED it is particles), `AgentTurnTowards` 0x787e90.
- DlgManager: the executor update is not scaled; an Exchange finishes only when its controller does (0x1000). Wait Time class 1 (0x9c6a90): `acc += QPC delta × [0xd892e4] × SceneGetBottomScene()->+0x20` per test [EXE 0x9c6b13–0x9c6b85]; class 2 never satisfied; the treehouse's 8 Time conditions are class 2.
- Subtitles: create/destroy on contribution edges (0x6d9fe0); a frozen chore keeps its line up.
- Sound (REPORT-bridge): the block watcher 0x7b1650 returns at S(rc) ≤ 0.01 (no new blocks); channel update 0x9d7110: speed = S(rc) ?? 1, below 0.01 `SetPaused(true)`; flag 0x100000 forces a time resend (0x9d73db–0x9d73ef), a no-op for a started EventChannel.
- Choice timer [LOCAL GameDialog.pseudo.lua:1729–1737]: `ChorePlay("ui_dialog_timer")`, `ControllerSetScene(timer, SceneFind("ui_dialog"))`, `ControllerSetTimeScale(len/mTimerLength)`; delay loop `GetFrameTime() × SceneGetTimeScale(Game_GetScene())`; no choices while `Game_IsPaused()` (1566); `OnDialogChore` rebinds dialog controllers to `mControllerScene or Game_GetScene() or SceneGetBottomScene()` (:396–407, :956–957).
- "UI Scene - Pause" (crc 07102e7f76b4e2de): ui_scene.prop true; false for ui_peek, ui_death, ui_main, ui_inventory, ui_credits, ui_health, ui_debug. Treehouse: adv_forestTreehouse, logic, ui_dialog, ui_subtitle, ui_overlay, ui_reticle **paused**; ui_inventory not; ui_menuPause / ui_bgMusic_menuPause added after Pause(true) → stay at 1 [LOCAL Menu_Pause.pseudo.lua:250–289].

## Q3. The treehouse paused

**Freezes:** Exchange and Chore-node chores (animation, lip sync, chore cameras, voices and SFX paused, subtitles held); the dialog chain; dialog idle slots and WalkAnimator base layers; path movers, Mover, NavCam, look-at, footsteps; the choice timer and ui_dialog chores; the GameDialog delay; scene time.
**Keeps moving:** ScriptManager threads (`Sleep`, `GetFrameTime` loops); instant dialog nodes; linear fades; lip-sync fades; music and ambience [INFERRED]; unbound Lua chores; chores bound to unpaused scenes (ui_inventory, ui_menuPause, ui_bgMusic_menuPause); particles of visible scenes.
**Bottom-scene quirk:** while the menu hides the paused scenes, `SceneGetBottomScene()` is an unpaused scene: Wait Time class 1, `Wait(s)` with the default scene, and Exchange/Chore nodes started then bind to it; `OnDialogChore` later rebinds them.
**UI-code chores:** no calling scene: explicit ControllerSetScene, else the first chore agent at Play, else the subtitle display agent's scene, else scale 1. Menu chores bind to ui_menuPause (1).

## Q4. Unpause

`Menu_Close`: unhide `mHiddenScenes`; remove ui_menuPause and the bg music scene (yield until inactive); `Game_PopMode(eModeMenu)` → `Pause(false)` → `SceneSetTimeScale(scene, scene.mTimeScale)` (normally 1.0), effective at the next flush. Nothing catches up (per-frame `dt × S`, FMOD resumes in place, Wait accumulators only gain `QPC delta × S`). `Pause(false, true)` (Game_NewScene) forces every active scene to 1.

## Implementation checklist (Dart)

- mcsm_chore: the bound scene on the root, S resolved through the root; `bindSceneIfUnbound` / `setScene`; `t += timeScale × dt × S`; length-Kill and the fade step still run at S = 0; linear fades unscaled.
- Session: a "Scene Time Scale" key callback per scene agent (exact float32 compare, at the flush); `Chore::Play` binds the root to the first found chore agent's scene if unbound; ControllerSetScene overwrites; SubtitleBindDisplayAgent binds if unbound; WalkAnimator/Mover/PathMover/NavCam/look-at use `agent.scene.timeScale`.
- mcsm_flow: Exchange and Chore nodes bind to the bottom scene before Play; Wait Time class 1 scaled by the bottom scene.
- mcsm_audio: channel speed = the rc's bound S (or 1); below 0.01 pause, above resume (no seek); no new blocks at S ≤ 0.01; music and ambience ignore pause.
