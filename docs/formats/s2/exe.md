# S2 exe (Minecraft2.exe x64)

Addresses and behaviour in S2's `Minecraft2.exe`: the main loop, the tick and its clock, the Lua C API, random generators, input, chore and controller entry points, the renderer, and a few in-game observations.
They serve the S2 harness ([design](../../superpowers/specs/2026-11-02-s2-harness-design.md)).

## The binary [LOCAL]

- S2's GOG `Minecraft2.exe` is a PE32+ (FileVersion 2017.6.29.321, MSVC 2015 x64) loaded at its preferred base 0x140000000 under Wine, where DYNAMIC_BASE is ignored, so the addresses below are run-time addresses.
- Its PE header has TimeDateStamp 0x59556764 and SizeOfImage 0x12c5000.
- The exe registers 1,425 Lua binding names, through 0x14015b5e0. [EXE2 0x14015b5e0]

## Address table [EXE2]

| What | Address | Notes |
|---|---|---|
| Main loop | 0x140253160 | frame (called at 0x140253190), then `0x140253400` every turn (called at 0x140253344); quit flag [0x1410b4325] (WM_QUIT, or the frame returning false at 0x1402531a6) |
| Frame | 0x1401271f0 | no arguments, returns a bool; calls the tick 0x14011c500 at 0x1401272b8 |
| Message pump | 0x140253400 | PeekMessageW loop, re-entry guard [0x1410ed500] |
| Tick | 0x14011c500 | xmm0 = minimum frame time (0 unless [0x1410d25ec]); frame counter [0x1410b4604] +1 at 0x14011c513 (int; GetFrameNumber/EngineGetFrameNumber, 0x1404c2338), dt [0x1410b4610] written at 0x14011c6fb (float; GetFrameTime), [0x1410b4628] (GetAverageFrameTime's source, 0x1404c23a0), total time [0x1410b462c] (float; GetTotalTime, 0x1404c23f8), **fixed dt [0x1410b4634]**: used instead of the wall time when > 0 (0x14011c6e9), after the app object's "inactive → dt 0" test (vfunc 0xe0, 0x14011c6dc), so it also overrides that |
| Main lua_State | [0x1410dc7e8] | ScriptManager init stores `lua_newstate`'s result at 0x140158f5f; replaced on resets |
| Lua 5.2.3 C API | gettop 0x14095b860, settop 0x14095b880, absindex 0x14095b830, pushvalue 0x14095b8d0, insert 0x14095ba20, type 0x14095bf00, typename 0x14095bf80, tonumberx 0x14095bfa0, tointegerx 0x14095c070, tounsignedx 0x14095c140, toboolean 0x14095c240, pushboolean 0x14095cdc0, tolstring 0x14095c2e0, pushnil 0x14095caa0, pushnumber 0x14095cac0, pushinteger 0x14095cae0 (converts to float), pushlstring 0x14095cb50, pushstring 0x14095cbc0, getfield 0x14095cf70, createtable 0x14095d270, setfield 0x14095d610, callk 0x14095dbd0, pcallk 0x14095dc80, load 0x14095dd90, luaL_loadbufferx 0x14095fc00, luaL_newstate 0x14095fc90, lua_newstate 0x140960d70 | from the base library's `luaL_Reg` table (0x140d3c950) and `luaL_requiref` (0x140960480) |
| `math.random` | 0x14015b8c0 | the engine's replacement, set at script manager init over the stock 0x14097a2a0 (`rand() % RAND_MAX` with the CRT's per-thread LCG 0x140b3f06c: ×0x343fd + 0x269ec3; `math.randomseed` → `srand` 0x140b3f098): the xorshift generator [0x1410bcc28] with 64-bit integer bounds, as S1's engine generator ([lua.md](lua.md) "Random numbers") |
| RandomSeed | 0x1404c11a0 | n = 0 → `time()` (0x140b4ca40); then Seed(0x1410bcc28, n, 0, 0, 0) **and** `srand(n)` (0x1404c11fb); the seeding runs 0x1404c11cf–0x1404c11fb: the generator's address is loaded at 0x1404c11eb, Seed is called at 0x1404c11f4 and returns to 0x1404c11f9 (`mov ecx, ebx`: srand gets RandomSeed's copy of n in ebx); `_project.lua` calls `RandomSeed(0)` at boot |
| Engine generators | Seed 0x14032be70, Step 0x14032bf10 (xorshift128) | Lua/RandomFloat/RandomInt generator [0x1410bcc28]; a global one [0x141028928] that nothing seeds (Marsaglia's default state 123456789, 362436069, 521288629, 88675123); 707 Step call sites |
| Wall-clock delta | 0x14011c66e | the tick's wall-clock delta, stored at [0x1410b4624] before the fixed dt replaces it (GetAverageFrameTime's average follows it); a dialog Wait's time condition (`DlgConditionInstanceTime`, vtable 0x140d33a18) laps QueryPerformanceCounter itself (0x140908c60, 0x1409082b5, 0x140908322: the import slot 0x140c09650), so it counts wall time, not the fixed dt; the harness steps the main thread's counter with the frames (`season2/native/src/clock.rs`) and sets the delta to the fixed dt at 0x14011c68d |
| Clock-seeded generators | 0x1405c72ac, 0x1406291de, 0x14056d0cf | particle emitters whose seed property is 0 (+0x34 / +0x3b8, the emitter in rbx / the object in rdi) seed from QueryPerformanceCounter's low dword; the audio thread's generator mixes the counter with two global draws; their Seed calls return to 0x1405c72d0, 0x1406291fc and 0x14056d121 |
| Input enqueue | 0x140292810 | (code, type, x, y, agent*, controller, targets*); codes with the 0x1000 bit (mouse 0x1080/0x1081) go to the fan-out 0x140294110; others are dropped while the gate [0x1410b4599] is 0 (0x14029288c; set by 0x140292800 on activation) |
| Key handlers | down 0x14093f5e0, up 0x14093f650 | repeats (lParam bit 30) skipped; code = 0x1404783a0(VK) (a switch, called at 0x14093f60a); controller −1, no agent |
| Mouse handlers | 0x14093f6c0 / 0x14093f790 (left down / up), 0x14093fa50 / 0x14093fb30 (right), 0x14093f880 / 0x14093f960 (middle), 0x14093fd30 (move) | the window procedure's: a button handler reads none of its arguments and enqueues 0x1080 (right 0x1081, middle 0x302), type 0 or 1, with the cursor position (0x1402039c0: the stored cursor point less the view's offset, over the view's size) and the agent under it (0x140321f20); the move handler takes lParam's client pixel to a logical position (0x140322560: over the view's size), enqueues 0x310 and asks for TrackMouseEvent; all skip while the byte [0x1410ebd81] is set (0x1402036d0) |
| InputMapperQueueEvent | 0x1404bdc40 | (code, type [, agent [, ?]]) → 0x140292810 with the cursor position and controller 4; **codes outside 1..0x519 are ignored** (0x1404bdd06), so a scripted left click is kEventCodeMouseL 816 then kEventCodeConfirm 768 (S2 Assets.lua) |
| Chore::Play | 0x14048e2e0 | rcx = Chore, rdx = out ChoreInst, r9d = priority, 6th argument = PlaybackController (from the ChorePlay binding 0x1404ae860 at 0x1404aeb79), handed on at 0x14048e38f |
| PlaybackController::Stop / Kill | 0x140124570 / 0x140124de0 | rcx = controller (ControllerStop 0x1404c7690, ControllerKill 0x1404c7c00, calling at 0x1404c7710 / 0x1404c7c9d) |
| Telltale `String` | — | MSVC 2015 `std::basic_string` with Telltale's allocator, one qword before the usual layout: buffer or pointer at +8, size +0x18, capacity +0x20 (Chore::mName at Chore+0) [ORACLE2 harness String read] |
| Renderer | [0x1410e2cf0] | the render thread's r14, also read by the main loop's job sync 0x140189e90; render thread loop around 0x14018b1e0 (thread entry 0x140323a9e); render-frame queue: count +0x450, head +0x458, tail +0x460, linked by +8, under the lock +0x4b8, taken at 0x14018b3b1; the frame taken +0x418 (0x14018b666; 0 when it renders the last one again); a render frame's id +0xa4 counts up once per game frame [ORACLE2 harness render queue]; Present through 0x140180ba0 (called at 0x14018b8e8); the renderer's own frame counter [0x141111744] (+1 at 0x140391670 per render frame; texture streaming stamps resources with it at +0x2a8) |
| Swap chain | DXGI from the device | `D3D11CreateDevice` (driver 1, flags 0x20) on the main thread; `CreateSwapChainForHwnd`; Present(sync 1) on the render thread, which also presents about 16 times a second while the main thread is held |
| FMOD Studio 1.09 imports | getEventByID 0x140c0a018, createInstance 0x140c09f88, start 0x140c09fb8, stop 0x140c09fc0, setVolume 0x140c09fa0, setPaused 0x140c09fb0, set3DAttributes 0x140c09fa8, getParameter 0x140c0a078, getParameterByIndex 0x140c0a080, ParameterInstance::getDescription 0x140c0a0b8, ParameterInstance::setValue 0x140c0a0c0, EventInstance::setTimelinePosition 0x140c0a058, System::setListenerAttributes 0x140c0a048 | IAT slots; the code calls them through `jmp [slot]` thunks (start 0x140b2e79c, setVolume 0x140b2e78a, getEventByID 0x140b2e6a0, stop 0x140b2e7a2) |
| WndProcs | 0x1402527f0, 0x140252b40 | small helper windows; the game window's input arrives at the handlers above |
| Enlighten runtime | 0x1401e3280 (per-frame update, from the scene render build 0x1403d4800) | jobs, buffers, output texture and what changes in play: [enlighten](enlighten.md) "The runtime" [EXE2 0x1401e3280, 0x1403d4800] [ORACLE2 harness Enlighten] |

The main loop as a whole was checked in the running exe through the harness.
[ORACLE2 harness main loop]

## Debug menu [LOCAL s2_view]

- No DebugLoader ships, but ProjectInclude/_system require DebugMenu.lua, and each Episode*.lua's `Episode_Init` (run on `Callback_OnSetPlayer`) still calls `DebugMenu_AddButton(column, text, script, command)`.
- The buttons sit in DebugMenu.lua's upvalue `mSubMenus["ui_debug_buttonParent"].buttonInfo` (Text, Script, Command, Arg).
- `DebugMenu_OnPressButton` runs `ExecuteCommand(command, button)`: a string goes through DoString, a function is called with the button.
- It then runs `Callback_DebugMenuLoadScript:Run(script)` and `LoadScript`; GameOverrides.lua sets logic_script's "Script - Previous" = "DebugMenu", which makes `Game_GetDebug()` true.
- In the release build `SubProject_Switch(project)` boots EpisodeBoot, which `LoadScript`s the episode's first script.
- Ep201's first script is PreviouslyOnMC201.lua, whose scene function calls `PersistentLogic_SetGameLogic()` unless in debug and adds the treasure room scene.

## The treasure room's banners

- In a debug start of "Treasure Room Intro", obj_bannersEllie201 and obj_bannersMagnus201 stand at the same place (−13, 2, −15), both visible (AgentIsHidden false, "Runtime: Visible" true).
- Which one draws on top, and which casts the shadow edge on the wall, changes from launch to launch with the draw order; hiding either shows the other, and four launches gave three different images.
  [ORACLE2 ep201 Treasure Room Intro]
- The order follows the load timing: hooks that change the timing from launch change the outcome, and hiding Ellie's banner after its first frame gives the same picture launch after launch; otherwise blue slivers at the banners' edges come and go.
- No shipped Lua names the banners. [LOCAL]
- Whether the game hides one elsewhere by the earlier choice is open. [INF]

## The recap at the wall clock

- From a new game's Episode 1 Start at the wall clock (`dt 0`) under Wine, the exe's frames take 33 ms; its only frames over the 0.1 s dt clamp are the three of the recap's blocking load (0.42, 0.23 and 0.64 s), before `adv_previouslyOnMC201.scene` opens.
- From the recap's open on, its game time keeps up with the wall clock: the disclaimer chore `ui_fryingPan.chore` starts the next frame, `cs_Enter_16` 11.13 s of wall time after the open (11.23 s of game time), Lukas's first line at 11.49 s (11.55 s) and his fifth at 61.76 s (61.83 s); its next long frame is at the swap to the treasure room (0.18 s).
- So the recap's shots and lines come at the same wall times as the game times the fixed-dt harness logs, counted from the open.
  [ORACLE2 ep201 new game at the wall clock: research/2026-11-09/delay]
- The 1.5 s capture set `$MCSM_DATA/evidence/s2g1/oracle/recap` names its frames by time from frame 990, 23 frames (0.77 s) after the recap's open at frame 967: its frame "39.0" is 39.77 s into the recap.
  [ORACLE2 ep201 new game: `$MCSM_DATA/evidence/s2g1/oracle/recap.log`, its events and `f/frames.jsonl`]

## Background loads

- Game.lua's `Game_PreloadAndAddScene` asks `Preload_Scene` for the next location with a callback that adds it (`SceneAddWithOptions` with `async`), hidden behind the shown scene; in the exe the preload's callback came 195 frames after the ask and the async add 319 frames later, about 4 frames apart from run to run, so both follow its load speed on the wall clock while the shown scene plays on. [ORACLE2 ep201 new game]
- On Ep201's path the recap's open asks for the treasure room, and the treasure room's first dialog node, 0.1 s after its own switch, asks for BeaconTown, which shows about 227 s later. [LOCAL ep201 owner's route events]
- The preload asks with a time budget and the added scene then preloads its own entry dialog.
  From the treasure room's debug start at the wall clock, one frame after the open, `Preload_Scene` calls `ScenePreload("adv_beaconTown.scene", 32.2, 1, false, <callback>)`, where 32.2 s is the time left in the running dialog (Preload.lua's `timeNeeded`).
  The callback comes 225 frames (7.6 s of game time) later and calls `SceneAddWithOptions` with `async`.
  The add ends 380 frames (10.8 s) after that in `Game_OnSceneAddedWithPreload`, which hides the scene and calls `DlgPreload` for BeaconTown's `cs_Enter` with 15 s of content (`Preload - Seconds of Content`, default 15).
  At each scene's open the game preloads its first dialog node blocking: `DlgPreload(<dlog>, "cs_enter", 0, 15, 0, false, true)` for the recap and `cs_Enter2` for the treasure room.
  In 60 s the game makes no other `DlgPreload`, `ResourceSetReconfigure`, `ResourceSetEnable` or `RenderEffectPreloadPackage` call (Preload.lua enables shader packs on Android only). The preloads inside a running dialog are the engine's own. [ORACLE2 ep201 Treasure Room Intro at the wall clock] How `DlgPreload` follows the dialog after its start node is [INF].
