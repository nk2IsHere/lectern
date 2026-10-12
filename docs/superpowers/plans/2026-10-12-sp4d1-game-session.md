# SP4d-1 — The headless game session (`mcsm_game`): ScriptManager, objects, properties, scenes, the frame, the engine API, boot to the D1 opening — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The game's own Lua runs the treehouse opening headless. The real boot runs, then `ForestTreehouse()` → `Game_NewScene`/`Game_StartScene` → `Dialog_Run` → the dialog executor, up to the first choice and its default.
- It runs on our engine API: threads, waits, objects, properties with deferred key callbacks, multiple scenes, and the frame order, all as traced.
- Its event log matches SP3f's D1 log where the traced rules agree.
- A coverage report lists every engine function the Lua called.

**Architecture:**
- **New package `packages/mcsm_game`** (pure Dart over `mcsm_lua` + `mcsm_lua_native`, `mcsm_flow`, `mcsm_runtime`, `mcsm_chore`):
  - `GameSession` owns the Lua VM (gameApp profile, the native compiler, scripts from the slice) and the `ScriptManager`;
  - an engine-object layer (cached ScriptObject tables, Symbol and Vector3 userdata);
  - `SceneManager` and the engine API bindings;
  - the real `FlowHost` over the `mcsm_flow` `DlgManager`;
  - one `tick(dt)` that runs the exe's frame steps.
- **`mcsm_runtime`** gains `PropertyStore`, a set graph with parents, local-override writes and deferred key callbacks that chores write through. Its `Runtime.tick` splits into the frame phases.
- **`mcsm_lua`** gains the exe's mixed-type equality patch.
- **The slice** gains scripts, symbols, the engine API name list, typed agent keys, and the logic and UI scenes the boot adds.
- 4d-2 then puts the session into the player (input, overlay, footage regression).

