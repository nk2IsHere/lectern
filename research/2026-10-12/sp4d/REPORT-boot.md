# SP4d research: the boot path, from process start to `SceneOpen("adv_forestTreehouse", "ForestTreehouse")` (S1 GameApp.exe)

Researcher's report, 2026-10-12. I worked read-only. Scratch is `/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/12269733-ffcf-4f0d-a421-993341074a32/scratchpad/4d-boot/` (listed under Files).

**Evidence tags**
- `[EXE 0x…]` is an address in `full_text.asm`.
- `[LOCAL …]` is game data, or the unluac views of the Ep101 mount.
- `[SIM]` comes from the boot simulator: the shipped bytecode runs in `lua52f` against a modelled engine (`sim/bootsim.lua`). The calls listed are what the scripts make given the modelled returns; each modelled return is sourced from EXE or LOCAL as stated.
- **PROVEN** means read in code or data; **INFERRED** means deduced.

## Headlines (things that change current assumptions)
1. **The exe fixes the boot order; no "Boot Script" pref exists.**
   - `GameEngine::Initialize` runs `_engine.lua` (pref "Engine Script"), then `RunScriptFile("_project.lua")` from a hard-coded string, once per process [0x40817c, 0x40818b–0x4081f5].
   - The first `LoadScript` is the hard-coded `"_boot.lua"` [0x408dab].
   - `Project.lua` is never loaded. It is a stale duplicate of `_project.lua` (it lacks the `Nvidia_Shield` branch).
   - The "Project Script" pref reader 0x51d3e0 has no callers.
   - The old `boot_trace.txt` roots (Project.lua, EpisodeSystem.lua) were wrong.
2. **`_project.lua` is not re-run on resets.** Every `LoadScript`/`ResetGame` re-runs `_engine.lua`, then `ttDoSystemFile("_system.lua")` (pref "LUA System File"), then the target. Only `_project.lua`'s engine-side effects persist: idle slot defaults, script enums, RNG seed, render settings.
3. **The retail menu never runs `EpisodeBoot.lua`.**
   - `Menu_StartEpisode(1)` → `SubProject_StartEpisode("Minecraft101")` passes `Episode - First Script` = "TheEnd".
   - So `SubProject_Switch` calls `ResetGame("TheEnd.lua", {"Minecraft101","UI","Menu"})` directly.
   - `EpisodeBoot.lua` is only the "SubProject - Start Script", used by `SubProject_Boot` or by a `Switch` with no first script.
   - This corrects REPORT-flow §1.1.
4. **`IsDebugBuild()` is true in the GOG build** [PROVEN statically].
   - `_resdesc_50_DebugMenu.lua` registers a **constant** set `DebugMenu` holding `DebugLoader.lua` and `DebugLoader.imap`.
   - The exe-embedded `AssembleResources` enables every constant set in non-tool builds, so `ResourceSetEnabled("DebugMenu")` is true.
   - `EpisodeBoot.lua` would take its debug branch (`ThreadStart(Episode_Init); GameMode()`, no `LoadScript`).
   - `bootTitle.lua` and `Menu_Main.lua` require `DebugLoader.lua`, so key 112 (F1) opens the debug menu.
   - On the treehouse path the only effect is Lua bookkeeping (`DebugMenu_AddButton`).
5. **`ResetGame` is a queued request, processed by the SaveLoadManager at frame step 10.** In order:
   1. Stop dialogs.
   2. Reset the audio buses.
   3. Remove every scene.
   4. Shut Lua down.
   5. Reset every runtime property set (this wipes logic).
   6. Kill every PlaybackController.
   7. Disable the enabled bootable sets that were not requested; enable the requested ones.
   8. `LoadScript_SetPending(script, loaded = false)`.

   The new state and the script run at step 11 **of the same frame**.
6. **Jesse's gender comes from the save slot, and full saving is on for PC.**
   - `PlayerChoice.lua` is required in every episode reset. It reads `metadata_slot.prop["Player Choice"]` from the slot bundle named by `prefs["Saved Game Bundle"]` ("saveslot1.bundle").
   - On PC, `FullSavingAllowed()` is true: user.prop `Licensed` = true, and `PlatformIsUserSignedIn()` is Platform_PC vfunc +0x1c = `mov al,1`.
   - **With no slot value it defaults to 1 (female) and disables `JesseMale` / `JesseMale101` / `JesseMaleChores101`.**
   - A male session must seed `Player Choice` = 4 (male, default texture; 5 and 6 are textures A and B).
7. **Logic survives `LoadScript` and is reset by `ResetGame`.**
   - Agent property sets are find-or-create resources named `"<agent>:<scene>" Runtime Properties`: 0x55d910 looks the name up in the object cache before creating one [PROVEN].
   - `ResetGame`'s 0x55c480 resets them. Scene close was not seen to drop them [INFERRED].
   - So the prologue's `logic_script`, `logic_game` and `logic_saveload` writes reach the treehouse.
8. **Every episode reset re-toggles the Jesse episode sets.** `PlayerChoice_Set` disables `JesseMale101..108` and `JesseMaleChores101..108`, then re-enables `JesseMale101` and `JesseMaleChores101`. They are re-appended to their priority-tie group each time.
9. **New quirks** [PROVEN]:
   - `ResourceSetResourceExists` with an unknown set returns **true**.
   - `FileGetHomeDirectory()` returns `""`.
   - `IsRunningGog()` is always false: its flag [0xe10a71] is bss and never written.
   - `PropertyHasGlobal` checks direct parents only, unless arg 3 is true.
   - `RunScriptFile` appends the global `OnSetupAgent`, if any, to the agent-setup list, then calls `ttSetErrorOnGlobalCreation()`.
   - `math.log10` exists only through an engine init chunk.

---

## Q1. Boot sequence

### 1.1 Process start to the first frame [EXE, PROVEN unless marked]

