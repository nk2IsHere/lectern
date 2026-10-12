---
name: status-sp4d2
description: SP4d-2 done — apps/mcsm_player runs the treehouse on S1's own Lua (GameSession) with mouse and keyboard through the exe's input path, an overlay from the UI scenes, input scripts for capture; the picked D1 matches SP3f (lines to a frame, footage registration as 3g)
type: project
---

As of 2026-10-12 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4d2-player-session.md`; report `docs/reports/2026-10-12-sp4d2-player-session.md`). Research: `research/2026-10-12/sp4d2/REPORT-input.md`. Facts: `docs/formats/engine-api.md` (Input).

- **Slice:** every `.imap` of the mount (`json/imap`), `ui_reticle.scene`, `ui_menuPause.scene` + `ui_bgMusic_menuPause.scene`, Lua-named `.anm` as prop clips. The re-slice command is in `converted/s1/slices/RESLICE_COMMAND.txt` (add `ui_overlay.scene` and the other UI scenes with `--add-scenes`).
- **mcsm_game:**
  - the input path as the exe: queue + platform remap, the focus gate, dispatch at step 6 (cursor resample, pending merge with targeted roll-on, rollover pick, events head → tail), HandleEvent starting one thread per mapping with `{code, type, x, y, controller, agent, agentName}`; cursor, rollover, queue-event bindings; `DoString` bound;
  - one node per agent: `AgentWorld`'s anchors are the session's `GameAgent` nodes (`AgentNodes`);
  - the scene camera: a chore's runtime "Active Camera", else the Lua layer; cameras apply "Camera Push"; chore camera cuts run the change callbacks;
  - `overlay()`: the shown UI scenes' text agents (decoded UTF-8), the dialog timer, the fade; `InputScript`/`InputScriptRunner` for capture runs.
- **Player:** always the game session (the D1 driver stays in mcsm_runtime only as a test harness): keys as VKs, mouse as platform codes with the pick, wheel, focus → gate, a drawn virtual cursor, the exe's dt rule, the overlay; `--input`, `--seed`; capture writes events + coverage.
- **Regression:** headless `d1_test` (picked run: click "Chicken-sized zombies." two frames before D1's selection time → choice and every line through cs_treeHouse_7 within a frame); footage registration in `/Volumes/external/mcsm-data/reports/4d2/accept`.
- **Open for 4e:** walk boxes and pathing; the reticle's verbs (needs the LookHere node the slice's Jesse lacks: AgentGetWorldPos errors every frame at free walk); pause-menu presentation beyond texts; frame cost (median 25 ms, p95 42 ms with the Lua); double clicks; pad input.

**Why:** the player now plays the game's own logic; D1 is a regression case, not a driver.

**How to apply:** new scenes add their UI scenes with `--add-scenes`; drive capture runs with input scripts; read the overlay model, never decide UI in the player.

Related: [[status-sp4d1]], [[decision-sp4]].
