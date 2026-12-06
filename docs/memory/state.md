---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-04)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Release 0.1.0 is published (2026-12-04) with the macOS `.dmg`, the Windows zip (built and checked in a VM without a GPU) and the Linux AppImage and tarball. 0.1.0 predates the updater, so its testers fetch 0.2.0 by hand.
- The engine work is in progress: the one shader set and conversion in minutes. One engine for both seasons is done on `fix-oneengine-c` and lands with the shader set ([decisions](decisions.md) "One engine").

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, private) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons with each female overlay, packed into `<overlay>.zip` and `cooked.zip` (32 GB), at **format 1**. It stays at format 1 until the shader work lands (see In flight).
- D1 reference: `$MCSM_DATA/reference/d1/9dc8a6d6/`.
- Regression corpus: baseline 46a98b3b (2026-12-01). The gates since then flagged that the corpus tool's program changed; one corpus run comes after the shader work lands.
- Engine release: prismarine7 (`engine-deb287481e3c-prismarine7`, [engine](../areas/engine.md)). It adds 0040, which leaves unread uniform blocks out of a pipeline's layout, on prismarine6 (arm64 impellerc, shader_lib and font-subset in the Linux and Windows arm64 archives), prismarine5 (0039, specialization constants) and prismarine4's patches. There is a release and a debug archive for each of six targets.
- CI: `.github/workflows/release.yml` (bundles for five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml`. They don't run while the repository is private; the local gate is the check until then.
- The workstation's `/dev/kvm` is open to every local user through a udev rule (2026-12-04), so the build VM `mcsm-win2` starts without the console session.

## In flight

- **The one shader set**, plan steps C5 to E3, done on the long-lived branch `fix-shaders-next` (worktree `data/work/src-shaders-next`, its clones in `data/work/slice-shaders-next`, both marked `.in-use`).
  - It holds every format change as one step, format 1 to 2: B4's materials, C4, C5 and the recook of both seasons' programs.
  - Every S2 draw takes an effect of the app or a library form of the episode's cook (E1): no slice holds a program, a census over the owner's long routes of every S2 episode finds no draw without an effect, every lightmap and Enlighten draw over every frame of those routes takes a cooked batch. The frames and the speed equal main on the Mac and the RTX (E1's bench, E3's switch holds with the app's draws made ready ahead): Ep205's tower office, slower at first, holds as on main or shorter since the quiet after a switch starts at the switch's frame. S1's programs are effects of the app (D1).
  - Format 2's step refreshes S2's materials and shaders and recooks its programs, remakes S1's episodes (one engine, below) and balances each season after its episodes, whose archive is written again: on clones of the live folder an S2 episode's archives fall from 1.2 to 0.4 to 0.5 GB and S1's overlays lose 13 to 27 MB.
  - E2's full sweep of the five S2 episodes' shipped stages ran on the Mac: every difference is in a recorded class. The one real difference it found, a cloth surface's sheen colour in the library forms, is fixed. goals.md's two shader goals are in decisions.md.
  - Handover notes: `$MCSM_DATA/evidence/shaders/e2b/notes.md` and before it `e2/`, `e1/`, `d1/`, `c5q/` to `c5m/`.
  - Next: the landing with the one live migration, then the corpus run.
  - The owner's live folder is migrated once, when the branch lands for 0.2.0, with an APFS clone as the fallback.
- **One engine for both seasons**: C1, C2, E1 and E2 without the corpus are done on `fix-oneengine-c` (on `fix-shaders-next`), which the coordinator folds in. Format 2's S1 step becomes one remake of S1's episodes (the slices walk the preload packages, carry the Lua-named overlays and write the font pages as textures) and drops the S1 season's texture `.json` files. Handover notes: `$MCSM_DATA/evidence/oneengine/notes.md`. The episode checks and the corpus run at the landing.

## Next (in order)

- The shader set to its end, then the one live migration, `fix-shaders-next` landed, one corpus run, and release 0.2.0 from a tag once the repository is public.
- The owner's fresh computer per OS on 0.2.0.
- The synchronous reads of game files in the asset paths, an audit after the shader work ([perf](../areas/perf.md) open items).

## Open for the owner

- Making the repository public and turning on GitHub Actions. The history holds machine names and the VMs' password; the owner judged that fine (2026-12-04).
- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
