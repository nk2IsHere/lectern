---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-09)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Every release since 0.2.0 is built by `release.yml` for macOS, Linux and Windows on x64 and arm64; 0.2.0 and newer find the next release themselves.
- The latest release is **0.4.0** (tag at main 11587e0e8, published 2026-12-09, game folder format 6):
  - Game content from data: `mods/base/` (seasons, builds, slices, variants, starts, estimates, settings rows) and the UI mod's `menu.yml`, merged over mods; the `game_names` lint refuses season and episode literals in code.
  - Variant layers: an episode is a base (`ep101`, not playable) and a layer per option (`ep101_male`, `ep101_female`), about 55 % of the space; format 6's split migrates without installs.
  - Stages that use idle tasks from minute one, crash-safe staging.
  - The renderer leak on every return to the menu, the bounded run records.
  - Mouse Sensitivity, in the menu and in play.
  - Wayland pointer lock.
  - S1's episode art at 3840 by 2160.
  - The episode card click while an episode converts.
  - The Windows file replace and process tree.
- 0.3.0 (2026-12-08, format 4): KTX2 only, overlay fingerprints and Import Episodes, the menu before the first episode, play as soon as a first episode is ready. Folders converted before 0.2.5 stay unbalanced (the owner, 2026-12-08).

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons, each split into its base and its male and female layers, packed into `<overlay>.zip` and `cooked.zip`, at **format 6** (migrated once on 2026-12-09, about 16 GB).
- D1 reference: `$MCSM_DATA/reference/d1/5b29b26c/`.
- Regression corpus: baseline 46a98b3b (2026-12-01). The check of main 888294d9 on 2026-12-09 gave 32 of 32 runs the same. The workstation's corpus folder was synced from the format-6 Mac folder; its runs note slices changed since the baseline, so a rebaseline is due. The workstation's `shared/game` is still at format 2.
- Engine release: prismarine7 (`engine-deb287481e3c-prismarine7`, [engine](../areas/engine.md)). The prismarine pin is 8a89c1c.
- CI: `.github/workflows/release.yml` (bundles for all five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml` on every push to `main`. `release.json` is signed outside CI (`private/release/release-json.sh --fetch --upload`) from the main checkout at the tag. A tag's message is the notes, tagged with `--cleanup=verbatim` ([player](../areas/player.md) "Making a release"); the notes are in `$MCSM_DATA/release/<version>-notes.md`. The Mac gate does not run the Linux `test` job: check `gh run list` after a landing.

## In flight

- Nothing.

## Next (in order)

- The owner tries 0.4.0 on Windows: memory stays flat through menu and episode cycles, an S2 conversion, Pause and Stop in the setup, the selection at a display scale of 125 %. Not checked anywhere: a real gamepad on the in-play rows, the in-play rows on the Mac and Windows.
- The process memory that still grows about 0.4 GB per menu and episode cycle outside the Dart heap ([perf](../areas/perf.md) open items).
- `cookSeason` crashes on an episode folder without a manifest, which a failed `mergeEpisode` can leave ([pipeline](../areas/pipeline.md) open items).
- Rebaseline the corpus on the format-6 folder; migrate the workstation's `shared/game`.
- The synchronous reads of game files in the asset paths, an audit after the shader work ([perf](../areas/perf.md) open items).

## Open for the owner

- The setup's step "Read from your game files" covers the whole slicing of an episode, which for Season Two is mostly compiling its shader bundles. Offered: a step of its own for the shaders, which needs a line from the tool when it starts them.
- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
