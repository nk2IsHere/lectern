# Saves, bundles, script helpers and event logs

The render-skip counter, the script helpers around resources, symbols and animations, how the exe saves and loads a game, and the event logs that carry choices across episodes.

## The render-skip counter [EXE 0x65607c–0x65608f, 0x5ab110]

- `RenderIsRendering` is false while the counter is > 0, and scripts spin on it.
- `RenderDelay(n)` raises it by n, `CameraActivate` by 1, a camera-layer removal by 1, LoadGame to 3 and a resume to 4.
- One count is consumed per frame with dt > 0.
- The counter counts frames, and the exe's main loop has no frame cap: the frame tick 0x5ab110 sleeps only up to the float at `[0xdd3d04]` when `[0xe02de0]` is set.
  So a hold lasts n frames of whatever rate the game runs at.
- `[0xdd3d04]` is 0 in the running game.
  [ORACLE harness]
- The holds were made for 60 frames a second.
  Ep105 `env_jungleFortressNight_amb_killZombieOlivia_1`'s master cut leaves no cut contributing over master 14.738–14.820: cut 0's contribution steps to 0 at 14.738 and cut 1's to 1 at 14.820.
  For those 82 ms its transient `Runtime: Visible` keys and the scene's `Active Camera` revert to the base, and the camera falls back to `cam_cutsceneChore` at a stale pose.
- At 1/60 s frames the exe never draws a gap frame of that cut, in both phases (4 and 5 gap frames).
  [ORACLE ep105 env_jungleFortressNight_amb_killZombieOlivia_1]
- On the switch, CameraCutDetector.lua calls `RenderDelay(4)`; then its CacheCamera thread (which spins on `RenderIsRendering`) completes, and the light composer's cut adds one more frame.
  [ORACLE ep105 env_jungleFortressNight_amb_killZombieOlivia_1]
- The switch back adds `RenderDelay(4)` again when the cache had completed, else CameraLens.lua's 1 + 1.
  [ORACLE ep105 env_jungleFortressNight_amb_killZombieOlivia_1]
- A script that reads `RenderIsRendering()` after the frame's own skip has consumed the counter sees true.
- `RenderDelay(n)` raises the render-skip counter to at least n frames, and `RenderIsRendering` is false while the counter holds the frame's draw. [EXE 0x72d630, 0x72cd90]
- The counter is the global `[0xdd3d80]`; the frame's render step skips the draw while it is > 0. [EXE 0xdd3d80, 0x655a90]

## Script helpers

- `SetSaveFinishedCallback(code)` stores a code string; `SaveLoadPostSave` at depth 0 runs it synchronously through DoString and keeps it.
- `SaveGameToBundle` returns a boolean (see "Save and load").
- `BundleCreateResource` is find-or-create.
- `Create(name)` (0x747030) returns true when it made the resource. [EXE 0x747030]
  For an existing or unnamed resource it returns false quietly: it sets the console channel to "ScriptError", prints nothing and raises nothing. [EXE 0x747221, 0x74757b]
  Every menu open re-creates `connectedcontent.prop`, `user.prop`, `ratings.prop` and others this way.
- `ActorToAgent(actor)` maps a landb speaker prefix to an agent name through the project's agent map (pref "Agent Map", `_agents.amap`), case-insensitively; no match gives `""`.
  `SubtitleGetAgentName` goes through it.
- `CRCToSymbol(s)` parses a decimal, clamped to 2⁶⁴ − 1.
- `SymbolStringCompare` compares case-insensitively.
- `TypeName` names engine objects (`Agent`, `PlaybackController`, …).
- `DlgGetNodeName` is always `"?anonymous?"`.
- `ChoreGetLength` of an unknown chore is 0; `ChoreSetLength` mutates the shared chore.
- `SetSaveFinishedCallback`'s code string and the PreSave/PostSave depth are engine globals. [EXE 0xd98e54]
- `ActorToAgent` takes the first agent-map entry whose actor matches case-insensitively. [EXE 0x7c8d20]

