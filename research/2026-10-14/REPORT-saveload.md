# Save/load for Ep101 (2026-10-14)


Death → retry and chapter checkpoints now work on S1's own Lua. I ran the real Ep101 slice (route plus autopilot) with the new probe `tool/saveload_probe.dart`:
- TheEnd's checkpoint writes `_saveslot1_autosave.bundle` (script TheEnd.lua, 15 runtime sets, 24 agent locations).
- The treehouse's `Checkpoint("cs_treeHouse","101_chapter1")` writes `_saveslot1_checkpoint1.bundle` (ForestTreehouse.lua, 108 runtime sets, 15 locations including Jesse) and updates the slot's "Latest Save".
- `SaveLoad_AutoLoad()` (what `Death_OnButtonPress` calls) → `LoadGame` restarts ForestTreehouse.lua with `loaded` true. `Game_GetLoaded()` is true, and `SaveLoad_RestoreCheckpoint` replays `env_forestTreehouse_cs_treeHouse_1.chore`.
- No engine call is unbound up to the checkpoint. The only unbound call during the reload is `DeleteAllEventsAfterEvent`.

`dart test` in packages/mcsm_game passes: 320 tests (the base suite plus 10 new). `dart analyze` is clean.

**Patch:** `/Volumes/external/mcsm-data/research/2026-10-14/saveload/saveload.patch` (1,265 lines; no file-mode noise; the worktree is removed). It was first made against f93b076. HEAD moved to a88c3b3 (the combat commit), so I rebased onto that and re-ran all tests. Your working tree now has uncommitted `engine_misc` work staged in session.dart. Against it, 1 of 13 session.dart hunks fails: the registration line. Add `bindSaveLoadApi(this);` after `bindEngineMiscApi(this);` by hand. None of the binding names overlap.

### What a save is (traced)
- **SaveGameToBundle** (0x718960 → SaveGame 0x55c660) does its own PreSave/PostSave (0x55bb40). It returns true, or false if the bundle won't load. It finds or creates `default.save` (string "default.save" at 0xc2f7c8) in the bundle, which holds:
  - **+0x0, the current script.** This is `[0xd89518]`, written by RunScriptFile 0x514810 at 0x5149aa, and only when the script ran to the end. `ScriptManagerGetCurrentScriptName` (0x74ffb0) reads it.
  - **+0x1c, records of agents that moved** (0x38 bytes each: name, local pos, quat, attached flag, parent, node).
    - Only agents with an AgentInfo whose node's local transform differs from their Location Info's (|Δq| > 0.001 [0xc3087c], |Δp|² ≥ 1e-12 [0xc385fc]).
    - Skipped: agents whose scene has "Exclude From Save Games" (Scene +0x94 bit 0, member registered at 0x4a012b; `ui_scene.prop` sets it), and "Scene: Transient" agents. Both mark their runtime set unsaveable (PropertySet +0x4 bit 9).
  - **+0x30, the runtime sets saved by the per-set job (0x55bd20).** Every runtime-created set with own keys, except a single key whose "Runtime: Visible" equals its "Scene: Start Visibility". Each is copied into the bundle as `"<agent>:<scene>" Runtime Properties`, which is how SaveLoad.lua reads `logic_saveload` back.
  - **+0x44, the enabled bootable resource sets**, except "Writeback Cache".
- **LoadGame** (0x718a90): raises the render-skip counter to max(3), then calls 0x55b800, which puts the bundle into the same request slot ResetGame uses (last wins). It returns nothing.
- **Processing at frame step 10** (0x55e260):
  - A bundle that won't load just drops the request.
  - Otherwise: the ResetGame teardown, then:
    - No `default.save`: every enabled bootable set is disabled and no script runs (0x55e89d).
    - Otherwise: the saved sets go through the usual set diff ("Load Game PatchSet" 0x55ec50). The records replace the pending list. Each saved runtime set still in the bundle replaces its live set's keys (0x55d910, 0x42e8e0). Then `LoadScript_SetPending(script, loaded=true)` (0x55f1c1).
- **Agent setup applies the records** (0x4eed25 → 0x55c170, before the flush). Each one is written as the agent's runtime "Scene: Location Info", and the flush callback moves the node.
- **The scripts work out the reload themselves.** Game.lua's `mbLoadedGame` is true when the restored "Script - Current" equals the running script. `Game_StartScene` then calls `SaveLoad_RestoreCheckpoint()`.
- **NewGame** (0x718b60) = ResetGame(script, the enabled bootable sets).

