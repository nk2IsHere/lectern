# Mods that players add

Status: built (2026-12-22) with the owner's decisions of 2026-12-22, not released. The goal is "Mods that players add"
in [goals](../../memory/goals.md). It builds the runtime tier of [decisions](../../memory/decisions.md) "Code in mods,
two tiers".

## Goal

A player picks a mod's zip or folder on a Mods page in Settings. The mod then runs in the released app without a
build. The page turns mods on and off, orders them, shows their options and reports the mod that failed. A broken mod
never stops Lectern from starting and never freezes it. The first release also carries texture packs. The choice
flowchart comes after it, as the first larger mod, with a spec of its own.

## Decisions

1. **A Mods page in Settings** (the owner, 2026-12-21), not a folder that the player has to find.
2. Two tiers, no interpreter for Dart, no WebAssembly and no native plugins (the owner, 2026-11-30). A mod holds Lua,
   `rfw` screens and assets.
3. A mod's Lua runs in the game's own Lua state with the game's API. A mod can therefore change the story's logic.
4. Texture packs are in the first release (the owner, 2026-12-22).
5. The flowchart comes after the mod system is in place (the owner, 2026-12-22). The release does not wait for it.
6. Mods use the player's normal saves, without a backup (the owner, 2026-12-22). A warning shows when a mod is added.
7. Mods are added, removed, ordered and switched from the main menu alone (the owner, 2026-12-22).
8. The gates, the corpus and the tools run without the player's mods. Our picture and game checks do not depend on
   them.

## The state today

A test on the code of 0.5.3 ran each case below headless over Ep201's sea temple, with a scratch game folder that
links to the converted one.

| Case | Result |
|---|---|
| A new mod folder with a Lua file for a shipped script | Works. The file runs after the shipped script, gets PrismUI, calls the game's functions and puts a screen into the UI model |
| Files and programs from Lua | Refused. `io.open`, `os.execute` and `os.getenv` give nothing |
| A runtime error in the mod's Lua | Logged. The game goes on |
| A syntax error in the mod's Lua | Ends the run. `runModFile` catches `LuaError` and the compiler throws `LuaLoadError` |
| `while true do end` | The game stops for good. The VM has no limit |
| A mod's file for a script that the UI mod also hooks (`Subtitle.lua`) | Only one of the two runs. The mod's file won and the game had no subtitles |

These points come from reading the code and are not tested.

- A mistake in a mod's declaration file ends the player at its start (`main.dart`, `DeclarationError`).
- A screen in the UI model draws only with a Dart builder in `UiScreens`. A mod has no way to add one.
- A snapshot's header lists the extensions and not the mods. A snapshot taken with a mod restores without it.
- A route's header does not list the mods either.
- The renderer draws most of a scene from the cooked texture arrays and vertex pools in the episode's own `cooked/`.
  A mod's texture or mesh of the same path does not reach those draws.
- The runner already draws a texture that no array of the scene holds. It binds the texture's own file as an array of one
  layer (`runner_pulled.dart`). A replaced texture can take that path.

## A mod's folder

```
flowchart/
  metadata.yml          the mod's description
  init.lua              runs once per Lua state (optional)
  scripts/<Module>.lua  runs after the shipped script of that name
  s1/scripts/, s2/…     the same for one season
  screens/<screen>.rfwtxt
  pictures/*.png        pictures of the mod's screens
  textures/<name>.png   replaces the game's texture of that name (or .ktx2)
  options.yml           rows on the Mods page
```

`metadata.yml` has the overlay's key `dependencies:` with the seasons or episodes that the mod applies to. These keys
are new.

| Key | Value |
|---|---|
| `title`, `author`, `description`, `version`, `url` | Texts of the Mods page. `title` is required |
| `api` | The number of the mod API that the mod was made for. It is required. A player with a lower number refuses the mod and asks for an update of Lectern |

The mod's id is its folder's name: lower-case letters, digits and `_`. The ids of our overlays and of the
repository's mods are taken.

A mod of a player holds no `packages/` and no declaration files in API 1. New seasons and slices need the converter
and come later.

## Installing

