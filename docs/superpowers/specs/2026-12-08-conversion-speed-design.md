# Conversion speed

## Goal

A first conversion of both seasons for both Jesses took 106 minutes on the workstation (a Ryzen 7 5800X of 8 cores
and 16 threads, 4 Parallel Tasks) and longer on the Mac. Release 0.3.0 asks for a conversion several times faster,
within the space that the setup already shows and checks: the staging of each running task and a new season's loose
first episode (`setup_estimate.dart`). This design measures where the time goes, lists the options with their gains
and their disk cost and sets the plan. Every step keeps the converted files byte for byte.

## The profile before

### One conversion

The workstation's log of 2026-12-07 (`apps/mcsm_player/test/app/setup/tool_lines/workstation_conversion.log`, the
finish times in `$MCSM_DATA/evidence/setup-estimates/`) has three parts.

| Part | Minutes | What runs |
| --- | --- | --- |
| S1's first episode alone | 5.3 | Ep101 sliced, cooked and built into the season, one thread |
| S2's first episode alone | 20.3 | Ep201 the same way, one thread and impellerc's processes for 2.4 minutes |
| The rest, 4 tasks at once | 68 | 26 overlays, each in a process of its own, each one thread |

The first part leaves 15 of 16 threads idle for 25 minutes and the rest leaves 12 idle. Ep205, the last S2 episode,
ran alone for its last minutes.

### One overlay, phase by phase

`MCSM_TIMES=1` makes the slicer print each phase's time, the time of its archive writes, its wait for the workers and
the process's resident memory, on Linux also its CPU time and file bytes. The cook prints each scene's time. S1's
Ep102 and S2's Ep202 on the Mac (an M2 Pro of 12 cores, deep in swap, its load between 10 and 60 from other work) and
Ep202 on the workstation (load near 3), each with the tool of `land-025`:

| Step | Ep102, Mac | Ep202, Mac | Ep202, workstation |
| --- | --- | --- | --- |
| slice: walk | 41 s | 28 s | 36 s |
| slice: textures | 43 s | 416 s | 453 s |
| slice: meshes | 13 s | 41 s | 55 s |
| slice: clips | 19 s | 22 s | 30 s |
| slice: records | 21 s | 20 s | 26 s |
| slice: materials | 2 s | 13 s | 58 s |
| slice: S2's shaders | | 78 s | 12 s |
| slice: glTF materials | 3 s | 24 s | 28 s |
| slice: choice logs | | 19 s | 24 s |
| slice: `.fscene` files | 13 s | 9 s | 11 s |
| slice: the other phases | 20 s | 30 s | 39 s |
| slice in all | 175 s | 700 s | 772 s |
| cook: records | 13 s | 20 s | 23 s |
| cook: library forms and scenes | 122 s | 231 s | |
| cook: schedule | 2 s | 2 s | 3 s |
| in all | 311 s | 953 s | |

The slicer and the scene cooks used one thread: the slice of Ep202 took 676 s of CPU in 772 s. The tool's peak memory
was 2.0 GB for Ep102 and 8.1 GB for Ep202.

The time hides in five places.

- One thread does everything but impellerc. Every phase converts its files one after the other.
- The same file is read again and again. The walk parsed each animation and skeleton once for each pair that the
  Lua-picked clips weigh: 25 s of Ep102's 41 s. Each scene's cook decoded the 28 MB agents record and hashed it with
  the manifest: 0.85 s of each of Ep102's 94 scenes, 80 s of its 118 s. Each `.fscene` indexed the whole manifest.
  S2's shaders phase read each mesh's glb head three or four times.
- The slicer's thread compressed every file of the slice with zstd at level 9: 60 s of Ep202's textures once the
  textures converted on other threads.
- The same textures convert again. An episode's female overlay mounts nearly the same texture files as its episode:
  of the 3,166 textures of Ep202's boot, 4,210 MB, the female boot reads 2,988 with the same bytes, 4,207 MB. Ep201's
  boot has 2,427 of them with the same bytes, 1,276 MB: the large lightmaps are each episode's own.
- The workstation's data disk is a disk with platters. While other jobs write there its I/O pressure stays
  near 60 % and a phase that writes waits: Ep202's rigs took 195 s in place of 6 s once. A made overlay is written
  three times or more: the staged slice, `cooked.zip` again by each of the cook's three steps, and the overlay put in
  place.

