# Computation on the ECS store: the chore engine's control

A part of the [design](2026-12-16-ecs-compute-design.md) after [part 2](2026-12-16-ecs-compute-part2-plan.md). The
owner on 2026-12-17: no game data is manipulated outside the ECS store any more. Part 2 moved the numeric poses into
`PoseMix`. The chore engine's control still walks Dart objects in each frame. It sets the times and weights of every
resource binding. The values pass (`updateChoreValues`) mixes the property, Mover and texture values. The walk of the
poses pass writes `PoseMix`'s records. This plan moves that control into components and systems in steps. Each step is
exact on its own and removes the object walk that its system replaces.

## The control as components

The chore engine's control has three layers.

| Layer | Objects now | In the store |
|---|---|---|
| A chore's clock | `Controller` of a root chore: time, speed, fades, end, callbacks | stays in Dart. Lua and the end callbacks drive it. The step writes each live root's time into `ChoreTimeA` |
| A binding's clock | `ResourceBinding` and its manual `Controller`: chore time, time, own contribution, additive mix, length, the updated flag | `Clock` per binding, computed by `ClockStep` |
| A binding's values | the gather of `_Layer`s: property, Mover, path, texture and joint entries, mixed by priority per agent | records per agent, mixed by a system, in later steps |

A nested chore's controller is the controller of the binding that holds it. A nested binding's chore time is
therefore its parent binding's time of the same frame. The bindings run by depth. Bindings of even depth read the chore
time in `ChoreTimeA` of their chore's entity and write their own time into `ChoreTimeB`. Bindings of odd depth read `B`
and write `A`. A stage then reads no component that it writes. Each depth runs on the workers. Each time carries the
run that wrote it. A binding runs only when its chore's time is of this run, which leaves out the bindings of chores
that left the playing list.

## Step 1: the bindings' clocks

The schema `poses.yaml` gains the components below. The pose store becomes the chore engine's store, with one pool of
workers for every system.

| Component | Fields | Written by |
|---|---|---|
| `Clock` | time, own contribution, additive mix, chore time, length, the chore's entity, depth, flags (looping, updated), the rows of the `Time`, `contribution` and `additive` curves, a key search hint per curve | `ClockStep`, or the control for a chore that it updates at once |
| `ChoreTimeA`, `ChoreTimeB` | the chore's time for the next depth, the run | the step for roots, `ClockStep` for bindings |
| `ClockRun` (single) | the run and the depth that `ClockStep` runs | the step |

The asset table `curves` holds each float curve that a binding reads: the key count, the shared tangent mode, the
sorted flag, the times and values and the tangent of each key when they differ. A row is made at a binding's first
bind and not changed after.

`ClockStep` is one `ChunkSystem` per parity over the entities with `Clock`. Per row of the run's depth it does what
`ResourceBinding.update` and `Controller.setTime` did, operation for operation: the chore time, the `Time` curve times
the length through `setTime` (which adopts a zero length), the contribution curve, one minus the additive curve. The
curve kernel is `FloatCurve.evalFloat`'s. The key search hint changes no result.

Once the engine binds them, the accessors of a binding's controller and of the binding itself read and write their
`Clock` row: the time, own contribution, additive mix, length, looping, chore time and updated flag. A root's tree is
bound at the first values pass after its play. It is unbound when the root leaves the playing list, with its values
copied back. A snapshot writes and reads the same fields through the getters. Its bytes do not change. An engine that
reads a snapshot lets the rows of its old roots go and binds the restored roots at its next values pass.

The root controllers' advance stays in Dart, with its end callbacks, `ControllerStop` and fades. The bindings of a
look-at's axis chores have rows too, under an entity of their own that the step does not mark. The solve sets their
chore's time in the poses pass. `ResourceBinding.update` then writes their rows, as `relativeVelocity`'s update of one
chore does. What goes: the values pass's walk over every root's agents and bindings (`ChoreInst.update` per
root).

## Later steps

