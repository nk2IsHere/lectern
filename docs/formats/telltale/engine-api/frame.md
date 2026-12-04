# The engine frame, script threads and objects (GameApp.exe)

How S1's engine runs its Lua: the binding conventions, the frame, script threads and waits, the objects and containers Lua sees, the boot and resets, and the boot-time and platform calls.
The Lua VM itself (numbers, stdlib patches, the RNG, `require`) is in [lua-runtime](../lua-runtime.md); the dialog executor is in [dialog-runtime](../dialog-runtime.md); properties are in [properties](properties.md).

## The binary [LOCAL]

- S1's GOG `GameApp.exe` (101 2015-RC 2016.05.17) is a PE32 with TimeDateStamp 0x573b5b3d and SizeOfImage 0xbb3000, preferred base 0x400000.
- Its code (`.text`) runs from 0x401000 to 0xc282cc.
- The oracle's copy has ASLR cleared, so it loads at 0x400000 and the traced addresses are its run-time addresses.

## Binding conventions [EXE]

- Every one of the **1,263** registered names is an ordinary global; scripts wrap and reassign them.
  Camera.lua wraps `CameraPush`, ToolDialog.lua wraps `DlgEvaluateToNode`.
- A binding returns `lua_gettop` after `settop(0)` and its pushes.
- Three bindings return their own arguments instead: `WalkAnimatorUsePrioritiesVer2`, `WalkAnimatorUseCurrentPriorities` and `DlgClearRuntimeState` (no settop).
- Errors go to the silent ScriptError channel: Lua sees nil, `""` or nothing, never an exception.
- Not every binding checks the kind of object it gets: `AgentGetName` given a dialog handle (from `DlgGetCurrentDialog`) crashes the process.
  [ORACLE harness AgentGetName on a dialog handle]
- Agents are object tables with no metatable and an `mProps`; resource handles have a metatable.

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
10. **`NavCam::UpdateAll`** (0x815a70), then **`Mover::UpdateAll(dt)`** (0x7dba80, called at 0x656234: every Mover in the global list 0xdd5980, 0x7daf10 each), then the triggers (0x6d83a0); the **Periodic list** head → tail: newest runtime objects first (subtitles, path movers), then `DlgManager::Update`, then the IdleManager; then **`WalkAnimator::UpdateAll`** (0x6dc1c0).
11. `EnginePostUpdate` (a main-state pcall, once `SetDoPostUpdateScriptCall(true)`); flush #6; render.
- Runtime-created Periodics are prepended to the Periodic list, so the newest runs first; one that returns false leaves the list. [EXE 0x642730]
- `SetDoPostUpdateScriptCall(on)` sets the flag that makes the frame run `EnginePostUpdate`. [EXE 0xe02d51]

### Chore placement before the post-update [EXE 0x656222–0x65623c]

- The agents' nodes hold this frame's chore placement from step 10 on.
  The Movers write the chore-driven nodes (camera blocking, look-at targets, characters) before the triggers, the dialogs, the WalkAnimators and `EnginePostUpdate`.
- So CameraCutDetector.lua's `CutDetector_DetectionCallback` (on `Callback_OnPostUpdate`) compares this frame's camera position with last frame's.
  It fires the light composer's `UpdateRig` in the very frame of a cut within one camera agent, such as a re-keyed `cam_cutsceneChore`, which holds no RenderDelay.

### Skeleton poses are mixed lazily, after the Movers [EXE 0x6939c0, 0x693970]

