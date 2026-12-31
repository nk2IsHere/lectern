# The game's interface as a program

Status: steps 1, 2, 4 and 5 are done (2026-12-31), step 3 for the part `Player`. Step 6 is open. It is step 7 of the
[design of compiled mods](2026-12-30-compiled-mods-design.md) for `mods/ui`, counted at 2f0a8c8a6 of the branch
`mods-page`.

## Result

- The recommendation is to leave `mods/ui` in Lectern. More of its screens become open to mods, and a mod that is a
  program gets a drawing of its own on the screen.
- The owner chose this way, C below, on 2026-12-31: the interface "grew into an essential system".
- Speed does not decide it. Our screens draw 2 to 11 shapes in a frame, the screen of a busy fight about 140.
- The move would need most of the work of all the ways and give a player nothing to see. An author would get code to
  read, while the wish of an author is another subtitle or another prompt.
- One part has to leave in any case, the screen of a fight. Free Combat cannot be a file of its own without it. It needs
  the drawing of the second point and nothing else of `mods/ui`.

## What there is

| Part | Size | Where it runs | What it does |
|---|---|---|---|
| Lua modules in `mods/ui` | 1,247 lines | The game's Lua | Load the shipped modules and send what they show |
| `mcsm_ui_mod` | 3,603 lines | Simulation | The model of the screens, filled from the game's hidden interface scenes |
| Of that, the host of all Lua mods | 1,672 lines | Simulation | `PrismUI`, the scripts and events of the player's mods |
| `mcsm_ui_mod_screens` | 6,156 lines, tests 2,184 | Window | 24 names of screens, drawn with Flutter |
| `mcsm_ui` | 14,535 lines | Window | The kit: texts, buttons, glyphs, settings, menus |
| Fight's screen of Free Combat | 1,097 lines | Window | The aim, the signs and the outline of a block |

A mod can already do three things without a program:

- replace five screens by a file in rfw's format: `subtitle`, `dialog`, `notification`, `hud` and the pause menu's list,
- add screens of its own to play, to the main menu and to the pause menu,
- replace the textures.

A program has pages in the same format in the settings (`openPage`).

## The ties

| Tie | Count | Form in a program |
|---|---|---|
| Values of the model that change | 1 in the middle, 18 and 23 in 99 of 100 frames, most 246 and 327 | Facts. Small |
| Bytes of these changes | 8 in the middle, 152 and 188 in 99 of 100, most 3,035 | Facts. Small |
| Shapes that a screen draws | 2 to 11, table below | Orders. Small |
| Types of the kit that the screens use | 37 | A second kit in the program, or the drawing of a finished text as one order |
| Meshes of the game's interface scenes with their textures | Prompts, struggle, panic meter, menus | Read again in the program, or an order "this mesh with this matrix" |
| Pictures that Lectern makes, the glyphs of the keys that the player bound | Prompts | An order to make one |
| Pointer: the hit places of the choices and buttons | 3 maps | Facts and requests |
| Files of `mcsm_ui_mod` that use the session of the game | 14 of 17 | The part `Game`, with the properties of about 180 hidden agents |
| Packages of Lectern that use `mcsm_ui_mod` | The player in 9 files, `mcsm_game` in its tests and tools | Has to stay for these, since it is the host of the Lua mods |

The counts come from the first 291 s of Ep101 and the first 500 s of Ep202, played without a window by the tool that
plays an episode. 6,284 and 10,078 frames had a change. The subtitle makes most of them, one value for each new letter.

| Screen | Shapes in the middle | Most |
|---|---|---|
| Subtitle | 2 | 2 |
| Choices | 2 in Ep101, 8 in Ep202 | 10 |
| Notification | 11 | 11 |
| Panic meter | 6 | 7 |
| Title cards | 4 | 4 |
| Death | 3 | 3 |
| Pan, view through a gap | 2 | 2 |
| Prompts | 0 | 2 |
| Fight, quiet | 6 | |
| Fight with every sign at once | | 138 |

Since 1 December 52 changes went into the code of our screens. 33 of them touched no code outside `mods/ui`. The other
19 needed the kit, the app or the game too and would have needed a new Lectern in any form.

## What others would want to change

There are no players with mods yet, thus this is an assumption from mods for other games.

