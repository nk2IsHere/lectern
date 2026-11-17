---
name: state
description: Where mcsm is now, on one page — phase, live data, in flight, next, open owner decisions; rewritten on every landing that changes it
type: project
---

# State (2026-11-17)

Rewrite this page when a landing changes what is live or in flight; never append to it.

## Phase

- S1 is done: all eight episodes play from a new game to the main menu, and every reported bug is fixed or proven faithful.
- The restructure ([design](../superpowers/specs/2026-11-02-restructure-design.md)) is done: docs, lint, every package group split and commented; the size and comment checks are strict everywhere, and the oracle harness reads its addresses from per-exe data files.
- S2 is under way: the survey, the S2 exe harness (S2b) and Enlighten's research and design (S2h phase 1) are done; Enlighten is complete short of shading (materials, probes, the shadowed-light pass, all 30 scenes within tolerance of the exe; the renderer contract in docs/formats/s2/enlighten.md; probe-heavy scenes over the 4 ms budget, left for the perf runs); S2a is done (every S2 class reads and round-trips; the treasure-room slice converts with 0 failures); S2c is done: the treasure room plays headless on S2's Lua from its debug start to the scene's end on all four branches, with every chore, line, voice, sound and the save's event log on the exe's frame, except footsteps, which wait for the renderer's visibility-driven pose updates; S2d (the look): the treasure room draws in the realtime player with S2's own renderer on the exe's translated shaders (87 of 90 acceptance frames at s = 1.000 ± 0.005), in real time at about 63 fps at p50 on the reference Mac with the fast shader form (p95 over budget from UI-thread work); every one of S2's 68,865 shaders compiles; the engine phase shipped as mcsm9; S2e (audio) is done (FMOD 1.09 in both mixers); see [docs/areas/s2.md](../areas/s2.md).

## Live data

