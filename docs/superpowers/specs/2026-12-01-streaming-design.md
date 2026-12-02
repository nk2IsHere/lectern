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

1. The game's own preload packages ([s2/data-files](../../formats/s2/data-files.md) "Preload packages"; S1 ships them
   too, [telltale/scene](../../formats/telltale/scene.md) "Preload packages").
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
GLB, a texture's KTX2, a chore or clip file, a character's property set to its rig) and each mesh to the draws that the
listing makes for it. The cook adds the part that it derives from the episode's flow (below). The player reads the file
once per episode.

At run time a scheduler on the sim keeps one list of upcoming needs: each entry is a file or a scene's listing, the
game time when it is needed, and its source. A dialog node that starts adds its package's entries at the node's start
time plus their first-use seconds. Its start-node offsets add the nodes that can follow; a `ScenePreload` adds its
scene's package at the time of its budget; a prediction adds its scene with no time, after the timed entries.
The snapshot that the sim sends each frame carries the changes to the list (`FrameSnapshot.upcoming` grows into it),
not game state.

### S1's packages

S1's slices did not hold the packages. The walk of S1 does not follow them, as following them would add the files they
list to every S1 slice. The slicer records them without the walk (`SliceSeason.preloadPackageRecords`): the scene
package and the dialog package of each scene and dialog that the walk holds, as `json/preloadpackagerts` and
`json/preloadpackagertd` beside S2's. `mcsm slice … --only=preload` writes these records alone for an episode of the
game folder that was sliced before. S1's Lua calls `ScenePreload` and `DlgPreload` from the places where S2's does.
The scheduler, `route_plan --schedule` and the archives' need order therefore take S1's schedule with no change. The
runtime's `Preloader.scenePackage` reads the chores of S1's scene packages from then on, as it reads S2's.

### The schedule derived from the flow

The packages leave gaps in both seasons. No package lists the engine's own textures or the font pages. A scene's
package leaves out some of its agents (Ep101's dragon heads, the beacon blocks of the forest stage, S2's UI icons). A
script reaches some scenes without a `ScenePreload` (the key art from the pause menu and at an episode's end). Lists
come late where `ScenePreload` gives the next scene the rest of the running dialog and no more (most of Ep101's forest
stage was listed 0.1 s before its switch). The cook derives a second part from the episode's own files and merges it
into the same schedule. The packages' entries keep their times. The derived part adds the files that are missing and
the needs that come earlier.

- `common` holds the engine's textures (`random_lookup`, `smaa_area_lookup`, `smaa_search_lookup`), the font pages
  and the textures that the scripts give as strings (S1's inventory icons in Episode.lua's `InitItem`). The
  scheduler lists them at its first call.
- Each scene's list gets the meshes, rigs and textures that the cook of its draws read (the inputs of
  `cooked/<scene>/cooked.json`) after the package's own, with the textures that its dialogs' script nodes give as
  strings. The schedule is therefore cooked after the scenes. It is stale when a scene's cook is newer.
- `next` holds the scenes that can follow each scene with the seconds from its open, from Game.lua's rules.
  A start node of the scene's dialog (`Dialog to Scene Map`) whose `Game - Load Script On End` gives a script of the
  `Script to Scene Map` leads to that script's scene when the start node's run ends. The run's length comes from the
  dialog's package, where a last second of 10,000 marks a file needed to the dialog's end.
  A script node whose text holds such a script (`Game_EndScene("BeaconTownDamaged")`) leads to its scene at the node's
  second in its run. The same holds for a script file whose view mentions 3D scenes (Menu_Main.lua's
  `kKeyArtScene`).
  A script that owns a scene (`local kScene = "ui_menuPause"`) leads to the 3D scenes that it and the scripts it
  mentions refer to, with no seconds.
  A scene's open or preload adds each follower's files at its time plus the seconds (`NeedSource.flow`). A follower's
  need does not reach `sceneNeeds`. The predictions of step 2 stay as the game's calls make them.
- The order of `scenes` starts with the scene of the episode's first script (`Episode - First Script`). The scenes
  that `next` reaches from it follow, the nearest first, then the rest. The archives' need order follows it, after
  `common`.