- The mods are in `<data folder>/mods/<id>/`. The game folder holds only what the tools make. A game folder
  that is made again leaves the mods alone.
- `<data folder>/mods/mods.json` holds each mod's id, whether it is on, its place in the order and the values of its
  options. The page writes it. Lectern never changes a mod's own files.
- `SliceOverlays` reads that folder as a second source of overlays. `enabled:` and `order:` of `metadata.yml` do not
  count there. A switch, off by default and turned on by the player alone, keeps the gates and tools without them.
- Add a Mod takes a zip or a folder. The files are unpacked into a staging folder beside the mods, checked and renamed
  into place. The checks are:
  - one `metadata.yml`, at the root or in the zip's only folder
  - a known `api` and a free or an updated id
  - only the file kinds of a mod: `.yml`, `.lua`, `.rfwtxt`, `.png`, `.ktx2`, `.md`, `.txt`, `.json`
  - no path that leaves the folder, no links and at most 8 GB unpacked
  - each Lua file compiles, each screen parses and each module file has its shipped script
  - each file in `textures/` has the name of a texture of the installed seasons; other names are listed as a warning
- A failed check shows its reason in plain words and installs nothing.
- A mod with the id of an installed one replaces it after a question that shows both versions. Its options stay.
- A new mod is on after the player confirms a page with its title, author, seasons and the line "Mods can change the
  game's story and your saves. Add only mods you trust."

## The Mods page

A tab Mods in Settings, between Gameplay and Game, in the look of the other tabs.

- Add a Mod is the first row. Get Help opens the guide for authors.
- Each mod is a row with its title and an On and Off switch, in the order in which the mods apply. The panel at the
  right shows its author, version, description, seasons and state.
- Enter on a row opens the mod's page: its options, Move Up, Move Down, Open Folder, Copy Error and Remove. Remove
  asks first.
- The states are On, Off, Needs a newer Lectern, Not for the installed seasons and Stopped with the reason.
- A mod can be turned on or off from the main menu. In play the page shows the mods and lets the player change
  their options. The rest is greyed with "Change mods from the main menu".
- `mods/ui` and `mods/hdr` do not show. They are parts of Lectern.

`options.yml` is a flat list like the base game's declarations. A record has `id`, `label`, `description`, `kind`
(`toggle`, `choice` or `slider`), `default` and, by its kind, `values` or `min`, `max` and `step`.

## Lua

### Hooks

- Every mod's file for a script runs, not only the top one. The UI mod's file is first, then the players' mods from
  the lowest to the highest in the order. A later one wraps the functions as the earlier ones left them.
- `init.lua` runs once per Lua state after the boot scripts of the game. The mod's files for a boot script run before
  it. `Mod.Require` shares code between them.
- A file gets two arguments, `local PrismUI, Mod = ...`.
- A mod's files share one environment table that falls back to `_G`. A global that the mod makes by accident stays in
  the mod. A mod changes the game with an explicit `_G.Name = …`.
- Screens of `PrismUI` calls get the mod's id as a prefix. Two mods can each have a screen `main`.

### The `Mod` table

| Call | Effect |
|---|---|
| `Mod.Id`, `Mod.Version`, `Mod.Api` | The mod and the API number of the player |
| `Mod.Option(id)` | The value of an option at the start of the current tick |
| `Mod.Read(path)` | A text file of the mod as a string, nil when it is missing |
| `Mod.Json(text)` | The table of a JSON text |
| `Mod.Branches()` | The episode's branch table (`cooked/branches.json`) |
| `Mod.Require(path)` | The value that a Lua file of the mod returns. The file runs once per Lua state |
| `Mod.EveryTick(fn)` | Calls `fn` on each tick of the game |
| `Mod.PauseEntry(label, screen)` | A button in the pause menu that opens the mod's screen |
| `Mod.Log(text)` | A line in the log with the mod's id |

The game's own functions are there as before. `ThreadStart` starts a script thread and `LogicGet` reads a choice.

### Limits

