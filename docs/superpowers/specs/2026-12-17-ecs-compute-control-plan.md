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

### The value mix's workers

The value mix goes to the workers when a run has `parallelValueRows` agents or more, 64 by default, and runs on the
sim's isolate otherwise. `MCSM_VALUE_SWEEP=1` in `route_bench` runs each value mix with a pool ready on the sim's
isolate and on the workers, in an order that alternates by run, and prints the median times by the run's agents. The
queue's sweep, µs at the median of each run of the value mix by its agents:

| Agents | Beacon Town, isolate | Beacon Town, workers | Sky City, isolate | Sky City, workers |
|---|---|---|---|---|
| 1 to 7 | 6.8 | 24.4 | 4.3 | 17.9 |
| 32 to 63 | 33.1 | 55.3 | 48.3 | 42.8 |
| 64 to 127 | 84.6 | 52.9 | 77.9 | 59.5 |
| 128 to 255 | 123.9 | 71.4 | 137.2 | 104.9 |

From 64 agents on the workers are faster in both windows. Under 64 the isolate is faster in Beacon Town and the
workers by 5.5 µs in Sky City, which keeps the threshold at 64.

### The routing on change: step 5

The controllers of the bindings keep their active and paused flags in their `Clock` rows, and a root's controller its
own contribution and flags in its `RootClock` row. A routing step runs over every binding at the poses pass's start,
on the workers from `parallelClocks` bindings. It writes each binding's `Weight`: its contribution, which is
`Controller.contribution` computed up the chain of clocks to the root's row, its time and its additive mix. It also
writes its `Routing` bits: the binding contributes (updated and its contribution not under 1e-5), its own
contribution is at 1e-5 or more, its additive mix is under 1, and its additive mix is under 1 - 1e-6. These are the
values that the walk reads, as it would read them at that moment.

The pose records of a sample, a nested chore's merge and a nested chore's cover name their binding's clock in place of
its time, weight and additive mix, and `PoseMix` reads them from `Weight` when it runs, the render step's mix of held
skeletons included. An agent's records before its first finish of a frame are kept with the routing version that
they were written for. The next poses pass keeps them, and its walk leaves the agent out, unless one of these changed:

| Input | Signal |
|---|---|
| A binding's routing bits | the change log of `Routing` in the frame, read through `_bindingOf` |
| A root that plays, binds, unbinds or leaves | the agents of its tree |
| The clip layers, compared with those of the last pass, a forgotten agent, a snapshot read | the routing version |
| The slice's agent epoch, its snapshot reads, its clip epoch, a controller's priority | the routing version |

Some records hold values of the frame that no clock in the routing step holds. A clip layer's and a blend graph's
controllers are not in the store. A `SkeletonPoseValue` writes its bones' values. A look-at solves from the world, and
its axis chores' records are literal. Such records carry patches, each a word of a record with its source or a
condition under which the records hold.

| Records | Words written again in a kept frame | Conditions |
|---|---|---|
| A clip layer's sample | its controller's time and contribution | the contribution under 1e-5 or not, as when written |
| A blend graph | the graph's own contribution, each entry's time and own contribution | the same for the graph, and for each entry its contribution under 1e-5 or own contribution at 0 or under |
| A `SkeletonPoseValue`'s bones | the binding's contribution times the bone's mask and its additive mix, and a moving pose's bone values sampled again | a held pose before its first sample or with one, or past its last, as when written |
| A look-at | its axis clips' times, the samples, merges and covers of its axis chores, and its merge of them | the solution there or not, the routing bits of each binding of the axis chores |

A frame that keeps a look-at's records solves the look-at at the agent's place in the walk, steps its axis chores and
then writes the words. The solve runs once in a poses pass: a walk in the same frame takes its answer. A look-at that
turns a private node keeps its records as well. Its node's value is a Dart mix of the layers' private parts, which no
record holds, and a frame that keeps the records walks the agent's look-ats and nested chores alone for it, writing
no records.
`MCSM_ROUTE_CHECK=1` in `route_bench` walks every agent in each frame and compares the records and values with those
that the routing would have kept, its patches written. It prints the count of differences and the first, and the
counts of records that it would have kept and walked.

### The roots' advance: step 6

