# Runtime: the game's logic on our engine

## What it is

The runtime plays a slice as GameApp.exe does: the game's own Lua and dialogs drive our implementation of the Telltale engine API, chores and the property store.
It is pure Dart and runs headless (tools, tests, the corpus) or inside the player, where it runs on its own isolate.
The frame order, bindings and rules are traced from the exe; the facts live in `docs/formats/` ([engine-api/](../formats/telltale/engine-api/frame.md), [lua-runtime](../formats/telltale/lua-runtime.md), [dialog-runtime](../formats/telltale/dialog-runtime.md), [chore](../formats/telltale/chore.md)).

## Code

- `prismarine_lua` (prismarine, its `docs/areas/lua.md`) — the Lua 5.2.3 VM, its libraries, the chunk codec and the snapshot codecs, configured per VM; `prismarine_lua_native` compiles text with stock Lua 5.2.3's compiler, whose float32 build has the exe's number configuration.
- `packages/mcsm_lua` — the exes' Lua as configurations of `prismarine_lua`: the profiles `LuaProfile.stock`, `gameApp` (S1, the float32 mode) and `minecraft2` (S2, the float32Single mode), the old MSVC CRT and the UCRT (`crt_msvc.dart`, `crt_ucrt.dart`), the engine's library patches (`engine_patches.dart`), the x64 math library (`lib/math_x64.dart`), the exe chunk layout and the profile tests, with the native-compiler ones in `test/native/`.
- `packages/mcsm_math/lib/ucrt.dart` — Minecraft2.exe's UCRT float functions (`sinf`, `acosf`, `powf`, ...) reimplemented from the exe, FMA3 paths included.
- `packages/mcsm_flow` — the flow model (one JSON file per dlog, S1's 16 node kinds and S2's `cancelChoices` and `storyBoard`) and `DlgManager`, the dialog executor; the node kinds are in `exec/nodes/` (StoryBoard runs as Marker; CancelChoices cancels its instance's choices, see [s2/dialog](../formats/s2/dialog.md)).
- `packages/mcsm_chore` — `ChoreEngine`: chore playback, mixers, nested chores, look-at solving, skeleton pose values, texture values, events; `lib/src/` holds `model/` (chore data, curves, symbols), `clip/` (clips, poses, mirroring), `mix/` (the mixers, Location Info, look-at, walk paths), `engine/` (the engine, chore instances, controllers) and `slice/` (the slice index, snapshot codecs).
- `packages/mcsm_runtime` — `Runtime` over the chore engine: scheduler, `PropertyView`s and the property store, `AgentWorld` (world model), `CameraDirector`, `IdleManager`, the event log; `lib/src/` holds `props/`, `world/` and `core/`; `d1.dart` is the old D1 driver, kept as a test harness.
- `packages/mcsm_game` — `GameSession`, the exe's frame over everything above; `lib/src/` holds `session/` (the session, its wiring, boot, frame, chores, agents, prefs, resources, snapshot state and Lua context, and its state objects `SessionInput`, `SessionDisplay`, `RenderGate` and `SessionResources`), `api/` (engine bindings by area), `lua/`, `input/` (input maps and dispatch, input scripts, pads, the autopilot), `walk/` (walk boxes, the walk animator, path movers, nav cams, triggers, footsteps), `scenes/` (scenes, resource sets, the preloader, audio scenes, boot, `GameSeason`, dialogs), `ui/` (overlay, subtitles, Text2, styles, the render area), `ext/` (the extension points), `persist/` (snapshots, recordings, the user store, the event log), `sim/` (the frame extractor and the replica view) and `util/`.
- `mods/ui/packages/mcsm_ui_mod` — the UI mod's part of the game, an extension of `mcsm_game`: PrismUI (`prism_ui.dart`), its state and model (`prism_ui_state.dart`), the bindings (`ui_agent_binding.dart`, `ui_place.dart`, `ui_scene_mirror.dart`), the extension and its view (`ui_extension.dart`), its tests and the tools `ui_trace.dart` and `ui_scenes.dart`.
- `prismarine_snap` (prismarine) — the identity-keeping object-graph writer and reader that snapshots use.
- `prismarine_replay` (prismarine, its `docs/areas/replay.md`) — the route recorder and reader with the hash chain, the snapshot files, schedule and pruning, the snapshot tail, the shadow loop and process, and the corpus runner; mcsm registers its formats (`mcsmRoute` 1, `mcsm.snapshot/1`) and its game (`GameReplay`, `GameReplaySim` in `persist/snapshot_shadow.dart`).

## How it works

### Lua

- `gameApp` adds the exe's patches: non-raising `error`, no-op `print`, the engine `require` searcher, `table.getn/find/contains`, `math.mod`, xorshift `math.random` on the engine generator, the static MSVC CRT's number text, x87 `%` and `tonumber`.
- `minecraft2` has the same patches on the x64 build: a 64-bit `lua_Integer`, float `%`, `^`, `tonumber` and math library (the UCRT's float functions), NaN operands passed on, the UCRT's number text and `gmtime`; a probe of about 95,000 cases matches the exe line for line ([s2/lua.md](../formats/s2/lua.md)).
- Text chunks (Script nodes, visibility conditions, `DoString`, edited `.lua` files) need a VM built with `compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32)`; pure-Dart contexts still run bytecode.
- The engine API is natives on `LuaThread` in C-API style; script threads are `vm.newThread(fn)` plus `resume`.
- The reference oracle is PUC-Rio 5.2.3 built with the exe's number configuration into `$MCSM_DATA/tools/lua52f/`.
- `time()` is the route's seed plus the game clock's whole seconds; seed 0 is refused because it sticks the engine generator at zero, a state the exe never reaches.
- The exe draws random idle phases and particle spawns from a never-seeded second generator; the port draws them from its own, so idle phases differ from the exe by design (frame comparisons align them first, see [oracle](oracle.md)).
- A Lua object's id (`LuaObject.id`, one counter per isolate, saved in snapshots) stands in for its address in table hashes, so `pairs` over object-keyed tables follows the order objects were made in. Lua the host runs that a replay does not (the player's live autopilot) restores the counter after it and makes no lasting object (no agent table); Lua the session itself loads (god mode's functions) does so in replays too.

### Dialogs

- A frame of `DlgManager` is a choice pass, then the step loop (at most 25 steps), then deferred stops; jumps, conditionals, choices, rules, visibility and callbacks follow the trace.
- Sequence, Parallel, Exit and Chore nodes are implemented; a chore-less exchange with lines plays the exe's empty generated chore for two frames.
- A choice whose link reaches no visible registrable node is not registered (Evaluation A).

### Chores and properties

- Chores instance per chore agent; nested chores per (agent, resource) with remap or `default`; master cuts play; voice lines run at priority 10000.
- AgentDuplicate copies an agent's children that hang at its root, also a child whose attachment names a node the agent does not have, which the frame places at the root (S1's tooltip label names `ui_listButton_reference`'s node on `ui_tooltipDisplay_reference`) [INF].
- Agents read properties through the chain X → E → R → S → class; runtime sets key `<agent>:<scene>`, and an agent whose scene isn't open is nothing by name.
- The store holds a String key's text as a file loads it; Lua's byte strings cross the boundary both ways (`luaText` on a write, `luaString` on a read; a byte that is not UTF-8 kept as a U+DC80–U+DCFF escape), so what Lua writes reads back as the same bytes, as in the exe ([frame](../formats/telltale/engine-api/frame.md) "Typed values"), and the text draws take an agent's text as Lua bytes (`textOf`).
- Transient (0x100000) chore values hold their E key while the chore plays and leave at the controller's removal; a play makes its transient keys local in E at once and captures R's Location Info with R's own attachment.
- `ControllerStop` keeps a chore and its held keys until its kill; `ControllerPlay` resumes it.
- One-frame placement pops at chore hand-overs fall inside RenderDelay holds in both games, so they stay in the sim state (and the corpus) and are not drawn.
- Look-at runs from S1's own `GenerateLookAtTargets` through the solver; a target that doesn't exist at chore play never aims.
- The detailed rules, with addresses and oracle evidence, are in [properties](../formats/telltale/engine-api/properties.md) "Chore-written values", [chore-values](../formats/telltale/chore-values.md) and [chore-mixing](../formats/telltale/chore-mixing.md).
- An agent's own chores and clips (its walk animator's idle, its base layers, its style idles, `PlayAnimation`) carry its scene, and the engine applies them to a name only while the name finds that scene's agent (`ChoreEngine.live`): an episode can hold two open scenes with agents of the same name, and a hidden scene's idles would otherwise drive the shown scene's agents. Such a chore also records its own scene's agents as the ones it plays on, so it ends only when they go: BeaconTown, added while the treasure room is live, keeps its sky's day idle when the treasure room closes with its same-named sky agents. Cutscene and dialog chores bind by name.

### Clips on another rig

- An animation names its bones and the exe plays it on whatever skeleton plays it, by bone name ([animation](../formats/telltale/visual/animation.md) "Animation → bone transforms"); the slice converts a clip per (animation, skeleton) for the skeletons its walk finds ([pipeline](pipeline.md) "Slicing").
- When an agent plays an animation the slice converted only for other skeletons, the chore engine takes the copy whose rig held the most of the agent's bones the animation moves and retargets it (`retargetClip`, `SliceIndex._retargetedClip`): each pose-layer translation key goes back to the animation's stored value through the copy's bone rule and out through the agent's; rotations and the additive layer carry over; a copy from Petra's rig to Jesse's equals his own conversion within 1e-6.
- A copy whose rig lacked bones the agent has is logged as `clip <anm> for <skeleton> lacks <n> bones`; those bones stay with the layers below.
- S1's crafting placements are such clips in the live slices (converted for `skM1_zombie107` only): GameApp.exe poses Jesse with `skM1_craftingMiddle.chore` played by "default" on him, his right wrist rising 0.45 m and reaching 0.8 m forward of his root mid-chore ([ORACLE ep107 Lab Underground], `data/evidence/corpusdbg/exe-craft-place`).

### The session

- `boot()` runs `_engine.lua` and `_project.lua`, then the start: `bootEpisode(set)` (the menu's state, then the episode's first script), `bootContinue` (`SaveLoad_AutoLoad` in a menu-like script state), `bootDebugEntry` (as the shipped debug menu does), `bootLoadGame`.
- `GameSession.debugMenuEntries()` lists the debug menu from the game's own Lua.
- Scenes open, add and remove through queues; the first drawn 3D scene and the UI scenes follow Scene Render Layer, priority and activation.
- Input follows the exe: queue and platform remap, the focus gate, dispatch at step 6, one Lua thread per mapping; the pad poll runs at the start of the dispatch ([player](player.md)).
- Free walk uses walk boxes, `PathTo`/`PathMover`, the WalkAnimator with base layers (idle, face, eyes at −1000) for every agent whose props inherit `module_walk_animator.prop`, nav cams, triggers and the reticle.
- The slice ends at the first `SceneOpen` of a scene the slice lacks.
- The autopilot reads the game's own struggle and QTE state (Struggle.lua and ButtonMash.lua, S2's StruggleQTE.lua, QuickTimeEvent.lua) and presses what a player would; it runs in fast-forwards, from the F1 panel and with `--autopilot=on`.
  - Quick (fast-forwards, tools, tests): a prompt is answered 0.1 s after it shows and a struggle mashed every 0.1 s.
  - Patient (the player's live one, `Autopilot.patient`; the probe's `--patient`): a QTE prompt is answered 0.25 s before its window closes, by QuickTimeEvent.lua's own table of the chore's prompt keys (a success jumps the cutscene to its marker, so an early answer cuts the lead-in short); a struggle starts 0.5 s after its prompt and fills over about 4 s (its chore is scrubbed by the percentage), and its finishing prompt is taken 0.5 s after it shows.
    A prompt whose window the script keeps no times for is answered after 0.1 s as in quick play; one whose time stands still, after 0.75 s.
    A struggle that runs inside a dialog's chore is lost when the chore ends (the escape's swim struggle: 5 s, of which the scrubbed chore needs over 2 s after the percentage is full), and after a struggle that was not won the next may be as tight: those are mashed flat out, with god mode's pref let in.
    Of S2's struggles only the button kind is played (circle and waggle take a pointer).
