# Episode M0b: the player's scene host, preload and music drift — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (native; autonomy rule). Steps use checkbox (`- [ ]`) syntax.

**Goal:** the player plays the Ep101 episode slice continuously across scenes, starting from the prologue: TheEnd → treehouse → ForestStage → Wilderness. Each 3D scene is rendered from its own `.fscene` and its own agents. Scenes load ahead of time on the game's `ScenePreload`, and music drifts across a scene change as in the exe.

**Architecture:**
- **`SceneHost`** (player) is one 3D scene. It holds its own flutter_scene `Scene`, root, look, binding, particles and world text, all built from that scene's manifest entries.
- **`Session`** keeps one host per active 3D scene.
  - After each game tick it syncs: it mounts the hosts for newly active 3D scenes and disposes those for closed ones.
  - It renders the bottom active 3D scene: the one whose camera the game uses.
  - A `ScenePreload` request builds a host ahead of time, as an unawaited future. An open whose host isn't ready loads it synchronously inside the game's own black-out (`SceneHide` + `RenderDelay(10)` in `EndScene`).
- **The look** gets a scene scope: lights, the scene look and the agent entries of one scene; GLBs are read only for that scene's outputs.
- **The audio bridge** keys agents by entry, not name, and models the drift flag (`SoundStartMusicDriftForSceneChange`, REPORT-pause-audio §1).
- **Single-scene slices** take the same path with one host for the main scene. The treehouse capture stays byte-identical.

**Spec:** `docs/superpowers/specs/2026-10-13-episode-m0-design.md` (R4–R6, R9).

## Global Constraints
- The treehouse capture (10.53 s, 40 s, `events.jsonl`) stays byte-identical to `/Volumes/external/mcsm-data/captures/perfA-old`. `recording_data_test` passes, and every suite stays green.
- **Flutter work** happens only on the toolchain image:
  - `apps/mcsm_player/tool/sync.sh`;
  - `export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`.

  Unattended runs use `tool/run.sh` with short windows. After every run: `pkill -f "mcsm_player.app/Contents/MacOS/mcsm_player"`.
- Data goes only under `/Volumes/external/mcsm-data/`.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus
1. **The black-out frames:** no frame shows a half-mounted scene. A host is rendered only after its look has attached and its binding has been applied once.
2. **`SceneHide`:** a hidden 3D scene isn't drawn (`EndScene` hides the old scene before the next opens), so the player presents black or holds the frame, as the exe does.
3. **A preload that is still running when the scene opens** is awaited, not duplicated. A preload of a scene that never opens is disposed when its scene isn't open within the next scene change.
4. **Music agents with the same name in consecutive scenes:** the old scene's channel is an orphan (or drifts). The new one adopts it or stops it; it is never kept by name.
5. **A scene that is re-opened** (a revisit) gets a fresh host with fresh GPU state, and its persistent runtime props apply.

---

### Task 1: the look's scene scope
**Files:**
- `packages/mcsm_look/lib/src/scene_look.dart` (`SceneLook.read`, `readLights`);
- `packages/mcsm_look/lib/src/look_frame.dart` (the `LookFrame` constructor: `scene`, `entry(name)`);
- `packages/mcsm_look_scene/lib/src/look_binding.dart` (`attach(..., glbs:)`; mesh lookup through `frame.entry`).

Tests go in `mcsm_look` (dart) and `mcsm_look_scene` (flutter, toolchain).
- [ ] **Failing tests:**
  - `readLights(slice, v, scene: 'b.scene')` returns b's lights only;
  - `SceneLook.read(slice, v, scene: 'b.scene')` reads b's scene agent;
  - with no scene, behaviour is unchanged (untagged lights only).
- [ ] **Implement:**
  - an agent belongs to `scene` when `(json['scene'] ?? slice.sceneName) == scene` (lower-cased);
  - `LookFrame.entry(name)` = `slice.agent(name, scene: scene)`;
  - `attach(glbs:)` reads only those files; null means the whole folder, as before.
- [ ] Run the look suites, then commit.

### Task 2: the game's scene signals
**Files:** `packages/mcsm_game/lib/src/api/misc.dart` (`ScenePreload`), `api/rest.dart` (`SoundStartMusicDriftForSceneChange`), `session.dart`.
- [ ] **Failing tests** (`scenes_test`):
  - `ScenePreload("b", 5, 1, false)` queues `b.scene` in `GameSession.preloadRequests`;
  - it also preloads b's entry dialog chores (`Scene - Dialog` / `Scene - Dialog Node` through `Preloader.dialog`) when a preloader exists;
  - `SoundStartMusicDriftForSceneChange("a")` adds `a.scene` to `GameSession.musicDrift`; a later `SceneOpen` of any scene clears it, as the exe's clear does once the scene is gone.
- [ ] **Implement:** `preloadRequests` is a list the host drains.
- [ ] Run the game suite, then commit.

### Task 3: the audio bridge by entry, plus music drift
**Files:** `packages/mcsm_audio/lib/src/bridge/bridge.dart`, its tests.
- [ ] **Failing tests:**
  - two music agents named `music`, in scenes a and b:
    - closing a with b opening on the same event adopts the channel;
    - with a different event, a new channel stops the orphan;
  - a drifting scene's track keeps playing (no `SetPaused`) while its scene isn't bottom.
- [ ] **Implement:**
  - emitters, music and ambience come from `slice.allAgents` entries;
  - `agentLive(SliceAgent)`; properties through `runtime.properties(name, entry:)`;
  - the drift flag via `AudioScenes.drifting(scene)`.
- [ ] Run the audio suite, then commit.

### Task 4: the player's `SceneHost`
**Files:**
- `apps/mcsm_player/lib/src/app/scene_host.dart` (new): `SceneHost.load(game, sceneFile, args, log)`, `dispose()`;
- `app/session.dart`: hosts, `current`, `_syncHosts()`, getters delegating to `current`;
- `binding/particles.dart`, `binding/world_text.dart`, `binding/scene_binding.dart` callers: built from the host's entries;
- `app/args.dart`: `--start=episode|treehouse`; `--scene` defaults to the manifest's main;
- `realtime_mode.dart` / `capture_mode.dart`: render `s.scene` (the current host), and nothing while no host is presentable.

Steps:
- [ ] **Failing player test** (`flutter test`, the ep101 slice, `slicedata`): `Session.open(start: episode)`, stepping to the treehouse open, then ForestStage:
  - the current host is adv_theEnd, then adv_forestTreehouse, then adv_forestStage;
  - closed hosts are disposed;
  - the ForestStage host was built before its open (preloaded).
- [ ] **Implement** as above. A host is presentable after `attach` and its first `apply`.
- [ ] **Run:** player tests, the treehouse capture identity, then commit.

### Task 5: acceptance
- [ ] **Capture on ep101 from the prologue:**
  - frames at 60 s (TheEnd), 200 s (treehouse) and 500 s (ForestStage), each looked at;
  - `events.jsonl` has all three scene opens.

  Fix what the frames show wrong.
- [ ] **Unattended real-time run** (`run.sh`, `--start=episode --autopilot`, the episode route), through Wilderness:
  - the profile's frames over 100 ms happen only in the black-out windows;
  - log the music drift across each change.
- [ ] **Treehouse capture identity;** update `status-episode.md`; commit.