A bound root's controller keeps every field that its advance reads and writes in a `RootClock` row: the time, the
length, the time scale, the own contribution, the fade and the flags. The engine writes the scene's time scale into
each row before the pass. `RootStep` steps every row with `Controller.advance`'s arithmetic into the row's next
fields. A step that would run callbacks, the update after the end, the kill of a controller without length or a
fade's end, sets the row's events instead.

The boundary keeps the exe's order. The pass takes the steps in the order of the roots until a root's step has
events. That root and every root after it advance in Dart through `Controller.advance`, from the state that the
callbacks before them left, as an end resumes a Lua thread that can kill, pause or set the time of a later root. A
pass without callbacks takes every step. The roots played in the pass and the clip layers advance in Dart, as before.
The clocks of a look-at's axis chores and of `relativeVelocity`'s chore are set row by row with the clock step's
kernel.

### The audio walks

The clocks of voice, sound and snapshot resources carry a `SoundClock` with their place in the walk over the playing
chores, which the bind gives in that walk's order: a nested chore's resources before the resource that holds it, and
the roots in play order, as they are bound. A root binds at its play. `soundBindings()` queries those rows, keeps the
updated ones, sorts them by their place and gives their bindings. The engine's `_emitEvents` and the bridge's
`_updateChoreSounds` take their resources from it in place of a walk over every binding of every playing chore. Their
decisions, the block watcher and the events stay in Dart.

A chore played since the chore update has its clocks, which are not updated yet, as the walk found its bindings. A
chore removed since the controller pass lets its clocks go. The engine keeps each let-go sound clock's binding with
its place until the next pass, and `soundBindingsOf(gone)` gives those that were updated, root by root in the order of
`gone`, by their place. The bridge takes the removed chores' resources from it. A root that a snapshot's restore left
without clocks binds at the first `soundBindings()`.

### Not built

- **The clocks' change logs.** prismarine e32283d, at the pin, skips the sort of the change logs of a store without
  readers, which was the cost that step 1's profile found. What is left is one array store per changed row in the
  slot's log, which a schema option of prismarine_ecs would leave out. The routing step's signal is a change log, of
  `Routing`.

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

### Steps 2 and 3, the axis clocks and the sound clocks

The branch `fix-control2` is main 383cd04bc with this plan's update and the commits of the value mix (b6e36d8c6 to
cf744bfe4), the sound clocks (9660db161), the axis rows (114b6ea4a) and their tests. 38d5bf999 changes comments only:
`same_code` proves every Dart file the same, and the generated tables of the schema, whose comments changed, are the
same bytes. The checks below ran on 114b6ea4a unless a line says otherwise. The full pass of the brief was stopped
when the coordinator took the checks into its own queue.

#### Exactness

- `route_bench` fingerprints are main's byte for byte in Sky City (ep105-A to 2417 s), the escape (to 800 s) and the
  courtyard (to 20 s). Beacon Town (to 490 s) is main's with the property and texture values as records (6e9615682),
  the courtyard with the Mover's mixers (cf744bfe4) and the escape with the sound clocks too (89d14760b). Fred Town
  stopped at 1092 s, and the lines that its fingerprint had written, to 3.8 s, are main's. D1's route did not run.
- Plan digests and captures did not run.
- `value_workers_test` mixes 300 agents' float, colour, bool and transient values on 2 and 4 workers and compares
  every property map with one isolate's in each of 90 frames. `sound_bindings_test` compares `soundBindings()` with a
  walk over three roots with nested chores, before and after a root leaves.

#### Allocation

`alloc_check` of every window over the gate's data mirror, KB a frame of the sim, the build and the UI. Both trees
pass.

| Window | main 383cd04bc | branch |
|---|---|---|
| The courtyard | 79.4, 241.7, 51.9 | 75.0, 241.7, 51.9 |
| The Witherstorm escape | 122.8, 590.7, 178.8 | 117.9, 590.7, 178.8 |
| Beacon Town | 89.8, 106.8, 11.5 | 84.8, 106.8, 11.5 |
| Fred Town | 159.5, 187.7, 25.3 | 155.7, 187.8, 25.3 |

The sim's floats are boxed once per mixed key where each sampled value was boxed before, and a vector value is one
list where each sample and each mix made one.