- God mode (the F1 panel's toggle, ours, not the exe's) sets the game's own switches each frame before the scripts run, and is recorded in the route.
  - The "Enable God Mode" pref: Struggle.lua and StruggleQTE.lua mash every frame and end the struggle at 95 % without its finishing prompt; S2's CombatPlayer_Damaged shows the damage splash without the damage.
    While the patient autopilot plays a struggle the pref stays off (`GameSession.godNoMash`, the route's `godNoMash`), so the struggle is seen whole.
  - S1: the combat player's post-hit invincibility window held open.
  - S2: the combat player's stamina held at its maximum; and while a scene has given the player its own damaged function, which takes health without asking the pref (CaveWondersTunnels' free-run spiders), "Combat Character - Is Invincible" held on.
  - Not held: health a cutscene sets, and the panic meter (a timer its chore keys).
  - Checked on Ep201's debug starts with the episode probe (`--god`, `--watch`): the zombie fight (health 10 → 7 without, 10 with; stamina drained by 30 a second back at 100), the tunnels' free run (9 without, 10 with).

### Saves and choices across episodes

- `UserStore(dir)` holds what the game's own `Save` writes (bundles and prefs as JSON); `--saves=off` and captures keep it in memory.
- Each season keeps its own store, as each exe has its own user directory: S1's `$MCSM_DATA/saves/default/`, S2's `$MCSM_DATA/saves/s2/` (the player's `season_store.dart`). A shared one gave S2's episode select S1's Episode6–8 DLC prefs as three more tiles, which show "." (an episode past `ui_episode_info.prop`'s Episode Count), and both seasons wrote the same save slots. S2's store is first made from the default one when that holds S2's slots: its bundles and event logs, and its prefs without their DLC map, which DLCStatus.lua makes again at the boot.
- The event log (`event_log.dart`) records what EventLog.lua logs into the save slot's estore; the next episode reads the previous episode's choices from it.
- A new game of episode n runs the menu's steps (GenerateChoices, Menu_StartEpisode) with `--choices=random|A|B|save`; A and B are the shipped `generatedLog10<i>A/B` logs carried in the slice.
- A run's start may name its save slot (`slot`, such as `saveslot2.bundle`, `GameSession.bootSlot`): the boot sets the prefs' `Saved Game Bundle` to it, and the game's saves and event log of that run go to that slot, one playthrough each. Without it a store keeps the slot its prefs hold, else slot 1.
- Saves store agents' runtime Location Info and Continue restores it as the exe does, so a save written before a fix can carry the old state; check the owner's saves when a fix changes saved state.