**Engine run 0x408d50**
1. 0x408c10 builds the banner and calls `GameEngine::Initialize` 0x407e90.
2. `LoadScript_SetPending("_boot.lua", false)` [0x408dab → 0x513650]. SetPending stores the name at 0xd894fc and the `loaded` flag at [0xdd3858].
3. The main loop 0x404c00 starts (on a worker thread if 0x533760 says so).

**`GameEngine::Initialize` 0x407e90**, the relevant parts in order:

| # | What | Where |
|---|---|---|
| a | Subsystem and platform init (Platform_PC at [0xdd3cc4]) | 0x407ec3–0x407fc6 |
| b | **Prefs:** a new empty PropertySet registered at `ttcache:prefs.prop`; the handle at [0xdd1524] is what `GetPreferences` returns | 0x407fcb–0x40809a |
| c | **Resource descriptions** (0x4fc610 → 0x4fc7b0), see below | 0x4fcdc3–0x4fd482 |
| d | Locations `<User>/`, `<Temp>/` and `<DiskCache>/` | 0x406e30, 0x407070 |
| d | `<User>/prefs.prop` (the player's saved prefs) loaded into prefs [INFERRED, strings in 0x407210] | 0x407210 |
| d | `<Project>/Properties/project.prop` wired as the prefs' parent [INFERRED 0x407770; required by every script reading project_settings keys through `GetPreferences()`] | 0x407770 |
| e | About 25 subsystem inits; 0x405170(0) adds `tool.prop` / `game_prefs.prop` as prefs parents if present (absent in retail) | 0x408105–0x408174 |
| f | **`ScriptManager_Init(system=0, engine=1)`:** a new state and `_engine.lua`; **no `_system.lua`** | 0x40817c |
| g | **`RunScriptFile("_project.lua")`**: a literal string, run unconditionally | 0x4081f5 |
| h | Dialog 2.0: `DlgManager` (0x55a960, 0x559fb0); 0x559b10 | 0x408224–0x408237 |

Step c in detail:
1. Creates a temporary Lua state if none exists (`ScriptManager_Init(0,0)`).
2. DoStrings the embedded registry Lua.
3. For each loose `_res*` file in byte order (`_rescdesc_50_version_*` before `_resdesc_50_*`): sets `_currentDirectory` and `_currentFile`, then `RunScriptFile`.
4. Calls `AssembleResources()` (0x513950, as a ScriptThread). This enables every game-data set and every **constant** main set.
5. Retries sets still pending on missing locations, then `ScriptManager_Shutdown`.

### 1.2 `ScriptManager_Init(runSystem, runEngine)` 0x51bfd0, exact order
1. `ScriptManager_Shutdown` 0x518130 (REPORT-engine Q5).
2. Create the new state:
   - `lua_newstate` (allocator 0x511e70);
   - `lua_gc` SETPAUSE 100, SETSTEPMUL 400;
   - panic handler 0x5145a0;
   - `luaL_openlibs`.
3. The environment patches and engine replacements (lua-runtime.md), about 60 registration blocks (0x512100), and the registry refs for event field names.
4. **Five init chunks**, each `luaL_loadstring` + pcall [0x51c9af–0x51ca0f]:
   1. `_ttbCollectGlobals = true;`
   2. `function ttSetErrorOnGlobalCreation() _ttbCollectGlobals = false; end`
   3. `function ttAgttemptToWriteReadOnlyTable(t,k,v) Print("Attemp to write read only value") end`
   4. `function ttDoSystemFile(file) _ttbCollectGlobals = true; dofile(file); end`
   5. `function math.log10(x) return math.log(x,10) end`
5. The 8 metatables, then the thread-handle metatable (0x6f5790). `settop(0)`; the current coroutine is cleared.
6. Globals:
   - `loaded` = [0xdd3858] (the SetPending flag), which is then cleared;
   - `sceneOpenedFromTool` = [0xdef418], which is then cleared.
7. If `runEngine` — **RunEngineScript** 0x518690:
   - reads pref "Engine Script" (`_engine.lua`, project_general.prop);
   - skips it if the name is empty or `LocateResource` fails;
   - otherwise `RunScriptFile`.
8. If `runSystem` — **RunSystemFile** 0x518920:
   - reads pref "LUA System File" (`_system.lua`);
   - skips it if the name is empty or can't be located;
   - otherwise `lua_getglobal("ttDoSystemFile")` and pcall it with the name; an error is popped silently.

**Call sites**
- (0,0): resource assembly.
- (0,1): engine init.
- (1,1): the pending-LoadScript reset [0x51d35f], and the no-state case [0x51d3a4].

**`RunScriptFile(name)` 0x514810** (additions to REPORT-engine):
1. Load through the engine loader 0x5139f0; pcall with 0 arguments and 0 results on the main state.
2. On success:
   - if a global `hbm` exists (tool only), two counters are stored into it;
   - the global `OnSetupAgent` is `luaL_ref`'d and **appended to the agent-setup callback list**. This is the same list `EngineAddOnAgentSetupCallback` uses [0x71fbae]; nil refs (−1) are skipped at dispatch [0x4ee70e];
   - the script name is stored at 0xd89518.
3. Always: pcall `ttSetErrorOnGlobalCreation()`, then settop back.

No S1 script defines `OnSetupAgent` or `hbm`.

### 1.3 First frame to the menu [EXE + LOCAL + SIM `trace_B.txt`]

**Frame 1, step 11.** The pending `_boot.lua` triggers `ScriptManager_Init(1,1)`:
- `_engine.lua` runs;
- `_system.lua` runs, with no subproject system script: `SubProject_GetCurrent()` is nil, because prefs "Current SubProject" is "" or names a disabled set;
- then `_boot.lua` runs.

**`_boot.lua` (retail)** calls `SubProject_Boot("Boot")`:
1. `ResourceSetExists("Boot")` and `ResourceExists("Boot.prop")` both hold.
2. `SubProject - Resource Sets` = ["UI"], inherited from subProject.prop.
3. `prefs["Current SubProject"] = "Boot"`, a local override on prefs.
4. `ResourceSetEnable("Boot")`; `ResourceSetDefaultLocation("<Boot>/")`; `ResourceSetEnable("UI")`.
5. Start Script "Boot" → `LoadScript("Boot.lua")`.

**`boot.lua`** (Boot set): `LoadScript("bootTitle.lua")` [LOCAL, decompiled].

**`bootTitle.lua`**
1. Requires DeveloperFeedHandler, StatChoicesHandler, SceneDeltaHandler, RichPresence, SaveLoad and DebugLoader, then `SceneOpen("ui_boot.scene","Startup")`.
2. `PressStart` runs the TTG patch, DLC and login steps, then `SubProject_Switch("Menu", "Menu_Main.lua")`.
3. That becomes `ResetGame("Menu_Main.lua", {"Menu","Minecraft101","UI"})`. Menu.prop gives Start "MenuBoot.lua" (unused here), System "WidgetSystem.lua" and Resource Sets ["Minecraft101","UI"].
4. The switch disables Boot and enables Menu and **Minecraft101**, which stays enabled through the menu.

### 1.4 Menu to Ep101 [LOCAL Menu_Main.lua, Menu_CharacterSelect.lua, Menu_EpisodeSelect.lua, SubProject.lua]

**Path through the menu**
- `Menu_Main_Play` with no saved choice → `Menu_CharacterSelect`.
- `Menu_CharacterSelect_Complete` → `PlayerChoice_Set(choice)` (saves the slot), then a reset back into Menu_Main.
- `Menu_EpisodeSelect` → `…_StartEpisode(1)` → `Menu_StartEpisode(1)`.

**`Menu_StartEpisode(1)`**
1. `InputMapperDeactivateAll()`.
2. `SaveLoad_GetSlot()`, which sets prefs "Saved Game Bundle" = "saveslot1.bundle" if empty.
3. Event log, then `CreateEventLogEvent("Begin Episode","Minecraft101",true)`.
4. `SubProject_StartEpisode("Minecraft101")` → `SubProject_Switch("Minecraft101", "TheEnd", nil)`:
   1. checks that the set and `Minecraft101.prop` exist;
   2. sets = {"Minecraft101"} plus Episode.prop's ["UI","Menu"], giving {"Minecraft101","UI","Menu"};
   3. `SetupSubProject` writes `prefs["Current SubProject"] = "Minecraft101"` **immediately**;
   4. `ResetGame("TheEnd.lua", sets)`.

### 1.5 `ResetGame(script [, setNames])` [EXE, PROVEN unless marked]

**Binding 0x718290**
- `script` = `lua_tolstring(1)` (a non-string gives "").
- If arg 2 is a table, each value, in `lua_next` order, goes through `LuaToSymbol` into a list.
- `settop(0)`; **returns nothing**.

**Implementation 0x55ba10** (SaveLoadManager.cpp)
- Logs the session events "Time" and "New Game".
- Request [0xdf8360]: name = script; +0x1c handle cleared; set list +0x38 replaced.
- [0xdf8364] and [0xdf8368] cleared (INFERRED: cancels a pending load or save).
- A second call before processing overwrites the first.
- `NewGame(script)` 0x718b60 calls the same implementation, passing the currently enabled bootable sets.

**Processing:** frame step 10 (0x6561dc → `SaveLoadManager::Update` 0x55e260), in this order:
1. **Dialogs:** Dialog 2.0 → `DlgExecutor_StopAll` plus a Dlg runtime-state reset (0x55a710). The legacy system uses 0x611e70 / 0x606e80.
2. [0xdf6284] = 0; audio reset (0x522de0 → 0x523400, which finds the `audio_buses` agent) [INFERRED purpose].
3. `LuaGC_ctl(1)`; **`Scene_RemoveAll`**; **`ScriptManager_Shutdown`** (`InputMapperDeactivateAll()`, every ScriptThread killed, `lua_close`).
4. **0x55c480(0): runtime property sets reset.**
   - It applies to every cached PropertySet whose handle flags have bits 14 and 21 set (INFERRED: runtime-created).
   - If +0x40 == 1 the set is destroyed; otherwise its local keys are cleared (0x42e8e0).
5. **0x5fe1e0: every PlaybackController is killed** (+0x8c end callbacks fired, deactivated). 0x5fe1c0 (`UpdateAll`) then deletes them.
6. **Set diff** [0x55e382–0x55e5c1]:
   - A = B = {sets that are enabled (0x2) and bootable (0x8)};
   - for each requested name: erase it from A, and if it is not in B, add it to C;
   - then 0x55e090(C, showLoading = 1): loading overlay on; caches flushed if A or C is non-empty; `Disable(force=1)` each set in A, then `Enable(1,1)` each set in C; overlay off.
   - **A and C are `std::set<ResourceSet*>`, so they iterate in object-address order, not request order.**
7. If the script's extension is "lua": `LoadScript_SetPending(script, loaded=false)` and the request is cleared. Any other extension takes the save-game path 0x55e815 (`LoadGame` uses SetPending(…, true) [0x55f1c1]).
8. **Same frame, step 11** (`ScriptManager_Update`):
   - no state exists → the pending name → `ScriptManager_Init(1,1)`;
   - `_engine.lua`, `_system.lua`, then `RunScriptFile(script)` on the main state;
   - then the thread walk.

**What ResetGame does not touch:** prefs (and the Lua write of "Current SubProject" happens before the call), sticky and constant sets, engine settings, and script edits to `module_*.prop` (Q6.4).

`ResetGame("_boot.lua")` with no list disables **every** enabled bootable set.

### 1.6 Ep101 timeline (frames relative to the menu's call)

| Frame | Step | Event |
|---|---|---|
| M | 11 (walk) | `Menu_StartEpisode` → prefs write, `ResetGame` queued |
| M+1 | 10 | Processing as in 1.5 |
| M+1 | 11 | New state: `_engine` → `_system` (→ `dofile("EpisodeSystem.lua")`) → `TheEnd.lua`. Pending `SceneOpen("adv_theEnd","TheEnd")`; SceneAdd queue: logic, ui_overlay, ui_dialog, ui_inventory, ui_subtitle, ui_fryingPan |
| M+2 | 8 | Open `adv_theEnd` → `TheEnd()` thread → OpenFinished → add loop (LogicInit, Dialog_Init, …) |

If the menu call happened in an input handler (step 6), frame M+1's events happen in frame M.

---

## Q2. Resource sets

### 2.1 Data and flags
The `_resdesc_*` model is in docs/formats/lua-and-resdesc.md. New facts:

**Flags.** `ResourceSetCreate(name, prio, dynamic, bootable, sticky)`:
- flags at +0x2c: 0x2 enabled, 0x4 dynamic, 0x8 bootable, 0x10 sticky; priority at +0x28 [EXE getters 0x5ef310, 0x741680, 0x741760, 0x741840];
- argument-to-bit mapping INFERRED from the getters.

| Mode | (dynamic, bootable, sticky) |
|---|---|
| constant | (F, F, F) |
| bootable | (T, T, F) |
| localization | (T, F, T) |

**S1 descriptions:** 150 in total [LOCAL `sets.tsv`] — 54 constant, 11 bootable, 85 localization.
- Constant: DebugMenu (101), Engine Lua, Shaders, Project and every `PC_*` patch.
- Bootable: Boot 10, Menu 20, UI 30, Minecraft101–108.
- Localization: the languages and the JesseMale sets.
- No sets named English, CrowdPlay, Win10, Android, iOS, PS3/PS4, Vita, WiiU, XB1 or Xbox360.

### 2.2 Bindings [EXE, PROVEN]

| Binding | Behaviour | Returns |
|---|---|---|
| `ResourceSetExists(n)` 0x741540 | `LuaToSymbol` → set lookup | boolean |
| `ResourceSetEnabled(n)` 0x7415b0 | flag 0x2 | boolean; unknown set → ScriptError (silent) + **false** |
| `ResourceSetIsSticky/IsBootable/IsDynamic(n)` 0x741840/0x741680/0x741760 | flag bit 4 / 3 / 2 | boolean; unknown set → ScriptError, **0 values** |
| `ResourceSetEnable(n [, prio])` 0x741920 | No-op if unknown or already enabled. Otherwise: if nargs > 1, priority = `tointeger(arg2)`; then `Enable` 0x5f0050 (below) | 0 values |
| `ResourceSetDisable(n [, force=false])` 0x741a00 → 0x5f0860(force, 0) | Unless a gate (0x5efb70) and !force says skip: removes the mappings, clears 0x2, updates "Resource Active Sets" | **boolean**; unknown set → ScriptError + **nil**. Scripts always pass `true` |
| `ResourceSetResourceExists(set, file)` 0x741b00 | Is the file resolved by one of **that set's own mappings** (0x5ef500/0x5ef800)? | boolean; **unknown set → ScriptError + true** |
| `ResourceSetDefaultLocation("<X>/")` 0x741f00 | Default location for newly created resources (0x559310) [INFERRED]; no lookup effect | 0 values |
| `ResourceSetGetAll(mask, b…)` 0x743690 | Names filtered by flags | table (tool-only in S1) |

`Enable` 0x5f0050:
- inserts each mapping into its destination at the set's priority, after existing equal priorities;
- sets 0x2;
- records `prefs["Resource Active Sets"][set] = priority` (Map<Symbol,int>), and adds sticky sets to `prefs["Resource Sticky Sets"]`.

No reader of those two prefs was found outside Enable/Disable (5 references to each Symbol). They are bookkeeping, and nothing re-enables sticky sets from prefs at boot [INFERRED].

### 2.3 Enabled state for an Ep101 male start

**Final set:**
- all constant setNames (DebugMenu included) plus their game data;
- `Minecraft101`, `UI`, `Menu`;
- `JesseMale`, `JesseMale101`, `JesseMaleChores101`.
- Boot is off.

**Chronology** (this decides equal-priority ties):
1. Constants at boot, in `pairs(_resourceRegistry)` order (SP2h fixes one launch).
2. Boot and UI (`_boot.lua`).
3. Boot off; Menu and Minecraft101 on, in object-address order (switch to the menu).
4. JesseMale on (the menu's `PlayerChoice.lua` Init with a male choice; Menu_Main requires it).
5. At the Ep101 ResetGame, A = C = ∅: nothing changes.
6. Each episode reset: JesseMale101 and JesseMaleChores101 off, then on, in that order.

The SP2h mount has the same membership. The sets whose relative order differs have different priorities (UI 30, Menu 20, Minecraft101 101). DebugMenu (101, into `<>`) was enabled first and shares no files with Minecraft101, so the winner model is unaffected [INFERRED].

---

## Q3. Resource cache and archives

`ResourceCacheArchives_Default` (ResourceCache.lua) runs from `_system.lua` on every reset:
- `ResourceAchiveFind("*.ttarch2")`, then for each archive `ResourceArchiveIsActive(a)` and `ResourceArchiveSetCacheMode(a, "mem"|"hddsync"|"hddasync")`, chosen from the name patterns;
- in the menu, Ep1 archives get no sync;
- during Boot, inactive menu and Ep1 archives are pre-cached.

| Binding | Behaviour | Returns |
|---|---|---|
| `ResourceAchiveFind(mask)` 0x740f90 | `tolstring`, `settop(0)`, collects matching archive names into a `std::set<String>` (0x9c9ca0) | **one 1-based table of names**, sorted |
| `ResourceArchiveIsActive(name)` 0x7405a0 | — | boolean |
| `ResourceArchiveSetCacheMode(name, mode)` 0x740960 | cache policy only | nothing |
| `ResourceLocationGetNames(loc, mask)` 0x7468d0 | — | always a table (1-based, `pushinteger` keys, `std::set` order); an unknown location gives ScriptError + an empty table. Boot: `("<Project>","propertyPresets_*.prop")` → {"propertyPresets_depthOfFieldSAMPLE.prop"} |

**No logic effect.** Model as faithful no-ops: any name list, `IsActive` true, `SetCacheMode` nothing.

---

## Q4. Properties named by string or nil; prefs

**String resolution** (`LuaToHandle<PropertySet>` 0x6f9a00) [PROVEN]:
- A string or number is a resource name; **if it has no extension, ".prop" is appended**. So "project_audio" is project_audio.prop, "resourceSets" is resourceSets.prop and "user" is user.prop.
- An address such as `"logical:<Project>/Properties/silo.prop"` is used as an address.
- A Symbol resolves by CRC; any HOI table is used as is.
- **nil or anything else gives an empty handle**: `PropertyGet` → nil, `PropertyExists` → false, Set and Create → no-op.
- The real boot never passes nil; the nil calls in the old trace came from stub returns.

**`GetPreferences()`** returns the in-memory prefs set (`ttcache:prefs.prop`).
- Its local keys are the player's `<User>/prefs.prop` plus script writes.
- Its parent is `project.prop`, which has the 23 `project_*.prop` files as parents in data order [creation PROVEN; parent chain INFERRED].

Boot-relevant data defaults [LOCAL]:

| Prop | Keys |
|---|---|
| project_general | Engine Script "_engine.lua", LUA System File "_system.lua", Project Script "_project.lua", Tool Script "_tool.lua", Enable Subtitles true, Boot Project on Startup true |
| project_settings | Current SubProject "", Saved Game Bundle "", Render Quality 7, Brightness 0.5, Skip Enter Cutscenes false |
| project_language | Game Language "English" |
| project_resources | Resource Active Sets {Writeback Cache: −1000}, Resource Sticky Sets [] |
| project_lua | Use Agent Metatables false |

**Prefs writes on the path** [SIM]:
- Current SubProject: "Boot" → "Menu" → "Minecraft101";
- Saved Game Bundle → "saveslot1.bundle" (SaveLoad);
- `PropertyRemove(prefs, "Save Chores In User Location")` on every reset (removes a local only);
- engine bookkeeping of the set lists.

**PropertySet-typed keys.** `PropertyGet` returns **the embedded set's handle table** (PropertySetMetaTable). It works with Property* and `[]`, and chains: `GetPreferences().DLC.SeasonPass`. Silo.lua depends on this: `PropertyGet("silo.prop","Platform")`, then `PropertyGet(group,"Local Content Manager")`. Containers are 0-based ContainerMetaTable tables (REPORT-api-engine E).

**`PropertyCreate(set, key, typeName [, value])`** 0x7479d0:
- "int" is rewritten to "int32" [0x747b36];
- every other name is a MetaClassDescription found by Symbol, so it is case-insensitive: "Float" = "float", "String"/"string", "bool", "PropertySet", "DCArray<String>", "Map<…>", "ScriptEnum:X";
- an unknown name → ScriptError and no-op;
- the retail boot calls it once: AutoFocuser's `PropertyCreate("module_renderable.prop","Render Auto Focus Priority","int",2)`. The key is absent in data, so this happens on the first load of each process.

**`PropertyHasGlobal(set, parent [, recursive=false])`** 0x748ac0 → `IsMyParent` 0x428c30. Both must load; returns a boolean. **Default: direct parents only.**

**`PropertyAddGlobal`** is as REPORT-engine. `_project.lua`'s `PropertyAddGlobal("module_camera","cam_lensKit")` changes nothing on data that already has that parent.

---

## Q5. Language and platform (PC GOG retail)

| Binding | Value | Evidence |
|---|---|---|
| `IsEnginePC` | true | 0x74e320 |
| `IsEngineMac`, `IPhone`, `Android`, `AndroidTV`, `PS3`, `PS4`, `Vita`, `Wii`, `WiiU`, `Xbox360`, `XBOne` | false | constant pushes |
| `IsEngineWin10` | absent from S1, so `rawget(_G,…)` is nil | reg table |
| `IsToolBuild` / `IsToolBuildRaw` / `IsRunningFromMaya` | false | |
| `IsRunningGog` | false | [0xe10a71] never written |
| `IsRunningSteam` | false [INFERRED] | 0x74e5c0: [0xe10a71] \| [0xe06a30]; the second is set by init code at 0x6875ff |
| `InputSupportsTouch` / `InputHasTouch` | false | 0x759310 / 0x7592e0 |
| `PlatformGetDeviceModel` | a string from Platform_PC slot 0 ("PC" + OS info) [INFERRED value] | It never matches `(%a+)(%d+),(%d+)`, so it parses to nils. It must be a string: nil would crash `string.match` |
| `PlatformIsUserSignedIn` | **true** | vtable 0xc4291c +0x1c = 0x894280 `mov al,1` |
| `FileGetHomeDirectory` | `""` | 0x705b00 |
| `FileExists("Properties\\x.prop")` | false [INFERRED: file-system check] | 0x705d00 |
| `GetUserSystemLanguage` | "english" | REPORT-api-engine |
| `LangSetCurLanguage(l)` | lower-cases and stores the language (0xdf62cc), compares it with prefs "Game Language", looks for a language set of that name (none for English); 0 values | 0x7337f0 |
| `LangGetCurLanguage` | string (current language) [INFERRED case] | 0x733720 |
| Lua: `IsPlatformPC` true, `IsPlatformIOS` (false,nil,nil,nil), `IsPlatformWin10` false, `IsPlatformTouch` false, `IsPlatformTTG` true, **`IsDebugBuild` true**, `IsLicensed` true | | Utilities.lua |

**Consequences:**
- `_project.lua`'s "Enable Subtitles" branch is a no-op either way (already true in data).
- No language or platform set is enabled.
- Vignette, CrowdPlay and the tool modules are skipped.

---

## Q6. Load-time engine calls

**Method** [SIM]. The phases run in `lua52f`:
- A: engine init;
- B: `_boot`;
- C: Ep101 ResetGame → `TheEnd.lua`;
- D: LoadScript → `ForestTreehouse.lua`.

The modelled engine: the property store comes from all 6,334 shipped props, the sets from the resdescs, and the files from the catalog; platform values as in Q5; a male save slot.

**Phase D per reset:** 156 requires plus 14 dofiles (13 silo query-mode files and `EpisodeSystem.lua`), 1,166 trace lines, 64 distinct engine functions. **No ThreadStart at load time.** The scripts end with `SceneOpen("adv_forestTreehouse","ForestTreehouse")`.

### 6.1 Once per process: `_project.lua`

| Calls | Values |
|---|---|
| `GetPreferences`, `RandomSeed(0)`, `StartExternalPlatforms`, `TextRenderEmptyChars(true)` | |
| `WalkAnimatorUseCurrentPriorities`, `WalkAnimatorUsePrioritiesVer2`, `RenderUseLightsRadiusForDistances(true)` | |
| `PropertySet("project_audio",…)` ×10 | values equal the data: no write |
| `StyleIdleUsePersistentBehavior`, `IdleGetSlotDefaults` ×11, `IdleSetSlotDefaultsTransitionStyle` ×33, `IdleSetSlotDefaultsBasePriority(slot,−500)` | |
| `PropertySet` on module_camera (far 600, near 0.25), module_footsteps, module_walk_animator | all equal the data |
| `PropertyAddGlobal(module_camera, cam_lensKit)` | |
| `ProjectSetID(175)`, `GameSetName("Minecraft")`, `RenderForce_16_by_9_AspectRatio(true)`, `GetUserSystemLanguage` | |
| `PropertyGet(resourceSets,"Platforms")` + 12 elements, `IsRunningFromMaya`, `IsEnginePC` | |
| `RenderSetCurQualityLevel(7)`, `RenderAfterEffectsOnOff(true)`, `RenderSetFXShadowsRenderingQuality(2)` | from prefs Render Quality 7 |
| `ScriptEnumSetValues` ×6 | ReticleActions, DialogMode, GamepadButton, LightComposerNodeLocation, ControllerButtons, `PropPresetDepthofFieldSAMPLE("", "All Blurry", "Infinity")` |

### 6.2 Every reset (`_engine.lua` → `_system.lua` → `EpisodeSystem.lua` → modules), with counts for one reset

| Binding (count) | Required return / behaviour | Logic? |
|---|---|---|
| `IsToolBuild` (111) | false | yes (gates) |
| `PropertyExists` (119), `PropertyGet` (104) | Typed values from data. Sources: silo groups (embedded-set handles); connectedcontent / project_connectedcontent containers; resourceSets Languages/Platforms/Projects; `Minecraft10x.prop` Episode - Number / System Script; prefs; user Licensed = true; `ui_episode_info` Episode Count = 8; slot `Player Choice` = 4 | yes |
| `ResourceSetExists` (107), `ResourceSetEnabled` (86), `ResourceSetIsSticky` (6) | per §2 | yes |
| `ResourceExists` (83), `FileSetExtension` (79) | data lookup; `GameSpecificScriptRequires.lua` → false | yes |
| `ContainerGetElement` (40), `ContainerGetNumElements` (5) | 0-based | yes |
| `EngineAddOnAgentSetupCallback` (24) | stores a ref | yes |
| `GetPreferences` (16) | the prefs handle | yes |
| `PropertyHasGlobal` (16) | direct-parent test (`Minecraft10x.prop`→`episode.prop` true) | yes |
| `Load` (10) | identity-stable prop handles: ui_button, group, ui_pin, module_scene, constraint, fx_emitter, camLightComposer_settings ×2, station, propertyPresets_… | yes |
| `PropertyAddKeyCallback` (9) | see 6.3 | yes |
| `IsEngine*` (IPhone 8, Android 7, Vita 6, XBOne 3, Xbox360 2, WiiU 2, PS4 2, PS3 2, PC 2, Mac 1) | Q5 | yes (branches) |
| `PlatformGetDeviceModel` (7) | a string | no |
| `DlgSetCallbackNodeBegin` (7), `DlgSetCallbackNodeEnd` (4) | stores names | yes |
| `SceneAdd` (5), `SceneOpen` (1) | queues | yes |
| `InputMapperActivate` (4) | pending activation | yes |
| `InputSupportsTouch` (3) | false | yes |
| `ResourceSetDisable` (2), `ResourceSetEnable` (2) | JesseMale101/Chores101 toggle; Disable → true | yes |
| `PlatformIsUserSignedIn` (2) | true | yes (save mode) |
| `BundleGetResource` (2) | `("saveslot1.bundle","metadata_slot.prop")` → slot metadata handle | yes (gender) |
| `ResourceSetResourceExists` (1) | `("Minecraft101","Episode.lua")` → true | yes |
| `SetDoPostUpdateScriptCall(true)` (1) | Callback.lua | yes |
| `ResourceLocationGetNames` (1), `PropertyGetKeys` (1: rich_presence_ids.prop → array of Symbols), `StringToSymbol` (1) | as stated | Lua state only |
| `PropertySet` (1: project_general Save Chores… false), `PropertyRemove` (1: prefs) | no change on data | minor |
| `ResourceAchiveFind`, `ResourceArchiveIsActive` ×3, `ResourceArchiveSetCacheMode` ×3 | Q3 | no |
| `GetUserSystemLanguage`, `LangSetCurLanguage`, `IsRunningSteam`, `IsRunningFromMaya`, `GetTotalTime` | Q5 | branches only |
| `OverlayShowLoadingScreen(true)`, `CursorSet`, `CursorHide(false)`, `RolloverResetStatus`, `CreateEventLogEvent`, `NoteAddCategory`, `Color` ×5, `Vector` ×28 | | no |
| `RenderSetAspectRatio(1.7777778)` (Lua wrapper in AspectRatio.lua → engine), `SceneGetActiveSceneNames(true)` → {} | | no |
| `FileGetHomeDirectory` / `FileExists` / `Create` (13 each), `Revert` | "" / false / false (the resource exists) | no |

### 6.3 Order-sensitive registrations per reset [SIM, fixed by the require order]

**SceneAdd queue:** `("logic","LogicInit")`, `("ui_overlay")`, `("ui_dialog","Dialog_Init")`, `("ui_inventory","Inventory_OnSceneAdd")`, `("ui_subtitle","Subtitle_Init")`. Then the scene script's SceneOpen; TheEnd.lua adds `ui_fryingPan` after it. This answers REPORT-engine open item 10.

**`EngineAddOnAgentSetupCallback` (24)**, in module order: StoryBoardTracker, Button, Group, UI, ReticleSelection, AutoFocuser, Camera ×2, CameraLens, Combat, Constraint, Drag, Emitter, LightComposerCommon ×2, LightComposerCharacter, Mouth, PropertyPresets, QuickTimeEvent_UI, Station, Trigger, AspectRatio, UICamera, WidgetInitializer.

**`InputMapperActivate`:** "Input", "TriggerInput" (Input.lua), "Button.imap", "WidgetInputHandler.imap".

**Dialog.lua callbacks:**

| Kind | Handler | Node type |
|---|---|---|
| Begin | `Dialog_OnStartNodeBegin` | start |
| Begin | `Dialog_OnChoicesNodeBegin` | choices |
| Begin | `Dialog_OnCancelChoicesBegin` | cancel choices |
| Begin / End | `Dialog_OnExchangeBegin` / `Dialog_OnExchangeEnd` | exchange |
| Begin / End | `Dialog_OnChoreNodeBegin` / `Dialog_OnChoreNodeEnd` | chore |
| Begin / End | `Dialog_OnChoicesChildNodeBegin` / `…End` | choices child |
| Begin / End | `Dialog_OnCaseNodeBegin` / `Dialog_OnCaseNodeEnd` | conditional child |

**Key callbacks:**
- on prefs: Window Size (UI), Enable Reticle Hint Dots, Brightness (Brightness), Fullscreen Size / Window Size / Windowed (AspectRatio), Brightness (ClickText);
- on camLightComposer_settings.prop: "CamLightComposer - On By Default", "CharLightComposer - Cache Blocking".

**Silo requires** follow `pairs()` order: random per launch in the exe, fixed by our hash seed.

### 6.4 Engine-side state written along the way (persists across resets)
- `module_renderable.prop`: new key "Render Auto Focus Priority" int32 = 2 (AutoFocuser, first load).
- `module_scene.prop` (Brightness_Set with prefs Brightness 0.5):
  - FX Levels Enabled = true;
  - Intensity 1, Black Point 0.07 − 0.14·b (0 at 0.5), White Point 1.
  - This is render state.
- Script enums, idle slot defaults, the RNG seed and render settings (6.1); prefs (Q4); sets (Q2).

---

## Q7. Prologue → treehouse handoff

### 7.1 Order
`ResetGame("TheEnd.lua")` → **TheEnd** (`adv_theEnd`; `Scene - Dialog` = env_theEnd.dlog, Node `cs_orderOfTheStone`). The Ep101 dlog copy (PC_P_M101) is:
1. Start node, user prop `Game - Load Script On End` = "ForestTreehouse";
2. Script `Checkpoint("cs_orderOfTheStone")` (non-blocking);
3. Exchange `env_theEnd_cs_orderOfTheStone_2.chore` (114.1 s, priority 9900; no logic-agent tracks).

`OnStartNode` → `ThreadStart(Game_PreloadScene,"ForestTreehouse",nil,id)` → `DlgWait(id)` → `Game_EndScene("ForestTreehouse")` → `EndScene` → `LoadScript("ForestTreehouse.lua")`. The frames after that are in REPORT-engine Q5.

### 7.2 Writes the prologue makes (all Lua; they survive LoadScript)

| When | Write |
|---|---|
| TheEnd `Game_NewScene` | `PropertyRemove(logic_script, Script - Command / Script - Dialog Node)`; `logic_script["Script - Current"]` = "TheEnd" (mbLoadedGame false, since runtime props were reset); `PropertyRemove(GameLogicGet(), "Game - Combat Mode")` |
| LogicInit → OnLogicReady | `logic_game["logic_genderSFX"]` = 1 (male); SaveLoad: prefs Saved Game Bundle stays "saveslot1.bundle"; Auto Save key callback |
| `Game_StartScene` + 2 yields | `logic_game["bEnteredTheEnd"]` = true (key in logic_game_locations.prop) |
| Script node `Checkpoint` → `CheckpointHack` (Yield) → `SaveLoad_Checkpoint("env_theEnd.dlog","cs_orderOfTheStone",nil)` | `logic_saveload`: Auto Save false, Checkpoint Dialog File "env_theEnd.dlog", Node "cs_orderOfTheStone" (Chapter ID untouched ""); then Yield → `SaveMe("autosave")` (full saving: bundle, slot metadata Latest Save/Serial) |
| `EndScene` | `logic_script["Script - Previous"]` = "TheEnd" |

### 7.3 What the treehouse reads
- `Script - Current` ≠ "ForestTreehouse", so a new game: dialog `cs_treeHouse`, no checkpoint restore.
- `Script - Previous` ≠ "DebugMenu", so `Game_GetDebug()` is false (no `1 - Build Choice` jump, no skip).
- `Act` = 1 and no inventory, so Episode `OnSetPlayer` does nothing.
- The slot's `Player Choice` = 4 keeps the JesseMale sets on.
- Its own `Checkpoint("cs_treeHouse","101_chapter1")` compares against the latest save's `logic_saveload` checkpoint. The theEnd values differ, so it always proceeds. "No prior save" gives the same writes.

### 7.4 Seed for starting at `Game_EndScene("ForestTreehouse")`
- **Sets:** as in §2.3.
- **Prefs locals:** Current SubProject "Minecraft101", Saved Game Bundle "saveslot1.bundle".
- **User store:** `saveslot1.bundle` with metadata_slot.prop {Player Choice: float 4}. Saving is a no-op.
- **Runtime props:**
  - `logic_script` {Script - Current "TheEnd", Script - Previous "TheEnd"};
  - `logic_game` {bEnteredTheEnd true, logic_genderSFX 1};
  - `logic_saveload` {Auto Save false, Checkpoint Dialog File "env_theEnd.dlog", Checkpoint Dialog Node "cs_orderOfTheStone"}.
- **Engine state:** §6.1 and §6.4 applied.
- **Pending:** `LoadScript("ForestTreehouse.lua")` with `loaded` = false.

---

## Implementation checklist (Dart, `mcsm_game`)

**Boot driver**
- [ ] Init state: `_engine.lua`, then `RunScriptFile("_project.lua")` once.
- [ ] Pending `_boot.lua` (or a slice seed).
- [ ] Each reset: `ScriptManager_Init(1,1)` → `_engine.lua` → `ttDoSystemFile("_system.lua")` → `RunScriptFile(target)`.
- [ ] The five init chunks.
- [ ] `loaded` from the SetPending flag (false for LoadScript and ResetGame; true for LoadGame).
- [ ] RunScriptFile: pcall, then harvest `OnSetupAgent` into the agent-setup list, then `ttSetErrorOnGlobalCreation()`.

**ResetGame**
- [ ] Queue the request (last one wins).
- [ ] Process at step 10 in the §1.5 order: Dlg stop-all → scenes removed → Lua shutdown → runtime prop sets reset → controllers killed → set diff (disable A, then enable C; choose a deterministic order and note the deviation from address order) → pending script.
- [ ] The new state runs at step 11 of the same frame.

**Resource sets**
- [ ] Flags, priorities, Enable/Disable semantics, return shapes, and the quirks (Sticky/Bootable/Dynamic give 0 values for an unknown set; ResourceSetResourceExists gives true for an unknown set; Disable gives nil).
- [ ] Boot: enable every constant set (including DebugMenu, so `IsDebugBuild()` is true).

**Prefs**
- [ ] Prefs = a local set over project.prop's parent chain.
- [ ] A user-prefs store that persists.
- [ ] Optional Active/Sticky bookkeeping.

**Saves**
- [ ] `FullSavingAllowed()` true.
- [ ] Slot bundle metadata (`Player Choice`) read by PlayerChoice.lua.
- [ ] Saving writes nothing to game data.

**Runtime property registry**
- [ ] Keyed by `"<agent>:<scene>" Runtime Properties`; find-or-create at agent creation.
- [ ] Survives scene close and LoadScript; reset only by ResetGame.

**Platform table (Q5) and resource cache**
- [ ] `PlatformGetDeviceModel` returns a string; `FileGetHomeDirectory` returns "".
- [ ] Archive bindings as no-ops returning the shapes in Q3.

**Property helpers**
- [ ] `LuaToHandle` appends ".prop"; nil gives an empty handle.
- [ ] `PropertyCreate` maps "int" to int32.
- [ ] `PropertyHasGlobal` is non-recursive by default.

**Tests**
- [ ] Phase-D load-time trace equals the [SIM] trace: SceneAdd queue, agent-setup order, imaps, Dlg callbacks.

## Open
1. **Prefs wiring at init:** 0x407210 (`<User>/prefs.prop` load) and 0x407770 (project.prop as parent) are INFERRED from strings and script behaviour.
2. **Disable gate:** 0x5efb70, `ResourceSet::Disable`'s non-force gate, and the full return value.
3. **Steam flag:** [0xe06a30] (`IsRunningSteam`), set at 0x6875ff — Steam or something else?
4. **Unidentified steps:** 0x57a750/0x57b940 (just before the pending-LoadScript reset), 0x559b10, and the 0x523400 audio reset.
5. **Runtime props across scene close:** no unload path was found. Confirm with the oracle (logic values after LoadScript).
6. **Enable order:** ResetGame enables in `ResourceSet*` address order. It matters only for equal-priority ties, and there are none on the Ep101 path.
7. **`_res*` enumeration:** which directory 0x4fc7b0 scans. Is `_resourcedescriptions_project.lua` (inside the Project archive, tool-style) ever run? INFERRED no.
8. **Exact strings:** `PlatformGetDeviceModel`, `LangGetCurLanguage` case, and FileExists' path base.
9. **PersistentLogic** carry-over (Ep102+; nothing for Ep101).
10. **Scripting gate:** [0xd95a2e], which gates all of `ScriptManager_Update`. Who sets it?

## Files (scratch: `…/scratchpad/4d-boot/`; worth copying the code into `research/2026-10-12/sp4d/`)
- **Simulator:**
  - `sim/bootsim.lua`, run as `lua52f bootsim.lua <simdir> s1_lua_reg_table.tsv <out> ABCD`;
  - its data: `sim/props/*.lua` (all props, made by `tools/props2lua.py` from `allprops/`), `sim/files_index.lua`, `sim/sets_data.lua`, `sim/scripts/` (slice luac plus `boot.lua`/`bootTitle.lua`).
- **Traces:** `trace_A.txt` (engine init), `trace_B.txt` (_boot), `trace_CD.txt` / `trace_ABCD.txt`, `trace_D.txt` (treehouse reset).
- **Set and file data:** `sets.tsv` (150 descriptions) and `files_sets.tsv`, written by `dart/sets.dart`; `dart/resdesc_src.dart` prints resdesc source. Both run as `dart --packages=<repo>/.dart_tool/package_config.json`.
- **Helpers:** `tools/{d.py (fn.py + names), cs.py (string at VA / find string), xref.py, findvt.py (RTTI vtables), props.py (typed prop dump with names)}`.
- **Disassembly:** `dis/` (ScriptManager_Init/Update, RunScriptFile, RunEngine/SystemScript, GameEngine::Initialize, ResetGame 0x718290 / 0x55ba10 / 0x55e260 / 0x55e090, ResourceSet Enable/Disable, LuaToHandle<PropertySet>, resdesc loader).
- **Other:** `exe_strings.txt`.
