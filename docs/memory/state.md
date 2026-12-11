---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-10)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Every release since 0.2.0 is built by `release.yml` for macOS, Linux and Windows on x64 and arm64; 0.2.0 and newer find the next release themselves.
- The latest release is **0.4.3** (tag 5df2c2af4, published 2026-12-10, game folder format 6):
  - Engine prismarine9: static vertex, index and uniform data in GPU-only memory, uploaded through staging copies. Without Resizable BAR the host-visible heap is 256 MB, and S2's scenes overflowed it into system memory (Ep104's chasm about 20 fps before, 65 after, on an RTX 4060).
  - The overnight speed rounds on the slowest scenes, and the render scale that changed the world in place.
- 0.4.2 (2026-12-10): prismarine8, where Linux follows the monitor's refresh rate; crafting previews, choice rows and water. 0.4.1 (2026-12-09): the pacer after the pause menu, S1's draw batching.
- 0.4.0 (2026-12-09, format 6): game content from data (`mods/base/`, the `game_names` lint), variant layers (`ep101` base with `ep101_male` and `ep101_female`), stages from minute one, the renderer leak on every return to the menu.

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons, each split into its base and its male and female layers, packed into `<overlay>.zip` and `cooked.zip`, at **format 6** (migrated once on 2026-12-09, about 16 GB).
- D1 reference: `$MCSM_DATA/reference/d1/5b29b26c/`.
- Regression corpus: baseline 46a98b3b (2026-12-01). The checks of 888294d9 (0.4.0) and 66caba2b (0.4.3) gave 32 of 32 runs the same. The runs note slices changed since the baseline, so a rebaseline is due. The workstation's `shared/game` is still at format 2.
- Engine release: prismarine10 (`engine-deb287481e3c-prismarine10`, prismarine9 with kept draws: patches 0043 and 0044, [engine](../areas/engine.md)). The prismarine pin is ba71f45.
- CI: `.github/workflows/release.yml` (bundles for all five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml` on every push to `main`. `release.json` is signed outside CI (`private/release/release-json.sh --repo=<worktree> --fetch --upload`) from a worktree detached at the tag, never from a checkout past it. A draft's download links answer 404, so check its assets through the API before publishing. A tag's message is the notes, tagged with `--cleanup=verbatim` ([player](../areas/player.md) "Making a release"); the notes are in `$MCSM_DATA/release/<version>-notes.md`. The Mac gate does not run the Linux `test` job: check `gh run list` after a landing.

## In flight

The owner's order for speed (2026-12-10): no more rounds of profiling and fixing; the structure changes, each spec first ([perf](../areas/perf.md)).

- Integer ids: our own dense indices for names in the sim, the builder and the runner; Telltale's symbols and CRCs only at the edges; the order of anything that changes results kept. Spec `docs/superpowers/specs/2026-12-10-integer-ids-design.md`.
- The UI thread's recording cost, and what the engine needs for retained rendering (recorded command buffers submitted again, only changed bindings updated) and then GPU-driven drawing.

## Next (in order)

- Retained rendering, then GPU-driven drawing, after integer ids.
- The owner tries prismarine9 on Windows, AMD, Intel and arm64 hardware; only the Mac and the RTX 4060 on Linux are checked.
- The process memory that still grows about 0.4 GB per menu and episode cycle outside the Dart heap ([perf](../areas/perf.md) open items).
- Ep201's snapshots do not round-trip byte for byte on main (300 frames after a read still match).
- `cookSeason` crashes on an episode folder without a manifest, which a failed `mergeEpisode` can leave ([pipeline](../areas/pipeline.md) open items).
- Rebaseline the corpus on the format-6 folder; migrate the workstation's `shared/game`.

## Open for the owner

- The setup's step "Read from your game files" covers the whole slicing of an episode, which for Season Two is mostly compiling its shader bundles. Offered: a step of its own for the shaders, which needs a line from the tool when it starts them.
- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