## PlayAnimation [EXE 0x77a8c0, 0x61f790, 0x95fae0, 0x5fc2d0]

- `PlayAnimation(agent, anim [, prio = 0 [, loop [, b5]]])` plays the animation on a new controller of its length (fresh, no scene binding) and returns its table.
  It returns nil for a missing agent or animation.
- Scripts cache the result (QuickTimeEvent_UI), so a missing animation is retried every frame.
- The controller goes into the agent's own AnimationManager (0x61f790 on agent+0x50), linked with the Mover (0x95fae0 with flags −1).
  The loop argument sets flag 0x40 and b5 sets flag 0x8000000; then it plays (0x5fc2d0).
  This is the same path as an animation-valued base layer, so the clip poses the agent.
- The controller dies with its agent: `ui_action_arrowCurved.anm` played on `ui_action_arrowLeft` and paused at 0 is the arrow's one controller, and after the switch to Forest Chasm closes `ui_action.scene` and adds it again, the new `ui_action_arrowLeft` has none. [ORACLE ep104 Soren Valley → Forest Chasm, `data/evidence/corpusdbg/exe-arrow-dies`]
- `PlayAnimation("Maya", "skM1_action_mayaLaunchesFireworks.anm", 20000)`, paused and set to 0, 1, 2 and 3 s, moves AgentGetWorldPos of her `root`, `pelvis` and `spine1` along the clip.
  [ORACLE ep104 SorenCourtyard104Destroyed]