- A SkeletonInstance computes its pose (0x692470 → 0x68e030, the SkeletonPose mixer with the look-at values) once per frame, at its first use, guarded by the frame counter `[0xdd3ce8]` at +0x50.
- The frame's AnimationManager pass at step 9 doesn't do it: 0x960530 is called with −2, and bit 0 gates the skeleton update at 0x9605ef.
- The callers are the render objects' submit (0x6aa970 → 0x6ab854, 0x6a0280, 0x6a891c), the AnimationManager with bit 0, and two forced per-agent updates that also run that agent's Mover (0x811965/0x8119db, 0x81490d/0x81493d).
- A walking character's Footsteps2 periodic reads its foot nodes first.
- Either way the pose comes after `Mover::UpdateAll`, so a look-at aims at its target and at the camera where this frame's Movers put them.
- A chore killed between the two passes leaves no values behind: Lua can kill a chore at the script step, after the AnimationManager mixed its values and before the poses.
  Ep107 BadlandsTownExcavated: `MobGroupTownCenterSpeedPotion` shows Spider01, `ControllerKill` hides it the next frame, and it stays hidden.
  [ORACLE ep107 BadlandsTownExcavated MobGroupTownCenterSpeedPotion kill]

### The frame dt [EXE 0x5ab110, 0x74eb00]

- `GetFrameTime` is the frame's dt; `GetTotalTime` is the float32 sum of the dts, never reset.
- The binding (0x74eb00) pushes the float at 0xdd3cec, which only the frame tick 0x5ab110 writes.
- That value is the wall time since the previous frame's start (less a debug sleep, 0 in play), 0 for a gap over 5 s, at most 0.1 s, times the engine time scale 0xd892e4.
- The engine time scale is set by the global `SetTimeScale` (0x74fe40); no S1 script calls it, so it is 1.
- The dt is 0 while the platform object 0xdd3cc4's +0x64 test is true.
- A one-frame override (0xd892a4) and a fixed dt (0xdd3d00) exist, but nothing writes them.
- When the fixed dt is above 0 the tick uses it instead of the wall time, also past the window-inactive test that would make the dt 0. [EXE 0x5ab322–0x5ab342, 0x5ab335]
- So a load or any long frame shows in the next frame's dt as it is; the exe hides nothing behind a held frame.

### The main loop and the render thread [EXE 0x443bf0, 0x443c4c–0x443c62, 0x443e04, 0x443e4a, 0x6563c2–0x6563f6, 0x47cc40, 0x47d7de–0x47d807]

- Each turn of the main loop 0x443bf0 runs the frame 0x655f90, then the message pump 0x4438c0 (PeekMessage).
- The frame is cdecl with no arguments and returns its bool in al; 0x4439a0 calls it too. [EXE 0x4439a0]
- The frame returns true while its window exists; **false sets `[0xdd3cbe]` and the loop ends**, and the game quits cleanly.
- Drawing happens on **a separate render thread**, which presents on its own clock, so presents are not one per game frame.
- Under WARP at 1024×768 the render thread presents about 16 times a second, also while the main thread runs no frames.
  [ORACLE harness present rate]
- The device is **D3D9Ex**: 0x47cc40 does `LoadLibrary("d3d9.dll")` + `GetProcAddress("Direct3DCreate9Ex")`, and the imported `Direct3DCreate9` is only the fallback.
- `CreateDeviceEx` gets behaviour flags 0x56.

## Script threads and waits [EXE 0x51d0d0, 0x6f6030]

