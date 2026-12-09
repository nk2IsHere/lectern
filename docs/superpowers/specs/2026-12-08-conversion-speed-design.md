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
| The workstation's first conversion with each balance in a run of its own, quiet disk, to the last overlay | 88.4 min | 77.6 min |
| The same with both balances | 102.3 min | 85.2 min |
| Its balances of S1 and of S2 | 27.9 and 13.9 min | 18.6 and 7.6 min |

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

## The balance in the update

The second first conversion with KTX2 textures took 102.3 minutes, 13.9 of them S2's balance after the last overlay.
Two faults of `game update` and the balance's own work held it back.

- S1's balance ran on the update's main isolate. Its reading and its records ran synchronously and for 14 minutes the
  update passed on no line of S2's runs and started no run. The S2 overlays made beside it took 30 to 49 minutes and
  those after it 7 to 15.
- `PackedLayer.forget` dropped a layer without closing its archives. Every archive that a balance or another rewrite
  replaced kept its space until the tool ended: about 48 GB at the end of that conversion.
- S1's balance took 27.9 minutes: 7.2 reading and hashing every file of the contested units, 7.7 writing the season's
  archive, 4.8 the episodes' archives, 1.6 hashing every file that the episodes read again and 6.5 cooking every
  episode's records again, as the files that the season took from later episodes made the records read as stale.

The changes:

- With several runs at once a balance has a run of the tool of its own (`game update --balance-only`, `balanceApart`),
  started as the runs of `--jobs` are. The update keeps the `--ask-to-balance` handshake, the order of the balances
  and the season's `unbalanced:` mark and it reads the season and its episodes again once the run ends. A run that
  fails without its own line gets the line `<season>: the balance stopped (…)` from the update. With one task the
  balance stays in the update's process.
- `PackedLayer.forget` closes each archive that this isolate's layers opened and whose file was replaced or deleted
  since, of the forgotten folder and of folders that no layer reads, such as a remake's staged slice. An archive whose
  file stays is kept open for the next layer of its folder, as a session may still read its files. The balance opens
  its own handle of every archive that it reads and closes them at its end.
- The plan knows each file by its size and CRC-32 from its archive's index, as the content ids and the base records
  do. Files of the same size and CRC whose packed forms (method, packed size) differ, or of which one is a loose
  file, are hashed whole and carry their SHA-256 in their identity. The plan is otherwise the one before: a collision
  of CRC-32 and size between two versions of one path, both packed the same way, is the remaining risk, the same as
  the content ids and the texture reuse take.
- The listing of a season's folder for the units in it ran once for each unit, which made the reading quadratic in
  the units of a folder such as `animations/`. Each folder is listed once.
- The check after the writes looks each path that an episode reads from a contested unit up again and compares its
  size and CRC with the index before. Every entry of each written archive was read back against its source before it
  replaced the archive, the `.pack` and its rename as before.
- The records are cooked again as before: each episode whose records read as older than the season's files.
- A run's scan of the game folder (`migrationTargets`, the season's order of first need, the overlays that apply on
  top) skips the folders whose name holds a dot. A run that started while another put `ep106_female.next` in place
  ended with that folder's `cooked.zip` gone and its overlay was not made.

### Results of the balance

One first conversion ran on the workstation's quiet disk with the tool of `b776348b`, as the setup runs it: both
seasons, both Jesses, `--jobs=4`, each `ready to balance` answered at once, its data in
`$MCSM_DATA/evidence/speedbalance/full/`. It took 85.2 minutes against the 102.3 of the run before and 106 of 0.2.4.

| Step | Before | After |
| --- | --- | --- |
| S1's and S2's first playable episode | 4.8 and 12.1 min | 4.8 and 12.6 min |
| S1's last overlay | 29.9 min | 30.6 min |
| S1 balanced | 57.8 min | 49.2 min |
| The last overlay | 88.4 min | 77.6 min |
| The end, S2 balanced | 102.3 min | 85.2 min |
| S1's balance: reading, placing, archives, check, records | 7.2, 7.7, 4.8, 1.6, 6.5 min | 0.2, 9.8, 3.2, 0.1, 5.3 min |
| S2's balance: the same | 5.1, 1.8, 1.3, 2.2, 3.4 min | 0.1, 2.5, 0.8, 0.1, 4.0 min |
| The S2 overlays made beside S1's balance and after it | 30 to 49 and 7 to 15 min | 23 to 31 and 7 to 12 min |
| The game and staging folders at most | 40.1 GB | 40.1 GB |
| The disk at most and at the end, more than before the run | 70.0 and about 48 GB over the folder | 61.2 and 22.3 GB for a folder of 21.7 GB |

