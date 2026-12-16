# Computation on the ECS store: part 4 plan

Part 4 of the [design](2026-12-16-ecs-compute-design.md): the build's gather and the local lights' caster lists as
systems over components, parallel on worker isolates, and the frame source without its walk of every agent. Quick unit
tests and `dart analyze` run on the Mac. Builds, player runs, digests, captures, `alloc_check`, profiles and timings
run on the workstation.

## Where the time goes

Perf profiles of the release player of main 22a116e03 on the RTX workstation (999 Hz with the Dart symbols, 20 s from
each window's start, `worst/runs/c4p-m-*`) give the build isolate's samples. In Beacon Town's free walk (route
ep201-owner from 440 s) 1 % of the samples is about 0.06 ms a plan.

| Part of Beacon Town's build | Share |
|---|---|
| The gather (`_gatherKept`), of it the changed agents' visits | 11.3 %, 8.9 % |
| of the visits: the spheres of agents that moved (`placeAgain`) | 2.4 % |
| The key light's scene box (`shadowScene`), a walk of every agent | 5.9 % |
| The frame's lights (`BuildFrame.lights`), a walk of every agent and each light's memo | 5.1 % |
| The local lights' casters (`localCasters`), of it the walk of every draw (`_gatherEnv`) | 3.0 %, 2.7 % |
| The frame source's walk (`RuntimeFrameSource.agents`) | 2.7 % |
| The rig shadows (`addCinShadows`), of it the rigs' volumes from posed joints | 18.2 %, 9.4 % |
| The plans of kept draws (`meshDrawPlan`) in every pass | 17.8 % |

In S1's Witherstorm escape (route origperf-wither from 761 s) the frame source's walk took 5.9 % of the build, 4.3 % of
it the walk of every agent, which the world's attachments started in every frame. The agents' draws took 41 %, of them
the joints and posed boxes about 12 %, which part 3 takes. The rig files that skin once reads at an agent's first
skinned draw, read whole and decoded in the frame, took 1.75 % (`_skinSource`).

The slowest 3 % of Beacon Town's builds of one plan have 1.5 times the draws of the median ones and take longer in
every pass that keeps draws: the G-buffer 1.9 against 0.6 ms, the main pass 2.2 against 0.6 ms, the local shadows 3.4
against 2.1 ms. The tail of Beacon Town's build follows the view, not the walks.

## Decisions

- **A store of the build's own.** The build's data goes into a `FrameWriter` that the build isolate writes, beside its
  reader of the sim's store. The build's entities are its own draws, which the sim does not know, and their versions
  and change logs are those of the build's frames. The sim's slots are read-only on the build isolate, and a pool over
  a reader writes only native memory of its own, without versions.
- **Entities.** Each env-shadow caster of the drawn view, a draw of its default batches, is an entity
  (`packages/mcsm_look/lib/src/render/ecs/build.yaml`). Its `Caster` holds its sphere as posed and its light groups,
  its `Reach` the local lights that its sphere reaches. The single `Lights` holds the frame's local lights with shadow
  maps of their own by slot, at most 128. A light past the slots is tested on the build isolate.
- **The system.** `ReachLights` is a `ChunkSystem` over the casters whose `Caster` changed, and over every caster in
  a frame whose `Lights` changed. It writes the lights' bits, the bits that changed and the frame. The schedule runs it
  on a `WorkerPool` of `MCSM_BUILD_WORKERS` isolates, none by default. The store's isolate runs it alone without a
  pool and until a pool has started, with the same bytes. A light's casters list is read from the bits. Its places of moved
  casters come from the changed casters' bits and flips.
- **Changes.** The casters that changed come from the agents that the gather visited (`changedDefaultDraws`), not
  from a walk of every draw. A gather that visited every agent, or a frame without kept gathers, still walks every
  caster. With `MCSM_CHANGE_CHECK=1` a walk of every caster reports a change outside the visited agents.
- **The frame source.** A replica that reads the sim's store marks the agents whose attachment a snapshot changed by
  name (`SnapshotChanges.locatedOf`). The frame source then walks only the changed agents while each of them hangs from
  the agent that its indexes hold. An attachment to another agent still makes a walk of every agent.
- **Rigs ahead.** S1's plan maker reads the rig files of a switched scene's agents in the switch's hold, while
  `MemoryRoom` finds 512 MB free, and skin once takes them in place of the file. The sources and their places are
  those of a read in the frame, which keeps the plans.
- **Exactness.** The system does the float64 operations of the code that it replaces in the same order. The light
  groups are kept as their low and high 32 bits.

## Steps