## Options

| Option | Gain | Disk |
| --- | --- | --- |
| A. Workers inside an overlay: the slicer's phases and the scene cooks convert their files on isolates | the idle threads of the first episodes and of the 4 tasks | none |
| B. Each file read once: the walk's joint cover, the cook's agents and hashes, the scenes' index, the mesh heads | 25 s of each slice, 80 s of each S1 cook | none |
| C. The archive compressed on a pool of threads, entries in their order (prismarine's queued writer) | the slicer's thread free | none |
| D. A texture whose source and name are the same is taken from the overlay that the same commit made | most of a female overlay's textures, a third of an episode's | a list of a few hundred KB per overlay in staging |
| E. Both seasons' first episodes side by side | about 5 minutes of the serial part, 9 measured | the two loose first episodes at once, 14.5 GB in place of 12.6 GB |
| F. Fewer tasks with more threads each | the memory and the staging of the tasks that go | lower: 4.7 GB of S2 staging for each task fewer |
| G. One fold of `cooked.zip` per made overlay | the writes of two folds, 10 to 16 s of an S1 overlay on the disk with platters | none |
| H. A female overlay over its episode in place of the season | half the female overlays' 26 GB and their making | a format change and a migration |

A, B and C keep every file and change no format. D keeps every file: a texture's files depend on its source file
alone (`convertTexture` reads the `.d3dtx` and nothing else), the list records the commit and each file's size and
CRC, and the slicer takes a file only when the overlay holds it with that size and CRC. F changes no file and lowers
the peak. E raises the peak that the setup shows and changes `game update`'s order, which another branch works on. G
and H change the folds and the game folder's form.

## The plan

A, B, C and D first, in that order, each with its proof, then E once the balance of each season had landed in
`game update`. F, G and H go to the coordinator and the owner: G changes `game update`'s steps, F the setup's Auto and
its estimates, H the game folder's form.

- The workers are isolates of one pool (`tools/mcsm/lib/src/work_pool.dart`). A job carries its file's name, a worker
  mounts the boot and the main menu's sets as the slicer does and converts, and the slicer takes the outputs in the
  order of its jobs. The slice holds the same files whatever the count of workers. `MCSM_THREADS` sets the count. By
  default it is one for each logical processor, at most one for each 768 MB of the memory that the system has free
  and at most one for each 900 open files of the process, whose limit is raised to its hard limit first
  (prismarine_jobs' `raiseOpenFiles`). `game update` gives each task its share, as it does for impellerc.
- The phases on the workers: the textures, the records, the materials, the clips, the rigid meshes and the choice
  logs. The walk, the rigs, the banks, S2's shaders and the glTF materials stay on the slicer's thread. S2's shaders
  on four workers took a slice past 12 GB, each worker with its own copy of the shader packs and the materials'
  native forms.
- The scene cooks run on the same pool, with the hashes of the manifest and the agents and the rigs by scene from the
  cook. The branches, the symbols and the agents cook on isolates of their own.
- The archive's queued writer is prismarine's (`prismarine_archive`, branch `fix-slicespeed`).
- A slice of `game update` lists its textures beside it in staging (`<slice>.textures.json`) with the commit, each
  texture's source SHA-1 and stem and its files' sizes and CRCs. A later slice of the same commit takes the textures
  of its season's first episode and, for a female overlay, of its episode, raw from their archives.
- With more than one task, `game update` makes the two new seasons from their first episodes side by side, each in a
  run of the tool of its own (`--new-season`) with half the processors. The balances keep their order and their
  handshake: they start after the episodes' runs, S1's beside S2's runs and S2's last. The setup's space estimate holds
  both loose stagings at once and its time estimate counts the longer first episode.

## Proof

- Each step's slice of Ep102 and of Ep202 is compared file by file with the slice of `land-025`
  (`tools/mcsm/tool/slice_same.dart`), the cooked cache included: 44,655 and 46,420 files, none differs.
- A female overlay made with textures taken from its episode is compared with the same overlay sliced without them
  (`slice_same.dart --view`), for Ep101 and Ep202.
- The first episodes made side by side are compared with the same made one after the other: each archive of the
  seasons and of Ep101 and Ep201 holds the same entries with the same sizes, methods and CRCs, and the same
  `metadata.yml` files.
- The D1 reference stays as it is: the player reads the same files.

## Results

| Run | Before | After |
| --- | --- | --- |
| Ep102 on the Mac, slice and cook | 311 s | 88 s |
| Ep202 on the Mac, slice and cook | 953 s | 400 s |
| Ep202 on the Mac, peak memory | 8.1 GB | 6.0 GB |
| Ep202 on the workstation, slice and cook, alone, load 3 to 8 | 1,516 s | 460 s |
| A first conversion on the workstation, 4 tasks, both seasons and Jesses, before E | 106 min | 132 min |
| Its S1 part, from the start to the last S1 overlay | 56 min | 48 min |
| Its CPU time | | 429 min, 3.3 threads busy on average |
| Both first episodes on the workstation, one after the other and side by side (E) | 1,536 s | 973 s |
| A first conversion on the workstation, 4 tasks, both seasons and Jesses, with E, quiet disk, to the last overlay | 106 min | 95.4 min, 88.4 min with KTX2 |
| The same with both balances, which 0.2.5 added | | 112.5 min, 102.3 min with KTX2 |
| Its first playable episode of S1 and of S2 | 5.3 and 25.6 min | 4.5 and 13.0 min, 4.8 and 12.1 min with KTX2 |
| Its S1 part, from the start to the last S1 overlay | 56 min | 33.5 min, 29.9 min with KTX2 |
| Its CPU time | | 537 min, 4.8 threads busy on average, the disk busy 63 % |
| Ep102 and Ep202 on the workstation, slice and cook, alone, after that conversion | | 190 s and 578 s |
| A first conversion on the Mac, 3 tasks, KTX2, estimated from the single episodes | | about 82 min to the last overlay, 88 to 96 min with the balances |

On the Mac, a disk without platters, an overlay takes a third to two fifths of its time before. The workstation's
first conversion (`$MCSM_DATA/evidence/slicespeed/workstation/`) did not gain. Its staging and game folder are on the
disk with platters, whose I/O pressure stayed between 20 and 70 % from this run and from other jobs that copied
large folders at the same time. The run kept 3.3 of 16 threads busy on average: it waited for the disk, not for the
processors. Its S1 part gained a seventh. Its S2 part lost: four S2 slices at once, each with four workers that read
the install's archives at random places, took 19 to 24 minutes each, where the run of 2026-12-07 made each S2 overlay
in about 19 minutes. A new season's first episode is staged as loose files on that disk: Ep201's slice took 710 s and
its build and packing 242 s.

The disk with platters does not explain the four S2 slices alone. Two A/B runs on the workstation, each with the
install's archives dropped from the file cache first, read the archives once from start to end before the slice:
Ep202 alone took 460 s without it and 471 s with it, and four S2 slices at once took 534 to 700 s without it and 539
to 693 s with it. The S2 overlays' 19 to 24 minutes in the first conversion came from the other steps of the other
tasks, cooks, folds and putting in place, and from other jobs on the same disk, which copied 54 GB at the time.
Neither the read ahead nor a test of the disk's kind stayed in the tool.

Side by side, the two first episodes took 973 s where one after the other they took 1,536 s: Ep101 330 s and Ep201
918 s, with the disk busy from another agent's runs in both (load near 7). The peak of the folder stayed at 15.6 GB in
both, as S1's staging is gone before S2's loose staging is at its largest.

The textures that an overlay took from another of the same commit: 2,048 of Ep103's female overlay's 2,066, and of
each female overlay between 93 % and 99.7 %. The disk's peak of the run's folder, its staging, its data and its game
folder, was 56.5 GB for a game folder of 52.8 GB.

Two first conversions ran on the workstation while no other job used its data disk: one with the tool of `d9840d91`, the
queued writer and E included, then one with the tool of `fd2e777d`, which writes textures as KTX2 alone. Both ran as the
setup runs it, `game update --stop-with-stdin --ask-to-balance --jobs=4` with both installs, each `ready to balance`
answered at once. The data of each are in `$MCSM_DATA/evidence/calibrate-030/` and its `ktx2/`, with the disk's use, the
load and the I/O pressure every 5 seconds.

In the first, the first episodes took 4.5 and 13.0 minutes side by side, the load near 6 and the processors 29 % busy.
S1's 15 other overlays took 20 minutes on 4 tasks, the load near 11. S2's runs and S1's balance then shared the disk,
busy 77 % of the time with the I/O pressure at 45 %. The processors were 23 to 33 % busy until the end. The S2 overlays
made beside S1's balance took 30 to 49 minutes and those after it 7 to 19. The female overlays, which take their
textures from their episode, took 7 to 17 minutes against 19 to 41 for S2's male overlays. The balances took 24.3
minutes for S1 and 17.1 for S2. The conversion is bound by the hard disk: the whole run kept 4.8 of 16 threads busy on
average.

The second took 102.3 minutes, 88.4 to the last overlay, for a game folder of 22.2 GB in place of 25.8 GB. Its first
episodes took 4.8 and 12.1 minutes and S1's other overlays 18 minutes. The S2 overlays made beside S1's balance took 30
to 49 minutes again, with the disk busy 85 % of that time. Those after it took 7 to 15. The balances took 27.9 minutes
for S1 and 13.9 for S2. The setup's estimates follow this run.

The Mac's estimate scales each season's overlays and the balances of the second conversion by the Mac's single episodes
made alone over the workstation's (0.46 for Ep102, 0.69 for Ep202, both before KTX2) and places them as the setup does
on 3 tasks: 4 threads each, as each of the workstation's 4 tasks had. It leaves out the Mac's 16 GB of memory, which
three S2 slices of up to 6 GB each exceed. The Mac's single episodes ran beside other work (load 15 to 49). With 2 tasks
the same scale gives about 97 minutes to the last overlay.

The first conversion's folder read whole (`mcsm game check --files`) passed: 524,433 files of 79.4 GB, none damaged, in
198 s. The second's passed with 465,346 files of 75.4 GB in 165 s. The views of Ep102 and of Ep103's female overlay are
the same as the shared game folder's, file by file (44,656 and 37,003 files). Ep202's and Ep205's female overlay's views
differ from it only in `cooked/`: the S2 shader bundles and the records that hold their hashes (155 and 170 files). The
shared folder's S2 programs were cooked at an earlier commit and prismarine pin. Ep202 made alone at the same commit
holds the same shader bundles and every file the same but three lists of names (`manifest.json`, `cooked/schedule.json`,
`cooked/symbols.json`) and two chores whose names differ in case (`ui_quicktimeEvent_promptFail` beside
`ui_quickTimeEvent_promptFail`). The balanced season holds those chores with the spelling of another episode. The
treehouse differs from the shared folder in `cooked/symbols.json`, which was not traced.

## Open

- `game update` keeps each archive that a balance replaced open until it ends (`PackedLayer.forget` drops the layer
  without closing its `Archive`). The disk of the first measured conversion held 50 GB of deleted archives at its end
  and peaked at 76.1 GB beside a folder of 52.7 GB, the second's 70.0 GB beside 40.1 GB.
- A season's balance runs on the main isolate of `game update`. While S1's balance read and cooked, the tool forwarded
  no line of S2's runs for 14 to 18 minutes and started no run in that time, with tasks idle. On the hard disk the
  balance also made the S2 overlays beside it two to three times slower. A balance on an isolate of its own, or after
  the last run on a disk with platters, would take that time back.
- The workstation's disk with platters bounds a conversion there while other work writes to it. The next steps for it
  are one fold of `cooked.zip` per made overlay (G) and a new season's first episode made packed in place of loose,
  which `game update`'s build would take raw. The slicer's thread as the one reader of the textures and the meshes
  cost Ep202's meshes 139 s in place of 45 s on the Mac. One fold changes the order of `schedule.json`'s lists
  (Ep102's differs) and needs that order made independent of the folds first.
- The last tasks of a conversion run alone with their share of the threads: Ep205's female overlay took 14 minutes
  with 4 of 16 threads while the rest of the machine idled. A task that starts when fewer run could take a larger
  share.
- S2's shaders (80 s of Ep202 on the Mac), the glTF materials (26 s), the banks and the rigs stay on one thread.
- F, G and H wait for the coordinator and the owner. F does not follow from the disk's reads, as the A/B above found
  none to bound.
