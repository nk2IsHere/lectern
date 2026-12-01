# Streamed assets at switches

## Goal

S2's scene switches play without hitches in the real-time release player, as the goal "cut and scene swaps without
hitches" in [goals](../../memory/goals.md) asks: the data a switch needs is read, decoded and made ready before the
switch, and the switch's hold keeps only the game's own work.

The switches in scope, with their holds on main today (the Mac in swap · the workstation's RTX 4060 Ti under Vulkan;
[perf](../../areas/perf.md) "S2 switch holds by stage"):

| Switch | Today | Target |
|---|---|---|
| A scene switch inside an episode (Beacon Town, the tower, Beacon Town rebuilt) | 0.9–1.6 s · 0.5–2.5 s | 150 ms on the RTX, 300 ms on the Mac in swap |
| The same scene shown again (the treasure room after the pause menu) | 0.9 s (owner's run) · 0.75 s | 150 ms · 150 ms |
| The episode's start from its boot (Ep201's recap) | 2.9 s · 3.3 s | 1 s, under the loading screen |
| The end of an episode to the main menu's key art | 2.9–5.5 s · 2.7 s | 300 ms |
| Continue from a save | – · 6.8–11.4 s | 2 s on the RTX, under the loading screen |
| A snapshot restore | 2.1–3.3 s · 2.9–5.2 s | 1 s, under the loading screen |

Cuts are not in scope: past the game's own RenderDelay hold they add 3–6 ms at the median and at most 43 ms in the
owner's runs.

The rules of the scene swap design ([spec](2026-11-19-scene-swap-design.md)) stay: work ahead changes when work happens
and not what a tick does. Routes, event logs, fingerprints and captures stay byte-identical. Every step proves it
with `route_bench --fingerprint` and D1.
The open's own ticks (the game's setup of the scene in its Lua and its agents) are game state and stay in the tick;
the design takes everything else out of the hold.

## The hold today

A switch to a scene that the player predicted already loads no meshes, textures, shader shards or pipelines in its
hold. The hold is made of these parts, in ms on the Mac · the RTX:

- The old-space compaction at the hold, 380–630 on both machines, 30–60 % of the hold; it ran at every Mac switch.
- The open's sim ticks, 260–1,260: the scene's setup, the movers' first poses and the chores and clips loaded on the sim
  in the tick that asks for them (20–420).
- Scavenges, 60–450 a hold. Much of the garbage is the preload jobs' parses (chores, clips, agent entries), 0.6–6 s
  of job time beside an in-episode hold. The worker isolates are in the UI's isolate group, and a scavenge stops
  every isolate of it.
- The build isolate's listing of the agents that its listing ahead did not reach, 0.4–2.1 s at the tower, the tower
  prison and the key art, and the first plan's build at about ten times a steady plan, 30–260.
- On Vulkan the first record makes the main pass's pipelines, 0.4–1.2 s; on Metal they are made ahead.
- Where nothing predicted the scene (the boot, a continue, a restore, the rest of the key art), the UI makes the
  scene's meshes, textures and shards ready in the hold at 0.3–0.5 ms a mesh, 500–2,800 meshes and 2,400–11,600
  pipelines.

## The schedule

A switch needs a schedule: which files, which draws and which chores are needed, by which scene, and how many seconds
from now. Three sources give it, best first.

1. The game's own preload packages ([s2/data-files](../../formats/s2/data-files.md) "Preload packages").
   Each dialog node's package (`<dlog>.dlog.preloadpackagertd`) lists the meshes, textures, clips, chores, property
   sets and sounds that its run needs, with the second each one is first and last needed and the start-node offsets
   with their minimum preload time; 404,315 entries in S2's season overlay.
   Each scene's package (`<scene>.scene.preloadpackagerts`) lists its meshes, textures, chores, clips and skeletons.
   The exe uses them through `ScenePreload` and `DlgPreload` ([s2/exe](../../formats/s2/exe.md) "Background loads"): a
   location's preload gets the rest of the running dialog as its budget (32.2 s at the treasure room), and each scene's
   open preloads its first node with 15 s of content.
   The port reads only the chores of these lists today (`Preloader.scenePackage`, `DlgPreload`).
2. The game's calls as they happen: `ScenePreload` with its budget, `DlgPreload` with its seconds of content, the
   dialog's current node and time, a cut chore's end (`SceneEndCut`) and the scenes that a dialog's node loads on its
   end (`scenesLoadedFrom`).
3. Our prediction (`RenderHost.predict`): the scenes that a scene's scripts lead to, the menu from the pause menu, the
   key art at the end of an episode.

