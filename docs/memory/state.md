---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-30)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)).
- mcsm is a prismarine project and the plan for it is done ([plan](../superpowers/specs/2026-11-24-prismarine-project-plan.md)):
  - every generic part lives in prismarine (`~/Desktop/prismarine`), which mcsm uses through a pin;
  - both seasons draw through one builder over a season's pass set, our own programs and one pulled path for every mesh pass ([one builder](../superpowers/specs/2026-11-24-one-builder.md));
  - one game folder holds both seasons;
  - the player is a prismarine app that a fresh computer with the installs makes and runs with one command.
- The game's UI is moving to Flutter in S2's look ([design](../superpowers/specs/2026-11-29-flutter-ui-design.md), [plan](../superpowers/specs/2026-11-29-flutter-ui-plan.md)): the `ui_*` scenes keep running hidden in the sim and Flutter draws the screens from them through PrismUI's bindings; the mod `mods/ui/` (in git, our files only) is live through the game folder's `ui.yml`. Landed: the foundation, the S2 theme kit, the game-wide main menu (it replaces the launcher for players; `--launcher` keeps the developer one), dialog and choices, subtitles, notifications, the pause menu, the play screens, the presentation scenes. Fingerprints are the same with and without the mod. Paused 2026-11-30 (owner) during U6: landed through 383b71620 (S1 and S2 real-time fixes, menus, reticle, captures with the UI layer, the fade, the polish list; D1 reference a79d23e5); waiting on g1 in the coordinator's worktree: U6b's S2 fixes rebased with U6f's last docs (D1 will differ in the subtitle band: S1's subtitles get their dark box, then D1 is taken again); not done: U6g's whole-game run from the main menu (stopped), S1 dialog boxes in S2's layout (owner, 2026-11-30).
- The owner's playtest of S2's Ep203–205 (2026-11-21/22) and its fix phase are closed; every note is fixed, proven faithful (a quirk in [docs/quirks](../quirks/README.md)) or an open item in its area doc.

## Live data

- `main` is pushed to origin after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every live episode: the seasons `s1` and `s2` and each episode beside them (`ep101` … `ep108`, `adv_forestTreehouse`, `ep201` … `ep205`, `adv_orderHallTreasureRoom201`), each an overlay with its `metadata.yml`, its cooked data in `cooked/`; the player and every tool read it through `sliceFile` ([pipeline](../areas/pipeline.md) "The game folder"). `mcsm game update --check` says whether a slicer change made any part stale; a refresh goes through `mcsm game copy` and `mcsm game take`, a remake through `mcsm game remake`.
- D1 reference: `$MCSM_DATA/reference/d1/9dc8a6d6/` (the game folder's treehouse with the UI mod live and S1's notification sound; captures draw the Flutter UI layer; [testing](../areas/testing.md)).
- Regression corpus: baseline acbc355c (2026-11-27); main e9833020 checked against it on 2026-11-29, 32 runs the same. With the UI mod live a session refuses snapshots taken without it, so the corpus replays from the start until it is baselined again; the UI's plan ends with one corpus run (U6). One big run follows the end of a phase of work.
- Engine release: prismarine4 (`engine-deb287481e3c-prismarine4`: prismarine2's held early mark, old-space rounds and HDR surfaces on macOS, Windows and Linux; 0035, which lets HDR draw on Windows and Linux; 0036–0038, which present Linux frames on Wayland straight from the raster thread at the display's own scale), a release and a debug archive for each of the six targets, so debug builds and the gate's integration test run on the patched engine ([engine](../areas/engine.md)); Flutter's own engine is refused by the player.
- CI: paused; the local gate is the only check. The gate starts a short macOS player test, so it waits while the owner plays.

## Where performance stands (the owner's Ep205 route, the 16 GB Mac in swap; [perf](../areas/perf.md))

- Memory: footprint median ~4.9–5.1 GB and peak 7.3–8.0; the run trace logs memory once a second.
- Switch holds: about 1–1.5 s (mostly the open's own sim ticks); cuts a median ~60 ms; the run trace times every hold (`switch` events).
- S2's main pass draws merged and pulled; its extra GPU cost on the Mac is accepted and cut later.
- The snapshot shadow is a development tool that costs ~0.8 GB; playable builds won't run it ([decisions](decisions.md)).

## Next (in order)

- Running: the menus' layout ([spec](../superpowers/specs/2026-11-30-menu-ux-design.md): main menu, settings with tabs, list and panel, pause, our own brightness with its setup); S2's notification sound in S1; the whole-game run from the main menu, on the workstation.
- Then: crowd shots' draws built ahead; the engine patch that keeps an early mark through the VM's own finalize (prepared; the owner publishes); the menus' remapping and 3D backdrops; what the whole-game run finds; one corpus run; the owner's playtest.
- After the UI: HDR output ([goals](goals.md)), designed first; then the production goals.
- Open items worth a later round, each in its area doc: the scene open's sim ticks, the end-of-episode key art's listing speed, the build isolate's per-light kept slots, S2 overlays on the wall clock.

## Open for the owner

- A hand check of mouse aiming, and a physical-pad check, on the owner's machines.
- Decided 2026-11-23, recorded here so they aren't asked again: the private repo stays local for now (no GitHub remote); the Windows VMs' password is left as it is (the VMs listen on the workstation's localhost only); VM 2 (the Windows build VM) stays and is stopped between builds.