- The exe's open of a scene added so finds its resources loaded: the swap from the recap to the treasure room is one 0.18 s frame ("The recap at the wall clock"). [ORACLE2 ep201 new game at the wall clock]
- Each Ep201 scene has a runtime preload package (`<scene>.preloadpackagerts`, PreloadPackage::RuntimeDataScene: resource keys); the recap's lists 46 chores and 43 clips, the beacon beams' idle (`obj_beamBeaconNonSegmented201_idleScroll.chore`, which starts when the beams show at 50.5 s) among them, and none of the style idles that start there. [LOCAL ep201 slice json/preloadpackagerts] That the exe loads it at the scene's open or preload is [INF].
- The port keeps the reference's frames (the preload's callback at the end of the frame that asked, the async add at once, [s2](../../areas/s2.md) "Episode 201") and does the loads around them: a scene's preload reads its agents' mesh heads on worker isolates and their materials between frames, the player's sim waits for the worker reads before the tick that adds the scene, a scene's open and preload parse its runtime preload package's chores, and the player makes the added scene's draws ready over the frames before its switch ([perf](../../areas/perf.md)). [INF: that the exe's loading thread reads in the same order is not traced; the order changes only when things are read]

## The save indicator

- After an autosave the engine draws a chest with a down arrow at the right of the screen for a while measured on the wall clock; the `SetupSaveIndicator*` bindings are stubs.
  [ORACLE2 harness autosave]
