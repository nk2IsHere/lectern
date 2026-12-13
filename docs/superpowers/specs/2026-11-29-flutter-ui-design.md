# One UI for the whole game, in Flutter

Status: design, decisions taken with the owner (2026-11-29). Plan: [the UI plan](2026-11-29-flutter-ui-plan.md).

## Goal

The game's UI scenes go. Every menu, every in-game interaction and every presentation scene of both seasons is drawn
by Flutter widgets in S2's look, over the 3D view. The same UI is the game's launcher, its save screen and its
settings. The game's logic stays the game's: its Lua and data decide what is shown, when and with which result; the
new UI only shows it and takes the player's input.

## Decisions (owner, 2026-11-29)

1. **Everything moves.** No `ui_*` scene of either season is drawn any more: the menus (main, pause, settings, saves,
   episodes, stats and choices, credits, popups, end of episode), the interactions (dialog and subtitles, choices and
   their timer, action prompts, the reticle, notifications, QTEs and struggles, combat and health, crafting,
   inventory, free build, crowd play, S1's peek, panic meter, frying pan, investigation and diagram) and the
   presentation scenes (title and location cards, previously on, next time on, key art, opening credits, letterbox,
   vignette). The game's logic reads its UI scenes (the U0 survey, `research/2026-11-29/ui/survey.md`): the choice
   timer is the UI chore `ui_dialog_timer` and the default pick fires when it ends, a choice is taken when its press
   chore ends, hit tests and text extents read UI agents, and several UI modules draw from the shared random
   generator. So the sim keeps loading and ticking the `ui_*` scenes, hidden, and Flutter draws the screens from
   them (coordinator, 2026-11-29 night, under the owner's overnight instruction; the alternative, stand-ins with the
   shipped answers for about 95 engine functions on UI agents and chores per season, would change logic values).
2. **S2's own look, rebuilt.** Flutter widgets reproduce S2's UI from S2's own assets: its button, panel and frame
   textures, its fonts, its UI sounds and its layouts' proportions, resolution-independent. Both seasons use it.
2a. **One layout for both seasons: S2's** (owner, 2026-11-30). Dialog boxes, choices with their timer and subtitles
   take S2's layout in S1 too (S2's places, sizes and order, such as the timer bar's place), not S1's scene places.
2a2. **S2's notification sound in S1** (owner, 2026-11-30): S1, which has no notification sound in its data, plays S2's
   (`UI_SFX_Notification` and its kinds' events from S2's Common bank) when a notification shows, through the UI
   layer's sound path with S2's bank loaded in the S1 session's audio output.
2b. **The menus' layout redesigned** (owner, 2026-11-30): the main menu, settings and pause menu as the
   [menus' layout design](2026-11-30-menu-ux-design.md) describes (tabs, a list on the left, a detail panel, the
   menu's or the game's backdrop, no dirt). The menus keep the game's own items, texts and commands.
2c. **One episode menu for both seasons** (owner, 2026-11-30): S2's episode menu with the episode cards along the
   bottom, all episodes in story order (S1 Ep1–8, then S2 Ep1–5), each card naming its season, the treehouse and the
   treasure room after their season's episodes; a playthrough runs across the seasons, Ep108's end leading into
   Ep201 with the S1 choices that S2 imports. No separate season sections.
3. **One main menu.** One menu serves the whole game: Season 1 and Season 2, each episode in order with the treehouse
   and the treasure room, New Game and Continue per playthrough, the saves, the settings (the game's audio, display
   and controls, our graphics options, the input device), the choices recap. An episode's end leads to the next. It
   replaces the launcher for players; the current launcher stays a developer tool.
4. **The game's rules exactly.** Choice timers and their default pick, QTE windows, notification texts, which prompts
   exist and what they do come from the game's Lua and data as today. UI input reaches the sim as recorded input, so
   routes, snapshots and replays stay deterministic.
5. **Edits to the game go into a mod, tracked in git.** Where the game's behaviour must change for the new UI (its UI
   modules made to call ours, its UI scenes no longer opened), the changes live in one mod overlay that applies to
   every season and episode, the game folder's first mod. It lives in the repository (`mods/ui/`), and the game folder
   points to it, as an overlay may live in another directory. The converted seasons and episodes stay as the slicer
   makes them.