1. The frame source's change walk across attachment changes, and S1's names of the agents kept by list.
2. The build store, `ReachLights` on the pool, the local casters from the store and the changed casters from the
   gather.
3. S1's rigs read ahead in the switch's hold, with `route_plan --read-hidden` of S1.
4. Checks once at the end: digests of Beacon Town, Fred Town, the escape, the courtyard, the Ep106 mansion and Sky
   City against main, captures on the RTX with D1, `alloc_check`, tests and lints, and the build on one-plan frames in
   Beacon Town and the escape against main in two RTX rounds and on 1, 2 and 4 workers.

## Not in this part

- The walks of every agent that the scene box and the frame's lights still make, as queries over components of the
  agents.
- The gather's spheres and view worlds as components that a system places, which needs every reader of a draw's
  spheres to read the store, the warm-ups' gathers included.
- The passes' rows written from the gather's changes, the plans of kept draws that follow the view.

## Results

The branch against main 22a116e03 on the workstation (2026-12-16, `worst/dig/c4-*`, `worst/runs/c4r-*`).

**Plans.** The plans by digest at 30 times of Beacon Town (441 s on), Fred Town (1,603 s on), the escape (757 s on), the
courtyard (3 s on), the Ep106 mansion (1,093 s on) and Sky City (2,376 s on), over a replica through the codec and the
native blocks, are main's. So are the escape's with `--read-hidden`, which read the rigs at the route's start and at
its two switches. With `MCSM_CHANGE_CHECK=1` no caster of Beacon Town changed outside the agents that the gather
visited, after the fix for a draw that the casters list holds twice.

**Captures.** The captures of D1, Beacon Town, Fred Town, the courtyard and the escape with their events and audio,
the sim in its isolate, are main's byte for byte on the RTX under Vulkan. The branch's player ran the reach on its pool
of 2 workers.

**The frame source's walks of every agent.** Over the digests' windows: the escape 6 of 686 walks, the courtyard 2 of
749, the mansion 3 of 1,399, Sky City 19 of 1,342 and Beacon Town 231 of 43,088, against 246 of 43,088 on main.
On main the escape walked every agent in nearly every walk.

**Allocation.** `alloc_check`'s KB a frame on main and on the branch: the escape's build 384.4 and 380.9, Beacon
Town's build 106.7 and 106.8, the sims and the UIs the same. Fred Town's window fails on both trees in the agents' data
copy, as before.

**Tests and lints.** The tests of mcsm_look (289) and mcsm_game (519) pass, as does the store's test on 2 workers. The
frame source's data test of the change walk skipped for want of its slice in the workstation's data copy. code_shape,
alloc and game_names pass. The analyze lint and `flutter analyze` of the player report what they report on main, in
the container's packages that it does not resolve and in files that the branch leaves alone.

**Timing.** The release players on the RTX with `--pace=display`, Beacon Town's free walk (440 to 490 s), the build's
CPU over the frames of one plan at the median/90th/99th percentile in ms, with the local shadows' group and the loads at
the runs' start and end. The branch ran the reach on 2 workers.

| Run | Build | Local shadows | Sim tick, median | Loads |
|---|---|---|---|---|
| main, `c4r-f-r1` | 2.94/4.04/5.03 | 0.87/1.06/1.34 | 3.59 | 5.6–3.0 |
| branch before the dirty lights, `c4r-f-r1` | 3.77/5.46/8.28 | 1.34/1.74/3.25 | 4.13 | 3.1–5.3 |
| main, `c4r-j-r2` | 3.86/5.03/7.03 | 1.10/1.30/1.73 | 5.01 | 4.0–4.3 |
| branch with the dirty lights and marks, `c4r-j-r1` | 5.63/7.75/9.13 | 1.41/1.93/2.20 | 6.98 | 3.7–9.1 |

The branch with 2 workers is slower than main in every pair: the build by 0.8 to 1.8 ms at the median, its local
shadows by 0.3 to 0.5 ms and the sim's tick by 0.5 to 2 ms. The reach dispatched a stage to the workers in every frame,
as a stage counts the rows of every chunk that it visits, while a frame of Beacon Town changes a few hundred casters.
A perf profile of the branch before the marks put the casters' gather at 7.9 % of the build against 2.7 % on main, 3.5
of it an insertion sort of the moved casters' places (fixed) and 0.8 the stage on the pool, 0.5 of it the wait for the
workers. The player now starts no workers by default. That default, the escape, Fred Town, Sky City and the mansion
were not timed, and the speed-up on 1, 2 and 4 workers was not measured: the one run without workers ran at loads of
14 to 29.