### Extensions

`mcsm_game` knows no mod. A build-time mod's Dart registers a `GameExtension` (`ext/extension.dart`) with `GameExtensions.register` in every isolate that makes sessions or views of the game: the player does so at each isolate's start (`apps/mcsm_player/lib/src/mods.dart`), the tools that replay with mods (`corpus.dart`, `route_bench.dart`) through `tool/src/build_mods.dart`, and other tools not at all. A session attaches each registered extension whose `attach` gives a state for its game folder, in the order of registration (`SessionExtensions`, `ext/session_extensions.dart`), and runs its state's hooks at fixed points. A session whose game folder holds a mod with a `packages/` folder but attaches no extension logs that the game runs without the mod's code.

| hook | when | use |
|---|---|---|
| `bindLua(ctx)` | a new Lua state, after the engine's bindings and before any script | its Lua values; the objects made take ids from 2^48 on (`SessionExtensions.apart`, one range for every extension), so the game's objects keep their ids and `pairs` order |
| `scriptRan(ctx, name)` | after a script of `RunScriptFile` ran to its end | a mod's module file of that script |
| `tickStarted(s)` | the start of a tick, after the clock moved | the clock of its model |
| `post(event)`, `deliverInput(s)` | a host's `ExtensionOp` (`GameSession.postExtension`), delivered at the tick's input step after the input maps | route events, recorded in the frame's line under the extension's id |
| `afterTick(s)` | before the host takes the frame message (the extractor, `corpus.dart replay` after each tick) | reads the game, read only |
| `takeFrame()` | the frame message | its part of `FrameSnapshot.extensions`, by id, to the UI isolate's and the build isolate's `GameView` |
| `replacedScenes` | the overlay model and the views' drawn scenes | the scenes it draws in the renderer's place |
| `snapObjects` | a snapshot | its section, written after the game's roots |
| `dump()` | a debug dump | its state under its id in `state.json` |