## How it fits together

```
 game Lua (logic, unchanged) ──calls──▶ UI modules (the mod's Lua, replacing the shipped ones)
                                              │  PrismUI.* (Dart functions in the Lua runtime)
                                              ▼
                                   UI model (sim isolate, plain data, in snapshots)
                                              │  each frame, changes only (like frame plans)
                                              ▼
                                   Flutter UI (UI isolate: widgets over the 3D view, S2 theme)
                                              │  taps, keys, pad, choice picks
                                              ▼
                                   input events ──recorded in the route──▶ sim tick ──▶ the module's Lua callbacks
```

### The mod overlay

- `mods/ui/` in the repository with its `metadata.yml` like every overlay (`dependencies: [s1, s2]`, and `packages:`,
  the packages of its code and the packages whose extension points and kit they use: `mcsm_ui_mod`,
  `mcsm_ui_mod_screens`, `mcsm_game`, `mcsm_ui`). It holds only our own files (`.lua`, `.yml`, `.md`, and in
  `packages/` its Dart packages): nothing extracted or converted from the installs goes into git (CLAUDE.md). Its
  history is its git history; it has no `provenance:`.
- The mod's Dart is in `mods/ui/packages/`, a build-time mod compiled into the player: `mcsm_ui_mod` (pure Dart, in the
  workspace) is its part of the game, an extension of `mcsm_game` ([runtime](../../areas/runtime.md) "Extensions"),
  and `mcsm_ui_mod_screens` (Flutter) holds its screens. The overlay does not read `packages/`. The player registers
  both at the start of each isolate (`apps/mcsm_player/lib/src/mods.dart`).
- The game folder points to it with a file `ui.yml` (`path: mods/ui`). A relative path is read against the
  repository of the running code, so each checkout's player and tools read their own mod, the one that matches their
  PrismUI. `enabled: false` in the pointer turns the mod off on that computer; a pointer whose folder is missing adds
  nothing. `mcsm game mods` writes the pointers; `mcsm game update`, the player's `game` step, writes them only into a game folder it makes.
- A mod applies on top of every stack that holds one of its dependencies, so a path in the mod wins over the episode
  and its season. A folder of the mod with the name of an overlay (`mods/ui/s2/`) applies on top of that overlay alone,
  before the mod's own files: S1 and S2 have modules of the same name (`Notification`, the menus), so a module file
  goes in the folder of its season.
