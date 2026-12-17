# Computation on the ECS store: the property sets

A part of the [design](2026-12-16-ecs-compute-design.md) after the
[control plan](2026-12-17-ecs-compute-control-plan.md). The owner on 2026-12-17: no game data is manipulated outside
the ECS store and the old object paths go. The runtime's property sets are the largest object path left on the sim:
keys, values, parents and inheritance, versions. This plan moves them into the sim's store as components and pools. The
build and the UI then read the values in place. The replicas' sets and the property delta go.

## The property sets now

Each isolate has a `PropertyStore`. The sim's store is the store of record. The build and the UI keep replicas. Each
frame applies the sim's `PropDelta` to them (`GameView.applyPropDelta`). A `PropSet` holds:

- its own keys in insertion order, a crc64 to `PropValue` map with open addressing (`_KeyMap`). A key written again
  keeps its place. A key removed and set again goes last;
- its parents in order, its write target and its flags;
- its version, which is the store's clock at its last change;
- a memo of its deep version, the latest change in it or in an ancestor;
- the answers of its parents for keys that it lacks (`_InheritedKeys`), dropped at a structure change or a write of
  the key;
- the key-callback records, which hold Lua functions;
- the owners of its container values, which Lua's container calls change in place without a write;
- the snapshot's fields: the origin of a pristine set, the manifest entry of its keys, the base of its children.

A `PropValue` is a type name and a value in the typed-mirror JSON form: a bool, an int, a double (a `float` key compares
as float32), a String (Lua's bytes, with a byte that is not UTF-8 kept as an escape), a Symbol or a handle as a map, a
list for a vector or a colour, a `$type` map for a `LocationInfo` and the like, a container (`DCArray`, `Map`, `Set`
and the others) or an embedded `PropertySet` value.

The readers on the build isolate are the S1 look (`LookSource.lookValues`, `lookVersion` and `lookKeyMarks`), the scene
keys, the frame source's mesh keys, the particles' emitter keys and VFX group entries, the materials' runtime sets and
the prefs. They call `PropSet.get`, `deepVersion` and the store's `KeyMarks`. The readers on the UI isolate are the
binding, PrismUI's screens, the camera and the prefs. The frame store's `LookState` already carries the frame source's
own agent keys (`Runtime: Visible`, the facing flag, the mesh, the mesh list and the share), copied from the sets.

Step 5's profile of Beacon Town put the build's reads of its replica at about 2 % of the build and the delta's apply
at 0.08 ms a frame on each isolate. The move removes those, but its aim is the owner's rule: the sets are game data.

## Area 2 of step 5

Area 2 moved the delta's bytes into a ring of the store. The replicas still decoded each value into their sets. The
applies were slower than the message's. The decode is the cost. In this plan no reader decodes a set: it reads the
records of the bound slot where they are.

## The boundary to Lua

| Part | Form |
|---|---|
| `PropSet` | stays a Dart object. Lua, the agents, the chore engine and the snapshots hold it. It holds its entity, its key-callback records and its snapshot origin fields. It holds no keys, parents or versions |
| A set's keys, parents, write target, flags and version | rows of the set's entity |
| A number, bool, vector, colour or quaternion value | the record's four value words, as doubles |
| A transform or a `LocationInfo` | a range of `PropFloats` and string ids for its agent and node |
| An enum in a `$type` map | its int in the value words, its type in the type id |
| A String, a Symbol's text or a handle's file | an id of the store's string table |
| A container or an embedded `PropertySet` value | the Dart object in a table on the sim (`PropObjects`), indexed by the record. Lua changes it in place. Its bytes for the readers in a pool, encoded at its write and at each change in place |
| A key callback | stays in the `PropSet`'s records. The writes queue the callbacks in the same order as now |

The sim's key numbers (`PropKeys`) do not leave the isolate. A record holds the key's crc64 as two words. Each set's
index hashes the crc64.

## Components

The rows are in a store of the property store's own, as the pose store is the chore engine's. The sim's frame store
exists only where a frame extractor runs. A session without one, such as `route_bench` or a test, still has property
sets. Its readers attach by the descriptor that the frame message carries. The schema has these, on an entity
per property set:

| Component | Fields |
|---|---|
| `Props` | the store key and the name as string ids, the flags, the write target entity, the version, the deep version, the structure version |
| `PropParents` | a pool of parent entities in order |
| `PropRecords` | a pool of records in insertion order: the crc64, the type id, the kind of value, four f64 value words, the version of the record's last write or removal, an index into `PropFloats`, `PropObjects` or `PropBytes` |
| `PropIndex` | a pool of open-addressing slots over the records |
| `PropFloats` | a pool of the doubles of values larger than four words |
| `PropBytes` | a pool of the encoded container values that a reader reads |

A removed key keeps its record with a removed kind and the removal's version until the set's next compaction, as
`_KeyMap` keeps its entry. A compaction raises the structure version.

## Versions

Each record has its own version, which replaces the store-wide `KeyMarks` for the readers: a reader that keeps a
value notes the record's position and version and reads it again only after the record's version or the set's
structure version moved. The set's version moves at each write, removal or clear and at a parent's addition.

The deep version becomes a system over `Props` and `PropParents` at the extraction. It visits the sets whose version
or a parent's deep version moved in the frame, parents first. The memo fields of `PropSet` go.

## Writers

All writes run on the sim isolate. Lua's `Property*` bindings, the values pass (`applyChoreProperties` through
`applyChoreValue`), the session's setup from the slice's files (`put`, `create`) and a snapshot's restore call the
same `PropSet` methods, which write the rows. The equality guard compares with the record's value words by the kind,
floats as float32. Container changes in place (`noteValueMutated`) encode the value again and move the record's
version, which the replicas' resend of the key does now.