The S2 runs went on through S1's balance: their lines came every few seconds and Ep203 was made at 53.8 minutes, where
before it waited for S1's `balanced` line at 57.8. The S2 overlays beside the balance still took twice the time of
those after it, as the season's new archive of 5.3 GB was written and read back on the same disk. The reading of S1's
balance took 15 seconds: the dry run of S1 took 469 s with the tool before and 22 s with this one, 9 of them the views,
and both planned 94,842 units to the season, 473,600 episodes' copies fewer (32.84 GB) and 2,191 more. No group of files
of the same size and CRC was packed in two ways and no file was hashed. The balanced folder read whole (`mcsm game
check --files`): 465,346 files of 75.4 GB, none damaged, in 169 s.

That tool cooked again only the records of the episodes that were stale before the balance or read a path of a moved
unit in another spelling after it: 11 of S1's 17 and 9 of S2's 11. It gave the files that the season took into its
records the season's time before. Its folder was compared with a copy of the same overlays whose S1 the tool before
balanced, each view hashed path by path (`tool/game_same.dart`). The season's 176,770 paths and the 614,880 of its 17
overlays' views were the same with the same spelling, but `cooked/symbols.json` and `cooked/schedule.json` of 7 of its
episodes. A cook of Ep105 and of its female overlay again from the balanced folder gave the records of the tool before
for Ep105, which the new tool had kept as its staging cook made them. For the female overlay it gave this tool's
records, which the tool before had cooked in its long-lived main process. The records cooked in staging can differ
from a cook of the episode's view in the folder, and a check of each moved path's bytes and spelling does not see it.
The records are now cooked again by their times as before, and the season takes its files with their own times. That
costs the cooks of the 6 S1 and 2 S2 episodes that the run skipped and spares the new compression of 5.8 GB of S1's
records in the season's archive. Neither was timed in a whole conversion.

A season made with the tool as it is now from Ep101 to Ep103 with both Jesses, 6 overlays, was balanced by the tool
before (`game balance` and then the stale records cooked by `game update --migrations-only`) and by this one (`game
update --balance-only`), each on a copy: every view and the season's own files were the same path by path, the records
included, in 138 s and 98 s (`$MCSM_DATA/evidence/speedbalance/subset/`). A balance of a third copy stopped in its
archives step left every episode's view with the same bytes at every path, read whole without damage. Four chores of
Ep102 and Ep103 and their female overlays read with the season's spelling (`skM1_idle_Lukas…` for `skM1_idle_lukas…`)
and the stopped writes left `.pack` and `.pack.new` files beside four archives. The update run again deleted them,
finished the balance and gave the folder of the balance without a stop, path by path.

The disk held 22.3 GB more than before the run at its end, for a folder of 21.7 GB, where the run before kept about
48 GB of replaced archives open. From 45 to 68 minutes it held up to 26 GB more than the folders: each S2 run that had
started before S1's balance had read S1's overlays in its plan and kept their archives open until it ended. A run of the
update now closes every archive of its plan before its work (`SliceOverlays.forgetAll`), which this run did not have.

## Stages beside the first episodes

With 4 tasks a first conversion of 0.3.0 started Ep101 and Ep201 alone, and two tasks idled until Ep101 was made after
4.8 minutes, the S2 side until Ep201 after 12.6. An overlay holds what differs from its season and the season is made
from its first episode, but of an overlay's steps only the putting in place reads the season. The slicing took 59 % of
an S1 overlay and 85 % of an S2 overlay, the slice and the cook together 89 % of both (`stepStart`).

### The order