- `runModFile` catches a load error like a runtime error.
- A mod has a budget of steps per tick. A step is a function entry or a turn of a loop. The compiled code of a mod gets
  an opcode for each step as it loads. The game's own Lua keeps its opcodes and costs nothing more. The budget counts
  steps and not time. A replay therefore stops at the same place.
- A mod over its budget gets a Lua error and is stopped for the session: its later files, callbacks and screens do not
  run. Its wrapped functions stay in the game's tables. They raise the same error on each call and the game's script
  that called them ends there. The page and a notice in play recommend a restart of the episode without the mod.
- `string.rep` and `table.concat` of a mod refuse a result over 16 MB.
- The budget is 1,000,000 steps, about 65 ms of an empty loop on the Mac. Our own UI mod's files take 202 at most.

### Errors

A script error carries the id of its mod by the chunk's name, `=<id>/scripts/<file>`. The session keeps the count and
the first text per mod. The Mods page shows them after the session and Copy Error copies them with the versions.

## Screens

- The package is `rfw` 2.0.0 of the Flutter team. It needs Dart 3.12 and Flutter 3.44; we have 3.13.5 and 3.47.7. It
  reads descriptions of widgets as data and runs no code.
- `screens/<screen>.rfwtxt` is the text form. The player parses it off the frame when the session opens. No tool is
  needed to make a mod.
- A screen imports two libraries: `core` of `rfw`, for rows, columns, stacks, paddings and lists, and `lectern`, our
  own. `lectern` holds the game's look: text in the season's font, the button, the panel, the list row, the slider, a
  legend line with the glyphs of the device in use, a picture of the mod or the season's kit, a view that pans and
  zooms and a line between two points. The material library of `rfw` is not offered.
- The data of a screen is the UI model's screen: `data.<item>.<key>`. A screen redraws when its items change.
- An event of a widget is `event "press" { item: "restart" }`. It becomes a `UiEvent` and arrives in the function of
  `PrismUI.OnInput`, as our own screens' input does. The route records it.
- Focus works with keys, a pad and the pointer through the widgets of `lectern`. Escape and B close the screen on top.
- A screen that fails to parse or build draws nothing and stops with a reason, as a Lua error does. An error widget
  never shows over the game.
- The mod's screens draw over the game's screens and under the pause menu, except a screen that the pause menu opened.

## Texture packs

A pack is a mod with files in `textures/`. It needs no Lua.

- A file replaces the game's texture of the same name in every scene. It can be larger than the original, up to
  4096 on a side, with the original's proportions.
- **Preparing.** Adding the pack turns each PNG into a KTX2 file with mip levels, compressed for the GPU as BC7 and in
  the colour space of the original. S1's textures are sampled as stored and S2's carry sRGB in their format. The
  results go into `<data folder>/mods/.prepared/<id>/` and the author's files stay as they are. The work runs in the bundled
  `mcsm` tool with a progress line on the page and can be cancelled. A KTX2 file of the pack is taken as it is after a
  check of its header.
- We have no BC7 encoder. It comes as an established Rust crate through `prismarine_cargo`. The plan picks the crate.
- **Drawing.** The renderer gets the names of the replaced textures when a session opens. The lookup of a cooked
  scene's arrays (`textureAt`) then answers that it has no such texture and the draw takes the pack's file. No scene is
  cooked again and turning the pack off needs no work.
- **Cost.** Draws whose arrays do not fit one table go into more buckets. A pack that replaces most of a scene could
  cost draw calls. The replaced layers also stay in the scene's arrays on the GPU beside the pack's textures.
  If the measurement below is over the frame budget, preparing also groups the pack's textures into arrays per scene, as
  the cook does.
- The pack's textures load ahead of a scene with the scene's own, off the frame.
- For scale, the cooked arrays of all episodes are 8.9 GB, 1.5 GB as stored in the archives. A pack that doubles the
  size of every texture has four times the texels.
- `mcsm mods textures <episode> <folder>` writes the original textures of an episode as PNG files with their names,
  for an author's own use. The guide says that the game's textures must not be shared in a pack.

Two packs with the same texture follow the order of the mods. Meshes, sounds and animations of a player's mod are not
in API 1. The installer refuses them with that reason.

