# Computation on the ECS store: the chore engine's control

A part of the [design](2026-12-16-ecs-compute-design.md) after [part 2](2026-12-16-ecs-compute-part2-plan.md). The
owner on 2026-12-17: no game data is manipulated outside the ECS store any more. Part 2 moved the numeric poses into
`PoseMix`. The chore engine's control still walks Dart objects in each frame: the times and weights of every resource
binding, the values pass (`updateChoreValues`) with its property, Mover and texture values, and the walk of the poses
pass that writes `PoseMix`'s records. This plan moves that control into components and systems in steps. Each step is
exact on its own and removes the object walk that its system replaces.

## The control as components

The chore engine's control has three layers.

| Layer | Objects now | In the store |
|---|---|---|
| A chore's clock | `Controller` of a root chore: time, speed, fades, end, callbacks | stays in Dart. Lua and the end callbacks drive it. The step writes each live root's time into `ChoreTimeA` |
| A binding's clock | `ResourceBinding` and its manual `Controller`: chore time, time, own contribution, additive mix, length, the updated flag | `Clock` per binding, computed by `ClockStep` |
| A binding's values | the gather of `_Layer`s: property, Mover, path, texture and joint entries, mixed by priority per agent | records per agent, mixed by a system, in later steps |

A nested chore's controller is the controller of the binding that holds it, so a nested binding's chore time is its
parent binding's time of the same frame. The bindings run by depth. Bindings of even depth read the chore time in
`ChoreTimeA` of their chore's entity and write their own time into `ChoreTimeB`; bindings of odd depth read `B` and
write `A`. A stage then reads no component that it writes, and each depth runs on the workers. Each time carries the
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

The binding controllers' time, own contribution, additive mix, length and looping, and the binding's chore time and
updated flag, read and write their `Clock` row once the engine binds them. A controller is bound when its root plays
and unbound when its root leaves the playing list, its values copied back. A snapshot writes and reads the same
fields through the getters, so its bytes do not change. A restored engine binds the restored roots in `snapRestored`
and lets the rows of the old ones go.

What stays in Dart: the root controllers' advance with its end callbacks, `ControllerStop` and fades; the look-at axis
chores, whose time the solve sets in the poses pass; `relativeVelocity`'s update of one chore at once. They use the
same code over the bound controllers. What goes: the values pass's walk over every root's agents and bindings
(`ChoreInst.update` per root).

## Later steps

2. **The routing as records.** The values pass's gather routes each binding's clip and control values into the
   agent's property, Mover, path and texture mixers. Per agent it becomes records like `Binding.ops`: the value's key
   slot, the curve, the priority, weight, additive mix and mask. A system samples the float curves. Stepped values
   (strings, symbols, handles, location infos) keep a Dart table by key slot that the records index.
3. **The mixes as a system.** The property mixers of each agent by key slot, the Mover's absolute, path, relative
   and transient mixers, as `PoseMixer` does for joints. Float and vector values mix in the system. Stepped values pick
   their entry in the system and resolve in Dart.
4. **The property sets.** `applyChoreProperties` writes each agent's mixed values into its property set in creation
   order, equality-guarded, and the key callbacks run in that order. The boundary: the system writes each agent's
   changed key slots in first-write order into a per-agent output pool. The apply step walks only agents with
   changes and hands the values to the property sets, which stay Dart objects until the part that moves them.
   The keys' first-write order and the agents' creation order must be kept, as the key callbacks run in that order.
5. **The poses pass's walk.** The records of `PoseMix` come from the same routing records, written when a binding's
   clock or its routing changes, and the walk over bindings each frame goes.
6. **Roots and look-ats.** The root controllers' time and fades as a system with end flags that Dart reads for the
   callbacks; the look-at axis chores as bindings of the look-at's row.

## Checks

Narrow checks while working: mcsm_chore's tests and one fingerprint window. Once at the end: the fingerprints of Sky
City (ep105-A), Beacon Town, Fred Town, the courtyard, the escape and D1's route; digests in Beacon Town and the
escape; captures on the RTX, D1 included; `alloc_check`; tests, lints and `flutter analyze`. The sim tick, `g.chores`
and `g.movers` in Sky City, Beacon Town and Fred Town against main on the RTX.

## Results