The seconds of `next` are an estimate from the packages' runs of the default path. A start node's run that the player
leaves early or stretches (a free walk, a choice) moves the switch. A script node outside every run counts from the
open. On Ep101's route A the End leads to the treehouse at 114.1 s against 114.3 s seen, the forest stage to the
Wilderness at 186.8 s against 442.5 s (a free walk between) and the treehouse to the forest stage at 0 s (its loading
node lies outside every run) against 490.0 s. None came later than estimated. The schedule lists ahead. A consumer decides
by the memory budget how far ahead it acts.

Not covered: the first scene of a boot or a continue (step 4); agents that the Lua creates at run time and no cook
lists (S1's `ui_dot` reticle, S2's crafting grid); textures that the Lua builds by concatenation (Jesse's looks and
armour in PlayerChoice.lua); textures that a chore swaps in, which only the package of another dialog lists; scenes
that only a choice's branch reaches when its script node lies outside the scene's dialogs.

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

The parsing of render files (GLB meshes, KTX2 textures, shader shards) and of the sim's chores and clips moves to a
separate Dart isolate group (the owner, 2026-12-01). The group has its own heap and its own collections, so its
scavenges do not stop the UI, the build isolate or the sim, and the parsers stay the same Dart code.
`Isolate.run` shares the UI's isolate group, and a young collection stops every isolate of a group.