The rows are the data of record, which a frame must be able to write. A sim store frame that finds every slot held
drops its writes now and writes the frame whole later from the objects. With the sets as rows that fallback ends. The
sim's store gets as many slots as the build's keeping reader holds at most plus three. A frame that still finds no
slot waits for one. `slotWaits` counts those waits in every timing run.

## Readers in place

`PropRows` reads a set over the bound slot of a `FrameReader`: the set's own index, then its parents depth first in
order, with visited sets marked by an epoch in a kept list. Its reads are typed (`f64At`, `vectorInto`, `stringIdAt`,
`kindAt`) and make no Dart object. A reader keeps the String of each string id once. The look's `ValueOf`, which gives
JSON-form objects now, gives way to typed reads. Its record of reads holds record positions and versions.

## Snapshots

A snapshot writes each set from its rows: the flags, the keys in order with their type and value, the parents, the
write target, the version, the children after the base, the key-callback records and the origin. The deep-version memo
fields leave the bytes. A container value keeps its object-graph form with its origins. This is a format change:
`gameSnapshotVersion` goes from 15 to 16. The snapshot format's page lists the set's fields of version 16. The
step that changes the codec bumps it once.

## Steps

1. **The census.** Per window (Sky City, Beacon Town, Fred Town): the sets, the keys per set, the value types and the
   writes per frame, which the results give. The keys that the build and the UI read, their types and the container
   values that a reader reads remain. They size the pools and say whether `PropBytes` is needed beyond the mesh lists.
2. **The sim's sets as rows**, in three landings. The sim reads about 45,000 values a frame in Beacon Town (the
   results). A read of a record goes through raw views of the pools at the set's range, without the generated
   accessors' lookup of the row per field. Each landing is timed against `_KeyMap`'s reads.
   - 2a. The own keys as records: the crc64, the type id, the version and an index into a Dart table of the values.
     `_KeyMap` goes. The snapshot's bytes do not change.
   - 2b. The values in the records' words, `PropFloats` and the string table, with `PropObjects` for the rest and the
     snapshot's version 16. The Dart table of 2a keeps only `PropObjects`.
   - 2c. The parents, the write target, the flags and the versions as rows. The inherited answers become a per-set
     pool of found records, dropped at a structure change and at a write of the key, as now. `_InheritedKeys` and the
     set's own fields go.

   The replicas still get a delta in step 2, made from the record versions of the frame.