On the player's side each registered extension gives an `ExtensionView` to every `GameView` (`GameView.extensionViews`); a view with screens gives its UI model to the player's UI layer (`GameView.shownUis`), which draws the screens that the mods register with `UiScreens` (`mcsm_ui`).

### The UI mod and PrismUI

- The UI mod's extension (`UiModExtension`, id `ui`) attaches to a session whose stack holds a mod with scripts (the repository's `mods/ui/`, [pipeline](pipeline.md) "The game folder"): its state is a `PrismUiState`, and it binds PrismUI ([Flutter UI design](../superpowers/specs/2026-11-29-flutter-ui-design.md), its table of calls and its steps for moving a module). Every other session is as before, S1's treehouse and D1 included.
- A mod's `scripts/<Module>.lua` of a shipped script's name is that script's module file (`SliceLuaHost.modFileOf`): the shipped bytecode loads and runs, then the module file runs once per Lua state, from `require` (a wrapper with the same place in `_G`) or `RunScriptFile`, with the PrismUI table as its argument. A mod's script of a new name is an ordinary script.
- PrismUI's objects and a module file's objects take Lua ids from the extensions' range. A module file's functions that the game calls later make no Lua object.
- The `ui_*` scenes stay loaded and ticking; the model reads them through bindings after each tick (`PrismUiState.update`, the extension's `afterTick`, read only: it makes no view or set), and `PrismUI.Replace` names the scenes the renderer leaves out.
- UI input (`ExtensionOp('ui', event)`) waits for the next tick's input step, after the input maps' dispatch, and starts the screen's `OnInput` function on a new script thread; the route records it under `ui`.
- A new Lua state (LoadScript) starts with an empty model, no bindings and no module files run.
- S2's `Notification` is the first module moved: `mods/ui/s2/scripts/Notification.lua` replaces `ui_notification.scene` and binds the screen `notification` to the scene's text agent (its text, visibility, alpha, text alpha and text offset) and move icon; the shipped module keeps every rule.
- The bindings read the hidden scenes through one reader (`UiAgentReader`): a binding of kind `agent` reads one agent by its name into its item and one of kind `mirror` (`UiSceneMirror`) every agent of a scene that draws a mesh or a text, also the agents its Lua makes while it runs (Menu_Stats' rows), each as an item named as the agent. The keys are whether it draws (`shown`), its place on screen through its scene's real camera in shares of the view, the view heights one of its units covers, its roll and alpha (`ui_place.dart`), its scene's priority, its mesh's and its text's draw list in its scene's view (the blended list, After Post-Effects' or After Anti-Aliasing's), Render Layer, mesh, Render Diffuse Color, S2's UI material's Diffuse Color, Alpha, Light Intensity and texture offset along v (`material_ui_base - …`; the list buttons' select chores move it to the atlas's selected row), its selection box in its own units, rollover, the textures its texture instances draw now and, for a text agent, its text and Text keys and a subtitle's shown part. A handle key (the mesh, the font) gives its file also where Lua set the property as a file name, as S1 sets the subtitle's font and the struggle's and action prompts' meshes. One of kind `chore` reads a chore by its name (playing, time, length), or with a key the share of its length that it has played (the meters' and timed prompts' fills). A value is written only when it changed.
- The dialog choices of both seasons (`mods/ui/s2/scripts/DialogChoices.lua`, `mods/ui/s1/scripts/GameDialog.lua`), the subtitles (`mods/ui/scripts/Subtitle.lua`) and S1's notifications (`mods/ui/s1/scripts/Notification.lua`) replace their scenes and bind the screens `dialog`, `subtitle` and `ui_notification`; the timer is the `ui_dialog_timer` chore's time over its length, and the shipped module picks the default choice when that chore ends. S1's module file also binds `ui_dialog_timerBar`, whose Render Diffuse Color the timer chore turns from green to red. The cursor's clicks and the keys reach the hidden buttons as before: no screen of these takes input.
- The dialog boxes (`DialogBox.lua` of each season) and the HUD (`UI.lua`: the overlay's fade, the paused text, S2's menu button) are bound the same way.
- The menus inside an episode are mirrors into the screen `menu`: both seasons' pause menu and the settings it opens (`Menu_Pause.lua`), the controls diagram (`Menu_Controls.lua`), S2's brightness popup (`Menu_Gamma.lua`) and the menu framework's popups (S1's `UI_Popup.lua`, `UI_Splash.lua` and rewind popup `Menu_Rewind.lua`, S2's `UI_PopupWindow.lua` and `UI_Splash.lua`). The game's menus clone every widget from template scenes (`ui_listButton`, `ui_listToggle`, `ui_listSlider`, `ui_header`, `ui_tooltipDisplay`, `ui_popupButton`, `ui_popupSplashButton`) into the menu's own scene. Each module file replaces the menu's scene and its templates and binds the menu's scene with kind `mirror`; no Lua of a module file runs after its load. The cursor's clicks and the keys reach the hidden buttons where the screen draws them.
- The reticle (`Reticle.lua` of each season) mirrors `ui_reticle` into the screen `reticle`: a verb's label fades out by its text alpha as the scene fades it. The hint dots over the selectable objects are agents of the game's 3D scene (ReticleSelection.lua), which the renderer draws; they hide while an object is selected.
- Checked for the menus and the reticle: routes that open both pause menus, their settings lists, S1's Audio/Video and S2's Audio/Display page, both controls diagrams, both Main Menu popups and S2's brightness button (`corpus.dart replay`, the mod's bindings read after every tick), Ep101 A's corpus route to 600 s and Ep202's dump route to 159 s (the reticle) give the same fingerprint with the mod as without it; snapshots taken and read mid-screen (S2's Audio/Display page, S1's settings, S2's popup, S2's panic meter, Ep202's reticle) restore the screens' items of the straight runs.
- Checked: `corpus.dart replay`, which runs the extensions' `afterTick` after every tick, gives the same fingerprint (events, dialog lines, sounds, poses, the shown agents) with the mod as without it for Ep101 A and Ep102 B to 900 s and the treasure room's reference route of branch 1 to its end (186 s); `ui_scenes --fp` the same for Ep203's recap (60 s), Ep202's end of episode with the stats' Continue (40 s) and Ep101's next time on (60 s). Snapshots restored mid-choice in the treasure room, mid-card in Ep203's recap and amid Ep202's stats and credits give the screens' items of the straight runs.
- The play screens (QTEs, struggles, health, death, combat, press and hold, peek, panic meter, frying pan, station, inventory, crafting, free build, S1's air bubbles and Harper's VR) are mirrors of their scenes: each module file of `mods/ui/<season>/scripts/` (S2's `QuickTimeEvent_UI`, `Health`, `Death`, `CombatPlayer`, `Drag`, `Peek`, `PanicMeter`, `Station`, `Inventory`, `Crafting`, `Build`; S1's `QuickTimeEvent_UI`, `Struggle` and the same others but `Drag` and `Build`) replaces its scenes, opens a screen per scene and binds each drawn agent at its load with kind `agent`, and the meters' and timed prompts' fills from their paused chores with kind `chore`. No Lua of a module file runs after its load, and the game's logic and Lua state are those of a game without the mod. An S1 screen's item `scene` holds `season` `s1`.
- A mod file's error (its load or its run) is logged as a ScriptError and ends that file; the shipped module has run before it, and the game goes on as without the mod.
- The overlay model, which draws a slice's UI texts where the slice has no UI scene files (the treasure room's), leaves out the scenes the UI mod draws in their place, `ui_overlay`'s fade and paused text among them: S1's renderer draws no runtime-made UI scene, so the session's plain overlay painted that fade, and with the HUD screen drawing it too D1's frame at 1 s had 0.14 of its levels.
- Not mirrored: S2's in-world QTE and struggle prompts (`ui_quicktimeEventInWorld_*`, agents that QuickTimeEvent_UI and StruggleQTE make in the game's 3D scene, which the renderer still draws), crowd play (online only), S1's archery crosshair (an agent of the 3D scene) and InteractiveTimer's text (in `ui_overlay`, the HUD's scene).
- The presentation screens ([presentation](../formats/telltale/presentation.md)) mirror whole scenes into the screen `present`: S2's previously on (`mods/ui/s2/scripts/PreviouslyOn.lua`), S2's credits (`Credits.lua`), both seasons' end of episode with the stats (`Menu_EndEpisode.lua`: `ui_menuEndOfEpisode` and `ui_stats`, wherever the game shows the stats), S1's next time on (`NextTimeOn.lua`, `VillagePyramidBeacon.lua`). S1's credits (`ui_credits`, a 3D mine with lights) and the stats' cube (`ui_cubeStat`) stay with the renderer, below the screens. The scenes that the game does not show on a PC get no screen: both title cards, the location card, the letterbox, the vignette, S2's next time on card and opening credits scene, S1's previously on and opening credits scenes, the video player.
- Checked for the presentation screens: `tool/ui_scenes.dart` debug starts of Ep203's previously on (60 s) and Ep202's end of episode with the stats' Continue at 8 s (40 s) give the same corpus fingerprint with the mod, its bindings read after every tick, as without it; a snapshot taken mid-card (Ep203 at 3.0 s) and amid the stats and credits (Ep202 at 7.0 s) restores the screen's items as the straight run has them.

### Snapshots

- A snapshot is the sim's whole state between two frames: every stateful class has a codec (`snapWrite`/`snapRead` or its package's `src/snapshot.dart`) on `prismarine_snap`.
- Slice-owned values are written by origin and found again in the reader's slice; one Lua state is held, and a snapshot that reaches a closed state fails.
- The file is `runs/<stamp>/snapshots/<frames>.snap`: a JSON header (frames, game time, route hash, reason) and a zlib body; it belongs to a route when the hash of the route's header and first frames matches.
- A real-time run's snapshots come from `apps/mcsm_shadow`, a separate process replaying the recording (prismarine_replay's `shadowMain` with `GameReplay`); captures write in process.
- A snapshot holds the recording build's state, so a fix whose effect starts earlier is verified with `--snapshots=off`.
- God mode's Lua functions are the session's own: a snapshot holds only S1's, and a restored session loads the chunk again for S2's without taking object ids (a restore without them let Jesse's stamina run out in the owner's Ep205 snow golem fight, where the run's stayed full).
- A session with extensions sets the header's extensions flag (8), lists each extension by id and version after the flags and writes each extension's section after the roots; a reader refuses a body whose list is not its session's own, and a body with the UI flag (4) of the format before extensions ([snapshot](../formats/port/snapshot.md)). A body without extensions has the bytes it had before extensions.
- S2's own state (the style system's transitions, the scenes' agent priorities, running and free walk, Footsteps2's last pose, the bridge's commands held for the next sound frame and its emitter play list) follows S1's fields only in S2 sessions, so S1's snapshot bytes stay as they were; `test/s2_snapshot_data_test.dart` restores the treasure room mid-intro, at the choice and after the click.

### The sim isolate

- In real time the game runs on its own isolate (`--sim=isolate`, default; captures run `--sim=inline`).
- Each frame the sim sends a snapshot of what changed (agent states with packed poses, the property delta, scenes, the log tail) and a draw frame; the UI isolate keeps a replica (`GameView`) that the binding and look read.
- The property delta carries each changed set's keys, with the ones inserted since the last delta last, in the set's order, so the replica moves them to its end and keeps the game's key order (a key removed and set again in a frame).
- The sim answers before it runs its audio bridge; frame extraction drains visibility changes and preload requests.
- Captures are byte-identical between inline and isolate.

### Seasons

- `GameSeason` comes from the slice manifest's `season`: S1 holds the Lua exe profile, the first episode set (`Minecraft101`), the "Begin Episode" prefix and the new game's Player Choice (4); S2 holds its Lua profile, `Minecraft201`, Player Choice 7 and the new game's previous-season save (39: the save file creator's Start Now, [s2/new-game](../formats/s2/new-game.md)), and entries it lacks throw `UnsupportedError` until they are traced.
- S2 sessions bind S2's own engine functions on top of S1's (`api/season2*.dart`) and set `ChoreEngine.minecraft2`: controller time in float, a controller pass that reaches chores played during it, a mirrored resource's absolute mover mirrored after its targeted blocking, the audio bridge's start rules (a line with its resource's contribution and a millisecond into its block, a sound event once the time is past its block's start), a chore's lines ending when it is killed or ends, the style idles of `<guide>-IDLES.prop` (chores or animations) with chores' StyleIdleTransitionsRes transitions, style idles and animation base layers that move nothing ([s2/chores](../formats/s2/chores.md)), Footsteps2 on the last frame's pose and the bridge's S2 sound frame ([s2/sound-frame](../formats/s2/sound-frame.md)), and a Location Info that finds its parent in its own scene first (`EngineRules.attachesInOwnScene`: a scene added beside another with agents of the same names hangs its props on its own agents, [s2/bindings](../formats/s2/bindings.md) "Scene swaps").
- Everything else is S1's exe trace, checked against S2's on the treasure room's path ([s2](s2.md) "Playback").

