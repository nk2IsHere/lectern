# Game content from data: the design for 0.4.0

Lectern holds much of the game's content in code: the slices it makes, the Jesse variant, the seasons and their traced
tables, the menu's look, the setup's estimates. The [audit](2026-12-08-data-driven-audit.md) lists 105 such places
(T1 to G4 below are its rows). This design moves them into declarations that the base game ships and mods extend, with
the owner's decisions of 2026-12-08 folded in. It merges the audit's design and the slice declaration draft of
`speed-slicefirst`. The draft's field names win where the two differ. The [plan](2026-12-08-data-driven-0.4.0-plan.md)
gives the order of work.

The declarations describe what a thing is: a season and its install, a scene, an episode set, the scenes a slice adds,
a Jesse. They hold no command-line arguments; the tool maps their fields to its own arguments. They are plain data and
fit the runtime tier of mods (decisions, "Code in mods, two tiers"): a player drops a mod folder in and its
declarations count, with no build.

## The owner's decisions

1. The base game's declarations are in `mods/base/`.
2. Mods may add seasons. The per-season tables traced from the exes (`GameProfile`, `GameSeason`, `SliceSeason`)
   become records that a mod can give for a new season. The rules that reproduce an exe stay code, selected by the
   season's record and not by `s1` or `s2` literals.
3. Each season gives its base slice explicitly (`base:` is required).
4. The episodes are listed in `slices.yml`, not read from the game's data.
5. A later record sets only the fields it gives, `removed: true` drops a record and an unknown file or field is
   refused.
6. `slice:` leaves `metadata.yml` through a mark migration to the next format, which breaks no player.
7. The check overlays already in players' folders stay and are hidden, shown only with Enable Developer Options.
   Releases make play slices only; development and gate runs add the check slices.
8. The menu's look (colours, fonts, art, the kit's season) is in the UI mod's own `menu.yml`.
9. The variant labels "Male Jesse" and "Female Jesse" move into data unchanged; Settings, Game shows one Add and
   Remove row per optional option.
10. One file per subject.
11. A lint refuses season and episode literals in code, with an explicit list of what must stay.

## The declaration files

The base declarations are the folder `mods/base/`. It has a `metadata.yml` like every mod of the repository. The
release scripts copy each `mods/*` folder with a `metadata.yml` into the release's resources. It is not an overlay:
the game folder has no pointer to it, and `mcsm game mods` leaves it out of the mods it points to and checks it as
declarations. An existing folder needs no change. The tool and the player read it from `mcsmRoot()`: the
release's resources, else the checkout.

Each file covers one subject and holds a list of flat records in the form of `metadata.yml`: a comment above each
field, values that are scalars or lists of scalars, no nesting, no `kind`. Field names are lower case with `_`, as
the draft has them.

| File | One record is | Key |
| --- | --- | --- |
| `seasons.yml` | a season that Lectern plays | `id` |
| `builds.yml` | a build of a season's exe that the slicer is traced on | `season`, `sha256` |
| `slices.yml` | a slice: an episode, a scene, a check | `name` |
| `variants.yml` | a variant that changes the slices that list it, one of its options, or what an option does in a season | the given ones of `variant`, `option`, `season` |
| `starts.yml` | the values that a scene slice's start writes into one agent | `start`, `agent` |
| `estimates.yml` | the setup's measured costs | the given ones of `season`, `slice`, `variant`, `option` |
| `settings_rows.yml` | a row of the player's options on a game's settings page in play | `season`, `page`, `option` |
| `<ui mod>/<season>/menu.yml` | the main menu's look of a season | the file itself |

### Seasons