| Wish | Today | Missing |
|---|---|---|
| Another look, place or size of subtitles, choices, notes, hearts | A file and one line of Lua | A program cannot do it, only Lua |
| Larger or calmer prompts, for people who cannot press fast | No | The facts of the prompts as a replaceable screen |
| Another cursor for the dots, or none | No | The facts of the reticle |
| Another inventory or crafting page | No | Their facts. The clicks go to the game's hidden buttons |
| Signs of a mod itself, such as a map, a compass or a combat screen | Widgets of rfw, which have no free shapes | A drawing |
| Another main menu, setup or settings | No | Stays closed. A mistake there locks a player out of Lectern |

## Three ways

### A. All screens in the program, which sends a list of shapes

The program lays out and draws, Lectern paints a list of images, texts, rectangles, paths and meshes.

- **Work.** The 6,156 lines of screens are written again without Flutter, with their 2,184 lines of tests. The program
  needs the measuring of texts, the reader of the meshes and the drawing of the glyphs. `prismarine_ui` has the first.
  The other two are in our Flutter code. `mcsm_ui_mod` splits into the host of the Lua mods, which stays, and the
  binding to the scenes, which would use the part `Game`. The kit stays too, since the menus and the settings use it.
- **Speed.** No problem. A step costs 2 µs in the design's table, and the list has less than 1 KB outside of a fight.
- **Looks.** Can be the same to the pixel. Every screen has to be compared with its frames again.
- **Player.** Sees no difference. A repair of a screen can come without a new Lectern, in about two of three cases.
- **Author.** Can change everything, by a copy of our whole program. Two mods with a copy each cannot be on together,
  and a copy does not get our repairs.

### B. Files in rfw's format, with the logic in the program

- **Work.** Subtitles, choices, notes, popups and hearts fit. The prompts, the struggle, the panic meter, the title
  cards and the mirrored menus draw the game's meshes through the scene's camera. Each would become a new widget, which
  is our painter of today in Lectern.
- **Speed.** Measured in Flutter's test mode on the Mac at a load of 8 to 10: a changed frame of the subtitle takes 0.30
  ms in our widgets and 0.30 ms in rfw's, the choices 0.34 and 0.60 ms. Machine code is several times faster in both.
- **Looks.** The simple screens come close and not equal. The kerned bitmap texts, the fades and the places of the
  choices need care for each one.
- **Player.** Sees small differences and gets nothing for them.
- **Author.** Gets short files to copy, the best form of the three for a look.

### C. The screens stay, more of them can be replaced and a program can draw

- **Work.** The facts of a screen are 30 to 50 lines, as those of the four screens of today. Six names are missing, see
  below. The drawing is one painter with its reader and writer. The fight's screen keeps its rules and calls the drawing
  in the place of Flutter's canvas, in 24 places.
- **Speed.** Nothing changes for our screens. The busy fight sends about 140 shapes, about 5 KB.
- **Looks.** Our screens stay as they are to the bit.
- **Player.** Gets mods with other prompts and signs, and Free Combat as one file with its screen.
- **Author.** Changes one screen without the others. A file for a look, a program for free shapes. Two mods that replace
  different screens work together.

| | A | B | C |
|---|---|---|---|
| Code written again | 6,156 lines and their tests | About a quarter of it, and new widgets | None but the fight's 24 places |
| New code | Painter, text, meshes, glyphs, binding | Widgets for the meshes | Painter, six sets of facts |
| Looks | Same after a new check of all | Slightly different | The same |
| Our repairs without a new Lectern | Two of three | Some | No |
| Mods that change one screen | Hard | Good | Good |
| Free shapes | Yes | No | Yes |

## Recommendation

C. It gives an author all that A gives for a mod of its own and leaves out the one thing that costs most, our own
screens in a second form.

What is lost is the repair of our screens without a new Lectern. Lectern updates itself in one step already, and a third
of the changes would need that anyway.

The code of `mods/ui` is then no mod. The packages move to `packages/` under names without "mod", and `mods/ui` keeps
its files alone: the modules, the art and the lists. The check "The executable has no code of a mod" stays true that
way.

### The drawing

It is built a little differently than planned here:

- The part `Player` alone draws, in the window. The part `Game` fills the values of a screen as before, and they go with
  the frame. So does the drawing, since Lectern asks for it when the values of the shown frame change.
