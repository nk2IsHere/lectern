# Making a mod for Lectern

A mod is a folder, or a zip of it. It can run Lua beside the game's own scripts, add screens and replace textures. It
needs no build and no tools other than a text editor. A mod runs on Windows, Linux and macOS alike.

[mods/examples/dialog_log](../mods/examples/dialog_log) is a complete mod in six short files. It keeps the last lines
of dialog and shows them from the pause menu. Copy it as a start.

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
| `screens/<screen>.rfwtxt` | A screen |
| `pictures/<name>.png` | Pictures for the screens |
| `textures/<name>.png` | Replaces the game's texture of that name |
| `options.yml` | The mod's rows on the Mods page |
| `s1/`, `s2/`, `ep101/` … | The same files for one season or one episode, used before the mod's own |

The folder's name is the mod's id. It has lower-case letters, digits and `_`. Other `.lua`, `.json`, `.txt` and `.md`
files can have any place in the folder. Files of any other kind are refused.

| Key of `metadata.yml` | Value |
|---|---|
| `title` | The name on the Mods page. Required |
| `api` | 1. Required |
| `dependencies` | The seasons or episodes that the mod is for: `s1`, `s2`, `ep101` … Required |
| `version`, `author`, `description`, `url` | Texts for the page |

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
- The game loads some scripts at its start, `Subtitle.lua` among them. The mod's files for them run before `init.lua`.
  Put shared code into a file of its own and load it with `Mod.Require`.
- The game starts a new Lua state when it opens another part of an episode. The mod's files then run again and its
  variables start anew.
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
| `Mod.EveryTick(fn)` | Calls `fn` on every tick of the game |
| `Mod.PauseEntry(label, screen)` | Adds a button to the pause menu that opens the mod's screen |

| Call | Result |
|---|---|
| `PrismUI.Open(screen)`, `PrismUI.Close(screen)` | Shows or hides a screen of the mod |
| `PrismUI.IsOpen(screen)` | True while the screen shows |
| `PrismUI.Set(screen, item, key, value)` | Gives a screen a text, a number or a bool. nil removes it |
| `PrismUI.Get(screen, item, key)` | The value |
| `PrismUI.OnInput(screen, fn)` | Calls `fn(item, action, value)` for each event of the screen |

A screen that the pause menu opens gets the action `open` and later `close`, both with an empty item.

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

A screen imports two libraries. `core` has the layout: `Align`, `AspectRatio`, `Center`, `Column`, `Expanded`,
`FittedBox`, `Flexible`, `FractionallySizedBox`, `GridView`, `IntrinsicHeight`, `IntrinsicWidth`, `ListView`,
`Padding`, `Positioned`, `Row`, `SingleChildScrollView`, `SizedBox`, `SizedBoxExpand`, `SizedBoxShrink`, `Spacer`,
`Stack` and `Wrap`. `lectern` has the game's look:

| Widget | Arguments |
|---|---|
| `Text` | `text`, `style` (`title`, `header`, `label`, `body`), `color`, `scale`, `align`, `width`, `maxLines` |
| `Button` | `label` or `child`, `width`, `height`, `color`, `enabled`, `autofocus`, `onPress`, `onSelect` |
| `Panel` | `look` (`plain`, `stone`, `window`), `color`, `width`, `height`, `padding`, `child` |
| `ListRow` | `label`, `value`, `width`, `enabled`, `autofocus`, `onPress`, `onStep` with the value -1 or 1, `onSelect` |
| `Slider` | `label`, `value`, `min`, `max`, `step`, `text`, `width`, `enabled`, `autofocus`, `onChange`, `onSelect` |
| `Legend` | `entries`, each `{ label: "Back", input: "back" }`. The inputs are `press`, `back`, `sides`, `upDown` and `zoom` |
| `Picture` | `name`, `width`, `height`, `fit`, `color`, `opacity`, `nearest` |
| `PanZoom` | `width`, `height`, `x`, `y`, `scale`, `minScale`, `maxScale`, `children` |
| `Line` | `x1`, `y1`, `x2`, `y2`, `width`, `color`, inside a `Stack` or a `PanZoom` |

The panel look `window` is light and its texts are dark. A button or another panel inside it is dark and has light
texts.

A screen from the pause menu takes the keys, a pad and the mouse. Escape and B close it. A screen that opens over the
running game takes only the mouse, on its own panels and buttons.

## Textures

Put a PNG with the name of the game's texture into `textures/`. It can be larger than the original, up to 4096 pixels
a side, with the same proportions. Upper and lower case count as the same.

Lectern compresses the pictures for the graphics card in the main menu once the mod is on. The Mods page shows the
progress, and the game shows the pictures once all are done. A large pack takes several minutes. The page also shows
the first picture that was left out and the reason. `mcsm mods prepare <folder>` does the same work and lists all of
them.

The menus and the texts of the game keep the size of the original, thus a larger picture there adds no detail. Our own
pictures, such as the art of Season One's episodes and the buttons of a pad, cannot be replaced.

In Season One a name that ends in `_000` is the baked light of a place, not a picture of its blocks. Leave those out of
a pack, or the walls and the ground change their brightness.

`mcsm mods textures <episode> <folder>` writes the textures of an episode as PNG files with their names. They belong to
the game's owners. Share only pictures of your own in a pack.

## Limits

- A mod has 1,000,000 steps in each tick of the game. A step is a call of a Lua function or a turn of a loop. A mod
  that needs more is stopped until the episode starts again.
- A string can have 16 MB.
- Meshes, sounds, animations, shaders and new episodes are not possible in API 1.
- Lectern cannot undo what a mod writes into a save. Start the names of your own values with the mod's id.

## Finding mistakes

- Turn on Enable Developer Options in Settings, Gameplay. The developer page then has Reload Mods under Saves. It reads
  the files of the mods again and continues from the last checkpoint. The files are in the folder that Open Folder on
  the mod's page shows.
- `mcsm mods check <folder or zip>` runs every check that Lectern runs as it adds a mod.
- The mod's page in Settings, Mods shows the first error of the last session with its file and line. Copy Error copies
  it.

| Message | Cause |
|---|---|
| `attempt to call global 'X' (a nil value)` | The game has no function `X` yet. Write a file `scripts/<Name>.lua` for the script that makes it |
| The change of a function has no effect | The function was written without `_G.` |
| `belongs to no script of the game` | A file in `scripts/` has the name of the script that it changes. Put other files outside `scripts/` |
| `ran more than 1000000 steps at once and is stopped` | A loop does not end, or a tick does too much |