- There Maya stands off screen (the clip's identity `absoluteNode` puts her at the origin), and her joints above `spine1` read as the rest pose, so the exe seems to update an unseen skeleton only in part. [INF]
  [ORACLE ep104 SorenCourtyard104Destroyed]

### Animations on agents the Lua picks [LOCAL]

- QuickTimeEvent_UI creates `<name>_arrow` from `ui_action_arrowCurved.prop` (the 2-joint `ui_action_arrowCurved.skl`).
  It plays `ui_action_arrowCurved.anm` on it with PlayAnimation and `ui_action_arrowCurvedShow` with `ChorePlay(chore, 100, "default", agent)`.
- Menu_Stats plays `ui_cubeStat_barPercentage` onto the stat bars by name.
- No scene holds these agents, so no chore binds those clips to a skeleton.
- `ui_action_arrowCurved.anm` keys 13 bones, of which only the arrow's root is a joint of the arrow skeleton; no skeleton in Ep101/102 has the other 12.
  Its Transform keys name that root.
  The data works only if values bind to the agent's joints by name and the rest are skipped.
- The animations go with these skeletons: `ui_action_arrowCurved` and `ui_action_arrowMoveForward` → `ui_action_arrowCurved.skl`, `ui_cubeStat_barPercentage` → `ui_cubeStat_bar.skl`.
- The QTE arrow slides forward during the Show chore.

## Save and load [EXE 0x55c660, 0x55bd20, 0x55b800, 0x55e260, 0x55c170]

### What a save holds

- A save is a bundle in the user store holding `default.save` (found or created by `SaveGameToBundle` → SaveGame 0x55c660) plus a copy of each saved runtime property set under its own name, `"<agent>:<scene>" Runtime Properties`.
  SaveLoad.lua reads `logic_saveload`'s set back from the latest save.
- `default.save` holds four parts:
  - the current script (+0x0): the last file `RunScriptFile` ran to the end (`[0xd89518]`, written at 0x5149aa); `ScriptManagerGetCurrentScriptName` reads it, pushed over its arguments;
  - the moved agents' locations (+0x1c, 0x38-byte records);
  - the saved runtime sets (+0x30, the job 0x55bd20 over every runtime-created set);
  - the enabled bootable resource sets except "Writeback Cache" (+0x44).
- A moved agent is one with an AgentInfo, not "Scene: Transient", not in a scene whose scene agent has "Exclude From Save Games", and whose node's local transform differs from its Location Info's (|Δq| > 0.001 per component, or |Δp|² ≥ 1e−12).
  "Exclude From Save Games" is Scene +0x94 bit 0, taken from the scene agent's props, which `ui_scene.prop` sets. [INF]
- A location record is the name, the local translation and rotation, and the agent (and non-root node) the runtime Location Info attaches to, if live.
- Agents of excluded scenes and transient agents mark their runtime set unsaveable (PropertySet +0x4 bit 9); a moved agent clears the mark.
- A runtime set is saved when it is saveable, has own keys, and is not a single key with "Runtime: Visible" equal to "Scene: Start Visibility".
- The runtime sets include the dialogs' `all_dlg_state.prop` (see [dialog-runtime](../dialog-runtime.md)), so a load restores sequence states, execution counts and died flags.
- The scene member "Exclude From Save Games" (Scene +0x94 bit 0) is registered under that name at 0x4a012b. [EXE 0x4a012b]
- SaveGame leaves the "Writeback Cache" set out of the saved resource sets at 0x55c8c0. [EXE 0x55c8c0]
- SaveGame walks the agents at 0x55ca5c–0x55d751; an agent whose scene-file Location Info is local but whose runtime Location Info now attaches elsewhere is saved with the runtime Location Info's transform (0x55d5f5–0x55d70a). [EXE 0x55ca5c–0x55d751, 0x55d5f5–0x55d70a]

### Saving

- `SaveGameToBundle(bundle)` is a save of its own (PreSave inline … PostSave 0x55bb40); it returns true, or false without a bundle. [EXE 0x55bb40]
- `Save(bundle)` writes the file.

### Loading

- `LoadGame(bundle)` (0x718a90 → 0x55b800) raises the render-skip counter to 3 and sets the SaveLoadManager request that `ResetGame` also uses (last wins); it returns nothing. [EXE 0x718a90]
- The request is handled at frame step 10 (0x55e260).
- A bundle that won't load drops the request and nothing else happens.
- Otherwise the ResetGame teardown runs (dialogs, scenes, Lua, runtime sets cleared, controllers killed), then `default.save` is read.
- With no `default.save`, every enabled bootable set is disabled and no script runs. [EXE 0x55e89d]
- With a `default.save`:
  - the saved sets that exist become the requested sets of the usual diff ("Load Game PatchSet");
  - the location records replace the pending ones;
  - each saved runtime set still in the bundle replaces its live set's keys;
  - the saved script is pending with `loaded` true. [EXE 0x55f1c1]
- The scripts detect the reload themselves: Game.lua's `mbLoadedGame` is "Script - Current" (restored logic) equal to the running script, and `Game_StartScene` then runs `SaveLoad_RestoreCheckpoint()` (the checkpoint dialog node).
- Agent setup applies the records before its flush (0x4eed25 → 0x55c170): each pending record whose agent lives (last first) is written as the agent's runtime "Scene: Location Info" and dropped; the flush's Location Info callback moves the node. [EXE 0x4eed25]
- The record stays in R when the scene closes, and chore movers that move the agent later leave R as it is, so the agent comes back at the record's place each time its scene opens again (Ep102's courtyard bridge after a Continue, [Q-ep102-bridge-after-continue](../../../quirks/Q-ep102-bridge-after-continue.md)). [EXE 0x4eed25, 0x497100] [ORACLE ep102 Ellie Courtyard checkpoint load]
- Agent init keeps a kept "Runtime: Visible": 0x4ec500 writes Start Visibility into the runtime set only when the key is missing (0x4ec54c), so loaded and revisited agents keep their visibility. [EXE 0x4ec500, 0x4ec54c]
- `NewGame(script)` = `ResetGame(script, the enabled bootable sets)`.
- The load's restore of the location records and the saved runtime sets (each replacing its live set's own keys through the meta copy) is at 0x55ee1e–0x55f1b8. [EXE 0x55ee1e–0x55f1b8]
- `NewGame` is bound at 0x718b60. [EXE 0x718b60]
- The drop of a request whose bundle won't load is at 0x55e29a; the load path starts at 0x55e815. [EXE 0x55e29a, 0x55e815]
- "Load Game PatchSet" takes the saved resource sets that exist. [EXE 0x55ec50]