The slicer cooks the packages into one schedule file per overlay, `cooked/schedule.json`: for each scene its files,
and for each dialog node its files with their first-use seconds, each name resolved to the slice's own file (a mesh's
GLB, a texture's KTX2, a chore or clip file) and each mesh to the draws that the listing makes for it. The player
reads it once per episode.

At run time a scheduler on the sim keeps one list of upcoming needs: each entry is a file or a scene's listing, the
game time when it is needed, and its source. A dialog node that starts adds its package's entries at the node's start
time plus their first-use seconds. Its start-node offsets add the nodes that can follow; a `ScenePreload` adds its
scene's package at the time of its budget; a prediction adds its scene with no time, after the timed entries.
The snapshot that the sim sends each frame carries the changes to the list (`FrameSnapshot.upcoming` grows into it),
not game state.

## The work moved ahead of the switch

Each consumer takes entries from the list in order of their time, within its budget per frame and the memory budget
below.

- Render data. The UI reads, decodes and uploads a mesh, a texture or a shader shard of a scheduled scene before its
  time (today `Assets.readAhead` and `FrameRunner.prepareSome` do this for predicted scenes from the listing; the
  schedule gives them the timed files of every scene that the game asks for, before any listing).
  A cut inside a scene gets its first-use files as well, from its node's package.
- The build isolate's listing. The listing of a scheduled scene starts from its schedule entry, not from the game's
  add or open, and lists the meshes of the package first (`FramePlanMaker.warmNext`). The scenes that the listing
  ahead leaves today (the tower, the tower prison, the key art: 3,200–6,500 draws) are listed before their switch.
- The first plan. The warm-up's key memos already reach the first plan (`warmScene`'s memos). A scene whose switch is
  within the schedule's horizon also gets its frame memory filled ahead: the per-agent kept draws, the light memos,
  the shadow passes' slots and the skinning's places, built from the slice's view of its agents as the listing does.
  The first plan then keeps most draws, as the next frames do. The target is a first plan under twice a steady one.
- Chores and clips. The sim's preloader reads the chores and clips of a node's package before their first-use time
  (today it reads a dialog's chain at `DlgPreload` and a scene's package chores). The open's lazy loads go to zero.
- Pipeline states on Vulkan. A state is made ahead on Vulkan as on Metal. The warm draw of nothing cannot be used
  there (its descriptor set would be unfilled). Prismarine's Flutter GPU gets a call that asks Impeller's
  pipeline library for a pipeline state of a given pass shape without a draw (`RenderPipeline.prewarm`), which
  Impeller compiles on its worker threads. `_Warm.statesOn` then holds on both backends.

## Work off the UI isolate

Two ways exist to take the files' parsing off the UI isolate and out of the isolate group's collections.

- A separate isolate group. Its own heap and collections would not stop the UI. Flutter's AOT runtime has no
  `Isolate.spawnUri`, so it needs an engine patch that loads a second AOT snapshot and runs its own Dart entry
  point, with its results crossing as transferable data or native memory. The work in it stays Dart: GLB and KTX2
  parsing as today, the sim's chore and clip parsing too.
- Native code. The GLB, KTX2 and shard reads and decodes are general formats with established Rust crates (`gltf`,
  `ktx2`), and the rules ask for new native code in Rust through `prismarine_cargo`. A native worker pool reads the
  file, lays out the vertex, index and texel bytes as the runner uploads them and returns a native block that the
  UI wraps without a copy for its `DeviceBuffer` or texture upload. No Dart object is made per file.

Recommendation: native code, in a prismarine package (`prismarine_assets`). It needs no engine change beyond the
upload from a native block, it allocates nothing on the Dart heap and it runs on every platform the player builds for.
The isolate group stays an option for the sim's chore and clip parsing, which build Dart objects that native code
cannot make. For those the first step is the schedule: parses that start ahead of their time, outside holds and
outside crowd shots, and no new preload job starting in a hold unless the hold waits for it. A flat cooked form of
clips with fewer objects is a later step, taken only if their scavenges still show in holds.

The upload itself stays on the engine's thread. A mesh's upload is ~0.2 ms of the 0.5 ms it costs today.

## Collections

- The compaction at the switch's hold slides the whole live heap (1.0–2.4 GB). It moves to the time before the
  switch as a bounded incremental compaction: the incremental compactor's evacuation, started with the premark at
  the schedule's switch time minus a margin, with a budget of bytes moved per idle point and a higher live-fraction
  threshold (the change to dart/0003 in [engine](../../areas/engine.md) "Open items").
  Until that patch is in a release, the hold compacts only when `MemoryRoom` reports the machine short of memory; on a
  machine with room the hold compacts nothing.
