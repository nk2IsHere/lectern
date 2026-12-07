---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-07)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Releases 0.1.0 (2026-12-04) and 0.2.0 (2026-12-07, built by `release.yml` for macOS, Linux and Windows on x64 and arm64) are published. 0.1.0 predates the updater, so its testers fetch 0.2.0 by hand; 0.2.0's updater finds the next release itself.
- The engine work is on `main` (2026-12-07): the one shader set, conversion in minutes and one engine for both seasons ([decisions](decisions.md)), with format 2 of the game folder and `game update --jobs`, which migrates or makes several episodes at once and runs the seasons' steps side by side.

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public since 2026-12-07) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons with each female overlay, packed into `<overlay>.zip` and `cooked.zip` (25 GB), at **format 2**. It was migrated once on the workstation and its S2 programs cooked again with the fixed cook; the folder at format 1 stays at `converted/game-format1` until the owner has played on the new one.
- D1 reference: `$MCSM_DATA/reference/d1/9dc8a6d6/` (identical on format 2).
- Regression corpus: baseline 46a98b3b (2026-12-01). One corpus run of the whole engine work comes next; its expected changes are in `$MCSM_DATA/evidence/oneengine/notes.md`. The workstation's shared game folder is at format 2 (the old one at `shared/game-format1`); its corpus data is still at format 1.
- Engine release: prismarine7 (`engine-deb287481e3c-prismarine7`, [engine](../areas/engine.md)). It adds 0040, which leaves unread uniform blocks out of a pipeline's layout, on prismarine6 (arm64 impellerc, shader_lib and font-subset in the Linux and Windows arm64 archives), prismarine5 (0039, specialization constants) and prismarine4's patches. There is a release and a debug archive for each of six targets.
- CI: `.github/workflows/release.yml` (bundles for five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml`. `test` and `lints` run on every push to `main`, `release` on a pushed tag or by hand. The repository has no `LECTERN_RELEASE_KEY` secret, so `release.json` is signed outside CI (`private/release/release-json.sh --fetch --upload`).
- The workstation's `/dev/kvm` is open to every local user through a udev rule (2026-12-04), so the build VM `mcsm-win2` starts without the console session.

## In flight

- Nothing; the next steps follow.

## Next (in order)

- The owner's fresh computer per OS on 0.2.0.
- A first conversion makes each new season from its first episode, one season after the other, before `--jobs` works on the rest; the two seasons could start side by side ([player](../areas/player.md) open items).
- One corpus run of the engine work, the workstation's shared game folder and corpus data at format 2.
- The setup's space figures for parallel conversions ([player](../areas/player.md) open items).
- The synchronous reads of game files in the asset paths, an audit after the shader work ([perf](../areas/perf.md) open items).

## Open for the owner

- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