### User-store calls

- `BundleGetResources(bundle [, type])` returns a table of the resources' Symbols, in Symbol order; empty without the bundle.
- `BundleRemoveResource` returns a boolean.
- `ResourceCopy(src, dstAddress)` returns a boolean.
- `ResourceDelete` returns a boolean; a missing resource is a ScriptError and false.
- `Unload` returns nothing.
- `ResourceGetNames(mask)` returns every location's matching names.
- `ResourceLocationGetNames("<User>", mask)` includes the store's bundles and logs.
- `SymbolToString` is always `""` in the retail build: 0x750100 pushes an empty string. [EXE 0x750100]
- `SymbolToCRC` is the unsigned decimal CRC64.
- `error` doesn't raise in the exe (0x511770), so only runtime errors stop a script before it becomes current. [EXE 0x511770]
- A `.bundle` argument (0x7171e0) is a handle's file or a name, with the extension added when missing. [EXE 0x7171e0]
- `SaveGameToBundle` is bound at 0x718960. [EXE 0x718960]
- `BundleGetResources` is at 0x717b50 (the Symbols come from a std::set) and `BundleRemoveResource` at 0x7178e0. [EXE 0x717b50, 0x7178e0]
- `ResourceCopy` is at 0x745570, `ResourceDelete` at 0x743ff0 and `Unload` at 0x743dc0. [EXE 0x745570, 0x743ff0, 0x743dc0]
- `ResourceGetNames` (0x746720) collects the names in a std::set, so they come back in byte order. [EXE 0x746720]
- `SymbolToCRC` is at 0x750180. [EXE 0x750180]
- `ScriptManagerGetCurrentScriptName` is at 0x74ffb0. [EXE 0x74ffb0]

## Event logs [EXE 0x5ecac0, 0x5ecb90, 0x5ec970, 0x831530, 0x775860, 0x777620, 0x777f00, 0x7788b0, 0x7cecdd]

The engine's `EventLogger` (`[0xe00610]`) takes events and hands each to every named log.
A log keeps what its tags name in its event store (`.estore`, see [archives](../archives.md) "Event stores").
Ep102's Lua reads Ep101's choices this way.

### Events

- An event is opened (`BeginEvent` 0x5ecac0), given data (`AddData` 0x5ecde0: key Symbol → values), and ended (`EndEvent` 0x5ecb90).
- Open events form a stack: an event opened inside another has it as parent.
- At the end, an event with data gets `"EventFrame"` = an int, is numbered and goes to each log in turn (vtable+8, 0x831530).
- Numbering (0x5ec970) numbers the open parent first, so a parent's id is lower than its children's even though it ends after them.

### Logs

- A log (0x831530) keeps an event when one of the event's keys is in the log's tags (0x6e2700), and stores only the keys in its tags (0x624260). [EXE 0x6e2700, 0x624260]
- "Time" and "EventFrame" are dropped by the save slot's log.
- Ids rise with gaps in the stored data: the shipped logs skip ids where an untagged event, such as a button press, passed.
- The id mapping (0x623140) is not traced further. [INF]

### Lua calls