3. **The build reads in place.** The frame source's property reads, the look's, the particles', the materials', the
   scene keys and the prefs over `PropRows`. `LookState`'s copies of the agent keys go. The build's replica sets and its
   apply of the delta go.
4. **The UI reads in place.** The binding, PrismUI's screens, the camera and the prefs over `PropRows`. The UI's replica
   sets go with `takeDelta`, `PropDelta`, `PropSetChange`, the sets' tracking fields and the frame message's `props`.
5. **Versions as systems.** The deep version as a system, `KeyMarks`, `KeyClock` and `watchKey` replaced by the record
   versions and change queries. The world's Location Info scan reads the records written in the frame.
6. **The values pass writes rows.** The control plan's step 4 writes the mixed values into the records from its system,
   with the key callbacks queued in Dart in the same order.

Each step is exact on its own and removes the object path that it replaces.

## Checks

Narrow while working: mcsm_runtime's property tests, one fingerprint window and one digest window. Once at the end of
each step: the fingerprints of Sky City, Beacon Town, Fred Town, the courtyard, the escape and D1's route; digests in
Beacon Town and the escape; captures on Vulkan of D1, Beacon Town, Fred Town and the courtyard; `alloc_check` of the
sim, the build and the UI against main; tests, lints and `flutter analyze`. Timing: the sim tick, the UI's apply
(`view.apply`), the build's apply (`render.snapApply`) and the build in Sky City, Beacon Town and Fred Town, back to
back against main on the RTX, from the route's start with `--snapshots=off`.

## Risks

- The slots of record. A wait for a slot stalls the sim while the build holds its slots after a scene switch.
- The string table grows with each new String that Lua writes, such as dialog text. It needs frees or ids by content.
- Values of unknown types and Lua-made containers stay in `PropObjects`. A reader of one decodes bytes.
- `property_store.dart` and its parts stay under 1,000 lines a file.

## Results

### The census

`route_bench` with a replica from one second before each window, fed the delta of every frame, over the route from its
start. The logs are in the workstation's `ecsc8-evidence/`. The sets and keys are those at the end
of the window. The writes are the keys of each frame's delta in the window.

| Window | Sets | Keys | Keys a set, p50 / p90 / p99 / max | Types | Sets a frame, p50 / p90 / max | Keys a frame, p50 / p90 / max |
|---|---|---|---|---|---|---|
| Beacon Town, 435 to 490 s | 14,771 | 94,897 | 2 / 14 / 47 / 1,635 | 165 | 17 / 26 / 45 | 27 / 37 / 73 |
| Sky City, 2375 to 2416 s | 12,051 | 32,178 | 0 / 6 / 32 / 752 | 101 | 19 / 25 / 46 | 20 / 28 / 59 |
| Fred Town, 1601 to 1620 s | 27,468 | 98,424 | 0 / 14 / 21 / 270 | 176 | 15 / 19 / 60 | 21 / 27 / 79 |

In Beacon Town the values are floats (33,350), untyped handles (16,005), bools (12,591), colours (11,925),
`T3MaterialEnlightenPrecomputeParams` (3,443), Strings (3,098), `Vector3` (2,962), `LocationInfo` (2,594) and 157 more
types, most of them enums in a `$type` map and containers. The writes in the window are nearly all floats, vectors and
bools: 85,393, 20,576 and 7,229 of 113,554 in Beacon Town. Sky City writes 3,707 `LocationInfo` values and 2,146
Strings in 1,231 frames, Fred Town 165 Strings in 1,022 frames. The four value words cover every write but those two
types and a few handles. The String writes make the string table's frees a requirement of step 2. The most parents
of one set are 573 in Beacon Town, 23 in Sky City and 90 in Fred Town. The delta of a frame is 20 to 30 keys, which
the replicas' apply decodes now.

