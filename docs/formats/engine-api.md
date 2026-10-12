# The engine under the game's Lua (GameApp.exe, as `mcsm_game` reproduces it)

How S1's engine runs its Lua: the frame, script threads and waits, the objects Lua sees, properties and their callbacks, scenes, controllers, the dialog and subtitle bindings, input maps and the boot-time calls. The Lua VM itself (numbers, stdlib patches, the RNG, `require`) is in [lua-runtime.md](lua-runtime.md); the dialog executor is in [dialog-runtime.md](dialog-runtime.md).

Evidence:
- `research/2026-10-12/sp4d/REPORT-engine.md` (frame, threads, objects, properties, scenes, DoString, text);
- `REPORT-api-engine.md` (agents, scenes, chores, controllers, camera, input, containers, boot setters);
- `REPORT-api-dialog.md` (Dlg*, evaluation, subtitles, logic);
- `REPORT-boot.md` (process start to the first scene, ResetGame, resource sets, prefs, the PC platform);
- `REPORT-container.md` (the container metatables);
- `REPORT-api-rest.md` (agent lifecycle and property chain, transforms and math, saves, script helpers, screen, picking, pathing, platform);
- `research/2026-10-12/sp4d2/REPORT-input.md` (the input path: codes, the queue, dispatch, handlers, cursor, rollover, UI cameras).

Tags: `[EXE 0x…]` is an address in S1 GOG GameApp.exe; [LOCAL] is our data or the decompiled scripts; [INF] is a strong reading that wasn't fully traced.

## Binding conventions [EXE]
- Every one of the **1,263** registered names is an ordinary global; scripts wrap and reassign them (Camera.lua wraps `CameraPush`, ToolDialog.lua wraps `DlgEvaluateToNode`).
- A binding returns `lua_gettop` after `settop(0)` and its pushes. Exceptions return their own arguments: `WalkAnimatorUsePrioritiesVer2`, `WalkAnimatorUseCurrentPriorities`, `DlgClearRuntimeState` (no settop).
- Errors go to the silent ScriptError channel: Lua sees nil, `""` or nothing, never an exception.

## The frame [EXE 0x655f90]
1. Frame number++, dt (raw elapsed, 0 above 5 s, at most 0.1, × the global time scale).
2. **`PlaybackController::UpdateAll(dt)`**: end callbacks fire here, so `ChorePlayAndWait`/`ControllerWait` threads resume here, nested.
3. **If dt ≤ 0, nothing else runs.**
4. Property flush #1; input dispatch; flush #2.
5. **Scene processor**: the pending SceneOpen, the add loop, the removes.
6. Pending agent setup (agents created at run time), with a flush.
7. **ScriptManager**: queued calls → the pending LoadScript reset → the **thread walk**.
8. Flush #3; (the old Dialog System); flush #4.
9. **`ChoreInst::UpdateAll`**; the AnimationManager applies chore-written property values (equality-guarded); flush #5.
10. Triggers; the **Periodic list** head → tail: newest runtime objects first (subtitles), then `DlgManager::Update`, then the IdleManager.
11. `EnginePostUpdate` (a main-state pcall, once `SetDoPostUpdateScriptCall(true)`); flush #6; render.

`GetFrameTime` is the frame's dt; `GetTotalTime` is the float32 sum of the dts, never reset.