**Tech Stack:** Dart 3.13; `mcsm_lua` (pure Dart) + `mcsm_lua_native` (FFI, build hook).

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md`:
- "`mcsm_game`: the engine under the game's Lua";
- "`mcsm_runtime` extensions";
- "Slice additions";
- Error handling, Testing, R1–R8.

**Research:**
- `research/2026-10-12/sp4d/REPORT-engine.md`: frame order, threads and waits, objects, properties, scenes, LoadScript, DoString, text.
- `research/2026-10-12/sp4d/REPORT-api-dialog.md` and `REPORT-api-engine.md`: per-function dossiers (saved with Tasks 6 and 7); `REPORT-boot.md`: the boot path, resource sets, `ResetGame`, prefs and resource properties (saved in Task 10).
- Also `research/2026-10-12/sp4c/*`, `research/2026-10-12/sp4/REPORT-lua.md` and `REPORT-flow.md`.
- Formats: `docs/formats/lua-runtime.md`, `dialog-runtime.md`, `flow.md`.

## Global Constraints

- **`packages/mcsm_game`:** `sdk ^3.10.0`, `resolution: workspace`. It depends on `mcsm_lua`, `mcsm_lua_native`, `mcsm_flow`, `mcsm_runtime` and `mcsm_chore` (paths), with dev `test`/`lints`. No Flutter. Add it to the root workspace.
- **Data rules:**
  - Runtime packages read only converted slice data. `telltale` is a dev dependency only.
  - Data goes under `/Volumes/external/mcsm-data/`; never touch other files on that drive.
  - Nothing extracted or derived from game files is committed: no scripts, script names lists, API name lists or dossier dumps of game content. Research reports and our own code are fine.
  - Tests that need the slice are tagged `slicedata` and skip without it.
- **Faithful by default:** every engine behaviour cites a REPORT section. A deliberate deviation is a ledger `Ruling:`, such as dev-only logging of ScriptErrors with a traceback, which retail swallows.
- **Determinism:** fixed dt in capture and tests (1/30 s unless a test says otherwise); no wall clock. `GetFrameTime` returns the session dt.
- **Commands:**
  - `cd packages/mcsm_game && dart test` (plus `-t slicedata`);
  - `cd packages/mcsm_lua && dart test`;
  - `cd packages/mcsm_runtime && dart test`;
  - `cd tools/mcsm && dart test`;
  - `dart analyze` clean everywhere touched.
- **Commits:** stage explicit paths. Messages start `sp4d: …` and end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Equality patch scope.** Mixed-type `==` must use `__eq` (operand 1's, else operand 2's) **only** in the gameApp profile. Same-type comparisons and `rawequal` stay stock, and the stock profile stays oracle-identical (the corpus goldens). Tested in Task 1.
2. **Thread walk edges.** A thread created during the walk is visited in the same pass, unless its creator is the tail. A finished thread is unlinked after its visit. ThreadKill of the running thread lets it run to its next yield. Nested resumes keep `currentCoroutine` correct, even when a callback starts a thread inside a thread. Tested in Task 2.
3. **Deferred key callbacks.**
   - Writes coalesce: two writes before a flush give one callback with the final value.
   - Set-then-restore still calls.
   - A child set that overrides the key is not notified.
   - Callbacks registered during a flush run in that flush.
   - The flush counter advances on every flush, empty or not (`WaitForCallbacks`).

   Tested in Task 4.
4. **Scene processing.**
   - A SceneOpen during the open's first segments is dropped.
   - Adds queued during the add loop run in the same loop.
   - Re-adding an active scene re-runs its code.
   - RemoveAll stops dialogs without finish callbacks, so DlgWait waiters stay blocked.

   Tested in Task 6.
5. **Silent failures stay silent to Lua** (nil, `""`, nothing) but are visible to us: every stubbed or failing engine call is counted in the coverage report and the dev log, never thrown into Dart. Tested in Tasks 2 and 3.

---

### Task 1: The exe's mixed-type equality (`mcsm_lua`, gameApp profile)

**Files:** `packages/mcsm_lua/lib/src/vm.dart` (`equalObj`), `test/gameapp_profile_test.dart`, `docs/formats/lua-runtime.md`.

**The rule** [EXE 0xa15590; REPORT-engine headline 2]
- **Different type tags, gameApp profile:**
  1. `tm` = operand 1's `__eq` (through `vm.metatableOf`, so strings use the string metatable), else operand 2's;
  2. none → false;
  3. else call `tm(a, b)`; the result is its truthiness.
- **The same tag:** stock (`_getEqualTM` for tables and userdata).
- **The stock profile:** unchanged.
- Used by OP_EQ and by every `equalObj` caller (`table.find`/`contains` through `lua_compare`). `rawequal` doesn't use it.

**Steps:**
- [ ] **Step 1: Write the failing tests** (gameApp profile; a userdata `u` whose metatable `__eq` compares `u.payload` with `tostring(other):lower()`):
  - `u == "key"` and `"key" == u` are true;
  - `u == "other"` is false;
  - `u ~= "key"` is false;
  - `u == nil` is false, with `__eq` called with nil (asserted through a counter);
  - a table with `__eq` against a number calls it;
  - a number against a string without metatables is false;
  - `rawequal(u, "key")` is false;
  - `table.contains({u}, "key")` is true;
  - the stock profile: `u == "key"` is false and `__eq` is never called.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement** in `equalObj`: when `luaTypeName(a) != luaTypeName(b)` and the profile is gameApp, take the mixed path.
- [ ] **Step 4: Watch them pass.** The whole `mcsm_lua` suite (corpus goldens unchanged), plus `-t oracle` and `-t gamedata` boot traces.
- [ ] **Step 5: Document** in `lua-runtime.md` ("Environment patches" → "VM patches"). **Commit** (`sp4d: the exe's mixed-type __eq (gameApp profile)`).

### Task 2: `mcsm_game` package; the ScriptManager

**Files:**
- `packages/mcsm_game/{pubspec.yaml, analysis_options.yaml, dart_test.yaml, lib/mcsm_game.dart}`;
- `lib/src/lua/{script_manager.dart, script_thread.dart, lua_host.dart}`;
- `test/script_manager_test.dart`;
- root `pubspec.yaml`.

**Behaviour** (REPORT-engine Q1, Q2, Q6, Q7):
- **`ScriptThread`:** a coroutine (`LuaThread`), flags (0x2 sleep count, 0x4 finished, 0x20 Sleep, 0x40 controller, 0x80 dlg, 0x100 wait object, 0x200 next frame, 0x400 callbacks, 0x1000 no-sleep), the timer, the stored frame number and callback counter, and a handle.
  - The handle is a `LuaTable` `{[1] = co, [2] = lightud}` with one shared empty metatable.
  - `threadOf(LuaThread)` finds the ScriptThread of the running coroutine (null on the main state or a non-script coroutine).
- **`start(fn, args, {nresults})`:**
  - create a coroutine and append it at the **tail**;
  - set `current` to it, resume it now (nested inside the caller), restore `current`;
  - on OK or error → finished (flag 4), errors logged to the dev log with a traceback (ruling: retail is silent);
  - on yield → keep it.
- **`walk(dt)`:**
  - `cur = head`; `next` is captured before each update;
  - **one wait branch:** 0x100 poll → 0x20 `timer -= dt` (release at ≤ 0) → 0x200 frame ≠ stored → 0x400 counter ≠ stored;
  - then, if `flags & 0x7f6 == 0`, resume in the same visit;
  - a finished thread is unlinked after its visit.
- **Waits for natives:**
  - `yieldSleep(L, s)`; `yieldNextFrame(L)`; `yieldCallbacks(L)`; `yieldController(L, c)`; `yieldDlg(L, id)`;
  - `release(thread)` for controller and dlg callbacks resumes nested unless ThreadSleep'd;
  - on the main state: `Yield`/`Sleep` are no-ops, `WaitForNextFrame`/`WaitForCallbacks` are silent no-ops, and the blocking waits raise `attempt to yield from outside a coroutine` (the VM's own error).
- **`kill(thread)`:** flag 4 and detach. **`isRunning(handles…)`:** any live. **`sleep(h)`/`wake(h)`:** counted; wake resumes at 0.
- **`doString(text)`:**
  - the state is `current ?? main`; compile with chunk name = the text (`NativeLuaCompiler`); a compile error → `["FAILED"]`;
  - else start with nresults −1; every result is converted with `luaL_tolstring` rules;
  - if any value came back, the thread is killed;
  - returns the strings.
- **`pcallMain(fn, args)`:** the main state; errors are swallowed into the dev log; yields are refused by the VM.
- **`callAsThread(fn, args)`:** `start` with nresults 0 (callbacks).
- **The engine API registry:**
  - `registerAll(names)` creates every name from the slice's `engine_api.json` as a stub. A stub is called → the coverage report counts it, the dev log names it once, and it returns no values.
  - `bind(name, native)` replaces a stub.
  - `coverage()` → `{name: (calls, implemented)}`.
- **`LuaHost`:** `readResource(name)` from the slice's `scripts/`.
  - A `.lua` in `scripts/` is an edited script and wins: it is compiled.
  - Else `.luac` (shipped bytecode).
  - Plus the dev log and the deterministic clock and time.

**Interfaces (Produces):**

```dart
class ScriptThread { LuaThread get co; int flags; LuaTable get handle; bool get finished; }
class ScriptManager {
  ScriptManager(LuaVm vm, {required int Function() frameNumber, required int Function() flushCounter, void Function(String)? log});
  ScriptThread? current;
  ScriptThread? threadOf(LuaThread L);
  ScriptThread? start(Object? fn, List<Object?> args, {int nresults = 0});   // null if fn isn't a function
  void walk(double dt);
  int yieldSleep(LuaThread L, double seconds);   // return L.yield(0)-style; no-op on main
  int yieldNextFrame(LuaThread L); int yieldCallbacks(LuaThread L);
  int yieldOn(LuaThread L, int flag, void Function(ScriptThread) register);   // controller / dlg waits
  void release(ScriptThread t, int flag);
  void kill(ScriptThread t); bool isRunningHandle(Object? h); void sleep(ScriptThread t); void wake(ScriptThread t);
  List<String> doString(String text);
  void pcallMain(Object? fn, List<Object?> args);
  Iterable<ScriptThread> get threads;            // list order
  void killAll();                                // LoadScript reset
}
class EngineApi { void registerAll(Iterable<String> names); void bind(String name, LuaNativeFn fn);
  Map<String, (int calls, bool implemented)> coverage(); }
```

**Steps:**
- [ ] **Step 1: Write the failing tests** (Lua text compiled by the native compiler; natives `Yield`, `Sleep`, `WaitForNextFrame`, `WaitForCallbacks`, `ThreadStart`, `ThreadKill`, `ThreadIsRunning`, `GetCurrentThread` bound for the test):
  - **Nesting:** `ThreadStart` runs its function before returning; nested starts restore `current`; the handle `==` `GetCurrentThread()` inside.
  - **Yield timing:** a thread that yields before the walk resumes in that frame's walk; one that yields inside the walk resumes next frame.
  - **Threads started during the walk:** a thread started inside the walk by a non-tail thread is visited in the same pass; by the tail thread, next frame.
  - **Sleep** releases after the frame dts sum ≥ s (Sleep(0) at the next visit; a NaN never releases).
  - **WaitForNextFrame** releases exactly one frame later. **WaitForCallbacks** releases after a flush-counter change.
  - **Main state:** Yield, Sleep and WaitForNextFrame are no-ops; a blocking wait raises the VM's yield error (caught by `pcallMain`, logged).
  - **ThreadKill** of another thread: never resumed, unlinked next walk. Of itself: runs to its next yield. `ThreadIsRunning(dead, live)` is true.
  - **Errors** end the thread, are logged, and are not thrown into Dart.
  - **`doString`:**
    - `"return 1, nil, true"` → `["1", "nil", "true"]`;
    - `"x = ="` → `["FAILED"]`;
    - `"Yield(); y = 1"` → `[]`, and y is set at a later walk;
    - a runtime error → `[]`.
  - **Coverage:** an unknown engine name called twice → coverage `(2, false)`, one log line.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** analyze clean.
- [ ] **Step 5: Commit** (`sp4d: mcsm_game — the ScriptManager (threads, waits, nested starts, DoString, main pcall) and the engine API registry`).

### Task 3: Engine objects in Lua

**Files:**
- `packages/mcsm_game/lib/src/lua/{objects.dart, symbol_ud.dart, vector_ud.dart, args.dart}`;
- `test/objects_test.dart`.

**Behaviour** (REPORT-engine Q3, Q4 marshalling):
- **`ObjectCache`:** one `LuaTable` per engine object (`{__ScriptObject = LuaUserdata(obj)}`), held until the object dies.
  - Agents get `mProps` (their props handle table) and no metatable.
  - Handles get the PropertySet metatable (`__index`/`__newindex` → property get/set) when the handle is a PropertySet, else the ScriptObject metatable (`__tostring` → `"Cached Object: <decimal crc>"`, ruling on the quoting).
  - `kill(obj)` nils `__ScriptObject` and `mProps` and drops the entry.
- **Symbol userdata:**
  - payload = CRC-64, a new userdata per push;
  - `__eq` through `luaToSymbol` on both sides (string/number → lower-cased CRC; Symbol → itself; else 0);
  - `__concat`: `sym .. s` → a continued CRC; `s .. sym` raises (luaL_checktype message);
  - `__tostring`: `symbol: "<u64 decimal>"`.
- **Vector3 userdata** (mutable `[x, y, z]` float32):
  - `__index`/`__newindex` take x, y, z only (non-numbers write 0);
  - `__add`, `__sub`, `__unm` → new vectors; `__mul`: a number → scaled, a vector → the dot product (number);
  - `__eq`: both Vector3 and dist² < 1e−8;
  - `__tostring`: `"%f,%f,%f"`.
- **Plain tables:** Color `{r,g,b,a}`, Quaternion `{x,y,z,w}`, Vector2 `{x,y}`, TRange `{min,max}`, Polar `{r,yaw,pitch}`.
- **Argument helpers:**
  - `luaToSymbol`;
  - `luaToAgent` (name/number/Symbol → find, case-insensitive over the active scenes; an agent table; a HOI table);
  - `luaToHandle(ext)` (a name gets the extension if missing; a Symbol; any HOI table; **not** an agent table);
  - `luaToScene` (also an agent → its scene);
  - `luaToController` (a controller table only).
  - All silent on failure.
- **Typed values** `pushTyped`/`toTyped(targetType)`, per the Q4 tables, over the typed-mirror JSON values.
  - int32 from a number truncates (out of range → 0x80000000); from a string, atoi.
  - float from a string, atof.
  - bool from a string: true iff the string is one of `true 1 True TRUE t T`.
  - String from a number: `%.14g`.
  - A ScriptEnum pushes its `mCurValue`.
  - LanguageResProxy → its text (4d resolves it through landb; until then the id as a string, logged).
  - Failures → `null` = no write.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - **Identity:** the same agent object → the same table, so it works as a table key and keeps fields set by scripts; after `kill`, `__ScriptObject` is nil.
  - **Symbols:**
    - `sym == "Game Selectable"` and `"GAME SELECTABLE" == sym` (with Task 1's patch) are true;
    - `sym == nil` is false;
    - `sym .. "x"` is a Symbol of the continued CRC;
    - `"x" .. sym` raises;
    - `tostring(sym)` gives `symbol: "<decimal>"`.
  - **Vectors:** `v.x = "a"` → 0; `v * v` is the dot product; `v * 2` scales; `-v` negates; two vectors 1e-5 apart compare equal; `tostring` uses six decimals.
  - **Typed conversions:** every row of the Q4 tables, both directions. An agent table as a `luaToHandle` argument → null.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass.**
- [ ] **Step 5: Commit** (`sp4d: engine objects in Lua — cached ScriptObject tables, Symbol and Vector3 userdata, argument helpers, typed values`).

### Task 4: `PropertyStore` with deferred key callbacks (`mcsm_runtime`)

**Files:**
- `packages/mcsm_runtime/lib/src/property_store.dart` (new);
- `lib/src/property_view.dart` (becomes a view over the store);
- `lib/src/runtime.dart` (chore output written through the store, equality-guarded);
- `test/property_store_test.dart`.

**Behaviour** (REPORT-engine Q1e, Q4):
- **`PropSet`:** typed keys (`FlowProp`-like `{key crc, name?, type, value}`) plus an ordered parent list (other `PropSet`s by name), with flags.
  - **Lookups** go to the own keys, then parents depth-first in list order.
  - **Sources:** resource sets (`.prop` records from `json/prop/`), agent sets (the agent's local keys + its parent props, from the manifest's typed keys, Task 5), runtime sets (named, created on demand), and the Game Logic binding.
- **`set(key, typed)`:**
  - a missing key (own + parents) → false (no-op);
  - else, if the key is only in a parent, a **local override** is created;
  - an Equivalent value → no write, no callback;
  - else write, mark this set's record dirty, queue the set once, and propagate the mark to child sets that inherit the key (not to those that override it).
- **`create(key, type, [value])`:** an existing local key keeps its type and value (INFERRED). **`remove(key)`:** the local key only, no callbacks (ruling: open in the trace).
- **Callbacks:**
  - `addKeyCallback(set, key, fn)`, deduplicated (same key and set, `identical` fn); the key may not exist yet;
  - `removeKeyCallback`; `hasKeyCallback`.
- **`flush(run)`:**
  - `counter++` (always);
  - then per queued set, up to 10 rounds while re-dirtied: each dirty record's callbacks in insertion order, through `run(fn, keySymbol, currentValue)`. The current value is re-read from the registering set (null if gone).
  - Sets queued during the flush are processed in it.
- **Chore output:** `Runtime`'s per-frame chore property values → the store with the equality guard (AnimationManager 0x95ed30). `PropertyView` reads and writes go through the store, so the camera director, world and look-at keep working.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - **Parents:** depth-first lookup; a write to a parent-only key creates the override and leaves the parent unchanged; a missing key → no-op.
  - **Coalescing:** two writes then a flush → one callback with the final value; set-then-restore → one callback with the restored value; an Equivalent write → nothing.
  - **Propagation:** a parent's write reaches a child that inherits the key, not one that overrides it.
  - **Flush rules:** a callback registered during a flush for a set queued in it runs in it; `counter` advances on an empty flush; duplicate registration is ignored.
  - **Chores:** a chore writing `Runtime: Visible` → the store holds it, its callback fires at the next flush, and an unchanged chore value doesn't re-fire.
  - The existing `runtime_test` and `d1_data_test` (slicedata) pass unchanged.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass** (including `-t slicedata`).
- [ ] **Step 5: Commit** (`sp4d: PropertyStore — parents, local overrides, deferred key callbacks with the exe's flush rules; chores write through it`).

### Task 5: Slice additions — scripts, views, symbols, engine API names, typed agent keys, added scenes

**Files:**
- `tools/mcsm/lib/src/slice_job.dart`;
- `tools/mcsm/lib/src/{slice_scripts.dart, slice_symbols.dart}`;
- `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (added scenes keep their scene agent);
- tests `tools/mcsm/test/slice_scripts_test.dart`, `slice_command_test.dart`.

**Output** (all under the slice dir, off-repo):
- **`scripts/<name>.luac`:** the decrypted shipped chunk of every `.lua` the episode mount resolves.
- **`scripts/view/<name>.lua`:** unluac's view, when `--views` is given. It runs `/Volumes/external/mcsm-data/tools/unluac.jar` with the local JDK; a missing jar or java is a warning.
- **`scripts/index.json`:** `{name: {file, chunkName, archive, sha256}}`.
- **`symbols.json`:** `{hex: name}` for every `$sym`/`$handle` crc in the slice's records and flows that the record names, the Lua constants, the chore names or the script literals resolve.
- **`engine_api.json`:** the 1,263 registration names, from the exe's registration table (`SymbolTable` / the static-initializer scan used by `research/2026-10-12/sp4/lua_reg_table.py`, ported to Dart in `tools/mcsm`).
- **The manifest:** each agent gains `localKeys` (typed: `{name?: {type, value}}` keyed by hex) and `parents` (prop names). **Added scenes:** `--add-scenes a.scene,b.scene` walks them like the overlay scenes, but keeps their scene agents (kind `scene`, `scene` field set), and lists them under the manifest's `scenes` with their `Scene Render Priority`.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - **`slice_scripts_test`:** a fake install with a bytecode `.lua`, a source-form `.lua` and a nested-proto chunk. `scripts/x.luac` equals the decrypted bytes; the index has the sha256 and chunk name.
  - **`slice_command_test`:** a fake scene with a local key and a parent prop. The agent's `localKeys` has the typed local key, `parents` lists the prop, and `--add-scenes` keeps the added scene's agent.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass.** Re-slice the treehouse with `--views --add-scenes logic.scene` (more UI scenes follow from Task 11's boot census). Expected: 0 failed; `scripts/` has the Ep101 mount's chunks; `engine_api.json` has 1,263 names.
- [ ] **Step 5: Commit** (`sp4d: the slice carries scripts (luac + unluac views + index), symbols, engine API names, typed agent keys and added scenes`).

### Task 6: `SceneManager` and LoadScript

**Files:** `packages/mcsm_game/lib/src/scenes.dart`, `lib/src/session.dart` (the reset path), `test/scenes_test.dart`.

**Behaviour** (REPORT-engine Q5):
- **Scenes** come from the slice manifest's `scenes` (main + added); each has its agents.
- **The active list** is sorted by `Scene Render Priority` ascending, ties in activation order. Hidden flags persist per scene.
- **The single pending-open slot:** last wins, and the code string is built per the rules. **The add queue:** deduplicated, the first code wins, an empty default. **The remove queue.**
- **`process(dt)`** (frame step 8):
  1. scene time;
  2. if an open is pending: `RemoveAll` (`dlg.stopAll()` without finish callbacks; close every scene, killing its agents' objects) → activate → agent-setup callbacks (main pcall per agent × callback) → `doString(code)` thread → `EngineOnSceneOpenFinished(handle)` thread → clear the slot (a SceneOpen issued meanwhile is dropped);
  3. the add loop (re-reading the queue; activate if inactive; always run the code and `EngineOnSceneAddFinished`);
  4. the removes (no dialog stop).
- **Queries:**
  - `isActive` (false until processed);
  - `bottomScene` (the first visible in the list);
  - `activeNames(withExt)`, including the exe bug of repeating the head without `true`;
  - the scene agents.
- **`LoadScript`** pends a reset. At the next ScriptManager update, before the walk:
  1. `doString("InputMapperDeactivateAll()")`;
  2. kill all threads; clear engine refs and agent-setup callbacks;
  3. a new VM;
  4. `loaded = false`;
  5. main-pcall `_engine.lua`, `_system.lua`, then the script.

  A LoadScript issued during that init chains to the next frame.

**Steps:**
- [ ] **Step 1: Write the failing tests** (two fake scenes from a synthetic manifest; Lua via the session):
  - `SceneOpen("a", "Fa")` runs `Fa()` at the next process, after the agent-setup callbacks;
  - `SceneIsActive` is false before the process and true after;
  - a SceneOpen inside `Fa`'s first segment is dropped;
  - a SceneAdd during the add loop runs in it; re-adding an active scene re-runs its code;
  - opening a second scene stops a running dialog, and its DlgWait waiter stays blocked;
  - `SceneGetBottomScene` skips hidden scenes;
  - LoadScript resets the VM (a global set before is gone; a running thread never resumes) and runs the script on main.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass.**
- [ ] **Step 5: Commit** (`sp4d: SceneManager (single open slot, add/remove queues, RemoveAll, activation, hooks) and the LoadScript reset`).

### Task 7: The frame (`GameSession.tick`)

**Files:**
- `packages/mcsm_game/lib/src/session.dart`;
- `packages/mcsm_runtime/lib/src/runtime.dart` (phases: `advanceControllers`, `updateChores`, `applyChoreProperties`, `updateWorld`);
- `test/session_test.dart`.

**The order** (REPORT-engine Q1). The frame number++ and the dt come first. Then:
1. controllers (end callbacks; controller waits resume nested);
2. **if dt ≤ 0, stop here**;
3. flush #1;
4. input (4d-2 feeds events; empty here);
5. flush #2;
6. scenes;
7. pending agent setup (+ flush);
8. the ScriptManager: queued calls → the pending LoadScript reset → the walk;
9. flush #3;
10. flush #4;
11. the chore update;
12. the property apply;
13. flush #5;
14. triggers (none in SP4);
15. the Periodics: `DlgManager.update()`, then `IdleManager.step`;
16. `EnginePostUpdate` (a main pcall, if enabled by `SetDoPostUpdateScriptCall`);
17. flush #6;
18. render bookkeeping (the RenderDelay counter).

`GetFrameTime` = dt.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - a key callback fired by a thread's write runs at flush #3 of the same frame (before the chore update);
  - a chore-written key's callback runs at flush #5, before `DlgManager.update` in the same frame;
  - a thread waiting on `ChorePlayAndWait` resumes inside the controllers step of the frame after the chore's end;
  - `EnginePostUpdate` runs after the dialog update;
  - a dt of 0 runs only the controllers;
  - `WaitForCallbacks` called in the walk releases at the next frame's walk.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** `mcsm_runtime` `dart test` (incl. slicedata) green.
- [ ] **Step 5: Commit** (`sp4d: GameSession.tick — the exe's frame order with the six flush points`).

---
### Task 8: Agents, the scene camera, chores and controllers

**Files:**
- `packages/mcsm_chore/lib/src/controller.dart` (the exe's flag model), `packages/mcsm_chore/test/controller_test.dart`;
- `packages/mcsm_game/lib/src/api/agents.dart`, `api/chores.dart`, `api/idle.dart`, `lib/src/scenes.dart` (agent transforms, runtime props, camera layers);
- `packages/mcsm_game/test/api_agents_test.dart`, `test/api_chores_test.dart`.

**Interfaces:**
- Consumes: `GameSession`, `LuaContext.toAgent/toScene/agentTable`, `Runtime.playChore`, `PropertyStore` (Tasks 4, 6, 7).
- Produces: `LuaContext.controllerTable(Controller)`, `LuaContext.toController(Object?)`, `GameAgent.position` (local translation), `GameAgent.runtimeProps` (`PropSet`), `GameScene.cameraLayer` (agent list, front = top), `SessionCamera.changed(GameScene)`.

**Behaviour** (REPORT-api-engine §A–§C, §F):
- **Controllers** (C0): `fresh` (Play/Pause/FadeIn) skips one UpdateAll; at the end `0x8` → the next UpdateAll fires the end callbacks, deactivates unless paused, and sets `finished` (also when end-paused); a length below 1e-4 kills; `IsPlaying` = active ∨ fresh; `Kill` fires the end callbacks synchronously (re-fires on a second Kill); `Stop` deactivates without end callbacks; `FadeOut(t, eased)` completes into "reached end" (immediate path: finished, no end callbacks); `FadeTo(t, target, pauseAtEnd)` linear; `SetScene` → dt × the scene's time scale; dead controllers read as missing (GetTime 0, GetLength/Priority/Chore nil, IsPlaying false, setters no-op). D1's existing behaviour (end-pause hold, fresh frame, the masters' cuts) must not change.
- **Chores:** `ChorePlay(chore[, prio[, from, to, …]])` (100 only when nargs == 1, nil → 0, remap pairs while i < nargs, never looping, no scene binding, the controller table or nil); `ChorePlayAndWait` (yields on the end callbacks, returns nothing, nothing on a missing chore); `ChoreGetAgents` (0-based names).
- **Controller bindings:** the C table (GetChore/Length/Priority/Time/Contribution, IsPlaying/IsPaused, Kill/Pause/Play/Stop, SetEndPause/Priority/Scene/Time/TimePercent/TimeScale/Contribution/Looping, FadeOut/FadeTo, ControllerWait = the IsPlaying gate).
- **Agents:** AgentExists, AgentGetPos/SetPos (local, immediate, a bad vector → origin, no property write), AgentGetProperties/GetRuntimeProperties, AgentGetProperty/SetProperty/HasProperty, AgentIsParentProperty (`.prop` appended, recursive), AgentHide (immediate flag; a scene agent hides its scene; "Runtime: Visible" written into the runtime props, created if missing; recursive over attachments; a missing arg2 shows), AgentIsHidden (nil for no agent), AgentRestore(a, 1) (Location Info from the scene data, the runtime set's callbacks processed now), AgentSetSelectable ("Game Selectable").
- **Scene camera** (§D): per-scene camera layer; CameraPush (push_front if not top, then the change callbacks synchronously), CameraPop (remove anywhere; callbacks only if it was current), CameraActivate (no-op if exactly [cam]; else clear + push); `SceneGetCamera` = the cached current or the first live layer top; change callbacks = `SceneAddOnCameraChangeCallback` names resolved at fire time, main pcalls with the camera agent's name. The runtime's `CameraDirector` follows the session's current camera.
- **Idle defaults** (§F): IdleGetSlotDefaults (a generic table aliasing the prefs value in place), IdleSetSlotDefaultsTransitionStyle / BasePriority writing `IdleManager.defaults`.

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - controller: fresh frame, end → finished while end-paused, Kill fires end callbacks synchronously and twice, Stop fires none, FadeOut completion ends the controller on the next update, FadeOut(0) finishes without end callbacks, IsPlaying for fresh/paused/ended;
  - `ChorePlay(c, nil)` plays at priority 0 and `ChorePlay(c)` at 100; remap pairs; `ChoreGetAgents` index 0;
  - `ChorePlayAndWait` resumes in the controllers step after the end; a killed chore releases its waiter at once (nested);
  - AgentHide on the scene agent hides the scene (SceneGetBottomScene skips it); AgentIsHidden(nil) is nil; AgentSetPos with a bad vector writes the origin; AgentGetPos returns a fresh Vector3;
  - CameraPush fires the change callback inside the call with the new camera's name; CameraPop of a non-current camera fires nothing.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** `mcsm_chore` and `mcsm_runtime` suites (incl. slicedata) green.
- [ ] **Step 5: Commit** (`sp4d: agents, scene cameras, chores and controllers as the exe binds them`).

### Task 9: The dialog API, the real FlowHost, evaluation and subtitles

**Files:**
- `packages/mcsm_flow/lib/src/exec/*` (evaluation run modes 2/3, the node finder, child starts, Pause/Resume, StopAfterNodeCompletes, `strip`);
- `packages/mcsm_game/lib/src/session_flow_host.dart` (Exchanges, idles, jumps, Script nodes), `lib/src/api/dialog.dart`, `lib/src/api/subtitles.dart`, `lib/src/subtitles.dart`;
- tests: `packages/mcsm_flow/test/evaluate_test.dart`, `packages/mcsm_game/test/api_dialog_test.dart`, `test/subtitles_test.dart`.

**Behaviour** (REPORT-api-dialog; REPORT-executor; REPORT-rules):
- **FlowHost:** dialogs from the slice's `flows/` by handle; `playExchange` → `Runtime.playChore` (an Exchange-generated chore flagged 0x400000) returning a `FlowController` over the Task 8 controller; `setIdle`/`clearIdleGroup` → `IdleManager`; `startScript` loads the text with `_ENV` = `{self = nil}` over the globals and starts a ScriptThread; `timeScale` = the bottom scene's.
- **Run modes 2/3** (`DlgEvaluateToNode` §B): a context id; the finder (class ids, 21 = any, stop on first; a match posts type-4 at 2000; the 12 pre-update-stop kinds); ≤ 3 × (update, processCommands({jump, stopAfter})); no mode-1 hooks; the mode table (Exit holds in 2, passes in 3; Jump behaviours 1/3 count in every mode; Conditional mode 3 fires the type-23 callback and NoteExecuted). The result table `{["Node ID"], NodeID, Dlog, Type = Symbol}` or nil.
- **Choices:** "First Line" = a mode-2 evaluation to the first Exchange (+1 context id, input ids), the line's text through `strip` (`[…]`, `{…}` with the space rules, trim); "Choice Display Text" raw.
- **Bindings:** DlgRun (node or child start), DlgRunAndWait/DlgWait, DlgStop (`gettop == 2` rule, deferred inside the update, fire → finished callbacks), DlgStopAfterNodeCompletes, DlgIsRunning, DlgPause/DlgResume (controller and Time conditions), DlgPreload no-op, DlgSelectChoice, DlgGetChoices, DlgGetCurPlaybackController, DlgGetCurrentDialog, DlgGetCurrentNode, DlgGetObjUserPropsValue (0 vs 1 values), DlgIsObjVisible (id and input-id side effects), DlgSetCallbackNodeBegin/End, DlgAddCallback*, DlgClearRuntimeState (returns its arguments), GameLogicGet/GameLogicSetAgent, RulesExecute.
- **Subtitles** (§C): one Subtitle per LanguageRes resource at play (ids from 1, skipping live ones; `dialog_instance` 0); create/destroy on the contribution edges at the Subtitle periodic (ahead of DlgManager), destroy synchronously on the controller's death; hidden/empty gates; begin/end sequence with the speaker set; setters replace; callbacks are ScriptThreads with the id; getters per the table (GetDlgInstanceID 0, GetText stripped per the pref, GetLangResID a decimal string, GetAgentName through the agent maps).

**Steps:**
- [ ] **Step 1: Write the failing tests:**
  - `strip` on the dossier's example and the space/dot rules;
  - evaluation: a mode-2 run halts at an Exit, mode 3 passes it; a Jump counts in mode 2; no begin/end callbacks; one context id consumed; nil when nothing matches;
  - First Line of a choice whose chain is Exchange → the stripped first line; each round's ids advance as the dossier counts (4 choices → 8 instance ids);
  - DlgStop(id, false) leaves a DlgWait waiter blocked, DlgStop(id) releases it nested; DlgStop inside a callback during the update is deferred;
  - DlgGetObjUserPropsValue returns 0 values for an object without user props and 1 (nil) for a missing key;
  - a Script node's `self` is nil in its `_ENV`, and globals it sets land in `_G`;
  - a subtitle's create callback runs as a thread with the id when the voice line's block starts; destroy runs synchronously when the Exchange is killed by a choice.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** `mcsm_flow` suite green (treehouse data tests unchanged).
- [ ] **Step 5: Commit** (`sp4d: the Dlg* API over the flow executor — evaluation modes, the real FlowHost, subtitles`).

### Task 10: Properties, resources, prefs, containers and the boot setters

**Files:** `packages/mcsm_game/lib/src/api/properties.dart`, `api/resources.dart`, `api/boot.dart`, `api/input.dart`, `api/text.dart`, `lib/src/resource_sets.dart`; tests `test/api_properties_test.dart`, `test/api_boot_test.dart`. Save the boot dossier as `research/2026-10-12/sp4d/REPORT-boot.md`.

**Behaviour** (REPORT-engine Q4, Q8; REPORT-api-engine §D–§F; REPORT-boot):
- **Property sets by argument:** handle tables, resource names (`.prop` appended), nil and `GetPreferences()` as REPORT-boot traces; PropertyGet/Set/Exists/Create (type names)/Remove/AddGlobal/HasGlobal/GetGlobals/MakeLocal/GetKeys; key callbacks Add/Remove/Has/AddMulti (Task 4's store; registration resolves names at registration); `PushTypedValue` of PropertySet-typed keys.
- **Resources:** ResourceExists (a table → true), ResourceGetName, FileStripExtension/FileSetExtension, Create (in-memory user resource; false if it exists), Load, BundleGetResource, Save (never writes; a boolean), CRCToSymbol (symbols.json), the resource-set functions and `ResetGame` per REPORT-boot, modelled from the slice's mount; the archive/cache functions as REPORT-boot says (faithful returns, no work).
- **Containers:** 0-based indices; keyed lookup; Insert/Set.
- **Boot setters and platform:** the §F table, GetUserSystemLanguage → "english", LangSetCurLanguage, the Is*/Platform* PC retail values, WalkAnimatorUse* returning their arguments, Print/CreateEventLogEvent/PlatformReport* no-ops.
- **Input, cursor, text, sound** (headless): InputMapperActivate/Deactivate/DeactivateAll with the pending list and the tail merge at dispatch (no events in 4d-1), CursorHide, RolloverResetStatus, TextGetExtents (REPORT-engine Q8: zero tables), SoundPlay → nil for a missing sound.

