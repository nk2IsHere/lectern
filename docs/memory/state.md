---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2027-01-02)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- The whole game plays: S1's eight episodes and S2's five, each from a new game to the main menu, each compared with its exe scene by scene ([episodes](../areas/episodes.md), [s2](../areas/s2.md)). The game's UI is Flutter in S2's look through `mods/ui/`; HDR output is `mods/hdr/`.
- Production grade is reached. The player is Lectern, with a setup in the player, release bundles for macOS, Windows and Linux, an updater, and game folder migrations ([goals](goals.md)). Every release since 0.2.0 is built by `release.yml` for macOS, Linux and Windows on x64 and arm64; 0.2.0 and newer find the next release themselves.
- The latest release is **0.5.3** (published 2026-12-21, game folder format 7, engine prismarine18, prismarine pin 45ceefa): a session that the developer page starts in a run of the main menu, a game point or Last Checkpoint, keeps the start's `mainMenu`, and the pause menu's Main Menu shows Lectern's menu again, not the game's own.
- 0.5.2 (2026-12-21, game folder format 7, engine prismarine18, prismarine pin 45ceefa): the four stalls 0.5.1 left (the first save after a restore keeps the saved copies that still match, 93–97 to 29–32 ms at Ep205's switch; the property store grows in place in reserved address space, 34–55 ms to under 1 ms, Windows commits at a scene's open; the plan codec keeps the last plan's objects across a hidden scene and S2's emitters run on behind the pause menu, the close's record 19 to 4–6 ms; mesh heads decoded member by member on a worker and the warm-up's listing stopping inside an agent, Ep203's warm-up frames over 14 ms 52–69 to 31).
- 0.5.1 (2026-12-21, game folder format 7, engine prismarine18, prismarine pin 5f54688): the longest pauses in play cut (the property store grown in block copies, Fred Town's 500 ms pause gone; Ep205's montage switch from 1.4 s of slow frames to 0.25 s; cooked texture arrays read off the UI thread and uploaded in steps, Ep203's 82 ms warm-up frame 23 ms; saves that copy only changed sets, 94 to 22 ms at a switch; the slice seed for switch jobs; a switch's listing in chunks beside the UI's making ready) and the job pool's long-lived workers with time limits on every lock and wait.
- 0.5.0 (2026-12-20, game folder format 7, engine prismarine18): computation on the ECS store where it pays (poses mixed on workers, the frame written into the shared store by the tick, particles on columns, S1's looks kept when only texture keys move), with the frame's preparation about half of 0.4.11's in busy scenes on an RTX 3090 at 4K (the escape 6.9 to 3.1 ms, Sky City 7.2 to 3.1 ms) and the extraction a tenth; Frame Delivery in Settings, Graphics.
- 0.4.11 (2026-12-14, game folder format 7, engine prismarine17 with patches 0051, 0053 and 0054): the frame's CPU cut in heavy scenes (passes share one frame table of 4,096 places, the key light's caster sets culled in one dispatch, a change-driven S2 build, the root layer's render targets kept across frames on Linux and Windows; Beacon Town's free walk on the RTX under Linux from a frame gap of 12.3 to 8.3 ms), the Auto pacer judging a rate against the next slower one (Redstonia's courtyard at 40, not 30), the pad's own prompts in QTEs, S2's triggers, the build legend kept by a pad and Ep201's recap drawing again.
- 0.4.10 (2026-12-13, game folder format 7, engine prismarine15 with patch 0050, Windows Vulkan presenting FIFO): a presentation copy is rewritten only once the screen frames that painted it are drawn (a lagging raster thread showed older pictures, the Redstonia camera jumping back), the pacer holds a rate only while late steps are rare and goes up only with headroom, and the option Frame Rate Limit.
- 0.4.9 (2026-12-13, game folder format 7, engine prismarine14, prismarine pin 85bd76f): the frame pacer measures the display interval on the grid most gaps of a window share (one stray short gap had set the pace, the Redstonia intro's uneven camera), and S1's view test keeps render-scaled agents by their scaled spheres and skinned ones by their posed palette box (Ep102's title popped in half on screen).
- 0.4.8 (2026-12-13): a fix release after the owner's play on Windows with a PlayStation pad: the newest finished frame presented on Vulkan (prismarine's PresentOrder), the pad's own prompts again (the UI mod's PNG glyphs and stones load beside KTX2), S1's verbs show their face buttons, the crafting legend's buttons by pad, Start no longer closes the pause menu it opened, the Jesse picked in More Options plays, a playthrough's last save deleted frees its slot, the Developer page's Skip tab lists the game's own debug points first, an episode's end asks before the next, S1's weapon HUD shows the Lua's icons, the Previously On music stops, and the game's debug menu opens only with developer options.
- 0.4.7 (2026-12-13): our pause menu in play with Restore, Apply and Reset to Defaults; the cumulative slowdown of 0.4.6 fixed (one inline-vertex pack a frame); S1's recipe title, action cursor and Jesse's lean.
- 0.4.6 (2026-12-12, prismarine14, format 7): much less memory and allocation, smooth shadow edges, Interface and Game Anti-Aliasing.
- 0.4.5 (2026-12-12, prismarine13): flat memory across cycles, S2's local shadows pulled, Vulkan conformance.
- 0.4.4 (2026-12-11, prismarine10): kept draws, texture tables for S1's pulled buckets, dense ids in the sim.
- 0.4.3 (2026-12-10): prismarine9, static data in GPU-only memory. 0.4.2: prismarine8, Linux at the monitor's rate. 0.4.0 (2026-12-09, format 6): game content from data, variant layers.

## Live data

- `main` is pushed to origin (github.com/nk2IsHere/lectern, public) after every gate.
- The game folder `$MCSM_DATA/converted/game/` holds every episode of both seasons, each split into its base and its male and female layers, packed into `<overlay>.zip` and `cooked.zip`, at **format 7** (migrated from 6 on 2026-12-12: S1's scenes and schedules cooked again with the pools of their read vertex ranges, S1's cooked archives 3.04 → 1.56 GB, about 15 GB in all).
- D1 reference: `$MCSM_DATA/reference/d1/f8fb838a/` (smooth shadow edges).
- Regression corpus: baseline 7c700a19 (2026-12-14, S1's 32 runs on the format-7 folder). The check of 7c700a19 against ffcb4e60 gave 7 runs the same and 25 intended divergences: S1's free walk after a chore left the player off level (2b15ecc76) and the Previously On stop without its trigger (6cb7f0324). The corpus takes half of the workstation's cores (`CORPUS_JOBS=8`). The workstation's `shared/game` is still at format 2.
- Engine release: prismarine21 (`engine-deb287481e3c-prismarine21`, [engine](../areas/engine.md)): prismarine10's kept draws (patches 0043, 0044), 0045 (a Vulkan compute pass's layouts per subresource), 0046 (Vulkan's optional features as engine bits, five synchronization hazards), 0047 (Vulkan's recycled command pools trimmed), 0048 (the Linux and Windows embedders let go of free backing-store images) and 0049 (the root layer's sample count chosen at run time, the Interface Anti-Aliasing setting), 0050 (Windows' Vulkan swapchain presents FIFO with three images, `PRISMARINE_VK_PRESENT=mailbox` for an A/B; the owner, 2026-12-13), 0051 (the render passes of a frame share one frame table by version, of 4,096 places), 0052 (a Vulkan pass whose every draw is kept is sent from one secondary command buffer), 0053 (the Linux and Windows embedders keep their Vulkan backing stores across frames), 0054 (picture snapshots reuse their scratch targets), 0055 (the time at which the GPU finished a command buffer, which the runner's GPU times now end at), 0056 (pipeline states made on the engine's threads ahead of their first draw), 0057 (`Isolate.spawnUri` starts a compiled program, which mods with Dart are) and 0058 (Windows' folder of the Vulkan pipeline cache in UTF-8; a user name with a letter outside of ASCII ended Lectern at its start). A GPU that cannot write R16G16B16A16_UNORM storage images is refused at start (the owner, 2026-12-11). The prismarine pin is 11955c6.
- CI: `.github/workflows/release.yml` (bundles for all five targets and a draft release on a `v*.*.*` tag), `test.yml` and `lints.yml` on every push to `main`. `release.json` is signed outside CI (`private/release/release-json.sh --repo=<worktree> --fetch --upload`) from a worktree detached at the tag, never from a checkout past it. A draft's download links answer 404, so its `release.json` is checked through the API before publishing. A tag's message is the notes, tagged with `--cleanup=verbatim` ([player](../areas/player.md) "Making a release"); the notes are in `$MCSM_DATA/release/<version>-notes.md`. The Mac gate does not run the Linux `test` job: check `gh run list` after a landing.

## In flight

- **0.6.0** is the next release, and there is no 0.5.4 before it. It waits until Free Combat covers every fight, the
  bosses and the special fights included (the owner, 2026-12-31). A first draft of 2026-12-22 is deleted, unpublished. The
  release brings the mods that players add ([guide](../modding.md),
  [spec](../superpowers/specs/2026-12-21-player-mods-design.md)), the look, the four mods below and Free Combat. A test
  holds each version to the data folder of 0.5.3: its mods, options, save and game folder.
- Four mods come with Lectern beside the look and the UI, on main and in no release. **Original Game Fixes** (`mods/fixes`,
  on by default) corrects more than eighty faults of the shipped games: jumps and snaps, sounds and lines that were cut or
  never played, prompts and verbs outside of the frame, clouds, glass and shadows. Seven rules in the engine and records in
  `chores.yml` do it, and with the mod off every run is the shipped one. **Story Mode Extras** (`mods/extras`, off by
  default) has 27 wishes of the owner, a switch for each ([runtime](../areas/runtime.md), [quirks](../quirks/README.md)).
  The autopilot played the new games of both seasons and 25 fights and chases with and without the first one.
  The **Flowchart** (`mods/flowchart`) and the **Dialog Log** (`mods/dialog_log`), both on by default, are the former
  examples ([design](../superpowers/specs/2026-12-22-story-mods-design.md)). The store keeps every save for them, so a
  choice plays again in a copy of the playthrough.
- **Free Combat** (`mods/combat`, off by default, on main and in no release) replaces the game's fights with fights by
  Minecraft's rules: free steps, a camera behind Jesse, a sword with a cooldown, shield, bow, dodge and parry, in the HUD
  of Season Two ([design](../superpowers/specs/2026-12-29-combat-design.md), [runtime](../areas/runtime.md)). On main are
  its first seven fights. All 32 fights of both seasons have a version on the branch `fights-all`: the ordinary ones with
  a crowd that has targets of its own, friends who go down and are helped up, blocks and the music of each place, and the
  bosses and special fights. The owner has approved the duels, the ghasts of the train, the witch, the spiders, the swings
  and the music. In rework after the owner's notes: the prismarine soldier, the snow golem, the big ghast, the magma golem,
  the giant and the snowman. Then come the difficulty of the bosses and the landing, which needs D1 and the corpus, as
  Lectern itself changes too. Fights that are prompts alone stay as they are.
- **Mods as programs of their own** ([design](../superpowers/specs/2026-12-30-compiled-mods-design.md)). A mod in Dart is
  compiled alone and starts inside Lectern, so our mods leave the executable and others can write such mods. On main:
  HDR, Vibrant Visuals and Free Combat as such programs, mods by others behind a warning, the drawing of a program on
  the screen, the [guide](../modding.md) with two examples and the kit `lectern_mod` under the MIT licence. Checked on
  macOS, Linux and on a Windows tablet. No form of these mods is inside Lectern any more, and the look's old editor is
  gone. The interface stays in Lectern (the owner, 2026-12-31), and a mod can replace more of its screens. A design
  only: updates of our mods without a new Lectern. Unchecked: HDR on a display with HDR, the replaced screens on Windows
  and Linux.
- The Vibrant Visuals look (`mods/vibrant`, [look](../areas/look.md)) is on main, off by default and in no release. Every
  scene of both seasons is lit as the environment that it is: its place, its hour and its story choose the light, the
  shade and the air, and the original gives one signature colour at most ([decisions](decisions.md)). Each was seen at
  up to six moments. The storm, the Colossus and other turns of the story have values of their own (cases). The owner tunes moods in the player's editor and tests builds on Linux and the Mac. Open: the GPU time of
  the smoke and of the lamps' light, the Far Lands, the slowest frames of the towns and presets, all before a release.
  Its first run no longer stalls in play on Linux and is unchecked elsewhere.
- The owner plays 0.5.3 on Linux and Windows with a PlayStation pad; a profile of the Redstonia intro and the Nether transition on their RTX at 4K is planned (perf.md open items).
- The spec of GPU occlusion culling, a draft on the branch `fix-occl`: it expects GPU time only (0.2–1.0 ms of S2's main pass on the M2 Pro) and starts with a census of hidden draws.

## Next (in order)

- Free Combat to its end, in this order: the six bosses in rework, Jesse's head that tips to the shoulder in all fights, the
  difficulty of the bosses, builds for the owner, the landing. Then the long tests and the release 0.6.0.
- Mods, in the order of [goals](goals.md): the player scripts by their [spec](../superpowers/specs/2026-12-22-player-scripts-design.md) are on main and in no release. The open checks ([player](../areas/player.md) "Not checked") are left of them. The wishes for the games follow, each as an option of Story Mode Extras.
- Occlusion culling of hidden draws in the heavy scenes, after its census (Town Fair, Fred Town, Ep103's lab), our addition over the exe, with the picture unchanged (the owner, 2026-12-13).
- The rest of S2's draws outside the pulled passes (cinematic shadows' pre-Z, skinned cascade casters, the one-draw passes), as the spec defers them. The UI thread's record cost outside the engine (draws made new, GC).
- A closed session's shader shards stay registered in the engine (about 5 MB a cycle on the RTX, under 1 MB on the Mac): an engine patch ([perf](../areas/perf.md) open items).
- AMD graphics are unchecked, as is a first setup on a fresh computer per OS; the migrations' parallel runs are unchecked on a real folder below format 6.

## Open for the owner

- The setup's step "Read from your game files" covers the whole slicing of an episode, which for Season Two is mostly compiling its shader bundles. Offered: a step of its own for the shaders, which needs a line from the tool when it starts them.
- A NaN that engine code pushes into Lua keeps its CPU's sign (`-nan(ind)` on x64, `nan` on arm64): an open item in [runtime](../areas/runtime.md) by the owner's choice, until a route shows one.