## Script threads and waits [EXE 0x51d0d0, 0x6f6030]
- **ScriptThreads** are a list in creation order. `ThreadStart(fn, …)` appends one and resumes it at once (nested); it returns a handle table (`{co, ud}` with a shared empty metatable).
- **The walk** takes `next` before each visit, so a thread started during the walk is visited in the same pass unless it was started by the tail. A finished thread is unlinked right after its visit.
- **Waits:** `Yield` (next visit), `Sleep(s)` (a float32 timer minus dt), `WaitForNextFrame` (frame number), `WaitForCallbacks` (the flush counter), controller waits (end callbacks), dialog waits (the instance's finished callbacks). Outside a ScriptThread, `Yield`/`Sleep` do nothing and the blocking `*AndWait` calls raise "attempt to yield from outside a coroutine".
- **`WaitForCallbacks`** stores the flush counter and is released at the first walk visit after any flush. Called in the walk, FLUSH #3 releases it next frame. Between the scene processor and the walk the only flushes are each activation's (0x4ee940 ends in 0x42d460; SaveLoadManager and the ScriptManager reach none outside a reset), so a call in an open's code is released this frame only when a later activation in the same pass (an add) flushes, else next frame. This corrects REPORT-engine Q2's "called in step 8 → the same frame's walk".
- **A release resumes the thread at once** (nested) unless it is `ThreadSleep`ed.
- **Main-state pcalls** (no thread): agent-setup callbacks, camera-change callbacks, `EnginePostUpdate`, the files run at a reset. **New threads**: `DoString`, scene code and Finished hooks, property key callbacks, dialog and subtitle callbacks.
- **`DoString(text)`**: compiled with the text as chunk name; a compile error gives `FAILED`; else run as a thread whose returned (or first yielded) values come back as strings.

## Objects in Lua [EXE 0x514e90, 0x518af0, 0x5196e0]
- **Engine objects** are cached tables `{__ScriptObject = ud}`; agents have no metatable and carry `mProps`; handles use the PropertySet metatable when the resource is a PropertySet, else the ScriptObject one. A dead object loses `__ScriptObject` (and `mProps`); getters then read fallbacks.
- **Symbol** and **Vector3** are userdata. Symbol `__eq` hashes strings and numbers (CRC-64 of the lower-cased text), so `sym == "Name"` works in either order (the exe's mixed-type `__eq` patch).
- **`LuaToHandle<T>`**: a string/number is a resource name with T's extension set when it has none; a Symbol is a CRC; any handle table is used without a type check. An agent table is not a property set.
- **Typed values**: engine → Lua by the value's type (ints and floats → numbers, LanguageResProxy → its text, containers → a new table over the value in place, an embedded PropertySet → its set's handle, ScriptEnum → its string, handles → their tables, anything else → a generic table); Lua → engine converts to the key's existing type (atoi/atof for strings, `true 1 True TRUE t T` for bools), and a failure writes nothing.

## Boot and resets [EXE 0x407e90, 0x51bfd0, 0x55e260]
- **Process start:** a prefs set (`ttcache:prefs.prop`, what `GetPreferences` returns) over `project.prop` and its `project_*.prop` parents [INF for the parent wiring]; the resource descriptions run and every constant set is enabled (DebugMenu included, so the Lua `IsDebugBuild()` is true in the GOG build); `ScriptManager_Init(0, 1)` runs `_engine.lua`; then `_project.lua` **once per process**. The first `LoadScript` is the hard-coded `_boot.lua`.
- **Every reset** (`LoadScript`, `ResetGame`): `ScriptManager_Init(1, 1)` — shutdown, a new state with five init chunks (`_ttbCollectGlobals`, `ttSetErrorOnGlobalCreation`, `ttDoSystemFile`, `math.log10`, …), the globals `loaded` and `sceneOpenedFromTool`, pref "Engine Script" (`_engine.lua`), pref "LUA System File" through `ttDoSystemFile` (`_system.lua`), then `RunScriptFile(script)`. `RunScriptFile` appends a global `OnSetupAgent` to the agent-setup callbacks.
- **`ResetGame(script, sets)`** is a request (last wins) processed at frame step 10: dialogs stopped, scenes removed, Lua shut down, the runtime property sets cleared, every controller killed, the enabled bootable sets that weren't requested disabled and the requested ones enabled; the script then runs at step 11 of the same frame with `loaded` false.
- **Logic** (agents' runtime property sets) survives `LoadScript` and is cleared by `ResetGame`.
- **Episode 1 from the menu:** `SubProject_Switch("Minecraft101", "TheEnd")` → `ResetGame("TheEnd.lua", {"Minecraft101","UI","Menu"})`; TheEnd's dialog ends in `Game_EndScene("ForestTreehouse")` → `LoadScript("ForestTreehouse.lua")`. Jesse's voice set comes from the save slot's `Player Choice` (4 = male).
- **Resource sets** carry flags (enabled, dynamic, bootable, sticky) and a priority. Quirks: `ResourceSetEnabled` of an unknown set is false, `ResourceSetIsSticky/IsBootable/IsDynamic` of one return nothing, `ResourceSetResourceExists` with an unknown set is **true**, `ResourceSetDisable` returns a boolean (nil for an unknown set).
- **PC retail answers:** `IsEnginePC` true and every other `IsEngine*` false, `PlatformIsUserSignedIn` true, `FileGetHomeDirectory` `""`, `IsRunningGog`/`IsRunningSteam` false, `InputSupportsTouch` false.

## Properties [EXE 0x42d160, 0x42d460, 0x748210, 0x748450]
- A set has own keys and an ordered parent list; a read searches the own keys, then the parents depth-first.
- **Writes** (`PropertySet`, `props[k] = v`, `AgentSetProperty`): a key nothing defines is a no-op; nil is a no-op; an existing key gets a **local override** (the parent is untouched); an equal value changes nothing.
- **`PropertyCreate(set, key, type[, value])`**: the type by Symbol (`"int"` is int32); an existing local key keeps its value and type.
- **Key callbacks** (`PropertyAddKeyCallback`): a name resolves at registration; duplicates are ignored. A write marks the record dirty (and children that inherit the key); a **flush** runs each dirty record's callbacks as new threads with `(key Symbol, value re-read now)`. Two writes before a flush give one call.
- **The agent chain** [EXE 0x49cd40, 0x4ec410]: `agent.mProps` X (+0x58, no own keys) → E (the transient embedded set, +0x5c, `AgentGetTransientProperties`) → R (the runtime set "`<agent>:<scene>` Runtime Properties", +0xac, persistent) → S (the scene file's AgentInfo props, `AgentGetSceneProperties`) → the class `.prop` files (`AgentGetClassProperties`, one return value each).
  - **X's write target is R**: `agent.mProps[k] = v`, `AgentSetProperty`, `PropertyMakeLocal(agent.mProps, …)` and `PropertyRemove` land in R, so `PropertyIsLocal(agent.mProps, k)` is always false and logic survives scene changes.
  - `AgentHide` writes "Runtime: Visible" into R; chores write the agent props (AnimationManager, equality-guarded).
- `PropertyMakeLocal` fires the key callbacks with an unchanged value; `PropertyClearKeys` deletes the set's callback records; `PropertyImport*` **create** missing keys (unlike `PropertySet`).
- An embedded PropertySet whose parent handle has no resource name (e.g. the camera lens sets' `edc3860abf5c8615`) inherits the parent prop's embedded set for the same key [INF: the MakeKeyLocal copy pattern].
- `PropertyHasGlobal(set, parent[, recursive])` [EXE 0x748ac0 → IsMyParent 0x428c30] searches the parents **recursively** unless a third argument is given and false (nil counts as false), and is true when the set is the parent itself. This corrects REPORT-boot's "direct parents only"; Button.lua's agent setup (dialog buttons inheriting `ui_button.prop` two levels up) depends on it.

## Agents [EXE 0x77b740, 0x77cc10, 0x788360, 0x74f560]
- **`AgentCreate(name, prop [, pos [, rotDeg [, scene [, hidden [, transient]]]]])`** sets the agent up **synchronously**: init, the agent-setup callbacks (main pcalls), the Location Info attach, then a full property flush, so key callbacks run as nested threads before it returns.
  - The optionals count only with 3–7 arguments; pos and rot only from Vector3 userdata (rot in degrees); the scene defaults to `SceneGetBottomScene()` (also for an explicit nil); "Scene: Transient" defaults to true.
  - A name already live in that scene returns the existing agent. With the prop's flag 0x2 the agent gets the prop's parents instead of the prop.
  - In an inactive scene the agent stays pending until the scene activates (ours: the AgentInfo is added and nil is returned).
- **`AgentDestroy`** is deferred to the next frame's processor (step 5) and deletes the AgentInfo too. A scene close destroys every agent and deletes the AgentInfos whose "Scene: Transient" is true.
- **Destroy callbacks** (`AgentAddOnDestroyCallback`: functions only, no dedupe) run as new threads with the still-valid table; then `__ScriptObject` and `mProps` are nil-ed.
- **Liveness:** `IsScriptObject(x)` is the scripts' test (false for a destroyed agent, true for a dead controller's table); `AgentIsValid` returns true or **nil**; `SceneFind` returns nil; `SceneGetAgentNames` is sorted.

## Transforms and math [EXE; REPORT-api-rest B]
- **Nodes:** a local position and quaternion; world = parent.pos + rotate(parent.q, local), parent.q ⊗ local. Setters write the node at once; getters refresh the world cache. `AgentGetRot`/`SetRot` are local, `AgentGet/SetWorldRot` world; `AgentGetForwardVec`/`RightVec` use the local rotation. Children are listed newest first.
- **Attachments** go through the runtime set's "Scene: Location Info", whose callback re-parents the node synchronously; a chore's attachment writes it too.
- **Euler:** `SetEuler(X, Y, Z)` = qY ⊗ qZ ⊗ qX (products in double, then normalised); `GetEuler` tests the singularity at 0.499 and returns attitude +π/2 at **both** poles. Degrees are ×57.2957763671875 and ×0.0174532924.
- **Quaternion(…)**: `(vec)` is a look rotation, `(axis, angle)` takes radians, `(x, y, z, w)` truncates to integers; MathRotateAroundAxis, AgentIncRot and AgentIncYRot take degrees.
- **Vectors:** float32 with the exe's operation order (dot = (y·y′ + x·x′) + z·z′); the eps rule `n² − 1e‑20 < 0` → length 1; in-place functions mutate only Vector3 userdata (a table or string argument becomes a temporary); `VectorNormalize(v, nil)` gives zero; `VectorGetYawDelta` is in radians.

## Screen, picking and the Selectable box [EXE 0x5f8430, 0x786920, 0x785450]
- Screen and logical coordinates are one normalized 0..1 render-area space, top-left origin. **WorldToScreen:** v = conj(camQ)·(p − camPos); x = (W/2 − v.x·f/v.z)/W, y = (H/2 − v.y·f/v.z)/H, z = v.z, with f = (H/2)/tan(½ · FOV · FOV scale · 0.75π/180).
- No agent → nil; the agent's scene has no camera → (0, 0, 0).
- **The Selectable box** (component MCD 0x6d5800; min at +0x10, max at +0x1c) comes from module_selectable's "Extents Min"/"Extents Max" [INF for the source]. On it:
  - `AgentGetSelectionCenter(a [, world])` = (max + min) · 0.5, placed in the world (rotation + translation, no scale) only when there are exactly 2 arguments and the second is truthy; no box → nil.
  - `AgentGetCorner(a, n)`: bit 0 set → min.x else max.x, bit 1 → y, bit 2 → z; no box → (0, 0, 0).
  - `AgentGetSelectionScreenPos` projects the world centre, else the agent's position.
  - `AgentIsOnScreen` tests the box against the camera frustum; no agent, camera or box → false.
  - `AgentDistanceToScreenPos` is the least 2D distance to the 12 projected edges; +inf without agent, camera or box.
  - `AgentCollide` is a sphere reject then an oriented-box SAT; `AgentContaining(a, b)` tests b's box inside a's [INF direction].
- **`AgentGetPixelScale(a)`** [EXE 0x5f9380] = 0.2 · z · tan(½ · FOV · FOV scale · 0.75π/180 · aspect), z the agent's camera-space depth, aspect the camera's "Aspect Ratio" when > 0 else W/H; 1 without agent or camera.
- **Picking** (`AgentAtScreenPos` pixels `trunc(W·x)`, `AgentAtLogicalScreenPos` floats; selectable-only by default; an optional scene filter): a ray through the point against the render objects, skipping hidden agents, hidden scenes and (selectable-only) unselectable objects; the highest scene priority wins (from −10000), then the frontmost hit [EXE 0x654f10; the hit shape is the mesh — ours tests the Selectable box].

## Saves, bundles and script helpers [REPORT-api-rest C5, C6]
- **The render-skip counter** (`RenderIsRendering` is false while it is > 0; scripts spin on it): raised by `RenderDelay(n)`, `CameraActivate` (1), camera-layer removal (1), LoadGame (3) and resume (4); consumed one per frame with dt > 0.
- `SetSaveFinishedCallback(code)` stores a **code string**; `SaveLoadPostSave` at depth 0 runs it synchronously through DoString and keeps it. `SaveGameToBundle` returns a boolean; `BundleCreateResource` is find-or-create.
- `ActorToAgent(actor)` maps a landb speaker prefix to an agent name through the project's agent map (pref "Agent Map", `_agents.amap`), case-insensitively; no match → `""`. `SubtitleGetAgentName` goes through it.
- `CRCToSymbol(s)` parses a decimal (clamped to 2⁶⁴ − 1); `SymbolStringCompare` compares case-insensitively; `TypeName` names engine objects (`Agent`, `PlaybackController`, …); `DlgGetNodeName` is always `"?anonymous?"`.
- `ChoreGetLength` of an unknown chore is 0; `ChoreSetLength` mutates the shared chore.
- `PlayAnimation(agent, anim [, prio = 0 [, loop [, b5]]])` [EXE 0x77a8c0] plays the animation on a new controller of its length (fresh, no scene binding) and returns its table; nil for a missing agent or animation. Scripts cache the result (QuickTimeEvent_UI), so a missing animation is retried every frame.
- `AgentSetWorldPosFromLogicalScreenPos(a, pos [, depth [, camAgent]])` [EXE 0x77fc40 → 0x5f8b20] and `AgentSetWorldPosFromScreenPos(a, pos [, depth])` [0x781b50, the scene camera] invert the projection at the view depth (below 0.001: the agent's own depth; at least the near clip) and write the node now.

## Pathing
`PathAgentToAndWait` waits like `ChorePlayAndWait`; the path controller is killed on arrival, by `PathAgentStop` or by a new `PathAgentTo`. With no walk boxes `PathAgentTo` returns nil and the wait returns at once.

## Containers [EXE 0x51ab80, 0x51a6f0, 0x51aa40]
- A container value (DCArray, List, Set, Map) pushes as a **new table on every read** over the value in place, with ContainerMetaTable: `__index`, a `__newindex` that silently stores nothing, and `__tostring` → `"T3 Object"` (quotes included). No `__len`, `__eq` or `__pairs`: `#c` is 0 and two reads are never equal.
- **`c[k]`:** the names `size`, `insert`, `iterator` first; then a non-empty string on a Map is an exact, case-sensitive key lookup (nil on a miss); anything else is a **0-based position** `trunc(tonumber(k) or 0)` — so `c.foo` and `c[true]` are element 0, and a Map's `m[0]` is the first value in key order.
- **`c:insert(v)`** appends (DCArray, List) or inserts in order dropping duplicates (Set); **`m:insert(k[, v])`** sets the key (no value: the default element). It returns the element at the old size's position if the size grew, else nil; it fires no property callbacks.
- **`c:iterator()`** returns a closure yielding the element (or the key and value for a Map) in order, advancing before it returns; arrays and Sets re-read their size each step, a List that has passed its end stays ended, a Map follows its current entry.
- The globals `ContainerGetElement` etc. are 0-based too; a Map also looks up by key.

## Scenes [EXE 0x4a3590, 0x4a32a0]
- `SceneOpen(name, fn, arg)` fills a **single pending slot** (last wins) with a code string (`"<name>()"` with one argument; `fn .. '("' .. arg .. '")'`; `fn()`); `SceneAdd` queues (first code wins; empty with one argument); `SceneRemove` queues.
- **Processing** (frame step 5): a pending open runs **RemoveAll** (every dialog stopped without its finished callbacks; every scene closed, its agents' tables dead), activates the scene (agents created, the active list sorted by "Scene Render Priority" ascending, then agent setup 0x4ee940: per agent the setup callbacks as main pcalls and the Location Info attach, then a full property flush; 0x4ee940 returns at once on an empty queue), runs the code as a thread, then `EngineOnSceneOpenFinished` as a thread, then clears the slot (a SceneOpen issued meanwhile is dropped). The add loop re-reads its queue; re-adding an active scene re-runs its code.
- `SceneIsActive` is false until processed. `SceneGetBottomScene` is the first active scene that isn't hidden. `SceneGetActiveSceneNames()` without `true` repeats the head's name (an exe bug).
- **LoadScript** pends a reset run at the next ScriptManager update: `InputMapperDeactivateAll()`, the engine's Lua refs dropped, every thread killed, a new state, `_engine.lua`, `_system.lua`, `loaded = false`, then the script on the main state. A LoadScript issued meanwhile waits a frame.

## Controllers [EXE 0x5fdc00]
- **Fresh** (Play, Pause, FadeIn): the next UpdateAll only clears it, so a chore played in frame N first advances in N+2 and shows t = 0 meanwhile.
- **The end**: past its length the controller "reaches end"; the next UpdateAll fires the end callbacks, deactivates it unless paused, and sets **finished** (end-paused controllers finish too, holding their pose; this corrects REPORT-engine's "end-paused never finishes").
- `Kill` fires the end callbacks **synchronously** (again on a second kill); `ControllerStop` deactivates with no end callbacks (waiters stay stuck); `ControllerFadeOut(c, t[, eased])` completes into an end (with `t ≤ 0` it finishes at once and releases no waiter); a length below 1e-4 is killed by its first update.
- `ControllerIsPlaying` = active or fresh. `ChorePlay(c)` plays at priority 100, `ChorePlay(c, nil)` at 0; remap pairs follow at 3, 5, …; it never loops and isn't bound to a scene until `ControllerSetScene` (which scales its dt by the scene's time scale).

## Cameras [EXE 0x49b8c0, 0x49b9e0, 0x49be60, 0x49adb0]
Each scene has a Lua camera layer (front = top). `CameraPush` pushes a camera that isn't already on top; `CameraPop` removes it anywhere; `CameraActivate` makes the layer exactly it. A change of the current camera fires the scene's `SceneAddOnCameraChangeCallback` names (resolved at fire time, main pcalls, the new camera's name) **inside the call**; with no camera left nothing fires.

## Dialog bindings [EXE 0x70d0c0 …]
- `DlgRun(dlg, node)` → the instance id, or -1. A child (choice, case) starts its chain; its input conditions take input ids.
- `DlgWait`/`DlgRunAndWait` release on the instance's finished callbacks: the chain's end (inside the dialog update, before dialog-end callbacks) or `DlgStop(id)`. `DlgStop(id, false)` and scene RemoveAll don't fire them.
- `DlgEvaluateToNode(dlg, start, type, update)` runs a **throw-away instance** in mode 2 (3 with update) up to the first visible node of the type: no node or dialog callbacks, Exchanges and Scripts don't run, Exit halts mode 2, Jumps count in every mode. It consumes a context id.
- `DlgGetChoices` entries: "Choice ID", "Choice Object ID" (`dlg_id: N`), **"First Line"** (a mode-2 evaluation to the first visible Exchange; its first line, directions stripped), "Dlog", and the choice's own "Choice Display Text" (raw) / "Choice Icon".
- `DlgGetCurrentNode/Dialog/CurPlaybackController` read the leaf node through nested runs; the controller only for an Exchange, once played.
- `DlgPause` skips the instance and pauses its Exchange's controller and its Time conditions.
- **The director's-comments stripper** [0x64a840]: remove `[…]` pairs, then `{…}` pairs, taking the spaces around each beyond one (none kept after a full stop), then trim.

## Subtitles [EXE 0x62f640, 0x6d9fe0]
- `Chore::Play` makes a Subtitle per LanguageRes resource: ids from 1 (skipping live ones), `dialog_instance` **0 in S1** (so `SubtitleGetDlgInstanceID` never equals a dialog id).
- The Subtitle periodic (ahead of the DlgManager) calls the create callback when the line's window starts and destroy when it ends; destroy also runs synchronously when the chore's controller dies. Hidden lines ("Hide Subtitles", "Is Silent") and lines whose stripped text is empty call nothing.
- The setters replace their slot with the global resolved now; callbacks are threads with the id. `SubtitleGetText` is stripped; `SubtitleGetLangResID` is a decimal string.

## Input [EXE 0x5746a0, 0x5742a0, 0x56f820; REPORT-input]
- **Maps** (`.imap`, InputMapper `{mName, mMappedEvents[]}`, each EventMapping `{mInputCode, mEvent, mScriptFunction, mControllerIndexOverride}`) are resolved case-insensitively, with or without `.imap`. Activation appends to a pending list (true → `InputMapperIsActive` at once); `InputMapperActivate(m, false)` deactivates; `InputMapperDeactivateAll` leaves pending maps alone; every activation change drops the map's cached handlers.
- **Codes:** keys are their Windows VK (auto-repeat dropped); the left button posts platform code 0x1080 and the right 0x1081, which the enqueue remap fans out to 0x330 then 0x300 (0x331 then 0x301); middle 0x302; wheel 0x321 up / 0x322 down with type 1 only; mouse move 0x310 type 0, leave 0x310 type 1; rollover 0x320. Types: 0 = Begin, 1 = End. Mouse buttons and the wheel carry the selectable agent under the cursor.
- **The gate** `[0xdd3d3f]` follows the window's focus: closed, nothing is queued and dispatch drops the queue.
- **Dispatch** (frame step 6, dt > 0 only): resample the cursor; the gate; merge the pending maps at the active tail (a roll-on targeted at each merged map for a live rollover agent); the rollover pick at the cursor (roll-off for the old agent, roll-on for the new; roll-off when nothing is hit) every frame; then each queued event — the count re-read, so handlers' events run in the same pass — head → tail over the active maps, `next` read after each map; a map deactivated during its own walk ends that event's walk.
- **HandleEvent:** each mapping matching code and type (not the controller), in order, resolves its handler with `rawget(globals, name)` — a nil global is looked up again at the next match (this corrects REPORT-engine's "cached as nil") — and starts it as a new ScriptThread resumed at once with `{code, type, x, y, controller, agent, agentName}` (controller = the mapping's override ≠ −1, else the event's: −1 from the OS, 4 from `InputMapperQueueEvent`). The return value is ignored: no consumption. The loop stops if the map went inactive.
- **Cursor:** `CursorGetPos` is cursor 0 in render-area coordinates (resampled at dispatch); `CursorSetPos`/`CursorSetAtScreenCenter` set it at once and warp the pointer; `CursorGetAgent` is the selectable pick under it; `RolloverResetStatus` drops the rollover agent without a roll-off; `ScreenToViewport` truncates to render pixels.
- **On PC, choices are clicked:** no map binds keys 1–4. `ui_dialog_mouseN`'s `Button - Command` (`Dialog_ActivateChoice( N );`) runs through `DoString` on the button's release; in our session the selection lands two frames after the click [SIM: ActivateChoice yields before DlgSelectChoice; its wait while the current subtitle belongs to the dialog (GameDialog.lua:341–345) never holds in S1, where subtitles carry dialog instance 0].
- **Cameras:** a camera's "Camera Push" key [EXE 0x5f8300, the key name INFERRED] changes flag +0x39: true calls 0x49bd20 → `Scene::PushCamera` 0x49b8c0; false calls 0x49bda0, which we take as the pop (INFERRED from the pairing). We apply it at setup too — the UI scenes' cameras come from it. A scene's camera is a chore's runtime "Active Camera" while set (Camera.lua removes it when it sets a different camera, so it outranks the Lua layer; INFERRED); a chore's emptied value holds the last chore camera (as SP3's footage-accepted director did; INFERRED), and only its removal falls back to the layer top. UI cameras are perspective (the engine has no orthographic camera).

## Boot-time and platform calls (PC retail)
`IsToolBuild`/`IsRunningFromMaya` → false; `GetUserSystemLanguage` → `"english"`; `RandomSeed(0)` seeds the engine RNG from `time()`; the idle-slot setters write the preferences' IdleSlotDefaults in place; `TextGetExtents` → two zero `{x, y}` tables; render, telemetry and platform-report calls do nothing the logic sees.
