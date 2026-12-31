# Making a mod for Lectern

A mod is a folder, or a zip of it. It can run Lua beside the game's own scripts, add screens and replace textures. It
needs no build and no tools other than a text editor. A mod runs on Windows, Linux and macOS alike.

A mod can also be [a program of its own](#a-mod-that-is-a-program), written in Dart. It can do more and needs a build.
The player gets a warning before it runs. Prefer Lua where it is enough.

[mods/dialog_log](../mods/dialog_log) comes with Lectern and is a complete mod in six short files. Its `init.lua` sends
the lines of dialog and the player's choices, its `player.lua` keeps them and its screen shows them at a key and from the
pause menu. [mods/flowchart](../mods/flowchart) is a larger one, with a chart that the player moves and zooms.
[mods/examples/play_time](../mods/examples/play_time) changes Lectern itself. It has a page in the main menu, a key for
the speed and larger subtitles. [mods/examples/large_prompts](../mods/examples/large_prompts) has the prompts and the
subtitles in another form. Copy one of them as a start.

## A first mod

1. Make a folder `hello` with two files.

   `metadata.yml`:

   ```yaml
   title: Hello
   version: "1.0"
   api: 1
   dependencies: [s1, s2]
   ```

   `init.lua`:

   ```lua
   local PrismUI, Mod = ...

   Mod.Log("hello from " .. Mod.Id)
   Mod.PauseEntry("Hello", "main")

   PrismUI.OnInput("main", function(item, action)
     if item == "again" then
       PrismUI.Set("main", "title", "text", "Hello again")
     end
   end)
   PrismUI.Set("main", "title", "text", "Hello")
   ```

2. Add `screens/main.rfwtxt`:

   ```
   import core;
   import lectern;

   widget root = Center(
     child: Panel(
       look: "window",
       padding: [48],
       child: Column(
         mainAxisSize: "min",
         children: [
           Text(text: data.title.text, style: "title"),
           SizedBox(height: 24),
           Button(
             label: "Again",
             autofocus: true,
             onPress: event "press" { item: "again" },
           ),
         ],
       ),
     ),
   );
   ```

3. In Lectern's main menu open Settings, Mods. Press Choose Folder at Add a Mod and pick the folder. A zip works too.
4. Start an episode and open the pause menu. Hello is in its list.

## The folder

| Path | Content |
|---|---|
| `metadata.yml` | The mod's description. Required |
| `init.lua` | Runs once the game's scripts are loaded |
| `scripts/<Name>.lua` | Runs after the game's script of that name |
| `player.lua` | Runs beside the game, from the start of Lectern to its end |
| `screens/<screen>.rfwtxt` | A screen |
| `pictures/<name>.png` | Images for the screens |
| `textures/<name>.png` | Replaces the game's texture of that name |
| `options.yml` | The mod's rows on the Mods page |
| `chores.yml` | Changes to the game's scenes, see [Chores](#chores) |
| `borrow.yml` | Sounds and lines of another episode, see [Borrow](#borrow) |
| `restore.yml` | Shots and clips that the converted game lacks, see [Restore](#restore) |
| `mouths.yml` | Lip sync for voice lines that have none, see [Mouths](#mouths) |
| `s1/`, `s2/`, `ep101/` … | The same files for one season or one episode, used before the mod's own |

The folder's name is the mod's id. It has lower-case letters, digits and `_`. Other `.lua`, `.json`, `.txt` and `.md`
files can have any place in the folder. Files of any other kind are refused.

| Key of `metadata.yml` | Value |
|---|---|
| `title` | The name on the Mods page. Required |
| `api` | 1. Required |
| `dependencies` | The seasons or episodes that the mod is for: `s1`, `s2`, `ep101` … Required |
| `version`, `author`, `description`, `url` | Texts for the page |
| `player` | The parts of Lectern that `player.lua` uses, a list of `camera`, `input`, `menus` and `saves` |

## Lua

The game runs Lua 5.2 with 32-bit numbers. Its own functions and tables are there under their names. Every Lua file of
a mod gets two values: `local PrismUI, Mod = ...`.

- All files of a mod share their globals. Other mods and the game do not see them. To change a function of the game,
  write to `_G`:

  ```lua
  local onCreate = Subtitle_OnCreate
  _G.Subtitle_OnCreate = function(id, ...)
    Mod.Log(SubtitleGetText(id))
    return onCreate(id, ...)
  end
  ```

- Always call the function that you replace. Other mods may have replaced it too.
- Your function runs in a thread of the game. An error in it before the call of the game's function ends that thread, and
  a scene may never start. Run what you add through `pcall`. The game's `error` raises nothing, `assert` does.
- `LogicGet` has no values yet as the function of a scene in Season One starts. They are there after its `Game_NewScene`.
- The game loads some scripts at its start, `Subtitle.lua` among them. The mod's files for them run before `init.lua`.
  Put shared code into a file of its own and load it with `Mod.Require`.
- The game starts a new Lua state when it opens another part of an episode. The mod's files then run again and its
  variables start anew. Keep a value with `Mod.Set` when the next part needs it.
- `io` and `os` have no files and no programs. `Mod.Log` writes into the log with the mod's id.

| Call | Result |
|---|---|
| `Mod.Id`, `Mod.Version`, `Mod.Api` | The mod's id and version, and the API number of this Lectern |
| `Mod.Log(text)` | Writes a line into the run's log |
| `Mod.Option(id)` | The value of an option. It can change in play |
| `Mod.Require(path)` | The value that the mod's Lua file at `path` returns. The file runs once |
| `Mod.Read(path)` | The text of one of the mod's files, or nil |
| `Mod.Json(text)` | The table of a JSON text |
| `Mod.Branches()` | The episode's scenes and choices as a table, or nil |
| `Mod.Episode()` | A table with the `id` of the episode, such as `ep201`, its `season`, its `number` and its `title` |
| `Mod.EveryTick(fn)` | Calls `fn` on every tick of the game |
| `Mod.Lines(dialog)` | A list of the lines in the scene that a running dialog plays, also of those that come later in it |
| `Mod.QuietLine(id)` | Takes the voice, the subtitle and the moves of the mouth from a line. `id` is the number that `Mod.Lines` and `Subtitle_OnCreate` of the game give |
| `Mod.On(event, fn)` | Calls `fn(c)` at each `choice` and each `note` of the game, see [below](#choices-and-notes) |
| `Mod.Set(key, value)`, `Mod.Get(key)` | A value that stays until the episode closes, 1 MB for all of a mod. nil removes it |
| `Mod.PauseEntry(label, screen)` | Adds a button to the pause menu that opens the mod's screen |
| `Mod.Send(name, value)` | Sends a message to the mod's `player.lua` |
| `Mod.OnMessage(fn)` | Calls `fn(name, value)` for each message of the mod's `player.lua` |

| Call | Result |
|---|---|
| `PrismUI.Open(screen)`, `PrismUI.Close(screen)` | Shows or hides a screen of the mod |
| `PrismUI.IsOpen(screen)` | True while the screen shows |
| `PrismUI.Set(screen, item, key, value)` | Gives a screen a text, a number or a bool. nil removes it |
| `PrismUI.Get(screen, item, key)` | The value |
| `PrismUI.OnInput(screen, fn)` | Calls `fn(item, action, value)` for each event of the screen |

A screen that the pause menu opens gets the action `open` and later `close`, both with an empty item.

### Choices and notes

The event `choice` comes when the player picks an option of a dialog or the time runs out. The event `note` comes when
the game answers a choice with a note such as "Petra will remember that.", often some seconds later. `Mod.On` and
`Player.On` give both the same table:

| Field | Value |
|---|---|
| `dialog`, `node` | The dialog's name and the id of its choices node in 16 hex digits, as in the table of `Mod.Branches` |
| `options` | A list with the `number` and the `text` of each option that the game showed |
| `option` | The number of the option taken |
| `note` | The text of the note in the event `note`, else nil |

```lua
local PrismUI, Mod = ...

Mod.On("choice", function(c)
  for _, o in ipairs(c.options) do
    if o.number == c.option then
      Mod.Log("the player took: " .. o.text)
    end
  end
end)
Mod.On("note", function(c) Mod.Log(c.note) end)
```

- The numbers are the places of the options in the node, from 1. A number is missing in the list when the game did not
  show that option.
- The option of a player who says nothing has the text `...`.
- The table of a `note` is that of the last choice. It has the `note` alone when there was no choice before.
- The player can hide the game's notes with the setting for the reticle's hint dots. The event comes all the same.

## The player script

`player.lua` runs in a Lua state of its own beside the game. It starts with Lectern, stays through the main menu and
every episode and ends with Lectern. A change on the Mods page starts it again. The game's functions and `PrismUI` are
not there. It gets one value:

```lua
local Player = ...

Player.On("session", function(s)
  local count = (Player.Get("count") or 0) + 1
  Player.Set("count", count)
  Player.Log("episode " .. s.episode .. ", start number " .. count)
end)
```

| Call | Result |
|---|---|
| `Player.Id`, `Player.Version`, `Player.Api`, `Player.Log`, `Player.Option`, `Player.Read`, `Player.Json`, `Player.Require` | As in `Mod`. The files are those of the mod's own folder, not of `s1/` or `ep101/` |
| `Player.On(event, fn)` | Calls `fn` at each event |
| `Player.Get(key)`, `Player.Set(key, value)` | A value that stays when Lectern ends, 1 MB for all of a mod. nil removes it |
| `Player.Send(name, value)` | Sends a message to the mod's Lua in the game. False when no episode with the mod runs |
| `Player.Session()` | `episode`, `scene`, `playthrough` and `time` of the running episode, or nil |

| Event | Values | Time |
|---|---|---|
| `menu` | | The main menu shows |
| `session` | The table of `Player.Session` | An episode opened |
| `sessionEnd` | | The episode closed |
| `scene` | The scene's file | The game shows another scene |
| `cut` | The camera's name | The game changes to another camera |
| `pause`, `resume` | | The pause menu opens or closes |
| `saved` | | The game wrote a save |
| `copied` | A table with `episode`, the playthrough `from`, the new one `to` and the number `save` | `Player.Start` with `copy` made a copy. Its session opens next |
| `episodeEnd` | The next episode, such as `ep202` | The game goes on to the next episode |
| `choice`, `note` | A table, see [Choices and notes](#choices-and-notes) | The player took an option, or the game shows its note about one |
| `frame` | The seconds since the last one | Each frame while the game runs |
| `message` | The name and the value | The mod's Lua in the game sent a message |

These calls and events need `player: [input]` in `metadata.yml`:

| Call | Result |
|---|---|
| `Player.Action(id, label, key, button)` | Adds an action to Settings, Controls, where the player can change its key and its button. `key` and `button` are the ones it starts with and can be nil. One that another action has stays empty. A label has up to 24 characters and a mod up to 16 actions |
| `Player.Press(input, seconds)` | Presses an input for the game, 0.1 seconds without a number. False while the game takes no input |
| `Player.Speed(factor)` | Sets the game's speed, 0.1 to 8, and returns it. Without a number it only returns it |
| `Player.Hold(on)` | Stops the game's clock or starts it again. Returns whether it stands. `frame` does not come meanwhile |
| `Player.Forward(target)` | Runs the game without drawing to the next `choice` or the next `scene` |

| Event | Values | Time |
|---|---|---|
| `key` | The key and true, or false as it is let go | A key during play. A function that returns true takes the press |
| `pad` | The button and true or false | The same for the buttons of a controller |
| `action`, `actionEnd` | The action's id | The player presses an action's input or lets it go |
| `forward` | `choice`, `control`, `scene`, `end`, `stalled` or `limit` | A `Player.Forward` ended |

```lua
local Player = ...

Player.Action("fast", "Double Speed", "h", "pad view")
Player.On("action", function(id) if id == "fast" then Player.Speed(2) end end)
Player.On("actionEnd", function(id) if id == "fast" then Player.Speed(1) end end)
```

- A key that types a character has it as its name, such as `h`, `1` or `;`. The others are `space`, `enter`, `escape`,
  `tab`, `backspace`, `delete`, `insert`, `home`, `end`, `pageup`, `pagedown`, `up`, `down`, `left`, `right`, `shift`,
  `ctrl`, `alt`, `right shift`, `right ctrl`, `right alt` and `f1` to `f12`.
- The mouse has `mouse left`, `mouse right` and `mouse middle`, for `Player.Press` alone.
- A controller has `pad a`, `pad b`, `pad x`, `pad y`, `pad lb`, `pad rb`, `pad lt`, `pad rt`, `pad ls`, `pad rs`,
  `pad view`, `pad menu`, `pad up`, `pad down`, `pad left` and `pad right`, by their places on an Xbox controller. A
  pressed `pad` input switches the game to its controller prompts.
- `key` and `pad` give the inputs that the player pressed. `Player.Press` takes the game's own ones, whatever the
  player bound to them: `space` always pauses.
- The key and the button of the pause menu cannot be taken.
- `Player.Forward` always stops at a choice and as soon as the player can walk or fight. Lectern answers quick time
  events on the way.
- The speed is 1 again in each episode. The sound plays at its own speed.

A value that is sent or kept is a number, a text, a bool or a table of them. A table is a list from 1 or has texts as
its keys. A message can have 64 KB. The game makes its Lua state more than once as an episode opens, thus a message
from `init.lua` can come several times.

### Screens of the player script

These calls need `player: [menus]` in `metadata.yml`. `screen` is a file `screens/<screen>.rfwtxt` of the mod's own
folder.

| Call | Result |
|---|---|
| `Player.MenuEntry(label, screen)` | Adds a row to the main menu, below Your Choices, that opens the screen. A label has up to 24 characters and a mod up to 2 rows. The rows of several mods share the page Mod Pages |
| `Player.PauseEntry(label, screen)` | The same for the pause menu of an episode that the mod is for. The screen takes the place of the menu's list until the player goes back or `Player.Close` |
| `Player.Pause(screen)` | Opens the pause menu at the mod's row with the screen. The game goes on once the screen closes. False while the game cannot pause |
| `Player.Open(screen)`, `Player.Close(screen)`, `Player.IsOpen(screen)` | Shows or hides a screen, in the main menu as a page and in play over the game |
| `Player.SetItem(screen, item, key, value)`, `Player.GetItem(screen, item, key)` | The values of a screen, as `PrismUI.Set` and `PrismUI.Get` |
| `Player.OnInput(screen, fn)` | Calls `fn(item, action, value)` for each event of the screen, `open` and `close` among them |
| `Player.Replace(name, screen)` | Draws the screen in the place of one of Lectern's. nil gives the place back |

A screen keeps its values while it is closed. They do not mix with those that `PrismUI.Set` gave to a screen of the
same file.

`Player.Replace` takes these names. Lectern sets the values itself on each frame, and the screen shows only while the
game would show ours. `x` and `y` are a place in the view, from 0 to 1 from the top left, and `fade` is an opacity.

| Name | Values | Events |
|---|---|---|
| `subtitle` | `line`: the `text` as far as it is written, the `whole` line and its `color` | |
| `dialog` | The list `choices`: `number`, `text`, `selected`, `fade` from 0 to 1 and with a controller its `button`, `a`, `b`, `x` or `y`. `timer`: the share of the time that is `left`, from 1 to 0, only while a timer runs | `choose` with the item of a choice, such as `choices#2` |
| `notification` | `note`: the `text`, the `fade` and the `kind`, which is `choice`, `tutorial`, `branch`, `codex`, `relationship`, `move` or empty. A `move` has no text | |
| `hud` | `health`: the `hearts` that are left, in halves, and the `most` that there can be | |
| `prompt` | The list `prompts`: the `kind`, which is `press`, `hold`, `mash` or `direction`, its `x`, `y` and `fade`, and the `input` to use, by the names of `Player.Press`. An arrow has a `direction` instead, `up`, `down`, `left` or `right`, and `done` once the player took it. `ready` is false for a prompt whose moment is still to come, which some of Season One have. It has the share of the wait that is `left`, from 1 to 0 in eight steps, and a press before 0.3 seconds from its end fails. A `mash` has the share that is `filled` | |
| `reticle` | `cursor`: its `x` and `y`, `over` something to use and the one of a `fight`. `thing`: the `text` and the `fade` of what is under it. The list `verbs`: `number`, `text`, `selected`, `x`, `y`, `fade` and with a controller the `input` | |
| `popup` | `popup`: the `title`, which can be empty, the `text` and the `fade`. The list `buttons` from the top: `number`, `label` and `selected` | `press` with the item of a button, such as `buttons#1` |
| `death` | `death`: the `title`, only in Season One, the `text` below it, their `fade` and the opacity of the `black` over everything | |
| `inventory` | The list `things` from the top: `number`, `picture` for the widget `Picture`, `count`, `selected`, `fade` and the `name`, only of the thing whose name the game shows. `more`: `shown` is true when there is another page | `press` with the item of a thing or `more` |
| `crafting` | `recipe`: the `title` and the `fade`, while a recipe shows. The list `cells`: `number` from the upper left, and `picture`, empty for an empty place. The list `buttons`: `name`, which is `recipes`, `create`, `before`, `next`, `close` or `leave`, `label`, `selected`, `x`, `y` and `fade`. `hand`: the `x` and `y` of the cursor and the `count` of what it carries | `press` with the item of a button |
| `menu` | `menu`: the `title`. The list `entries`: `number` and `label` | `press` with the item of an entry, such as `entries#1` |

- Keys and a controller still work in the game's own way. They select and take a choice whatever the screen draws.
- Escape always closes the pause menu.
- A replacement that fails gives its place back to ours. One frame shows neither of them, and the next one has ours,
  until the episode starts again. The Mods
  page shows the reason.
- `dialog`, `prompt`, `popup`, `death` and `crafting` wait for the player. A replacement of these that draws nothing for
  0.3 seconds fails too. Draw something for each `kind` of prompt. The others may stay empty, to hide the hearts for
  example.
- Draw the verbs of the `reticle` and the buttons of `crafting` at their places. The player clicks there.
- The slots of the crafting table, what lies on them and the result are part of the 3D scene and stay.
- When two mods replace the same screen, the higher one in the order draws. The page of the other one says that.

[mods/examples/large_prompts](../mods/examples/large_prompts) puts larger subtitles and prompts in the place of ours.
Its `player.lua` has a line for each:

```lua
local Player = ...

Player.Replace("subtitle", "line")
Player.Replace("prompt", "prompts")
```

`screens/line.rfwtxt`:

```
import core;
import lectern;

widget root = Align(
  alignment: { x: 0.0, y: 0.88 },
  child: Panel(
    look: "plain",
    padding: [28.0, 16.0],
    child: Text(text: data.line.text, color: data.line.color, scale: 1.6, width: 1300.0, align: "center"),
  ),
);
```

`screens/prompts.rfwtxt`, with the button that the player has set and a bar while the player has to wait:

```
import core;
import lectern;

// A bar that is full at a share of 1.
widget bar = Panel(
  color: 0xFF303030,
  width: 220.0,
  height: 18.0,
  padding: [0.0],
  child: Align(
    alignment: { x: -1.0, y: 0.0 },
    child: FractionallySizedBox(
      widthFactor: args.share,
      child: Panel(color: args.color, height: 18.0, padding: [0.0]),
    ),
  ),
);

// The word and the button to use, or the way for an arrow.
widget what = switch args.p.kind {
  "press": Input(name: args.p.input, height: 110.0),
  "hold": Column(mainAxisSize: "min", children: [
    Text(text: "Hold"),
    Input(name: args.p.input, height: 110.0),
  ]),
  "mash": Column(mainAxisSize: "min", children: [
    Text(text: "Press again and again"),
    Input(name: args.p.input, height: 110.0),
    SizedBox(height: 14.0),
    bar(share: args.p.filled, color: 0xFF24C108),
  ]),
  "direction": Text(text: ["Move ", args.p.direction], style: "title"),
  default: Text(text: "Now"),
};

widget prompt = Panel(
  color: 0xD0101010,
  padding: [24.0, 20.0],
  child: Column(mainAxisSize: "min", children: [
    what(p: args.p),
    SizedBox(height: 14.0),
    switch args.p.ready {
      true: SizedBoxShrink(),
      default: Text(text: "Wait"),
    },
    switch args.p.ready {
      true: SizedBoxShrink(),
      default: bar(share: args.p.left, color: 0xFFFFCC00),
    },
  ]),
);

widget root = Stack(children: [
  ...for p in data.prompts:
    Place(x: p.x, y: p.y, child: prompt(p: p)),
]);
```

### Playthroughs and episodes

These calls and the event `library` need `player: [saves]` in `metadata.yml`. An episode has an id such as `ep201` and a
playthrough one such as `saveslot1.bundle`, as `Player.Session` gives them.

| Call | Result |
|---|---|
| `Player.Episodes()` | A list with the `id`, `season`, `number` and `title` of each episode. `ready` is false for one that cannot be played |
| `Player.Playthroughs(season)` | A list with the `id` and `season` of each playthrough, its `jesse`, `male` or `female`, the ids of the `finished` episodes and its `saves` |
| `Player.Choices(playthrough, episode)` | The choices that Your Choices shows. Each has its `option` and either the `choice` with the `percent` of players or the `note` that the game showed |
| `Player.Story(episode, playthrough)` | The choices that the story remembers, in no order. See below. Without a playthrough no choice has a `taken` |
| `Player.Ran(playthrough, episode, node)` | True when the dialog node ran in the playthrough's newest run of the episode |
| `Player.AskedBy(episode, node)` | The ids of the later episodes that ask whether the dialog node of the episode ran |
| `Player.Points(episode)` | The prepared places in an episode: `number`, `title` and `group` |
| `Player.Branches(episode)` | The episode's [branch table](formats/port/branches.md), or nil without one |
| `Player.Start(t)` | Starts an episode with the fields of the next table. False when it cannot |

| Event | Values | Time |
|---|---|---|
| `library` | | Lectern read a list again |

A save has its `id`, its `episode`, its `date`, the titles of the `mods` that ran as the game made it and the name of its
`picture`. The oldest is the first.

A choice of `Player.Story` has these fields:

| Field | Value |
|---|---|
| `id`, `dialog` | The id, a dialog and a node such as `env_beaconTown#5c9ebfc38ed24d26`, and the dialog alone |
| `speaker`, `color`, `question` | The last line before the choice with the voice and the colour of its speaker. The first two can be empty and the colour nil |
| `options` | The `text` of each option, the `note` that the game shows after it, or nil, as `readers` the dialogs of the episode that ask for it later and as `episodes` the ids of the later episodes that do, also of the next season. The text of a silence is empty |
| `taken` | The number of the option in the playthrough's newest run of the episode, or nil |
| `save`, `picture` | The number of the last save before the choice, for `copy` of `Player.Start`, and the name of its picture. Both can be nil |

The first call for an episode or a playthrough gives nil and starts to read it. The event `library` follows. The game
writes what a playthrough did as it saves.

The calls give nil until Lectern has read the lists, which it does each time the main menu shows. Use them in the event
`library`. During play they show the lists as the main menu read them.

| Field | Value |
|---|---|
| `episode` | The episode's id |
| `playthrough` | The playthrough that plays it from its beginning |
| `new` | true for a new playthrough |
| `save` | The id of a save to go on from, without `playthrough` and `new` |
| `copy` | The number of a save of `playthrough`. A copy of the playthrough as it was at that save goes on from it, and the playthrough stays as it is |
| `point` | The number of a point. It always plays in a new playthrough. Call `Player.Points` for the episode before, as Lectern reads the points then |
| `jesse` | `male` or `female` for a new playthrough |
| `choices` | The earlier choices from the second episode on: `own`, `random`, `a` or `b`. A playthrough takes its `own` ones and a new one `random` ones without it |
| `import` | A playthrough of the season before, whose choices a new first episode takes |

```lua
local Player = ...

Player.On("library", function()
  for i, e in ipairs(Player.Episodes() or {}) do
    Player.SetItem("episodes", "list#" .. i, "title", e.title)
  end
end)
Player.OnInput("episodes", function(item, action)
  local n = tonumber(item:match("^list#(%d+)$"))
  if n and action == "press" then
    Player.Start{episode = Player.Episodes()[n].id, new = true}
  end
end)
```

- `Player.Start` works only inside a function that a press of the player calls: `key`, `pad`, `action` or the event of a
  screen. A mod cannot start an episode by itself.
- During play Lectern asks the player first. A true result then means that the question shows.
- No call deletes or renames a save. A start from the beginning of an episode in a playthrough lets the game go on in
  that playthrough, as the main menu's does.
- A save that the game wrote again since the main menu showed cannot be started during play.

### Camera and look

These calls need `player: [camera]` in `metadata.yml`. They change the drawn frame alone. The game, its sounds and its
saves do not see them.

| Call | Result |
|---|---|
| `Player.Camera.Offset(t)` | Adds `right`, `up` and `forward` in the game's units and `yaw`, `pitch`, `roll` and `fov` in degrees to the camera. Without a table the camera is the game's own again |
| `Player.Camera.Ease(seconds, curve, distance, angle)` | Moves the camera from one place to the next at a cut, up to 10 seconds long. `curve` is `linear`, `smooth` or `out`. `distance` is the longest jump that it eases, 5 units without a value, and `angle` the largest turn, 180 degrees without a value. 0 seconds turn it off |
| `Player.Look.Set(option, value)` | Draws with another value of an option in Settings, Graphics, both by their English labels. nil gives the option back to the player |
| `Player.Look.Grade(t)` | The colours of the frame: `exposure` in stops, `contrast` and `saturation` with 1 as the frame's own and a `tint` such as `"#ffeecc"`. Without a table they are the frame's own again |
| `Player.Look.Fade(seconds, color)` | Fades the frame to the colour. Without a colour it fades back |

```lua
local Player = ...

Player.On("session", function()
  Player.Camera.Ease(0.6, "smooth")
  Player.Look.Set("Depth of Field", "High")
  Player.Look.Grade{saturation = 0.8, tint = "#fff4e0"}
end)
```

- The calls work while an episode runs. All of it goes back at the end of the session, thus the event `session` is the
  place for it.
- The cameras of two people who talk often stand 1 to 3 units apart and turn by about 130 degrees at a cut. An `angle`
  of 60 leaves those cuts out.
- The game poses only the characters that its own camera sees. One at the edge of a moved frame can stand still.
- Yaw turns to the right, pitch looks up and roll turns clockwise.
- The offset and the easing go back within 0.2 seconds while the person walks or fights and while a prompt shows in the
  world. A click would otherwise miss what is under it. Change the game's own camera from `init.lua` for another view
  during these times.
- The game's texts, menus and screens stay as they are. A fade does not cover them either.
- When two mods change the same thing, the higher one in the order decides.

## Options

`options.yml` is a list. The Mods page shows a row for each entry.

```yaml
- id: speakers
  label: Speakers
  description: Shows the speaker above each line.
  kind: toggle
  default: true
- id: corner
  label: Corner
  kind: choice
  values: [Left, Right]
  default: Left
- id: lines
  label: Lines
  kind: slider
  min: 10
  max: 100
  step: 10
  default: 40
```

## Screens

A screen is a text file in the format of Flutter's package [rfw](https://pub.dev/packages/rfw). It holds widgets and
no code. The player draws the widget `root`. Lengths count in a view of 1920 by 1080 at every window size.

`data.<item>.<key>` is a value that `PrismUI.Set` gave. The items `lines#1`, `lines#2` … are the list `data.lines`:

```
...for line in data.lines:
  Text(text: line.text),
```

An event is `onPress: event "press" { item: "again" }`. The Lua gets it as `fn("again", "press", value)`.

Each entry of a list also has the name of its item as `id`, for the events of its row:

```
...for c in data.choices:
  Button(label: c.text, onPress: event "choose" { item: c.id }),
```

A screen imports two libraries. `core` has the layout: `Align`, `AspectRatio`, `Center`, `Column`, `Expanded`,
`FittedBox`, `Flexible`, `FractionallySizedBox`, `GridView`, `IntrinsicHeight`, `IntrinsicWidth`, `ListView`,
`Padding`, `Positioned`, `Row`, `SingleChildScrollView`, `SizedBox`, `SizedBoxExpand`, `SizedBoxShrink`, `Spacer`,
`Stack` and `Wrap`. `lectern` has the game's look:

| Widget | Arguments |
|---|---|
| `Text` | `text`, `style` (`title`, `header`, `label`, `body`), `color`, `scale`, `align`, `width`, `maxLines`: a longer text ends in "…" |
| `Button` | `label` or `child`, `width`, `height`, `color`, `enabled`, `autofocus`, `onPress`, `onSelect` |
| `Panel` | `look` (`plain`, `stone`, `window`), `color`, `width`, `height`, `padding`, `child` |
| `ListRow` | `label`, `value`, `width`, `enabled`, `autofocus`, `onPress`, `onStep` with the value -1 or 1, `onSelect` |
| `Slider` | `label`, `value`, `min`, `max`, `step`, `text`, `width`, `enabled`, `autofocus`, `onChange`, `onSelect` |
| `Legend` | `entries`, each `{ label: "Back", input: "back" }`. The inputs are `press`, `back`, `sides`, `upDown` and `zoom` |
| `Picture` | `name`, `width`, `height`, `fit`, `color`, `opacity`, `nearest`. The `name` is a file of `pictures/`, a texture of the game's menus or the `picture` of a save |
| `PanZoom` | `width`, `height`, `x`, `y`, `scale`, `minScale`, `maxScale`, `children` |
| `Zoomed` | `from`, `to`, `child`, inside a `PanZoom`. The child shows while the scale is at least `from` and below `to` |
| `Line` | `x1`, `y1`, `x2`, `y2`, `width`, `color`, inside a `Stack` or a `PanZoom` |
| `Place` | `x`, `y` and `child`, inside a `Stack`: the middle of the child is at these shares of the stack, from 0 to 1 from the top left |
| `Input` | `name` and `height`: the picture of a key, a button of the mouse or one of the player's controller. The names are those of `Player.Press`, such as `q`, `mouse left` or `pad a` |
| `SettingSlider` | `value` from 0 to 1, `step`, `width`, `autofocus`, `onChange`, `onPress` for Enter: the slider of the settings without a row |
| `StoneButton` | `label`, `width`, `autofocus`, `onPress`: the button of Lectern's own pages |
| `BrightMask` | `name` of a texture of the game's menus, `left`, `top`, `right` and `bottom` of the part to use, as shares of its size, `mask` and `field`: the shape of the texture at the brightness `mask` over `field`. 1 is white and an HDR display shows more |

`ListView`, `GridView` and `SingleChildScrollView` scroll with the wheel, and with the up and down keys or a pad where
the screen has no button in that direction. They have these arguments beside those of rfw:

| Argument | Value |
|---|---|
| `fade` | The pixels over which the list fades at an end behind which it goes on |
| `show` | The number of the child to bring into view, the first is 1. The list goes there when the number changes. Not for `SingleChildScrollView` |
| `stops` | A list of numbers of children. Left goes to the nearest one above the middle of the view and right to the nearest one below it. Not for `SingleChildScrollView` |

A list with `reverse: true` has its first child at the bottom and starts there, as in a log:

```
ListView(
  reverse: true,
  fade: 40,
  stops: [...for c in data.choices: c.at],
  children: [...for line in data.lines: Text(text: line.text)],
)
```

A `color` is a number such as `0xB0000000`, with the opacity first, or a text such as `"#ffcc00"`.

The panel look `window` is light and its texts are dark. A button or another panel inside it is dark and has light
texts.

A screen from the pause menu takes the keys, a pad and the mouse. Escape and B close it. A screen that opens over the
running game takes only the mouse, on its own panels and buttons.

## Textures

Put a PNG with the name of the game's texture into `textures/`. It can be larger than the original, up to 4096 pixels
a side, with the same proportions. Upper and lower case count as the same.

Lectern compresses the textures for the graphics card in the main menu once the mod is on. The Mods page shows the
progress, and the game shows the textures once all are done. A large pack takes several minutes. The page also shows
the first texture that was left out and the reason. `mcsm mods prepare <folder>` does the same work and lists all of
them.

The menus and the texts of the game keep the size of the original, thus a larger texture there adds no detail. Our own
images, such as the art of Season One's episodes and the buttons of a pad, cannot be replaced.

In Season One a name that ends in `_000` is the baked light of a place, not a texture of its blocks. Leave those out of
a pack, or the walls and the ground change their brightness.

`mcsm mods textures <episode> <folder>` writes the textures of an episode as PNG files with their names. They belong to
the game's owners. Share only textures of your own in a pack.

## Chores

The game plays its scenes from files that it calls chores. A chore has clips for its characters, its props and its
camera, and tracks with keys. A track says for example how much a clip counts at each time, or where a character stands.
`chores.yml` changes such keys. Use it to put something right in a scene, such as a character who jumps to another place
for a moment.

[mods/fixes](../mods/fixes), the mod Original Game Fixes that comes with Lectern, is such a file. This record of it turns
the Nether train of Season One's first episode into the line of its elevator:

```yaml
- chore: env_theNetherTrainTile_cs_trackSwitch_1.chore
  clip: obj_trackPistonElevatorTheNetherTrainTile_lowersCarts.chore
  track: target
  reason: The place has the elevator's position without its turn, and the carts hang across the elevator.
  keys:
    - at: 1.55242
      was: {place: [-0.017, 12.322, 200.163], turn: [0, 0, 0, 0]}
      now: {turn: [0, -0.7071068, 0, 0.7071068]}
```

`mcsm mods chore <episode> <chore> <character>` prints the tracks of a character in a chore with their keys, in the words
of `chores.yml`. The log of a run lists each chore as the game plays it.

`chores.yml` is a list of changes. Each one changes one track or one sound:

| Key | Value |
|---|---|
| `chore` | The file of the chore |
| `clip` | The file of the clip or of the chore inside it that has the track, a voice line such as `367698203.lang` or the 16 digits of a sound. Without `chore` the change is one of the clip itself, in every chore that plays it |
| `agent` | The character or the prop. Without `clip` the track is one that the chore itself gives the agent. A chore needs one of `clip` and `agent` |
| `track` | The name of the track, see below. Required without `sound` |
| `name` | Another name for a track of a clip, only without `chore`. A clip whose `absoluteNode` gets another name no longer moves its agent |
| `keys` | The changes of the keys, see below. Required without `name` and `sound` |
| `lasting` | `true` for a new track whose property keeps its last value after the chore. Without it the property gets the value from before the chore back |
| `sound` | The 16 digits of a sound that plays in the place of the sound `clip`. The change then has no `track` and no `keys` |
| `option` | The `id` of a `toggle` in `options.yml`. The change applies while the player has it on, from the next session |
| `for` | The only season, episode or half of an episode that has this change, such as `ep106_male` for the episode with the male Jesse. Some chores have other times for the other Jesse |
| `reason` | A text for the readers of the file |

| Track | Meaning |
|---|---|
| `contribution` | How much the clip or the agent's own places count, from 0 to 1 |
| `Time` | The place in the clip, from 0 at its start to 1 at its end |
| `absoluteNode` | The agent's place in the scene |
| `target` | The place in the scene from which a clip moves its agent |
| `LangRes Volume` | The volume of a voice line. Its `contribution` also moves the lips and shows the subtitle |
| `"Runtime: Visible"` | Whether the agent shows. A name with a colon needs the quotes |
| Other names of the game | A property of the agent |

| Key in `keys` | Value |
|---|---|
| `at` | The time of the key in seconds, to 0.00005 seconds. Required |
| `was` | The value that the key has in the game. Required, except for a new key |
| `now` | The new value |
| `to` | The new time |
| `tangent` | The way to the next key: `stepped` holds the value, `linear`, `smooth` and `flat` go over to the next one |

A value is a number, `true` or `false`, a text or a place. A place has the position as `place` with three numbers and the
rotation as `turn` with the four numbers of a quaternion, x, y, z and w. One of the two can be left out and then stays as
it is. A change without `was` makes a new key and needs `now` and `tangent`. New keys alone also make a track: the
`absoluteNode` or a property of an agent that has none in the chore, or the `target` of a clip without one. A property's
value is a number, `true` or `false` then. The property `"Scene: Location Info"` takes what the agent hangs on, such as
`{on: Jesse, node: wrist_R}` for a prop in Jesse's right hand.
A new key in the track `Sound Event Emitter - Event Name` takes a sound as a text of 16 digits, in a chore that has the
track already.

- All keys of a change apply or none. A change whose chore, track or key has another form than the file says is left out
  with a line in the log. The scene then plays as the game has it.
- A key cannot pass the key before or after it.
- When two mods change the same key, the change of the higher one in the order applies.
- A mod that is turned off changes nothing in the next session.

## Borrow

An episode has the sounds and the voice lines of its own scenes. Some scenes ask for a sound that only another episode
has, and the game plays nothing there. `borrow.yml` gives an episode such things. It can also give an episode the
textures of another one in place of its own, such as a sharper copy of the same block. Put it into the mod's folder of
the episode that needs them, such as `ep106/borrow.yml`:

```yaml
- from: ep103
  bank: 103 Music
  events:
    - event:/Music/mus_darkSky5section
- from: ep105
  files:
    - json/landb/env_newworld_return_english.landb.json
    - audio/voice/367456773.mp3
- from: ep104
  textures: [skM1_announcer, tile_stoneGlowA]
```

| Key | Value |
|---|---|
| `from` | The other episode of the same season. Its half for the player's Jesse comes first. Required |
| `bank` | A folder in `audio/banks` of that episode |
| `events` | The sounds of the bank that the episode gets. The log of a run lists a missing one as `no event` with its name. Required with `bank` |
| `files` | Files of that episode in the game folder. The episode's own file of the same name stays. A mesh needs its textures in the list too, such as `textures/obj_shieldRadar.ktx2`, else it is black. A mesh of Season One shows only when the episode's own scenes have it or it is in this list |
| `textures` | Names of textures that take the place of the episode's own. A texture pack of the player comes before them. One that the episode does not have is left out |
| `lines` | The numbers of voice lines that take their text from the language files in `files`. The episode does not get these files then |
| `reason` | A text for the readers of the file |

The files of all the mod's folders that fit an episode count together. When the game folder lacks the other episode, the
record has no effect. `ResourceExists` tells a script whether a borrowed mesh or texture is there.

## Restore

The converted game leaves out a few files of the shipped game that the game itself does not use, such as a shot that it
cannot load. `restore.yml` gives an episode such files again. It has their names alone, and Lectern reads them from the
player's own copy of the game. Put it into the mod's folder of the episode, such as `ep107/restore.yml`:

```yaml
- files:
    - env_labMesaUnderground_cs_portalNetwork_16.chore
- skeleton: skM1_harper.skl
  files:
    - 367535372.anm
```

| Key | Value |
|---|---|
| `files` | The names of chores (`.chore`) or clips (`.anm`) in the game's archives. Required |
| `skeleton` | The skeleton that the clips move. Required for clips |
| `reason` | A text for the readers of the file |

Lectern converts the files once in the main menu. The episode's own file of the same name stays. When the player's copy
of the game is gone or lacks a file, the log has a line and the episode plays without it.

## Mouths

The game has no lip sync for some voice lines, and the speaker's mouth stays still. `mouths.yml` gives such a line the
shapes of the mouth and their times:

```yaml
- line: 367176410
  length: 1.933
  mouth: 0 EE, 0.20 U, 0.25 EE, 0.68 AA, 0.75 EE, 1.08 MM, 1.23 EE, 1.43 Default
```

| Key | Value |
|---|---|
| `line` | The number of the voice line, the name of its file in `audio/voice`. Required |
| `length` | The length of the voice in seconds. Required |
| `mouth` | The shapes with the seconds at which each one starts, up to the next one. Required |
| `reason` | A text for the readers of the file |

The shapes are `Default` (closed), `AA`, `EE`, `I`, `O`, `U`, `FV`, `LL`, `MM` and `SH`. Season Two also has `AH`, `NN`,
`SS` and `TH`. A line with lip sync of its own keeps it. The log of a run lists a line without any as `no lipsync` with
its number.

## A mod that is a program

A program is Dart code that Lectern compiles on the player's computer. It can add rows to the settings, draw over each
finished frame with a shader and use every library of Dart. Lectern cannot check or limit it. It can read, change and
delete the player's files as any other program can. Lectern says this before it adds the mod and starts nothing of it
until the player agrees. It asks again when the file changes.

[mods/examples/colour_strength](../mods/examples/colour_strength) is a complete one. It adds a slider for the strength
of the game's colours and draws the frames with a shader of 25 lines.

### From an empty folder

You need git, Dart in the version of your Lectern and the `mcsm` tool. This version of Lectern has Dart 3.13.5. `mcsm`
is part of Lectern:

| System | File |
|---|---|
| macOS | `Lectern.app/Contents/Helpers/bin/mcsm` |
| Linux | `tools/bin/mcsm` in Lectern's folder |
| Windows | `tools\bin\mcsm.exe` in Lectern's folder |

1. Make a folder `hello_program` with the file `metadata.yml`. `program` has the version of the interface and that of
   Dart:

   ```yaml
   title: Hello Program
   author: Your Name
   version: "1.0"
   api: 1
   dependencies: [s1, s2]
   program: {api: 1, dart: 3.13.5}
   ```

2. Add `program/pubspec.yaml`. The package `lectern_mod` is the interface of Lectern:

   ```yaml
   name: hello_program
   publish_to: none
   environment:
     sdk: ^3.13.0
   dependencies:
     lectern_mod:
       git:
         url: https://github.com/nk2IsHere/lectern.git
         path: packages/lectern_mod
   ```

3. Add `program/lib/main.dart`:

   ```dart
   import 'package:lectern_mod/lectern_mod.dart';

   void main(List<String> arguments, Object? start) =>
       runMod(start, player: Hello.new);

   final class Hello extends Player {
     static const _option = 'Hello Program - Presses';

     int get _presses => int.tryParse(options[_option] ?? '') ?? 0;

     @override
     List<SettingRow> settings(String tab) => [
       if (tab == 'gameplay')
         ButtonRow(
           'hello',
           'Hello',
           description: 'You pressed the button $_presses times.',
           action: 'Press',
           onPressed: () => options.set(_option, '${_presses + 1}'),
         ),
     ];
   }
   ```

4. Get the packages and build the program:

   ```
   cd hello_program/program
   dart pub get
   cd ../..
   mcsm mods build hello_program
   ```

   The build writes `hello_program/program.dill`. The same file runs on Windows, Linux and macOS.

5. In Lectern open Settings, Mods and press Choose Folder at Add a Mod. Read the warning and press I Trust It, Add It.
   Lectern compiles the program once, which takes a few seconds.
6. Settings, Gameplay now has the row Hello at its end.

Lectern copied the folder into its own. While you work on the mod, turn on Enable Developer Options in Settings,
Gameplay. Then open the mod's page in Settings, Mods and turn on My Own Work. Open Folder there shows Lectern's copy.
Build into it after each change:

```
mcsm mods build hello_program --to=<the folder that Open Folder shows>
```

Leave the settings and open them again, or press Reload Mods. Lectern takes the new program without another question. It
never does this for a mod without My Own Work.

### The files

| Path | Content |
|---|---|
| `program/` | The source. Lectern does not need it and leaves it out when it adds the mod |
| `program/lib/main.dart` | The start of the program. Its `main` calls `runMod` |
| `program/shaders/` | The shaders, in folders of your own. Start their names with the id of the mod |
| `program.dill` | The built program |
| `shaders/` | The built shaders |
| `THIRD_PARTY_NOTICES.txt` | The licences of the code of others in `program.dill`, written by the build |
| `LICENSE` | The licence of your mod, if you add one |

A mod that is a program can have all other files of this guide too, such as `init.lua` and `screens/`.

### The part Player

`runMod` gets the parts of the mod. The part `Player` works beside the game, in the main menu and during play. Extend it
and override what you need:

| Member | Purpose |
|---|---|
| `options[name]` | The value of an option of the player as a text, or null |
| `options.set(name, value)` | Sets an option. Start the names of your own ones with the title of your mod |
| `optionsChanged()` | Runs at the start and after each change of an option |
| `settings(tab)` | The rows for a tab, with `ChoiceRow`, `SliderRow` and `ButtonRow`. The tabs are `controls`, `audio`, `display`, `graphics` and `gameplay` |
| `drawsLast` | True for a mod that draws over the finished frames |
| `lastPass` | The shader for that, or null to show the frames as they are |
| `drawFrame(frame)` | The bytes of the shader's block for one frame |
| `display`, `displayChanged()` | The facts of the display |
| `openPage(name)`, `page(name)`, `pageInput(name, input)` | A page of the mod. Its widgets are in `screens/<name>.rfwtxt` |
| `screens`, `drawScreen(name, values, to)` | The screens over the game that the mod draws itself, see below |
| `replaces` | Which of them stand in for screens of Lectern, see below |
| `folders.data`, `folders.cache` | The folders for the mod's own files |

The comments in `lectern_mod` describe each member. There are two more parts. `Game` in `package:lectern_mod/game.dart`
works inside an episode and `Look` in `package:lectern_mod/look.dart` draws the 3D scenes. Both can still change, and
this guide does not describe them yet.

### Shaders

A shader is GLSL 4.60 for one pixel of the frame. `program/shaders/colour_strength/film.frag` of the example shows the
form. It has these parts:

- One uniform block with the values of the mod. `LastPass` has its name and `drawFrame` returns its bytes.
- `uniform texture2D source; // t0` and `uniform sampler s0;` are the finished frame. The comment `// t0` must stay.
- `layout(location = 0) out vec4` is the new colour.

The mod applies `frame.brightness`, the Brightness setting of the player, as the example does. `frame.displayValues` is
false for a frame with linear light, which the shader has to encode. Season Two has such frames when the `look` of
`LastPass` has `Render - Extended Range`, the option for a pass that shows more than white.

### A screen of your own drawing

A file in `screens/` has widgets. A program can also draw a screen over the game by itself: boxes, lines, arcs, ways of
lines, pictures and fonts of the game, the buttons that the player has set and notes that look like the game's own.
[mods/examples/play_clock](../mods/examples/play_clock) draws a small clock this way.

1. List the names of the screens in `screens`.
2. Open one in `init.lua` with `PrismUI.Open("clock")` and fill it with `PrismUI.Set("clock", "clock", "title",
   "Playing")`. It needs no file in `screens/`.
3. Draw it in `drawScreen`:

   ```dart
   @override
   List<String> get screens => const ['clock'];

   @override
   void drawScreen(String name, ScreenValues values, Drawing to) {
     to
       ..colour(0xB0202020)
       ..rect(to.width - 220, 40, to.width - 40, 100)
       ..colour(0xFFFFFFFF)
       ..text(values.text('clock', 'title') ?? '', to.width - 130, 70, ax: 0.5, ay: 0.5);
   }
   ```

Lectern calls `drawScreen` when a value changes, when the window gets another size and when the player takes a pad or
the mouse. A drawing that moves by itself calls `to.again()` in each frame, as the clock does.

- Places and lengths count in a view of 1080 lines. `to.width` is 1920 in a window of 16 to 9 and more in a wider one.
- A colour stays for everything after it. `shade(0xFFFFFF, 0.5)` takes the opacity as a share.
- `begin`, `moveTo`, `lineTo` and `close` make a way of lines, `fill` and `stroke` draw it. Make a way that stays the
  same once as a `Shape` and draw it with `shape`.
- `push` and `pop` keep the place, the turn and the size. Texts, buttons and notes cannot be in such a group.
- `button(InputDevice.pad, 0, x, y)` shows the button that the player has set for the A of the pad, in the style of his
  pad. `to.pad` is true while he uses one. `Drawing.label` gives the name of such an input inside a text.
- `picture` takes a texture of the game's menus by its name. List those of the first frame in `pictures`. `lacks` is
  true for one that the player's game does not have.

A drawing can also stand in for a screen of Lectern. `replaces` has the name from the table of `Player.Replace` and the
screen of the mod that draws it:

```dart
@override
List<String> get screens => const ['ask'];

@override
Map<String, String> get replaces => const {'prompt': 'ask'};

@override
void drawScreen(String name, ScreenValues values, Drawing to) {
  values.each('prompts', (p) {
    final x = values.number(p, 'x') * to.width, y = values.number(p, 'y') * 1080;
    to.text(values.text(p, 'input') ?? '', x, y, ax: 0.5, ay: 0.5, size: 3);
  });
}
```

- The values are those of the table, and the rules for a replacement that fails are the same.
- A drawing has no buttons. It can replace `subtitle`, `notification`, `hud`, `prompt`, `reticle` and `death`.
- Do not open such a screen with `PrismUI.Open`.

### Rules for a program

- A call of the mod must return soon. Lectern waits for it. A longer call than 50 ms ends the mod.
- Three calls in a row that throw end the mod too. The mod's row in Settings, Mods then shows Stopped and its page has
  the reason. Turn the mod off and on to start it again.
- `drawFrame` runs for each frame and `drawScreen` for many. Keep lists, texts and shapes and make no new objects in them.
- A crash in native code, such as from `dart:ffi`, ends Lectern. The next start asks the player about the mods and
  starts no program before the answer.
- `print` writes into the log of Lectern.
- After a change of `api` or of Dart in Lectern, the row shows Other version until you build the mod again.

### The licence of your mod

`lectern_mod` is under the MIT licence and Lectern under the GPL 3. A mod that uses only `lectern_mod` does not fall
under the GPL, thus you choose the licence of your mod. The example is under the MIT licence for everybody to start
from.

`program.dill` holds code of others: `lectern_mod`, parts of prismarine, the core libraries of Dart and Flutter and each
package that you use. Their licences allow that when their texts come with the mod. `mcsm mods build` looks up which
packages are in the program and writes their licences into `THIRD_PARTY_NOTICES.txt`. Share the mod with this file. You
have to add nothing to it for the packages of Dart. Three things are yours:

- The build warns about a package without a licence file. Ask its author before you share the mod.
- Read the licences of the packages that you add. One under the GPL puts the whole mod under it.
- Code that you copied into your own source is not in the list. Add its licence to your `LICENSE`.

## Limits

- A mod has 1,000,000 steps in each tick of the game. A step is a call of a Lua function or a turn of a loop. A mod
  that needs more is stopped until the episode starts again.
- `player.lua` has 20,000 steps in each frame of play and 1,000,000 at its start, in the main menu and as an episode
  opens or ends. It is then stopped until the mods change or Lectern starts again.
- A string can have 16 MB.
- Meshes, sounds, new animations and new episodes are not possible in API 1. Shaders need a mod that is a program.
- Lectern cannot undo what a mod writes into a save. Start the names of your own values with the mod's id.

## Finding mistakes

- Turn on Enable Developer Options in Settings, Gameplay. The developer page then has Reload Mods under Saves. It reads
  the files of the mods again and continues from the last checkpoint. The files are in the folder that Open Folder on
  the mod's page shows.
- `mcsm mods check <folder or zip>` runs every check that Lectern runs as it adds a mod.
- Reload Mods also starts `player.lua` again.
- The mod's page in Settings, Mods shows the first error of the last session with its file and line. Copy Error copies
  it.

| Message | Cause |
|---|---|
| `attempt to call global 'X' (a nil value)` | The game has no function `X` yet. Write a file `scripts/<Name>.lua` for the script that makes it |
| The change of a function has no effect | The function was written without `_G.` |
| `belongs to no script of the game` | A file in `scripts/` has the name of the script that it changes. Put other files outside `scripts/` |
| `ran more than 1000000 steps at once and is stopped` | A loop does not end, or a tick does too much. In `player.lua` the number is 20000 during play |
