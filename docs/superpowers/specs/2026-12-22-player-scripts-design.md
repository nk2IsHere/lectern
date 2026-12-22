# Player scripts: mods that change Lectern itself

Status: design (2026-12-22) with the owner's decisions of the same day. Steps 1 to 5 are built. It extends
[mods that players add](2026-12-21-player-mods-design.md). The goal is "Mods that change the player" in
[goals](../../memory/goals.md).

## Goal

A mod changes the logic of Lectern and not only the game's scripts. It reacts to keys, scenes, saves and episode ends.
It moves the drawn camera, changes the game's speed, adds pages to the main menu, replaces our own screens and starts
episodes. It works in the released app without a build.

## Decisions

1. Lua first (the owner, 2026-12-22). A mod gets a Player API in Lua. Dart modules that load into the released app are
   an experiment beside it. The owner decides on them with its numbers. Until then the decision against a Dart
   interpreter (2026-11-30) stands.
2. The first version covers all four parts (the owner, 2026-12-22): camera and look, input and timing, menus and
   screens, saves and episodes.
3. A player script acts from the side of the person who plays. All that it does to the game is input that the route
   records. A recording of a session with such a mod replays without the mod.

## The state today

These points come from the code. None is tested yet.

- The game's Lua runs in the sim isolate and is deterministic. The window, the menus, the keys, the clock and the
  sessions belong to the UI isolate. A mod's Lua reaches only the first.
- Every action of the person reaches the sim as an `InputOp` (`packages/mcsm_game/lib/src/sim/frame.dart`). The
  route holds them.
- The game's speed is a factor on the frame's time step (`debug_state.dart`, 0.1 to 8). The F1 panel alone sets it.
- The draw answer carries the shown camera and the build isolate makes the plan from it
  (`GameView.shownCamera`, `RuntimeFrameSource.camera`). A changed camera must reach the build isolate with the plan's
  request.
- The sim places the reticle, the prompts and the picks with its own camera. A camera that changes in the drawn frame alone
  moves the world away from them.
- No Lua runs in the main menu apart from the sessions that read its texts.
- `UiScreens` maps the name of a screen to a Dart builder. The first registration of a name stays. A mod cannot replace
  a screen.
- A run starts from a map (`bootStart`): continue, a save, an episode with choices and a Jesse, or a point of the
  game's debug menu. The Skip tab of the episode select uses the last.

## The player script

`player.lua` in a mod's folder runs in a Lua state of its own on the UI isolate. All mods share the state. Each has its
own globals, as in the game's Lua state. It starts with Lectern when mods are on and ends with it. A change on the Mods
page starts it again. It gets one argument, `local Player = ...`. The functions of the game are not there.

| Part of a mod | Runs in | Sees |
|---|---|---|
| `init.lua`, `scripts/` | the game's Lua state, new for each part of an episode | the game's functions, `PrismUI`, `Mod` |
| `player.lua` | the player's Lua state, from Lectern's start to its end | `Player` |

The two talk by messages. `Mod.Send(name, value)` in the game arrives as the event `message` in the player script.
`Player.Send(name, value)` arrives in the function of `Mod.OnMessage` at the next tick and the route records it. A value
is a number, a text, a bool or a table of them, 64 KB as JSON at most.

`metadata.yml` lists the parts of the player that the mod uses, such as `player: [camera, input]`. The parts are
`camera`, `input`, `menus` and `saves`. The Mods page shows them before the mod is added. A call of a part that is not
listed is an error with the line to add.

### Common calls

| Call | Effect |
|---|---|
| `Player.On(event, fn)` | Calls `fn` for each event of that name |
| `Player.Option(id)`, `Player.Log(text)`, `Player.Read(path)`, `Player.Json(text)`, `Player.Require(path)` | As in `Mod` |
| `Player.Get(key)`, `Player.Set(key, value)` | A value that stays between starts of Lectern, 1 MB per mod |
| `Player.Send(name, value)` | A message to the mod's Lua in the game |
| `Player.Session()` | The episode, the scene, the playthrough and the game time of the running session, or nil |

| Event | Time |
|---|---|
| `menu` | The main menu shows |
| `session`, `sessionEnd` | A session of an episode opened or closed |
| `scene` | The game shows another scene |
| `cut` | The game's camera changed to another one |
| `pause`, `resume` | The pause menu opened or closed |
| `saved` | The game wrote a save |
| `episodeEnd` | The game goes on from an episode to the next one, with its id. The last episode of a season has no such event |
| `key`, `pad` | A key or a button, before Lectern and the game take it |
| `frame` | A frame of play, with its time step |
| `message` | The mod's Lua in the game sent a value |

