# One UI for the whole game: the plan

Status: plan (2026-11-29), for the [design](2026-11-29-flutter-ui-design.md). Agents do the steps, at most three at a
time; the coordinator lands each step through the gates. Each step lands on its own and leaves the game playable: a
module not yet moved keeps its shipped Lua and its `ui_*` scene.

## U0, the survey

For both seasons: every UI module (S2: `Menu_*`, `UI_*`, `Dialog*`, `Notification`, `PlayerChoice`, `StruggleQTE`,
`MultiQTE`, `Crafting` and the reticle; S1: its counterparts), the functions the game's logic calls in it, the `ui_*`
scenes and chores it opens and plays, the input it reads, the strings and assets it shows, and the split of each
function into logic (stays) and presentation (goes to `PrismUI`). Also the S2 assets the look needs (textures, fonts,
sounds) and the layouts' measures from the scenes. Result: `research/2026-11-29/ui/survey.md`, which fixes `PrismUI`'s
calls and the screens' list. No shipped code changes.

## U1, the foundation

- The mod overlay in git (`mods/ui/` with its `metadata.yml`), the game folder pointing to overlays in other
  directories, the player and every tool stacking enabled mods above the episode, `sliceFile` finding a mod's path
  first, and `mcsm game` checking the mod.
- A mod's Lua module loading the shipped module and replacing only its presentation functions.
- `PrismUI` in Dart on the sim isolate, the UI model with its snapshot codec, its transport to the UI isolate in the
  frame's message, and UI input as route events.
- The Flutter UI package with the S2 theme from the S2 season's assets, and its composition over the 3D view.
- Proof: one module moved end to end (S2's `Notification`): the mod's `Notification.lua` over the shipped one, its
  screen, a route that shows notifications replayed with the same logic events, a snapshot restore in the middle of one.

## U2, the main menu, saves and settings

The game-wide main menu (seasons, episodes in order, playthroughs with New Game and Continue, an episode's end leading
to the next), the save screen, the settings (the game's audio, display and controls, the player's graphics options,
the input device), the choices recap. It replaces the launcher for players; `--launcher` keeps the developer one.

## U3, the core of play

Dialog and subtitles, choices with their timer and default pick, the pause menu and its screens, action prompts and the
reticle's labels, notifications of both seasons, popups.

## U4, the rest of play

QTEs, struggles, press and hold, combat and health, crafting, inventory, free build, crowd play, S1's peek, panic
meter, frying pan, investigation and diagram.

## U5, presentation

Title and location cards, previously on, next time on, key art, opening and closing credits, the end of episode,
letterbox and vignette, the video player's frame.

## U6, the whole game

Every episode of both seasons from the main menu to its end and into the next with the autopilot; the logic-only
comparison of every corpus route against the last baseline (dialog lines, choices and results, scene changes, Lua
values outside the UI modules identical); D1 taken again; the corpus baselined again; the owner's playtest.

## Order and checks

U0 and U1 run together (U1's proof module is known already); U2, U3 and U4 follow U1 and run side by side; U5 follows
U3; U6 is last. Every step: the gate, D1 (identical until U3 removes UI from its frames, then taken again with the
reason stated), the logic events of the routes it touches unchanged, the module's screens beside the shipped UI's
frame for layout and content. One corpus run at the end (U6).