`game update` with several tasks (`runUpdate` in `game_update_runs.dart`) starts the new seasons' runs first, each with
its share of the processors as before. A task that is free then takes, in this order, a staged episode whose season is
made, an episode whose season is made and, while a new season's run goes on, the stage of a new season's episode
(`game update --stage --slice=<episode>`). A stage slices and cooks the episode's own overlay into staging, as the
episode's run would, and ends. The episode's run takes the staged slice once its season is made and marked unbalanced,
puts it in place and makes its female overlay, which takes its textures from the episode in place as before. A stage
takes no textures from other overlays: its season's first episode may be in work, and the textures that it would take
are the same bytes either way.

A stage that starts beside a new season's run runs at a lower priority. macOS starts it with the utility class of
service (`taskpolicy -c utility`), priority 20 in place of 31 and the utility disk tier, for its whole run. The
background band (`taskpolicy -b`, priority 4, the efficiency cores alone and the background disk tier) was tried first:
on the Mac the stage of Ep102 did nearly nothing beside Ep101 and needed as long as a fresh run once its season was
made. Linux starts it under `nice -n 10` and `ionice -c 2 -n 7`, which it keeps, as Linux lets a process without
privileges only lower its priority. Windows sets its priority class to BelowNormal and back through PowerShell once
its season is made or no new season's run goes on.

A stage cooks its records before its season is made. Once a stop made the season again after a stage, the stage's
records were older than the season's files, and the update cooked Ep103's records again from its view in the folder,
which gave other `symbols.json` and `schedule.json` (the difference of the two cooks above). The records are cooked
from the slice's own files, which hold the episode's whole view, and a take writes records older than the season again
with their own bytes.

### The space

The stages that run or wait for their season number at most the tasks less the new seasons' runs that go on: with 4
tasks two beside both first episodes and three beside the last one. The setup's estimate (`spaceOf`) adds that many
stagings, the largest first, to the first episodes' loose stagings and overlays. With both seasons the overlays that are
made later hold more, and the peak stays where it was. An S2 conversion of Ep201 and Ep202 alone with 4 tasks needs one
staging of 3.3 GB more.

### A stop at any point

The player's setup ends the tool when it quits, and a crash, a kill or a power loss ends it anywhere. Each state that a
stop can leave and what the next update, a Continue, does with it:

| Stopped | Staging and folder | The next update |
| --- | --- | --- |
| In a new season's run | The first episode's loose slice in `work/game/<season>/slices/`, with `made.ok` once its cook finished; the season in the folder in part or whole, as in 0.3.0 | As 0.3.0: a season without its `metadata.yml` is made again and takes a complete staged slice of this commit |
| In a stage, before its mark | The slice's folder without `<slice>.made.ok`; the game folder untouched | Deletes the folder (`its staged slice deleted, as no make takes it`) and stages or makes the episode again |
| Between stages, slices waiting | Slices with their mark; the game folder untouched | Prints `progress: <slice> staged` for each, takes each once its season is made and stages no slice again |
| In a take | `<episode>/metadata.yml` alone, or `<episode>.next` beside it, the staged slice and its mark kept | Puts back or deletes `.next` (`recoverSwaps`), makes the episode again as missing and takes the staged slice |
| After a take, before its staging went | The overlay in place, the staged slice and its mark | Deletes the staged slice, as no make takes it |
| In a balance | As 0.3.0 | As 0.3.0: the season's mark stays and the balance runs again |

A staged slice's mark holds the install, the slice's arguments, its form and the tool's commit, and it is written once
the slice's files are flushed to the disk. A make takes a staged slice only when its mark holds the same text: another
commit, install or form slices it again. The mark is deleted before its folder, and a stop within a deletion leaves a
folder without a mark, which the next update deletes. A season made by the first episode's run deletes its own slice
alone, so the stages beside it stay. The scans of the game folder skip the folders whose name holds a dot as before, the
player offers an overlay only once it is made, and the setup shows a staged slice as waiting at 89 %, its pace taken
from the overlays made from their slicing alone.

### The gain