- `main` is pushed to origin after every gate.
- S2's live slices: the treasure room (`$MCSM_DATA/converted/s2/slices/adv_orderHallTreasureRoom201`, with the UI and logic scenes S2's Lua adds) and the whole episode (`ep201`), both at the latest main with native graphics (glTF meshes and materials, KTX2 textures, GLSL shaders); each one's `RESLICE_COMMAND.txt` names its commit. A slice from a main needs a player from that main.
- S2c reference for "unchanged" checks: `$MCSM_DATA/reference/s2c/current` → s2c4 (the treasure room's four branches to the scene's end against the S2 oracle).
- S1's live slices in `$MCSM_DATA/converted/s1/slices/`: ep101–ep104, ep108 and `adv_forestTreehouse` sliced at b1a15a44; ep105 and ep106 at dc4cdce1; ep107 at ff7adb42; each with its renderer programs cooked (`cooked/shaders`, `mcsm cook --programs`, 2026-11-13).
- D1 reference for "unchanged" checks: `$MCSM_DATA/reference/d1/a25b5f78/` (2026-11-13: linear controller fades end on the exe's frame, so faded-out idles end a frame earlier; frames and audio unchanged) (see [testing](../areas/testing.md)).
- Regression corpus baseline: a25b5f78 (2026-11-13, after linear fades end on the exe's frame), 32 runs, with snapshots every 15,000 frames.
- Engine release: `engine-deb287481e3c-mcsm11` (`third_party/flutter_engine/RELEASE`; six targets, 2026-11-16): passes released at submit, collections at the player's idle point. The Mac has it installed (`data/engine/macos-arm64`, mcsm10 kept beside it as `macos-arm64.mcsm10`); other machines get it with `fetch.sh` / `fetch.ps1`.
- CI: paused since 2026-10-21; the local gate is the only check.

## In flight

- Ep201 plays in the player from a new game to the menu reset; the owner's first playtest (2026-11-11, to before the gauntlet: "no game breaking bugs") was fixed overnight: crowd extras' shared skeletons (T-poses), S2's mirrored movers, the pause menu, block placing, Text2 Shrink To Fit, macOS pointer travel across mouse-look warps, culling by the render object's union box, drawing at the window's resolution, the cave reverb, snapshot automation, quad samples, footsteps, RenderDelay-held frames; about fifteen notes proved faithful (quirks). The live ep201 slice is at a25b5f78 (2026-11-13: resliced and cooked, with the sword's runtime-only prop clips; its 18 data tests passing). The caves' fights from a new game match the exe in every character's position and hit, and Petra's lines after the first caves choice are the exe's; 145 event differences remain in the tunnels against 1367, mostly one-frame timings ([s2](../areas/s2.md) "S2g").
- Season-neutral code ([spec](../superpowers/specs/2026-11-13-season-neutral-code-design.md), 2026-11-13): per-exe behaviour as named `EngineRules` with a preset per exe; Lua bindings in their domain files, bound where the slice's exe has the name (`tracedIn` for those traced in one exe); formats named by version, particles by exe, the player's builder chosen from the slice's data (`PlanKind`); code_shape's `season-name` check keeps season names to the season tables, per-exe generated tables, the oracle's per-exe harness and data tests.
- Our own renderer ([design](../superpowers/specs/2026-11-11-own-renderer-design.md)) draws both seasons: one plan format, builder framework, runner and cook; Metal and Vulkan only (GLES unsupported: the player refuses it, the engine's fallback stays unused). S2 on it since R0–R3 (cooked cache, kept draws and rows, GPU-culled G-buffer and cascade casters). S1 on it since the renderer merge ([design](../superpowers/specs/2026-11-12-renderer-merge-design.md), M0–M4 done 2026-11-13): S1's whole frame (meshes, shadows, glow, depth of field, PostColor, SMAA and FXAA, particles, outlines, texts, the UI and recap scenes as layers) within 8 levels of the old flutter_scene look on 98–100 % of D1's and every episode route's pixels, the same on Vulkan; the old look is removed. In real time Ep101 runs at the old look's median frame gap (8.36 ms) with a slower tail (p95 about 13 ms against 8.4: the UI isolate held ~3 ms a frame outside its timed work, being measured). Graphics options are the game's own prefs (S2's Options menu, the launcher, the F1 panel): HBAO Off to Ultra, depth of field (its default following the render size), bokeh. At the owner's 3600 × 2074 S2's free walk is 12.1 ms of GPU work a frame on the M2 Pro (8.7 with HBAO off) and 4.9–5.7 ms on the workstation's RTX 4060 Ti ([perf](../areas/perf.md)).
- Retained frame state ([design](../superpowers/specs/2026-11-14-retained-frame-state-design.md), 2026-11-14/15; the owner's target about 50 MB a second): seventeen batches landed. S2's playtest route allocates ~180 MB a second in release (~1.8 MB a frame) against 1,320 on 2026-11-13's main, ~50–55 young collections in 40 s against ~330; the rest is spread thin, so the next step is structural: full-screen, mesh and text draws and passes kept or edited across the codec, frame roles' bytes in native blocks, per-frame collections kept (`mcsm_kept`), the chore engine's property mixers and scratch kept, values read and frames composed in place ([perf](../areas/perf.md)).

- The owner's second playtest (2026-11-16, ep201 to the cave's autosave, run 20261116-233829, ten dumps) is closed: seven fixed (a use of freed plan blocks after a render-size change, which drew the caves' gravel and held objects wrong for single frames, a regression of 2026-11-14; a point light's shadow faces choosing casters by rest-pose bounds; the crafting label's width), three faithful with quirk notes (the lens cut's frame, the llama grab's jump, the climbing grunt). The hold at camera cuts is the game's `RenderDelay` (Q-render-camera-cut-holds; the owner wants it shortened as a mod). Route replays render at the recorded window's size, so a dump that needs a resize reproduces.

- The owner's third playtest (2026-11-17, ep201 to Rival Town, run 20261117-092555, four dumps and two notes) is closed but for two open items: the frame graph's unevenness outside the caves is every stage near or over the display's interval in the outskirts and Rival Town's crowd ([perf](../areas/perf.md)), answered for now by frame pacing (`--pace`, default auto: a steady 60 there, the display's rate where a scene holds it; the crowd fell to 40 and 30 once depth of field's Medium blurs cost 3.5 ms there, until the blurs were bounded to the taps that count, [perf](../areas/perf.md)); the log flood was the rig shadow texture's warning (bound as zeros now) and two false warnings; dump 3 fixed (depth of field left unset is the exe's Medium at every size), dump 4 fixed (enum prefs take numbers from Lua, so the Options menu and replays change them; Ultra's AO read at its own resolution), dumps 1 and 2 faithful (quirks: the gauntlet's swap onto the hand, the pyramid jump's sounds). S2's stops are the exe's immediate ones (`EngineRules.immediateStops`). Open: no S2 draw samples Enlighten yet (E6: the gauntlet shot's sand block is green where the exe's is brown, [s2](../areas/s2.md)); the background mattes' program asks for a second material texture their material lacks (what the exe binds is untraced); S2's builder ignores the "FX anti-aliasing" and "Texture Quality" prefs.
- The landing gate runs its chains side by side and skips the corpus when the corpus tool compiles to `main`'s program ([testing](../areas/testing.md) "The landing gate"): about 7 minutes without the corpus, 20 with it.

## Next (in order)

- Allocation and collections ([retained passes](../superpowers/specs/2026-11-15-retained-passes-design.md), [idle-point collections](../superpowers/specs/2026-11-16-gc-idle-design.md), [allocation lint](../superpowers/specs/2026-11-16-allocation-lint-design.md)): the allocation push stopped at ~0.59 MB a frame on the playtest route's 400–428 s (the owner, 2026-11-16; from 1.57 at its start); on mcsm11 the VM collects at the frame's idle point (~1.5 ms each, no collection inside a frame but a load burst's) and Flutter GPU's passes are released at submit. Per-frame code may not add allocation places (`tools/lint/alloc.dart`, a gate step; baseline 7,324 places, none marked cold yet). Next there: the lint over the Flutter packages (the runner, the player), cold markers and the counts worked down package by package, the engine's next batch.

- Back to the episodes and gameplay: Ep201's remaining known differences ([s2](../areas/s2.md) "Open items"), then CaveWonders' drive and the episode's end against the exe; the dump-23 picture stall if it recurs (the run trace now names the stage).
- S1's allocation, further ([perf](../areas/perf.md), S1's real-time tail): the per-agent light solve, lighting pack, bounds and role maps rebuilt every frame (2.3 MB of an unchanged frame's 3.2), particles, shadows; Ep101's p95 frame gap is 11.0 ms against the old look's 8.4.
- The data names the season-neutral code left for the next reslice and recook (the `_S2_` attribute prefix, the `S1Object` block; [spec](../superpowers/specs/2026-11-13-season-neutral-code-design.md)).
- The renderer's later steps: our own lit-geometry shader for both seasons (R1), HBAO's lower presets (the exe's 1× and 2 × 2 paths), per-pass GPU timestamps for both backends (engine batch).
- The next engine batch gathers in [engine](../areas/engine.md) "Open items" (stencil views, release encoder labels).
- After S2 plays: all assets editable (Enlighten's data included).

## Open for the owner

- Depth of field's default at high resolutions is the exe's Medium again (dump 3: Low's blur drew distant leaves blocky); at 3600 × 2074 about 1 ms of GPU a frame where little is out of focus and 3 ms where the whole view is. Keep, or back to Low by size?
- Frame pacing is on by default (`--pace=auto`): a scene that cannot hold the display's rate plays at a steady half of it. Keep as the default?
- Ep201's slime-dive choice: keep the selection while the reticle sits between two shown verbs (a change from the exe, Q-ui-s2-reticle-verb-gap)?
- A hand check of mouse aiming on the new build (macOS pointer travel; unattended runs can't move the pointer).

- S1's additive animation weights: S2 found the exe blends them with the slerp formula; switching S1 would move its corpus and D1 at float level.
- Old agent scratch in data/work/coordinator/agents (about 14 GB: perf2, engine7, perf4, perf3).
- Create the private repo's GitHub remote; until then `private/` commits are local.
- Change the Windows VMs' password (it is in pushed history), update `private/secrets/vm.env`, rerun the VM setup.
- Switch the coordinator's gate scripts to the copies in `private/gate/` when no gate or Wine session runs.
- Stop the orphan `winedbg` processes in the S1 Wine prefix (instance 1) on the workstation; killing them was refused to agents.
- Whether to delete VM 1's container and storage.
- S1's Render Quality entry and level-1 frame: now part of the quality settings (S2's decided; S1's with the renderer merge).
- A physical-pad check on the owner's machines.