- **ScriptThreads** are a list in creation order.
- The coroutine the engine is resuming is `[0xdd3d34]`, 0 outside script threads. [EXE 0xdd3d34]
- `ThreadStart(fn, …)` appends one and resumes it at once (nested); it returns a handle table (`{co, ud}` with a shared empty metatable).
- **The walk** takes `next` before each visit, so a thread started during the walk is visited in the same pass unless it was started by the tail.
- A finished thread is unlinked right after its visit.
- **Waits:** `Yield` (next visit), `Sleep(s)` (a float32 timer minus dt), `WaitForNextFrame` (frame number), `WaitForCallbacks` (the flush counter), controller waits (end callbacks), dialog waits (the instance's finished callbacks).
- Outside a ScriptThread, `Yield`/`Sleep` do nothing and the blocking `*AndWait` calls raise "attempt to yield from outside a coroutine".
- **`WaitForCallbacks`** stores the flush counter and is released at the first walk visit after any flush.
  Called in the walk, flush #3 releases it next frame.
- Between the scene processor and the walk the only flushes are each activation's (0x4ee940 ends in 0x42d460); SaveLoadManager and the ScriptManager reach none outside a reset.
  So a `WaitForCallbacks` in an open's code is released this frame only when a later activation in the same pass (an add) flushes, else next frame.
- **A release resumes the thread at once** (nested) unless it is `ThreadSleep`ed.
- **Main-state pcalls** (no thread): agent-setup callbacks, camera-change callbacks, `EnginePostUpdate`, the files run at a reset.
- **New threads**: `DoString`, scene code and Finished hooks, property key callbacks, dialog and subtitle callbacks.
- **`DoString(text)`** compiles the text with the text as chunk name; a compile error gives `FAILED`.
  Otherwise it runs as a thread whose returned (or first yielded) values come back as strings.
- `DoString` runs its argument's strings through the script manager's doString, one per value. [EXE 0x753220]
- A resume goes through 0x512220 and sets the current thread `[0xdd3d34]`, restored after each resume. [EXE 0x512220, 0xdd3d34]
- The handle tables' shared empty metatable is `[0xdaa564]`. [EXE 0xdaa564]
- A thread's visit (0x6f5c40) takes one wait branch, then resumes it in the same visit when nothing blocks. [EXE 0x6f5c40]
- The waits are `Yield` (0x72fa00, no flag), `Sleep` (0x72fbe0), `WaitForNextFrame` (0x72fb30) and `WaitForCallbacks` (0x72fa80); `DoString` is 0x517390. [EXE 0x72fa00, 0x72fbe0, 0x72fb30, 0x72fa80, 0x517390]
- A ScriptThread is 0x38 bytes with vtable 0xc4d4d4. [EXE 0xc4d4d4]
- `DoString` runs the compiled text as a thread at once, and its returned values come back as strings. [EXE 0x753220]

## Objects in Lua [EXE 0x514e90, 0x518af0, 0x5196e0]

- **Engine objects** are cached tables `{__ScriptObject = ud}`.
- Agents have no metatable and carry `mProps`; handles use the PropertySet metatable when the resource is a PropertySet, else the ScriptObject one.
- A dead object loses `__ScriptObject` (and `mProps`); getters then read fallbacks.
- **Symbol** and **Vector3** are userdata.
- Symbol `__eq` hashes strings and numbers (CRC-64 of the lower-cased text), so `sym == "Name"` works in either order (the exe's mixed-type `__eq` patch).
- The engine keeps one Lua table per engine object in a map at `[0xdd5944]`, identity-stable until the object dies. [EXE 0xdd5944]
- `LuaToSymbol` turns a string or number into its Symbol, keeps a Symbol, and gives the empty Symbol for anything else. [EXE 0x515240]
- `LuaToScriptObject` reads a table's `__ScriptObject` with rawget. [EXE 0x514e90]

### Resource handles from Lua values

- **`LuaToHandle<T>`**: a string or number is a resource name, with T's extension set when it has none; a Symbol is a CRC; any handle table is used without a type check.
- An agent table is not a property set.
- Walk boxes resolve the same way: `WalkBoxesDisableTri("adv_farlandsMazeTop", 69)` disables the tri of `adv_farlandsMazeTop.wbox` (ValidatePosition at its centre true → false), and `WalkBoxesEnableAll("adv_farlandsMazeTop")` re-enables it.
  [ORACLE ep104 adv_farlandsMazeTop WalkBoxesDisableTri]
- After the dialog's `SceneSetWalkBoxes("adv_farlandsMaze.scene", "adv_farlandsMazeTop.wbox")` (cs_mazeTopFromVines), Jesse stands at (−1, 13, −0.5) on those boxes and `WalkBoxesPosOnWalkBoxes(pos, 0, PathAgentGetWalkBoxes(Jesse), 1)` gives y 13.0034; with no boxes it gives (0, 0, 0).
  [ORACLE ep104 adv_farlandsMazeTop cs_mazeTopFromVines]
- `LuaToHandle<D3DMesh>` takes a handle table's file, or a name with `.d3dmesh` set when it has no extension. [EXE 0x72a7f0]
- `MeshGetDiffuseTexture(mesh)` returns the first triangle set's slot-0 texture, mTextures[0][set0.mTxIndex[0]] (`[mesh+0xd8]` + 0x40·`[[mesh+0xc8]+4]`), nil for a missing mesh or a negative index; the same layout is read elsewhere. [EXE 0x72b010, 0x73a13c]
- `String_SetExtension(name, ext)` replaces everything after the last '.' with ext (given without a leading '.'), or appends it when there is none. [EXE 0x436370]
- `LuaToHandle<PropertySet>` is 0x6f9a00. [EXE 0x6f9a00]

### Names built with string.format [LOCAL Crafting.lua, ItemPlacement.lua]

- Crafting.lua plays `string.format("skM1_crafting%s.chore", slot)` when an item goes on the table and `skM1_crafting%sRemoval.chore` when it comes off.
- ItemPlacement.lua plays `"skM1_%s%s.chore"` with its agent group (`"ItemPlacement"`, or a dialog's `ItemPlacement_SetAgentGroup("anvilPlacement")`) and the slot number.
- The placement chore re-attaches the slot's cube and keys its absoluteNode back to (0, 0.1, 0) under the slot.
  So it undoes skM1_craftingCreateItem.chore, which leaves every cube at the table's centre.
  [ORACLE harness skM1_craftingCreateItem]

### Typed values

- Engine → Lua goes by the value's type: ints and floats → numbers, LanguageResProxy → its text, containers → a new table over the value in place, an embedded PropertySet → its set's handle, ScriptEnum → its string, handles → their tables, anything else → a generic table.
- Lua → engine converts to the key's existing type (atoi/atof for strings, `true 1 True TRUE t T` for bools); a failure writes nothing.
- A String key keeps a Lua string's bytes and gives them back unchanged: in Minecraft2.exe a key made with `PropertyCreate(…, "String", "A’B")` (’ as UTF-8 E2 80 99) reads back those five bytes through `PropertyGet`, `AgentSetProperty`/`AgentGetProperty` and `mProps`, and `"\233x"`, not UTF-8, reads back E9 78. [ORACLE2 debug menu: `research/2026-11-21/ep203b/strprobe.txt`]
  The shipped scripts write only ASCII or UTF-8 text from the game's data into String keys (no script holds a non-ASCII literal), and read some back: DialogChoices.lua's crowd-play choice texts, KeyboardInput.lua's typed name, MenuCloudSync.lua's popup message, ClickText.lua's link text.
- An enum key (EnumBase, read as its number) takes a number as its value: `PropertySet(GetPreferences(), "Render - HBAO Platform Preset", 7)` on the prefs' EnumHBAOPreset key (inherited at 0, the prefs' "HBAO Resolution" still 1) switches the next frames' AO to preset 7's, then 3 turns it off and 5 brings it back, as S2's Options menu toggles write them. [ORACLE2 ep201 Beacon Town Outskirts: `data/evidence/leafao/oracle3`]
- A ScriptEnum key takes any Lua string as its value, one its enum lists or not: BeaconTown's "Scene - Blending Type", made by BlendCamera.lua with `PropertyCreate(…, "ScriptEnum:BlendTypes", "Ease In and Out")`, reads back "Ease In and Out", and a key so made takes "Linear" and "Nonsense" from `PropertySet`. [ORACLE2 ep201 Beacon Town - Freewalk: `research/2026-11-10/navcam/scriptenum.txt`]
- A PropertySet handle copied into a typed value carries the set's own keys and its resource parents. [EXE 0x519e18]
- `LuaToVector2` reads a Vector's x and y, or a table's `x` and `y` fields (a string field as its number), else (0, 0). [EXE 0x517fd0]
- `LuaToTypedValue`'s HOI case takes a handle table whose object has the key's type and stores a copy of that object. [EXE 0x519e18]

### AnimOrChore [EXE 0x518af0, 0x519136–0x519295, 0x6e1d00, 0x6e1ad0, 0x521f90]

- To Lua (branch 0x519136–0x519295): the handle table of `mhChore` (+0x4) when its object loads, else of `mhAnim` (+0x0) when it loads, else nil, so an empty value is nil.
- It is never a generic table: Widget.lua plays `"Widget - Chore Show"` (an AnimOrChore) through `ChorePlay`/`ChoreGetAgents`. [LOCAL Widget.lua, UI_ListButton.lua]
- The pause menu's list buttons (`ui_listButton_show.chore` on the clone's `_button`/`_label`) are un-hidden only by that chore. [LOCAL Widget.lua, UI_ListButton.lua]
- From a Lua string: the type's FromString (op 0xa = 0x6e1d00 → 0x6e1ad0, installed by the type's init 0x521f90) clears both handles, then the name's extension type picks the slot (Chore → mhChore +0x4, Animation → mhAnim +0x0).
  Any other name leaves the value empty, still a success.
