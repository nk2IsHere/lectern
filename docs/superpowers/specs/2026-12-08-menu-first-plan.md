# The main menu before the first episode: plan

The steps of the [design](2026-12-08-menu-first-design.md), each a commit or two on `feat-menufirst`.

1. The slicer's menu mode: `SliceRun(onlyMenu: true)` mounts the Menu boot, skips the walk and writes the props,
   `ui_menu.dlog`'s flow, its language database, the scripts, `engine_api.json`, `resource_sets.json` and a manifest
   into a given folder. `mcsm setup ui --menu` runs it into the folder it makes, and `ui.json` records `menu: 1`.
2. The player's menu folders: `setupMenuDir(season)`, `makeMenuFiles` with the menu's texture list, the setup's look
   from the look season's folder, both seasons made after the search, `pruneMenuFiles` at the start.
3. The main menu over the folders: the kit's root, fallbacks and sounds, the seasons' texts and their reread, the
   look's seasons, the menu shown during a conversion with no episode yet, the Play row, the episode select's art.
4. Tests: the folders' record and pruning, the tool's arguments, the menu's sources, and a data test of the texts
   from a menu folder against the live season's.
5. Checks on the Mac: the tool's time and size per season, an unattended run from an empty data folder with both
   installs and pictures of the main page, the episode select and Settings in both looks, the menu's data tests and
   D1. Then `player.md`, `pipeline.md` and the decisions.
