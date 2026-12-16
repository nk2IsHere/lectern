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
  on a `WorkerPool` of `MCSM_BUILD_WORKERS` isolates, 2 by default and 0 for none. The store's isolate runs it alone
  until the pool has started, with the same bytes. A light's casters list is read from the bits. Its places of moved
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
