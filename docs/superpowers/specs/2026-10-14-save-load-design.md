# Save/load: the game's saves on disk, Continue, exact debug saves

2026-10-14, branch `sp4`. User decision: the game's own checkpoint saves first, then debug saves that are a checkpoint plus a replay. A full Lua/memory snapshot was declined: it is fragile and is not how the exe saves.

## What exists

`research/2026-10-14/REPORT-saveload.md` traced the following, and it runs in memory:
- `SaveGameToBundle` (`default.save`: the script, moved-agent records, runtime sets, resource sets);
- `LoadGame`;
- `NewGame`;
- the bundle calls;
- the death → retry and chapter-checkpoint paths of S1's own Lua (`SaveLoad.lua`, `SaveBundles.lua`).

The user store is only `GameSession` state: `bundles`, `saveGames`, `prefs`, `resourceLocations` and `bundleChildren`. `Save` writes nothing, so a save dies with the process.

## Requirements

**R1 — A persistent user store.**
- `GameSession(store: UserStore?)`:
  - null keeps today's in-memory store. Capture, tests and fast-forward stay as they are, so capture identity is untouched.
  - A store directory is read at construction, before boot: prefs, bundles with their entries, `default.save` and children.
- The exe's `Save(resource)` writes that resource: a bundle with its entries, or the prefs. Writes are atomic (temp file, then rename).
- Layout under `<MCSM_DATA>/saves/<profile>/` (default profile `default`):
  - `prefs.prop.json`;
  - `bundles/<bundle>.json` = `{entries: {name: <PropertySet JSON>}, children: [...], save: <default.save>}`.
- The PropertySet JSON is the slice's `.prop.json` shape (`flags`, `parents`, `props[{type, key{$sym}, value}]`), so the existing reader loads it back.
- The content is the exe's. Only the container is ours (D3, the typed-JSON mirror).

**R2 — Continue.**
- `GameSession.bootContinue(episodeSet, {slot})` boots as the main menu does for Continue:
  - the menu state is seeded only where the store lacks it;
  - then S1's own `SaveLoad_AutoLoad(slot)` runs (Menu_Main's Continue → `SaveLoad_Load` → `LoadGame`).
- With no save in the store, it starts a new game and logs that.
- Player: `--continue[=<slot>]`. `play.sh` plays with the persistent store, so the game's own checkpoints persist across runs.

**R3 — A run's start in its route.**
- The route header records the run's start:
  - `{"start": "new"}`;
  - or `{"start": "continue", "slot": n, "store": "store"}`, where the store is copied into `runs/<stamp>/store/` when the run starts.
- Replay and fast-forward reopen the same start from that copy, into an in-memory store, so a replay never writes the user's saves.

**R4 — Debug saves.**
- F5 (no S1 input map binds it) or the panel's "Save here" writes `runs/<stamp>/saves/<n>/`:
  - `save.json` = `{label, t, frame, slice, scene, start}`;
  - `route.jsonl`, the run's recording so far;
  - `store/`, the run's start store when the run continued.
- Loading one reopens the session at that start and fast-forwards to `t:<t>` along the route. It is exact on the same build and slice, as routes already are. From a continued run, only the stretch since the checkpoint replays.
- `--load=<save dir>` does the same from the command line.

**R5 — The panel's Saves section.**
- Lists the store's game saves (bundle, script, checkpoint node; Load = continue from it) and the debug saves of recent runs (label, scene, time; Load).
- Buttons: "Save here" and "Continue from the latest checkpoint".

## Out of scope

The main menu's own save UI (Menu_Saves); cloud sync; the not-yet-traced items listed in REPORT-saveload.

## Testing

- **mcsm_game:**
  - the store round trip (save → new session on the same dir → identical bundles, prefs and default.save);
  - `Save` writes;
  - `bootContinue` on the treehouse checkpoint reaches `SaveLoad_RestoreCheckpoint` (the probe's checks) from disk;
  - a missing save starts a new game.
- **Player:**
  - the args;
  - the route header's start round trip;
  - a debug save written and loaded back headless reaches the same frame and time.
