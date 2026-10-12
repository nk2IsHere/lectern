---
name: status-sp4d1
description: SP4d-1 done — packages/mcsm_game boots S1's own Lua headless (engine init, the Ep101 slice entry) into the treehouse with its logic and UI scenes; every engine function the scene calls (212) is bound; the cutscene dialog plays through all five timed choice rounds (defaults) to free walk; the D1 opening matches SP3f within a frame
type: project
---

As of 2026-10-12 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4d1-game-session.md`). Research: `research/2026-10-12/sp4d/REPORT-engine.md`, `REPORT-api-engine.md`, `REPORT-api-dialog.md`, `REPORT-boot.md`, `REPORT-container.md`, `REPORT-api-rest.md`. Facts: `docs/formats/engine-api.md`, `dialog-runtime.md` (evaluation runs, child starts, pause), `lua-runtime.md`.

- **`GameSession`** (`packages/mcsm_game`): the exe's frame order (0x655f90) over `mcsm_runtime` (chores, property store with the traced agent chain X → E → R → S → class), `mcsm_flow` (DlgManager), `mcsm_lua` (ScriptManager, threads, objects), scenes (open/add/remove queues, agent lifecycle), subtitles, input maps, resource sets, prefs, bundles.
  - `boot()` = `initEngine()` (`_engine.lua`, `_project.lua`) + the slice entry (REPORT-boot Q7.4: the prologue's prefs, save slot and logic writes, then `ForestTreehouse.lua` pending as `Game_EndScene` leaves it).
  - The bindings live by area under `lib/src/api/` (scenes, agents, chores, dialog, subtitles, properties, resources, boot, math, transforms, lifecycle, selectable, rest).
- **What runs headless:** the six scenes (adv_forestTreehouse, logic, ui_overlay, ui_dialog, ui_inventory, ui_subtitle) activate; the treehouse dialog plays with the game's own dialog UI Lua (timers, default picks) through all five timed choice rounds and the Axel scene to `cam_nav_treeHouse` (free walk) at ~157 s, where DirectControl waits for input.
- **Coverage:** the census (`tool/census.dart <slice> <frames> --dt=1/60 --out=<dir>`) calls 212 engine names over 300 s, all bound. The dev log has only expected ScriptErrors: `Create` of existing prop resources and `ResourceSetEnabled("CrowdPlay")` (no such set in the slice).
- **Against SP3f** (`tool/compare_d1.dart`, report in `/Volumes/external/mcsm-data/reports/4d/d1/`): before D1's own pick, 40 of 42 baseline events are within a frame and none are further off. The 2 missing are explained in the ledger (the traced −500 blocker priority; a D1 logging artifact for a no-change Visible write). The only extra events are the game's UI chores, which D1 never ran.
- **Tests:** `mcsm_game` 165 (with the `slicedata` boot and D1 tests), `mcsm_flow` 102, `mcsm_chore` 186, `mcsm_look` 54 (re-baselined on the 4d re-slice; unmodelled chore value types SkeletonPoseValue and CompressedPathBlockingValue pinned, none in treehouse chores), `mcsm_runtime`, `mcsm_lua`, `mcsm_convert`, `mcsm_audio` and `tools/mcsm` green.

**Why:** SP4 replaces SP3's hand-written D1 driver with the game's own logic, so the rest of the episode can run from data.

**How to apply (4d-2 and on):**
- The player (`apps/mcsm_player`) should drive a `GameSession` instead of the D1 driver: input into the session's input maps, the render from the session's agents and chores, the dialog UI and subtitles drawn from the UI scenes.
- Open items carried in the ledger's rulings:
  - free walk needs walk boxes and pathing (PathAgentTo returns nil now) and real input;
  - bones aren't posed in the logic session (rest-pose bone queries);
  - chore-written values stay in the chore engine's short forms (Handle = file name, Symbol = name);
  - picking tests Selectable boxes, not meshes; the frustum test has no near/far planes; screen queries assume 1920×1080;
  - resource sets toggle state only; the menu and TheEnd are replaced by the seeded slice entry;
  - the slice lacks the `.imap` input maps, `ui_reticle.scene`, the pause-menu scene and Lua-named `.anm` files (e.g. `ui_action_arrowCurved.anm`): `research/2026-10-12/sp4d2/REPORT-input.md` has the input path and the list.

Related: [[status-sp4c]], [[decision-sp4]], [[status-sp3f]].