```yaml
- id: s1
  # The season's name in the menus and the setup.
  label: Season One
  # The game's title, as messages about the install give it.
  title: 'Minecraft: Story Mode'
  # The install's exe and the start of its archives' file names.
  exe: GameApp.exe
  archive_prefix: MCSM_
  # The archives' Blowfish key [LOCAL formats/telltale/archives.md].
  key: 8CD29B99…
  # The traced exe whose rules the season runs on.
  engine: GameApp.exe
  # The slice that the season is made from.
  base: ep101
  menu_text_script: Menu.lua
  shared_store: true
```

| Field | Meaning | Today |
| --- | --- | --- |
| `id` | The season's overlay in the game folder, its install folder in `$MCSM_INSTALLS`, its store's folder and the manifest's `season`. Required. | `GameProfile.season`, `GameSeason.name` |
| `label` | The name in the menus and the setup. Required. | C6, U12 |
| `title` | The game's title. Required. | `GameProfile.title` |
| `archive_prefix`, `key` | The install's recognition: a folder whose archives, or a Mac app bundle's, start with the prefix and of which one opens with the key holds the season. Required. | S2, I1 to I4 |
| `exe` | The install's exe, which the slicer reads the engine's registered Lua names, S2's Enlighten bases and the symbol table from, and which the setup checks against `builds.yml`. Recognition does not depend on it. Required. | `GameProfile.exeName` |
| `engine` | The traced exe whose rules the season runs on, `GameApp.exe` or `Minecraft2.exe`. Required. | `GameId`, `GameExe` |
| `base` | The slice the season is made from, which makes the season playable. Required. | T7 |
| `follows` | The season whose playthroughs a new game of this season's first episode continues. | C11 |
| `new_game_save` | The event store that a new game's slot starts from, `exampleGameSave39.estore`, the previous season's outcome that S2's save file creator copies [SRC Menu_SaveFileCreator.lua]. | S6 |
| `menu_text_script` | The script whose `Menu_Text` gives a menu node's text. Required. | S4 |
| `shared_store` | The season keeps the player's shared store `saves/default`. | S4 |
| `extra_roots` | Files the season loads by a name that no string constant holds, as patterns. | L2, L3 |
| `previous_game_saves` | The event stores that a new game copies the previous season's choices from, as patterns. | L4 |

A value that names one thing gives its full name, as the game has it: the save's file name, not its number, and no
prefix that code completes. A list of names may use patterns, which expand groups in braces from left to right, the
leftmost group outermost, as a shell does: `{a,b}` gives each alternative, `{1..12}` each number and `{01..99}` each
number padded to the width of the first bound; groups nest. `skM1_jesse201_{skin,hair,clothes}{A..F}.d3dtx` gives the
18 names of today's loops in their order. A group with one word and no comma or range, such as `{number}` or
`{slice}`, is a value that the reader of the field gives from the slice.

`engine` selects the presets that stay code by the one-engine decision: the meta type registry, whether the exe holds
the Enlighten direction bases, the Lua profile, the engine rules, the bindings' `tracedIn`, the text layouts'
markup fonts, the UI's linear blend, the season's translated shaders, the cook's layout and the look's pass set. These
are rules of the exe's engine and renderer (the audit's kind C). Each package keeps one preset per traced exe and
refuses a record whose `engine` it does not know, with a message that gives the season and the value. A mod adds a
season of a game built on one of the two traced engines with records alone. A game on another engine needs traced
presets, which is a build-time change.

The episode count of a season (`GameProfile.episodeCount`, S1, U1, U2, U7) is the count of its episode slices. The
season's first episode set (`GameSeason.firstEpisodeSet`, S5) is the `episode` of its first episode slice. The
season's number in the player's code, parsed from the id today (C5), becomes its place in the order of the seasons.
The "Begin Episode" value of S1's menu is the started episode's set, which `"Minecraft10" .. n` gives in
Menu_Main.lua.

`builds.yml` holds the traced builds: `season`, `sha256`, `store` and `version` of each, today's two GOG builds.

### Slices