The setup's measured minutes of the workstation's conversion of 0.3.0 (Ep101 4.8 and Ep201 12.6 minutes side by side, an
S1 overlay 4.6 and 4.1 minutes, an S2 overlay 21.2 and 14.1 for each Jesse) placed in both orders on 4 tasks, without
the disk's contention and the balance's, give Ep102 and Ep103 playable at 5.3 minutes in place of 9.4, S2's later
episodes 1 to 4 minutes sooner and the last overlay at 67.5 minutes in place of 70.7. No full conversion was timed with
the stages.

Two A/B pairs ran on the Mac's SSD with the tools built ahead of time, the tool of 0.3.0 against the stages with the
utility class, each making S1's Ep101 to Ep103 and S2's Ep201 and Ep202 for both Jesses with 3 tasks. The second pair
ran the stages first. Other work loaded the Mac throughout, at a load between 12 and 145
(`$MCSM_DATA/evidence/slicefirst/mac-ssd-ab.tar.gz`). The seconds to each overlay's `made at` line:

| | 0.3.0, first | Stages, first | Stages, second | 0.3.0, second |
| --- | --- | --- | --- | --- |
| Ep101 | 197 | 245 | 168 | 218 |
| Ep102 | 381 | 269 | 213 | 363 |
| Ep103 | 528 | 490 | 386 | 463 |
| Ep201 | 1156 | 826 | 690 | 769 |
| Ep202 | 1879 | 1414 | 1589 | 1398 |
| The end | 2290 | 1890 | 2109 | 1730 |

Ep101 ties within the noise of the load, and Ep201, Ep102 and Ep103 come sooner in both pairs. Ep202 and the end moved
with the load, once for the stages and once against them. The stages stay.

On the workstation's hard disk alone, with the mq-deadline scheduler, the same subset with 4 tasks made Ep101 at 745 s
in place of 577 s and Ep201 at 2076 s in place of 1617 s, and Ep102 and Ep103 at 810 and 786 s in place of 892 and 843
s, with the end at 3062 s in place of 3243 s. mq-deadline does not order the disk by `ionice`, and the stages beside the
first episodes share the disk with them. A conversion on a hard disk under Linux makes its first episodes later with the
stages.

### The proof

Both pairs' folders and the stop runs were compared with the tool of 0.3.0's folder path by path (`tool/game_same.dart`)
and read whole (`mcsm game check --files`). The subset's folder made by the stages was the same as 0.3.0's at each of
its 226,729 paths, on the Mac and on the workstation, and read whole without damage. On the workstation a run with the
stages was stopped by closing its input at its first `staged at` line, continued, killed 3 s into the take of a staged
slice and continued again: the first continue deleted the unfinished slices of Ep101, Ep102 and Ep201 and took the
staged Ep103, the second took Ep102 and Ep103 from staging, and the folder was the same as 0.3.0's at every path and
read whole without damage (`$MCSM_DATA/evidence/slicefirst/`, the workstation's `agents/slicefirst/runs/`). Before the
take wrote the old records again, the same stops left Ep103 with another `symbols.json` and `schedule.json`.

With the episodes split into a base and its layers (format 6), S1's Ep101 and Ep102 with both Jesses and 3 tasks on the
Mac's SSD made the same folder by the stages as by the tool without them at each of its 69,091 paths, the bases and the
layers included. A run stopped by closing its input at Ep102's `staged at` line and continued split Ep101, deleted
Ep101's female overlay's unfinished slice and took the staged Ep102. The continue was killed 3 s into putting Ep102 in
place, and the next one took Ep102 from staging again, without slicing it. Both folders were the same as the tool's
without stages at every path and read whole without damage (`$MCSM_DATA/evidence/slicefirst/mac-proof-format6.tar.gz`).

## Open

- The season's new archive is the most of a balance: 9.8 of S1's 18.6 minutes beside S2's runs, read back against
  its sources. The records cooked again took 5.3 and 4.0 minutes. A freshness of the records against the inputs of
  their cook (its listings and their order included) would spare the cooks whose output stays.
- The records that `game update` cooks in staging can differ from a cook of the episode's view in the folder (Ep105's
  symbols and schedule). The balance's cook brings them to the folder's view, but an episode whose records stay newer
  than its season's files keeps the staging cook, as S2's last episodes in each measured conversion.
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