#### Tests and lints

The tests of mcsm_chore and mcsm_audio pass on the Mac, and `dart analyze` of both finds only main's info in
`engine.dart`. The lints `code_shape`, `alloc` and `game_names` pass on the Mac, with the alloc baseline lowered. The
tests of mcsm_runtime, mcsm_game and the player's sim, `privacy_check`, `lint analyze` and `flutter analyze` did not
run.

#### Timing

Headless `route_bench` from the route's start without snapshots, JIT, main and the branch side by side in one
container, ms at p50, p90 and p99 of every frame of the route. The workstation ran other agents' work at a load of
30 to 70. The numbers give a direction only.

| Window | Workers | Load at start and end | Run | Chores | Movers | Game total |
|---|---|---|---|---|---|---|
| Beacon Town to 490 s | 4 | 54, 58 to 70 | main | 3.65 / 10.23 / 23.21 | 4.76 / 13.59 / 30.63 | 12.43 / 33.01 / 72.09 |
| | | | branch (89d14760b) | 4.87 / 11.61 / 25.51 | 5.73 / 14.87 / 30.99 | 15.48 / 36.00 / 75.19 |
| Beacon Town to 490 s | 0 | 50, 32 | main | 2.67 / 3.97 / 9.33 | 4.30 / 6.01 / 14.10 | 10.52 / 15.06 / 37.08 |
| | | | branch | 2.23 / 3.09 / 7.58 | 4.14 / 5.46 / 13.16 | 9.44 / 13.17 / 33.26 |
| Sky City to 2417 s | 0 | 26, 37 | main | 2.38 / 4.97 / 13.63 | 2.60 / 9.73 / 26.61 | 7.86 / 18.73 / 49.48 |
| | | | branch | 2.12 / 4.29 / 12.77 | 2.73 / 9.93 / 28.29 | 7.71 / 18.34 / 51.30 |

On one isolate the chores phase of the branch is 0.44 ms under main's at p50 and 1.75 ms at p99 in Beacon Town. On 4
workers at a load of 54 to 70 on 16 cores it is above main's: the value mix is one more stage on the workers in each
frame, and the workers' wake-ups wait for cores. The 89d14760b run also stepped the axis clocks with a clock step per
look-at over every axis clock, 59 runs a frame, which 114b6ea4a replaced. In Sky City on one isolate the chores phase
is 0.26 ms under main's at p50 and the movers phase 0.13 ms above it, within the noise of a load that rose from 26 to
37. A pair on 4 workers of the final tree was stopped: its spinning workers slowed the fingerprints of the full pass
fivefold. The RTX's batch timing decides.

### The value mix's workers, step 5 and the roots

The commits after 7e1da118e: the threshold and the sweep (5cc1d41d2, b083cd67f), the roots' advance (06fec0931),
step 5 (b09bcd63e, d5410e280) and the routing check (3ae100ac3). The tests of mcsm_chore passed on the Mac up to the
roots' advance, `root_step_test` with them: it steps 200 controllers that play, loop, pause at their end and fade, in
float and not, by the root step and by `Controller.advance` and compares every field for 120 steps. Step 5 and the
routing check were checked with `dart analyze` alone. The sweep in Beacon Town and Sky City was stopped before it
printed, and the threshold of 64 agents is not measured.

The queue found two faults, which 171edef3b and 066344752 fix:

- mcsm_game's `snapshot_data_test` compares a live session's object graph with a restored one's. The value records
  and their entities, the clocks' bindings, the sound clocks' walk order and the poses pass's routing differed. The
  engine makes them again from the playing chores at its first passes after a restore, which binds the roots again in
  their order, and `snap_diff` now lists them as made again.
- Fred Town's fingerprint differed from main's at 6 single frames, the first at frame 670. The session's walkers
  add their blend layers to `clipLayers` without the engine, so an agent that kept its records left a new blend
  layer out until its routing changed. The poses pass now compares the clip layers with those of its last pass.
  `pose_routing_test` runs kept records against the routing check with chores that play, fade and cross their
  contribution and a clip layer added that way. Without the fix it fails at the frame of the clip layer.