- The preload jobs' garbage comes down with native parsing of render files and with the schedule's pacing of the
  sim's parses. Each step reports the scavenges inside the holds.

## Memory budget

Work ahead costs memory: files read, decoded blocks and GPU objects of scenes not yet shown.
A speed-up that loses only when memory is short goes behind a free-memory check and is not dropped. The work ahead
runs wherever it saves time, and `MemoryRoom` limits how far ahead it goes, not whether it runs.

- With room (no pressure, no paging, `MemoryRoom`'s available memory over its floor), the horizon is the schedule's
  next two switches and the files of the next 60 s of every scheduled node.
- Short of room, the horizon is the next switch and the next 15 s, the exe's own `Preload - Seconds of Content`.
- Critical, the work ahead stops and the switch makes ready in its hold, as today.
- An entry ahead is let go when its scene closes without being shown or when its time passed unused by 30 s, with
  `Assets.forget` and `FramePlanMaker.forgetAhead`. The run trace's `mem` line gets the bytes held ahead, by kind.

## Continue and restore

A continue from a save and a snapshot restore have no prediction today: the first scene is listed and made ready in
its hold, and the save's chores and clips parse on the workers (18–24 s of job time on the RTX).
Both give their schedule before the game boots.

- A save's checkpoint names its scene and its dialog and node (`SaveLoad_GetCheckpointDialog`, which Game.lua's open
  preloads blocking with 15 s of content). The main menu reads them from the store when the player selects the
  episode or Continue. The scheduler adds that scene's package and that node's package. The renderer starts the
  scene's render data and listing while the menu shows. A save chosen and loaded at once starts the same work under
  the loading screen.
- A snapshot holds its open scenes and its dialogs' nodes and times. A restore schedules them from the snapshot
  before the session applies it.
- The parse of the save's chores and clips follows the node's package and its first-use seconds, not the whole save.

## Steps

Each step lands on its own with the gate, plans and fingerprints byte-identical, and measures with
`tool/holdsplit.py` over the replays of [perf](../../areas/perf.md) "S2 switch holds by stage" (Ep201 0–475 s, Ep202
620–700 and 1,690–1,760 s, Ep205 570–700 and 940–1,000 s, the Ep202 and Ep205 continues) on both machines.

1. The schedule file and the scheduler, with no consumer. Check: for every switch and cut of the replays, the share
   of the meshes and textures of its first plan that the schedule listed before it, and the seconds ahead.
   The work goes on only if the schedule covers most of them; otherwise the listing stays the source.
2. Vulkan pipeline states ahead (`RenderPipeline.prewarm`). Check: the first record at the tower, the tower prison and
   the continues on the RTX under 50 ms, against 0.4–1.2 s.
3. Render data and listing from the schedule. Check: no mesh, texture or shard loads in any in-episode hold or at
   the key art; the listing in the hold under 50 ms; the footprint's median and peak over the Ep205 route on the Mac
   against today's.
4. The adaptive compaction now, the incremental compaction once its engine patch is released. Check: the compaction
   in the holds 0 on the RTX; on the Mac the footprint over the Ep205 route within 0.3 GB of today's.
5. Native parsing of GLB, KTX2 and shards. Check: the UI's making ready per mesh and per texture, the scavenges in
   the holds, the frame gaps while a scene is made ready ahead.
6. The first plan's frame memory ahead. Check: the first plan under twice a steady plan in every switch.
7. Chores and clips from the dialog packages, with parses paced by the schedule. Check: the open's lazy loads 0; the
   worker job time inside holds.
8. Continue and restore schedules. Check: the continue's and the restore's holds against the targets.

## Open questions for the owner

- Continue, restore and the episode's start keep the loading screen with the targets above (1–2 s), and only
  in-episode switches and the end of an episode aim at no visible hold. Recommendation: yes. The work ahead of a continue
  starts only when the menu knows the save. A save loaded at once has no time ahead.
- On the 16 GB Mac, the work ahead may hold up to ~1 GB more footprint while `MemoryRoom` reports room, and
  nothing more when it does not. Recommendation: yes. The switch holds today are 2.0–2.4 times longer in the owner's
  sessions than in fresh replays, from paging of the footprint and not from the loads.
- Until the incremental compaction is released, the hold compacts only on a machine short of memory. On the Mac
  that keeps 0.4–0.6 s in most switches. Recommendation: accept it for now and release the engine patch with
  step 4.