**Steps:**
- [ ] **Step 1: Write the failing tests:** PropertyGet/Set on a `.prop` by bare name and on prefs; PropertyCreate of each type the boot uses; a PropertySet-typed key reads as a handle table; containers 0-based; Create twice → true then false; WalkAnimatorUsePrioritiesVer2 returns its arguments; the boot trace's load-time calls (REPORT-boot list) return the documented values.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass.**
- [ ] **Step 5: Commit** (`sp4d: properties, resources, containers, prefs and the boot-time engine calls`).

### Task 11: Boot to the treehouse

**Files:** `packages/mcsm_game/lib/src/boot.dart`, `tool/census.dart` (the coverage report), `test/boot_test.dart` (tag `slicedata`); `tools/mcsm` re-slice with the UI scenes if the census needs them.

**Behaviour** (REPORT-boot; spec "Boot"):
- `GameSession.boot()` runs the exe's sequence (the init files, the subproject boot, the Ep101 episode start as `SubProject_StartEpisode` → `ResetGame` performs it) and then the slice entry: `Game_EndScene("ForestTreehouse")` from a ScriptThread with the prologue's state applied (REPORT-boot Q7).
- The census tool boots a slice for N frames and writes the coverage report (every engine name called, bound or stub, with counts) and the dev log to the drive.
- Every engine function the boot calls is bound or ruled a faithful no-op (with its return values) in the owning area file.