- A drawing is a whole screen and not a widget inside a file of rfw. It has the game's fonts, the buttons of the player
  and notes of its own. Thus a file was not needed for them.
- A place beside a text needs no table of widths. A text can hang on its place by its middle, its right or its lower
  end.
- A list has no fixed limit. The call's limit of 50 ms stands for one.

The plan was:

- A new widget `Drawing` in the library `lectern` of rfw, with the `name` of the drawing. It can cover the view or be a
  part of a page. A mod with Lua cannot fill it, a program can.
- The program writes shapes into a list that it keeps: image, part of an image, rectangle, line, path, arc, text in one
  of our styles, and a group with a place, a turn, a scale and an opacity. Colours have the opacity first, lengths count
  in a view of 1920 by 1080, as in the files of screens.
- A row has 32 bytes, and paths and texts are behind the rows. Lectern paints the list again when it changed.
- The parts `Game` and `Player` both have it. In `Game` the list goes with the frame, as the values of the screens do. A
  replay and a step back in time show the right signs, and the screen changes in the same frame as the scene.
- Limits: 4,096 shapes, 256 KB. A list with a mistake is not drawn and the mod's row has the reason.

### Screens from a program

Built as `Player.replaces`, a map from a name of `Player.Replace` to a screen that the mod draws. A drawing takes no
press, thus it cannot replace the screens with buttons. The plan was:

- `screens` with the open ones, `values` for their data and `input` for their events, as the pages of today, over the
  game and in the pause menu.
- `replace(name, screen)` with the names of `Player.Replace`. The file of the screen can hold a `Drawing`.
- The Mods page says which mod replaces what. The later mod in the order wins, as for Lua.

### The new names to replace

| Name | Facts | Events |
|---|---|---|
| `prompt` | The kind (press, hold, mash, direction), the key or button, the share of the time, the place in the view | None, the keys go to the game |
| `reticle` | The place, whether something can be used, its verbs with their keys | None |
| `popup` | The title, the text and the buttons | `press` |
| `death` | The title and the line below it | None |
| `inventory` | The things with their picture, name and count, the selected one | `press` |
| `crafting` | The nine places, the things at hand, the result | `press` |

The prompt is first. It is the only one that helps people who cannot play otherwise.

Built with these differences:

- The guide's table of `Player.Replace` has the values as they are.
- The slots of the crafting table, what lies on them and the result are parts of the 3D scene in both games. `crafting`
  has the pages of the recipes, the buttons and the hand.
- The game names one thing of the inventory at a time.
- Season Two has the title of the death screen in its picture.
- The time of a prompt is the wait for the moment to press. It comes in eight steps, as the game's picture shows it.

## Steps

Each step ends with a Lectern that works.

1. The drawing: the list in `lectern_mod`, the painter in the kit, a test that compares its shapes with Flutter's.
2. The fight's screen over the drawing, still inside Lectern, compared with today's frames in quiet and busy moments.
3. Screens over the game from the parts `Game` and `Player`. The fight's screen moves into Free Combat's program. It is
   the last thing that keeps this mod in Lectern.
4. `prompt` and `reticle` for `Player.Replace` and for programs, with the guide.
5. The other four names.
6. The packages move out of `mods/`. The designs, the lint for the edges of packages and the check of the release
   follow.

Steps 1 to 3 belong to Free Combat's own plan and are needed for its step 8. 4 to 6 can wait.

## What does not fit

1. **Text in a drawing.** A bitmap font of the game is measured in Lectern. A program that wants to put something beside
   a text needs its width. It gets the widths of the letters of our styles once, as a table, and adds them up.
2. **Glyphs of keys.** The hints of a fight show the keys that the player bound. They stay widgets of the file, with the
   `Legend` of today, over or under the drawing.
3. **Meshes of the game.** The drawing has none. A mod that wants the game's own struggle ring in another place cannot
   have it. No case is known.

## How sure this is

| | |
|---|---|
| Measured | The changes of the model and the shapes of the screens in the two runs, the shapes of the fight with made-up facts, the time of two screens in both forms, in Flutter's test mode |
| Counted in the code | Lines, files, types of the kit, the changes since 1 December |
| Calculated | The bytes of a drawing, the lines of the new facts from those of today |
| Assumed | What others would want to change |
| Not checked | The menus, crafting, inventory and stations, which the two runs did not open. A real frame with a drawing. A pad in a replaced screen |