Fred Town still differed at frame 670 after them, in Jesse's pose alone. Lua stops his idle chore after the
poses pass and before the render step, whose mix of a held skeleton runs his records of the frame again. The chore's
clocks were let go at its end, and the records read the `Weight` of entities that no longer had one. A clock entity
that is let go now stays in the store until the next poses pass (43818186d). A test of `pose_routing_test` stops a
held skeleton's chore between the poses pass and the render step's mix and fails without the fix.

The tests of mcsm_chore pass on the Mac with step 5 and the fixes.

### The remaining walks

The commits after a69ee8b7a on `fix-control3`: the bind at play and the sound clocks let go (e75fe163b, 82d8e167a),
the patched records of clip layers, blend graphs and held skeleton poses (114c6d42f), those of look-ats (878734e9f),
the conditions' tests (06324e690), comments (687539261), the moving skeleton poses with the values in the routing
check (416c72170, 59f01ba86) and the routing check's counts by reason (bc76e6809, c571e7461, ce477d5fa).

- A root's clocks bind at its play, where they bound at its first controller pass. The bridge's walk over the chores
  without clocks goes. `relativeVelocity` steps the rows of its chore, which is played and therefore bound, and runs
  `ResourceBinding.update` only after a restore, until the roots bind again.
- `sound_bindings_test` kills two chores and compares `soundBindingsOf` with a walk over their bindings.
- `pose_patch_test` runs kept records against the routing check. A clip layer fades out and in, a blend graph fades
  and its entries move and cross the cut, a `SkeletonPoseValue` held at one sample fades, another moves between its
  samples and then holds. A look-at follows a target that sweeps and is gone for a while, at 60 degrees a second,
  with an axis chore whose binding crosses the cut and an axis clip. The poses equal the walk's in every frame, and
  most frames keep the records. A patch kind broken on purpose fails the test, each but the additive mix, which no
  case changes, and the X axis clip, which the case has as a chore.

The checks ran in an agentbox slot on the workstation. Those on 416c72170 stand for the commits after it, which change
test names, comments and the routing check's counts.

- mcsm_chore's tests pass (360), on the Mac and on 416c72170 in the slot. mcsm_audio's pass on the Mac. The alloc
  lint holds its baseline.
- `MCSM_ROUTE_CHECK=1` finds no difference in records or values (ce477d5fa). The counts are of agent frames. Else
  is the walks of agents new to the store.

| Window | Kept | Walked | By the version | Dynamic | By a binding | By the chores | Empty | Else |
|---|---|---|---|---|---|---|---|---|
| Fred Town to 30 s | 24071 | 1091 | 437 | 0 | 542 | 88 | 0 | 24 |
| The courtyard to 20 s | 17692 | 29031 | 56 | 10173 | 104 | 2 | 18636 | 60 |

  In the courtyard the walked agent frames are S1's look-ats that turn a private node and the agents whose only clip
  layers add nothing, whose walk writes no records and costs one test of the layer's contribution. No patch's
  condition failed in either window.
- Fred Town's fingerprint to 1620 s is the queue's main one (`q/m1`, which the queue's other main trees share), 120959
  lines, on 416c72170.
- `snapshot_data_test` passes, its three tests, with `MCSM_SLICE` set to the treehouse's game folder (bc76e6809). The
  queue's runs of it skip two of the three: without `MCSM_SLICE` the test looks for the slice inside the tree.

### The sim tick after the merges

The player's tick grew a little from main 383cd04bc to a69ee8b7a, most in the escape and Fred Town. Headless, in an
agent slot of the workstation under the load of the other slots, route_bench AOT gave the phases of 383cd04bc,
a69ee8b7a and ecs-int 2423449aa in Beacon Town (425–490 s), Fred Town (1595–1620 s) and the escape (745–800 s), the
trees interleaved. The load moved every phase of a run together, by up to half, more than the trees differed. The
chores phase fell by a quarter to a third in Beacon Town and Fred Town. In the escape the movers phase, which holds
the poses pass, grew by 0.07 to 0.11 ms and the apply phase by 0.03 ms. The sim's allocation per frame did not grow
in Beacon Town or the escape (`alloc_run`).

`MCSM_RUN_TIMES=1` in route_bench times the pose store's runs by kind. The new runs of a frame are the routing step
(30 to 47 µs on the workers), the roots' step (5 to 9 µs on the isolate) and the value mix (83 to 145 µs on the
workers), next to the clocks and the pose mix. They doubled the stages on the workers in a frame, and each stage
leaves every worker spinning for up to 50 µs after it. Under the slots' heaviest load a stage of the routing step
took 223 µs on the workers against 72 µs on the isolate, and the value mix 307 µs.