The census found one more fact. `route_bench --mirror=1` stops in Beacon Town at 75.46 s with the replica's pose of
Lukas and the worlds of `obj_bookOpenable201` and `obj_quill201_lukas` different from the session's. The base fails the
same way with prismarine at the pin. Main was not run.

### The reads

`route_plan --replica` over Beacon Town's window (440 to 470 s, 2,171 frames built) and Fred Town's (1602 to 1617.5 s,
813 frames built), with every `PropSet.get` and `own` counted by the store that answered, the value's type and, for one
read in 97, the first caller outside the property code. The census code was not committed.

| Reader | Reads | A frame | Missing keys | Distinct keys |
|---|---|---|---|---|
| The sim, Beacon Town | 101,625,906 | about 46,800 | 5,426,908 | 7,442 |
| The build's replica, Beacon Town | 1,921,232 | about 885 | 904,179 | 6,041 |
| The sim, Fred Town | 403,947,714 | about 497,000 | 126,893,507 | 2,827 |
| The build's replica, Fred Town | 14,557,551 | about 17,900 | 3,003,522 | 3,845 |

The sim reads bools (36.9 million), floats (23.0 million), Strings (16.9 million), `Handle<BlendGraphManager>` (8.0
million), `AnimOrChore` (4.1 million) and `DCArray<Symbol>` (2.4 million). Three walks over every agent make most of
them: the input's pick (`pickAt`, about 21 million), a walk over a kept map of agents (about 20 million) and the walk
animator's keys (about 19 million). Then come Footsteps2, the frame source on the sim, the extraction's texts, the
camera's field of view, the chore camera and Lua's writes. The build's replica reads floats (689,656), bools, vectors
and colours. 47 % of its reads find no key. Nearly all of its reads come from the frame source's key reads
(`RuntimeFrameSource._keysOf`). In Fred Town the sim's update of Enlighten makes most of the reads:
`gatherEnlightenLights` (about 91 million), `EnlightenMaterials._value` (about 89 million) and `enlightenGroupMask`
(about 66 million), many of them of keys that no set has. The build's replica reads floats, ints, vectors and bools
there, 21 % of them missing. The UI's reads were not counted. The counts come from the tool, which builds every frame
of the window. The counting code slows each read.

The sim's reads set the cost of step 2: a row read slower than `_KeyMap`'s by 10 ns costs about 0.5 ms a frame in
Beacon Town. The walks over every agent and Enlighten's reads of the lights' and materials' keys are candidates for
systems over components of their own, such as the pick's selectable flags and the lights' groups.

### The mirror stop

`route_bench --mirror=1` stops in Beacon Town at 75.46 s. It is a real difference between the session and what the sim's
frame store sends the build and the UI, not a fault of the tool. In the frame from 75.358 to 75.458 s the chore engine
binds Lukas's skeleton values again (`_Current.bind` with a skeleton other than the last), which forgets the latest
views (`lastPosed` null). `posedRange` then picks range 0, the range that the previous frame's state holds. The new pose
is written into that view in place, the world's record keeps the same map object and `AgentWorld._setPose` does not call
`onPose`. The sim's frame store is not told and keeps the previous frame's pose of Lukas. The book and the quill,
attached to him, follow it. By the code the next frame writes the other range, which gives the store the pose again. The
fault came with part 2's pose views. Main has the same `bind`, `posedRange` and `_setPose`. Captures and digests against
main do not show it. The tool was not run on main.

A fix keeps the range that the latest state holds across a bind. `bind` forgets the held values' source but not the
view that the state holds. `posedRange` reads the latest state's view. The frame's values should not change, nor the
fingerprints. The frame store gets the pose in that frame, which changes the build's input there. Captures and digests
at such frames may then differ from main's. It is not built: the coordinator decides first.

### The stores' items

The branch is the control plan's step 1 (fix-ecsc6, a6e91e8f8) with part 4's three commits from main and these:

1. The clocks' change logs. Nothing reads the pose store's logs: its workers walk their rows by the versions and the
   store has no readers. prismarine's `publish` now sorts the change logs only when a reader receives the slot
   (prismarine e32283d on branch `ecsc8`). A slot published unsorted says so in its header. A reader that gets such
   a slot first walks its changes by the versions. The build's store, also without readers, skips its sort too.
   The pin moves when prismarine lands it.
