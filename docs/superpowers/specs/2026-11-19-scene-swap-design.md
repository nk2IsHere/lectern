# Scene swaps under 100 ms

## Goal

No scene switch on S2 holds the picture or the game for 100 ms or more in the real-time release player at the owner's window (1800 × 1035 logical, 3600 × 2070 pixels): the longest frame gap around a switch (the tick that opens, adds or switches, the host's load, the renderer's warm-up, pipeline compiles, the first frames after) stays under 100 ms.
S1 must not get worse.
The player may load the next scenes' assets as early and as aggressively as it likes once it can see they will be loaded; what it loads and does not use is freed or costs memory, and the cost is measured.
Loads ahead change when work happens, never what a tick does: routes, event logs and captures stay byte-identical.

## Where it stood (main a50ecd66, measure lock, route replays at the owner's window)

The frame gap at each switch, and what it was made of (`frames.jsonl`'s sections and the log's warm-up lines; `data/evidence/swap1/runs/base-*`):

| Route, time | Switch | Hold | Made of |
|---|---|---|---|
| Ep202 `20261119-010750`, 0.12 s | the recap's first scene, opened at once from the boot | 2,023 ms | warm-up 1,178 ms (9,252 draws: loads 683, textures 264), the open's tick 407 (scene setup 330, waiting 271 for its mesh heads) |
| same, 15.91 s | the recap's cave scene | 520 ms | warm-up 443 (2,610 draws) |
| same, 24.62 s | the recap's sea temple scene | 583 ms | warm-up 518 (3,043 draws) |
| same, 62.41 s | the recap's BeaconTown again | 183 ms | warm-up 91 (all made ready before: the listing alone), the open's tick 91 |
| same, 81.19 s | `adv_beaconTownDamaged`, every scene replaced | 1,100 ms | the open's tick 609 (500 ms of CPU: the scene's setup), the host's load 386; then 674 ms at 83.57 s, its first camera's frame (its warm-up had found no camera: 0 draws; the frame read 361 ms of meshes and made 675 ms of draws ready) |
| same, 173.41 s | the main menu (`adv_keyArt201`) from the pause menu | 3,077 ms | warm-up 2,020 ms (17,209 draws, loads 1,020) |
| Ep201 `20261118-093908`, 176.52 s | the sea temple's exterior, added in the background | 640 ms | warm-up 444 (its background warm-up had found no camera: 0 draws), host 182 |
| same, 295.0 s | the interior's add | 205 ms | the add's tick: waiting 80 ms for its mesh heads, the setup 71 |
| same, 331.78 s | to the interior, added at 295 s | < 90 ms | made ready in the background (3,104 draws in 2.7 s) |
| Ep201 `20261118-135501`, 856.6 s | the centre's add | 201 ms | the add's tick: waiting 93 ms for heads, the setup 69 |
| same, 901.56 s | to the centre | < 90 ms | made ready in the background |

The causes:
1. A scene the game opens at once (the recap's scenes, `adv_beaconTownDamaged`, the menu) is warmed whole in its switch's hold: the renderer listed and made ready only scenes the game had added, and a scene's agents exist only once it is open.
   The game itself says what it opens next well before: the recap's SceneLoader calls `Preload_Scene` (ScenePreload) on the next recap scene when the current one starts, ~10 s ahead; a dialog's node names the next location's script (`scenesLoadedFrom`).
2. A warm-up that begins with no camera shown (a scene added under a black-out or a menu, or right after a snapshot's restore) ends at once with nothing listed, so the switch warms it whole, or its first frames do.
3. A snapshot's restore (the replays' `--start-at`) does not begin the reads ahead that the open scenes' opens began.
4. The tick that opens or adds a scene does the scene's setup: ~70 ms for the sea temple's rooms, ~330 for the recap's first scene, ~500 for `adv_beaconTownDamaged` (CPU), plus waits for mesh heads not read yet.
5. The host of a scene opened at once loads in the switch's hold (~0.2–0.4 s).

## Design

**Seeing a scene coming.** The scenes the game is about to open, as early as it says so:
- the game's `ScenePreload` (already sent to the player as `preloadRequests`, which preloaded only the host);
- the scenes a scene's dialogs load at a node's end (`scenesLoadedFrom`, whose sim-side reads ahead exist): the sim now also sends them to the player (`FrameSnapshot.upcoming`, `GameSession.upcoming`), which is not game state (no snapshot holds it, no tick reads it);
- after a snapshot's restore, the reads ahead of every open scene begin again.

**Loading it ahead in the player.** For each such scene the player preloads its host and the renderer makes its draws ready before the open (`RenderHost.predict`), with the background warm-up's machinery (a little each frame on the build isolate and the UI).
Until the game opens the scene its agents do not exist in the replica, so the build isolate lists the scene's agents as the slice gives them (`SliceFrameSource`: every manifest entry with the keys its scene file and class props give, in a property store of its own, since the replica's store names its sets by number and must not grow; a camera of its own).
That listing does not count its agents as seen, so the scene's frames and its own warm-up after the open still list what the game's setup changed (material runtime sets, Lua writes); those find their shaders, meshes, textures and most pipelines ready.
`tool/warm_check.dart` measures what the listing ahead covers of the warm-up over the opened scene.

