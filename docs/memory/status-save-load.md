---
name: status-save-load
description: Save/load — the user store on disk (S1's Save writes bundles/default.save/prefs), Continue as the main menu (SaveLoad_AutoLoad/SaveLoad_Load), run starts in route headers with store snapshots, F5 debug saves loaded by replay
type: project
---

As of 2026-10-14 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-14-save-load-design.md`. The user chose the game's own saves plus debug saves made of a checkpoint and a replay. A full Lua/memory snapshot was declined.

- **Store:**
  - `UserStore(dir)` (mcsm_game) is read when `GameSession(store:)` is constructed. S1's own `Save(resource)` writes a bundle (its entries, `default.save`) or a `.prop` (the prefs) as JSON under `<MCSM_DATA>/saves/default/`. The container is ours; the contents are the exe's.
  - `--saves=off` and captures keep the store in memory, so capture identity is held (m0b7 frames and events byte-identical).
- **Event log** (2026-10-17): the save slot's `_saveslot1_id.estore` (EventLog.lua's log: dialog nodes, Begin/End Episode, Save Serial, choices) is kept as `estores/<name>.json` in the store; S1's Saves write it, `SaveLoad_Load` cuts it at the save's serial. Ep102 reads Ep101's choices from it (status-ep102).
- **Continue:** `GameSession.bootContinue(set, {save})`:
  - seeds the menu state only where the store lacks it;
  - then, in a system script state (as Menu_Main runs), does `require("SaveLoad.lua")` and calls `SaveLoad_AutoLoad()`, or `SaveLoad_Load(save)` for a named save;
  - with no save, starts a new game.
  - Player: `--start=continue`, or the panel's Continue.
- **Run start:** route headers carry `start` = {kind, save?, store: snapshot}. A live run copies the store to `saves/snapshots/<stamp>` at start. Replays and debug loads reopen that snapshot read-only (`UserStore(writable: false)`). Older routes without a start replay with an in-memory store.
- **Debug saves:** F5 / "Save here" writes `runs/<stamp>/saves/<n>/{save.json, route.jsonl}`. Load (panel, or `--load=<dir>`) replays the route from its start to `t`. The headless round trip is exact (frame, time, agents; `saves_data_test`). A run continued from a checkpoint replays only the stretch since that checkpoint.
- **Debug saves across builds:** a route replays exactly only on the build that recorded it; a fix to game logic (idles, sequences) diverges free walk.
  - F5 also writes the moment's game save (`GameSession.saveMoment`: SaveGameToBundle into `<save>/store`, the live store untouched).
  - When a debug save's replay doesn't reach its time, the host loads that instead (start kind `load` → `bootLoadGame`, LoadGame of the bundle). That is the scene from its last checkpoint node, with the saved logic and positions.
  - Saves made before 2026-10-14 evening have no moment save.
- **Launcher** (a plain real-time start; `PlayerArgs.launcher`; the panel's "Launcher" button goes back to it): New game, Continue, the store's game saves, recent debug saves, and the shipped debug menu.
  - The debug menu is listed from the game's own Lua (`GameSession.debugMenuEntries`: EpisodeSystem in a system script state, collecting Episode_Init's DebugMenu_AddButton calls).
  - Pressing a button works as DebugMenu_OnPressButton does (`bootDebugEntry`): the logic scene opens first, then the command runs via DoString, then Callback_DebugMenuLoadScript, then LoadScript. Run start kind `debug` records the script and command.
- **Save speed** (2026-10-18, `fix-ghastqte`): SaveGameToBundle and the load restore find a bundle's entries through a Symbol index built once per call. They used to CRC every entry for every saved set, which took 1.0 s in one Lua resume at Ep102's autosave after the runJesseRun QTE (the frame froze 1.4 s on the old shot before "Why does it hate us so much?!") and again at Magnus courtyard's dashAxel QTE; now 10–14 ms, plus about 26 ms to write the bundle when the store is on disk. A replay of run 20261018-205331 to 342 s has no Lua resume over 50 ms after the opening.
- **Open:** the main menu's own save UI (Menu_Saves); old snapshots are never pruned; the untraced items in REPORT-saveload.

Related: [[status-debug-tools]], [[status-episode]].

**Old saves can carry fixed bugs (2026-10-23).** A save stores agents' runtime `Scene: Location Info`, and Continue restores it as the exe does. Saves written before a3d39b6d (the mFlags & 1 clip-attach drop) hold the bad clip attachments (the Ep104 montage riders on "skM5_horse", forestCave, Ep103 Skeleton3/Skeleton01), so a continue detached the riders again even on the fixed build. The user's saves were repaired on 2026-10-23 (backup `data/saves/default.bak-20261023-repair`) with `data/work/coordinator/repair_saves_missing_attach.py` (drops LocationInfo records whose attachment agent is missing from their scene; `--apply` writes). When a runtime fix changes saved state, check the user's saves for the old state too.
