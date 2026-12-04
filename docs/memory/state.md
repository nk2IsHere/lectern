---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-02)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)).
- mcsm is a prismarine project ([plan](../superpowers/specs/2026-11-24-prismarine-project-plan.md)): every generic part lives in prismarine (`~/Desktop/prismarine`), used through a pin; both seasons draw through one builder; one game folder holds both seasons; the player is a prismarine app.
- The game's UI is Flutter in S2's look ([design](../superpowers/specs/2026-11-29-flutter-ui-design.md), [menus](../superpowers/specs/2026-11-30-menu-ux-design.md)), through the mod `mods/ui/`: the game-wide main menu with tabbed pages (settings, saves with previews, Your Choices, credits with About and licences, an episode's More Options with the Jesse of a new playthrough), the pause menu, dialog and choices, subtitles, notifications, the play screens. The owner's menu and in-play notes of 2026-12-01 are on the branches `ui-notes` and `ui-notes2` (not landed): they wait for the owner's picks (the episode page at narrow window shapes, the meter's green, S2's two-row choices, the Debug tab's visibility, S1's timed-key pointer and empty inventory cells).
- HDR output is the build-time mod `mods/hdr/` (off by default, a three-step setup; [design](../superpowers/specs/2026-12-01-hdr-output-design.md)), on macOS, Windows and Linux.
- Streaming steps 1 and 2 are live ([design](../superpowers/specs/2026-12-01-streaming-design.md)): the cooked preload schedule, and the player keeping up to two scenes ready ahead by it while memory allows.
- Female Jesse plays from an `ep<n>_female` overlay; none is in the live game folder yet (proven on Ep101 and Ep201 in an agent's folder).

## Live data

- `main` is pushed to origin after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every live episode: the seasons `s1` and `s2` and each episode beside them (`ep101` … `ep108`, `adv_forestTreehouse`, `ep201` … `ep205`, `adv_orderHallTreasureRoom201`) with each episode's female overlay (`ep101_female` …), each an overlay packed into its data archive `<overlay>.zip` and `cooked.zip` beside its `metadata.yml` (32 GB, the same bytes on the Mac and the workstation); the player and every tool read it through `sliceGameFile` and `sliceEntries`, either form ([pipeline](../areas/pipeline.md) "The game folder"). `mcsm game update --check` says whether a slicer change made any part stale; a refresh goes through `mcsm game copy` and `mcsm game take`, a remake through `mcsm game remake`.
- D1 reference: `$MCSM_DATA/reference/d1/9dc8a6d6/` (the game folder's treehouse with the UI mod live and S1's notification sound; captures draw the Flutter UI layer; [testing](../areas/testing.md)).
- Regression corpus: baseline 46a98b3b (2026-12-01, 32 runs). Every landing since keeps the fingerprints it checks the same (D1 and the agents' route fingerprints); one corpus run follows the UI notes' landing.
- Engine release: prismarine7 (`engine-deb287481e3c-prismarine7`: 0040, unread uniform blocks out of the layout; prismarine6's with arm64 impellerc, shader_lib and font-subset in the Linux and Windows arm64 archives; 0039, specialization constants for a flutter_gpu render pipeline, on prismarine4's patches: prismarine2's held early mark, old-space rounds and HDR surfaces on macOS, Windows and Linux; 0035, which lets HDR draw on Windows and Linux; 0036–0038, which present Linux frames on Wayland straight from the raster thread at the display's own scale), a release and a debug archive for each of the six targets, so debug builds and the gate's integration test run on the patched engine ([engine](../areas/engine.md)); Flutter's own engine is refused by the player.
- CI: paused; the local gate is the only check. The gate starts a short macOS player test, so it waits while the owner plays.

## Where performance stands ([perf](../areas/perf.md))

- The Mac (16 GB, in swap), the owner's Ep205 route: footprint median ~4.9–5.1 GB, peak 7.3–8.0; switch holds about 1–1.5 s, mostly the open's own sim ticks; cuts a median ~60 ms.
- The workstation (RTX 4060 Ti) on the owner's 4K HDR TV at GNOME's 1.25 scale: prismarine4 renders at the display's own scale and GTK no longer paints each frame; headless at that scale the menu runs 59.4 frames a second and Ep201's 3D pictures 54 a second. Not yet seen on the TV itself; stable 60 at 4K is not reached (the UI isolate, the workers and the GPU are next). Cold reads from the spinning disk make Ep201's first switch 16.9 s against 3 s warm.
- With two scenes ready ahead, Ep201's end key art holds 1.0–2.2 s (2.6–4.2 before) at about 0.6 GB more memory.

## Next (in order)

- The owner's picks for the UI notes, then landing `ui-notes` and `ui-notes2`, then one corpus run for the whole batch (the corpus is baselined again then).
- Overlays packed into archives: its design (`docs/superpowers/specs/2026-12-02-overlay-archives-design.md` on the branch `archives`) waits for the owner's decisions; then the workstation's disk measured, then implementation.
- The Linux build on the TV, then the owner's Windows boot of the workstation for a native Windows check.
- Female overlays for every episode (a pipeline job of about 1.5–2.4 GB an episode).

## Open for the owner

- The UI notes' picks and the archives' nine decisions (above).
- `kernel.perf_event_paranoid` on the workstation back to 4 after profiling.
- A hand check of mouse aiming, and a physical-pad check, on the owner's machines.
- Decided 2026-11-23, recorded here so they aren't asked again: the private repo stays local for now (no GitHub remote); the Windows VMs' password is left as it is (the VMs listen on the workstation's localhost only); VM 2 (the Windows build VM) stays and is stopped between builds.