- Chase.lua (`Walk Animation - Idle` = `skM1_idle_jesseRunningLeft.chore`) and CombatCreeperAI (`skM0_idle_creeperStandA.anm`) depend on it. [LOCAL Chase.lua, CombatCreeperAI.lua]

### Pause menu visibility [LOCAL Menu.lua, Clone.lua, UI_Legend.lua, Input.lua]

- Each list button's clone root (`ui_menuPause_resume`, …) and its `_new` child stay hidden: Clone and Menu_Insert hide them, `ListButton:Show` doesn't un-hide, and the menu's HideJustThisWidget skips agents whose `.widget` is another widget.
- Only `_button`/`_label` show.
- The legend is `joystickOnly`: with the cursor input mode (PC keyboard and mouse: `Input_OnKeyboardEvent` → `SetInputMode(true)`) it is suppressed and stays hidden.

## Containers [EXE 0x51ab80, 0x51a6f0, 0x51aa40]

- A container value (DCArray, List, Set, Map) pushes as a **new table on every read** over the value in place.
  Its ContainerMetaTable has `__index`, a `__newindex` that silently stores nothing, and `__tostring` → `"T3 Object"` (quotes included).
- There is no `__len`, `__eq` or `__pairs`: `#c` is 0 and two reads are never equal.
- **`c[k]`** looks up the names `size`, `insert`, `iterator` first.
  Then a non-empty string on a Map is an exact, case-sensitive key lookup (nil on a miss).
  Anything else is a **0-based position** `trunc(tonumber(k) or 0)`, so `c.foo` and `c[true]` are element 0, and a Map's `m[0]` is the first value in key order.
