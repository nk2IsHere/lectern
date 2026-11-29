# One UI for the whole game, in Flutter

Status: design, decisions taken with the owner (2026-11-29). Plan: [the UI plan](2026-11-29-flutter-ui-plan.md).

## Goal

The game's UI scenes go. Every menu, every in-game interaction and every presentation scene of both seasons is drawn
by Flutter widgets in S2's look, over the 3D view. The same UI is the game's launcher, its save screen and its
settings. The game's logic stays the game's: its Lua and data decide what is shown, when and with which result; the
new UI only shows it and takes the player's input.

## Decisions (owner, 2026-11-29)

1. **Everything moves.** No `ui_*` scene of either season runs any more: the menus (main, pause, settings, saves,
   episodes, stats and choices, credits, popups, end of episode), the interactions (dialog and subtitles, choices and
   their timer, action prompts, the reticle, notifications, QTEs and struggles, combat and health, crafting,
   inventory, free build, crowd play, S1's peek, panic meter, frying pan, investigation and diagram) and the
   presentation scenes (title and location cards, previously on, next time on, key art, opening credits, letterbox,
   vignette).
2. **S2's own look, rebuilt.** Flutter widgets reproduce S2's UI from S2's own assets: its button, panel and frame
   textures, its fonts, its UI sounds and its layouts' proportions, resolution-independent. Both seasons use it.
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

- `mods/ui/` in the repository with its `metadata.yml` like every overlay (dependencies, provenance; the
  one-game-folder spec). It holds only our own files: nothing extracted or converted from the installs goes into git
  (CLAUDE.md).
- The game folder names overlays that live elsewhere by path (a mod's entry in the game folder pointing to
  `mods/ui/`), so the player and every tool stack enabled mods above the episode and its season, and a path in the mod
  wins over both.
- Its Lua keeps the game's code where it is: a module file of the mod (`scripts/<Module>.lua`, which the runtime loads
  before the shipped `.luac` of that name) loads the shipped module and replaces only its presentation functions
  (opening `ui_*` scenes, setting texts on agents, playing UI chores, reading UI agents' input) with calls of
  `PrismUI`. The logic runs from the shipped bytecode unchanged.
- The S2 UI assets the widgets read (textures, fonts, sounds) are read from the S2 season overlay at run time, as the
  slicer converted them; the mod names them, it does not copy them.
- `mcsm game` checks the mod (its provenance, staleness by its own code paths).

### PrismUI and the UI model

- `PrismUI` is a small Lua API implemented in Dart on the sim isolate: open and close a screen, set its items and
  texts, show a choice set with its timer, show a prompt, a notification, a QTE, a card. Screens and items are named
  by the game's own names where the modules have them.
- The UI model is plain data owned by the sim: what each screen shows this tick. It is part of the sim's state, so a
  snapshot holds it and a restore brings the UI back exactly.
- Each frame the sim hands the model's changes to the UI isolate, as it hands frame plans to the build isolate.
- Texts come from the game's localised strings as today; times come from the sim's clock, so a timer drawn by Flutter
  is the game's timer.

### The Flutter UI

- A package of widgets, the S2 theme (textures as nine-slices, fonts, sounds, focus and highlight states), screens for
  each module, and the composition over the 3D view and its letterbox. It reads only the UI model and the S2 season's UI assets.
- Input: keyboard and mouse, pad with focus navigation, as the game's own controls (the reticle and walk input stay
  the sim's). A widget's input becomes an input event of the route, delivered at a tick boundary.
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
- D1 is taken again once (its frames show the UI), and the corpus is baselined again once: the UI scenes' agents and
  chores no longer run, so fingerprints move. What must not move: every dialog line, choice and its result, scene
  change and Lua-visible value outside the UI modules. A logic-only comparison of the old and new runs checks that for
  every corpus route before the rebaseline.
- Exe comparisons of the UI end; the exe stays the reference for the logic behind it.

## Not in this design

- Touch input, other languages than the game's, accessibility features beyond focus navigation: later, as options.
- Mods other than this one; the mod loader handles one mod well and stacks more by the same rule.