## How to check it

- `dart test` in `mcsm_math`, `mcsm_lua`, `mcsm_flow`, `mcsm_chore`, `mcsm_runtime`, `mcsm_game` and `mcsm_ui_mod`; `-t oracle` runs the Lua traces against the reference build, `slicedata` tests need a live slice (`$MCSM_EP10<n>_SLICE`).
- After a change to the S2 profile, rerun its probe in the exe (`mcsm_lua/test/native/s2/probe.lua` through the S2 harness's `lua` command) and compare with `dart run tool/s2_probe.dart <dir> --oracle=<the exe's output>`.
- `packages/mcsm_game/tool/episode_probe.dart` enters any scene or plays a new game headless; `census.dart` and `unbound_census.dart` list engine names called and unbound.
- `route_check.dart`, `route_bench.dart --fingerprint` and `route_audio.dart` replay a route headless ([testing](testing.md)).
- `ui_trace.dart` (in `mcsm_ui_mod`'s `tool/`) `<route> --slice=<episode of a game folder with the mod>` prints the UI model's changes along a route; `--snap-at=<s>` goes on from a snapshot taken and read at that time.
- `ui_scenes.dart` (the same folder) `<episode> --script=<Script>|--route=<route>|--episode` logs the presentation scenes and chores a run opens; `--trace=<screen>` prints a screen of the UI model as `ui_trace` does, `--snap-at=<s>` goes on from a snapshot, `--fp=<file>` writes the corpus fingerprint, `--lua=<t>:<chunk>` presses a hidden button at a time (the stats' Continue).
- `snap_check.dart <route> --at=… --diff --then=300`, `snap_compare.dart` and `test/snapshot_data_test.dart` show missed snapshot state; bump `gameSnapshotVersion` when the format changes.
- `route_bench --mirror=<n>` checks the replica against the game every n frames.

## Open items

- Untraced or inferred rules are marked `[INF]` in the formats docs; each is an open item there.
- S2's engine names past the treasure room (S2c's successors in [s2](s2.md)); text chunks are compiled with GameApp.exe's constant folding, which differs from Minecraft2.exe's for a constant `%` or `^` (no S2 dialog text has one).
- The Lua stack boxes every number; the heaviest sim scenes spend much of their tick there (a change to prismarine_lua, in prismarine's goals; see [perf](perf.md)).
- The main menu's own save UI and pruning of old run snapshots.
- A session with the UI mod refuses a snapshot taken without it, and the other way round (its Lua state's boot objects differ), and a snapshot of the UI mod's format before extensions: the corpus's chunk snapshots and older runs' snapshots taken with the mod need taking again, while the routes' fingerprints stay the same.
- A tool that does not register the build-time mods runs a game folder with the UI mod without the mod's code (it logs so): only `corpus.dart`, `route_bench.dart` and the mod's own tools register them.
- Not checked: a LoadScript reset with the mod (the model and bindings are cleared and the module file runs again in the new state), UI input from a real widget (no screen takes input yet; the route path is in place).
- The presentation screens, not checked: S1's fingerprints and snapshot over its next time on beyond the headless runs named in the UI mod section, S2's previously on of Ep202, Ep204 and Ep205 and the end of episode of Ep201, Ep203 to Ep205, a real-time run in the player; the stats' Refresh and other buttons beyond Continue.
- The end of episode takes the offline branch in the port, where both exes under Wine take the online one: Ep202's stats show "You currently are offline" where Minecraft2.exe shows "Refresh to download the latest choices" with a Refresh button, and S1's Ep101 shows the offline popup where GameApp.exe shows the stats over the 3D cube ([presentation](../formats/telltale/presentation.md)). The port's stand-ins for the network state (`MenuUtils_PlatformIsConnectedToInternet` and Menu_Stats' online checks) take another branch; a fix moves logic and the corpus.
- The main menu's key art (`ui_keyArt`, a 3D scene with characters, lights and bokeh in both seasons) stays with the renderer when an episode's own main menu opens it.