## Saves, snapshots and recordings

- A save belongs to the game and loads with any set of mods. Lectern writes the list of the mods that ran beside the
  save. Save Files shows "Played with: …" for it, with two titles at most.
- Lectern does not undo what a mod wrote into a save. The guide for authors asks for keys with the mod's id as prefix.
- A snapshot's header gets the list of the mods with their versions and a hash of their files. A session refuses the
  snapshot of another set and starts from the route's beginning, as it does for another extension list today.
- A route's header gets the same list and the options' values. A replay with another set says so in the log and goes on.
  The README of an F12 dump lists the mods. A report without mods stays the first thing to ask for.
- A mod's new Lua objects take ids from the extensions' range while its files and callbacks run. A function that the
  game calls makes its objects in the game's range. A game with mods is therefore deterministic for its set of mods and
  not equal to a game without them.

## Starting after a failure

- The player writes a mark before it opens a session with mods and removes it when the session ends. A mark found at
  the start means that Lectern ended in a session with mods.
- The main menu then asks: "Lectern closed unexpectedly while mods were on." The buttons are Turn Mods Off and Keep
  Them On.
- `--mods=off` starts without the players' mods.
- A mod that fails to read at the start is off with its reason. The player still ends its start for a mistake in our
  own declarations.

## For authors

- `docs/modding.md` is the guide: a first mod in ten minutes, the folder, the `Mod` and `PrismUI` calls, the widgets of
  `lectern`, the limits and the common errors.
- `mods/examples/dialog_log/` is a small mod with a hook, a screen, a pause entry and two options. It keeps the last
  lines of dialog. A test installs it from a zip and runs it. The releases do not carry it.
- Developer Options adds Reload Mods to the developer page. It restarts the episode at its last checkpoint with the
  files of the mods read again.
- `mcsm mods check <folder or zip>` runs the checks of the installer.

## Not in this design

- An online list of mods or a download from Lectern.
- Replacing our own screens, such as the subtitles, with `rfw` files. The screen ids leave room for it.
- Mod screens in the main menu. No game session with the mod's Lua runs there.
- New seasons, episodes or scenes from a mod of a player.
- Shaders. The tool for a mod's shader bundles comes with the Vibrant Visuals look, which needs it first.

## Order of work

Each step ends with a landing.

1. **Safe Lua.** The load error, all mods' files of a script, the mod's environment, the budget, errors by mod. The
   counting opcodes are prismarine's.
2. **Installing.** The mods folder, `mods.json`, the second source of overlays, the installer's checks, the lists in the
   headers of snapshots and routes, `mcsm mods check`.
3. **The Mods page.** The tab, the mod's page, options, the question after a failure, `--mods=off`. Mockups go to the
   owner before the code.
4. **Screens.** `rfw`, the library `lectern`, events, focus, the pause menu's entry.
5. **Texture packs.** First a test of the drawing path with one replaced texture, then one with every texture of a
   large scene at double size, measured on frodo. Then the encoder, preparing, the page's progress and
   `mcsm mods textures`.
6. **The guide and the example.** `docs/modding.md`, `mods/examples/dialog_log/`, Reload Mods. Then the release.

The flowchart starts after the release. Anything that it misses in `lectern` or the `Mod` table is added with it.

## Checks

- The six cases of "The state today" become tests, each with its new result.
- D1 and the corpus stay the same without mods. The game's Lua takes no more time in `route_bench`.
- A recorded route with the example mod replays to the same events twice. A snapshot of it restores with the mod and is
  refused without it.
- A zip with a path outside its folder, a link, a wrong `api`, a broken Lua file and a broken screen each leave the mods
  folder unchanged.
- The example installs from the page and runs on Windows, Linux and macOS.
- A pack with one changed texture shows it in every draw of that texture in S1 and S2. The other pixels of the captures
  stay the same. With the pack off, the capture equals the one without mods.
- A pack that doubles every texture of Ep201's Beacontown gives its preparation time, disk size, GPU memory and frame
  times against the game without it.
- Frame times with the example's screen open stay within the budgets of [perf](../../areas/perf.md).
