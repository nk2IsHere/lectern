# The main menu before the first episode

## Goal

The main menu reads its kit, its sounds, its texts and its catalog from the converted seasons. During a first
conversion it therefore draws with our own kit's stand-ins until a season's first episode is made: Ep101 after 4.8
minutes and Ep201 after 12.1 on the workstation. The setup already reads the sounds and a few textures of one season
from its install before the conversion starts (the setup's look). This design grows that step to everything the main
menu needs from both installs, so that the main menu shows in its full look, in S1's look and in S2's, a few seconds
after the installs are found and before any episode is converted. Once a season is converted, the menu reads that
season as before.

## The menu's files of a season

The setup's look becomes one folder per season in the data folder, `setup/ui/s1/` and `setup/ui/s2/`: the menu's
files of that season. Each holds what the setup's look held, and the records that the menu's texts need.

| Part | Files | Source |
| --- | --- | --- |
| Fonts | `fonts/<name>.json`, pages as `textures/<name>_page<i>.ktx2` | S2: every font of the Menu boot. S1: Mojang Bitmap in three sizes. |
| Textures | `textures/<stem>.ktx2` | The kit's textures, the pads' glyphs and the menu's art (key art, season art, the episode select's, the loading screen's, the brightness page's, S1's title, the Jesses' portraits), as the player lists them. A season that lacks one leaves it out. |
| Sounds | `audio/` | The menu's sound banks, as the setup's look had them. |
| Texts | `manifest.json`, `engine_api.json`, `resource_sets.json`, `scripts/`, `json/prop/`, `flows/ui_menu.flow.json`, `json/landb/ui_menu_<language>.landb.json` | The Menu boot's scripts, its props, the menu dialog as a flow and its language database, written by the slicer's own phases. |
| Record | `ui.json` | The season, the install, the textures' form and the version of the menu's files (`menu: 1`). |

The texts part is a slice that a session can boot: the game's own `Menu_Text` runs over it on a worker isolate, as it
runs over an episode, and gives the same texts, the store's saves and the same prefs. The slicer writes it in a mode
of its own (`SliceRun` with `onlyMenu`): it mounts the Menu boot, skips the walk, and runs its records, flows,
scripts and resource sets phases over the boot's props, `ui_menu.dlog` and its language database. Its manifest holds
the season, the boot's profile and the files by type. The menu's Controls diagram (`ui_diagram`) is a scene with its
meshes and stays with the converted season.

`mcsm setup ui <install> --out=<dir> --audio --menu` writes a season's folder. The folder is made beside its place
and renamed into it.

## The place of the files

Three places were weighed.

- An overlay of its own in the game folder that the seasons depend on. The seasons would read the menu's files through
  it, but the game folder's format would change: a new overlay kind beneath the seasons, its migration, the balance
  and the checks. 0.3.0 ships format 4 and this gains nothing a player sees.
- Files that the season's build takes over. The season is made from its first episode's slice, and a build that
  starts from files already in place needs a new step in `game update`'s order, which another branch changes.
- The setup's look folder grown to both seasons. It is in the data folder, not the game folder, and the setup already
  makes it, keeps it current per install and reads it.

The design takes the third. The game folder's format stays 4. The files of a season are kept twice only while the
game folder is being made: at a start of the player, each season whose first episode the game folder holds has its
menu folder deleted (`pruneMenuFiles`). The setup makes a deleted folder again when it shows the first start's setup
for a game folder without that season, which takes seconds.

## The step

The setup makes the menu's files right after its search, where it made its look: one run of `mcsm setup ui` per
usable install, both at once. The look's season, S2's when its install is usable, is the setup's look as before. A
season whose first episode the game folder holds is not made. A folder whose `ui.json` names the same install, the
KTX2 form and the current menu version is kept.

The step is not part of `mcsm game update`. The setup runs it before Convert the Game can be pressed in most cases,
and in any case beside the conversion, so it delays no episode. Its texture list stays in the player, which draws
the textures. `game update`'s order and the setup's estimates stay as they are.

## The main menu

- The menu can show once a conversion has begun and the menu's files of a season of the conversion are made, also
  before any episode is converted. The Conversion tab's Play row then offers Main Menu. A game folder with nothing to
  play and no conversion still opens the first start's setup.
- The seasons that the menu shows are those with an episode in the game folder and those of the conversion with
  their menu's files. The look follows them as it follows the game folder's seasons.
- The kit of a look reads its season's overlay when the game folder holds the season's first episode, else the
  season's menu folder. The other season's overlay or menu folder and the mods are its fallbacks. The sounds come from
  the first episode's banks, else from the menu folder's, with the menu music in S1's look as well, since no backdrop
  plays S1's music without an episode. The kit loads again when its season's first episode arrives.
- Each season's texts, saves and prefs come from its first episode, else from its menu folder, read again when the
  first episode arrives. The UI mod's texts of the season (`mods/ui/s1/menu_texts.yml`) stand in where the season has
  no node of that name, for a menu folder too.
- The episode select lists the conversion's episodes that the game folder does not hold yet with their titles,
  descriptions and art. S2's cards take each episode's key art from the menu folder. S1's take our episode art.

## Checks

- A data test reads each season's menu texts, prefs and saves from a menu folder made from the install and from the
  season's first episode of the live game folder, and finds them equal for every node the menu reads.
- The menu's existing data tests and D1 show the menu unchanged once the seasons exist.
- An unattended run from an empty data folder on the Mac with both installs takes pictures of the main page, the
  episode select and Settings before any episode is made, in both looks, and the log gives the time the menu showed.

## Results

On the Mac, `mcsm setup ui --audio --menu` with the menu's textures made S2's folder in about 12 s (447 MB, 389 MB of it
the sound banks) and S1's in about 6.5 s (146 MB, 123 MB of sounds); the records of the texts take about 2 s and 20 to
35 MB of each. The texts, saves and prefs read from each folder equal those read from the season's first episode of the
live game folder for every node the menu reads, and the kit of each look loads the same textures and fonts from the
folders as from the converted seasons (`menu_files_data_test.dart`). From an empty data folder with both installs the
main menu showed in its full look 16.1 s after the start in S2's look and 17.2 s in S1's, two seconds of it the
unattended presses. The menu's data tests on the live game folder and D1 are unchanged.
