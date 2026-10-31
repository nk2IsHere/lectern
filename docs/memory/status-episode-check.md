---
name: status-episode-check
description: tool/episode_check.dart — one unattended command that slices (or checks) an episode, sweeps every debug-menu entry and two new games headless, checks the choice hand-over and the recap, and writes report.md/json of what's broken; the way to bring up Ep106–108 (and S2 later)
type: project
---

Since 2026-10-25 (branch `fix-ep105`). The user, on the Ep105 bring-up: "im surprised that after 4 episodes we still need so much manual work for ep105". The ep104 agent's scratch scripts (sweep.sh, iter.sh, the census) are folded into one tool.

**Run** (in a worktree after `dart pub get`, from `packages/mcsm_game`, under `data/work/coordinator/heavy.sh`):

```
dart run tool/episode_check.dart 106 --reslice=$MCSM_DATA/work/slice-ep106 --install=<repo>/s1 --jobs=2
dart run tool/episode_check.dart 105 --slice=<slice dir>          # check an existing slice
```

Options: `--only=slice,boot,census,menu,newgame`, `--entry-limit` (400 game s), `--newgame-limit` (2400), `--prefer-A/B`, `--out` (default `$MCSM_DATA/work/episode-check/ep<n>-<stamp>`). Ep105: the slice takes ~8 min and ~2.2 GB of disk (slicing needs only about the finished slice's size; the old "~40 GB" note was wrong), the probes ~20–40 min at `--jobs=2`.

**What it does:**
- `--reslice`: `mcsm slice <install> --episode=Minecraft<n> --views` with `MCSM_DATA` passed on (a worktree without `.env` otherwise looks for unluac.jar in its own `data/` and writes no script views; that happened on the first Ep105 reslice).
- slice: asset status, unresolved and clip gaps by reason, manifest warnings, `RESLICE_COMMAND.txt`, and every `"x.<ext>"` string in the script views and flows that the slice lacks — split into the episode's own (its dialogs and 3D scenes' scripts) and shared scripts, with whether the install has the file at all (GameVfs) and whether the slicer listed it "named, but not in this boot". An episode file the install has and the slice lacks is **broken** (a slicer gap: the walk-box and chore-texture lessons of Ep104).
- boot: the set config (`Episode - Number`, title, first script), the recap's `adv_previouslyOn*` copies (each with its `.fscene`), the shipped choice logs `generatedLog10<1..n-1>A/B`, and every persistent.prop logic key up to this episode as choice sets A and B leave it (PersistentLogic.lua's own walk, 5 game s after `bootEpisode`); a nil key is broken. Key names come from the scripts' strings and the earlier episode slices' `symbols.json`.
- census: unbound engine names the scripts call; the episode's own call sites go under "To check" (static: many are platform-guarded, e.g. IsUserSignedIn under IsPlatformXboxOne).
- menu: `GameSession.debugMenuEntries()`, then `episode_probe --scene --command --freewalk --combat` per entry (`bootDebugEntry`, as the launcher; into the scene's free walks, untimed choices and fights). Broken: a crash (non-zero exit, unhandled exception), runtime unbound names, ScriptErrors, no scene opened. Missing-file lines ("not in the slice") go under To check.
- newgame: `episode_probe --choices=A|B --lines --freewalk --combat` (+ `--prefer` from `tool/episode_check_hints.json` for puzzles the free-walk driver can't solve: Ep105's lava levers); scenes reached and where it stopped go under To check.
- The free-walk driver (episode_probe, since Ep107): **death** (Death.lua's screen: Enter → Death_OnButtonPress → SaveLoad_AutoLoad, the last checkpoint; a timed choice round taken since the last scene open before a death is answered from then on with its least-tried option); **Peek** (Peek.lua: the shown arrow keys as picks, held 0.5 s); **crafting** (the open recipe from Crafting_AddRecipe's list, laid out with Crafting_CursorSelect); play-mode voice lines (nags) aren't progress and `_amb_` exchanges (timed beats the player acts in) don't hold the driver back; a STALL needs 60 s with neither progress nor a new dialog chore (priority ≥ 9800).
- Since Ep108 (fix-ep108): the episode's **end** — a click on the end-of-episode splash popup (the offline stats notice), and the probe ends when the main menu opens (Game_EndEpisode after the credits; no driver Lua once the Menu project is in); **InventorySelection** stations (Down selects the next item, a click presents it); **free runs** (Chase_Move: A/D held to steer clear of the enabled `*fail*` triggers ahead). A dialog the scripts run that the slice lacks (`DlgRun: dialog … not in the slice`) is **broken**.
- A file the exe can't load (manifest reason "exe cannot load", e.g. Ep107 portalNetwork_16: a class GameApp.exe has no description for) is no slicer gap; it is listed under To check.

- Since 2026-10-31 (fix-seed1) every probe runs with a real `time()` seed (`episode_probe --seed`, default 1793318400); before, its `time()` was 0, which left the engine RNG stuck at 0, so the probes never took a random path (random idles, `math.random` picks).

**Output:** `report.md` (Broken, To check, then per-section detail) and `report.json`; each probe's own files under `menu/<nn_text>/`, `newgame/A|B/` (+ `.out`).

**How to apply:** for a new episode run it with `--reslice`, fix everything under Broken generally (slicer/runtime), rerun until Broken is empty, read To check (faithful absences are fine: say why), then hand the slice to the coordinator. Add a hint to `episode_check_hints.json` when a new game stops at a puzzle; don't write full routes. The tool doesn't do the real-time player run: do one short `--start=episode --choices=A --background=on` run yourself.
