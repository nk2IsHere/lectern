# The engine under the game's Lua (GameApp.exe, as `mcsm_game` reproduces it)

How S1's engine runs its Lua: the frame, script threads and waits, the objects Lua sees, properties and their callbacks, scenes, controllers, the dialog and subtitle bindings, input maps and the boot-time calls. The Lua VM itself (numbers, stdlib patches, the RNG, `require`) is in [lua-runtime.md](lua-runtime.md); the dialog executor is in [dialog-runtime.md](dialog-runtime.md).

Evidence:
- `research/2026-10-12/sp4d/REPORT-engine.md` (frame, threads, objects, properties, scenes, DoString, text);
- `REPORT-api-engine.md` (agents, scenes, chores, controllers, camera, input, containers, boot setters);
- `REPORT-api-dialog.md` (Dlg*, evaluation, subtitles, logic);
- `REPORT-boot.md` (process start to the first scene, ResetGame, resource sets, prefs, the PC platform);
- `REPORT-container.md` (the container metatables);
- `REPORT-api-rest.md` (agent lifecycle and property chain, transforms and math, saves, script helpers, screen, picking, pathing, platform);
- `research/2026-10-12/sp4d2/REPORT-input.md` (the input path: codes, the queue, dispatch, handlers, cursor, rollover, UI cameras);
- `research/2026-10-12/sp4e/`: `REPORT-freewalk.md` (walk boxes, pathing, the walk animator, selection and the reticle, NavCams, triggers), `REPORT-property-restore.md` (chore-written values, transient restore, poses at a chore's end), `REPORT-pause.md` (scene time scale), `REPORT-agent-duplicate.md`, `REPORT-style.md` (style idles), `REPORT-dlgnodes.md` (node collection).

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
10. **`NavCam::UpdateAll`** (0x815a70), then the triggers; the **Periodic list** head → tail: newest runtime objects first (subtitles, path movers), then `DlgManager::Update`, then the IdleManager; then **`WalkAnimator::UpdateAll`** (0x6dc1c0).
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
- **Agent setup registers engine key callbacks** on X: "Runtime: Visible" → SetVisible (0x4ee612–0x4ee683), "Scene: Location Info" → re-parent the node and set its local transform (0x4ebfa0). They run at a flush like any callback; an attachment agent that doesn't exist (a clip's authoring name, e.g. "Donkey") leaves the node where it is [INF].
- **Chore-written values** [EXE 0x95fae0, 0x95ed30, 0x95f5f0; REPORT-property-restore]: kind-5 values with flag **0x100000 (transient)** are written into E, the others into R. When the last controller driving a transient key is removed (+0x90: natural end, Kill, FadeOut completion — not Stop or end-pause), the key is **deleted from E** and R's value shows again; persistent values stay in R. There is no saved original value. A mixed contribution ≠ 0 writes the mixer's value verbatim; at 0 the base (R with parents) is written. A Lua write during a transient animation lands in R and shows after the removal. 2,515 of the slice's 3,811 "Runtime: Visible" tracks are transient (Axel's in cs_treeHouse_1's master cut); clips' own property tracks count too (the dragon costume's persistent "Scene: Location Info" attaches it to Reuben's head).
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
- **`AgentDuplicate(newName, src [, children, keepParent, sceneProps, allClassProps, template [, scene [, renamer]]])`** [EXE 0x77c5b0 → 0x4a4790; REPORT-agent-duplicate]: the name is the given one, else the renamer's, else `<src>_<n>`; keepParent only within src's scene (same agent/node, src's local transform); sceneProps copies src's own scene keys then "Scene: Transient" = true; without allClassProps only the first class prop is kept; children duplicates the agents under src's root, attached under the copy. Nil when src is missing, the target scene is inactive (unlike `AgentCreate`) or the name is live anywhere.
- `AgentGetAttachments(a)` returns a table, empty without attachments [EXE 0x77f310].
- **Agent names are unique per scene**, not globally (the pause menu's `ui_header` and `ui_headerBig` scenes share agent names).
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
- **Picking** (`AgentAtScreenPos` pixels `trunc(W·x)`, `AgentAtLogicalScreenPos` floats; selectable-only by default; an optional scene filter) walks the **global Selectable list** `[0xdd5740]`, not render objects [EXE 0x81a560, 0x81ca60; this corrects REPORT-api-rest D3]: the list is partitioned selectables first, and a selectable-only pick stops at the first non-selectable; hidden agents and hidden scenes are skipped; the highest scene priority wins (from −10000), then the nearest hit. The box is "Extents Min/Max" (callbacks 0x81a520/0x81a540) with `max = max(max, min + 0.001)` per axis. `SceneGetSelectableAgents` lists newest first.
- **On PC you use an object by clicking its verb icon** (ui_reticle_icon1..4), not the object: the reticle moves by mouse deltas with the OS cursor re-centred every frame; OnDoVerb → `Navigate_PathToAndUseAgent` → `PathAgentToAndWait` → `Game_UseAgent` → `Dialog_Run(sceneDlg, "use_<Useable - Name>")`.

## Saves, bundles and script helpers [REPORT-api-rest C5, C6]
- **The render-skip counter** (`RenderIsRendering` is false while it is > 0; scripts spin on it): raised by `RenderDelay(n)`, `CameraActivate` (1), camera-layer removal (1), LoadGame (3) and resume (4); consumed one per frame with dt > 0.
- `SetSaveFinishedCallback(code)` stores a **code string**; `SaveLoadPostSave` at depth 0 runs it synchronously through DoString and keeps it. `SaveGameToBundle` returns a boolean (see Save and load); `BundleCreateResource` is find-or-create.
- `ActorToAgent(actor)` maps a landb speaker prefix to an agent name through the project's agent map (pref "Agent Map", `_agents.amap`), case-insensitively; no match → `""`. `SubtitleGetAgentName` goes through it.
- `CRCToSymbol(s)` parses a decimal (clamped to 2⁶⁴ − 1); `SymbolStringCompare` compares case-insensitively; `TypeName` names engine objects (`Agent`, `PlaybackController`, …); `DlgGetNodeName` is always `"?anonymous?"`.
- `ChoreGetLength` of an unknown chore is 0; `ChoreSetLength` mutates the shared chore.
- `PlayAnimation(agent, anim [, prio = 0 [, loop [, b5]]])` [EXE 0x77a8c0] plays the animation on a new controller of its length (fresh, no scene binding) and returns its table; nil for a missing agent or animation. Scripts cache the result (QuickTimeEvent_UI), so a missing animation is retried every frame.
- `AgentSetWorldPosFromLogicalScreenPos(a, pos [, depth [, camAgent]])` [EXE 0x77fc40 → 0x5f8b20] and `AgentSetWorldPosFromScreenPos(a, pos [, depth])` [0x781b50, the scene camera] invert the projection at the view depth (below 0.001: the agent's own depth; at least the near clip) and write the node now.

## Save and load [EXE 0x55c660, 0x55bd20, 0x55b800, 0x55e260, 0x55c170; research/2026-10-14/saveload]
- **A save is a bundle** in the user store holding `default.save` (found or created by `SaveGameToBundle` → SaveGame 0x55c660) plus a copy of each saved runtime property set under its own name, `"<agent>:<scene>" Runtime Properties` (SaveLoad.lua reads `logic_saveload`'s back from the latest save). `default.save` holds:
  - the **current script** (+0x0): the last file `RunScriptFile` ran to the end (`[0xd89518]`, written at 0x5149aa; `ScriptManagerGetCurrentScriptName` reads it, pushed over its arguments);
  - the **moved agents' locations** (+0x1c, 0x38-byte records): agents with an AgentInfo, not in a scene whose scene agent has "Exclude From Save Games" (Scene +0x94 bit 0 [INF: from the scene agent's props, which `ui_scene.prop` sets]) and not "Scene: Transient", whose node's local transform differs from their Location Info's (|Δq| > 0.001 per component, or |Δp|² ≥ 1e−12). A record is name, local translation and rotation, and the agent (and non-root node) the runtime Location Info attaches to, if live. Agents of excluded scenes and transient agents mark their runtime set unsaveable (PropertySet +0x4 bit 9); a moved agent clears the mark;
  - the **saved runtime sets** (+0x30, the job 0x55bd20 over every runtime-created set): saveable, with own keys, and not a single key with "Runtime: Visible" equal to "Scene: Start Visibility";
  - the **enabled bootable resource sets** but "Writeback Cache" (+0x44).
- `SaveGameToBundle(bundle)` is a save of its own (PreSave inline … PostSave 0x55bb40), returns true, or false without a bundle. `Save(bundle)` writes the file; our store is in memory.
- **`LoadGame(bundle)`** (0x718a90 → 0x55b800) raises the render-skip counter to 3 and sets the SaveLoadManager request that `ResetGame` also uses (last wins); it returns nothing. At frame step 10 (0x55e260): a bundle that won't load drops the request and nothing else happens; otherwise the ResetGame teardown (dialogs, scenes, Lua, runtime sets cleared, controllers killed), then `default.save` — missing: every enabled bootable set is disabled and no script runs (0x55e89d); present: the saved sets that exist become the requested sets of the usual diff ("Load Game PatchSet"), the location records replace the pending ones, each saved runtime set still in the bundle replaces its live set's keys, and the saved script is pending with **`loaded` true** (0x55f1c1). The scripts detect the reload themselves: Game.lua's `mbLoadedGame` is "Script - Current" (restored logic) equal to the running script, and `Game_StartScene` then runs `SaveLoad_RestoreCheckpoint()` (the checkpoint dialog node).
- **Agent setup applies the records** (0x4eed25 → 0x55c170, before its flush): each pending record whose agent lives (last first) is written as the agent's runtime "Scene: Location Info" and dropped; the flush's Location Info callback moves the node.
- **Agent init keeps a kept "Runtime: Visible"**: 0x4ec500 writes Start Visibility into the runtime set only when the key is missing (0x4ec54c), so loaded and revisited agents keep their visibility.
- `NewGame(script)` = `ResetGame(script, the enabled bootable sets)`.
- User-store calls: `BundleGetResources(bundle [, type])` a table of the resources' Symbols (Symbol order; empty without the bundle); `BundleRemoveResource` a boolean; `ResourceCopy(src, dstAddress)` a boolean; `ResourceDelete` a boolean (a missing resource is a ScriptError and false); `Unload` nothing; `ResourceGetNames(mask)` every location's matching names; `ResourceLocationGetNames("<User>", mask)` includes the store's bundles and logs. **`SymbolToString` is always `""`** in the retail build (0x750100 pushes an empty string); `SymbolToCRC` is the unsigned decimal CRC64.
- `error` doesn't raise in the exe (0x511770), so only runtime errors stop a script before it becomes current.

## Walk boxes, pathing and the walk animator [REPORT-freewalk Q1–Q4]
- **Walk boxes** are world-space triangles; everything but the geometry and materials is recomputed at load. Agents use the scene agent's "Walk Boxes" (a key callback stores it on the scene; Jesse's "Walk Animator - Walk Boxes" is null). `WalkBoxesPosOnWalkBoxes(pos, r [, wbox [, height]])` [0x72e9d0] always returns a Vector3, (0, 0, 0) with no or empty boxes.
- **`PathAgentTo`** [EXE PROVEN]: A* over triangle portals (cost = the crossing points' distance), then a line-of-sight prune (no funnel); the radius is always 0. With no walk boxes it returns nil and `PathAgentToAndWait` returns at once.
- **The PathMover** (a Periodic) places the agent absolutely along the polyline at the forward clip's `relativeNode` z × the controller time scale × "speed scale" (`PathAgentSetSpeedScale`), facing by slerp with `min(dt · Turn Dampen 12.5, 1)`. The path controller has length 1.0 (not a contribution, correcting REPORT-api-rest D6), loops, and runs at priority **−549** after `WalkAnimatorUsePrioritiesVer2` (Project.lua calls it at boot). Arrival is seen the frame after `dist ≥ length` and Kills the controller; the waiter resumes inside the Periodic step. `PathAgentFacePos` is instant.
- **Direct control** is Lua: DirectControl.lua steps the agent by `speedScale · AgentGetForwardAnimVelocity · GetFrameTime()`, clamps with `WalkBoxesPosOnWalkBoxes(…, 0, wb, 1)` and sets the position. The walk clip's root motion never moves the agent (the WalkAnimator links it with flags −3, clearing the Mover bit [EXE 0x95fbd8]).
- **The WalkAnimator** (MCD 0x4f05c0) follows the motion: it measures the local velocity from the previous position, fades the forward clip in or out over 0.1 s, and advances it at `measured z / clip z` (at least 1.0 in Navigate mode). Walk and run share one clip in S1 (`skM1_move_minecraftGMWalkFast.anm`, `relativeNode` z 2.7167282 m/s); only the speed scale 1.0/1.5 differs. Base layers after Ver2: idle −1000, idle face **−1001**, eyes **−548**; with "Idle Force Start" < 0 the idle starts at a random time with a random time scale in "Idle Scale Range" (0.85–1.15). The base layers follow their keys: `SetAgent` (0x6dfca0) registers a key callback each for Idle (0x6dd2d0), Idle Face (0x6dd780) and Eyes (0x6de120). A new AnimOrChore Kills the old controller and plays the new one at the key's priority with no fade (the idle randomised again); an equal value with a live controller returns. A chore can therefore repose a character through its idle: the montage's push-ups set Jesse's `Walk Animation - Idle` to `skM1_idle_jesseReubenOneArmPushUp{Right,Left}Ready.chore` (`cs_resourceMontage_15`'s own push-up resources are disabled) [EXE; research/2026-10-13/REPORT-montage-bugs.md bug 2]. An AnimOrChore holding an animation plays that clip on the owner by its own looping controller, linked with the Mover, not as a chore (narrative.md, "Animations owned by props"). The +0xb0 defer branch is untraced.
- **"LookHere"** is a skeleton "additional node" the WalkAnimator find-or-creates [EXE 0x6dfa80, 0x6916a0] at "Look-at Target Node Position" (0, 1.5, 0) under the agent root; `AgentGetWorldPos(a, node)` searches the bones, then the additional nodes (missing → nil); `AgentGetLookAtPosition` [0x756800] creates it if missing.

## NavCams [EXE 0x8163f0, 0x815a70; REPORT-freewalk Q6]
- Agents whose props inherit module_nav_cam and module_camera get a NavCam at setup. Only **Track** and **Time** modes do anything in the treehouse; cam_nav_treeHouse itself is a Lua "pan cam": ReticleCameraControl.lua makes two hidden NavCams (cam_reticleH/V) tracking the H/V chores, and `SyncCamera` copies cam_reticleV's world pose onto it every post-update.
- **Track** samples the animation for the time that best centres the target in the frustum, then damps toward it with α = Dampen · dt; it returns at scene time scale ≤ 0.

## Triggers [REPORT-freewalk Q5–Q7]
Box-vs-box overlap (sphere reject, then oriented-box SAT) against the targets, with an inside list: a target already overlapping gets Enter on the first update. A destroyed agent leaves every inside list without an Exit.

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
- **`FadeIn(t)`** [EXE 0x5fd080] with t > 0 restarts the contribution at 0 and fades it to the controller's target; t ≤ 0 leaves it.
- **Scene time scale** [REPORT-pause]: `SceneSetTimeScale`/`SceneGetTimeScale` are Lua helpers over the scene agent's "Scene Time Scale"; its key callback (0x494be0) stores the scale on the scene at the next flush. A controller advances by `timeScale × dt × S`, S from the scene its **root** is bound to (1 if unbound). `Chore::Play` binds an unbound root to the first found chore agent's scene; `ControllerSetScene` overwrites. Threads, `Sleep`, `GetFrameTime`, the DlgManager and linear fades are not scaled: the dialog freezes because its Exchange controller does. Sound channels pause below S = 0.01.
- `ControllerIsPlaying` = active or fresh. `ChorePlay(c)` plays at priority 100, `ChorePlay(c, nil)` at 0; remap pairs follow at 3, 5, …; it never loops and isn't bound to a scene until `ControllerSetScene` (which scales its dt by the scene's time scale).