2. `ChorePoses.close` sets the workers to 0 and waits for a pool start under way before it frees the pool, the store
   and the asset tables. With 0 workers, `_newAssets` frees the retired tables after a start under way has ended. A
   test closes a store while its pool starts. It fails without the fix.
3. `CasterStore.grow` keeps the start of each store's pool and frees the old store after that start has ended, which
   closes the pool that it made for the old store. A test grows a store on 2 workers. It passes with and without the
   fix. Its workers do not touch the freed store.

### Exactness

- `route_bench` fingerprints are main's byte for byte in all six windows, with the poses and the clocks on 4 workers
  and prismarine linked to e32283d: the courtyard, D1's route, the escape, Beacon Town, Fred Town and Sky City.
- Plan digests over a replica are part 2's, which are main's, in Beacon Town, the escape and the courtyard, 30 each.
- Captures on Vulkan are main's byte for byte with the same events and audio: D1 24 frames, Beacon Town 8 and the
  courtyard 4 against part 2's base, Fred Town 5 against main's of part 2's day (its base capture has no frames).

### Allocation

`alloc_check` built as an AOT bundle, KB a frame of the sim, the build and the UI:

| Window | main 58d166da9 | part 2 479790f58 | branch |
|---|---|---|---|
| Witherstorm escape | 107.4, 380.9, 43.0 | 107.4, 384.4, 43.0 | 106.0, 384.4, 43.0 |
| Beacon Town | 89.8, 106.8, 11.5 | | 89.8, 106.8, 11.5 |

The build's 3.5 KB above main in the escape are part 2's base too. Main's later build commits, which the branch's base
does not have, take them off.

### Tests and lints

The tests of mcsm_chore, mcsm_runtime, mcsm_game, mcsm_look and the player's sim pass. prismarine_ecs's tests pass on
the Mac. The lints `code_shape`, `alloc` and `game_names` pass. `privacy_check` finds only the paths that
`pin.dart link` wrote into `pubspec.lock`, which is not committed. `flutter analyze` of the player gives the 7 infos of
part 2's tree. `lint analyze` did not run.

### Timing