```yaml
- name: ep101
  season: s1
  scope: play
  episode: Minecraft101
  variants: [jesse]
  choice_logs: ['generatedLog101{A,B}.estore']
# ep102 to ep108, then the check slice
- name: adv_forestTreehouse
  season: s1
  scope: check
  label: Forest Treehouse
  scene: adv_forestTreehouse
  episode: Minecraft101
  with_scenes: [logic, ui_overlay, ui_dialog, ui_inventory, ui_subtitle, ui_reticle, ui_menuPause, …]
  start: prologue end
  start_script: ForestTreehouse.lua
```

| Field | Meaning |
| --- | --- |
| `name` | The overlay's folder in the game folder. Unique across the seasons, the slices and the options' overlays. Required. |
| `season` | The season whose install the slice reads and whose overlay it lies on. Required. |
| `scope` | `play`: a release makes it and the episode select shows it. `check`: development and gate runs make it, the menus show it with Enable Developer Options alone. Required. |
| `label` | The name in the menus of a slice that is not an episode. The episodes take their titles from the game's texts. |
| `episode` | The episode set that the slice boots with. Alone it makes the whole episode. |
| `scene` | The one scene that the slice is made from, without `.scene`. |
| `with_scenes` | The scenes that the slice adds to its own, without `.scene`, such as the UI and logic scenes that the episode's Lua adds at run time. |
| `variants` | The variants of `variants.yml` whose options make an overlay of the slice. |
| `choice_logs` | The episode's shipped choice logs, Set A and Set B of its Generated Choices, which a later episode of the season reads for an episode that the playthrough skipped [SRC ChoiceStats.lua, Menu_EpisodeSelect.lua]. |
| `start`, `start_script` | The values of `starts.yml` under this start and the script that a scene slice boots into (S7). |
| `replaces` | The slice that this record takes the place of, whole. |
| `removed` | `true` drops the slice. |

A slice has `episode`, `scene` or both. An episode slice has `episode` and no `scene`; its number in its season is its
place among the season's episode slices in the merged order. The episodes are listed in the base, `ep101` to `ep108`
and `ep201` to `ep205`. Their order is the order of play and of making.

The tool maps the fields to the slicer's arguments in today's order: `<scene>.scene`, `--episode=<episode>`,
`--add-scenes=<each>.scene,…`, `--views`. `--views` is the tool's own for every slice. An option's overlay adds
`--option=<option>`.

### Variants

```yaml
- variant: jesse
  property: Player Choice
- variant: jesse
  option: male
  label: Male Jesse
  default: true
- variant: jesse
  option: female
  label: Female Jesse
  optional: true
  made_by_default: true
  overlay: '{slice}_female'
  reuses: male
- variant: jesse
  option: male
  season: s1
  sets: [JesseMale, 'JesseMale{number}', 'JesseMaleChores{number}']
  values: [4, 5, 6]
  new_game: 4
- variant: jesse
  option: female
  season: s1
  values: [1, 2, 3]
```

The file holds flat records of three kinds, each known by the key fields it gives. A record of a variant alone
(`variant`) gives what every option of the variant shares. A record of an option (`variant`, `option`) gives the
option and its place in the menus and the setup. A record of an option in a season (`variant`, `option`, `season`)
gives what the option does in that season, so a mod adds a season with records of this kind alone. A field belongs to
one kind, and a record that gives a field of another kind, or a season without an option, is refused. Jesse is the
base game's one variant. A mod adds a variant, such as a voice language that enables other sets, with records of the
same fields and no new keys.

