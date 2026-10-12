# SP4d research: the engine API under the game's Lua — frame order, waits, objects, properties, scenes, callbacks (S1 GameApp.exe)

This report was saved by the session from the researcher's returned report (2026-10-12). The researcher traced Q1, Q2, Q6 and Q7. Q3/Q4 (objects and properties) and Q5/Q8 (scenes and text) came from two sub-researchers; the lead re-verified their headline claims in the exe:
- the patched mixed-type `__eq` [0xa15590];
- the key-callback arguments [0x442e00];
- agent-setup callbacks as a main-state pcall [0x4ee77e];
- camera-change callbacks as a main-state pcall [0x49af5c].

Helpers and the table of about 150 named addresses are in this directory: `names.tsv`, `reach.py`, `vtname.py`. Disassembly dumps stayed in the session scratchpad.

**Evidence tags**
- `[EXE 0x…]` is an address in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm`.
- `[LOCAL …]` is game data or the pseudo-decompiled Ep101 Lua.
- **PROVEN** means read in code; **INFERRED** means deduced.

**Logging in this build.** Every "ScriptError"/"ScriptOutput" site only selects a console channel. The message builder 0x514bd0 returns an empty constant, and no print follows. So **every engine-reported error is silent**: there is no observable output [EXE 0x514bd0, 0x5122b4, 0x51756c].

## Headlines (things that change current assumptions)
1. **Key callbacks are deferred, not synchronous.**
   - A property write marks the callback record dirty and queues the PropertySet.
   - The callbacks run at the next flush 0x42d460. There are six flushes per frame (plus some inside scene code).
   - Each callback then gets the key's **current** value (as of the flush) and the key, in a **new ScriptThread** resumed immediately.
2. **The exe's VM patches equality for mixed types.**
   - `luaV_equalobj_` 0xa15590 is called by OP_EQ [0xa16732] and lua_compare with no tag pre-check.
   - When the tags differ (and L≠NULL), it tries `__eq` of operand 1, then of operand 2, and returns the truthiness of the result. If both are nil, the result is false.
   - Scripts rely on this: key callbacks compare their Symbol key with string literals.
   - **`mcsm_lua`'s `equalObj` must change.** `rawequal` stays raw.
3. **Engine objects are Lua tables `{__ScriptObject = ud}`, one cached table per object.**
   - Agents have no metatable and carry `mProps`.
   - Symbols and Vector3 are full userdata.
   - Thread handles are tables `{co, lightud}`.
4. **Who runs in a ScriptThread and who runs on the main state:**
   - **ScriptThread** (new coroutine, resumed immediately): property key callbacks, input handlers, SceneOpen/SceneAdd code strings and their Finished hooks, dialog callbacks, triggers, LUAFunction callbacks.
   - **Plain pcall on the main state** (no thread, `Yield` is a no-op, errors silent): agent-setup callbacks, camera-change callbacks, `EnginePostUpdate`, `EngineOnScenePreOpen`.
5. **LoadScript is a deferred full Lua reset.**
   - It kills all threads, closes the state, and re-runs `_engine.lua` → `_system.lua` → the script.
   - **SceneOpen kills no threads**, but it closes **every** scene and stops **all** dialogs.

---

## Q1. Frame order

**Frame function 0x655f90** [EXE, PROVEN call order]

| # | Step | Address |
|---|---|---|
| 1 | Frame timer: frame counter `[0xdd3ce8]++` (`GetFrameNumber`), frame-cap sleep, dt → `[0xdd3cec]` (below) | 0x5ab110 |
| 2 | **`PlaybackController::UpdateAll(dt, rawDt=[0xdd3d0c])`**: advances controllers. For a controller that reached its end in the previous frame (flag 0x8), it fires the **+0x8c "end" callbacks**. **ChorePlayAndWait/ControllerWait threads resume here, nested.** | 0x656175 → 0x5fdc00 |
| 3 | **If dt ≤ 0, skip to step 22.** No input, scenes, scripts, chores, dialogs, post-update or render. | 0x656182 |
| 4 | Unidentified/platform work (0x522dd0/0x522de0/0x522f90); build-info 0x687550; GOG Galaxy 0x834d60; 0x5a3440(6); 0x5a2c40(6) | |
| 5 | **FLUSH #1** of property callbacks | 0x42d460 |
| 6 | **Input dispatch** to InputMapper handlers (Q1a) | 0x5746a0 |
| 7 | **FLUSH #2** | |
| 8 | **Scene processor** (Q1c, Q5): pending SceneOpen → adds → removes; agent setup inside activation | 0x4a3590 |
| 9 | **Pending agent setup** (agents created at runtime), with an internal flush | 0x4ee940 |
| 10 | 0x5a2c40(6); SaveLoadManager | 0x55e260 |
| 11 | **ScriptManager update**, in order: GC policy → 0x4f0b70 → **thread-safe queued named calls** 0x6f86b0 (each a ScriptThread) → **pending LoadScript reset** (Q5) → **thread walk** 0x6f6030 → orphaned wait-object list | 0x51d0d0(dt) |
| 12 | **FLUSH #3** | |
| 13 | Old "Dialog System" (Dialog* bindings, object 0xdd5a88) | 0x607320 |
| 14 | **FLUSH #4** | |
| 15 | **`ChoreInst::UpdateAll`** | 0x7dcdc0 |
| 16 | **AnimationManager**: applies the mixed chore property values to keys (Q1e) | 0x960530(−2) |
| 17 | **FLUSH #5** | |
| 18 | 0x5a2c40(6); 0x815a70 and 0x7dba80(dt) (camera/agent related, unidentified); **trigger Entered/Exited** → named global Lua functions as ScriptThreads | 0x6d83a0 (→ 0x6d79b0 → 0x513950) |
| 19 | **Periodic list**, head → tail, `vfunc[1]`; includes `DlgManager::Update` | [0x656241] |
| 20 | 0x658170; 0x6dc1c0(dt); 0x5a2c40(6); 0x57c560→0x57d680; 0x66f110 (unidentified) | |
| 21 | **`EnginePostUpdate`** if `[0xe02d51]` (`SetDoPostUpdateScriptCall`) (Q1b) → **FLUSH #6** → resource/download pumps → **render** 0x655d90 (also consumes `RenderDelay`) → 0x580df0 | 0x6562ae |
| 22 | Always: present/overlay 0x48bc50, 0x6480e0, handle unloading 0x45db20, 0x5aaea0, frame-time stats | |

**Audio** runs on its own thread: the FMOD Studio `System::update` caller is the thread proc 0x7a9010, created at 0x7a9543. It is not in this function [PROVEN].

**Frame dt `[0xdd3cec]`** [0x5ab110, PROVEN]
- raw = real elapsed time (QPC);
- if raw > 5.0 → 0, else min(raw, 0.1);
- a one-shot override `[0xd892a4]` is used when it is ≥ −1e−6, and is reset to −1 each frame;
- × global time scale `[0xd892e4]` (1.0; `SetTimeScale` clamps to 0..10; unused in Ep101);
- × 0 if the platform reports paused (`Platform_PC` slot 25 = always false);
- replaced by the fixed dt `[0xdd3d00]` when > 0.
- `GetFrameTime()` returns this value [0x74eb00].

**(a) Input** [PROVEN]
- Runs at step 6, only when dt > 0.
- 0x5746a0 gathers raw input into a queue (count 0xdd8c9c), then for each event, for each active mapper (list 0xdd8c84), calls `InputMapper::HandleEvent` 0x5742a0.
- **Matching:** per mapping (array +0x48, stride 0x30) with code == event.code and type == event.type, in mapping order.
- **Handler name:** `<AGENT>` in the handler string is replaced by the event agent's name.
- **Handler resolution:** the global is resolved **once at first dispatch** (`rawget(_G, name)` + luaL_ref, cached at mapping+0x24, 0x5136a0). A name that isn't a function at first dispatch is cached as nil and never re-resolved.
- **Handler call** = `handler(event)` as a **new ScriptThread resumed immediately** (0x51b2b0 → 0x512ab0).
  - If the mapper has handler tables (`InputMapperAddHandler`), the call is `tbl[name](tbl, event)` instead (0x51b5a0).
- **Event table:** `{code=int, type=int, x=float, y=float, controller=int, agent=<agent table>|nil, agentName=string ("" if none)}` [0x51b2b0–0x51b4b8; field names from the registry refs at 0x51c6e0–0x51c92d].
- Mapping C++ callbacks (+0x28) fire after the handler. If the mapper is deactivated by a handler, the loop stops.

**(b) EnginePostUpdate** [PROVEN 0x656290–0x6562ae, 0x655a60]
- Step 21: after the Periodic list (DlgManager) and before FLUSH #6 and render.
- 0x512500 checks `_G.EnginePostUpdate` is a function (rawget). 0x513990 then calls it with **`lua_pcallk` on the main state, 0 args**.
- An error is popped **silently**. It is not a thread: `Yield`/`Sleep` there are no-ops, and the blocking `*AndWait` functions raise "attempt to yield from outside a coroutine", which the pcall swallows.

**(c) Scene open/add/remove** [Q5]
- All are **deferred to step 8** of the next processing pass.
- Requests from input handlers (step 6) or from FLUSH #1/#2 callbacks are processed in the same frame.
- Requests from the thread walk, the DlgManager, triggers or EnginePostUpdate are processed in the next frame.

**(d) Agent setup and scene Finished hooks**
- Agent-setup callbacks run inside scene activation in step 8, and for runtime-created agents in step 9.
- `EngineOnSceneOpenFinished` and `EngineOnSceneAddFinished` run in step 8 (details in Q5).

**(e) Chore-written keys** [PROVEN]
- Step 16, AnimationManager 0x960530 → 0x95ed30, per animated key:
  1. compute the mixed value;
  2. skip it if `Equivalence(current, new)` and the force flag 0x2000 is clear;
  3. otherwise `PropertyKeyFunction` (vtable 0xc30bd4) slot 10 = 0x432c80 → `GetKeyInfo(flags 2)`, which creates a **local override** → `KeyInfo::SetValue` 0x42d160 → queued.
- The callbacks fire at **FLUSH #5 in the same frame**, before the DlgManager.
- A second apply path 0x95f390 is reached from 0x811965/0x81490d (camera code; INFERRED to be an immediate apply).

**Property-callback flush mechanics** [PROVEN]

*On set* (`KeyInfo::SetValue` 0x42d160):
- equal value (MetaOp 9) → nothing;
- else write → 0x42ca00(flags 8, set, key):
  - finds the set's callback record for that key (+0x10 list) and marks it dirty (+0x10) and the set dirty (+8 |= 0x40);
  - recurses into child sets (+0x2c list) that inherit the key (a child that overrides the key is not notified);
  - if the set has +4 bit 0x01000000 → runs the callbacks **immediately** (0x42c8d0);
  - else appends the set once to the global pending list 0xdd4820.
- Bit 0x01000000 is part of the serialized `mPropertyFlags` and is copied only from data. No Lua path sets it, and the observed data flags are 0x100/0. So for practical purposes it is **always deferred** (census open).

*Flush* 0x42d460:
- `[0xdd97bc]++` (the `WaitForCallbacks` counter, bumped on **every** flush call, even an empty one);
- then, while the pending list is non-empty (cap = 150 × the initial count), process the head set with 0x42c8d0:
  - up to 10 rounds: for each dirty record in list order → 0x42c7f0 → `Callbacks::Call` on the record list in insertion order;
  - remove the set from pending;
  - propagate to child sets.
- Callbacks registered or queued during a flush are handled in the same flush.

**Periodic list** [PROVEN]
- Every `Periodic` ctor inserts at the **head** (`[0xdd4d00]`, next at +8); the frame walks head → tail. **Newest first.**
- Subclasses, from RTTI over all classes deriving from Periodic: DialogUI, DlgManager, FootSteps, Footsteps2, IdleManager, LipSync, LipSync2, Physics::Manager, PaletteClassMonitor, PaletteClassStatus, PathMover, Physics::State, Subtitle, TimedText.
- Static ones, constructed in .CRT$XCU table order:
  - DialogUI (table 0xc29c78), PaletteClassMonitor (0xc2a148), Physics::Manager (0xc2a154), IdleManager (0xc2a15c);
  - DlgManager is created at engine init (`GameEngine::Initialize` 0x407e90 → 0x55a960).
- So the order is:
  - **[runtime-created objects, newest first: Subtitle, TimedText, LipSync/LipSync2, PathMover, FootSteps/Footsteps2, Physics::State, PaletteClassStatus]**;
  - → **DlgManager** (Update 0x55aec0; its Periodic sub-object vtable 0xc3ffcc);
  - → **IdleManager** (0x6450e0) → Physics::Manager → PaletteClassMonitor → DialogUI.
- A Periodic created during the walk (head insert) is first updated in the next frame.

**Threads** [PROVEN]
- **List:** count 0xdd5910, head 0xdd5914, tail 0xdd5918. Node fields: prev +8, next +0xc.
- **New threads are appended at the TAIL** (ctor 0x6f5e10).
- **Walk 0x6f6030:**
  - `next` is read **before** each thread is updated;
  - finished threads (flag 4) are unlinked and destroyed right after their own visit.
- **A thread created during the walk is visited in the same pass** (and, if it yielded with no wait flag, resumed again) **unless its creator was the list tail at its visit** (whose `next` was already read as null).
- Threads created before the walk in a frame (input handlers, scene processing, flush callbacks, ChorePlayAndWait resumes in step 2) are visited in that frame's walk. So `ForestStage()` started by step 8 resumes after its first `Yield` in the **same** frame's walk.
- **Nested start:** `ThreadStart` → 0x512ab0 → 0x512220.
  - It sets the current-coroutine global `[0xdd3d34]` = new co (restored afterwards) and calls `lua_resume(co, from = caller state, nargs)` **inside the caller's resume**.
  - The new thread runs to its first yield or its end before `ThreadStart` returns.

---

## Q2. Wait states and blocking functions [PROVEN unless marked]

**ScriptThread** (0x38 bytes, vtable 0xc4d4d4)

| Offset | Field |
|---|---|
| +0x10 | coroutine |
| +0x14 | flags |
| +0x18 | ThreadSleep count |
| +0x1c | PlaybackController |
| +0x20 | Sleep timer (float) |
| +0x24 | Dlg instance id (−1) |
| +0x28 | old Dialog System id (−1) |
| +0x2c | wait object |
| +0x30 | frame number |
| +0x34 | callback counter |

**Flags:**
- 0x2 ThreadSleep;
- 0x4 finished;
- 0x10 external wake (network);
- 0x20 Sleep;
- 0x40 controller;
- 0x80 Dlg/Dialog id;
- 0x100 wait object;
- 0x200 WaitForNextFrame;
- 0x400 WaitForCallbacks;
- 0x1000 "no sleep" (`ThreadAllowSleep(h, false)`; `Yield` then only logs).

**Walk update 0x6f5c40(thread, mainL):** an else-if chain:
- **0x100:** poll `obj.vfunc[1]` until `obj+4` = done; then `obj.vfunc[3](mainL)` pushes the results (these become the return values); delete obj; clear the flag. Skipped while flag 2.
- **0x20:** `timer -= [0xdd3cec]`; if timer ≤ 0 → timer = 0, clear. A NaN timer never releases.
- **0x200:** if `[0xdd3ce8]` ≠ the stored frame number → clear.
- **0x400:** if `[0xdd97bc]` ≠ the stored counter → clear.

Then, if `(flags & 0x7f6) == 0`, it resumes **in the same visit** (GC step, then `0x512220(mainL, thread, nargs = pushed results, 0, 0)`).

**Resume helper 0x512220**
- **Start:** xmove function + args into the coroutine.
- **Resume** with `from` = the main or calling state.
- **On OK or YIELD:** move up to `nresults` values back; −1 means all, which only DoString uses.
- **On OK or error:** `ScriptThread_Kill` 0x6f6c10 (flag 4, wait registrations detached). The object is destroyed later by the walk.
- **Runtime errors are silent.** The message stays on the dead coroutine.

| Function | When called (outside any ScriptThread = main state, EnginePostUpdate, agent-setup/camera callbacks) | Wait and release | Returns after resume |
|---|---|---|---|
| **Yield** 0x72fa00 | no-op, continues | no flag; resumed at the next walk visit: the next frame if yielded in the walk, **the same frame** if yielded before the walk | nothing |
| **Sleep(s)** 0x72fbe0 | no-op (silent) | `s = tonumber(arg1)` (nil → 0), settop(0); flag 0x20. Each walk visit subtracts the global frame dt (`[0xdd3cec]`; **not** scene-time-scaled); released at ≤ 0 in the same visit. Sleep(0) or Sleep(nil) → next visit | nothing |
| **WaitForNextFrame** 0x72fb30 | ScriptError (silent), no yield | flag 0x200 with the current frame number; released at the first walk in a later frame (exactly one frame later, whether it was called before or inside the walk) | nothing |
| **WaitForCallbacks** 0x72fa80 | ScriptError, no yield | flag 0x400 with the flush counter; released at the first walk visit after **any** flush 0x42d460 ran. Called in the walk → FLUSH #3 bumps the counter → the next frame's walk. Called in step 6 or 8 → the same frame's walk | nothing |
| **ChorePlayAndWait** 0x76c230 | plays, then `lua_yieldk` → "attempt to yield from outside a coroutine" (raises) | new controller; Play; flag 0x40; callback 0x6f6950 appended to the **controller +0x8c "end" list**. Fired (a) by `UpdateAll` in the frame **after** the controller reached its end (flag 0x8, set when time crosses its length or its start in reverse), **also for end-paused controllers** (flag 0x20000 → 0x28: they hold and never finish, but +0x8c still fires once); (b) **synchronously by Kill** 0x5fd710 (ControllerKill, Exchange stop/jump, idle cut). **Not** by `ControllerStop` (0x5fc310 fires only +0x94). The callback detaches, clears 0x40 and **resumes the thread immediately (nested)**, unless the thread is ThreadSleep'd (then the walk resumes it). No fade involved | nothing |
| **ControllerWait(c)** 0x74b850 | same as ChorePlayAndWait if it waits | c = controller table (0x514e90). settop(0). Waits **only if** flags & 0x01000000 or & 0x4 (playing/just played); otherwise returns at once. Same +0x8c release as above | nothing |
| **DlgWait(id)** 0x709e40 | yields → raises if the instance exists | id = trunc(tonumber); settop(0). If the instance exists: flag 0x80, +0x24 = id, callback 0x6f6b10 on the **instance +0x78 "finished" list**, then yield; else returns at once. Release: (a) executor `Update` when the chain empties (status 1, 0x7cedd2) **inside `DlgManager::Update`, before `OnInstanceRemoved`** (dialog-end callbacks, idle clear and retire scripts run later in the same update); (b) `DlgStop(id[, fire = true])` → `DlgExecutor::Stop(id, 1, fire)` 0x7cab40 fires +0x78 synchronously when fire is true. `DlgStop(id, false)` leaves the waiter stuck. Resumes immediately (nested) unless ThreadSleep'd | nothing |
| **DlgRunAndWait(dlg, node)** 0x70d400 | as DlgWait | resolves like DlgRun (0x7ca2b0 for a node, 0x7ca740 for a child), then waits as DlgWait and yields. **Node not found → returns at once with no yield** | nothing; **no instance id is returned** |
| **RenderDelay(n)** 0x72d630 | — | **not blocking**: `[0xdd3d80] = max(current, trunc(n))`, a render-skip frame count consumed by render | nothing |

**Lua `Wait(seconds, scene)` (Utilities.lua:561)** is pure Lua:
- `scene = scene or SceneGetBottomScene()`; if not `SceneIsActive(scene)`, return.
- `while seconds > 0 do Yield(); if not SceneIsActive(scene) then return end; seconds = seconds - GetFrameTime() * SceneGetTimeScale(scene) end`.
- `SceneGetTimeScale` is the Lua helper in Utilities.lua.

**Thread handles** [PROVEN 0x6f5ed0, 0x6f5790, 0x6f5890, 0x6f5a20]
- A handle is a **Lua table `{[1] = coroutine, [2] = lightuserdata(ScriptThread*)}`**.
- Its metatable is an **empty table** (ref `[0xdaa564]`); handles are recognised by metatable pointer identity `[0xe08308]`. `type(h) == "table"`.
- Registry: `registry[lud] = handle`; `registry[co] = lud`. `0x6f5840` finds the current thread this way: main state or a non-script coroutine → none.
- `GetCurrentThread()` returns the same table as `ThreadStart`'s result, so `==` holds.
- On destroy (at the walk after finish): `registry[lud] = nil`, `registry[co] = nil`, `h[2] = nil` (h[1] is kept). Stale handles are then inert.

**Thread bindings**
- **`ThreadStart(fn, ...)`** 0x72f8b0:
  - arg 1 not a function → ScriptError, settop(0), **returns nothing**.
  - Else start with all extra args, nresults 0, and return the handle. The handle is returned **even if the function already finished**; `ThreadIsRunning` is then false.
- **`ThreadKill(h [, b])`** 0x72fd80:
  - b is read and ignored. Not a live handle → no-op.
  - Else `ScriptThread_Kill`: flag 4, detaches controller/Dlg/Dialog/wait-object registrations, clears the timer and counters.
  - Not unlinked until the next walk visit; never resumed again.
  - Killing the **running** thread does not stop it: it continues until its next yield, then it is dead.
- **`ThreadIsRunning(h1, ...)`** 0x72fe20:
  - arg 1 nil → false.
  - Else true if **any** argument is a live handle whose thread lacks flag 4.
- **`GetCurrentThread()`** → the handle or nil.
- **`ThreadSleep(h)` / `ThreadWake(h)`:**
  - Sleep: counter +0x18, flag 2.
  - Wake: decrements the counter; at 0 clears flag 2 and, with no other wait flags, **resumes immediately**.
- `ThreadSleepAll`/`ThreadWakeAll` are no-ops in this build. `GetNumExecutingThreads` counts threads without flag 4.

---

## Q3. Engine objects in Lua (sub-researcher A; key items re-verified)

**Representation** [PROVEN]
- Each engine object is a Lua **table `{__ScriptObject = <4-byte full userdata holding ScriptObject*>}`**.
- **One table per object**: a cache map 0xdd5944 maps object → ScriptObject, and the table is held by a registry ref at SO+0x18.
- So `==` is identity, objects work as **table keys**, and scripts **store fields on them**.
- ScriptObject (0x28 bytes): +0x10 refcount, +0x14 flags, +0x18 table ref, +0x1c object, +0x20 MetaClassDescription, +0x24 owner set (containers).

**Per type**

| Object | Shape | Metatable | Lifetime |
|---|---|---|---|
| **Agent** | `{__ScriptObject, mProps = <agent props handle table>}` | **none** (pref "Use Agent Metatables" = false in project_lua.prop) | On death `__ScriptObject` and `mProps` are set to nil and the cache entry dropped. A new agent with the same name gets a new table |
| **Handle<T>** (props, scene, chore, dlg, …) | HOI table | PropertySetMetaTable if T = PropertySet, else ScriptObjectMetaTable | Effectively permanent; the same resource gives the same table (`GetPreferences() == GetPreferences()`, `agent.mProps == AgentGetProperties(agent)`) |
| **PlaybackController** | ScriptObject table | ScriptObjectMetaTable | On death `SO.obj` = NULL; bindings then treat it as missing |
| **Containers** | a new GC-managed table on every read | ContainerMetaTable | `c:size()`, `c:insert()`, `c:iterator()`; 0-based numeric index |
| **Symbol** | 8-byte full userdata (CRC64), a **new userdata per push** | SymbolMetaTable: `__eq`, `__concat`, `__tostring` | value type |
| **Vector3** | 12-byte full userdata, mutable | "Vector3": `__index`/`__newindex` x/y/z only (non-numbers written as 0); `__add`, `__sub`, `__unm` → new; `__mul`: scalar → vector, vector·vector → **dot (number)**; `__eq` = both Vector3 and dist² < 1e−8; `__tostring` `"%f,%f,%f"` | value type |
| **Color / Quaternion / Vector2 / TRange / Polar** | plain tables `{r,g,b,a}` / `{x,y,z,w}` / `{x,y}` / `{min,max}` / `{r,yaw,pitch}` | none | a new table per push |

**`type()`:** agents, handles, controllers and scenes → "table"; Symbol and Vector3 → "userdata".

**`tostring`:**
- an agent → `"table: XXXXXXXX"`;
- ScriptObject tables → `'"' .. MetaOp-0x18 name .. '"'`: a handle gives `"Cached Object: <decimal CRC>"`, a default `"T3 Object"`, a dead object `"unknown script object"` (exact quoting INFERRED);
- a Symbol → `symbol: "<u64 decimal>"`.

**Equality** — with the exe's **patched mixed-type `__eq`** (headline 2, verified at 0xa155a1–0xa1560f):
- **Symbol `__eq`** 0x5168a0: `LuaToSymbol(a) == LuaToSymbol(b)`. Strings and numbers are hashed (CRC-64 of the lower-cased text). So `sym == "Some Key"` is case-insensitive and works in either operand order. nil or a table → CRC 0 → false.
- Symbols are **not** usable as table keys by value. Scripts use `pairs` plus `==`, as LogicListener does.
- **Symbol `__concat`:** `sym .. "s"` → a CRC-continued Symbol; `"s" .. sym` → raises (luaL_checktype).

**Return shapes**
- **Agents:**
  - `AgentFind(name)` 0x77c410 → the agent table, or nil. It accepts a string, number or Symbol; **an agent table gives nil**. Case-insensitive, over all scenes.
  - `SceneGetSceneAgent`, `SceneGetCamera` → an agent table or nil.
  - `AgentGetName` → the stored name, or `""` (not nil) if missing.
  - `AgentExists` uses `Symbol(arg)` only, so an agent table → false.
- **Scenes:** `SceneFind` 0x73b8c0 → a Handle<Scene> table (loads it synchronously; need not be active) or nothing.
- **Property sets:**
  - `AgentGetProperties` → the props handle table (PropertySetMetaTable) or nil.
  - `AgentGetRuntimeProperties` → a handle table, nil, or nothing.
  - `GetPreferences` → the same prefs table every time.
- **Chores and controllers:**
  - `ChorePlay` 0x76bd30 → a **PlaybackController table** (not a number), or nil.
  - `ControllerGetChore` → a Handle<Chore> table or nothing.
- **Dialogs:** `DlgGetChoices` `"Dlog"` → a Handle<Dlg> table (ScriptObjectMetaTable, identity-stable).
- **Property reads:**
  - `PropertyGet` of a Handle key → the HOI table, **loading the resource synchronously**; nil if empty or unloadable.
  - `PropertyGetKeys` → an array of Symbol userdata in ascending CRC order (parents included, INFERRED).
  - `PropertyGetKeyType` → a type-name Symbol.
- **Symbols:**
  - `StringToSymbol`, `CRCToSymbol` (parses a base-10 string) → Symbol.
  - `SymbolToCRC` → a **decimal string**.
  - `SymbolToString` → **`""` always** (the name table is compiled out).
- **Constructors:**
  - `Vector()` → a zero Vector3; `Vector(v)` → converted; `Vector(x, y)` → z = 0; with more than 3 args the arguments are returned unchanged.
  - `Color(r,g,b,a)`: missing components (alpha included) → 0.
  - `Quaternion(4 numbers)` **truncates each to an int** before normalising; `Quaternion(vec)` = Euler; `Quaternion(axis, angle)`.

**Argument helpers** [PROVEN]
- **`LuaToSymbol` 0x515240:** a string or number → Symbol(tostring); a Symbol userdata → itself; anything else → silent error plus the empty Symbol (CRC 0).
- **`LuaToScriptObject` 0x514e90:** nil → null; a non-table → error → null; a table → `rawget "__ScriptObject"`.
- **`LuaToAgent` 0x5225a0:** a string, number or Symbol → `Agent::Find` (case-insensitive, all scenes); an agent table; a HOI table → the resolved object.
- **`LuaToHandle<T>`** (PropertySet 0x6f9a00, Dlg 0x716d50, Chore 0x765130, Scene 0x522160):
  - a string or number → a resource name, with T's extension appended if there is none;
  - a Symbol → by CRC;
  - any HOI table → used with **no type check**.
  - **An agent table is NOT a property set:** `PropertyGet(agent, k)` → nil. Use `AgentGetProperty` or `agent.mProps`.
- **`LuaToScene` 0x51b8d0:** a string, Symbol, HOI, or an agent (→ the agent's scene).
- **Controllers:** only a controller table or a HOI table; numbers are rejected.

## Q4. Properties (sub-researcher A; callback dispatch re-verified)

**Engine → Lua (`PushTypedValue` 0x518af0)** — first match wins; null → nil:
1. int32 → integer;
2. float → number;
3. bool → boolean;
4. String → string;
5. **LanguageResProxy → MetaOp 0x17 ToString → string**;
6. Vector3 → userdata;
7. Vector2, Color, Polar, TRange<float> → plain tables;
8. PlaybackController → its table;
9. AnimOrChore → the anim/chore HOI table, or nil;
10. embedded PropertySet → its handle table, or nil;
11. Symbol → userdata;
12. containers (MCD flag 0x100) → a new container table;
13. **ScriptEnum (flag 0x200) → its `mCurValue` string**;
14. int enum (0x8000) → integer;
15. Handle (0x20000) → the HOI table (loading it);
16. anything else (Quaternion, LocationInfo, …) → a generic ScriptObject table pointing at the value in place.

**Lua → engine (`LuaToTypedValue` 0x5196e0).** The target is always **the key's existing type** (parents included).

| Lua value | Converts to | Anything else |
|---|---|---|
| number | float as is; int32 **truncated** (out of range or NaN → 0x80000000); String `"%.14g"`; int enum only if the value is in the enum's list | fail (bool, Symbol, Vector targets) |
| boolean | bool only | fail |
| string | FromString (MetaOp 0xa): int32 = **atoi**; float = (float)atof; bool = true iff the string is one of `true 1 True TRUE t T` (otherwise false, still a success); String; Symbol(s); Vector3/Vector2 parsed from "x,y,z"; Handle by name | types without op 0xa fail, **including dynamic `ScriptEnum:*`** (INFERRED) |
| table | ScriptObject tables of the same type → copy; Handle ← any HOI table; AnimOrChore ← a chore/anim HOI table; plain tables → Vector3/Vector2/Color/Polar/TRange | Quaternion and containers fail |
| userdata | Vector3 → Vector3 only; Symbol → Symbol only | fail |
| nil, function | — | fail or ignored |

A failure writes nothing, silently.

**Property* semantics**
- **`PropertyGet(set, key)`** 0x748210 / **`AgentGetProperty(agent, key)`** 0x7840d0:
  - search depth-first through parents;
  - a missing set or key → nil, silently.
- **`PropertySet`** 0x748450 / **`AgentSetProperty`** 0x7842a0 / **`props[k] = v`** (`__newindex` 0x51a580):
  - if the key doesn't exist (own + parents) → **no-op** (no create, no error);
  - a nil value → no-op (**no removal**);
  - else convert to the key's type, then `GetKeyInfo(flags 2)` → a **local override** if the key exists only in a parent (the parent .prop is untouched), then `KeyInfo::SetValue`;
  - an equal value → no write and **no callback**;
  - extra arguments are ignored; nothing is returned;
  - the set's +4 |= 0x100 (modified) unless bits 0x200 or 0x90 are set.
- **`PropertyCreate(set, key, typeName [, value])`** 0x7479d0:
  - the type is looked up by `Symbol(typeName)` (case-insensitive); "int" → int32; an unknown type → no-op;
  - **an existing local key keeps its value and type** (INFERRED; the new KeyInfo is orphaned);
  - a new key gets the type default, then is set from arg 4 if present.
- **`PropertyExists(set, key [, searchParents = true])`** → a boolean (false if there is no set).
- **`PropertyRemove`** → removes the local key only; returns nothing. Whether callbacks fire on removal is open.
- **`PropertyAddGlobal`** → AddParent. **`PropertyHasGlobal`** and **`PropertyGetGlobals`** take handle-like arguments.

**Key callbacks**
- **`PropertyAddKeyCallback(set, key, fn)`** 0x749820:
  - creates a **`LUAPropertyKeyCallback`** (vtable 0xc316ac);
  - `fn` given as a string or number → `lua_getglobal(name)` + ref **at registration** (a nil global → ref −1, never called); anything else → ref'd as is;
  - stored per (set, key) record; **the key need not exist yet**;
  - deduplicated on (same key, same set, same ref or `rawequal` function); duplicates are ignored.
- **`PropertyRemoveKeyCallback`** removes the equal entry, silently if absent. **`PropertyHasKeyCallback`** → a boolean. **`PropertyAddMultiKeyCallback`** adds one callback per key of a set.
- **Dispatch** at a flush (Q1), in record-list insertion order. The override 0x442e00 (verified) pushes `fn`, then
  - the **key as a Symbol userdata**,
  - the key's **current value re-read from the registering set at flush time** (parents searched; nil if gone).

  Then 0x512b40 → **a new ScriptThread on the main state, resumed immediately**. `Yield`, `Sleep` and the waits work inside it; errors end the thread silently.
- **Callbacks fire for:** Lua writes (thread walk → FLUSH #3; input/scene steps → #2/#3; EnginePostUpdate or DlgManager → #6), chore writes (#5), Rule actions and engine writes (whichever flush comes next).
- **Coalescing:** two writes before a flush give one call with the final value. A write back to the original value still calls (the record stays dirty).

**Generic `LUAFunction::Call`** 0x442940 (other engine callbacks): the function from the registry, **one argument** (the value via `PushTypedValue`), then 0x512b40 → a ScriptThread.

---

## Q5. Scene lifecycle and script loading (sub-researcher B; timing rule settled by the lead)

**`SceneOpen(scene [, fn [, arg]])`** 0x73ccc0
- **Scene name:** arg1 via tolstring; the extension is set to `.scene` by the last '.'; identity is the lower-case Symbol.
- **Code string:**
  - with ≤ 1 argument → `"<name without ext>()"`;
  - arg2 a non-string → `""`;
  - arg2 a string → if arg3 is string-convertible: `fn .. '("' .. arg3 .. '")'` (no escaping); else if fn has no `(`: `fn .. "()"`; else fn verbatim.
- **Immediately:**
  - settop(0);
  - if the global `EngineOnScenePreOpen` exists → main-state pcall with the name (none in S1);
  - the **single pending-open slot is overwritten**, so the last SceneOpen wins, with its code;
  - returns nothing; nothing is loaded yet.

**Processor 0x4a3590 (frame step 8)**, in order:
0. Advance each active scene's time by `dt × [0xd892e4] × scene time scale`.
1. Deferred agent deletions.
2. **Pending open:**
   - **`Scene_RemoveAll` 0x49bf00:** closes **every** active scene (added, logic and UI scenes included) and calls **`DlgExecutor_StopAll` 0x7c9d00 → stop(id, 1, 0) for every instance**;
   - load the scene synchronously; if it is missing → stop (no code, no hook);
   - **`Scene_Activate`** (below);
   - **`DoString(code)`** → a ScriptThread resumed immediately;
   - **`EngineOnSceneOpenFinished(sceneHandle)`** → a ScriptThread;
   - **clear the slot.** A SceneOpen issued during the code's or the hook's first segment is **discarded**.
3. **Add loop** (the count is re-read each pass, so adds queued meanwhile run in the same loop):
   - load; if not active → `Scene_Activate`;
   - **always** `DoString(code)` (if non-empty), then `EngineOnSceneAddFinished(sceneHandle)` as a thread;
   - so re-adding an active scene re-runs both;
   - then clear the queue.
4. **Remove loop:** `Scene_Close` for each named active scene. **Dialogs are not stopped.**

**`Scene_Activate` 0x4a32a0**
1. Create the scene agent, then each non-`Scene: Transient` AgentInfo in file order (each joins the pending-setup queue).
2. Mark the scene active and insert it into the active list, sorted by "Scene Render Priority" **ascending**, ties in activation order.
3. Agent setup 0x4ee940.

For each agent in creation order, then for each `EngineAddOnAgentSetupCallback` ref in registration order: push the agent table, **then pcall on the main state** (verified 0x4ee77e). This is not a thread: `Yield` is a no-op and errors are silent. **It runs before the scene's code.** Registration is not retroactive.

**Close** (per scene):
- clears the scene's camera-change callback names;
- `PlaybackController::UpdateAll(0,0)`;
- destroys the agents (their tables go dead);
- unlinks the scene.

It survives or not as follows:
- **ScriptThreads are untouched** (not tied to scenes);
- no explicit controller kill was found (open);
- input maps are untouched;
- agent-setup callbacks survive.

**Hidden flag:** `SceneHide(scene, b)` sets scene+0x31 immediately, even on inactive scenes. `SceneIsHidden` returns it, or nil if the scene can't be resolved. Neither close nor activation resets the flag; it persists on the cached Scene object.

**Other bindings**

*Queueing:*
- **`SceneAdd(scene, fn, arg)`** → the same code-string rules, but with ≤ 1 argument the code is **empty**. The queue is deduplicated by scene; **the first queued code wins**. There are no priority/bottom arguments.
- **`SceneRemove(name)`** → a string only; queued.

*Queries:*
- **`SceneIsActive`** → a boolean, **false until the processor has run**. Scripts poll it: `while not SceneIsActive(s) do Yield() end`.
- **`SceneGetActiveSceneNames(true)`** → names with ".scene", in active-list order. **Without `true`: an exe bug repeats the head scene's name n times.**
- **`SceneGetAgents(scene)`** → an array of agent tables in AgentInfo order; `{}` for nil.
- **`SceneGetBottomScene()`** → the **first scene in the active list that is not hidden** (the lowest render priority), as a Handle; nil if none. This is the same object the Dlg Wait-node class-1 time scale uses (settles REPORT-executor open item 6).

*Priority, preload, camera:*
- **`SceneSetRenderPriority(scene, n)`** → sets the scene agent's prop "Scene Render Priority" = int(n); the list is re-sorted by a deferred key callback.
- **`ScenePreload`** → resource preload only; **a no-op for SP4**.
- **`SceneAddOnCameraChangeCallback(scene, fnName)`** → appends the name (no dedupe). It fires on a camera change: for each name, **`lua_getglobal(name)` at fire time**, push the **new camera agent's name (string)**, **main-state pcall** (verified 0x49af5c), errors silent.

**`LoadScript(name)`** 0x7527d0
- It only stores the pending name (0xd894fc) and returns nothing; the caller keeps running.
- At the **next ScriptManager update, before the thread walk** (Q1 step 11), it runs `ScriptManager_Init(1,1)` 0x51bfd0:
  1. **Shutdown 0x518130:**
     - `DoString("InputMapperDeactivateAll()")`;
     - drop the engine Lua refs and callback lists;
     - **kill and destroy all ScriptThreads** (0x6f7230);
     - empty the agent-setup list;
     - `lua_close`.
  2. A new state, the patches and the 1,263 registrations.
  3. `_engine.lua` (pref "Engine Script"), then `ttDoSystemFile(_system.lua)` → `EpisodeSystem.lua` and the module requires.
  4. The globals `loaded = false` and `sceneOpenedFromTool`.
  5. **`RunScriptFile(name)`:** load, then a **main-state pcall** (not a thread).
- A LoadScript issued during init is kept for the next frame; this is how EpisodeBoot chains.
- **Engine `dofile`** 0x514720: a load failure **raises**; it calls the chunk and returns all results.
- **Engine `loadfile`:** env = **argument 2**; returns `nil, msg` on failure.

**`EngineOnSceneOpenFinished`, `EngineOnSceneAddFinished` and `EnginePostUpdate`** are defined in Callback.lua [LOCAL Callback.lua 216–227]. They run `Callback_*:Run(ResourceGetName(scene))`, keyed by the scene name with extension and started with `ThreadStart`.

**Treehouse → ForestStage timeline (frame letters are relative)**
- **A:** the last Script node `Game_EndScene("ForestStage")` starts a ScriptThread; EndScene runs up to its `Yield`.
- **A+1:** `SceneHide`, then `LoadScript("ForestStage.lua")`.
- **A+2, ScriptManager update:** full reset.
  - Module main chunks queue `SceneAdd`s: logic → LogicInit, ui_dialog → Dialog_Init, ui_inventory, ui_subtitle, … (order INFERRED from require order).
  - `ForestStage.lua` → `SceneOpen("adv_forestStage", "ForestStage")`.
- **A+3, step 8:**
  - RemoveAll (the treehouse, logic and UI scenes; all dialogs stopped);
  - activate adv_forestStage; agent-setup callbacks;
  - `DoString("ForestStage()")` runs Game_NewScene up to its first `Yield`;
  - `EngineOnSceneOpenFinished`;
  - the add loop (logic, ui_*, then ui_reticle queued by the OpenFinished handlers), each with `EngineOnSceneAddFinished`.
- **A+3, the same frame's walk:** ForestStage() resumes past its first `Yield` (PROVEN by the walk rule in Q1). Its second `Yield` resumes in A+4.

---

## Q6. Callback thread contexts

| Engine → Lua entry | How | Arguments | Context |
|---|---|---|---|
| PropertyAddKeyCallback fns | flush → 0x442e00 → 0x512b40 | (key Symbol, current value) | **new ScriptThread**, resumed immediately [PROVEN] |
| Generic LUAFunction callbacks | 0x442940 → 0x512b40 | (value) | ScriptThread [PROVEN] |
| Input-map handlers | 0x51b2b0 / 0x51b5a0 | (event) or (tbl, event) | ScriptThread [PROVEN] |
| SceneOpen/SceneAdd code | DoString 0x517390 | code string | ScriptThread (Q7) [PROVEN] |
| EngineOnSceneOpenFinished / AddFinished | PushGlobalByName + 0x512b40 | (scene handle) | ScriptThread [B, PROVEN] |
| Dlg node callbacks | DoString | `fn("dlg", "dlg_id: N", inst, count)` | ScriptThread [prior reports] |
| Dlg begin/end/choices callbacks | LUAFunction | (instance id) | ScriptThread [prior reports] |
| Script nodes | 0x970b12 | — | ScriptThread with a `{self}` proxy `_ENV` [prior reports] |
| Trigger Entered/Exited | 0x6d79b0 → PushGlobalByName → 0x512b40 | agent objects | ScriptThread [PROVEN] |
| Thread-safe queued named calls | 0x6f86b0 | typed arguments | ScriptThread [PROVEN] |
| EngineAddOnAgentSetupCallback | 0x512330 | (agent table) | **main-state pcall**, not a thread [verified] |
| SceneAddOnCameraChangeCallback | getglobal + 0x512330 | (camera agent name string) | **main-state pcall** [verified] |
| EnginePostUpdate | 0x513990 | none | **main-state pcall** [PROVEN] |
| EngineOnScenePreOpen | main-state pcall | (scene name) | main state [B] |

Mechanics:
- `[0xd892a3]` (data = 1, never written) forces 0x512b40 down the thread path; the direct-pcall branch is dead.
- Thread callbacks are created from the **main state** (`lua_newthread(main)`), except DoString, which creates from `[0xdd3d34]` (the currently resuming coroutine) if one is set.

**Errors**
- Thread errors: the resume returns an error status → the thread is finished. **No log is printed** (0x512220).
- pcall paths: the error value is popped, silently.
- `error()` itself never raises (0x511770).
- Nothing reaches any visible channel in retail. A Dart port may log to a ScriptError channel with a traceback as a deliberate dev aid.

---

## Q7. DoString, print and Print [PROVEN]

**`DoString(text)`** binding 0x753220
1. `s = lua_tolstring(L, 1)` (numbers → `%.14g`; non-strings → `""`); settop(0).
2. `DoStringImpl(s)` 0x517390:
   - **State** = `[0xdd3d34]` (the currently resuming coroutine) if set, else the main state.
   - **`luaL_loadstring`** 0xa0ebf0 = `luaL_loadbufferx(s, strlen, chunkname = s itself, mode NULL = "bt")`. In errors the chunk shows as `[string "…"]`.
   - **Compile failure:** a ScriptOutput channel (silent); the result list = `["FAILED"]`.
   - **Otherwise:** `ScriptThread_start(L, func, nresults = −1)`. A new coroutine is created from that state and resumed **immediately** (nested). All values it **returns, or yields at its first yield**, move back.
   - **Each result is converted to a string** by 0x516d70:
     - strings and numbers via `lua_tolstring`;
     - others via `luaL_tolstring`: nil → "nil", booleans → "true"/"false", tables → "table: …", `__tostring` honoured.
   - **If n > 0 the thread is then killed** (0x517be9). A chunk that yields with no values (engine waits yield 0 values) **keeps running as an independent ScriptThread**.
   - settop back to the base.
3. Push each result string; return the count.

Consequences:
- `DoString("return 1, nil")` → `"1", "nil"`.
- `DoString("Yield(); X()")` → 0 results; X runs at a later walk.
- Runtime error → 0 results.

**`print`** 0x5117e0 and **`Print`** 0x74ebf0 are **no-ops** that return 0 values. **`error`** sets the ScriptError channel and returns 0 (no raise).

**Helpers worth knowing:**
- 0x513990 = call `_G[name]()` by direct pcall on main (EnginePostUpdate only);
- 0x513950 = call `_G[name]()` as a ScriptThread;
- 0x512330 = pcall on main;
- 0x512b40 = LUAFunction → ScriptThread;
- 0x513790 = push a global by name (rawget on `_G`).

---

## Q8. Text metrics (sub-researcher B)

**`TextGetExtents(agent)`** 0x732f00
- **Returns two plain tables `{x=…, y=…}`** with no metatable, read as (min, max) in text pixels.
- With no text object it returns `({x=0,y=0}, {x=0,y=0})`.

**On the SP4 path:**
- Notification `SetBackgroundWidth`: `ControllerSetTimePercent(bgWidthChore, right.x/1000 + 0.025)` on a paused UI chore. **Rendering only.**
- GameDialog's timer-bar positioning uses the Lua `AgentGetSelectionSize`, which reads props, not font metrics.

**Uses that do steer logic** (not needed for SP4): ClickText hit-tests, the Credits scroll end and timing (`TextGetNumLines`), menu widget extents (UI_Header, UI_Legend, UI_TooltipDisplay), and reticle selection by screen position.

**Conclusion: SP4 needs no real font metrics.**
- `TextGetExtents` → two zero `{x,y}` tables (the exe's own fallback).
- `TextGetWidth`/`Height`/`LineHeight` → 0.
- `TextGetNumLines`/`NumPages` → 1.
- `TextAdvancePage` → no-op.
- `RenderGetScreenResolution` returns the same `{x,y}` shape.

---

## Implementation checklist (Dart)

**VM**
- [ ] **Equality patch:** for mixed tags with L≠NULL, use `__eq` of operand 1, else of operand 2 (string metatable included); the result is its truthiness; both nil → false. `rawequal` stays raw. Add a corpus test (`sym == "Key"`, `"Key" == sym`, `sym == nil` → false).
- [ ] A `currentCoroutine` global (`[0xdd3d34]` semantics), saved and restored around every resume.

**Scheduler**
- [ ] Threads in a linked list; **append at the tail**.
- [ ] The walk reads `next` before each update; a finished thread is destroyed right after its visit.
- [ ] The wait-check else-chain (0x100 / 0x20 / 0x200 / 0x400), then resume in the same visit if `flags & 0x7f6 == 0`.
- [ ] Every start is a **nested immediate resume**. Results: ThreadStart 0, DoString all, callbacks 0.
- [ ] Waits:
  - Sleep −= the global frame dt (not scene-scaled);
  - WaitForNextFrame compares frame numbers;
  - WaitForCallbacks compares the flush counter (bumped by every flush);
  - Yield sets no flag;
  - main state → Yield/Sleep no-op, WaitForNextFrame/WaitForCallbacks no-op;
  - ChorePlayAndWait/DlgWait/DlgRunAndWait on main raise "attempt to yield from outside a coroutine".
- [ ] Controller waits: release in the end-callback list, fired by UpdateAll (the frame after the end; also for end-paused controllers) and by Kill (synchronous). **Not** by Stop. Resume nested immediately unless ThreadSleep'd.
- [ ] DlgWait/DlgRunAndWait: release in the instance's finished callbacks (chain end inside `DlgManager.update`, before `OnInstanceRemoved`; or `DlgStop(id, fire=true)`). DlgRunAndWait with a missing node → return without yielding. All waits return nothing.
- [ ] Thread handles = `{co, lightud}` with a shared empty metatable; GetCurrentThread returns the same table; destroy sets `h[2] = nil`. ThreadKill = flag 4 + detach (the running thread continues to its next yield). ThreadIsRunning = any argument alive. ThreadSleep/Wake counted.

**Frame loop**
- [ ] The Q1 order: timer → controllers (end callbacks) → [dt > 0:] flush → input → flush → scene processor → pending agent setup → SaveLoad → ScriptManager (queued calls → pending LoadScript reset → walk) → flush → (old Dialog System) → flush → chores → apply property mixers (equality-guarded) → flush → triggers → Periodic list (newest-first runtime objects → DlgManager → IdleManager → statics) → EnginePostUpdate (main pcall) → flush → render.
- [ ] dt = clamp(real, > 5 → 0, ≤ 0.1) × timeScale (1.0); `GetFrameTime` returns it.

**Properties**
- [ ] Writes: exists-check (own + parents) else no-op; nil → no-op; convert to the existing type (int truncation, atoi/atof, the bool string set); local override; equal → nothing.
- [ ] Key callbacks: per (set, key) record, deduplicated; names resolved at registration. Deferred: mark dirty, queue the set (and children that inherit). Flush = for each dirty record, for each callback in insertion order, a new ScriptThread with (Symbol key, current value). Counter++ per flush.

**Objects**
- [ ] A cached table per object: `{__ScriptObject}`. Agents have no metatable plus `mProps`; on agent death nil both fields. Controllers: the dead object becomes missing. Handles are permanent.
- [ ] The 8 metatables: Vector3 userdata (dot-product `__mul`, ε `__eq`, `"%f,%f,%f"`), Symbol userdata (`__eq`, `__concat`, `__tostring`), and plain tables for Color, Quaternion, Vector2, TRange and Polar.
- [ ] Argument helpers: AgentFind takes names/Symbols only; property functions take prop names/Symbols/handle tables and **not** agent tables; scene arguments accept agents. Every failure → the binding's fallback (nil, "", false, or nothing), silently.
- [ ] `SymbolToString` → "" (or deviate deliberately for tooling); `SymbolToCRC` → a decimal string.

**Scenes and scripts**
- [ ] Single-slot SceneOpen with the code-string builder; SceneAdd queue (first wins; empty code by default); remove queue.
- [ ] The processor at its frame point: RemoveAll (+ DlgStopAll) → activate (agents → setup callbacks via main pcall) → DoString(code) thread → OpenFinished thread → clear the slot → add loop (re-read; re-run on re-add) → removes.
- [ ] LoadScript = a deferred full reset before the walk (InputMapperDeactivateAll, kill all threads, new VM, `_engine` → `_system` → script on main, `loaded = false`).
- [ ] SceneIsActive is false until processed; SceneGetBottomScene = the first non-hidden scene in the priority-sorted list; replicate the SceneGetActiveSceneNames bug without `true`.

**Hooks and text**
- [ ] Input: per-mapping cached handler refs; the event table shape; thread per handler.
- [ ] DoString: state = current coroutine or main; chunk name = the text; string results; `["FAILED"]` on compile error; kill the thread if it returned or yielded values.
- [ ] `print`/`Print` no-ops; `error` doesn't raise.
- [ ] `TextGetExtents` → two zero `{x,y}` tables; the other text metrics return the constants above.

## Open
1. **Unidentified frame steps:** 0x522dd0/0x522f90, 0x5a2c40/0x5a3440(6), 0x815a70, 0x7dba80, 0x658170, 0x6dc1c0, 0x57d680, 0x66f110, 0x4f48d0, 0x580df0. Whether any reaches Lua through virtual calls was not traced; direct-call reachability found none except trigger 0x6d83a0.
2. The order of active InputMappers (`InputMapperActivate` push position) and the event-restriction list on events (+0x14/+0x1c).
3. A census of `mPropertyFlags` bit 0x01000000 (synchronous callbacks) across all .prop files; any found makes those sets fire inline.
4. PropertyRemove: callbacks and parent behaviour. PropertyCreate on an existing key (orphaned KeyInfo side effects).
5. Whether PlaybackControllers survive scene close (no explicit kill found). `DlgStop`'s third argument (0 in StopAll) and whether StopAll fires the instance-finished callbacks (that decides whether DlgWait waiters are released by SceneOpen).
6. The meaning of controller flag 0x01000000 versus 0x10 (active/in-mixer); `ControllerWait`'s gate uses 0x01000000 | 0x4.
7. The Lua camera bindings that reach the camera-change dispatcher 0x49adb0; the exact scenes' "Scene Render Priority" values.
8. MetaOp 0x18 object names and quoting for `tostring` of handles and controllers; FromString for Color, TRange, Polar and Handle extensions; ScriptEnum string writes (no op 0xa found).
9. Other VM patches beyond OP_EQ/lua_compare equality were not audited. Run a differential test of the exe's `lvm.c` paths: LT/LE with mixed types, concat, len.
10. The module require order that fixes the SceneAdd queue order after a LoadScript reset (nested requires).

---

## Additions from the researcher's final report (the version that superseded the interim hand-back)

**New facts**
- **Controller Play skips one advance.** Play (0x5fc2d0) and Pause set controller flag 0x4. `UpdateAll` skips advancing such a controller once and clears the flag [0x5fdc61].
  - Timeline for a chore played in frame N during the walk:
    - first advance at N+2;
    - its end is reached in frame M;
    - `ChorePlayAndWait` resumes at the start of M+1, inside `UpdateAll`.
  - A following plain `Yield` resumes again in M+1's walk.
  - `mcsm_chore`'s `Controller._fresh` already skips the first advance after `play()`; check it against this rule.
- **Scene RemoveAll** (SceneOpen) calls `DlgStopAll` with third argument 0, so no instance-finished callbacks fire. `DlgWait` waiters on those instances stay blocked forever, as does `DlgStop(id, false)`.
- **Input event `controller`:** the mapping's +0x2c value if it is ≠ −1, else the event's controller.
- **Key-callback propagation:** marking propagates to child sets whose key resolves to the same source. A parent's change reaches agents that don't override the key.
- **The 8 Lua metatables:** Vector3, ScriptObject, PropertySet, Agent (unused), Container, ContainerIterator, Symbol, GC.
- **Periodics:** no non-Dlg Periodic calls Lua directly (reach check). DlgManager's Periodic sub-object is at +0x30.

**Corrections to earlier reports**
1. REPORT-lua's "[INF] callbacks run on the calling state" is wrong; see the Q6 table.
2. REPORT-lua's "the resume helper logs a ScriptError" is wrong; retail is silent.
3. REPORT-rules open item 2: key callbacks are deferred, with arguments (Symbol, current value).
4. REPORT-executor open items 1 and 6:
   - 0x607320 is the legacy Dialog System;
   - the Periodic order is above;
   - the Wait-node time-scale object is `SceneGetBottomScene`.
5. REPORT-executor's "created in N, advanced in N+1": Play sets controller flag 0x4, which skips the next advance (see above).
6. `mcsm_lua` equality needs the mixed-type `__eq` path.