**The switch.** A scene made ready whole before its open is not warmed in its switch's hold: its own warm-up (over the game's agents) runs after the switch in the background, first in the queue, and each frame makes its new agents' draws ready before recording them, as for a cut.
A scene not made ready ahead is warmed in the hold as before.
A background warm-up with no camera shown uses the listing's own camera instead of ending empty.

**The open's tick** (cause 4) is the game's state and stays in its tick; it is the next stage: what the setup reads and computes that can be made ahead (agent property sets, material runtime sets, skeletons, chores' preloads) without changing what the tick does.

**Memory.** GPU meshes and textures made ready stay for the session, as every scene's do today; a scene predicted and never opened costs its share. Measured: the footprint at the heaviest point before and after.

## Stage 1 measured (`data/evidence/swap1/runs/s1-*`, the same windows)

| Switch | Before | After | Left |
|---|---|---|---|
| Ep202 recap, cave (15.91 s) | 520 ms | 225 ms | the open's tick 209 (Lua 120, setup 40); then 266 (a clip load 97 in the movers), 208 (the sim's first render step 195) |
| Ep202 recap, sea temple (24.62 s) | 583 ms | < 90 ms | |
| Ep202 recap, BeaconTown again (62.41 s) | 183 ms | 100 ms | the open's tick |
| `adv_beaconTownDamaged` (81.19 s) | 1,100 ms | 292 ms | the open's tick 238 (setup 221); its first camera's frame 167 (674 before) |
| the menu from the pause menu (173.41 s) | 3,077 ms | 2,741 ms | not predicted: ScenePreload ~1 s ahead |
| the episode's first scene (0.12 s) | 2,023 ms | 2,367 ms | not predicted: the boot |
| Ep201 sea temple exterior (176.52 s) | 640 ms | < 90 ms | |
| Ep201 interior's add (295.0 s) | 205 ms | < 90 ms | |
| Ep201 to the interior (331.78 s) | < 90 ms | < 90 ms | |