| Field | Kind | Meaning |
| --- | --- | --- |
| `variant`, `option`, `season` | key | The variant, its option and the season of the record. `variant` is required. |
| `property` | variant | The save slot's property that the options stand for values of [SRC PlayerChoice.lua]. |
| `label` | option | The option's name in the UI. Required. |
| `default` | option | True on exactly one option of each variant. Its overlay is the slice itself. |
| `optional` | option | The player chooses whether it is made: the setup's checkbox and the row of Settings, Game. An option that is neither default nor optional is always made. |
| `made_by_default` | option | An optional option that the setup makes unless the player turns it off. |
| `overlay` | option | The option's overlay, `{slice}` standing for the slice's name. Required on an option that is not the default. |
| `reuses` | option | The option of the same variant whose overlay of the same slice gives this one its textures where they are the same. |
| `sets` | season | The resource sets that the option enables in an episode of the season, `{number}` its "Episode - Number" [SRC PlayerChoice.lua]. |
| `values` | season | The values of the variant's `property` that the option stands for, in the order of the character select's looks [SRC PlayerChoice.lua, Menu_CharacterSelect.lua]. |
| `new_game` | season | The value of `property` that a new game takes without a pick, on the default option. |
| `start_agent`, `start_values` | season | The agent and the values that a scene slice's start writes for the option in the season, after the start's own. |

A slice takes, for every declared variant, the option that the tool gives with `--option` or else the variant's
default, and the slicer enables that option's sets of the slice's season; the slice's manifest records the options in
its profile. The session's new game sets the `new_game` value of the option that its overlay is made with, or the first
of its `values` where it gives none. The menus' character select takes its looks from `values`, their labels from the
option's label and the look carried from S1 into S2 from the same place in the same option's values. The rules of
PlayerChoice.lua that these values reproduce are the game's own Lua, not the exe's, so no part of them stays in the
engine presets.

### Starts

```yaml
# The prologue's exit state, which the treehouse's start writes before its script [SRC ForestTreehouse.lua].
- start: prologue end
  agent: logic_script
  values: {Script - Current: TheEnd, Script - Previous: TheEnd}
```

A record holds the values that a start writes into one logic agent, known by `start` and `agent`. The merge goes one
level into `values`: a mod's record sets the values it names and keeps the others, and `removed: true` drops the
whole record. A value keeps its YAML type: text, `true`, `1`. A value that depends on the option that the scene slice
is made for is not part of the start: the option's record of the season gives it as `start_agent` and `start_values`
(`variants.yml`), such as `logic_genderSFX`, 1 for the male Jesse and 0 for the female, as PlayerChoice.lua's
OnLogicReady sets it [LOCAL PlayerChoice.lua]. The start writes its records in their order, then the start values of
the option of each variant that the slice is made with.

### Estimates

```yaml
- season: s1
  variant: jesse
  option: male
  overlay_bytes: 10520000000
  balanced_bytes: 8680000000
  balance_bytes: 5200000000
  overlay_minutes: 4.6
  balance_minutes: 12.7
- season: s1
  first_minutes: 4.8
  staging_bytes: 2100000000
  build_bytes: 3000000000
- spare_bytes: 2500000000
```

Every constant of `setup_estimate.dart` and `setup_data.dart` (U3, U4) becomes a field with its comment and source.
A mod's slice gives its own `overlay_bytes` and `overlay_minutes` in a record with `slice:`. A play slice without a
record takes its season's mean per episode, as the setup does now.

### Settings rows

```yaml
- season: s2
  page: ui_menuControls
  option: mouseSensitivity
```