2. **The routing as records.** The values pass's gather routes each binding's clip and control values into the
   agent's property, Mover, path and texture mixers. Per agent it becomes records like `Binding.ops`: the value's key
   slot, the curve, the priority, weight, additive mix and mask. A system samples the float curves. Stepped values
   (strings, symbols, handles, location infos) keep a Dart table by key slot that the records index.
3. **The mixes as a system.** The property mixers of each agent by key slot, the Mover's absolute, path, relative
   and transient mixers, as `PoseMixer` does for joints. Float and vector values mix in the system. Stepped values pick
   their entry in the system and resolve in Dart.
4. **The property sets.** `applyChoreProperties` writes each agent's mixed values into its property set in creation
   order, equality-guarded. The key callbacks run in that order. The boundary: the system writes each agent's
   changed key slots in first-write order into a per-agent output pool. The apply step walks only agents with
   changes and hands the values to the property sets, which stay Dart objects until the part that moves them.
   The keys' first-write order and the agents' creation order must be kept, as the key callbacks run in that order.
5. **The poses pass's walk.** The records of `PoseMix` come from the same routing records, written when a binding's
   clock or its routing changes. The walk over bindings in each frame goes.
6. **Roots and look-ats.** The root controllers' time and fades as a system with end flags that Dart reads for the
   callbacks; the look-at axis chores as bindings of the look-at's row.

## The design of steps 2 to 6

### The value mix: steps 2 and 3

Steps 2 and 3 are built together, for the property, texture and Mover values. Records without the system that mixes
them would only move the gather's work.

**Key slots.** Each mixing key gets an int slot at its first use: a property's crc, its transient form (flag
0x100000) or a texture value's kind and crc. The slot holds the crc, its use (persistent, transient or texture) and
whether it is `Scene: Location Info`, which `dropLocation` leaves out. A `Control` keeps its slot, its kind and the
first row of its curves. The kinds are those of the mixer's ops that the first write of a key picked:

| Kind | Values | Mix |
|---|---|---|
| float | a float curve, a row of the `curves` asset table | `FloatOps`' arithmetic in the system |
| vector | 2 to 4 float curves, consecutive rows | per channel, `_ColorValues`' lengths and order |
| stepped, handle | a Dart object that the control samples, by its index in the agent's object table | the system picks the entry, Dart reads the object |
| location | a `LocationInfo` map, resolved up the remap chain, by its index | the Location Info rule, picked in the system |

**Records.** One entity per driven agent with `ValueMix` (the run, the count of layers, an `ops` pool of eight f64
words and a `vals` pool of literal joint values) and `ValueOut` (an `out` pool and the count of its key slots). The
control writes each agent's records in the gather's order, as the pose records are written:

| Op | Words |
|---|---|
| `value` | layer, slot, the first curve's row or the object's index, time, priority, weight, additive mix. The op word holds the kind, the channels, the additive flag and the Location Info flag. The mask weight of a leaf value is its weight |
| `joint` | layer, Mover mixer, the value's record in `vals`, priority, weight, additive mix, with the additive flag |
| `merge` | parent, child, priority, outer additive mix, mask scale of the key slots, the flags that leave out Location Info, the key slots or the Mover mixers, that send the path mixer into the absolute one and that pick the transient rule |
| `finish` | the agent's layer, the transient rule |