## Cameras [EXE 0x49b8c0, 0x49b9e0, 0x49be60, 0x49adb0]
Each scene has a Lua camera layer (front = top). `CameraPush` pushes a camera that isn't already on top; `CameraPop` removes it anywhere; `CameraActivate` makes the layer exactly it. A change of the current camera fires the scene's `SceneAddOnCameraChangeCallback` names (resolved at fire time, main pcalls, the new camera's name) **inside the call**; with no camera left nothing fires.
- **The "Chore" camera layer** exists while a playing chore includes the scene agent; the chore's "Active Camera" sets its camera and an empty value clears it. When the layer goes while holding the current camera, that frame's render is skipped (render-skip 1), so a handoff between chores never shows the Lua camera for a frame. This replaces the earlier INFERRED "an emptied value holds the last chore camera".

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
- **Cursor drawing** [EXE 0x472bf0; REPORT-ui-traces (d)]: an engine overlay, not a scene agent. `CursorSet(name)` points cursor 0 at `<name>.prop` (cursor_default / Cursor_Highlight, parents cursor.prop → module_cursor.prop); the quad is "Cursor Size"² window (device) pixels with its top-left at (mouse x + "Cursor Offset X", mouse y − "Cursor Offset Y") (cursor.prop: −16, +16, 32 → centred), texture "Cursor Texture" (51c25e409538692a), tinted by "Cursor Color", alpha blend, no depth, after every scene; not scaled by resolution or letterbox. `CursorHide` stops only the drawing. S1's Lua sets cursor_default at boot.
- **Cursor:** `CursorGetPos` is cursor 0 in render-area coordinates (resampled at dispatch); `CursorSetPos`/`CursorSetAtScreenCenter` set it at once and warp the pointer; `CursorGetAgent` is the selectable pick under it; `RolloverResetStatus` drops the rollover agent without a roll-off; `ScreenToViewport` truncates to render pixels.
- **On PC, choices are clicked:** no map binds keys 1–4. `ui_dialog_mouseN`'s `Button - Command` (`Dialog_ActivateChoice( N );`) runs through `DoString` on the button's release; in our session the selection lands two frames after the click [SIM: ActivateChoice yields before DlgSelectChoice; its wait while the current subtitle belongs to the dialog (GameDialog.lua:341–345) never holds in S1, where subtitles carry dialog instance 0].
- **Cameras:** a camera's "Camera Push" key [EXE 0x5f8300, the key name INFERRED] changes flag +0x39: true calls 0x49bd20 → `Scene::PushCamera` 0x49b8c0; false calls 0x49bda0, which we take as the pop (INFERRED from the pairing). We apply it at setup too — the UI scenes' cameras come from it. A scene's camera is the Chore layer's while it has one (see Cameras), else the Lua layer's top. UI cameras are perspective (the engine has no orthographic camera).

## Text agents' strings [EXE 0x9ba7c0, 0x6d2550, 0x6d2b40; research/2026-10-13/REPORT-text2.md]
- A module_text2 agent shows its **dialog text** when non-empty, else "Text String". The dialog text is the first visible **Text** node a throw-away **mode-3** evaluation (one context id; case scripts and `Dialog_OnCaseNodeBegin` run) reaches from the first node named "Text Dialog 2.0 Node Name" (a Symbol; no `dlg_id:`) in the agent's own "Text Dialog 2.0 File" — never another dialog. Its landb `mText` is raw (no prefix, no stripping).
- Resolution is lazy: a File or Node Name change marks it dirty; the next layout (drawing, `TextGetExtents` synchronously) resolves. A "Text String" change keeps it. Lua never sees it: `TextGet`/`AgentGetProperty` read the property.
- The tutorial notifications use this: ui_notification's text agents carry File = ui_episode.dlog, Notification.lua sets only the node name, and the case picks the PC text by `Input_UseCursor()`.

## Style idles [EXE 0x7ffb40, 0x800ab0, 0x7feff0, 0x61a2d0; REPORT-style]
- Agents whose props inherit module_style.prop (every character) have a Style. Keys: "Style Guide"…"Style Guide5" (a `<name>.style` StyleGuide), "Style Idle"…"Style Idle5" (a palette class, `Class(Group)`, a `.chore`/`.anm`, or the name of a property holding one — how "User Idle N" works), "User Idle 1–5", "Style Idles On".
- A chore's values with flag **0x1000** register their controller as the key's owner when it plays (a second owner is refused); a "Style Idle" registration sets "Style Idles On" true. Its removal (+0x90) turns "Style Idles On" false.
- With `StyleIdleUsePersistentBehavior()` (S1's boot) the values stay in R: "Style Idles On" true re-applies every index from the props; false kills every idle.
- Apply plays the class's group idle as a **looping chore at −600**, remapping `default` to the agent; the same class and group keeps playing; a change crossfades over "Style Idle Transition Time" (0.2 s; the group's override when ≥ 0; 0 for an `mInstantChange` class) and kills the old one at the fade's end. With a live previous: index 1 plays at the previous priority + 1; index 2 demotes the previous to −601.
- Wire format: `StyleGuide` → counted `ActingPaletteClass` (`mName`, `mAlternateNames`, `mDefaultPaletteGroupID`, `mInstantChange`, counted groups with `mIdle`, `mIdleTransitionTimeOverride`, transitions); `ActingOverridablePropOwner` flags 0xBEEFF00D are followed by a u32, and a PropertySet when it is 0.

## Combat and movement [EXE; research/2026-10-14/combat]
- **`AgentFacePos(a, pos)`** (0x783af0) is `Node::FacePoint` (0x6b1c80): pos into the parent's frame, minus the local position, eps-normalised, then `Quaternion::SetDirection` (0x677d10) replaces the **local** rotation — a full look, pitch included, roll 0. SetDirection keeps the identity unless |dir| is in [0.99999899, 1.00000095], so facing one's own position resets the rotation. **`PathAgentFaceAgent(a, b)`** (0x726130) and `PathAgentFacePos` (0x725c60) first zero the target's y in a's own frame, then FacePoint.
- **`AgentTurnTowards(a, degPerSec, pos)`** (0x787e90) → done: one frame's step `deg·0.0174532924 × frame dt` (unscaled) toward `atan2(x, z)` of pos in a's frame; within a step it turns the whole angle and returns true, else ±step and false. The yaw post-multiplies the local rotation. Callers loop it once per frame.
- **Physics movers** (`PhysicsMoveAgentToByTime/BySpeed(a, pos, time|speed, applyToNode, gravity)` 0x71e490/0x71e5c0 → 0x6431f0/0x643760; `PhysicsStopMovingAgent(a [, fireDone])` 0x71f940 → 0x642cd0): a per-agent ObjData that is also a **Periodic** (prepended, so newest first).
  - MoveTo always stops the agent's current move first; within 1e-8 (squared) of the target it ends there. BySpeed uses `T = |Δ|/speed` and does nothing at all (no stop) at distance 0.
  - The start is the node's **local** position and the target is taken in the same frame. `v = Δ/T`; with gravity `a.y = −9.8`, `v.y = Δy/T + 4.9·T`.
  - Update (0x642fd0): elapsed += `(GetTotalTime − last) × S` (the agent's scene time scale). When the elapsed time reaches T the mover is **done without a last write**, so it stops one step short of the target. Otherwise it writes `start + v·t + ½·a·t²` to the local position when applyToNode. A done mover stays (firing the done-moving callbacks each update; S1 registers none) until stopped or replaced; a destroyed agent's goes with its node.
- **`ControllerFadeIn(c, t [, eased])`** (0x74b9d0 → 0x5fd080): with t > 0 and a non-zero effective contribution (+0x1c), the contribution restarts at 0 and fades back to that value (not to 1); at 0 it is set to 0 and fades are cancelled. Whatever t, the controller is then activated, fresh and unpaused.
- **`AgentIsUnderCursor(a)`** (0x77ce00 → 0x6551f0 → 0x81af90): a's Selectable hit-tested at cursor 0's pixel through its scene's camera; no hidden test (the Lua checks `AgentIsHidden` itself).
- **`ChoreGetBlockingKeysTable(chore, agent)`** (0x76d640): the chore agent (none → nil) and the resource `"<agent> blocking"` (0x6f4e50, by Symbol among all the chore's resources; **created empty when missing**). Each kind-4 `KeyframedValue<Transform>` gives one table of 9 numbers per key (time, tangent, translation xyz, rotation xyzw). Indices run from 1 and continue across tables; all the tables are returned, or nil when no number was pushed.
- **`AgentGetControllers(a)`** (0x7888f0): the AnimationManager's controllers (a `std::set`, so pointer order), 1-based; `{}` without one. Only reached under `IsToolBuild()`.
- **`WalkBoxesGetClickPos([wbox | _, scene])`** (0x72e500): a ray from the scene camera through cursor 0's pixel (0x5f9040, clamped to the render area) onto the walk boxes. The ray test is 0x6c4bd0, the general form of the walk boxes' down-ray. Per tri, the plane hit is clamped into the tri, and with height −1 the 3D distance ranks them. A distance under 1e-5 returns at once.
- **`CameraGetWorldPosFromLogicalScreenPos(cam, pos, depth)`** (0x7738d0 → 0x5f8b20): the depth is raised to the near clip (no "own depth below 0.001" rule here); no Camera → (0, 0, 0).

## Struggles, QTEs and the end of a slice [EXE; research/2026-10-13/REPORT-sp4f-montage.md]

- **`ChoreGetPropertyKeysAsStrings(chore, agent, property)`** (0x76ced0):
  - It finds the chore agent by name; its property resource is the resource named like the agent. It takes the first control whose name is the property.
  - For each key it returns `time, tangent mode, ToString(value)` at 3i+1…3i+3.
  - It returns nil when there are no keys, or no such agent, resource or control.
  - Bools stringify as `True`/`False` [INFERRED from the shipped Lua].
  - The Lua passes the master cut.
- **`SceneRestoreAllAgents(scene)`** (0x73b000 → 0x49ccd0) is `AgentRestore(agent, 0x0fffffff)` (`Scene::RestoreAgent` 0x49ca00) for every agent of the scene.
- **`ControllerSetTimePercent(c, p)`** sets the time to length × p in float32 (0x74cd60 → 0x5fca50).
- **`AgentGetChildren`** (0x77f4e0) lists a skeletal agent itself once per root joint, after its attached children. The root bone nodes hang under the agent's node and are owned by it. [INFERRED: `QuickTimeEvent_UI` calls `ipairs(AgentGetChildren(<skinned arrow>))` with no nil check.]
- **The montage cannot fail:**
  - The long waits with no input are the exchange chores' master-cut lengths (60, 60, 30 and 45.6 s).
  - Mashing finishes a struggle early, through `Struggle - Dialog End`. This needs `ui_struggle.scene`, because `Struggle.lua` waits for `ui_struggle_mashProgressFill`.
- **End of a slice:** a `SceneOpen` of a scene the slice lacks ends the slice, after the exe's close-all (`slice_end` event, `GameSession.sliceEnded`). In the treehouse this is `LoadScript("ForestStage.lua")` → `SceneOpen("adv_forestStage")`. A `SceneAdd` of a missing scene logs a warning.

## Boot-time and platform calls (PC retail)
`IsToolBuild`/`IsRunningFromMaya` → false; `GetUserSystemLanguage` → `"english"`; `RandomSeed(0)` seeds the engine RNG from `time()`; the idle-slot setters write the preferences' IdleSlotDefaults in place; `TextGetExtents` → two zero `{x, y}` tables (after resolving the agent's pending dialog text); render, telemetry and platform-report calls do nothing the logic sees.
