# Episode 1, milestone M0: the multi-scene foundation — design

2026-10-13. Requested by the user: "after the montage and last qte we should load next scene really and start working towards running the whole episode". Research: `research/2026-10-13/REPORT-episode.md` (scene chain, ForestStage, the whole-episode slice trial, transitions, milestones) and `REPORT-sp4g-pigsearch.md`.

## Goal

Ep101 plays continuously across scenes, in the player and headless, through S1's own scene logic:
- the prologue (TheEnd) → ForestTreehouse → ForestStage → `SceneOpen(adv_wilderness)`, where M0 ends;
- every scene is rendered with its own data;
- scenes load ahead of time on the game's own preload signals.

Later milestones (M1 Wilderness … M6 temple, NextTimeOn) add each scene's missing systems on this foundation (REPORT-episode Q5).

## Decided (user)

- After the montage, the game goes on into the next scene. The direction is the whole episode.
- C2 (the sim isolate) is deferred. The performance budgets of `2026-10-13-performance-design.md` still hold.

## Facts this rests on (REPORT-episode)

- **The scene chain:**
  - 17 scene scripts, each opening one 3D `adv_*` scene;
  - `logic_game_locations.prop` "Script to Scene Map" names them;
  - exits run `Game_EndScene` → `LoadScript` → `SceneOpen`.
- **Our game side already follows the exe here.**
  - `SceneOpen` closes every scene and stops dialogs (0x49bf00, 0x7c9d00), then activates the new one.
  - A trial treehouse+ForestStage slice plays treehouse → ForestStage → adv_wilderness continuously, headless, with no unbound names.
- **ForestStage blocker 1:** `SkeletonPoseValue` controls (45 Ep101 chores) crash chore loading.
- **ForestStage blocker 2:** agents are keyed by name everywhere. The exe keys runtime properties by `"<agent>:<scene>"` [EXE 0x4985e0, 0x55d910], so same-named agents in different scenes leak each other's data. 50 names are shared between the treehouse and ForestStage, 31 with different keys.
- **Size:** a whole-episode slice converts in 111 s to 5.0 GB, with 0 failures. Single-scene slices are about 3.1 GB each, because every `adv_*.prop` pulls in all Ep101 dialogs and voices.

## Rulings

- **R1. One episode slice.** `mcsm slice s1 --episode=Minecraft101` builds every 3D scene in "Script to Scene Map", the Ep101 boot, and every UI and logic scene Ep101's Lua adds, into one slice. The slice has:
  - `scenes/<scene>.fscene` for each 3D scene;
  - manifest `scenes[]` entries with `kind` (`3d`/`ui`/`logic`) and `fscene`;
  - every 3D agent tagged with its scene.

  The single-scene mode stays for tests. Dialog script and visibility literals become closure roots (the wilderness lightswitch gap).

- **R2. Scene-qualified agent identity, as the exe does it.**
  - An agent is `(name, scene)`.
  - `SliceIndex` keeps per-scene agent tables; a name lookup resolves within the live scene set (the active scenes, else the requested scene).
  - `Runtime` keys runtime and scene property sets by `<agent>:<scene>` and fills the scene set from that scene's entry.
  - `SceneManager`, `ChoreEngine` lookups, look, particles, audio emitters and world text use the live agent's scene.
  - The slicer binds chores, props and clips per scene: the chore's scene comes from "Dialog to Scene Map", else the chore's `mChoreSceneFile`, else the referencing scene.

- **R3. `SkeletonPoseValue`** is traced in GameApp.exe (format and application) and implemented in `mcsm_chore`. Until it is traced, nothing is approximated: fidelity.

- **R4. The player's scene host.**
  - Each 3D scene has a root node plus its scene, look, particle, world-text and audio-emitter bindings, built per scene from that scene's agents, lights, probes and scene look.
  - `scene_open` of a 3D scene mounts its root; `scene_close` removes it and disposes its bindings and GPU resources.
  - The UI and logic scenes stay as today (2D overlay).

- **R5. Preloading on the game's own signals.**
  - `ScenePreload(scene, …)` (Preload.lua `Preload_Scene`, Game.lua `Game_PreloadScene`; 14–62 s ahead in the slice) is bound. It starts the scene's load:
    - the `.fscene` compose and GLB parse on the `mcsm_jobs` pool, background priority, one worker;
    - realize on the UI isolate, in time-budgeted steps per frame (≤ 4 ms per frame);
    - the entry dialog's chores through `Preloader.dialog` (the scene's `Scene - Dialog` / `Scene - Dialog Node`).
  - When the game opens a scene that isn't ready, the player loads the rest synchronously inside the game's own black-out (`SceneHide` + `RenderDelay(10)`, hidden until `Game_StartScene`). The exe also loads synchronously when it hasn't preloaded.

- **R6. Music drift.** `SoundStartMusicDriftForSceneChange(scene)` [EXE 0x773a80 → 0x7935f0] keeps that scene's music playing through the close. The bridge's orphan and adoption path (REPORT-pause-audio) implements it.

- **R7. Base-layer chores whose single agent isn't `default`** (the fair NPCs' face and eyes, Fanboy's idle) are remapped to the owner, *once traced*. Until then they log "drives no agent", as today.

- **R8. The episode starts at the prologue.**
  - The default launch runs TheEnd → treehouse (`SubProject_Switch` / `ResetGame("TheEnd.lua")`), the shipped order.
  - `--start-at=scene:<adv_x>` loads a **boundary snapshot**: the complete entry state at that scene's `SceneOpen` (all runtime property sets by `<agent>:<scene>`, prefs, dialog runtime state, RNG, clock), recorded from one continuous golden run. That replaces hand-written seeds.
  - The treehouse seed (`seedSliceEntry`) stays for the single-scene tests.

- **R9. Recordings and captures stay exact.** A treehouse capture, starting at the treehouse with the old seed, must remain byte-identical to `captures/perfA-old` (10.53 s, 40 s and `events.jsonl`). An episode route replays exactly across scenes.

## Acceptance (M0)

- **Headless:** from the prologue, the golden episode route with the autopilot reaches `SceneOpen(adv_wilderness)`:
  - no unbound names called;
  - no "unsupported" lines;
  - no chore-load failures;
  - ForestStage agents read ForestStage's own scene keys (`obj_headDragon` Start Visibility true, `light_char_skyFill` intensity 0.70).
- **Player** (real time, unattended run):
  - the same run plays continuously, showing each scene;
  - no frame over 100 ms at the scene changes after the preload signal (the black-out frames excepted);
  - the treehouse capture stays byte-identical (R9).
- **Data:** the episode slice converts with 0 failures.

## Out of scope (later milestones)

Combat, dialog Sequence and Exit nodes, save and LoadGame, crafting, chase, agent-prompt QTEs, the menus (SP5), and the scenes after ForestStage.

## Plans

1. `2026-10-13-episode-m0a-data-identity.md`: R1 (slicer), R2 (identity), R3 (SkeletonPoseValue). Acceptance: the headless criteria.
2. `2026-10-13-episode-m0b-player.md`: R4–R6 (scene host, preload, music drift). Acceptance: the player criteria.
3. `2026-10-13-episode-m0c-entry.md`: R7–R8 (base-layer remap, prologue start, boundary snapshots, ForestStage golden route).