Next: the menu (predicted when the pause menu opens: Menu_Pause names `Menu_Main.lua`, whose `kKeyArtScene` is the menu's scene) and the episode's first scene (from the menu's New Game); the open's tick (what its setup reads and builds that can be made ahead); the sim's first render step; the renderer's first frame of a scene (every draw new to it built and recorded at once); freeing a predicted scene's GPU assets when it is not taken.

## Stage 2 (`data/evidence/swap1/runs/s2-*`, `s2d-202f`: Ep202 from the start to the menu in one run)

What was added: the scenes a scene's own scripts lead to (the pause menu's script names Menu_Main.lua, which opens the menu's key art scene), read ahead with the chores those scripts name and the coming scene's entry dialog; a predicted scene's agents counted as seen by its listing (its first frames list nothing again); background warm-ups and the sim's background jobs held 1.5 s after a switch; three times the warm-up budget while the pause menu hides the scene; a predicted scene's own textures and meshes given back when it is not opened within two minutes of being made ready.

| Switch | Before | Stage 1 | Stage 2 |
|---|---|---|---|
| Ep202 first recap scene, from boot (0.12 s) | 2,023 | 2,367 | 2,974 (the add waits 1.6 s for its heads) |
| recap cave (15.91 s) | 520 | 225 | 101 / < 90 |
| recap sea temple (24.62 s) | 583 | < 90 | < 90 |
| recap BeaconTown again (62.41 s) | 183 | 100 | 91–108 |
| `adv_beaconTownDamaged` (81.19 s) | 1,100 (+674) | 292 (+167) | 267–300 (+111–152) |
| menu from the pause menu (173.41 s) | 3,077 | 2,741 | 242–258 (+150–236 around it) |
| Ep201 exterior (176.52 s) | 640 | < 90 | not re-measured |
| Ep201 interior's add (295.0 s) | 205 | < 90 | 102 |
| Ep101 treehouse (114.37 s) | — | 61 / 100 | 100 / 158 (clip loads; noise between runs) |
| Ep101 wilderness (941.74 s) | — | 67 / 135 | < 60 / 139 |

The holds left are the game's own work in the open's tick, the first frame's build and record of every new draw, and the boot; see perf.md "Open items".

## Stage 2's regressions cured (`s3-*`, `s5-202f`)

The boot had gone 2.0 → 3.0 s: the episode's first scene's add waited 1.6 s for its mesh heads (`load.adds` 271 → 1,575 ms) while the reads ahead of the scenes its dialogs and scripts lead to took the workers and the CPU from the first frames. Now nothing is read or predicted ahead before the first scene shown is up: 1,871 ms (its add's wait 0.5 s, the warm-up ~1 s).
The footprint had grown by the menu's key art scene (17,201 draws) predicted after a snapshot's restore from a menu scene open but hidden, and by every predicted scene kept: Ep201's interior window 5.0 → 6.7 GB. Now one predicted scene is held, the menu only while the pause menu shows, and a prediction gives its loads back once its source goes: 4.7 GB.

| Window | Before | Stage 1 | Stage 2 | Now |
|---|---|---|---|---|
| Ep202 boot's first recap scene | 2,023 ms | 2,367 | 2,974 | 1,871 |
| Ep202 recap cave / sea temple / BeaconTown again | 520 / 583 / 183 | 225 / < 90 / 100 | 101 / < 90 / 91–108 | < 90 / < 90 / 108 |
| `adv_beaconTownDamaged` | 1,100 | 292 | 267–300 | 242 |
| the menu from the pause menu | 3,077 | 2,741 | 242–258 | 183 |
| Ep201 interior's add / switch | 205 / < 90 | < 90 / < 90 | 102 / < 90 | 96 / < 90 |
| peak footprint, Ep202 0–90 s | 6.1 GB | 6.7 | 6.7 | 6.5 |
| peak footprint, Ep202 before the pause menu (167 s) / at the menu | — | — | 7.8 / 8.6 | 7.5 / 8.2 |
| peak footprint, Ep201 interior window | 4.7 | 5.0 | 6.7 | 4.7 |

## Stage 3 (`s6-202f`)

A new game's first scenes are predicted while a menu shows: a 3D scene opened with no location of the episode open leads to the episode's first script's scene and the first scene its SceneLoader shows (`episodeOpening`), held while the menu shows.
What is left over 100 ms, and how much of it is the game's own work on its frame:

| Switch | Hold | The game's own work (floor) | Ours |
|---|---|---|---|
| `adv_beaconTownDamaged` | 267 ms (+120 its first frame) | the open's tick, 162 ms of setup | ~65 ms waiting for the frame's snapshot (the new agents' property sets crossing whole), 13 ms of apply; the first frame's record of every new draw (~100 ms) |
| the menu from the pause menu | 190 ms | 68 ms of setup | 28 ms of clip loads, ~45 ms of snapshot, 21 ms of apply |
| the recap's BeaconTown again | 108 ms | the open's tick (~90 ms) | |
| the boot's first scene | 1.9–2.1 s | 0.2 s of setup | the first load of its meshes and textures (warm-up 1.25 s), the add's wait for its heads (0.27 s) |

## Stage 4 (`s11-*`; `routes/menu-newgame.jsonl`: run 20261119-010750's route to the menu at 178 s, then `Menu_StartEpisode(2)` from a probe chunk at 180 s)

The snapshot of a big open was not the wait it seemed: `tool/snap_size.dart` gives `adv_beaconTownDamaged`'s open frame 5,370 property-set changes (32,000 keys), 760 of them sets still exactly their manifest entry (8,800 keys), and a copy to another isolate of 10–26 ms; in a profiled run the UI waited 12 ms beyond the sim's tick (the 65 of an earlier run was that run's), and applied it in 13–41 ms. Sending the manifest sets by entry would save a few milliseconds, so it was not done.
The menu's predictions now come first: a pause menu's or a menu's prediction ranks over the game's own preloads and over a scene some dialog loads, goes before the shown scene's own re-listing (set aside and resumed), takes three times the warm-up budget, and keeps its host; a prediction with nothing to draw (the recap's own scene) holds no slot; the game's preloads are held while the scene shown when they came is open; the menu's characters' props and base layers are read ahead; the slice listing makes an agent's keys at their first read.

| Switch | Before stage 1 | Stage 3 | Now |
|---|---|---|---|
| the menu from the pause menu | 3,077 | 183–192 | 141–158 |
| a new game's first scene from the menu | — | 433 (+211 its first frame) | 100 (+235 its first frame) |

Not done: the first frame of a predicted scene (its record of every new draw, 180–200 ms after a new game) and the long frames inside a scene (`render.record` held outside its passes, `sim.extract` after an idle collection, `g.flush1`).

## Stage 5: a predicted scene's first frame

### Where it stood

A new game's first scene from the menu showed after a 100 ms hold, then held 230–290 ms more on its first frame; the menu from the pause menu ~140 ms on its first frame; `adv_beaconTownDamaged` ~240 ms (`runs/w1-1-202n`, `MCSM_FRAME_LOG`, machine at load 20–22 with 13–14 GB of swap in use).
The frame log's first-use and slow-record lines split that first record (ms, the new game's | the menu's):

| Part | New game | Menu |
|---|---|---|
| the record | 247 | 104 |
| the G-buffer pass (pulled form) | 166 | 68 |
| the main pass | 41 | 17 |
| of all passes, the draws first recorded | 54 (1,707 draws) | 30 (380 draws) |
| of those, the engine's draws with a new pipeline state | 34 (403 states) | 19 (108 states) |

The G-buffer pass draws in pulled form from our renderer's cooked data, which the background warm-ups never touched: its first frame of a scene read the cooked scene's JSON (up to ~1 MB), each pool it draws from (up to ~22 MB, read and copied to the GPU), the texture arrays (up to ~50 MB), and loaded the pulled programs and made their pipelines, all synchronously inside the pass.
The rest is the engine's pipeline state objects: a warm-up makes a draw's `RenderPipeline` (shaders and vertex layout), but the engine makes the Metal pipeline state for a pipeline, the pass's attachment formats and the draw's state (blends, depth, stencil, cull) at that combination's first draw, and waits for it; `FX_PostColor`'s variant for the scene's post settings was loaded at its first frame too.

### Design

What a scene's first frame makes for the first time is made ahead too, for a predicted scene and one added in the background alike:
- **Its cooked data.** From the time a scene is predicted (or its background warm-up begins), a step a frame reads its cooked scene ahead (`Pulled.sceneAhead`, `FrameRunner.cookedAhead`): its JSON, then each pool (read on the I/O thread, copied to the GPU), then each texture array (as sRGB when stored so, the view its colour inputs ask for). The pulled G-buffer of its first frame then finds them.
- **Each draw's pulled form and pipeline states.** A draw made ready ahead (`prepareSome`) waits, newest listing first (the scene listed last is the one coming), for its first-frame work (`FrameRunner.warmSome`): its pulled form (the pulled programs' shards and its pulled pipeline, for a draw whose program's effect the runner has seen drawn in pulled form), then its engine pipeline states (`_warmStates`): for each pass shape (attachment formats and sample count) its effect was recorded in, with as many attachments as the draw has blends, the runner sets the draw's state as its record sets it (`_record`, or `_pulledBucket` in pulled form) on a pass over a 4 × 4 target of that shape and records an indirect draw whose counts are zero. The engine makes and keeps the pipeline state (flutter_gpu keys it by pipeline, attachment formats and state; Impeller's pipeline library by descriptor), and the GPU draws nothing and reads no binding. A state the engine cannot make (a shape the draw never draws in) is skipped. One command buffer per frame's share, submitted on its own. Metal only: on Vulkan the engine binds a descriptor set the draw never wrote, which its rules allow only for descriptors no stage uses.
- **Its budget.** The background warm-ups' (2 ms a frame, three times while a menu shows or hides the scene), half of it while a warm-up still lists or makes draws ready: a coming scene's readiness for its switch goes first (taking turns with the making ready had left the menu's 17,209 draws unready at its switch).
- **Which passes.** The runner learns, from the frames it records, the pass shapes each effect (a shader id's folder: `SceneGBuffer`, `Mesh`, `SceneShadowMap`, `FX_PostColor`) draws in, by record and in pulled form. Nothing in the plan names a listed draw's pass, and the effects are few, so the guess costs some states that are never used (about a third of those tried cannot be made and are skipped at little cost).
- **The state as drawn.** A listed G-buffer draw carries the G-buffer pass's stencil (`potentialDrawsOf`), so its states are the ones the pass makes.
  A colour blend that is off sets fixed factors (`runner_record.dart` `_unblended`): the engine keys a pipeline state on the blend factors whether or not blending is on, so a draw that left the previous draw's factors on its pass made a state of its own at its first frame, whatever had been made ahead.
- **Its compute programs.** The compute programs a scene picks by its keys (the cascades' fit by `LightEnv Shadow Auto Depth Bounds`, `sceneComputes`) ride the listing's last chunk (`SceneWarm.takeComputes`) to the runner, which makes their shards ahead (`FrameRunner.computesAhead`; a switch's hold `readyComputes`).
- **A prediction that follows from the held one.** A scene predicted from the one the renderer is already making ready (a new game's first scenes, named by the menu) waits for it rather than replacing it (`RenderHost.predict`), and a background warm-up lists its next chunk while the runner makes the last one ready (`render_host_ahead.dart`, up to 1,024 listed draws waiting).
- **FX_PostColor.** A scene's listing ends with the FX_PostColor draws its cameras could make (`postColorDraws`: the scene's keys with the listing's camera and every camera agent's, one draw per distinct feature set), so the variant's shard, pipeline and states are ready.
- A prediction given back drops the draws still waiting.

Nothing here changes a plan or a target: the states are made on targets of their own with draws of nothing, the cooked data are what the first frame would read, and a blend that is off reads no factor. `MCSM_FIRST_FRAME=off` leaves all of it out, the fixed factors included (`pulled`, `states`: one half only), for comparison.
`MCSM_FRAME_LOG` names each first-frame draw that still made a state and why (`states missed`: unlisted, waiting, shape, state, same).

### Measured (`data/evidence/swap1/runs/ab6-*`: release replays at the owner's window, `MCSM_FIRST_FRAME=off` and on alternated, five pairs of the menu and new-game window and five of Ep202 from its start to the damaged town)

The machine was loaded through every pair (load 10–29, 16–19 GB of swap in use), so the walls vary run to run; the switched-to scene's first record (`render.record`, ms) is what moves cleanly. Per switch, off → on, as ranges over the pairs:

| Switch | First record | Longest gap of the second after it |
|---|---|---|
| a new game's first scene from the menu (180.04 s) | 114–314 → 48–78 | 242–588 → 84–145 |
| the menu from the pause menu (173.41 s; its prediction ready before the switch in 10 of 10 runs) | 10–131 → 5–11 | 144–234 → 141–166 |
| `adv_beaconTownDamaged`'s first camera (81.19 s) | 0–147 → 0–7 | 100–173 → 86–337 |
| the recap's sea temple from the caves (24.62 s) | 0–45 → 0 | 44–67 → 42–68 |
| the recap's caves and sea temple after the new game (195.56, 204.14 s) | 38–91 → 4–40 | 49–122 → 22–111 |

What the switches still hold (on, medians): a new game's first scene 90 ms, nearly all the open's tick (the game's setup, ~85 ms); the menu ~155 ms and the damaged town ~110 ms, likewise their opens' ticks. Behind the switch, the scene's first picture waits for the build isolate's first plan of it (`render.awaitPlan`, ~155 ms at the median while the frames before keep showing; a steady plan takes ~11, and every part of the first one about ten times its steady cost).
Of a new game's first record, 4–15 ms are states no listing made (`states missed`: translucent variants the game's setup changes, UI views, a particle, FX_PostColor's variant at run time).
With a cold Metal shader cache (after a build or a first launch) one state made ahead can block a frame for 50–750 ms (`runs/ab5-on-*`: in the damaged town's play, during its warm-up after the open); with warm caches none took over 30 ms.
Frames: the route's fingerprint to 178 s is unchanged (`route_bench --fingerprint --preload --realtime`), and deterministic captures at the owner's window with `MCSM_FIRST_FRAME` off and on (the fixed factors of a blend that is off included) are byte-identical at all nine moments compared: the damaged town (125, 161, 165 s), the recap's title, caves and sea temple with their translucent draws, glow and particles (30, 45, 180.3, 181, 195.8, 205 s). Per-run values: `data/evidence/swap1/ab6.txt`.