The values of `Player.Set` go to `<data folder>/mods/.data/<id>.json`. Remove on the Mods page asks whether to delete
them. A new version of the mod keeps them.

### Camera and look

| Call | Effect |
|---|---|
| `Player.Camera.Ease(seconds, curve, distance, angle)` | Moves the drawn camera from its old place to the new one at each cut whose cameras are closer than `distance` and turned by less than `angle` |
| `Player.Camera.Offset(t)` | Adds `right`, `up`, `forward`, `yaw`, `pitch`, `roll` and `fov` to the drawn camera |
| `Player.Look.Set(name, value)` | Overrides an option of the Graphics tab until the session ends. The player's own setting stays |
| `Player.Look.Grade(t)` | `exposure`, `contrast`, `saturation` and `tint` of the finished frame |
| `Player.Look.Fade(seconds, color)` | Fades the frame to a colour and back |

- The changes apply to the drawn frame alone. The sim, the sounds and the saves do not see them.
- Lectern takes the offset and the easing back while the game aims with its camera: a reticle, a prompt, a station or
  a click in the world. The world would otherwise not be under the reticle. A mod that wants another view in free walk
  changes the game's own camera from `init.lua`, where picking follows it.
- Easing runs in Dart with the plan's request. A mod needs no function per frame for it.
- Easing between two places of one scene is in this version. A blend of two frames, as between scenes, is not. It
  needs the last frame of the old scene kept on the GPU.

### Input and timing

| Call | Effect |
|---|---|
| `Player.Action(id, label, key, button)` | A row in Settings, Controls that the person can rebind. The event `action` carries its id |
| `Player.Press(input, seconds)` | Presses a key, a mouse button or a pad's button for the game |
| `Player.Speed(factor)` | The game's speed, 0.1 to 8 |
| `Player.Hold(on)` | Stops the game's clock and starts it again |
| `Player.Forward(target)` | Runs the game without drawing to the next `choice` or `scene`. The event `forward` carries the reason it stopped |

- A function of the event `key` or `pad` that returns true takes the press. The game does not get it. Escape and Start
  always reach the pause menu.
- `Player.Press` is an input like a real one and is in the route. A choice is made by the press that a person would
  make.
- The speed is 1 again when a session opens. A notice shows a speed other than 1 for two seconds.
- `Player.Forward` uses the fast-forward of the developer page with the new targets `next:choice` and `next:scene`. Both
  stop at each choice, which the run never makes for the person, and as soon as the person has control, since the game
  waits there. The events `frame` and `cut` do not come during it.

### Menus and screens

| Call | Effect |
|---|---|
| `Player.MenuEntry(label, screen)` | A row in the main menu, between Your Choices and Settings |
| `Player.Open(screen)`, `Player.Close(screen)`, `Player.IsOpen(screen)` | A screen of the mod in the main menu or over the game |
| `Player.SetItem(screen, item, key, value)`, `Player.GetItem(…)` | The data of a screen, as in `PrismUI` |
| `Player.OnInput(screen, fn)` | The events of a screen |
| `Player.Replace(name, screen)` | Draws the mod's screen in the place of ours |

- The files are the `screens/<screen>.rfwtxt` of today with the same two libraries. A screen can be used by either
  script. The script that opened it owns its data.
- The screens that can be replaced are those of the UI model under the names `subtitle`, `dialog`, `notification`, `hud`
  and `menu`: the subtitles, the choices, the notifications, the health bar and the pause menu. The guide lists the
  data that each one gets. A test keeps these fields as they are. Each other screen follows when a mod
  needs it.
- A replaced screen shows the state that the game holds and takes the pointer. Keys and the pad go to the game, which
  moves the selection as before. The screen of `menu` takes keys and the pad as our own does. Escape always resumes.
- A replacement that fails to build gives its place back to our screen in the same session. The reason shows on the
  Mods page. A mod cannot leave a game without choices.
- When two mods replace the same screen, the higher one in the order draws. The page of the other says so.

### Saves and episodes