- `CreateEventLogEvent(tag, value[, bTime])` (0x775860) makes one event with key = the tag's Symbol and returns no results.
  A number, or a string that converts to one (`lua_isnumber`), is stored as a double (`"1"` → 1.0: `Menu_EndEpisode`'s "End Episode" is a number); anything else is `LuaToSymbol` of it (strings by their text).
  A true third argument adds `"Time"` (`[0xdd3cf8]`).
- `EventLogCreate(name, tags, resource, pageSize)` (0x777620) makes a log over the store at `resource`; EventLog.lua creates `logical:<User>/_<slot>_id.estore` first.
- `EventLogActive(name)`, `EventLogRemove(name)` (the store stays) and `EventLogAddTags(name, tags, uploadTags)` manage logs.
- `QueryEventLog(store, {{tag=, data=}, …})` (0x777f00) puts the queries into a std::map, sorted, one per (tag, data); a `data` is a double when `lua_isnumber`, else its Symbol.
- In Minecraft2.exe a store named without its extension is its `.estore`: `QueryEventLog("_<slot>_id", …)` answers the slot's events, as S2's SaveFileImporter.lua and Menu_Stats.lua ask it. [ORACLE2 ep201 Order Hall Treasure Room]
  Then for each event of the store in order, for each query whose tag the event holds, each value equal to the data (or every value when the query has none) gives `{id = <id>, tag = "%llu" of the tag's CRC, data = <value>}`.
  Equality (0x932370) means the same kind and value. [EXE 0x932370]
  A Symbol value is pushed as a Symbol, numbers as numbers.
  The result is always a table, empty when the store doesn't exist.
  The map's order is not traced. [INF]
- ChoiceStats.lua compares `v.data` with `"{" .. id .. "}"`, which works through the Symbol `__eq` patch.
- `DeleteAllEventsAfterEvent(store, tag, value[, inclusive])` (0x7788b0): the first event in store order holding `value` under `tag` gives the id, else 0xffffffff; events from that id (inclusive) or from the next one are deleted (0x622d40). [EXE 0x622d40]
  So a non-inclusive cut whose event isn't there deletes the whole log (0xffffffff + 1 wraps to 0).
  `SaveLoad_Load` cuts at the save's serial.
- `ForceEventLogFlushPage` writes a page to disk.
- The session and upload logs (`CreateSessionEventLog`, `GetSessionEventLogName`, `ProcessLogsForUpload`) hold nothing the game reads.
- The session id (`[0xdd3ce0]`) is `_time64(NULL)`, taken once at engine init. [EXE 0x407ec3–0x407ee0]
- `GetSessionEventLogName(name)` returns name .. "_" .. the session id in base 10. [EXE 0x776630, 0x4fb4f0]
- `ProcessLogsForUpload(b)` returns true only when an enabled manager with the upload service up queued a log. [EXE 0x775a00, 0x57b940]
- `CreateEventLogEvent` converts its value to a double or a Symbol at 0x7782c7. [EXE 0x7782c7]
- `EventLogActive` is at 0x775cf0, `EventLogRemove` at 0x775eb0 and `EventLogAddTags` at 0x776950. [EXE 0x775cf0, 0x775eb0, 0x776950]
- `ForceEventLogFlushPage(name)` (0x776250) writes the named log's open page to disk. [EXE 0x776250]
- The comparator of `QueryEventLog`'s query map is at 0x7791b0; its order is not traced. [EXE 0x7791b0] [INF]

### Executing Dialog Node [EXE 0x7cecdd–0x7ced6e, 0x7ceb50]

- In the dialog instance update (0x7ceb50), a visible node at status 1 in a normal run (mode 1) opens an event with the node's id before the begin callback.
  The id is the dlog's `DlgObjID`, which is `Symbol("{GUID}")`.
- The event ends after the node's first update, so events from nested runs and callbacks inside it are its children.

### The save slot's log

- EventLog.lua's log is `_<slot>_id`, with the tags "Executing Dialog Node", "Begin Episode", "End Episode", "Save Serial", "Debug", "Dialog Choice", "Dialog Choice Time" and "Dialog Choice Timeout". [LOCAL EventLog.lua]
- It is started by `Menu_StartEpisode` (then "Begin Episode" = "Minecraft10n"), by `SaveLoad_AutoLoad` and by every full save.
- A full save (`OnSave`) logs "Save Serial" = the serial, then `EventLog_Save` → `Save(_<slot>_id.estore)`.
- `Menu_EndEpisode` logs "End Episode" and saves the log.
- `IsLicensed()` (user.prop "Licensed") gates all of it.