The player on the RTX under the timing lock, release builds, each route from its start without snapshots, the poses and
clocks on 4 workers, ms at p50, p90 and p99 of the window: Sky City 2375 to 2416 s, Beacon Town 435 to 490 s, Fred Town
1601 to 1620 s. The runs are main (58d166da9), the base (the control plan's player e68c46c38, fix-ecsc6) and the branch.
The runs of one round are back to back, with other agents' runs between some of them. Load is the machine's load
average at the run's start and end. Build is the build's CPU on frames of one plan.

| Window | Run | Load | Tick | Chores | Movers | UI apply | Build apply | Build |
|---|---|---|---|---|---|---|---|---|
| Sky City | main r1, r2 | | fails at the pose workers' fault | | | | | |
| | base r1 | 15.8, 16.9 | 13.60 / 18.92 / 30.89 | 4.34 / 7.47 / 10.81 | 5.58 / 8.29 / 15.75 | 0.09 / 0.13 / 0.75 | 0.22 / 0.41 / 2.20 | 7.91 / 9.58 / 16.03 |
| | branch r1 | 17.1, 10.4 | 10.70 / 15.67 / 24.35 | 3.64 / 6.35 / 9.08 | 4.27 / 6.41 / 10.57 | 0.08 / 0.12 / 0.41 | 0.22 / 0.33 / 1.83 | 7.67 / 9.39 / 12.87 |
| | base r2 | 2.0, 2.7 | 4.63 / 5.78 / 7.35 | 1.30 / 1.66 / 2.27 | 2.04 / 2.48 / 3.04 | 0.05 / 0.06 / 0.10 | 0.10 / 0.14 / 0.42 | 3.57 / 4.76 / 6.85 |
| | branch r2 | 2.2, 1.8 | 4.35 / 5.46 / 7.73 | 1.27 / 1.61 / 2.34 | 1.82 / 2.19 / 2.82 | 0.05 / 0.06 / 0.10 | 0.10 / 0.14 / 0.46 | 3.46 / 4.66 / 7.21 |
| | branch, under perf for 20 s | 1.6, 2.0 | 4.41 / 5.72 / 7.92 | 1.27 / 1.68 / 2.57 | 1.88 / 2.31 / 2.96 | 0.05 / 0.06 / 0.11 | 0.10 / 0.16 / 0.40 | 3.61 / 4.94 / 8.27 |
| Beacon Town | main r1 | 1.8, 1.7 | 3.32 / 3.94 / 4.79 | 0.71 / 0.80 / 0.96 | 1.00 / 1.20 / 1.44 | 0.04 / 0.05 / 0.07 | 0.05 / 0.06 / 0.11 | 3.17 / 4.27 / 5.06 |
| | base r1 | 4.3, 2.9 | 3.52 / 4.13 / 5.11 | 0.76 / 0.86 / 1.08 | 1.12 / 1.31 / 1.62 | 0.04 / 0.06 / 0.07 | 0.05 / 0.07 / 0.12 | 3.02 / 4.07 / 4.82 |
| | branch r1 | 1.2, 1.7 | 3.48 / 4.10 / 5.09 | 0.77 / 0.88 / 1.11 | 1.04 / 1.24 / 1.51 | 0.04 / 0.06 / 0.07 | 0.05 / 0.07 / 0.13 | 3.29 / 4.36 / 5.37 |
| Fred Town | main r1 | 1.5, 2.3 | 2.95 / 3.83 / 5.68 | 0.71 / 0.92 / 1.25 | 0.73 / 0.94 / 1.23 | 0.04 / 0.06 / 0.07 | 0.05 / 0.10 / 0.18 | 3.94 / 5.05 / 6.18 |
| | base r1 | 1.2, 2.8 | 3.30 / 4.08 / 5.92 | 0.74 / 0.90 / 1.28 | 0.88 / 1.06 / 1.37 | 0.04 / 0.06 / 0.08 | 0.06 / 0.10 / 0.16 | 3.86 / 4.93 / 6.29 |
| | branch r1 | 1.5, 2.9 | 3.24 / 3.87 / 6.17 | 0.76 / 0.91 / 1.21 | 0.80 / 0.95 / 1.36 | 0.04 / 0.06 / 0.08 | 0.06 / 0.10 / 0.15 | 3.86 / 4.93 / 6.33 |

Main fails in Sky City in both rounds: a pose worker reads past the end of a retired plan table, the fault that the
base's pool start fix removes. The first round of Sky City ran beside the census and other agents' suites at a load
of 10 to 17.

On a quiet machine the branch's movers phase is under the base's in all three windows at p50 and p90: 1.82 against
2.04 ms in Sky City, 1.04 against 1.12 in Beacon Town, 0.80 against 0.88 in Fred Town. The pose store's `beginFrame`
is in that phase. Its sort of the clocks' logs was 4.0 % of the base's sim samples in Sky City. The tick falls by
0.28 ms in Sky City and by 0.04 and 0.06 ms in Beacon Town and Fred Town. Main, part 2 without the control's step 1,
is still under the branch in the movers phase of Beacon Town and Fred Town by 0.04 and 0.07 ms. The UI's apply, the
build's apply and the build are the same on every tree within the noise. The items do not touch them. The property
work of this plan is what moves the applies. Each window had one quiet round. A perf profile of the branch in Sky City
recorded samples, but its symbols were deleted before the report and a rebuild does not give the same binary.

### Not checked

- The property plan's steps 2 to 6. No property set moved into the store.
- The UI's reads.
- `lint analyze` and `privacy_check` on the workstation.
- A second quiet timing round of Beacon Town and Fred Town.
- A profile of the branch's sim, which would show the share of `ChorePoses.beginFrame`.
- `route_bench --mirror=1` in Beacon Town on main.