**Steps:**
- [ ] **Step 1: Write the failing test** (`slicedata`): boot the treehouse slice; within 200 frames `adv_forestTreehouse.scene` is active with the logic and UI scenes the boot adds, `ForestTreehouse()` has run, and the dev log has no Lua runtime errors.
- [ ] **Step 2: Watch it fail.**
- [ ] **Step 3: Implement,** driven by the census: bind or rule each called stub, citing the dossier; re-slice with `--add-scenes` for the UI scenes the boot adds.
- [ ] **Step 4: Watch it pass;** every suite green.
- [ ] **Step 5: Commit** (`sp4d: boot — the system scripts, the Ep101 start and the slice entry to the treehouse`).

### Task 12: The D1 opening headless, against SP3f

**Files:** `packages/mcsm_game/lib/src/event_log.dart` (the session's event log in the SP3 format), `test/d1_test.dart` (tag `slicedata`), `tool/census.dart` (the run report).

**Behaviour:**
- The booted session plays the treehouse opening through the game's own Lua (`Game_NewScene` → `Game_StartScene` → `Dialog_Run`) to the first choice, then takes the default.
- The event log (chores, lines, sounds, visibility, cameras, choices) compares with SP3f's D1 baseline on the drive; each difference is either fixed or explained by a traced rule that SP3f's driver didn't model (a ledger ruling).
- The run report lists the engine names called (bound/stub) and the logic values at the first choice.

**Steps:**
- [ ] **Step 1: Write the failing test** (`slicedata`): booted, the first choice registers 4 choices whose texts match the treehouse data; the voice lines before it play in D1's order with D1's start times (± one frame); the default choice is taken when the timer ends.
- [ ] **Step 2: Watch it fail.**
- [ ] **Step 3: Implement** the event log and fix what the comparison finds.
- [ ] **Step 4: Watch it pass;** every suite green; the run report written.
- [ ] **Step 5: Commit** (`sp4d: the D1 opening runs on the game's own Lua — event log vs SP3f, coverage report`).

### Task 13: Docs and memory

**Files:** `docs/formats/lua-runtime.md`, `docs/formats/dialog-runtime.md` (evaluation modes, DlgPause, subtitles), a new `docs/formats/engine-api.md` (the binding conventions, objects, frame order, scenes, properties; sourced), `docs/memory/status-sp4d1.md`, `CLAUDE.md` index.

**Steps:**
- [ ] **Step 1:** Write the format facts confirmed in 4d-1 with their [EXE]/[LOCAL]/[INF] tags; correct REPORT-engine's "end-paused never finishes" and "handler names resolved once" where the docs repeat them.
- [ ] **Step 2:** Status memory: what runs, the coverage numbers, the open items for 4d-2.
- [ ] **Step 3: Commit** (`sp4d: docs and status for the headless game session`).
