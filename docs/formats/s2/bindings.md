# Minecraft2.exe's engine bindings the port lacks

The 233 engine names S2's scripts call that the port had not bound: 114 that S1's scripts never call and 119 that they do (S1's port never bound them either).
For each, what the exe's C function does, where S2's scripts call it, how often the treasure room's path calls it, and what it needs.
The port's bindings traced in Minecraft2.exe live in their domain files under `packages/mcsm_game/lib/src/api/`, marked `tracedIn: GameExe.minecraft2`; the area page is [s2](../../areas/s2.md).

## Method

- Names and C addresses come from the binding registration stubs (1,425 names, [lua.md](lua.md)); 8 of the 233 names the survey found are script globals, not engine functions. [LOCAL]
- Each body was classified from its code: Telltale's bindings read their arguments, clear the stack (`lua_settop(L, 0)`) and return `lua_gettop`, so a body that only does that is a no-op, and one that pushes a fixed value is a constant. [EXE2] [LOCAL research/2026-11-03/s2c1/bindings_scan.py]
- Call sites are the calls in S2's decompiled scripts and its dialogs' script texts. [LOCAL]
- The path column counts calls in the running exe from the debug start's "Treasure Room Intro" button to the first timed choice, with every engine global wrapped in a counter after the project switch (the switch resets the Lua state; the scene load does not). [ORACLE2 ep201 Treasure Room Intro]
  - 186 engine functions run on that stretch: 175 the port binds, and 11 of the 233.
  - Calls during the episode's boot, before the switch, are not counted; the names its boot scripts call are marked "(boot)".

## On the treasure room's path [EXE2] [ORACLE2 ep201 Treasure Room Intro]

- `AgentFindInScene(name, scene)` is AgentFind restricted to one scene: the name through the engine's Symbol conversion (so case does not count: the sea temple's light composer finds `ui_panicMeter`'s scene agent, `ui_panicmeter`, by its scene's name), the scene through its scene argument, `Agent::Find(name, scene)`, the agent or nil (1,402 calls). [EXE2 0x14049a020]
- `AgentExistsInScene(name, scene)` is the same lookup returning a boolean (572 calls). [EXE2 0x14049a210]
- `SceneGetAgentSceneProps(scene, name)` returns that agent's property set in the scene (Game.lua passes the scene's name twice, for the scene agent). [EXE2 0x1404d5c40]
- `SceneAddWithOptions(name, options, fn, arg)` is SceneAdd's helper with an options table read for `agentPriority` (number), `callCallbacks` and `async` (booleans); SceneAdd passes no table. [EXE2 0x1404d4190, 0x1404d4140, 0x1404d8230]
- `SceneGetSceneCamera(scene)` returns the top camera of the camera layer the scene keeps at Scene+0x248 (its first), where `SceneGetCamera` returns the top layer's. [EXE2 0x1404d5550, 0x1404d5440, 0x1400e8cc0]
- `AgentSetRunning(agent, on)` sets a byte at +0x2cc of a component the agent owns (its walk animation state). [EXE2 0x1404c4830]
- `SetFreewalkEnabled(on)` stores the flag [0x141111fcc], which `GetFreewalkEnabled` and two engine functions read. [EXE2 0x140497150, 0x1404971a0, 0x1403a3210, 0x1405e1db0]
- `PlatformGetGPUMemory()` returns the adapter's memory in bytes divided by 1024 and times 1/1024 (MB); Game.lua only treats 1024 or less as a low-memory device. [EXE2 0x1404f2320]
- `FlushPerformanceMonitor()` flushes the engine's performance monitor and returns nothing. [EXE2 0x1404aaa80]
- `IsEngineWin10()` returns false. [EXE2]
- `AgentImportAgentPropertyKeyValues(to, from, prop)` (Minecraft2ReticleCameraControl.lua, 2 calls) is a 272-instruction property copy; the port copies `from`'s values of `prop`'s keys onto `to`. [EXE2 0x1404a0080] [INF]
- `RenderGetDisplayResolutions()` returns the display's modes as a list of `{x, y}` tables of numbers, which Menu_Options' Audio/Display menu sorts and lists; on the oracle's 1280 × 800 display it is the one mode `{x = 1280, y = 800}`. [EXE2 0x1404e1450] [ORACLE2 ep201 Treasure Room Intro]
  The port has no mode list and answers the device's size as the one mode.

## The boot [EXE2] [ORACLE2 boot values]

- The localization registry is `project_localization.prop`'s `Loc: Languages` (a `Map<Symbol,Localization::Language>`), read at start; S2's has nine languages and no Japanese. [LOCAL]
- `LocalizationGetAllInstalledLanguages()` returns, as Symbols in the map's order, the languages whose resource set exists (a flag set at load): french, Chinese, english, Traditional_Chinese, german, russian, spanish, portuguese, arabic. [EXE2 0x1404f3090, 0x14024acd0]
- `LocalizationGetAudioResourceSetName(lang)` is the language's `mAudioResourceSetName` (`EnglishAudio`, `""` for Chinese), nil for a language the registry lacks. [EXE2 0x1404f3710]
- `LocalizationGetSubgroupResourceSetName(lang, group)` looks the group's text up (201 → "201") in `mSubgroupToResourceSetName`: `French201`, `""` for a group the language lacks (english has none), nil for a language the registry lacks. [EXE2 0x1404f3a80]
- `ResourceSetReconfigure({name = value})` walks the table: a true value (a number is the priority) enables an existing set that is off, a false one disables an existing set that is on; both lists are applied together. [EXE2 0x1404d1740]
- `ResourceSetGetAll(name, dynamic, bootable, sticky)` lists the sets with the asked flags (bit 2 dynamic, 3 bootable, 4 sticky, as `ResourceSetIsDynamic`, `IsBootable`, `IsSticky` test them), as Symbols in Symbol order; with a name it lists none. [EXE2 0x1404d1c80, 0x1404d1420, 0x1404d1370, 0x1404d14d0]
- `PlatformGetGPUQuality` (2, 3 or 4 by an adapter score) and `PlatformGetGPUMemoryQuality` answer 4 and 4 on the oracle's card, which the port gives every player as a ruling; `PlatformGetGPUMemory` there is 4096. [EXE2 0x1404f22a0, 0x1404f2380]
- `ResourceEnableLowQualityPreload(on)` sets the preload packages' low-quality flag. [EXE2 0x1404d0170]
- `FileExists(name)` is whether the resource system can load the file: true for the episode select's pictures (`ui_carouselElementEpisode_imageEpisode1.d3dtx`, its `_jesse1` form, `ui_carouselDisplay_imageEpisode1_jesse7.d3dtx`), `ui_menu.dlog` and a file of an enabled episode set, false for a file only a set that is off holds (Ep205's `adv_beaconTownTwisted.scene` with Minecraft205 off), a name without its extension or one no archive has; case does not matter. [ORACLE2 boot values, the menu after a run]
  The port answers true for a file the slice holds and false for a path (the home directory's files, which the store keeps none of); S1's sessions keep their constant false.
- With these, S2's boot scripts run through and the treasure room's scene script opens its scene.

## The menus [EXE2 0x14024ade0, 0x14024acd0, 0x14024b710, 0x14024b260, 0x140249870] [LOCAL Menu_Main.lua, Menu_Languages.lua]

After the episode's reset to `_boot.lua`, Menu_Main.lua's start asks the localization registry and a few platform names; the port binds them (`localization.dart`).

- A language's flags (`mFlags`, +0x110 of the language): bit 2 installed, which `LocalizationSetInstalled` sets or clears (0x1404f3810) and `LocalizationGetAllInstalledLanguages` requires besides the resource set (0x14024acd0); bit 3 bidirectional (`LocalizationIsBidirectional`, 0x1404f3790; Arabic's 9). `LocalizationGetFlags` pushes them (0x1404f3880).
- The data marks English alone installed, but in the exe every language's flags carry the bit after the boot (Arabic 13, the others 4) and all nine are listed; the port starts every language whose set exists installed. [ORACLE2 boot values; ep201 Sea Temple Exterior: `research/2026-11-10/rest2/loc_probe.lua`]
- `LocalizationGetDownloadableLanguages(text, platform)` (0x1404f3c40) lists, in Symbol order, the languages whose `mPlatformToSyncFSLocation[platform]` isn't empty, leaving out the installed ones when `text` is true (0x14024ade0); on PC every language but English has a location: eight for `(false, "pc")`, none for `(true, "pc")` once all are installed [ORACLE2 ep201 Sea Temple Exterior].
- `LocalizationGetDisplayText`, `GetLanguageStringName` push `mDisplayText` and `mName`; `GetSyncFSLocation(lang, platform)` the platform's location or "" (0x1404f3330, 0x140249870); `GetAudioSyncFSLocation(lang, platform, subgroup)` and `GetAudioSyncFSLocations(lang, platform)` one subgroup's or the platform's table (0x1404f3410, 0x1404f3560); every getter pushes nil for a language the registry lacks.
- `LocalizationGetTextVersionNumber` and `LocalizationGetAudioVersionNumber` both read +0x118 of the language, `mVersionNumber`, so the audio version is the text's (Arabic 1/1, English 0/0 in the exe, where `mIndex` would give 17). [EXE2 0x1404f38f0, 0x1404f3960] [ORACLE2 ep201 Sea Temple Exterior]
- `LocalizationGetScriptedProperties(lang)` finds or makes the language's PropertySet in the prefs' "Loc: Language States" and pushes it (0x1404f39d0, 0x14024b260); the port keeps one per language for the session, parented on `module_localization_language_state.prop`.
- `FileGetExtension(name)` pushes the text after the last dot, "" without one. [EXE2 0x140506530, 0x140101a80]
- `NetworkAPICloudCheckLocalSize(location)` pushes the cloud store's local size, 0 without its manager (the port: 0). [EXE2 0x14050e3e0]
- `PlatformSupportsHLSVideo()` is true on Windows 8 or later with TTMediaEngine loaded (true in the oracle); the port, which plays no streamed video, answers false (a ruling). [EXE2 0x1404f2690, 0x1401def90]
- With these the cave return's run reaches the menu and stays there with no script error; the menus' other pages (S2f) call more unbound names.