- **`c:insert(v)`** appends (DCArray, List) or inserts in order dropping duplicates (Set); **`m:insert(k[, v])`** sets the key (no value: the default element).
  It returns the element at the old size's position if the size grew, else nil; it fires no property callbacks.
- **`c:iterator()`** returns a closure yielding the element (or the key and value for a Map) in order, advancing before it returns.
  Arrays and Sets re-read their size each step, a List that has passed its end stays ended, and a Map follows its current entry.
- The globals `ContainerGetElement` etc. are 0-based too; a Map also looks up by key.
- `ContainerRemoveElement(c, k [, set])` marks the owning set modified (+0x4 |= 0x100) unless it has 0x200; a string key on a keyed container is an exact, case-sensitive key (a miss removes nothing), anything else a 0-based position. [EXE 0x6f93d0]
- `RemoveElement(i)` (vtable +0x48): a DCArray shifts down from i and drops its last element (i ≥ size − 1 drops the last, i < 0 acts as 0); a List erases the i-th node (the first for i < 0, nothing for i ≥ size); a Set or Map erases the i-th entry, nothing out of range. [EXE 0x40b520, 0x7644d0, 0x5d70c0, 0xa00010]
- The `Container*` globals for the element count, an element, an insert and a clear are bound at 0x6f8860, 0x6f8980, 0x6f9390 and 0x6f97d0. [EXE 0x6f8860, 0x6f8980, 0x6f9390, 0x6f97d0]
- `ContainerGetElementName(c, i)` names an array's element "%d" of the index, with no bounds check; a Map's is the i-th key, the first for i ≤ 0 and "" out of range. [EXE 0x6f8c90]
- Set elements and Map keys of type String are ordered by `less<String>`: byte-wise, then by length. [EXE 0x9c5850]
- `c:insert` (0x51a6f0) inserts through the container's own insert (0x6f8f80); `c:iterator()`'s closure steps at 0x51a860. [EXE 0x51a6f0, 0x6f8f80, 0x51aa40, 0x51a860]