The fix (fix-control4):

- The routing step notes each clock's contribution for its run, and a binding takes its chore's from there. The
  products from the root down are the same.
- The routing step runs on the isolate below 4096 bindings, and the value mix goes to the workers from 128 agents,
  where they did from 256 and 64. Results do not depend on where a run runs: `pose_workers_test` runs the routing
  step on the workers and `value_workers_test` the value mix.

The checks on 99333771d, before the value mix's threshold: mcsm_chore's tests pass, `MCSM_ROUTE_CHECK=1` finds no
difference in Fred Town to 30 s and the courtyard, Fred Town's fingerprint to 1620 s is the queue's main one and
`snapshot_data_test` passes its three tests. Not measured: the player's tick on the RTX, which only the
coordinator's queue may take.

### The private nodes

The courtyard to 20 s walked 10,173 agent frames of look-ats that turn a private node, about 8 a frame, a third of
its walks. They are few agents with keyed lookups, and the records do not hold their nodes' values, so they stay Dart
objects: the records are kept, and a frame that keeps them walks only the look-ats and the nested chores, writing no
records, for the private parts that the finish mixes. The other bindings, the axis chores and the samples are left
out of that walk (fix-control5).

`MCSM_RUN_TIMES=1` now also times the poses pass's walk and the records' copy into the store. Headless A/B against
main 93ac74654 with the timers (432acedea), the two trees interleaved, the walk in µs a frame:

| Window | main + timers | fix |
|---|---|---|
| The escape, 745–800 s | 548, 312, 400, 420 | 284, 241, 353, 372 |
| Beacon Town, 425–490 s | 456, 464 | 402, 357 |
| The courtyard, 4–20 s, ten rounds | 197 on average | 172 on average |

The tick's p50 in ms over the same runs:

| Window | main + timers | fix |
|---|---|---|
| The escape | 3.01, 2.48, 3.20, 3.42 | 2.57, 2.24, 3.12, 3.31 |
| Beacon Town | 3.80, 3.89 | 3.79, 3.36 |
| The courtyard, the last six rounds | 2.28, 2.14, 2.01, 1.93, 1.92, 1.92 | 2.02, 2.06, 2.01, 1.87, 1.89, 1.87 |

The checks on 122afda8d: mcsm_chore's tests pass, `MCSM_ROUTE_CHECK=1` finds no difference in the courtyard, which
now keeps 27,409 agent frames and walks 19,314 with none walked as dynamic, and in Fred Town to 30 s. The
fingerprints of the courtyard to 20 s, the escape to 800 s and Fred Town to 1620 s are the queue's main ones
(`q/m1`), and `snapshot_data_test` passes its three tests. The routing check compares records and values, not the
private nodes' mix: `pose_patch_test` runs a look-at that turns a private node with kept records against the walk
and fails without the walk for the private nodes, and the fingerprints cover the courtyard's and the escape's.

### Open items

- The pose store's asset tables grow along a route, and each growth starts the pool of workers again. In Fred Town
  they grew 39 times, about once a minute from 700 s to the end. The curve rows below are a likely cause.

- The full checks did not run: the digests, the other fingerprint windows, captures and timing.
- A kept agent's records are still copied into the store in each frame, 6 to 14 µs a frame in the courtyard, the
  escape and Beacon Town. The store's two slots need them in each.
- A key slot whose values have different kinds in one layer mixes by the kind of its first write in the system. The
  Dart mixers threw there or turned an int into a float. Nothing counts such slots.
- The engine's name of each property value is still written per value and frame (`_name`), a write to a map that
  holds the key already: about 120 a frame in the courtyard, 60 in the escape and 330 in Beacon Town, a few µs. No
  texture value was named in these windows. A test before the write costs the same lookup.
- Curve rows are not reused. A chore that the slice loads again adds its curves again, the property curves too.
- The speed-up by the number of workers was not measured.
