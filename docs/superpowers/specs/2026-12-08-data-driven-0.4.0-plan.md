# Game content from data: plan

The parts of the [design](2026-12-08-data-driven-0.4.0.md). Each part is a series of commits with tests and goes into
main through the land gate on its own, with D1 byte-identical. A part that changes the tool's output also runs `mcsm
game update --check` on a clone of the live folder. Part 1 comes first. Parts 2 and 3 need part 1, part 4 needs part
3, parts 5 and 6 need part 1 and part 7 comes last.

1. **The reader and the base.** `Declarations` in `mcsm_paths`: the six subjects, the merge of the base and the game
   folder's mods, the refusals and the pattern expansion. `mods/base/` with today's values: both seasons with every
   field of `GameProfile`, `GameSeason` and `SliceSeason`, the two traced builds, the 15 slices, the two Jesse
   options, the seven start values and the estimates. The tool's mapping from a declared slice and option to the
   slicer's arguments. No behaviour changes. Tests: the reader's merge and refusals over temporary mods; the base
   gives exactly today's `gameSlices` and `femaleSlices`, the variant labels and overlays, `GameProfile`'s and
   `SliceSeason`'s fields of both seasons (the patterns against today's loops), `GameSeason`'s fields and
   `seedSliceEntry`'s values and the estimates' constants.
2. **Season tables from the records.** `GameProfile`, `SliceSeason` and `GameSeason` built from the season records
   at start, their consts and `GameId` gone, `MetaTypeRegistry`, the Lua profile, the engine rules, the pass set and
   the cook's layout selected by `engine`; install recognition by `exe`, `archives` and `mac_app`; install folders
   and `MCSM_<ID>` by the declared ids; `defaultSeason` the first declared season. Tests: each package's tests over
   the base's seasons; a temporary mod's third season on S1's install that the install lookup recognises and the
   slicer reads.
3. **The tool on the declarations.** `gameSlices` and `femaleSlices` go; build, check, remake, update and the
   migrations take the declared slices and options; `--season` and the install options from the ids;
   `--purpose`; `episodeSliceName` from the declarations; the mark step that removes `slice:`; `mcsm game mods
   --check` reads the declarations; the mod's layer does not read its declaration files. `game_update.dart`'s run
   order is agreed with the slice-first work first. Tests: update's plans over the base and over a mod with an extra
   slice and option; the mark step on both forms of an overlay.
4. **The catalog and the menus.** Purpose, number, label and option of each overlay from the declarations; check
   slices and undeclared overlays behind Enable Developer Options; More Options' Jesse row and Settings, Game's
   option rows; the season labels; the session's start values and script from the slice. Tests: the catalog over a
   folder with both check overlays, with and without the developer options; the menus' screenshots at full size,
   unchanged with the base.
5. **The setup.** The seasons, counts, options, labels and estimates from the declarations; `SetupSeasons` and the
   Ready checks per declared season; the tool's `--options`. Tests: the estimates and runs equal today's over the
   base; the setup's pages at full size, unchanged.
6. **The UI mod's `menu.yml`.** S1's colour, fonts and art, the stills, the setup's backdrop and the kit's season;
   `seasonOneDir`, `seasonTwoDir` and the per-season look code go. Tests: the menus of both looks at full size,
   unchanged.
7. **The lint.** `dart tools/lint/lint.dart game_names` refuses `'s1'`, `'s2'`, `ep` with three digits, `_female`,
   `Minecraft10` and `Minecraft20` with a digit, `GameApp.exe`, `Minecraft2.exe` and the seasons' labels in code
   outside tests and `research/`, with an explicit list of what stays and why; the landing gate runs it. The rules'
   line on season differences and the area files follow.