A record puts one of the player's own options on a settings page of the pause menu, beside the game's rows. `page` is
the prefix of the page's agents in the game's menu scene and `option` the id of an option that the player's code gives
(`playerOptionRows`). `after` is the id of the game's row that the row follows, the page's last row without it. The
reader refuses a row of a season that no file declares. An option that the player lacks shows no row. The base puts
Mouse Sensitivity on Controls in both seasons ([player](../../areas/player.md) "Presentation, menu and reticle
screens").

### The main menu's look in the UI mod

Each season's folder of the UI mod gets a `menu.yml` beside its `menu_texts.yml`. Each declared season has a look,
plain without the file. The UI mod reads it (`UiMenuLook`), not the declarations' reader, and a mod with a `menu.yml` of a season sets
the fields it gives over the UI mod's. An unknown field or a value of the wrong form is refused.

| Field | Meaning | S1 | S2 |
| --- | --- | --- | --- |
| `colour` | The heading colour of the panel titles that the menu makes | `#f2a33a` | `#f2a33a` |
| `font`, `font_small`, `font_large` | The fonts that stand in for the kit's by size; `mcsm setup ui --fonts` takes them | Mojang Bitmap | none |
| `cards` | `made`: our episode art, else `card` and `backdrop`; `display`: the season's display art | `made` | `display` |
| `card`, `backdrop` | The fallback card and backdrop of an episode | `ui_seasonPass_seasonOne*` | none |
| `still` | The main page's picture until its backdrop draws, also a backdrop of the setup | `episode_art_ep101` | `ui_carouselDisplay_imageEpisode1` |
| `music` | The menu music's event | `mus_ivorLight_MainMenu` | `MUS_MakeIt_105_Main` |
| `sounds` | The UI sounds' events, `{file}` the sound's file | S1's Common bank | the kit's own |
| `scene_backdrop` | The season's menu scene shows behind every page and plays the music | true | false |
| `own_kit` | The kit draws with our own textures of `made/` ahead of the seasons' | true | false |
| `kit` | The look and menu files that the menus and the setup take first, the default look | false | true |
| `description` | The look's sentence in the row of Settings, Display | | |

The looks' order is the `kit` season first, then the declared order: the dropdown's order, the order of the setup's
menu files and of the mods that the menu's kit reads.

## Merging the base and the mods

The reader takes `mods/base/` first, then each mod of the game folder that is not `enabled: false`, in the reverse of
the order in which their files apply: a mod whose files win over another's also wins in its declarations. A mod's
folder is its pointer's target or its folder in the game folder, as `SliceOverlays` finds it. The base is read once,
also when a pointer leads to it. Before a game folder exists, at the setup's first conversion, the reader takes the
base alone.

In each file, in that order:

- a record whose key no earlier record has is added at the end;
- a record whose key an earlier record has sets only the fields it gives, a list replacing the whole list;
- a record with `removed: true` drops the record of its key;
- a slice with `replaces: <name>` drops that slice and takes its place in the order, and a season whose `base:` gave
  it now gives this one.

The reader refuses, with a message that gives the file, the record and the case: a `*.yml` file at a mod's root other
than `metadata.yml` and the subjects above, a record without its key, a field the subject does not know, a value of
the wrong form (a nested map, a list where a scalar belongs), and after the merge a missing required field, a slice
of an unknown season, scope or variant, a slice with neither `episode` nor `scene`, a season whose `base` is not one
of its slices, a variant without exactly one default, an option without `overlay` that is not the default, a `reuses`
of no option of its variant, `removed` or `replaces` of nothing, and two overlays of one name.

The reader is a library of `mcsm_paths`, which the tool, the player and the setup's packages use: `Declarations.read`
returns the merged records, typed. `mcsm game mods --check` reads every mod's declarations the same way. The
declaration files at a mod's root are not game files: the mod's layer does not read them.

## The code that changes

| Part | Today | With the declarations |
| --- | --- | --- |
| Season tables | `GameProfile.s1`, `.s2`, `GameId`; `GameSeason.s1`, `.s2`; `SliceSeason.s1`, `.s2` | Built from the season records at start; `bySeason`, `byName` and `of` look up the declared seasons; each package's preset by `engine` |
| Tool, game commands | `gameSlices`, `femaleSlices`, `['s1', 's2']`, `--s1`, `--s2` | The declared slices and options' overlays; `--season` takes the declared ids and each season gets an install option of its id |
| Tool, scopes | Every slice in every run | From a release the play slices; from a checkout play and check; `--scope=play|check|all` sets it either way |
| Tool, migrations and remakes | `slice:` of `metadata.yml`, else `gameSlices` | The overlay's name leads to its declaration: a slice or an option's overlay of one. An overlay without one is listed and left as it is |
| Slicer | `SliceSeason`'s lists, `episodeSliceName`'s `_female` | The season's records; the name from the declaration |
| Install detection | `GameProfile`'s exe and archive prefix, `minecraft*.app`, `s1/`, `s2/`, `MCSM_S1`, `MCSM_S2` | `archive_prefix` and `key` in any folder or app bundle, the declared ids, `MCSM_<ID>` |
| Catalog | `isEpisode` by the name's form, `male` by default, numbers from digits, labels from scene names | Scope, number, label and option of the overlay's declaration; check slices and undeclared overlays shown with Enable Developer Options alone |
| Episode menu and More Options | "Season One", "with the female Jesse", "Female Jesse is not converted" | Season and option labels |
| Settings, Game | One "Female Jesse" row | One row per optional option, with its label |
| Setup | `episodeCountOf`, the season loops, `SetupSeasons`, the Ready checks, the Male and Female Jesse rows, `--no-female` | The declared seasons in their order, a row and a progress part per option, the options to make as the tool's `--options`, by default the default and the `made_by_default` ones |
| Estimates | The constants of `setup_estimate.dart` and `setup_data.dart` | `estimates.yml` |
| Main menu's look | `MenuLook`'s two values, `seasonOneDir`, `seasonTwoDir`, S1's colour, fonts and art, `setupBackdrop`, `ownBackdrop` | One look per declared season from the UI mod's `menu.yml` |
| Session | `seedSliceEntry`'s seven values and its script | The slice's `start` and `start_script` |

## Migration

- `metadata.yml` loses `slice:`. A migration step of kind mark, from the format of the day to the next, removes the
  key from every overlay. It changes no game file and leaves `compatible:` where it was. The players of the format
  before still read the folder, and the players of the new format read the overlays of the format before as they
  are. The tools find an overlay's arguments in the declarations by its name.
- The check overlays that the setup of 0.3.0 made in a player's folder (`adv_forestTreehouse`,
  `adv_orderHallTreasureRoom201`) stay. The menus hide them without Enable Developer Options.
