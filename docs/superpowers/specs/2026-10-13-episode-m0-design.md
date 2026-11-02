# Episode milestone M0: the multi-scene foundation

Status: decided 2026-10-13; built 2026-10-13/14 (M0a data and identity, M0b player scene hosts, M0c prologue start).
The approach became the base of every later episode bring-up (Ep101–108).
Boundary snapshots (R8 below) were not built: a later decision replaced them with state snapshots during play.

## Decision

Decided 2026-10-13: after the treehouse montage the game goes on into the next scene, and the direction is the whole episode, played through S1's own scene logic (`Game_EndScene` → `LoadScript` → `SceneOpen`).
The sim isolate was deferred at the time; the performance budgets of the performance design still held.

Rulings:

- **One slice per episode**, not one per scene.
  Every `adv_*.prop` pulls in all of an episode's dialogs and voices, so single-scene slices were each about as large as a whole-episode slice.
- **Agents are `(name, scene)`, as in the exe.**
  The exe keys runtime properties by `"<agent>:<scene>"` [EXE 0x4985e0, 0x55d910]; keying by name let same-named agents in different scenes leak each other's data.
- **Untraced chore values are traced first, never approximated** (`SkeletonPoseValue` was the blocker for ForestStage).
- **Scenes load on the game's own preload signals** (`ScenePreload`), and a scene opened before it is ready loads inside the game's own black-out (`SceneHide` + `RenderDelay`), as the exe loads synchronously when it hasn't preloaded.
- **The episode starts at the prologue** (the shipped order), with debug starts for any scene.

Alternatives considered: per-scene slices (rejected: size and duplicated closures); hand-written entry seeds per scene (rejected in favour of the game's own boot and, later, recorded state).

## Current design

- **Episode slice:** `mcsm slice s1 --episode=Minecraft10<n>` writes `slices/ep10<n>`.
  - 3D scenes come from `logic_game_locations.prop` "Script to Scene Map"; the main scene from the set's "Episode - First Script".
  - Every UI and logic scene of the boot is included; manifest `scenes[]` entries carry `kind` (`3d`/`ui`/`logic`) and `fscene`.
  - Chores bind within their scene: "Dialog to Scene Map", else `mChoreSceneFile`, else the referencing agent's scene.
  - Dialog script and visibility literals are closure roots.
  - Single-scene slices remain for tests and the D1 capture.
- **Identity:** `SliceIndex.agent(name, scene:)` resolves through the live agents; runtime property sets key `<agent>:<scene>`; `AgentCreate` agents take their creating scene; a 3D agent whose scene isn't open is not found by name (`Agent::Find` sees live agents only).
- **SkeletonPoseValue:** `SkeletonPoseControl` in mcsm_chore, an absolute pose at the resource priority (docs/formats/telltale/chore-values.md).
- **Player scene hosts:** one flutter_scene scene, look, binding, particles and world text per 3D scene (`scene_host.dart`); `scene_hosts.dart` preloads on `ScenePreload`, shows on the game's open and disposes closed hosts; a preload survives one scene change.
  Scene loads parse on worker isolates and build their GPU side paced across frames.
- **Music drift:** `SoundStartMusicDriftForSceneChange` [EXE 0x773a80 → 0x7935f0] keeps that scene's music playing through the close (docs/formats/telltale/sound-runtime.md).
- **Starts:** `GameSession.bootEpisode` runs the menu's state then `ResetGame("<Episode - First Script>.lua")`; `bootDebugScene` enters a scene as the shipped debug menu does; the player takes `--start=episode|treehouse|continue` and `--start-at=scene:<adv_x>` (a fast-forward to that scene's open, or the latest state snapshot before it).
- **Checks:** `packages/mcsm_game/test/episode_m0_data_test.dart`; per episode, `packages/mcsm_game/tool/episode_check.dart <n>` (slice, boot, every debug-menu entry, new games A and B headless).

## Links

- docs/areas/pipeline.md (episode closure, binding rules), docs/areas/runtime.md (boot modes, scene hosts), docs/areas/episodes.md
- docs/formats/telltale/ (scene, chore, dlg), docs/formats/telltale/engine-api/, docs/formats/telltale/resdesc.md
- Code: `tools/mcsm/lib/src/slice_job.dart`, `packages/mcsm_convert/lib/src/slice/slice_walk.dart`, `packages/mcsm_chore/lib/src/slice_index.dart`, `packages/mcsm_game/lib/src/session_boot.dart`, `apps/mcsm_player/lib/src/app/scene_hosts.dart`