## Boot and resets [EXE 0x407e90, 0x51bfd0, 0x55e260]

- **Process start:** a prefs set (`ttcache:prefs.prop`, what `GetPreferences` returns) over `project.prop` and its `project_*.prop` parents. [INF]
- The resource descriptions run and every constant set is enabled (DebugMenu included, so the Lua `IsDebugBuild()` is true in the GOG build).
- `ScriptManager_Init(0, 1)` runs `_engine.lua`; then `_project.lua` runs **once per process**.
- The main state's `lua_State*` is `[0xdf5598]` (0x5119d0 returns it); `ScriptManager_Init` (0x51bfd0) replaces it at every reset. [EXE 0xdf5598, 0x5119d0, 0x51bfd0]
- The first `LoadScript` is the hard-coded `_boot.lua`.
- **Every reset** (`LoadScript`, `ResetGame`) runs `ScriptManager_Init(1, 1)`: shutdown, a new state with five init chunks (`_ttbCollectGlobals`, `ttSetErrorOnGlobalCreation`, `ttDoSystemFile`, `math.log10`, …), the globals `loaded` and `sceneOpenedFromTool`, pref "Engine Script" (`_engine.lua`), pref "LUA System File" through `ttDoSystemFile` (`_system.lua`), then `RunScriptFile(script)`.
- `RunScriptFile` appends a global `OnSetupAgent` to the agent-setup callbacks.
- **`ResetGame(script, sets)`** is a request (last wins), processed later in the frame.
  It stops dialogs, removes scenes, shuts Lua down, clears the runtime property sets, kills every controller, disables the enabled bootable sets that weren't requested and enables the requested ones.
  The script then runs in the same frame with `loaded` false.
