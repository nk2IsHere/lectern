# Save and load: the game's saves on disk, Continue, debug saves

Status: decided 2026-10-14; built 2026-10-14, with the event-log store (2026-10-17) and moment saves added after.

## Decision

Decided 2026-10-14: the game's own checkpoint saves come first, written to disk as the exe writes them; debug saves are a checkpoint plus a replay.
A full Lua and memory snapshot was declined for saves: it is fragile and is not how the exe saves.
(Full game-state snapshots were later added for a different purpose, fast replay starts; see the state-snapshots record.)

Rulings:

- **The content is the exe's; only the container is ours.**
  S1's own `Save(resource)` writes a bundle (its entries and `default.save`) or the prefs; the data is the exe's property sets in the slice's typed-JSON shape, so the existing reader loads it back.
- **Continue is the main menu's Continue:** S1's own `SaveLoad_AutoLoad` / `SaveLoad_Load` → `LoadGame`, not a port-side restore.
- **A replay never writes the saves on disk:** a run's start (and its store) is recorded in the route header and reopened read-only.
- **Captures, tests and fast-forwards keep an in-memory store**, so capture identity is untouched.

## Current design

- **Store:** `UserStore(dir)` (`packages/mcsm_game/lib/src/user_store.dart`), read when `GameSession(store:)` is built, under `$MCSM_DATA/saves/default/`:
  - `prefs.prop.json`;
  - `bundles/<bundle>.json` = entries, children and `default.save`;
  - `estores/<name>.json`: EventLog.lua's log (dialog nodes, episode begin/end, choices), which carries choices into the next episode.
  - Writes are atomic (temp file, then rename).
  - `--saves=off` and captures keep the store in memory.
- **Continue:** `GameSession.bootContinue(set, {save})` seeds the menu state where the store lacks it, then runs `SaveLoad_AutoLoad()` (or `SaveLoad_Load(save)`) in a system script state; with no save it starts a new game.
  Player: `--start=continue`, the panel, or the launcher.
- **Run start:** route headers carry `start` = {kind (`new`, `continue`, `load`, `debug`), save, store snapshot}; a live run copies the store to `saves/snapshots/<stamp>`; replays reopen it with `UserStore(writable: false)`.
- **Debug saves:** F5 or "Save here" writes `runs/<stamp>/saves/<n>/` (`save.json`, `route.jsonl`) plus the moment's game save (`GameSession.saveMoment`: `SaveGameToBundle` into the save's own store).
  Loading replays the route from its start to `t` (`--load=<dir>`); when the replay can't reach that time on a newer build, the moment save is loaded with `LoadGame` instead.
- **Launcher:** New game, Continue, the store's saves, recent debug saves and the shipped debug menu, listed from the game's own Lua (`DebugMenu_AddButton` calls).
- **Speed:** `SaveGameToBundle` and the load restore find entries through a symbol index built once per call.
- **Old saves** restore the agents' saved Location Info as the exe does, so a save written before a game-logic fix can carry that bug forward.
- **Open:** the main menu's own save UI (Menu_Saves); old store snapshots are never pruned.
- **Checks:** the store round trip, `bootContinue` on the treehouse checkpoint, a missing save, and the headless debug-save round trip (`saves_data_test`).

## Links

- docs/areas/runtime.md, docs/areas/player.md
- docs/formats/engine-api.md (save/load, checkpoints, death retry), docs/formats/lua-and-resdesc.md
- docs/superpowers/specs/2026-10-13-player-debug-tools-design.md, docs/superpowers/specs/2026-10-29-state-snapshots-design.md
