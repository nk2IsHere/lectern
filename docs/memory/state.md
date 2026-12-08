---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-12-07)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). The latest release is **0.3.0** (main 594491d62, game folder format 4): the conversion speedup, textures as KTX2 only, overlay fingerprints and Import Episodes, the menu before the first episode, play as soon as a first episode is ready, and the balance in its own run. Folders converted before 0.2.5 stay unbalanced (the owner, 2026-12-08: no offer to balance them). Every release since 0.2.0 is built by `release.yml` for macOS, Linux and Windows on x64 and arm64. 0.1.0 predates the updater, so its testers fetch a release by hand; 0.2.0 and newer find the next release themselves.
- The releases of 2026-12-07: 0.2.0; 0.2.1 (Window Mode, Season Two's shader cook in the compiled tool, the setup's truthful Conversion tab); 0.2.2 (the menu opened during a conversion draws right, Settings, Game leads back to the setup, Master Volume and Music Volume apply in the setup and the menu); 0.2.3 (the macOS crash at the switch from Borderless to Windowed). 0.2.4 (Linux: sound through PulseAudio, which PipeWire also serves, and ALSA's default device alone without a server; the crash after minutes in the menus from libjack's leaked thread-local storage keys; the output devices by their names; each sound output opens once). The `pulseaudio` crate is vendored in prismarine with TrueHD and DTS-HD added; the owner keeps that patch to us for now.
- The engine work is on `main` (2026-12-07): the one shader set, conversion in minutes and one engine for both seasons ([decisions](decisions.md)), with format 2 of the game folder and `game update --jobs`, which migrates or makes several episodes at once and runs the seasons' steps side by side.

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public since 2026-12-07) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons with each female overlay, packed into `<overlay>.zip` and `cooked.zip` (25 GB), at **format 2**. It was migrated once on the workstation and its S2 programs cooked again with the fixed cook. The copy at format 1 was deleted with the owner's leave (2026-12-07).
- D1 reference: `$MCSM_DATA/reference/d1/5b29b26c/` (9dc8a6d6's frames but the 21 s frame's notification icon edges, from the menu pictures' mipmaps).
- Regression corpus: baseline 46a98b3b (2026-12-01). One corpus run of the whole engine work comes next; its expected changes are in `$MCSM_DATA/evidence/oneengine/notes.md`. The workstation's shared game folder is at format 2 (the old one at `shared/game-format1`); its corpus data is still at format 1.
- Engine release: prismarine7 (`engine-deb287481e3c-prismarine7`, [engine](../areas/engine.md)). It adds 0040, which leaves unread uniform blocks out of a pipeline's layout, on prismarine6 (arm64 impellerc, shader_lib and font-subset in the Linux and Windows arm64 archives), prismarine5 (0039, specialization constants) and prismarine4's patches. There is a release and a debug archive for each of six targets.
- CI: `.github/workflows/release.yml` (bundles for all five targets and a draft release on a `v*.*.*` tag; only a run started by hand may leave arm64 out), `test.yml` and `lints.yml`. `test` and `lints` run on every push to `main`, `release` on a pushed tag or by hand. The repository has no `LECTERN_RELEASE_KEY` secret, so `release.json` is signed outside CI (`private/release/release-json.sh --fetch --upload`), from the main checkout at the tag, as soon as the draft exists and before the owner publishes. A tag's message is the notes: tag with `--cleanup=verbatim` so git keeps their `##` headings ([player](../areas/player.md) "Making a release"). The notes of each release are in `$MCSM_DATA/release/<version>-notes.md`.
- The workstation's `/dev/kvm` is open to every local user through a udev rule (2026-12-04), so the build VM `mcsm-win2` starts without the console session.

## In flight

- Nothing; the next steps follow.

## Next (in order)

- The owner tries 0.2.3 on a fresh computer per OS. Not yet checked in a real player: the volumes by ear (the setup's sliders, the menu at a low Music Volume, no moment of full volume when S1's menu scene starts) and macOS Fullscreen by hand (Settings, Display; Control-Command-F; the green button) ([player](../areas/player.md) open items).
- `game update`'s balance runs in a run of its own, plans from the archives' indexes and closes replaced archives: a first conversion on the workstation took 85.2 minutes (0.2.4: 106). Left: a timed run with the plan's archives closed ([player](../areas/player.md) open items).
- One corpus run of the engine work, the workstation's shared game folder and corpus data at format 2.
- The setup's space figures for parallel conversions ([player](../areas/player.md) open items).
- The synchronous reads of game files in the asset paths, an audit after the shader work ([perf](../areas/perf.md) open items).

## Open for the owner

- Choices made for 0.2.2 that the owner may change: S1's title as the brightness screen's logo while Season Two is not converted, and the Game Folder row's "Converting 50 %" and Continue button in Settings, Game.
- The setup's step "Read from your game files" covers the whole slicing of an episode, which for Season Two is mostly compiling its shader bundles (12 to 58 minutes an episode on the Mac). Offered: a step of its own for the shaders, which needs a line from the tool when it starts them.

- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