- A module file (`scripts/<Module>.lua`, in a season's folder) does not replace the shipped script of its name: the
  shipped bytecode loads and runs as before, then the module file runs once in that Lua state, through `require` or
  `RunScriptFile`, with the PrismUI table as its argument (`local PrismUI = ...`). It wraps the module's global entry
  points where a screen opens or closes and says what binds where. No decompiled game Lua is copied into the mod.
- The S2 UI assets the widgets read (textures, fonts, sounds) are read from the S2 season overlay at run time, as the
  slicer converted them; the mod names them, it does not copy them.
- `mcsm game mods --check` checks each mod: its pointer, its dependencies, that it holds only our own files, that
  each module file has its shipped script, that the repository has each package of `packages:`, and that none of them
  changed after the mod's last commit outside `packages/` (that change asks for a look at the mod).

### Hidden UI scenes

- The sim loads, ticks and snapshots the `ui_*` scenes as today; the renderer leaves out of every frame the scenes that the
  mod gives to `PrismUI.Replace`.
- The UI model reads what a screen shows from them through bindings: an item's text from a text agent, its
  visibility and alpha from an agent, a timer's progress from a chore controller. The mod's Lua wraps the global entry
  points to open and close screens and to say what binds where.
- UI input becomes a route event that calls the same Lua global the shipped input map or button command calls, so the
  game's own handlers run.
- The game's Lua state and its object ids stay as the shipped game's: PrismUI adds no global (`require` keeps its
  place in `_G` with a new value), and PrismUI's objects and every object a module file makes while it loads take Lua
  ids from the extensions' range (from 2^48). A function of a module file that the game calls later makes no Lua object
  at all: no table, closure or coroutine, only calls with the values it has. Object ids, and with them `pairs` order
  over object-keyed tables, stay as without the mod, and the corpus does not move.

### PrismUI and the UI model

- The UI model (`prismarine_ui`'s `UiModel`, plain data owned by the sim): screens by name, each open or closed with
  items by name, each item with values under keys (nil, a bool, a number, a string), and the scenes the UI draws in
  the renderer's place. A change is stamped with the game clock. The model, the bindings, the screens' input functions
  and the module files run are the UI mod's extension state (`PrismUiState`, id `ui`), which a snapshot holds in its
  section of the extension, and a restore sends the whole model again.
- Each frame the sim reads the bindings into the model (the extension's `afterTick`) and sends its changes
  (`FrameSnapshot.extensions['ui']`, the changed screens whole) to the replica of the extension's view in the UI
  isolate's `GameView` and in the build isolate's, as frame plans travel.
- The calls of the PrismUI table, implemented in Dart on the sim isolate (`mcsm_ui_mod`'s `prism_ui.dart`); the
  module-specific calls of U0's proposal (`Notify`, `Choices`, `Prompt`, `Card`, `Popup`, `Items`) are functions of
  the module files over these:

| call | effect |
|---|---|
| `Open(screen)`, `Close(screen)`, `IsOpen(screen)` | a screen's open flag; its items stay |
| `Set(screen, item, key, value)`, `Get(screen, item, key)` | one value; nil removes it |
| `Bind(screen, item, key, kind, source, prop, component)` | a value read after each tick: `"prop"` (agent `source`'s property `prop`, a vector's `component` 1 to 4; a handle gives its file; a `prop` of the form `#` and 16 hex digits is that symbol, for a key whose name the data does not hold, such as a material's runtime key), `"text"` (the text agent `source` shows), `"visible"` (agent `source`'s "Runtime: Visible"), `"progress"` (chore controller `source`'s time over its length), `"agent"` (agent `source` whole under the item's own keys: whether it draws, its place through its scene's camera in shares of the view, the view heights one unit covers, roll, the projection of its mesh's x, y and z axes, alpha, scene priority, layer, mesh, colours, selection box, rollover, textures, text, its layout keys and its Text Background; with `prop` the joint its mesh is skinned to, whose pose moves the place and axes), `"mirror"` (every agent of scene `source` that draws, each as an item of its own with the keys of `"agent"`), `"chore"` (the chore named `source`: playing, time, length, or with a key the share of its length played), `"inputs"` (the input codes that the active input maps bind to the handlers in `source`, joined by `\|`, as decimal codes joined by commas) |
| `Unbind(screen, item, key)` | drops a binding |
| `Replace(scene)`, `Restore(scene)` | the renderer leaves the scene out while the UI draws it; it still runs |
| `DebugMenuAllowed()` | false in a player's run of the main menu without its developer options |
| `OnInput(screen, fn)` | `fn(item, action, value)` receives the screen's input on a new script thread at the input step of a tick |

- Input: a widget posts a `UiEvent` (`[screen, item, action, value]`), the player sends it as an `ExtensionOp` of the
  extension `ui`, the route records it under `ui` in the frame's line, and the sim delivers it at the next tick's
  input step. A replaying route
  gives its own events and drops the widgets'.
- Texts come from the game's localised strings through the text agents; times come from the sim's clock, so a timer
  drawn by Flutter is the game's timer.

### Moving a module (U2 to U5)

1. Find the module's screen, its entry points, the UI agents it shows and the chores that animate them in the U0
   survey (`research/2026-11-29/ui/`: `functions-s2.md`, `layout-s2.md`).
2. Write `mods/ui/<season>/scripts/<Module>.lua`: `local PrismUI = ...`; `PrismUI.Replace` for each `ui_*` scene the
   screen draws; at load, the bindings for what the agents show; wraps of the global entry points that open, close or
   set the screen, each calling the original first. Every table, closure and string the file needs is made at load.
3. Input: `PrismUI.OnInput(screen, fn)` with a load-time function that calls the Lua global the shipped input map or
   button command calls.
4. Add the screen to `registerUiModScreens` (`mods/ui/packages/mcsm_ui_mod_screens/lib/mcsm_ui_mod_screens.dart`) in
   its drawing order and draw it from `UiScreenContext`'s values with the theme kit: `UiAt` places in reference pixels
   (a scene unit is `uiUnit`, 100 reference pixels, from (960, 540) with y up), `UiText` in the agent's font,
   `UiSliceBox` and `UiImage` for its textures. List its textures in that registration for the session's kit to load.
   A screen that takes the pointer handles its own hits; the rest of the layer ignores the pointer.
5. Check: `mods/ui/packages/mcsm_ui_mod/tool/ui_trace.dart <route> --slice=<a game folder with the mod>` prints the
   model's
   changes along a route (`--snap-at=<s>` restores a snapshot on the way); the route's fingerprint
   (`route_bench --fingerprint`) with and without the mod is the same bytes; the screen beside the shipped scene's
   frame.

### Play screens (U4)

The screens of play (QTEs, struggles, health, death, combat, press and hold, peek, panic meter, frying pan, station,
inventory, crafting, free build, S1's air bubbles and Harper's VR) are animated by their scenes' chores: a prompt pops,
shakes and fades by "Render Axis Scale" and "Render Constant Alpha", a heart swaps its texture, a meter's fill is a
paused chore. Each such screen mirrors its scene: its module file binds every drawn agent (whether it draws; its place,
size, roll and alpha through the scene's own camera; its mesh, Render Layer, Render Diffuse Color and texture
instances; a text agent's text, scale, font and colour; a meter's fill) and wraps no function. The screen draws each
agent as its UI mesh with S2's textures, an S1 agent as the S2 mesh of its mesh's name or of a table, at the S1 mesh's
height. The logic and its Lua run as without the mod, and the screen follows every chore of the shipped scene.

Not mirrored, as decided for this step: S2's in-world prompts (agents that QuickTimeEvent_UI and StruggleQTE make in
the game's 3D scene, which the renderer still draws), crowd play (online only, off in the port), S1's archery
crosshair (a 3D scene's agent) and InteractiveTimer's text (an agent in the HUD's `ui_overlay`). The UI meshes are
drawn unlit: a lit material of a 3D prompt (S2's keyboard keys) draws flat.

### The Flutter UI

- A package of widgets (`packages/mcsm_ui`, the kit and the layer; the screens are the mod's), the S2 theme (textures as nine-slices, fonts, sounds, focus and highlight
  states), screens for each module, and the composition over the 3D view and its letterbox: `UiLayer`, a layer of the
  player's stack over the 3D view, lays each open screen out in the game's screen. It reads only the UI model and the
  S2 season's UI assets.
- Input: keyboard and mouse, pad with focus navigation, as the game's own controls (the reticle and walk input stay
  the sim's). A widget's input becomes an input event of the route, delivered at a tick boundary.
- A screen that draws its controls away from the hidden agents that the game hit-tests (S1's choices and dialog boxes
  at S2's places, decision 2a) registers a pointer map (`UiPointerMaps`): the player sends the game the cursor moved
  from a drawn control into its hidden agent and draws its own cursor at the pointer. The route records the moved
  cursor, and the game picks, rolls over and plays its sounds as without the mod.
- The main menu, the save screen and the settings are screens of the same UI. Before an episode is loaded the menu runs
  over a backdrop of its own; in an episode the game's menu calls (pause, end of episode) open the same screens.
- Settings write the game's prefs as today and the player's own options (graphics, input device), so the F1 panel and
  the menus agree.

### Presentation scenes

- Title and location cards, previously on, next time on, key art, credits and the end of episode are drawn by Flutter
  from the game's own assets (the key art images, the credits text, the episode names) at the times the game's Lua
  asks for them. Videos the game plays go through the player's video path.
- Letterbox and vignette are widgets over the 3D view, with the sizes and fades the game sets.

## What changes elsewhere

- The 3D renderer no longer draws UI scenes; their passes and views stay in the renderer for the scenes that are not
  UI (render textures, overlays the game draws in 3D). Text drawn in 3D scenes stays.
- D1 is taken again once (its frames show the UI). The corpus should not move: the UI scenes still run hidden and the
  mod changes no logic; a corpus run at the end checks it, and any move is a fault to find, not to rebaseline.
- Exe comparisons of the UI end; the exe stays the reference for the logic behind it.

## Not in this design

- Touch input, other languages than the game's, accessibility features beyond focus navigation: later, as options.
- Mods other than this one; the mod loader handles one mod well and stacks more by the same rule.
