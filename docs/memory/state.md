---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-11)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Every release since 0.2.0 is built by `release.yml` for macOS, Linux and Windows on x64 and arm64; 0.2.0 and newer find the next release themselves.
- The latest release is **0.4.4** (tag acad70bf7, published 2026-12-11, game folder format 6, engine prismarine10): kept draws (prismarine's retained rendering: the engine sends again the draws of a pass that did not change, from its records on Metal and Vulkan), texture tables for S1's pulled buckets (the Town Fair in about 120 buckets instead of 880), dense ids in the sim (agents, slots, property keys with per-key marks, scenes and clips by index).
- 0.4.3 (2026-12-10): prismarine9, static data in GPU-only memory. 0.4.2: prismarine8, Linux at the monitor's rate. 0.4.0 (2026-12-09, format 6): game content from data, variant layers.

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons, each split into its base and its male and female layers, packed into `<overlay>.zip` and `cooked.zip`, at **format 6** (migrated once on 2026-12-09, about 16 GB).
- D1 reference: `$MCSM_DATA/reference/d1/5b29b26c/`.
- Regression corpus: baseline ffcb4e60 (2026-12-11, 32 runs on the format-6 folder; the one before, 46a98b3b, is kept in `$MCSM_DATA/corpus/baseline-46a98b3b`). The check of ffcb4e60 against the old baseline gave 32 of 32 the same. The corpus takes half of the workstation's cores (`CORPUS_JOBS=8`). The workstation's `shared/game` is still at format 2.
- Engine release: prismarine13 (`engine-deb287481e3c-prismarine13`, [engine](../areas/engine.md)): prismarine10's kept draws (patches 0043, 0044), 0045 (a Vulkan compute pass's layouts per subresource), 0046 (Vulkan's optional features as engine bits, five synchronization hazards in Impeller's barriers) and 0047 (Vulkan's recycled command pools let go of their command buffers past 64). A GPU that cannot write R16G16B16A16_UNORM storage images is refused at start (the owner, 2026-12-11). The prismarine pin is 5e8bc1e.
- CI: `.github/workflows/release.yml` (bundles for all five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml` on every push to `main`. `release.json` is signed outside CI (`private/release/release-json.sh --repo=<worktree> --fetch --upload`) from a worktree detached at the tag, never from a checkout past it. A draft's download links answer 404, so its `release.json` is checked through the API before publishing. A tag's message is the notes, tagged with `--cleanup=verbatim` ([player](../areas/player.md) "Making a release"); the notes are in `$MCSM_DATA/release/<version>-notes.md`. The Mac gate does not run the Linux `test` job: check `gh run list` after a landing.

## In flight

The owner's order (2026-12-11); Lectern 0.4.5 ships only when the whole list is done.

- S2's local lights' shadow maps onto the pulled path, with pulled passes that keep their prepare while other draws are new ([spec](../superpowers/specs/2026-12-11-s2-pulled-draws-design.md)).
- prismarine11 and main on the owner's Windows tablet (Intel UHD 620): first-instance draws, the storage image formats, draw records, kept draws. AMD has no machine yet; only the Mac and the RTX 4060 Ti on Linux are checked.

## Next (in order)

- The rest of S2's draws outside the pulled passes (cinematic shadows' pre-Z, skinned cascade casters, the one-draw passes), as the spec defers them. The UI thread's record cost outside the engine (draws made new, GC).
- The process memory that still grows about 0.4 GB per menu and episode cycle outside the Dart heap ([perf](../areas/perf.md) open items).
- Ep201's snapshots do not round-trip byte for byte on main (300 frames after a read still match).
- `cookSeason` crashes on an episode folder without a manifest, which a failed `mergeEpisode` can leave ([pipeline](../areas/pipeline.md) open items).
- Migrate the workstation's `shared/game`. The S2 translator declares a float storage image `rgba32f` whatever its view (no warnings seen).

## Open for the owner

- The setup's step "Read from your game files" covers the whole slicing of an episode, which for Season Two is mostly compiling its shader bundles. Offered: a step of its own for the shaders, which needs a line from the tool when it starts them.
- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