| Call | Effect |
|---|---|
| `Player.Episodes()` | The episodes that can be played, with their titles and their state |
| `Player.Playthroughs(season)` | The playthroughs with their Jesse, finished episodes and saves |
| `Player.Choices(playthrough, episode)` | The choices of a playthrough as Your Choices shows them |
| `Player.Branches(episode)` | The episode's branch table |
| `Player.Points(episode)` | The game points of the Skip tab |
| `Player.Start(t)` | Starts an episode: `episode`, `playthrough` or `new`, `save` or `point`, `choices`, `jesse` |

- `Player.Start` works only inside the function of a press or an action. A mod cannot start or leave an episode by
  itself. During play Lectern asks first, as the pause menu's Main Menu does.
- A start at a point plays in a new playthrough, as the Skip tab's does. The saves of the other playthroughs stay.
- No call deletes, renames or overwrites a save.
- A point is a place that the game's makers prepared. A start at any scene with a chosen set of earlier choices needs
  the choices set before the script runs. The flowchart's design decides on it.

## Limits and errors

- A mod has 20,000 steps in a frame of play, about 1.3 ms at the speed measured for the game's Lua. In the main menu, at
  its start and for `Player.Start` it has 1,000,000. A mod over its budget is stopped until mods are switched or Lectern
  starts again. Its replaced screens, camera, look and speed go back to ours.
- Errors show on the mod's page as those of the game's Lua do.
- Without a `player.lua` in an active mod there is no Lua state on the UI isolate and no cost in a frame.
- The mark for a session that ended early also covers the player scripts. `--mods=off` starts without them.
- A capture, a gate, a replay and a fast-forward run without the player scripts.

## Dart modules, the experiment

Dart 3.13.5, the version that we use, has dynamic modules: a compiler from Dart to bytecode (`dart2bytecode`, in our
SDK) and an interpreter in the VM. The flag `dart_dynamic_modules` is off by default. The SDK calls the feature
experimental and warns of changes and removal. The experiment answers these questions with numbers.

1. Does our patched engine build with the flag for Linux x64, and does the release build of Lectern still pass D1?
2. The size of the app and its frame times with the flag and no module, against the same build without it.
3. Does `mods/hdr` load as a module into the released app and draw the same frames?
4. The time of a call from the app into a module and back, and of a loop in a module, against compiled Dart.
5. Does a module of one build of Lectern load into the next one, and with which error if not?

A module has full access to the files and the network of the computer. A sandbox is not part of the feature. The
experiment uses an out folder and an engine of its own. Nothing of it goes into main without the owner's decision.

## Not in this design

- Shaders and new passes. They come with the Vibrant Visuals look.
- Network access.
- Changes to the setup, the updater and the conversion.
- Eased hand-overs between two chores of a character. They need the poses of both and belong to the design of Smooth
  transitions.

## Order of work

Each step ends with a landing.

1. **The script.** `player.lua`, its Lua state, the budget, the events, `Player.Get` and `Set`, the messages, errors on
   the page, the parts in `metadata.yml`.
2. **Input and timing.** Keys and pads, actions in Controls, `Press`, `Speed`, `Hold`, `Forward`.
3. **Menus and screens.** The menu entry, screens in the main menu, then the replaced screens from `subtitle` on.
   Screenshots of the menu entry go to the owner first.
4. **Saves and episodes.** The lists, then `Player.Start`.
5. **Camera and look.** Easing and offset, then the look.
6. **The guide and an example.** A mod with a key for the speed, a page in the main menu with the play time per episode
   and other subtitles.

The experiment with Dart modules runs beside these steps. The API number stays 1 when the first release of mods carries
the player scripts and is 2 when a release without them came before.

## Checks

- D1, the corpus and the frame times stay the same without mods.
- A route recorded with the example mod, with presses, a changed speed and messages, replays to the same events without
  the mod.
- A mod that never ends in `player.lua`, in `frame` and in `key` is stopped each time. The menu and the game go on.
- With an offset and with easing, a click in the world of S1 and S2 picks the same thing as without the mod.
- Easing over each cut of one episode of either season gives no frame inside a wall for the chosen `distance`. Frames
  are checked by eye.
- Each replaced screen with a mistake falls back to ours during a choice with a timer. The choice can still be made.
- `Player.Start` leaves every existing save as it was, compared by its bytes.
- Frame times on the RTX 4060 Ti at 4K with the example on stay within the budgets of [perf](../../areas/perf.md).
- The example runs on Linux, Windows and macOS.