- The saved menu look stays `s1` or `s2`, now the declared season ids.

## Not in this design

- The rules of the exes (`GameExe`'s bindings, the engine rules, the module props, the kit's measures, the UI
  scenes' agents, the cook's engine textures) stay code by the audit's kind C, selected by `engine`.
- Reading the episodes from the game's data (the audit's kind A for T1, S1, S5): the owner chose a listed episode set.
  The game's own Lua still reads "Episode Count" from `ui_episode_info.prop` at run time.
- `rfw` screens for mods and rows of a mod's own options, which the player's code does not give, come with the mod
  screens' own design.
- kJesseOutfits (L3) stays a pattern of `extra_roots` and is not read from PlayerChoice.lua's constants.

## Open items

`dart tools/lint/lint.dart game_names` passes over the code. These names stay in code for now:

- The developer tools in `packages/mcsm_game/tool/`, `apps/mcsm_player/tool/`, `packages/fmod_bank/tool/` and
  `tools/profiler/` give slices in their help, defaults and fixed routes (`tools/lint/game_names.yaml`).
- Lines marked `// game-name:`: the About note on a line of S2's `about_text`, the pad action that calls Reuben in S1,
  the launcher's note that its graphics options apply to S2's Options menu, the exe of `unnamed_types.dart` in
  `meta_file.dart`, the seasons of the past migration steps and a shader temporary's prefix.
- Counts that the lint does not see: the carousel's five key art pictures and the menu's eight episode text nodes
  (`menuArt`, `menuTextNodes`), S2's episodes with a picture per Jesse (`_jesseArt`), the credits' file numbers
  `season * 100 + episode` and the code names that `code_shape`'s season-name rule counts, such as
  `MetaTypeRegistry.s1`.