## Scenes and walking on the path [EXE2] [ORACLE2 ep201 Treasure Room Intro]

- SceneAdd and SceneAddWithOptions share one helper; an absent `agentPriority` is 1000 and `callCallbacks` true. [EXE2 0x1404d8230, 0x1404d84c7]
- A scene keeps a list of camera layers, new ones in front (+0x240), and its first layer at +0x248; `SceneGetSceneCamera` answers that first layer's top camera. [EXE2 0x1400c8eef–0x1400c8f1d]
  In the intro it stays `cam_cutsceneChore` while `SceneGetCamera` turns to `cam_jesse_CU` at the choice. [ORACLE2 ep201 Treasure Room Intro]
- The UI and logic scenes S2's Lua adds on the path: logic, ui_overlay, ui_dialog, ui_inventory, ui_subtitle (at the episode boot), ui_reticle, ui_fryingPan, audio (the episode's first script), ui_notification (the choice) and ui_quicktimeEvent (with the next location's background add). [ORACLE2 ep201 Treasure Room Intro]
- At 26.9 s the intro's dialog runs `Game_PreloadAndAddScene("BeaconTown")`, whose `SceneAddWithOptions(adv_beaconTown.scene, {agentPriority, async})` loads the next location in the background over about ten frames. [ORACLE2 ep201 Treasure Room Intro] [LOCAL Game.lua]

## Pathing and movers [EXE2 0x1404e7e00, 0x140449d50, 0x1403f3ef0, 0x1403fa100, 0x1403fc270, 0x1403fc440, 0x1405c3380, 0x1404a1b30, 0x1404a0890] [ORACLE2 ep201 BeaconTown free walk]

- `PathAgentTo` (0x1404e7e00) calls the PathMover's PathTo (0x140449d50), which reads the agent's cached path properties: byte +8 must be set or no path is built, +0x10 goes to the mover (+0xc0), and +0x14, the agent's "Walk Radius" (set by the key callback 0x1405c3cb0), is the radius handed to the path build. [EXE2 0x140449f45–0x140449f61, 0x1405c3380]
- The walk-box path build (0x1403fa100) shrinks each portal by that radius at both ends for the A* crossing points, so a corner sits the radius away from the walk box's vertex along the portal edge; the line-of-sight prune (0x1403fc270, 0x1403fc440) and the closest-point retry are passed 0, so they test the full portals. [EXE2 0x1403fa291, 0x1403fa299, 0x1403fa7f0, 0x1403fa81e]
  The player's radius is 0.5 (Player.prop); with it the port's path to the mine from BeaconTown's free-walk start matches the exe's to 6e-5 m over 370 frames. [ORACLE2 ep201 BeaconTown free walk]
- The walk boxes' position query (`WalkBoxesPosOnWalkBoxes` with height −1, 0x1403f4bf0) and its closest point in a tri (0x1403f3190) run in single precision (SSE): per usable tri a ray down and a ray up from the point hit its plane, each hit's closest point in the tri is taken, the first within 1e-5 of its hit is returned at once, else the one nearest its hit over the best so far. [EXE2 0x1403f4bf0, 0x1403f3190]
  The closest point in a tri projects onto its plane with k = ((p.y·n.y + p.x·n.x) + p.z·n.z) − ((n.y·v.y + n.x·v.x) + n.z·v.z); an edge counts as outside where n·(e × w) < −1e-5, and the closest point on such an edge is a + d·t with t = ((d.y·p.y + d.x·p.x) + d.z·p.z − ((a.y·d.y + a.x·d.x) + a.z·d.z)) / (d·d), clamped to the ends (0x1403dd260); of several, the nearest by (dy² + dx²) + dz², the first on a tie. [EXE2 0x1403f3190, 0x1403dd260]
  The dot products of p and of a are each some hundreds on a town's walk boxes, so the difference rounds a few micrometres off the edge: Beacon Town's book store use position, (−65.1662521, 0, 4.71626186), goes to (−67.5187683, −1.74728484e-07, 0.18056035) inside tri 80, the same for inputs a few units in the last place apart, where the form from p − a puts it on the edge and, rounded to the Lua Vector's floats, just outside the tri, so a path's end snapped half a metre in (the walker's radius) and `AgentPathToAgent` failed its 0.25 m check: the store's Look At never ran. [ORACLE2 ep201 Beacon Town - Freewalk: `research/2026-11-21/ep201b/wbprobe.txt`]
- PathMover is no Periodic in S2 (its bases are Animation and `ListNode<PathMover>`): each new one is appended to a list of its own (head 0x141119da0), and the frame updates that list in creation order (0x140449a80, each mover with a path, by one of two update routines its +0xd4 bit picks) after the agent setup and before the ScriptManager step, where S1 updates its PathMovers among the Periodics after the triggers. [EXE2 0x140449720–0x1404497f6, 0x140449a80, 0x140127446]
  The rest of the frame keeps S1's order: the controllers (0x140123cf0), input, scenes, scripts, chores, NavCams, the walk animators' pre-pass (0x14039b8f0), `Mover::UpdateAll` (0x1403be390), the triggers (0x140396500), the Periodics, the DlgManager and the walk animators (0x14039bb70). [EXE2 0x1401271f0]
- The update (0x14044b020) and PathTo place and face through 0x14044ac40, which reads the agent node's world rotation, slerps it toward the path's direction and writes the place and facing into the PathMover's own transform value (+0xf0, rotation at +0x20, position at +0x30), not into the node. [EXE2 0x14044ad6c–0x14044ad8b, 0x14044ae15–0x14044ae61, 0x14044a41c, 0x14044b1b3]
  The node takes that place after the NavCams, by `Mover::UpdateAll` [INF which of the walk animators' pre-pass and the Movers writes it]: a Lua thread reading a walking Jesse in the script step gets the place the post-update of the frame before showed, and the post-update the new one, root and `LookHere` node alike. [ORACLE2 ep201 Beacon Town - Freewalk, the walk to the mine: `$MCSM_DATA/evidence/navcam/oracle/btnode`]
  So the script step, the chores and the NavCams read where the walker stood after the last frame, and a trigger fires in the frame the path brings its target in, a frame before the S1 order would; BeaconTown's four walks to their triggers land on the exe's frames with it. [ORACLE2 ep201 BeaconTown free walk]
- A pan camera's rig (Minecraft2ReticleCameraControl.lua) attaches its horizontal NavCam (`<cam>_reticleH`, made at the origin) to the camera's parent keeping its world place, and the NavCams' animations are the camera's `Pan Cam - Chore Horizontal` and `Vertical`; the dog-bone station's two chores key `absoluteNode` with no samples, and the exe shows the station from its parent's place (looking down at the wolf), so such a NavCam poses its camera at the identity in its parent's frame, as an empty KeyframedValue<Transform> gives its default. [ORACLE2 ep201 BeaconTown free walk, adv_beaconTown_stampyStacyIntro_wolfPuppy +23 frames: walk2 fix_544.png] [INF the empty value]
- `AgentRotateToWorld(agent, v)` returns v turned by the agent node's world rotation (+0x80, refreshed first when dirty), with no translation; nil without an agent. [EXE2 0x1404a1b30]
- `AgentEnableMover(agent, on)` gets or creates the agent's `Mover` (the chore-placement component, 0xf0 bytes) and clears bit 4 of its flags (+0x10) for a true argument, sets it for a false one; `Mover::UpdateAll` (0x1403be390, every Mover in its global list) skips the whole update of a Mover with the bit set, so the chores no longer write that agent's node. [EXE2 0x1404a0890, 0x14009ae00, 0x1403be78e–0x1403be798]
  CombatCharacter.lua disables a fighter's Mover while its attack plays within the target's collision distance, so the attack chore doesn't push it into the target.
- `DlgEvaluateGetNextChore(dlg, node)` answers nil when the dialog does not resolve or no node is given (the navigation's use paths pass none); with a node it pushes the chore handle an evaluation from that node (0x1402b0350) answers, or nil. [EXE2 0x1404fa7f0, 0x1404faa32–0x1404faa3a, 0x1402b0350]
  The evaluation runs in mode 2 (no update; the call's flag byte is 0, 0x1404faa7d) to the first visible node of type 3, 4 or 6 (chore, exchange, idle; the criteria built at 0x1402b03ca–0x1402b042e), and answers that node's chore handle (+0x150) when its type is one of the three. [EXE2 0x1404faa7d, 0x1402b03ca–0x1402b042e, 0x1402b04ac–0x1402b04ca]
  Navigate.lua hands it to `AgentPathToAgent`, which passes it to `PathAgentTo` as its third argument; what the path does with it is not traced (the port's `PathAgentTo` ignores it). [LOCAL Agent.lua, Minecraft2Navigate.lua]
- PathTo places and faces the agent at the new path's start at once (0x14044ac40, into the mover's transform value), and when the mover already had a path (+0x88) when it was called it then runs a whole update on the new path (0x140449af0: the frame's update, 0x14044b020 or 0x14044b200 by the +0xd4 bit, at the frame's dt): a walker re-pathed while walking loses no step, and one re-pathed after the Movers placed it (a harness drive's `every` code) gains one. A path from standing first moves in the next update. [EXE2 0x140449daf–0x140449dba, 0x14044a41c, 0x14044a440–0x14044a448, 0x140449af0–0x140449b17]
  The mover's place reaches the node after the chores' placement, and not while `AgentEnableMover(agent, false)` holds the agent: an attack's root motion (Jesse's `quickAttackB`, 2 m from the stray) leaves a walker on a path where the path puts him, and inside a zombie's collision distance, where CombatCharacter.lua turns his Mover off for the attack, he stands still for those frames while the path runs on and he takes its place again after. [ORACLE2 ep202 Beacon Town Rebuilt debug start, positions every combat frame: `$MCSM_DATA/evidence/ep202x/oracle/btrpos2`, `fight/poscmp2.py`] [INF that the path's place goes through the Mover]
  Beacon Town Rebuilt's first stray fight under a drive that re-paths Jesse every 30 frames: Jesse gains a frame's step at each re-request in the exe, and with the update the port's approach, the strays' shots and the fight's end land on the exe's frames. [ORACLE2 ep202 Beacon Town Rebuilt debug start, `$MCSM_DATA/evidence/ep202x/oracle/btrpos`, `fight/pos_cmp.py`]

## Input [EXE2 0x1404bc370, 0x140293aa0, 0x140292a20, 0x140292fb0]

- The input mapper keeps a map of pressed event codes (0x1410ba5c0) that the dispatch updates for each queued event before the maps see it: a begin adds its code with its x and y (a mouse move, 0x400 or 0x401, only when either value is outside ±1e-6), an end removes it. [EXE2 0x140292d55, 0x140292fb0]
- `InputMapperKeyPressed(code)` answers whether that map holds the code; Chase.lua reads W, A, S and D (or the left stick) through it each frame. [EXE2 0x1404bc370, 0x140293aa0]
- `AgentSetRunning(agent, b)` sets the walk animator's running byte, which picks the run speed scale of the new walk animator; `SetFreewalkEnabled(b)` and `GetFreewalkEnabled()` write and read the free-walk flag it requires ([walk-animator](walk-animator.md)). [EXE2 0x1404c4830, 0x140497150, 0x1404971a0]
- `GetTimeScale()` is the engine's time scale, 1 unless the debug HUD's `SetTimeScale` changed it.
- The key handlers' VK → code switch returns every key's own VK as its code (Backspace, Tab, Enter, Shift, Ctrl, Alt, Pause, Escape, Space, the page and arrow keys, Insert, Delete, digits, letters, the Windows keys, the numeric pad, F1–F12, Num Lock, the left and right modifiers, the OEM keys; VK 0xDF gives 0xC0) and 0, nothing posted, for the rest (F13–F24 among them); VK 1, 2 and 4 give the mouse buttons' platform codes 0x1080, 0x1081 and 0x302, as S1's do. [EXE2 0x1404783a0] [LOCAL research/2026-11-20/ep202i/vkmap.py]
- A left click reaches the maps as MouseL (816, 0x330) and then Confirm (768, 0x300) on the press, MouseL alone on the release: at the damaged town's first station the press ran `Input_OnMouseL` and `Reticle_OnMouseLDown` with 816 and `Peek_OnSelect` with 768 in the same frame, the release `Input_OnMouseL` with 816 type 1; A ran `Peek_OnLeft` with 65. [ORACLE2 ep202 Beacon Town Damaged, `$MCSM_DATA/evidence/ep202i/oracle/st1/handlers.json`]
- The window's mouse messages carry the agent under the cursor: a move onto a choice's button posts the rollover (800) with the button; the press posts MouseL (816) begin with it and the release MouseL end, and DialogChoices.lua takes the choice on the release (`Dialog_OnMouseL` maps the end). [ORACLE2 ep202 Wonderland Ride A, `$MCSM_DATA/evidence/ep202i/oracle/ra2/handlers_choice.json`]
- In a free build a right click posts MouseR (817) to `Build_OnRemove`, which removes the block under the cursor and gives its item back; a left click runs `Build_OnSelect`, which takes an inventory button's item into the hand, places the held block where the preview shows (on a face whose new slot is hidden behind another block, or outside the build, the preview is hidden and the click does nothing), removes with Remove Block in hand, and on the done button completes. [ORACLE2 ep202 Wonderland Ride A, `$MCSM_DATA/evidence/ep202i/oracle/ra3/handlers_build.json`] [LOCAL Build.lua]
- At a crafting table a click (MouseL begin) runs `Crafting_OnMouseL` with the agent under the cursor: an inventory button takes up its stack, a slot (`obj_logicalCrafting<Slot>`, picked by its Selectable box, not the table under it) takes the held item, and the confirm button, shown 27–28 frames after the grid holds a recipe, crafts; a click within 0.5 s of the last is dropped. [ORACLE2 ep202 Wonderland Ride B (Lukas), `$MCSM_DATA/evidence/ep202i/oracle/cr8`] [LOCAL Crafting.lua]

### The cursor on an agent [EXE2 0x1404b5290, 0x1403dce60]

- `CursorGetPointOnAgent(agent)` is where the cursor's ray enters the agent's Selectable box, in the world; Build.lua's GetSideFromAgent picks the face a block goes on from it, so a free build places no block without it.
- The ray starts at the agent's scene camera and runs 10000 units through the cursor's pixel; both ends go into the agent's frame (less its position, rotated by its rotation's conjugate).
- The box is the Selectable component's (min at +0x20, max at +0x2c), and it answers only while the component's byte +0x44 is set [INF: Game Selectable].
- Each end gets an outcode (x below 4, above 8; y below 2, above 1; z below 0x10, above 0x20); when either end is inside, the answer is the ray's start (both branches store it); when the codes share a bit, the ray misses.
- Otherwise each face the codes' exclusive or names is tried in the order x, y, z (below, then above): the parameter t = (plane − start) · (1 / d) with its other two coordinates start + t·d inside the face; the least t below 2 wins, its point start + t·d.
- The point goes back to the world (rotated, plus the agent's position); no agent, camera, box or hit gives (0, 0, 0).

## The treasure room's branches and its end [ORACLE2 ep201 Treasure Room branches] [LOCAL Game.lua, DialogChoices.lua]

- After the first choice the scene is dialog to its end: three more timed choices (each three answers and the timer's "..."), no QTE and no free walk; no engine name the port had not bound runs on any of the four branches.
- A choice's timer is `ui_dialog_timer` played at a time scale of its length over the time left in the choices' idle exchange (`ControllerGetLength − ControllerGetTime` of `DlgGetCurPlaybackController`); when it ends the Lua thread logs "Dialog Choice Timeout" and activates the default choice.
- The intro's `cs_Enter2` start carries `Game - Load Script On End` = BeaconTown with the swap flag, so `OnStartNode` calls `Game_PreloadAndAddScene("BeaconTown", nil, instance)`: the next location is added in the background and, when that dialog instance ends, `Game_SwapScene` ends the treasure room.
- With `adv_beaconTown.scene` missing (the slice's case, and the reference's, whose `ResourceExists` answers false for it), `Game_PreloadAndAddScene` starts the wait at once and `Game_SwapScene` takes the `Game_EndScene` path: `EndScene`, then `LoadScript("BeaconTown.lua")`, whose reset runs `SceneOpen(adv_beaconTown)` on the next frame; the slice ends there.
- Dropping only the background add (`SceneAddWithOptions`), as the first reference did, leaves the wait unstarted: the exe stays in the treasure room in Navigate mode.

## The save slot's event log on the path [ORACLE2 ep201 Treasure Room branches] [LOCAL SaveLoad.lua, GameOverrides.lua]

- `Checkpoint("cs_enter2")` in the intro saves (`SaveMe(autosave)`); the save's `OnSave` starts the slot's log `_<slot>_id` and logs "Save Serial" 1, so the log holds the scene from there: "Executing Dialog Node" for each node, "Dialog Choice" (the choices node), "Button Press" (unkept), "Dialog Choice Time" (0.0667 s after a click two frames after the input opens), "Dialog Choice Timeout" and, at the end, "End Scene".
- The Lua side logs the same calls on the same frames as the port on every branch (`CreateEventLogEvent` wrapped in the exe).
- The exe's ids run ahead of the port's by 1 to 16 over a branch: around the save and before some node executions it numbers events the log does not keep and Lua does not make, so they come from the engine; which ones is not traced. [INF]
- In the harness's debug start a fresh slot set after the project switch already has a save (Save Serial 1) when the button's script starts, from the episode's first frames; which code saves is not traced. [INF]
  The branch reference therefore switches to a second fresh slot at the scene script's first frame, as the port's debug start has a slot with no saves.

## Scene swaps [EXE2 0x1404d5c40, 0x1404d4260, 0x140084640, 0x1400823ed, 0x1404d44f0, 0x1400c0370, 0x1400c0f7d, 0x1400d0720, 0x1404c2270, 0x1404e27f0, 0x1404d6c70] [ORACLE2 ep201 new game]

S2's Game.lua moves between locations by adding the next scene in the background and swapping to it (`Game_AddScene`, `Game_PreloadAndAddScene`, `Game_SwapScene`); the recap → treasure room → BeaconTown path takes it.

- `SceneGetAgentSceneProps(scene, name)` takes the scene as a resource handle: for a scene that is not open it answers the agent's set from the scene's file without opening it (`adv_beaconTown.scene`'s own agent: has `scene.prop`, its "Scene - Dialog Node" `cs_enter`); the same set comes back later, a value set on it kept; nil for an agent or scene the file lacks.
  `Game_AddScene` refuses a scene whose scene agent's set lacks `scene.prop`, so without it no background add is made.
- Each scene has an agent priority (+0x1dc): `SceneAddWithOptions`' `agentPriority` (1000 when absent), `SceneSetAgentPriorities({[scene] = n})` (a negative or unchanged value is skipped; a change rebuilds the name map).
- The engine's agent name map (`Agent::Find`) holds one agent per name: a new agent replaces the entry only when its scene's priority is strictly higher, and the rebuild after a priority change walks every agent and replaces an entry only for a strictly higher priority; agents of a scene still loading or being removed are left out.
  So once `Game_SwapScene` gives the next scene 1000 and the last one the next scene's old priority, the next scene's agents answer by name (the treasure room's Jesse over the recap's).
- An agent's `Scene: Location Info` finds its parent among its own scene's agents first, not through the name map: with the sea temple's interior open, `Game_PreloadAndAddScene("SeaTempleInteriorCenter")` adds the centre, and the centre's `obj_swordPrismarineSoldier03` (on `Prismarine Soldiers03`'s hand in its scene file) answers `AgentGetParent` with the centre's `Prismarine Soldiers03` (`AgentGetScene` the centre) from the add on, before and after the swap removes the interior's soldier of that name. [ORACLE2 ep201 Sea Temple Interior, the centre's add and swap: `data/evidence/origin/oracle/c.log`]
- `SceneRemoveAsync(scene, callback)` queues the scene's remove with its async flag and the callback; the queue's processing takes the scene out of the active list at once and moves it to a list whose per-frame state machine destroys its agents over the next frames, then calls the callback; `SceneRemove` queues the same without the flag and removes at once.
  So in the frame after `Game_SwapScene`'s `Game_RemoveScene`, the old scene's agents still answer by name with their props in the thread walk, and the scene has left the active list by that frame's end; its chores end a frame later. Ep205's Control Center swap shows it: Build.lua's scene-start callback reloads `freeBuild_controlPuzzle` with a `WaitForNextFrame` in the middle, and its 21 block placements read the build's `Free Build - Dimensions` in that next frame (exe frame 1704, the Control Center gone from the active list after it, its idles ending at 1705). [ORACLE2 ep205b ccM: `$MCSM_DATA/evidence/ep205b/oracle/ccM`, the swap probe's `DIM` lines]
- `ScriptManagerSetCurrentScriptName(name)` stores the name `ScriptManagerGetCurrentScriptName` answers; `Game_SwapScene` sets the next scene's script, so a swap changes the current script without a LoadScript.
- `RenderEffectPreloadRecordScene(scene)` returns false unless the effect preload recorder is on (development only).
- `SceneRemoveOnCameraChangeCallback(scene, name)` erases the first camera-change callback of exactly that name and returns whether it found one.
- A scene closed and opened again keeps its agents' props (the reopened camera's `AgentGetProperties` is the same set), but the key callbacks Lua put on them (`PropertyAddKeyCallback`) go with the agents: a counting callback added on the recap camera's lens keys in its first visit runs 8 times there and never after the reopen, while the reopened scene's own CameraLens.lua callbacks run; an agent table kept from the first visit reads an empty name and nil keys after the close, in the exe as in the port. [ORACLE2 ep202 the recap's debug start, `data/evidence/ep202/oracle/keycb_count.txt`, `old_agent.txt`]
- GameApp.exe drops them the same way: a callback on `ui_notification_background`'s "Runtime: Visible" runs at each change before `SceneRemove("ui_notification")` and at none after `SceneAdd`, though the agent's props are the same table. [ORACLE ep101 adv_forestTreehouse, `$MCSM_DATA/evidence/oneengine/oracle/b3-keycallbacks.txt`, `b3-kc-1.json`, `b3-kc-2.json`]

## Playback: buttons' sounds and choice icons [EXE2 0x1404aca70, 0x1404ac500, 0x1404accb0, 0x1404b2cc0]

- `SoundGetGuidFromProperty(props, key)` looks the key (a string, made a Symbol) up in the set and its parents and, when its value is a `SoundEventName`, returns the event GUID as a Symbol; otherwise nil.
- `SoundPlayEventByGuid(guid [, volume = 1 [, f = 0 [, scene]]])` reads its arguments as `SoundPlayEventByName` does (0x1404accb0) and plays the event through the sound system's main-thread play (0x14023c500); it returns the event's playback controller.
- On the treasure room's path Button.lua's key holds no `SoundEventName`, so the click plays no Lua sound, and the exe's only `ui_press` there is the button's emitter. [LOCAL] [ORACLE2 ep201 Treasure Room Intro]
- `ChoreGoToPauseAndKill(chore, time [, agent, as …])` makes a PlaybackController, plays the chore at priority 9999999 with the remap pairs (from argument 3), sets it active, sets its time, plays it and sets its end flag (8), so the chore gives the pose at that time once and its next update ends it; it returns nothing.

## Past CaveWonders [EXE2 0x1404f77b0, 0x1404f7820, 0x140503d90, 0x1406577f0, 0x1404f83c0, 0x14049c030, 0x1404c71d0, 0x1404c8d60, 0x140124020]

Names Ep201's scenes after CaveWonders call that the port lacked; an unbound one returns nothing.

- `DlgSelectChoice(instance, id)` (0x1404f77b0) and `DlgPreSelectChoice(instance, id)` (0x1404f7820) share 0x140503d90: find the dialog instance, set the id's input in the input map only if the id is one of the instance's registered choice inputs (S1's rule, [dialog-choices](../telltale/dialog-choices.md)), and hand back the instance.
- `DlgPreSelectChoice` then runs 0x1406577f0 on the instance, which reads its "dlg active instance choices" and "dlg pending instance choices" values (the keys CancelChoices clears, [dialog](dialog.md) "CancelChoices") and works through them: the choice is taken at once, in the update whose Choices node registered it, where a `DlgSelectChoice` there is taken at the next update's choice pass; the order hall's ten verb uses each start their child on the exe's frame so, and a frame later each without it [ORACLE2 ep201 Order Hall Treasure Room, `$MCSM_DATA/evidence/rest/oracle/oh`].
- DialogChoices.lua calls it for the verb the player picked with the reticle (Reticle.lua's `Dialog_PreSelectChoice` before `Navigate_PathToAndUseAgent`): when the use reaches the verbs' choices node, its choices are never shown. Unbound, every use whose verbs come from a reticle choices node (the sea temple's imprint door, the guardian drops, the order hall's armour) waited on a choice no UI showed. [LOCAL DialogChoices.lua, Reticle.lua]
- `DlgNodeGetNextNode(dlg, node)` (0x1404f83c0) finds the node by name or id and pushes the node table of the node its next link names, nil without one; Dialog.lua's `Dialog_GetTextInChain` walks a chain of text nodes with it.
- `AgentIsAncestor(agent, ancestor)` (0x14049c030) walks up from the agent's node through its parents' agents: true on reaching the second agent, false at the root, nil without both agents; the end of the episode's cover flow asks it.
- `Analytics_RecordEvent` (0x1404c71d0) clears its arguments and returns nothing.
- The `kEventCode…` key constants are Assets.lua's, which ProjectInclude.lua and _system.lua require in tool builds only, so they are nil in the shipped game: Chase.lua's `InputMapperKeyPressed(kEventCodeW)` asks for no key, and a drive keys QTEs by code (W 87, S 83, A 65, D 68, E 69, Q 81). [LOCAL]
- `PathAgentTo` returns a controller (`tostring` "Controller") where the port's returns a `T3 Object`; no shipped script reads it. A path at a point off the walk boxes stops at their edge on both sides within 3e-5 m (SeaTempleInteriorCenter's stairs). [ORACLE2 ep201 Sea Temple Int. Center]
- `ControllerFind(name)` (0x1404c8d60) makes the name a Symbol and walks the engine's list of controllers (head 0x1410b92f8, next at +0x28) comparing each one's name Symbol (+0x48), keeping the last match; the constructor (0x140124020) appends to the list's tail, so the answer is the newest controller of that name, nil without one. The sea temple's peek (a dialog script setting its background chore's contribution) and its centre's QTE prompts ask it.
  A nested chore resource's controller, made after its chore's own, is the newer one: for a chore played as its master cut the answer is the cut's original, on the original's time. Ep205's `env_towerOfficeTwisted_cs_Exit_1` plays as `(Timing Edit) …`, whose `Time` curve takes its original from 2.567 s to 4.105 s in one frame; the controller found has the original's length (29 s, the cut's is 28 s) and its time makes that jump (`$MCSM_DATA/evidence/ep205h/oracle/b9t_stages.txt`). [ORACLE2 ep205 Tower Office, cs_Exit_1]

## No-ops and constants [EXE2]

- 17 bodies do nothing but clear their arguments (no-ops), and 28 return a fixed value (one more returns a fixed integer through the iOS store); the port binds the 45 so (`season2.dart`).
- `GameMode` returns its arguments unchanged. [EXE2 0x1404c2530]
- `GetTimeScale` returns the engine's time scale [0x14101f414] (1.0 at start), which the tick reads; `SetTimeScale` clamps its argument to [0, 10], stores it there and sets [0x14101f409]. [EXE2 0x1404c0e80, 0x1404c0ec0, 0x14011c6c9]
- `PlatformGetGPUQuality` returns 2, 3 or 4 from an engine value. [EXE2 0x1404f22a0]

## Facebook [EXE2 0x14050ffe0, 0x140510100] [LOCAL Social.lua]

- Social.lua's boot calls `FacebookSetAppId(id)` and `FacebookSetPermissions(text)` when social sharing is on, as it is at every start.
- Each reads its first argument as a string, clears the stack and returns nothing; the string goes into the engine's Facebook object (the app id at +8, the permissions at +0x10 of the object at [0x14113c4c8]), which only the Facebook login reads.
- The port binds both so (`api/platform.dart`); the login and the access token stay offline.

## Vector deltas [EXE2 0x1404eb6f0, 0x1404eb940]

- `VectorGetYawDelta(a, c)` and `VectorGetRollDelta(a, c)` are one routine about two axes held in engine globals, (0, 1, 0) and (0, 0, 1) (0x14101f530, 0x14101f570). [EXE2 0x1404eb6f0, 0x1404eb940]
- Both vectors are normalised in float, length² as (y² + x²) + z², left unscaled below 1e-20; then axis · (a × c) and a · c in float, in a fixed order, and the CRT's `atan2f`.
- 308 cases, edge cases included, give the exe's bits in the port. [ORACLE2 probe vector deltas]
- S1's port computes the yaw delta in double; S2 sessions get this float routine instead.

## Numbers as vectors [ORACLE2 boot]

- Minecraft2.exe's LuaToVector3 makes a number n the vector (n, n, n): `Vector(0.5)` is (0.5, 0.5, 0.5), `VectorScale(0.5, 2)` is (1, 1, 1), `VectorLength(2)` is 3.4641; a string is still read as "x,y,z", a table's x, y, z (missing ones 0), and nil as no vector (`VectorScale(nil, 2)` is the origin). S1's reading of a number as "x,y,z" ([agents](../telltale/engine-api/agents.md) "Transforms and math") is GameApp.exe's.
- A Vector3's `+` and `-` take any operand LuaToVector3 reads, on either side: `Vector(1, 2, 3) + 0.5` is (1.5, 2.5, 3.5), `0.5 - Vector(1, 2, 3)` is (−0.5, −1.5, −2.5), `+ "1,2,3"` adds (1, 2, 3); nil and booleans raise "bad argument #2 to '__add' (Vector3 expected, got nil)". `*` with a number scales, two vectors give their dot product, and `/` is no metamethod. (`data/evidence/ep202/oracle/vector_number.txt`, `vector_number2.txt`)
- The snow golem's first stage meets it: CombatSnowGolemAI.lua sets a fired snowball's `projectileVelocity = 0.5` (a number) when its upward speed is over 0.5, and WeaponRanged.lua's flight thread goes on with `VectorScale(velocity, dt)` and `AgentGetWorldPos(projectile) + velocity`; in the exe the snowball flies on at (0.5, 0.5, 0.5) m/s plus gravity. [LOCAL CombatSnowGolemAI.lua, WeaponRanged.lua]

## Physics moves [EXE2 0x1404ee7a0, 0x140341bb0, 0x140342770] [LOCAL CombatMagmaCubeAI.lua]

- `PhysicsMoveAgent(agent, velocity, acceleration, applyToNode, mode, duration [, bounce [, bounceFactor]])` starts the agent's physics mover as the `PhysicsMoveAgentTo*` moves do ([engine-api/combat](../telltale/engine-api/combat.md) "Physics movers"), with the velocity and acceleration given instead of worked out from a target. [EXE2 0x1404ee7a0]
- Its mode is a string: "time" is mode 0, which ends after the duration; "stopped", and anything else (nil too), is mode 1, which has no duration and runs until it is stopped or replaced. [EXE2 0x1404ee7a0, strings 0x140cb49b0, 0x140c99ed8]
- The start stops the agent's current move without its done-moving callbacks and takes the node's local position as the start and current position. [EXE2 0x140341bb0]
- Arguments 7 and 8 are read only when given (a ground bounce and its factor, 0.5 by default); the shipped Lua never passes them, and the port does not model them. [EXE2 0x1404ee7a0, 0x140342770]
- Its one caller is the magma cube's death (`PhysicsMoveAgent(agent, Vector(0, 0, 0), Vector(0, 0, 0), true, nil, nil)`), which ends a leap where the cube is; unbound, the death thread raised a script error before `CombatCharacter_Death`, the cube never died and Ep204's Romeo challenge could not be won.
- The mode-1 update writing the start position every frame is the port's S1-traced update with no duration end [INF]; S2's own update is not traced.

## Enlighten [EXE2 0x1404e0f50, 0x140174290]

- `RenderEnlighten(b)` reads its first argument as a boolean, clears the stack and sets render feature 11's disabled bit to `not b`: the scene's Enlighten update then stops ([enlighten](enlighten.md) "Where it runs").
- `RenderEnlightenTexture(b)` and `RenderLightmaps(b)` write flags no code reads ([enlighten](enlighten.md) "Shader and Lua side").
- No shipped script calls them (the debug tools' only); the port binds all three where Minecraft2.exe's names are (`mcsm_game/lib/src/api/enlighten.dart`).

## The inventory

Group: S2 for names only S2's scripts call, S1 for names S1's scripts call too.
Exe: the body's kind and size; constants name their value.
Needs: done (bound now), or what binding it takes:
scenes (S2's scene options and agent priorities), walk (S2's locomotion state, with snapshot fields), props (property copies and globals), dialog-ui (S2's dialog and choice UI, nodes inserted at run time), input (input maps built from Lua, cursor queries), chores, audio (UI sounds by GUID), look (preload packages, shader scale, quality queries), resources (resource-set reconfiguration and language sets), saves (the S1 import and the event log), engine (engine queries), menus (S2's menus, S2f), offline (the online, store and account functions, to their offline results), tools (only tool and debug scripts call it; the shipped game never does).

| Function | Group | Exe | S2 call sites | Path | Needs |
|---|---|---|---|---|---|
| `AgentEnableMover` | S2 | real, 84 ins. [EXE2 0x1404a0890] | 4: CombatAdminRivalAI, CombatCharacter |  | walk |
| `AgentExistsInScene` | S2 | real, 66 ins. [EXE2 0x14049a210] | 64: AutoFocuser, Beam, Button +23 | 572 | done |
| `AgentFindInScene` | S2 | real, 87 ins. [EXE2 0x14049a020] | 77: AutoFocuser, Beam, Button +31 | 1402 | done |
| `AgentImportAgentPropertyKeyValues` | S2 | real, 272 ins. [EXE2 0x1404a0080] | 2: Minecraft2ReticleCameraControl | 2 | done |
| `AgentIsAncestor` | S1 | real, 149 ins. [EXE2 0x14049c030] | 3: CoverFlow, Widget |  | done (S2) |
| `AgentRotateToWorld` | S2 | real, 59 ins. [EXE2 0x1404a1b30] | 2: Button, CombatCharacter |  | walk |
| `AgentSetName` | S1 | real, 56 ins. [EXE2 0x14049bf40] | 2: LightComposerCharacter |  | props |
| `AgentSetRunning` | S2 | real, 55 ins. [EXE2 0x1404c4830] | 2: Minecraft2Navigate, Navigate | 2 | done |
| `AgentSetWorldPosFromCursorPos` | S1 | real, 137 ins. [EXE2 0x14049e6f0] | 2: CoverFlow |  | input |
| `AgentToModels` | S1 | real, 173 ins. [EXE2 0x140497500] | 1: Tools |  | tools |
| `AnimationGetLength` | S2 | real, 54 ins. [EXE2 0x1404a6460] | 1: Tools |  | tools |
| `Base64ToSymbol` | S2 | real, 68 ins. [EXE2 0x1404c3930] | 2: Menu_SaveFileCreator |  | saves |
| `BeginOffersEnumeration` | S1 | constant false, 14 ins. [EXE2 0x140506dd0] | 8: ServerConnect_PlatformAndroid, ServerConnect_PlatformPS3, ServerConnect_PlatformPS4 +5 |  | done |
| `BeginPurchaseEpisode` | S1 | constant false, 14 ins. [EXE2 0x140507140] | 8: PurchaseManager |  | done |
| `BeginUpdateEpisodes` | S1 | constant false, 14 ins. [EXE2 0x1405072a0] | 1: Menu_Main |  | done |
| `CheckEDATKey` | S1 | real, 39 ins. [EXE2 0x1405072e0] | 1: DLCStatus |  | offline |
| `ChoreGetAgentAttachment` | S1 | real, 206 ins. [EXE2 0x1404af9c0] | 1: Tools |  | tools |
| `ChoreGetAgentNames` | S2 | real, 138 ins. [EXE2 0x1404af5d0] | 15: Camera, LightComposerCharacter, ProductionReport +1 | the chore's agent names as an array from 1 (`ChoreGetAgents`' from 0), by handle or file name; nil for a missing chore and for nil [ORACLE2 ep201 Sea Temple Interior, `research/2026-11-18/lightcomposer/agent_names.txt`] | done |
| `ChoreGoToPauseAndKill` | S2 | real, 308 ins. [EXE2 0x1404b2cc0] | 24: DialogChoices, Menu_CrowdPlayMessaging, Reticle +2 |  | done |
| `ChoreResourceRemoveAnimatedValue` | S1 | real, 109 ins. [EXE2 0x1404b1bd0] | 1: Tools |  | tools |
| `ChoreSetAttachmentAgent` | S1 | real, 171 ins. [EXE2 0x1404b07b0] | 1: Tools |  | tools |
| `ControllerFind` | S2 | real, 68 ins. [EXE2 0x1404c8d60] | 6: Chase, SeaTempleInteriorCenter, env_caveWondersTunnels (dlog) +1 |  | done |
| `CreateSessionEventLog` | S2 | real, 211 ins. [EXE2 0x1404aa4c0] | 1: SessionLog |  | saves |
| `CursorEnableRelativeMode` | S1 | no-op, 14 ins. [EXE2 0x1404b5730] | 1: Reticle |  | done |
| `CursorGetPointOnAgent` | S2 | real, 283 ins. [EXE2 0x1404b5290] | 1: Build |  | done |
| `DeleteEventsInRange` | S2 | real, 77 ins. [EXE2 0x1404a9bd0] | 1: SaveFileImporter |  | saves |
| `DisableEpisode` | S1 | no-op, 11 ins. [EXE2 0x140506fd0] | 2: LocalContentManager |  | done |
| `DlgAddNode` | S1 | constant nil, 13 ins. [EXE2 0x1404ff0e0] | 8: DialogChoices, Reticle, Station +2 |  | done |
| `DlgCollectAllNodesInChain` | S1 | constant nil, 13 ins. [EXE2 0x1404fb280] | 1: Tools |  | done |
| `DlgEvaluateGetNextChore` | S2 | real, 241 ins. [EXE2 0x1404fa7f0] | 2: Minecraft2Navigate, Navigate |  | dialog-ui |
| `DlgGetActorAgentNames` | S1 | constant nil, 13 ins. [EXE2 0x1405024b0] | 1: Tools |  | done |
| `DlgGetExchangeNodeSpeakers` | S1 | real, 246 ins. [EXE2 0x1404fd220] | 1: ToolDialog |  | tools |
| `DlgGetExchangeNodeText` | S1 | real, 254 ins. [EXE2 0x1404fca70] | 1: ToolDialog |  | tools |
| `DlgGetExchangeNodeTextIDs` | S1 | real, 268 ins. [EXE2 0x1404fce30] | 1: ToolDialog |  | tools |
| `DlgGetJumpBehavior` | S1 | real, 188 ins. [EXE2 0x1404feb40] | 1: ToolDialog |  | tools |
| `DlgInsertNode` | S2 | real, 191 ins. [EXE2 0x140501ca0] | 22: DialogChoices, Reticle, Station |  | dialog-ui |
| `DlgNodeSetScriptRuleVisibility` | S1 | real, 170 ins. [EXE2 0x1404ffc80] | 4: AutoPlay, Station |  | dialog-ui |
| `DlgObjectPropsGetToolProps` | S2 | constant nil, 19 ins. [EXE2 0x1404fc350] | 2: DialogChoices, Reticle |  | done |
| `DlgPreSelectChoice` | S2 | real, 51 ins. [EXE2 0x1404f7820] | 1: DialogChoices |  | done |
| `DlgResetConditionNodeElements` | S1 | real, 69 ins. [EXE2 0x140501b40] | 1: AutoPlay |  | dialog-ui |
| `DlgResetSequenceNodeElements` | S1 | real, 70 ins. [EXE2 0x140501510] | 1: AutoPlay |  | dialog-ui |
| `DlgSetNodeIdle` | S1 | constant false, 14 ins. [EXE2 0x140501c60] | 1: Tools |  | done |
| `DlgSetNodeName` | S1 | real, 170 ins. [EXE2 0x140500500] | 10: DialogChoices, Reticle, Station +1 |  | dialog-ui |
| `DlgSetObjUserPropsValue` | S2 | constant false, 14 ins. [EXE2 0x1404fbfa0] | 5: Credits, DialogChoices, Reticle |  | done |
| `DlgSetSequenceNodeConditionalData` | S1 | real, 188 ins. [EXE2 0x140501230] | 2: AutoPlay |  | dialog-ui |
| `DlgSetTimeCondition` | S2 | real, 145 ins. [EXE2 0x140500d20] | 2: DialogChoices, Reticle |  | dialog-ui |
| `DlgStartGetOutputIndex` | S1 | real, 173 ins. [EXE2 0x1404fee00] | 1: ToolDialog |  | tools |
| `DlgTextNodeSetText` | S1 | real, 169 ins. [EXE2 0x140501f80] | 4: Station, Tools |  | dialog-ui |
| `DlgUserPropIsLocal` | S1 | real, 180 ins. [EXE2 0x1404fbfe0] | 1: ToolDialog |  | tools |
| `DownloadDocumentsFromServer` | S1 | real, 167 ins. [EXE2 0x140512860] | 6: DlgNodeUsageData, MenuServedContentUtils, Menu_SaveFileCreator +2 |  | offline |
| `EffectDevResetEffect` | S2 | no-op, 15 ins. [EXE2 0x14050fd90] | 1: DebugMenuUtilities |  | done |
| `EffectDevToggleFeature` | S2 | no-op, 19 ins. [EXE2 0x14050fd40] | 1: DebugMenuUtilities |  | done |
| `EffectEnableDevFeatures` | S2 | no-op, 14 ins. [EXE2 0x14050fca0] | 2: DebugMenuUtilities |  | done |
| `EffectGetDevFeatures` | S2 | no-op, 11 ins. [EXE2 0x14050fdd0] | 1: DebugMenuUtilities |  | done |
| `EffectHasDeveloperOptions` | S2 | constant false, 14 ins. [EXE2 0x14050fc60] | 1: DebugMenuUtilities |  | done |
| `EngineGetVersion` | S2 | real, 37 ins.: the fixed string "v27 - 03/2017" [EXE2 0x1404edce0, text at 0x140cc53b8] | 1: Menu_About |  | done |
| `EventLogIsPaused` | S2 | real, 73 ins. [EXE2 0x1404aa800] | 1: SaveLoad |  | saves |
| `EventLogSetPaused` | S2 | real, 72 ins. [EXE2 0x1404aa940] | 4: SaveLoad |  | saves |
| `FacebookGetAccessToken` | S2 | real, 51 ins. [EXE2 0x140510330] | 1: Social |  | offline |
| `FacebookRequestAccessToken` | S2 | real, 66 ins. [EXE2 0x140510210] | 1: Social |  | offline |
| `FacebookSetAppId` | S2 | real, 62 ins. [EXE2 0x14050ffe0] | 1: Social |  | done |
| `FacebookSetPermissions` | S2 | real, 61 ins. [EXE2 0x140510100] | 1: Social |  | done |
| `FileCopy` | S1 | real, 122 ins. [EXE2 0x1405067b0] | 1: Tools |  | tools |
| `FileDelete` | S1 | real, 66 ins. [EXE2 0x140506070] | 2: ChoreUtilities, Tools |  | tools |
| `FileFindFirst` | S2 | real, 182 ins. [EXE2 0x140505a00] | 2: Tools, _resourcedescriptions_project |  | resources (boot) |
| `FileGetExtension` | S1 | real, 55 ins. [EXE2 0x140506530] | 7: Assets, Menu_Languages, Tools |  | done |
| `FileMakeWriteable` | S1 | real, 56 ins. [EXE2 0x140506980] | 2: Tools |  | tools |
| `FlushPerformanceMonitor` | S2 | real, 12 ins. [EXE2 0x1404aaa80] | 1: LightComposerCommon | 15 | done |
| `GameMode` | S1 | returns its arguments, 8 ins. [EXE2 0x1404c2530] | 4: Boot, BootTitle, EpisodeBoot +1 |  | done |
| `GetEpisodePriceString` | S1 | constant false, 14 ins. [EXE2 0x140507100] | 6: ServerConnect_PlatformPS3, ServerConnect_PlatformPS4, ServerConnect_PlatformVita +3 |  | done |
| `GetGenericTextBoxResults` | S1 | real, 43 ins. [EXE2 0x1404ef670] | 1: Menu_TextEntry |  | menus |
| `GetHeapSizeMB` | S2 | real, 23 ins. [EXE2 0x1404c0790] | 1: Game |  | engine |
| `GetNeedResetEngine` | S1 | real, 15 ins. [EXE2 0x1404c32a0] | 1: BootTitle |  | resources |
| `GetPasswordBoxResults` | S1 | real, 96 ins. [EXE2 0x1404ef260] | 2: Menu_TextEntry, UserManager_TTAuthentication |  | menus |
| `GetProjectName` | S1 | real, 15 ins. [EXE2 0x1404c0450] | 1: CrossTitleSaveManager |  | resources |
| `GetResetCode` | S1 | real, 23 ins. [EXE2 0x1404c3370] | 1: BootTitle |  | resources |
| `GetTimeScale` | S2 | returns engine state 1.0, 14 ins. [EXE2 0x1404c0e80] | 2: Chase, DebugHUD |  | engine |
| `HttpDeleteAndWait` | S2 | real, 76 ins. [EXE2 0x140511780] | 1: Social |  | offline |
| `HttpGetAndWait` | S1 | real, 73 ins. [EXE2 0x140511530] | 1: Jira |  | tools |
| `HttpParseJson` | S1 | real, 115 ins. [EXE2 0x1405118b0] | 4: CrowdPlay, PurchaseManager, ServerConnect_PlatformIOS +1 |  | offline |
| `HttpPostAndWait` | S2 | real, 76 ins. [EXE2 0x140511650] | 2: CrowdPlay, Social |  | offline |
| `IOSStoreCanMakePayments` | S1 | constant false, 14 ins. [EXE2 0x1404f17f0] | 1: PurchaseManager |  | done |
| `IOSStoreGetPurchasedProductQuantity` | S1 | constant integer, 18 ins. [EXE2 0x1404f1930] | 1: ServerConnect_PlatformIOS |  | offline |
| `IOSStorePurchase` | S1 | no-op, 24 ins. [EXE2 0x1404f1870] | 1: PurchaseManager |  | done |
| `IOSStoreRequestProductData` | S1 | real, 103 ins. [EXE2 0x1404f1650] | 1: ServerConnect_PlatformIOS |  | offline |
| `IOSStoreRestoreTransactions` | S1 | no-op, 11 ins. [EXE2 0x1404f1900] | 1: PurchaseManager |  | done |
| `IOSStoreSetPaymentQueueCallback` | S1 | no-op, 15 ins. [EXE2 0x1404f1830] | 2: PurchaseManager |  | done |
| `IOSStoreVerifyReceipt` | S2 | no-op, 11 ins. [EXE2 0x1404f18d0] | 1: ServerConnect_PlatformIOS |  | done |
| `InputHasMouse` | S2 | constant true, 14 ins. [EXE2 0x1404be210] | 1: Input |  | done |
| `InputMapperAddEvent` | S1 | real, 157 ins. [EXE2 0x1404bc910] | 622: Assets, BootTitle, Build +32 |  | input (boot) |
| `InputMapperGetAllEvents` | S2 | real, 73 ins. [EXE2 0x1404bd5c0] | 2: Assets |  | input (boot) |
| `InputMapperKeyPressed` | S2 | real, 23 ins. [EXE2 0x1404bc370] | 5: Chase |  | input |
| `InputMapperKeyValue` | S2 | real, 25 ins. [EXE2 0x1404bc3d0] | 1: Chase |  | input |
| `InstallEpisode` | S1 | constant false, 14 ins. [EXE2 0x140507080] | 1: PurchaseManager |  | done |
| `IsEngineWin10` | S1 | constant false, 14 ins. [EXE2 0x1404c0a20] | 11: AchievementManager, ConnectedContentManager, DLCStatus +7 | 9 | done |
| `IsEpisodeAvailable` | S1 | constant false, 14 ins. [EXE2 0x140506e90] | 8: ServerConnect_PlatformAndroid, ServerConnect_PlatformPS3, ServerConnect_PlatformPS4 +5 |  | done |
| `IsEpisodeDownloaded` | S1 | constant false, 14 ins. [EXE2 0x140506f10] | 7: ConnectedContentManager, DLCStatus, ServerConnect_PlatformPS4 +4 |  | done |
| `IsEpisodePurchased` | S1 | constant false, 14 ins. [EXE2 0x140506ed0] | 8: ServerConnect_PlatformAndroid, ServerConnect_PlatformPS3, ServerConnect_PlatformPS4 +5 |  | done |
| `IsEpisodeUnlicensed` | S1 | constant false, 14 ins. [EXE2 0x140506f50] | 2: LocalContentManager |  | done |
| `IsEpisodesUpdateAvailable` | S1 | constant false, 14 ins. [EXE2 0x140507260] | 2: MenuUtils |  | done |
| `IsGenericTextBoxFinished` | S1 | real, 42 ins. [EXE2 0x1404ef5c0] | 1: Menu_TextEntry |  | menus |
| `IsPasswordBoxFinished` | S1 | real, 75 ins. [EXE2 0x1404ef120] | 2: Menu_TextEntry, UserManager_TTAuthentication |  | menus |
| `IsRegistered` | S1 | constant true, 11 ins. [EXE2 0x1404c2fb0] | 4: PurchaseManager |  | done |
| `IsStoreEmpty` | S1 | constant false, 14 ins. [EXE2 0x140506e50] | 1: PurchaseManager |  | done |
| `LoadWithEncryptionKey` | S1 | real, 174 ins. [EXE2 0x1404cda20] | 1: CrossTitleSaveManager |  | saves |
| `LocalContentEnumerationReady` | S1 | constant true, 14 ins. [EXE2 0x140506d90] | 2: LocalContentManager |  | done |
| `LocalizationGetAllInstalledLanguages` | S2 | real, 106 ins. [EXE2 0x1404f3090] | 9: Menu_Languages, Menu_Main, PlayerChoice +2 |  | done |
| `LocalizationGetAudioResourceSetName` | S2 | real, 32 ins. [EXE2 0x1404f3710] | 13: Menu_Languages, Menu_Main, PlayerChoice +2 |  | done |
| `LocalizationGetAudioSyncFSLocation` | S2 | real, 76 ins. [EXE2 0x1404f3410] | 3: Menu_Languages |  | done |
| `LocalizationGetAudioSyncFSLocations` | S2 | real, 113 ins. [EXE2 0x1404f3560] | 5: Menu_Languages |  | done |
| `LocalizationGetAudioVersionNumber` | S2 | real, 27 ins. [EXE2 0x1404f3960] | 1: Menu_Languages |  | done |
| `LocalizationGetDisplayText` | S2 | real, 32 ins. [EXE2 0x1404f3230] | 7: Menu_Languages |  | done |
| `LocalizationGetDownloadableLanguages` | S2 | real, 135 ins. [EXE2 0x1404f3c40] | 4: Menu_Languages, Menu_Main |  | done |
| `LocalizationGetLanguageStringName` | S2 | real, 32 ins. [EXE2 0x1404f32b0] | 3: Menu_Languages |  | done |
| `LocalizationGetScriptedProperties` | S2 | real, 40 ins. [EXE2 0x1404f39d0] | 2: Menu_Languages |  | done |
| `LocalizationGetSubgroupResourceSetName` | S2 | real, 57 ins. [EXE2 0x1404f3a80] | 5: Assets, Menu_Languages, _system |  | done |
| `LocalizationGetSyncFSLocation` | S2 | real, 57 ins. [EXE2 0x1404f3330] | 5: Menu_Languages |  | done |
| `LocalizationGetTextVersionNumber` | S2 | real, 27 ins. [EXE2 0x1404f38f0] | 3: Menu_Languages |  | done |
| `LocalizationIsBidirectional` | S2 | real, 29 ins. [EXE2 0x1404f3790] | 1: Menu_Saves |  | done |
| `LocalizationSetInstalled` | S2 | real, 25 ins. [EXE2 0x1404f3810] | 2: Menu_Languages |  | done |
| `LocalizationUpdateLanguages` | S2 | real, 51 ins. [EXE2 0x1404f3b60] | 1: ConnectedContentManager |  | menus |
| `MountAllEpisodes` | S1 | constant false, 14 ins. [EXE2 0x140507040] | 2: LocalContentManager, PurchaseManager |  | done |
| `MountEpisode` | S1 | real, 17 ins. [EXE2 0x140507000] | 1: LocalContentManager |  | resources |
| `MovieGetDuration` | S2 | real, 58 ins. [EXE2 0x1404a35d0] | 1: Menu_VideoPlayer |  | menus |
| `MovieSetTime` | S2 | real, 59 ins. [EXE2 0x1404a34e0] | 1: Menu_VideoPlayer |  | menus |
| `NetworkAPIAddCredential` | S1 | real, 442 ins. [EXE2 0x14050bc10] | 3: UserManager_TTAuthentication |  | offline |
| `NetworkAPIClearCredential` | S1 | real, 58 ins. [EXE2 0x14050d210] | 1: UserManager_TTAuthentication |  | offline |
| `NetworkAPICloudCancelAll` | S1 | stores an engine flag, 12 ins. [EXE2 0x14050e3a0] | 2: DownloadManager, Menu_Download |  | offline |
| `NetworkAPICloudCheckLocalSize` | S1 | real, 54 ins. [EXE2 0x14050e3e0] | 1: DownloadManager |  | done |
| `NetworkAPICloudMountAllContent` | S1 | real, 27 ins. [EXE2 0x14050eb90] | 1: PurchaseManager |  | offline |
| `NetworkAPICloudMountContent` | S1 | real, 53 ins. [EXE2 0x14050eab0] | 3: Menu_Languages, Menu_VideoMenu, PatchManager |  | offline |
| `NetworkAPICloudSyncContent` | S1 | real, 324 ins. [EXE2 0x14050e5d0] | 4: DownloadManager, Menu_Languages, Menu_VideoMenu +1 |  | offline |
| `NetworkAPIGetCredential` | S1 | real, 517 ins. [EXE2 0x14050c9e0] | 1: UserManager_TTAuthentication |  | offline |
| `NetworkAPIGetTTGAccountURLToken` | S2 | real, 41 ins. [EXE2 0x14050d400] | 1: MenuUtils |  | offline |
| `NetworkAPILoadCredentials` | S1 | real, 14 ins. [EXE2 0x14050ba70] | 1: UserManager |  | offline |
| `NetworkAPIUpdateCredential` | S2 | real, 242 ins. [EXE2 0x14050c2a0] | 3: UserManager_TTAuthentication |  | offline |
| `NetworkAPIUploadCredentials` | S1 | real, 89 ins. [EXE2 0x14050c610] | 1: UserManager_TTAuthentication |  | offline |
| `NetworkAPIWriteCredentials` | S1 | real, 14 ins. [EXE2 0x14050c780] | 1: UserManager_TTAuthentication |  | offline |
| `NetworkCloudErase` | S1 | real, 62 ins. [EXE2 0x14050e4c0] | 1: DownloadManager |  | offline |
| `OffersEnumerationReady` | S1 | constant false, 14 ins. [EXE2 0x140506e10] | 10: ServerConnect_PlatformAndroid, ServerConnect_PlatformPS3, ServerConnect_PlatformPS4 +5 |  | done |
| `OverlayIsLoadingScreenShowing` | S2 | real, 16 ins. [EXE2 0x14050fa40] | 2: UI |  | resources |
| `PhysicsMoveAgent` | S2 | real, 208 ins. [EXE2 0x1404ee7a0] | 1: CombatMagmaCubeAI |  | done |
| `PlatformCanUserMakePurchases` | S1 | constant false, 14 ins. [EXE2 0x1404f0c60] | 1: UserManager |  | done |
| `PlatformGetAchievements` | S1 | real, 175 ins. [EXE2 0x1404f02e0] | 1: AchievementManager |  | offline |
| `PlatformGetBuildVersion` | S2 | real, 38 ins.: Platform_PC's slot 0xd0 [EXE2 0x1404f26d0, 0x14013aed0]; its answer is not traced, the port answers the player's version | 1: Menu_About |  | done |
| `PlatformGetGPUMemory` | S2 | real, 23 ins. [EXE2 0x1404f2320] | 1: Game | 1 | done |
| `PlatformGetGPUMemoryQuality` | S2 | real, 15 ins. [EXE2 0x1404f2380] | 1: _project |  | done |
| `PlatformGetGPUQuality` | S2 | returns engine state integer, 35 ins. [EXE2 0x1404f22a0] | 2: Utilities, _project |  | done |
| `PlatformGetPurchaseProvider` | S1 | real, 55 ins. [EXE2 0x140506ca0] | 2: DLCStatus, Utilities |  | offline |
| `PlatformGetRegion` | S2 | real, 40 ins. [EXE2 0x1404f0e70] | 1: Menu_VideoPlayer |  | menus |
| `PlatformGetTextureFormat` | S1 | real, 37 ins. [EXE2 0x1404f1d70] | 2: PatchManager, ServerTechSetup |  | look |
| `PlatformGetUserID` | S1 | real, 40 ins. [EXE2 0x1404f0f10] | 2: Social, UserManager |  | offline |
| `PlatformGetUserName` | S1 | real, 36 ins. [EXE2 0x1404f0fb0] | 3: MenuUtils, Menu_CrowdPlayMessaging |  | offline |
| `PlatformGlobalData_Get` | S1 | real, 83 ins. [EXE2 0x1404ef790] | 2: Menu_TextEntry, UserManager_TTAuthentication |  | offline |
| `PlatformGlobalData_Set` | S1 | real, 108 ins. [EXE2 0x1404eecf0] | 6: UserManager_TTAuthentication |  | offline |
| `PlatformHideActivityIndicator` | S1 | no-op, 11 ins. [EXE2 0x1404f1450] | 2: Menu_DLC, PurchaseManager |  | done |
| `PlatformIsRegistered` | S1 | real, 17 ins. [EXE2 0x1404f0ca0] | 2: BootTitle, UserManager |  | offline |
| `PlatformMountExternalUserSpace` | S1 | real, 183 ins. [EXE2 0x1404f1e10] | 1: CrossTitleSaveManager |  | saves |
| `PlatformOpenAccountPickerUI` | S1 | real, 39 ins. [EXE2 0x1404f0570] | 5: Menu_AccountLink, Menu_Main, Menu_MainBig +1 |  | offline |
| `PlatformOpenStore` | S1 | real, 40 ins. [EXE2 0x1404f0790] | 4: Menu_DLC, PurchaseManager |  | offline |
| `PlatformRatingEventNotify` | S1 | no-op, 11 ins. [EXE2 0x1404f1b60] | 1: RatingManager |  | done |
| `PlatformRatingSetParameters` | S1 | no-op, 11 ins. [EXE2 0x1404f1b30] | 1: RatingManager |  | done |
| `PlatformRatingSetStrings` | S1 | no-op, 11 ins. [EXE2 0x1404f1b00] | 1: RatingManager |  | done |
| `PlatformRequestExternalUserResource` | S1 | real, 58 ins. [EXE2 0x1404f2100] | 1: CrossTitleSaveManager |  | saves |
| `PlatformRequestSignIn` | S1 | real, 49 ins. [EXE2 0x1404f0880] | 1: UserManager |  | offline |
| `PlatformShowActivityIndicator` | S1 | no-op, 11 ins. [EXE2 0x1404f1420] | 2: Menu_DLC, PurchaseManager |  | done |
| `PlatformSupportsHLSVideo` | S2 | real, 15 ins. [EXE2 0x1404f2690] | 2: Menu_VideoPlayer |  | done |
| `PreloadAsync` | S1 | real, 40 ins. [EXE2 0x1404cdd30] | 2: BootTitle |  | resources |
| `PropertyClearGlobals` | S1 | real, 51 ins. [EXE2 0x1404c9aa0] | 2: Assets, CrossTitleSaveManager |  | props (boot) |
| `PropertyIsContainer` | S1 | real, 78 ins. [EXE2 0x1404cc9d0] | 2: MenuUtils, Tools |  | props |
| `PropertyRemoveGlobal` | S1 | real, 96 ins. [EXE2 0x1404cae10] | 12: Tools |  | tools |
| `RegisterEventLogForUpload` | S2 | real, 43 ins. [EXE2 0x1404aa270] | 1: SessionLog |  | saves |
| `ReloadMasterAudioBus` | S2 | real, 14 ins. [EXE2 0x1404abc70] | 3: Menu_Main, PurchaseManager, UserManager |  | audio |
| `RenderEffectPreloadPackage` | S2 | real, 111 ins. [EXE2 0x1404e28d0] | 2: Preload |  | look |
| `RenderEffectPreloadRecordScene` | S2 | real, 41 ins. [EXE2 0x1404e27f0] | 1: Game |  | look |
| `RenderGetDebugRenderEnabled` | S2 | constant false, 14 ins. [EXE2 0x1404e1a10] | 1: DebugMenuUtilities |  | done |
| `RenderGetDebugRenderModes` | S2 | no-op, 11 ins. [EXE2 0x1404e1a50] | 1: DebugMenuUtilities |  | done |
| `RenderGetDisplayResolutions` | S1 | real, 71 ins. [EXE2 0x1404e1450] | 1: Menu_Options |  | done |
| `RenderGetScale` | S2 | real, 15 ins. [EXE2 0x1404e1ef0] | 1: BootTitle |  | look |
| `RenderSetDebugMode` | S2 | real, 57 ins. [EXE2 0x1404e1ab0] | 1: DebugMenuUtilities |  | tools |
| `RenderSetScale` | S2 | real, 33 ins. [EXE2 0x1404e1e10] | 5: BootTitle |  | look |
| `ResourceEnableLowQualityPreload` | S2 | real, 29 ins. [EXE2 0x1404d0170] | 2: Tools, _project |  | done |
| `ResourceExistsLogicalLocation` | S1 | real, 33 ins. [EXE2 0x1404d2dc0] | 4: Assets, CrossTitleSaveManager, ScriptEnumManager |  | resources (boot) |
| `ResourceGetURL` | S2 | constant nil, 13 ins. [EXE2 0x1404ceff0] | 1: Assets |  | done |
| `ResourceLocationGetSymbols` | S1 | real, 170 ins. [EXE2 0x1404cfef0] | 2: BootTitle |  | resources |
| `ResourceSetGetAll` | S1 | real, 225 ins. [EXE2 0x1404d1c80] | 1: Assets |  | done |
| `ResourceSetReconfigure` | S2 | real, 198 ins. [EXE2 0x1404d1740] | 6: EpisodeSystem, PlayerChoice, SubProject +3 |  | done |
| `SaveDownloadedDocumentAsPropertySet` | S1 | real, 352 ins. [EXE2 0x140511f10] | 8: DeveloperFeedHandler, DlgNodeUsageData, MenuServedContentUtils +3 |  | offline |
| `SceneAddWithOptions` | S2 | real, 15 ins. [EXE2 0x1404d4190] | 1: Game | 1 | done |
| `SceneGetAgentPriority` | S2 | real, 35 ins. [EXE2 0x1404d4380] | 1: Game |  | done |
| `SceneGetAgentSceneProps` | S1 | real, 124 ins. [EXE2 0x1404d5c40] | 5: Game, ProductionReport, Tools | 1 | done |
| `SceneGetSceneCamera` | S2 | real, 74 ins. [EXE2 0x1404d5550] | 5: Camera, Game, Trigger | 4 | done |
| `SceneRemoveAll` | S2 | real, 9 ins. [EXE2 0x1404d45d0] | 2: MenuBootUtils, Menu_Pause |  | scenes |
| `SceneRemoveAsync` | S2 | real, 55 ins. [EXE2 0x1404d44f0] | 1: Game |  | scenes |
| `SceneRemoveOnCameraChangeCallback` | S2 | real, 130 ins. [EXE2 0x1404d6c70] | 4: Constraint, DirectControl, Minecraft2ReticleCameraControl +1 |  | scenes |
| `SceneSetAgentPriorities` | S2 | real, 71 ins. [EXE2 0x1404d4260] | 1: Game |  | done |
| `SceneSetAgentStartQuaternion` | S1 | real, 185 ins. [EXE2 0x1404d4cb0] | 3: ChoreUtilities, Tools |  | tools |
| `ScriptManagerSetCurrentScriptName` | S2 | real, 41 ins. [EXE2 0x1404c2270] | 1: Game |  | engine |
| `SerializeDownloadedObject` | S1 | real, 92 ins. [EXE2 0x140511d50] | 6: ConnectedContentManager, MenuServedContentUtils, SceneDeltaHandler |  | offline |
| `SessionLogProcess` | S1 | real, 26 ins. [EXE2 0x1404a9020] | 1: BootTitle |  | saves |
| `SetBlockedAssetLogging` | S2 | no-op, 22 ins. [EXE2 0x1404c6bb0] | 1: BootTitle |  | done |
| `SetDownloadCompletedCallback` | S1 | real, 25 ins. [EXE2 0x1405071f0] | 1: PurchaseManager |  | offline |
| `SetFreewalkEnabled` | S2 | stores an engine flag, 19 ins. [EXE2 0x140497150] | 1: DirectControl | 2 | done |
| `SetPurchaseCompletedCallback` | S1 | real, 25 ins. [EXE2 0x140507180] | 3: PurchaseManager |  | offline |
| `SetTimeScale` | S2 | stores an engine flag, 30 ins. [EXE2 0x1404c0ec0] | 2: DebugHUD |  | engine |
| `ShaderSetScaleU` | S2 | real, 70 ins. [EXE2 0x1404d9860] | 1: Utilities |  | look |
| `ShowGenericTextBox` | S1 | real, 119 ins. [EXE2 0x1404ef3f0] | 1: Menu_TextEntry |  | menus |
| `ShowPasswordBox` | S1 | real, 114 ins. [EXE2 0x1404eef60] | 2: Menu_TextEntry, UserManager_TTAuthentication |  | menus |
| `SoundGetGuidFromProperty` | S2 | real, 151 ins. [EXE2 0x1404aca70] | 2: Button, Widget |  | done |
| `SoundPlayEventByGuid` | S2 | real, 43 ins. [EXE2 0x1404ac500] | 2: Button, Widget |  | done |
| `TellNetConnect` | S2 | real, 112 ins. [EXE2 0x140513020] | 1: CrowdPlay |  | offline |
| `TellNetDisconnect` | S2 | real, 24 ins. [EXE2 0x140513240] | 0:  |  | offline |
| `TellNetEndVotingSession` | S2 | real, 20 ins. [EXE2 0x140513870] | 1: CrowdPlay |  | offline |
| `TellNetGetWebClientList` | S2 | real, 150 ins. [EXE2 0x140513310] | 1: CrowdPlay |  | offline |
| `TellNetGetWebClientVotingResults` | S2 | real, 153 ins. [EXE2 0x140513520] | 2: CrowdPlay |  | offline |
| `TellNetIsConnected` | S2 | real, 28 ins. [EXE2 0x1405131d0] | 6: CrowdPlay |  | offline |
| `TellNetIsVoting` | S2 | real, 27 ins. [EXE2 0x1405132a0] | 2: CrowdPlay |  | offline |
| `TellNetPostBallot` | S2 | real, 76 ins. [EXE2 0x140513750] | 1: CrowdPlay |  | offline |
| `TellNetPostEpisode` | S2 | real, 21 ins. [EXE2 0x140513930] | 1: CrowdPlay |  | offline |
| `TellNetSetPauseState` | S2 | real, 28 ins. [EXE2 0x1405138c0] | 6: CrowdPlay, CrowdPlayOverlay, Menu_Episodes |  | offline |
| `UTF8Length` | S1 | real, 48 ins. [EXE2 0x140505600] | 1: Menu_Saves |  | menus |
| `UTF8Truncate` | S1 | real, 119 ins. [EXE2 0x1405056d0] | 1: Menu_Saves |  | menus |
| `UploadPendingObjectsToServer` | S1 | real, 16 ins. [EXE2 0x140511d10] | 1: BootTitle |  | offline |
| `VectorGetRollDelta` | S2 | real, 126 ins. [EXE2 0x1404eb940] | 2: QuickTimeEvent_UI, Utilities |  | done |
| `VectorNegate` | S2 | real, 30 ins. [EXE2 0x1404ecbd0] | 3: CombatGhastBossAI |  | done |
| `_bV` | S1 | — | 0:  |  | not engine |
| `agentName` | S2 | — | 0:  |  | not engine |
| `loaded` | S2 | — | 0:  |  | not engine |
| `menu` | S1 | — | 0:  |  | not engine |
| `pos` | S2 | — | 0:  |  | not engine |
| `scene` | S2 | — | 0:  |  | not engine |
| `sceneOpenedFromTool` | S2 | — | 0:  |  | not engine |
| `text` | S2 | — | 2: DebugMenu, EngineHelp |  | not engine |