- Flutter's AOT runtime makes a new isolate group for `Isolate.spawnUri` with a `file:` URI. The group comes from the
  app's own AOT snapshot, and the VM runs the root library's `main` with the spawn's message. The URI only has to
  start with `file:`. No engine patch is needed. prismarine's `tools/gpu_smoke` checks it (`lib/worker_group.dart`).
  The check's worker makes and keeps half a million small maps for 3 s while the UI's 1 ms timer measures its gaps,
  two runs on each machine (the Windows tablet's own-group outlier of 8.2 ms is one gap on its 4 cores):

  | Machine | Idle p99 · worst | Own group p99 · worst | `Isolate.run` p99 · worst | Group start |
  |---|---|---|---|---|
  | Workstation, Linux, RTX 4060 Ti, Vulkan | 2.1 · 2.5–3.0 ms | 2.1 · 2.5–2.7 ms | 10.8–10.9 · 15.7–17.4 ms | 13 ms |
  | Mac, M2 Pro, Metal | 1.3 · 2.7–3.5 ms | 1.2 · 2.5–2.6 ms | 6.8–7.9 · 9.3–9.5 ms | 11 ms |
  | Windows tablet, Vulkan | 2.0–2.1 · 2.5–2.7 ms | 2.1 · 2.9–8.2 ms | 11.8–12.8 · 18.7–20.8 ms | 15 ms |

  64 MB came back as `TransferableTypedData` on each.
- A worker group starts from `main`: the player's `main(args, [message])` runs the worker when the message starts
  with the worker mark, and the UI side spawns it once per process. The group shares the read-only snapshot pages
  with the UI's group. It deserializes its own copy of the program objects, a few to tens of MB of old space.
- Only core types cross between groups: numbers, strings, lists, maps, typed data, `SendPort` and
  `TransferableTypedData`. App classes do not. Render data comes back as `TransferableTypedData` or as native memory
  by address, laid out as the runner uploads it. The sim's parsed chores and clips are Dart objects and cannot cross
  as they are: they come back in a flat byte form that the sim reads in place or turns into its objects in
  bounded steps.
- The worker group's heap sizes are the process's flags. A size per group needs a small Dart patch, made only if a
  measurement shows the need.
- An engine export that starts a group at a named `@pragma('vm:entry-point')` function is the cleaner form for later.
  It needs an engine release, and nothing above depends on it.

The upload itself stays on the engine's thread. A mesh's upload is ~0.2 ms of the 0.5 ms it costs today.

## File access

The streaming reads go through one reader: a path in the game folder gives bytes or a byte range of a file. No
consumer calls `File` for a scheduled file. The reader resolves the path across the overlays as `sliceFile` does.

An overlay packed into one zip archive ([overlay archives](2026-12-02-overlay-archives-design.md)) is read through
the same reader. The archive's central directory maps each path to its entry. Meshes, textures, records and shards
are compressed with zstd. The worker reads a scene's entries in runs of the archive file and decodes each entry on its
own thread, at 1.5 to 3.6 GB/s a core. Audio and the records that `mappedFile` maps are stored. The schedule's file
indices map to archive entries.

## Collections

- The compaction at the switch's hold slid the whole live heap (1.0–2.4 GB). The engine's rounds of incremental
  compaction replace it: on an engine with the evacuation call the old space is compacted in rounds at the idle
  points (`--gc-rounds`, [perf](../../areas/perf.md) "GC pacing"), and the hold compacts nothing. What the step
  still needs is the check: the compaction inside the holds on both machines, and the rounds' frame cost while a
  scene is made ready ahead. The hold compacts on its own again only when `MemoryRoom` reports the machine short of
  memory and the rounds cannot keep up.
- The preload jobs' garbage leaves the UI's isolate group with the worker group and comes down with the schedule's
  pacing of the sim's parses. Each step reports the scavenges inside the holds.

## Memory budget

Work ahead costs memory: files read, decoded blocks and GPU objects of scenes not yet shown.
A speed-up that loses only when memory is short goes behind a free-memory check and is not dropped. The work ahead
runs wherever it saves time, and `MemoryRoom` limits how far ahead it goes, not whether it runs.

- With room (no pressure, no paging, `MemoryRoom`'s available memory over its floor), the horizon is the schedule's
  next two switches and the files of the next 60 s of every scheduled node.
- Short of room, the horizon is the next switch and the next 15 s, the exe's own `Preload - Seconds of Content`.
- Critical, the work ahead stops and the switch makes ready in its hold, as today.
- An entry ahead lapses when its source scene closes without the scene being shown. A need time that passed is no
  reason: `ScenePreload`'s time is the rest of the dialog that runs, and Ep202's wonderland forest opened 32 s after it.
  A scheduled scene not predicted yet is dropped 30 s after its time. With room a lapsed scene keeps its place while the
  other place serves the scenes coming: the main menu's key art, which only the pause menu's script names ahead, stays
  ready for the end of the episode. Short of room it is let go with `Assets.forget` and `FramePlanMaker.forgetAhead`.
  The run trace's `mem` line gets the bytes held ahead, by kind.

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
The steps that need no worker group go first.

1. The schedule file and the scheduler, with no consumer. Check: for every switch and cut of the replays, the share
   of the meshes and textures of its first plan that the schedule listed before it, and the seconds ahead.
   The work goes on only if the schedule covers most of them; otherwise the listing stays the source.
   S1's packages and the part derived from the flow belong to this step. Check: the same shares on Ep101's route A,
   S1's corpus routes and S2's replays, S2's against its packages alone; an S1 replay's holds with and without them.
2. The schedule drives the predictions. The scenes that `ScenePreload` asks for reach the player with their need
   times, the render host holds two predicted scenes while memory is to spare, and a prediction whose reason went
   stays held then. The in-episode switches already find their render data ready from the predictions; the key art
   was the one switch that made its render data in its hold. Check: no mesh, texture or shard loads in any in-episode
   hold or at the key art; the footprint's median and peak over the Ep205 route on the Mac against today's.
3. Vulkan pipeline states ahead (`RenderPipeline.prewarm`). Check: the first record at the tower, the tower prison and
   the continues on the RTX under 50 ms, against 0.4–1.2 s.
4. Continue and restore schedules. Check: the continue's and the restore's holds against the targets.
5. The adaptive compaction. The engine's rounds of incremental compaction are released; the hold compacts only when
   `MemoryRoom` reports the machine short of memory. Check: the compaction in the holds 0 on the RTX; on the Mac the
   footprint over the Ep205 route within 0.3 GB of today's.
6. The worker group, with the parsing of GLB, KTX2 and shards on it. Check: the UI's making ready per mesh and per
   texture, the scavenges in the holds, the frame gaps while a scene is made ready ahead.
7. The first plan's frame memory ahead, and the listing of an opened scene that its listing ahead already made.
   Check: the listing in the hold under 50 ms; the first plan under twice a steady plan in every switch.
8. Chores and clips from the dialog packages, parsed on the worker group and paced by the schedule. Check: the open's
   lazy loads 0; the worker job time inside holds.

## The owner's decisions

- Continue, restore and the episode's start keep S2's loading screen with the targets above (1–2 s). Only in-episode
  switches and the end of an episode aim at no visible hold. The work ahead of a continue starts only when the menu
  knows the save. A save loaded at once has no time ahead.
- The work ahead may hold up to ~1 GB more footprint while `MemoryRoom` reports room: 60 s ahead with room, 15 s when
  short, none at critical.
- The engine's rounds of incremental compaction replace the hold's compaction.
- The parsing off the UI isolate runs in a separate Dart isolate group, not in native code (2026-12-01).