**The system.** `ValueMixSystem` runs over the agents of the run on the pose store's workers. Per agent it keeps cells
of (layer, slot) in each layer's first-write order, as `_Layer._slot` kept its live slots. A `merge` opens the
parent's cell for each of the child's cells before it adds the child's main and additive parts, as `addPartsAt` did.
It mixes each cell as `mixParts` does for the cell's kind: the one-entry path, the sort of the live entries by
priority, the groups, the shown values, the additive part and its mask. The Mover mixers are four joints of a
`PoseMixer`, whose kernels are `mixJointParts`' arithmetic, with the velocity rule of the relative mixer and the
transient rule of `EngineRules.transientUnderPersistent` at each merge and at the finish. The finish writes each key
slot with a main value (the slot, the kind, the coverage and the value or the object's index) and then the parts of
the absolute, relative and transient mixers.

**The boundary to step 4.** `ValueOut` is the per-agent output pool in first-write order. The values pass fills each
agent's state from it. `AgentState`'s property maps and the snapshot keep their form, and `applyChoreProperties` writes
every mixed key each frame as before, equality-guarded: a key that Lua changed since the last frame takes the chore's
value again. "Changed" in step 4 therefore means the keys that the mix gave a value in this frame.

**What went.** `_PropSlot`, `_FloatValues`, `_ColorValues`, the props of `_Parts` and their mixes in `addPartsAt` and
`_finish`, the layer's mover, path, relative and transient lists with `_mixed`, `_mixedVelocity` and
`_mixedTransient`. The targeted blocking, the walk paths, the mirror and the outer frame stay in the control, which
writes their results as literal joint values. A regated agent's records are written again and run alone.

### The look-ats' axis chores: step 6, in part

The clocks of a look-at's axis chores carry an `AxisClock` tag. The solve writes the axis chore's time into its
entity's `ChoreTimeA` with a run of its own, and an axis clock step, a `ClockStep` over the tagged rows, sets its
bindings one depth at a time in place of `ChoreInst.update`. The values pass's clock step leaves the tagged rows out.

### The audio walks

The clocks of voice, sound and snapshot resources carry a `SoundClock` with their place in the walk over the playing
chores, which the bind gives in that walk's order: a nested chore's resources before the resource that holds it, and
the roots in play order, as they are bound. `soundBindings()` queries those rows, keeps the updated ones, sorts them by
their place and gives their bindings. The engine's `_emitEvents` and the bridge's `_updateChoreSounds` take their
resources from it in place of a walk over every binding of every playing chore. Their decisions, the block watcher
and the events stay in Dart. The bridge still walks the chores played since the chore update and those removed since
the controller pass, which have no clocks.

### Not built

- **Step 5, the routing on change.** The poses pass reads the controllers after Lua's key callbacks and the Movers of
  the frame have run, and `relativeVelocity` updates a chore's bindings in between. Records that last from frame to
  frame need the binding's contribution, its own times its chore's, and each controller's active and paused flags in
  the store, which `Controller` keeps in Dart. They also need a change signal for every input of the routing: the
  playing list, a binding crossing 1e-5, its updated flag, the pose order's crossings, the slice's agent epoch, a
  look-at's solve and an agent's skeleton. The look-ats and `SkeletonPoseValue`s write values that change in each
  frame. That is the next part's design: the controllers' flags as rows, a contribution step at the poses pass, and
  records that name their binding's clock.
- **Step 6, the roots' time and fades.** The callbacks of the controller pass run inside it: an end resumes a Lua
  thread, which can kill, pause or set the time of a root later in the pass, and a root played there is advanced in
  the same pass. A system that advances every root at once would need each controller's version to find the roots that
  a callback changed, and `Controller.advance` stays for the clip layers. The pass costs a few microseconds.
- **The clocks' change logs.** prismarine e32283d, at the pin, skips the sort of the change logs of a store without
  readers, which was the cost that step 1's profile found. What is left is one array store per changed row in the
  slot's log, which a schema option of prismarine_ecs would leave out.

## Checks

Narrow checks while working: mcsm_chore's tests and one fingerprint window. Once at the end: the fingerprints of Sky
City (ep105-A), Beacon Town, Fred Town, the courtyard, the escape and D1's route; digests in Beacon Town and the
escape; captures on the RTX, D1 included; `alloc_check`; tests, lints and `flutter analyze`. The sim tick, `g.chores`
and `g.movers` in Sky City, Beacon Town and Fred Town against main on the RTX.

## Results

Step 1 is built. The branch is measured at e68c46c38 with prismarine b38d792, against main 22a116e03 (the player
`app-m7`, whose sim code is main's) and the base 479790f58, part 2 with prismarine b38d792.

### Exactness

- `route_bench` fingerprints are main's byte for byte: the courtyard (ep102-court to 20 s), D1's route (the treehouse
  seed to 60 s), the Witherstorm escape (origperf-wither to 800 s), Beacon Town (ep201-owner to 490 s), Fred Town (route
  20261121-214458 to 1620 s) and Sky City (ep105-A to 2417 s), with the poses and the clocks on 4 workers.
- Plan digests over a replica are part 2's, which are main's, in Beacon Town, the escape and the courtyard, 30 each.
- Captures of the player on Vulkan are main's byte for byte: D1 24 frames, Beacon Town 8, Fred Town 5, the courtyard
  4, with the same events and audio.
- `clock_step_test` compares every binding's time, own contribution, additive mix, chore time, length and updated flag
  with `ChoreInst.update`'s over three depths on one isolate and on 2 workers. A third case has 400 chores outgrow the
  curves' table while the pool starts again.

The first full pass found D1's route different from main in frames 2 to 4 and 1083 to 1084: the cloud stage stood in
its rest pose. The clocks' entities fill the pose store, which is then made again in the middle of the poses pass. The
store moved its frame when it was made again. The records that the agents had gathered before it were then emptied at
their commit. Those agents mixed nothing in that frame. The store keeps its frame now. Two more faults came out with
the clocks, which make the store and the asset tables again more often. A pool that started over tables that a later
start had retired read past their ends. A start now waits for the start before it and drops its pool when the tables
were made again meanwhile. AOT boxed the double of each call of the controllers' setters, about 2.7 KB a frame. The
accessors are inlined now.

The base, part 2's player, failed in Sky City's first timing run with the first of these faults: a pose worker read
past the end of a retired plan table. Part 2 keeps that fault unless 384b1b9df goes onto main with it. The fix of the
store's frame, e68c46c38, applies to part 2 alone too, wherever a store is made again in the middle of the poses pass.

### Allocation

`alloc_check`, KB a frame of the sim's isolate:

| Window | main | part 2 | branch |
|---|---|---|---|
| Witherstorm escape | 107.5 | 105.9 | 106.0 |
| Beacon Town | 90.2 | 89.8 | 89.8 |

The Fred Town window fails on every tree, as its run finds no store bundle of checkpoint 69. The courtyard window starts
in another scene. `alloc_run --phases` over the escape gives the sim's phases of the base and the branch within
21 bytes a frame of each other.

### Tests and lints

The tests of mcsm_chore, mcsm_runtime and the player's sim pass. mcsm_game's pass but for the snapshot test, which
compares a live session with a restored one field by field: the live session's binding controllers held stale fields
while their values were in the store. `releaseClocks` takes them back into the objects before the comparison. The test
passes alone with it (c35340168, after the full pass). The lints `code_shape`, `alloc` and `game_names` pass.
`privacy_check` finds only the paths that `pin.dart link` wrote into `pubspec.lock`. `lint analyze` on the workstation
fails as on part 2's tree, on the HDR mod and Flutter packages that its container does not resolve and on the missing
`cargo-clippy`. `flutter analyze` of the player gives the 7 infos of part 2's tree.

### Timing

The player on the RTX under the timing lock, release builds, each route from its start without snapshots, the poses
and clocks on 4 workers, ms at p50, p90 and p99 of the window: Sky City 2375 to 2416 s, Beacon Town 435 to 490 s,
Fred Town 1601 to 1620 s. Load is the machine's load average at the run's start and end. The runs of one round are
back to back. The first round of Sky City ran beside this branch's test suites. The base's Sky City run of that round
stopped at the fault above.

| Window | Run | Load | Tick | Movers | Chores |
|---|---|---|---|---|---|
| Sky City | main r1 | 8.9, 17.7 | 14.78 / 18.24 / 25.22 | 7.60 / 9.65 / 12.94 | 4.06 / 5.05 / 7.41 |
| | branch r1 | 6.4, 4.4 | 6.19 / 7.35 / 10.03 | 2.59 / 3.20 / 3.98 | 1.90 / 2.27 / 3.26 |
| | branch r2 | 1.5, 1.6 | 4.49 / 5.73 / 7.60 | 2.00 / 2.41 / 3.10 | 1.25 / 1.63 / 2.30 |
| | main r2 | 1.4, 1.7 | 5.74 / 6.61 / 9.04 | 3.17 / 3.65 / 4.82 | 1.37 / 1.59 / 2.37 |
| | main r3 | 2.2, 2.3 | 5.76 / 6.58 / 9.81 | 3.19 / 3.64 / 4.92 | 1.34 / 1.56 / 2.72 |
| | branch r3 | 1.6, 1.7 | 4.51 / 5.70 / 8.02 | 1.98 / 2.40 / 3.08 | 1.27 / 1.65 / 2.44 |
| Beacon Town | main r1 | 4.4, 3.3 | 4.59 / 5.72 / 7.05 | 1.61 / 2.02 / 2.60 | 0.99 / 1.22 / 1.56 |
| | base r1 | 2.4, 1.8 | 3.45 / 4.12 / 5.07 | 1.05 / 1.27 / 1.52 | 0.76 / 0.87 / 1.08 |
| | branch r1 | 1.4, 1.7 | 3.52 / 4.15 / 5.11 | 1.13 / 1.32 / 1.60 | 0.76 / 0.86 / 1.03 |
| | branch r2 | 1.8, 2.5 | 3.56 / 4.26 / 5.14 | 1.14 / 1.37 / 1.66 | 0.77 / 0.89 / 1.09 |
| | main r2 | 1.5, 1.5 | 3.67 / 4.43 / 5.58 | 1.31 / 1.61 / 2.00 | 0.78 / 0.89 / 1.14 |
| Fred Town | main r1 | 1.2, 3.0 | 3.50 / 4.62 / 6.42 | 1.15 / 1.42 / 1.82 | 0.73 / 0.97 / 1.35 |
| | branch r1 | 1.6, 2.9 | 3.29 / 4.08 / 6.14 | 0.90 / 1.08 / 1.39 | 0.74 / 0.92 / 1.22 |
| | branch r2 | 1.3, 3.6 | 3.30 / 4.13 / 5.53 | 0.90 / 1.12 / 1.40 | 0.76 / 0.97 / 1.25 |
| | main r2 | 1.9, 2.7 | 3.48 / 4.18 / 5.78 | 1.14 / 1.37 / 1.69 | 0.72 / 0.86 / 1.22 |

On a quiet machine the chores phase stays where main has it: 1.37 and 1.34 ms against 1.25 and 1.27 in Sky City,
0.78 against 0.77 in Beacon Town, 0.72 and 0.73 against 0.74 and 0.76 in Fred Town. The base's 0.76 ms in Beacon Town
is the branch's. The step moves the bindings' clocks into the store and onto the workers without a measurable change
of the values pass, whose time is in the gather and the mixes of the later steps. The tick falls by 1.25 ms in Sky
City, 0.1 ms in Beacon Town and 0.2 ms in Fred Town, all of it in the movers phase of part 2's poses.

A profile of the branch's sim isolate in Sky City (perf at 999 Hz over 20 s, 5,739 samples) shows where the step's
time went. The clock step's runs, the hand-off to the workers included, are 2.0 % of the sim's samples. The pose
store's `beginFrame` is 5.0 %, nearly all of it the sort of the change logs at `publish`: every binding's `Clock`,
`ChoreTimeA` and `ChoreTimeB` change in every frame, a few thousand ids that no reader of the store asks for. The
step's saving in the chores phase is paid back there, in the movers phase.

### Open items

- The change logs of the clock components cost about what the step saves. The clock components need no change log,
  or the pose store no sorted logs, as nothing queries them by change.
- `ResourceBinding.update` still runs in Dart for the look-at axis chores and `relativeVelocity`, 1.5 % of Sky City's
  sim with its curves.
- Two more walks over every binding in each frame remain: the audio bridge's `_updateChoreSounds` (2.0 % of Sky City's
  sim) and `_emitEvents` (1.4 %). Both watch the blocks and contributions of sound and voice resources and are the
  next candidates for a system over the clocks.
- The root controllers' advance, the values pass's gather and mixes, the property sets and the poses pass's walk are
  steps 2 to 6 of this plan.
- Curve rows are not reused. A chore that the slice loads again adds its curves again.
- The full mcsm_game suite did not run again after c35340168. Its snapshot test passes alone.
- The speed-up by the number of workers was not measured.