- **Logic** (agents' runtime property sets) survives `LoadScript` and is cleared by `ResetGame`.
- **Episode 1 from the menu:** `SubProject_Switch("Minecraft101", "TheEnd")` → `ResetGame("TheEnd.lua", {"Minecraft101","UI","Menu"})`.
  TheEnd's dialog ends in `Game_EndScene("ForestTreehouse")` → `LoadScript("ForestTreehouse.lua")`.
- Jesse's voice set comes from the save slot's `Player Choice` (4 = male).
- `ResetGame` (bound at 0x718290) files its request with the SaveLoadManager (0x55ba10), sharing it with `LoadGame`. [EXE 0x718290, 0x55ba10]
- `GameEngine::Initialize` runs `ScriptManager_Init(0, 1)` and then `_project.lua`. [EXE 0x40817c, 0x4081f5]
- SaveLoadManager::Update's teardown common to ResetGame and LoadGame (dialogs stopped with their runtime state reset, scenes removed, Lua shut down, runtime property sets cleared, every controller killed) is 0x55e2f2–0x55e354. [EXE 0x55e2f2–0x55e354]
- The set switch disables A, the enabled bootable sets not requested, then enables C, the requested sets not enabled, each in its std::set's address order. [EXE 0x55e382–0x55e5c1, 0x55e090]
- `ScriptManager_Init` loads and pcalls its five init chunks with `luaL_loadstring` at 0x51c9af–0x51ca0f; the chunks are engine text, typos included (`ttAgttemptToWriteReadOnlyTable`, "Attemp to write read only value"). [EXE 0x51c9af–0x51ca0f]
- `RunScriptFile` runs the script on the main state as a pcall, then appends a global `OnSetupAgent` and runs `ttSetErrorOnGlobalCreation()`. [EXE 0x514810]

### Resource sets

- **Resource sets** carry flags (enabled, dynamic, bootable, sticky) and a priority.
- `ResourceSetEnabled` of an unknown set is false, with no script error: it only writes the set's name to the console with no channel. [EXE 0x7415b0, 0x74161a]
  The menus ask for `CrowdPlay`, which S1 doesn't have.
- `ResourceSetIsSticky`, `ResourceSetIsBootable` and `ResourceSetIsDynamic` of an unknown set return nothing.
- `ResourceSetResourceExists` with an unknown set is **true**.
- `ResourceSetDisable` returns a boolean (nil for an unknown set).

### ResourceGetName [EXE 0x744440, 0x516bd0, 0x40de10]

- `ResourceGetName(handle)` (0x744440) takes the handle from argument 1 (0x516bd0) and loads its object when it isn't loaded yet but has a name (0x40de10; nil when that fails).
- It pushes the name its location gives (vtable +0x44): any resource type, not just scenes, props, chores and dialogs.
- Mouth.lua builds its keys as `"Mesh " .. FileStripExtension(ResourceGetName(<Skeleton File>)) .. "_mouth%s - Visible"`. [LOCAL Mouth.lua]
  With a nil name (`FileStripExtension(nil)` is `""`) it finds no `Mesh _mouthAA - Visible` key and registers no Speaker - Mouth Shape callback.
- Other users: BlockBuilding.lua and MeshRandomizer.lua (`D3D Mesh List` names), Crafting.lua (a mesh's diffuse texture), ChoreUtilities.lua (`.anm`/`.chore` tests). [LOCAL]

### PC retail answers

- `IsEnginePC` is true and every other `IsEngine*` false; `PlatformIsUserSignedIn` is true.
- Offline, Minecraft2.exe's `IsUserSignedIn` and `PlatformIsUserSignedIn` are true, `IsTTUser` false (no Telltale account), `IsPlatformWin10` and `IsPlatformXboxOne` false; so the main menu's save-file widget plays `ui_saveFileWidget_showNotLoggedIn` ("Not Signed in", shown 2–6 s after the menu opens). `IsUserSignedIn` is read only by two `ui_menu` cases behind `IsPlatformXboxOne()`, in a conditional no node leads to. [ORACLE2 boot menu, Minecraft204]
- `PlatformIsUserSpaceAvailable` is true: vfunc +0x18, 0x894280 `mov al, 1`; the main menu's Save Files button asks. [EXE 0x719690]
- `PlatformIsConnectedToInternet` is whether `gethostbyname("www.google.com")` resolves after `WSAStartup(0x101)` (vfunc +4, 0x5a6100). [EXE 0x719800]
  It is true in the harness, so Menu_EndEpisode shows the stats cube there; the port answers offline on purpose, see [Q-ui-stats-offline](../../../quirks/Q-ui-stats-offline.md).
  [ORACLE harness PlatformIsConnectedToInternet]
- `PlatformIsAgeRestricted`, `PlatformIsSystemUpdateRequired` and `PlatformIsTitleUpdateRequired` are false; the main menu asks. [EXE 0x719710, 0x719880, 0x719840]
  Each does `settop(0)`, then calls Platform_PC `[0xdd3cc4]` vfunc +0x4c, +0xc and +0xc, all 0xa05c40 `xor al, al`, pushed as one boolean.
- `FileGetHomeDirectory` is `""`.
- GameApp.exe answers eight names as Minecraft2.exe does ([s2/bindings](../../s2/bindings.md)): `FileExists` is true for a file the resource system has (`adv_forestTreehouse.scene`, `ForestTreehouse.lua`) and false for a missing one and for a path (`C:/x.txt`); `FileGetExtension("a.b.lua")` is `lua` and `""` without a dot; `GameMode` returns its arguments; `IsUserSignedIn` is true; `NetworkAPICloudCheckLocalSize` is 0; `ResourceSetGetAll()` lists every set (275 with Ep101 mounted), with a name none, with the bootable flag 11; `SceneGetAgentSceneProps` gives a live agent's scene set and nil for an agent the scene lacks; `AgentIsAncestor(nil, nil)` is nil and an agent is not its own ancestor. S1's scripts call `FileExists` in Combat.lua (`health.prop`, a parent `combatEnemy.prop` already has), the light composer's editor tools and the DLC, patch and account managers with home-directory paths. [ORACLE ep101 adv_forestTreehouse, `$MCSM_DATA/evidence/oneengine/oracle/b5-answers.json`]
- `IsRunningGog` and `IsRunningSteam` are both true. [EXE 0x74e600, 0x74e5c0, 0x834e3c]
  IsRunningGog reads the Galaxy flag `[0xe10a71]` (0x74e600); IsRunningSteam reads that flag or the Steam one `[0xe06a30]` (0x74e5c0).
  The Galaxy flag is set when `LoadLibrary("Galaxy.dll")` succeeds (0x834e3c), and the GOG install ships Galaxy.dll.
  [ORACLE harness IsRunningGog IsRunningSteam]
- So IsPlatformTTG (Utilities.lua) is false, the main menu shows TTG Account and no store button, and DLCStatus_Refresh takes its Steam branch (Episodes 2–5 purchased, 6–8 available). [LOCAL Utilities.lua]
- `PlatformIsDiscBootGame` is false (vfunc +0x148, 0xa05c40). [EXE 0x719ec0]
- `PlatformIsConnectedToLicenseServer` (0x71a530) answers like the internet check.
- `InputSupportsTouch` is false.

### The title's content step [LOCAL bootTitle.lua]

- bootTitle.lua's PressStart runs `ConnectedContentManager_Update()` and `LocalContentManager_Update()` before `SubProject_Switch("Menu", "Menu_Main.lua")`.
- Offline, `ConnectedContentManager_Update()` runs DLCStatus_Refresh, sets each DLC's Installed to ResourceSetExists of its Install Name, and calls SavePrefs.
- So the menus find Episodes 2–8 installed; without that step every episode but the first reads as not installed, and Episode Select shows "Coming Soon".

## Boot-time and platform calls (PC retail)

- `IsToolBuild` and `IsRunningFromMaya` return false; `GetUserSystemLanguage` returns `"english"`.
- `RandomSeed(0)` seeds the engine RNG from `time()`: 0x74e880 takes the low 32 bits of the truncated number, and 0 there means `time(NULL)`, so the exe never seeds the all-zero state; see [lua-runtime](../lua-runtime.md) "Random numbers". [EXE 0x74e880]
  [ORACLE harness RandomSeed(0)]
- The idle-slot setters write the preferences' IdleSlotDefaults in place.
- `TextGetExtents` (0x732f00 → 0x6d2670) returns `{x, y}`, the min and max of the laid-out text box R+0xc4..0xd0, after resolving the agent's pending dialog text. [EXE 0x732f00, 0x6d2670]
  With Text Background the box is grown to Min Width/Height and extruded; it is scaled by Non-Proportional · Text Scale, and divided by Pixels Per World Unit for WorldXYZ.
  Without a text object it returns zeros; Notification.lua widens its background chore by right.x / 1000 + 0.025.
- `TextGetNumLines(agent [, text])` (0x732af0) returns the Text2 object's laid-out lines summed over its pages (0x6d1f80 → 0x6d4c00: 24-byte pages at +0x78, each with 36-byte line records). [EXE 0x732af0, 0x6d1f80, 0x6d4c00, 0x6d2bb0, 0x6d5680]
  With [text] it lays that text out in the object's place (0x6d2bb0 → 0x6d5680); without a text object it returns 0.
  Credits.lua scrolls the closing credits by it.
- Render, telemetry and platform-report calls do nothing the logic sees.