### Other bindings
| Function | Address | Returns |
|---|---|---|
| BundleGetResources(bundle [, type]) | 0x717b50 | Table of Symbols in std::set order; empty without the bundle |
| BundleRemoveResource | 0x7178e0 | Boolean |
| ResourceCopy(src, dst) | 0x745570 | Boolean |
| ResourceDelete | 0x743ff0 | Boolean; a missing resource is a ScriptError and false |
| Unload | 0x743dc0 | Nothing; ScriptError if missing |
| ResourceGetNames(mask) | 0x746720 | Table of matching names |
| SymbolToString | 0x750100 | Always `""` (proven: the retail build pushes an empty string) |
| SymbolToCRC | 0x750180 | Unsigned decimal CRC64 |
| ScriptManagerGetCurrentScriptName | 0x74ffb0 | Pushes the name over its arguments |

### Implementation
- **New `lib/src/api/saveload.dart`** (`bindSaveLoadApi`): the `SaveGame` and `SavedLocation` types, `saveGameToBundle`, `restoreSaveGame`, `applySavedLocations`, and all of the bindings above. The `SaveGameToBundle` stub is removed from rest.dart.
- **`session.dart`:**
  - New state: `saveGames`, `currentScript` (set in runFile only on success), `pendingLocations`, `noSaveSets`, `resourceLocations`, `bundleChildren`, and `storeNames` / `registerResource`.
  - Requests: `requestLoadGame` shares the slot with `requestResetGame`. `_processResetGame` is split into `_teardown` and `_switchSets`, plus the load path.
  - `setupFlush` applies the saved locations before the flush.
- **Address fix:** `resourceName` and `createResource` now strip `logical:<User>/` and `ttcache:` prefixes. Before this, `Load("logical:<User>/x.bundle")` returned nil, so SaveBundles' `fix()` could never save.
- **Small hooks:** boot.dart's `ResourceLocationGetNames("<User>")` now lists the store's bundles. rest.dart's `BundleCreateResource` records sub-bundles under their parent.
- **Visibility behaviour change:** `initAgent` now writes "Runtime: Visible" only if the runtime set doesn't already have it ([EXE 0x4ec54c], proven), and otherwise shows/hides the agent from the kept value (INFERRED). Loaded agents keep their visibility, and so do agents in revisited scenes, which used to reset to their start visibility.
- docs/formats/engine-api.md gains a "Save and load" section.
- The store is in memory, like bundles and prefs already were: `Save` writes nothing.

### Tests (`test/api_saveload_test.dart`, 10 tests)
- **Death-retry round trip:** save → change Count, move Hero, unhide Other, enable Ep2 → LoadGame → the saved script reruns with `loaded` true. Count 5, Hero back at (4,5,6), Other hidden again, Ep2 unmounted.
- default.save contents, and the bundle copy readable by Lua.
- Exclusion of "Exclude From Save Games" scenes and transient agents.
- A missing bundle, and a bundle with no default.save.
- ResetGame and LoadGame: last request wins.
- NewGame.
- User-store and symbol calls.
- Current script only after a script runs to the end (the exe's `error` doesn't raise, so the test uses a runtime error).
- Revisit keeps visibility.
- The names are bound.

### Open items
- Not traced:
  - **Save job flag:** the job's condition flag PropertySet +0x4 bit 4 is treated as always met.
  - **Override list:** the node-transform override list in SaveGame (0x55ca5c, keyed by 0x5665b0) is not modelled.
  - **Exe ordering:** the bundle add-vs-reference choice (0x7d7490 vs 0x7d71a0) and the exact ResourceGetNames source (0x559610) aren't reproduced. Orders are approximated by name/CRC order.
- **Event-log calls left unbound:** `DeleteAllEventsAfterEvent` and `EventLogRemove`. They only touch the choice-stats logs, which we keep as a set of names.
- **Location Info at agent creation:** the port still places a new agent from scene data, not from a "Scene: Location Info" kept in its runtime set. This predates my change; save records cover moved agents.
- **Load-path edge case:** on the load path, the 0x55d51b case (an AgentInfo-local Location Info that is now attached elsewhere) uses the runtime Location Info's transform. It's implemented as read and untested.
- A wilderness death (combat → `Death()` UI) still needs a play-through run.
