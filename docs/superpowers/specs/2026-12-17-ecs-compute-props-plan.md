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

## Publishing the store

The sim's property store publishes its own store to the build and the UI as the sim publishes its frame store. The
replicas' stores stay unpublished until steps 3 and 4 remove them.

**Frames.** The store keeps one frame open for the sim's writes. The extraction publishes it right after the sim
store's write and begins the next one at once (`PropertyStore.publish`). Every write of a game frame lands in that
frame's slot. The frame message carries the store's frame (`propsFrame`) and the store's table changes (`propsTables`).

**Page stamps and the record log.** The writer's `begin` copies forward only the pages that a frame stamped. The
generated setters stamp their pages. The writes in place of the parents and the bytes stamp theirs through one helper
(`_PropRows.stamped`), which calls `Table.poolChanged` once for each 16 KB page of the range. The writes in place of
the records' info and value words and of the sets' versions stamp no page: each frame logs the records and the sets
that it wrote, once each, and the begin of a slot copies those that the frames since the slot's last one logged
(`prop_record_log.dart`). A write in place that neither stamps nor logs is a bug: the writer loses it at its next
frame in another slot. `PropertyStore.checkCopied` finds one in a test.

**The sim's own memos.** The answers of the parents and the memo of the deep version are the sim's caches, which
reads write. They are in a store of their own that is never published (`props_memo.yaml`), under the same entities.

**Slots.** The store has 2 slots until its tables are first taken and 6 after, as the sim store has. Each slot holds
the whole store, which is about 1 MB at its first size and doubles with each making again. The UI binds the slot of
each frame that it applies and keeps one more at most. The build keeps two at most of the frames that it has not
built and binds the one it builds. A third arrival binds the newest and lets the older go, and a frame whose slot
went reads the newer one. The readers then hold five slots at most, and the writer finds the sixth. A reader on a busy
isolate still holds every slot that arrives while it is busy. A `begin` that finds every slot held makes the store
again from the slot just published, which the store's own reader on the sim holds, and the next frame's tables start
the new store. `slotWaits` counts those. The sim never waits and never loses a write.

**A store made again.** The making again of the store gives a new writer with new slots. Its descriptor goes in the
next frame's tables. A reader attaches to the new store when it applies those tables. It keeps its reader of the old
store until it binds a frame of the new one, which keeps a frame that the build still holds readable. The old writer
closes once its readers have detached. A frame gives its store as the count of stores made (`propsStore`), and a
reader binds a frame only in the store of that count.

**Tables for readers.** A frame's tables hold the descriptor of a new store, the sets made since the last frame with
their entity, store key and name, the entities let go, the type names new since the last frame and the Strings that
took an id since the last frame with their ids. A reader applies them in frame order. A String id that is freed and
given again comes with the frame that gives it again, which is later than every slot that still holds the old one.

**The values of the object form.** A container, a map of a `$type`, a typed list and the rest have the object form,
which only the sim's Dart table holds. The store gets a pool of their bytes (`PropBytes.data`, u8) with one range per
set. A record of the object form holds its bytes' offset and length in its first two words. The bytes are a tagged
form of the typed-mirror JSON value: null, bool, int, double, a String by id, a list and a map with String keys by
id. A write encodes the value. A change in place (`PropSet.noteValueMutated`) encodes the record again at the next
publish, once a frame, at a new offset in the range. A value goes at the range's end, and when the range is full its
live values are compacted into a range with twice their room. A reader decodes a value when it asks for it. A reader
that keeps a decoded value keeps it by the record's version and its offset. Strings go as their UTF-16 code units, not
by id, which keeps the String table's counts to the words.

**Pinning.** A build or UI frame binds the store's frame of the snapshot that it applies, through the reader of the
store that the frame gives, and holds it until it binds the next one. The look's and the binding's reads of that frame
read that slot. A frame whose slot has not arrived waits for it, as the sim store's do (`GameView.slotArrival`).

**Steps.** Each step is exact on its own: the replicas keep their delta until steps 3 and 4.

1. The stamped writes and the frames: the helper, `PropertyStore.publish` at the extraction and the frame's
   `propsFrame` and `propsStore`. No reader yet.
2. The tables and the readers: `PropTables` in the frame message, `PropsReader` on the build and the UI, attached and
   bound by `GameView`, the sim's wait for a slot and the old store's close.
3. The bytes of the object form, with the readers' decode.
4. Steps 3 and 4 of the plan read through the readers.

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

### Step 2a: the own keys as records

The branch `fix-props2a` is main 3f9f41580 with this plan's update and two commits: the records (afc1b9366) and
`snap_check --save` (5fe310e24). The full pass ran on 799f64f15, which `same_code` proves to differ from them in
comments and the lowered alloc baseline only.

Each property store has a prismarine_ecs store of its own (`props/props.yaml`). A set gets an entity at its first key.
Its records are in insertion order in two pools: `PropRecords.crc` holds the crc64 as two u32 words and
`PropRecords.info` holds the type id, the version of the record's last write or removal and the kind. `PropIndex.entries`
is the open-addressing index over them. The values are a Dart table beside the pools, by the record's place in the crc
pool. A read compares the crc64 as one int64 over a view of the crc pool and reads the value in its probe. A set keeps
the offsets of its ranges with the store's generation. The generation moves when a scene outgrows the store and the
store is made again with twice the room. A set that is let go frees its entity through a finalizer. The store stays in
its first frame and is not published. No reader on another isolate reads it in this step.

`_KeyMap` goes with its file. `_InheritedKeys` stays until 2c, in `prop_inherited.dart`. The snapshot writes and reads
the own keys with the bytes of `w.map` and `r.mapInto`. The snapshot differ compares a set's own keys and values in
order through a view (`snapDiffViews`) in place of the map's fields. `snap_check --save` writes each snapshot's bytes
for a comparison of two builds' snapshots byte for byte.

#### The microbench

`benchmark/prop_reads.dart` builds the sets of the census's two windows: their count, the keys of a set between the
census's percentiles (98,887 and 102,439 keys against the census's 94,897 and 98,424) and the distinct keys. It times
rounds of 1,000,000 own-key reads, spread over every set or hot over 1,000 sets, with the key found at 95, 70 or 30 %.
The baseline is `_KeyMap`'s lookup as main has it. The table gives ns a read, the median of 15 rounds, of two runs
back to back with the first run's number first, AOT on the workstation at a load of 2.

| Reads | Found | Beacon Town, `_KeyMap` | Beacon Town, records | Fred Town, `_KeyMap` | Fred Town, records |
|---|---|---|---|---|---|
| Spread | 95 % | 18.82, 22.97 | 20.52, 22.79 | 26.50, 27.94 | 23.30, 24.55 |
| Spread | 70 % | 20.03, 21.11 | 21.06, 21.27 | 29.77, 59.71 | 22.87, 34.11 |
| Spread | 30 % | 23.07, 21.92 | 23.56, 20.90 | 34.95, 53.74 | 23.06, 28.79 |
| Hot | 95 % | 8.86, 9.06 | 8.63, 8.86 | 9.17, 14.36 | 8.00, 12.12 |
| Hot | 70 % | 11.56, 11.91 | 10.93, 11.20 | 11.87, 11.91 | 10.10, 10.26 |
| Hot | 30 % | 13.68, 13.76 | 13.11, 12.78 | 12.19, 12.57 | 10.69, 10.88 |

The records are faster in every hot case, by 0.2 to 2.2 ns, and in every spread case of Fred Town. Beacon Town's spread
reads are within the noise: 1.7 ns slower at 95 % in the first run and 0.2 ns faster in the second. The census's sim
reads are mostly walks over every agent, which is the hot case. Two earlier forms of the read were slower than
`_KeyMap` when hot, at a load of 11 in Beacon Town at 95 %: the crc64 compared as two words with a second lookup of the
value (12.50 against 10.55 ns) and the same with the value read in the probe (11.74 ns). The int64 compare is the form
kept.

#### Timing

The player on the RTX under the timing lock, release builds, each route from its start without snapshots, the poses
and clocks on 4 workers, ms at p50, p90 and p99 of the windows of the stores' items. Main is 48df5900c, which is main
3f9f41580 with this plan's update. The runs of a pair are back to back, with other agents' runs between some of them.
Load is the machine's load average at the run's start and end.

| Window | Run | Load | Tick | Chores | Movers | UI apply | Build apply | Build |
|---|---|---|---|---|---|---|---|---|
| Beacon Town | main, pair 1 | 5.9, 6.9 | 5.11 / 6.20 / 7.42 | 1.18 / 1.44 / 1.71 | 1.54 / 1.93 / 2.22 | 0.06 / 0.07 / 0.10 | 0.08 / 0.15 / 0.20 | 3.99 / 5.68 / 7.45 |
| | branch, pair 1 | 2.9, 1.7 | 3.39 / 4.02 / 4.89 | 0.75 / 0.85 / 1.02 | 1.02 / 1.21 / 1.46 | 0.05 / 0.06 / 0.07 | 0.06 / 0.07 / 0.12 | 3.07 / 4.19 / 4.98 |
| | branch, pair 2 | 0.4, 2.4 | 3.32 / 4.46 / 5.75 | 0.74 / 1.01 / 1.33 | 1.01 / 1.33 / 1.73 | 0.05 / 0.07 / 0.08 | 0.06 / 0.08 / 0.16 | 2.96 / 4.53 / 5.54 |
| | main, pair 2 | 2.1, 1.6 | 3.45 / 4.06 / 5.06 | 0.75 / 0.87 / 1.04 | 1.04 / 1.21 / 1.48 | 0.04 / 0.06 / 0.07 | 0.06 / 0.07 / 0.12 | 3.17 / 4.25 / 5.02 |
| Fred Town | branch | 1.5, 2.9 | 3.16 / 4.03 / 5.43 | 0.73 / 0.93 / 1.23 | 0.76 / 1.01 / 1.32 | 0.05 / 0.06 / 0.09 | 0.06 / 0.11 / 0.17 | 3.94 / 5.42 / 6.91 |
| | main | 2.9, 3.3 | 3.17 / 4.24 / 5.78 | 0.74 / 1.00 / 1.32 | 0.82 / 1.05 / 1.48 | 0.04 / 0.06 / 0.08 | 0.06 / 0.10 / 0.16 | 4.17 / 5.22 / 6.61 |
| Sky City | main | 3.1, 1.9 | 4.36 / 5.77 / 8.29 | 1.27 / 1.81 / 2.58 | 1.84 / 2.27 / 3.12 | 0.05 / 0.06 / 0.11 | 0.11 / 0.16 / 0.45 | 3.29 / 4.48 / 5.99 |
| | branch | 5.3, 2.0 | 4.40 / 5.20 / 7.64 | 1.24 / 1.52 / 2.38 | 1.89 / 2.24 / 2.93 | 0.05 / 0.07 / 0.11 | 0.11 / 0.14 / 0.39 | 3.24 / 4.25 / 6.79 |

The tick at p50 is the same as main's within 0.13 ms in every pair but Beacon Town's first, where other agents' builds
loaded main's run. The branch's p90 and p99 are lower than main's in Fred Town and Sky City. In Beacon Town's second
pair they are higher, in its chores and movers phases too, while the load rose from 0.4 to 2.4 during the run. In the
first pair the branch's p90 and p99 in Beacon Town, 4.02 and 4.89 ms, are close to main's of the second pair, 4.06 and
5.06 ms. An earlier pair in Beacon Town at a load of 2, with the crc64 compared as two words, gave 3.39 / 4.03 / 4.98
against main's 3.44 / 4.00 / 4.93. The step does not touch the UI's apply, the build's apply and the build, which do
not move.

#### Exactness

- `route_bench` fingerprints are main's byte for byte in all six windows: the courtyard, D1's route, the escape, Beacon
  Town, Fred Town and Sky City.
- Plan digests over a replica are main's in Beacon Town, the escape and the courtyard, 30 each.
- Snapshots of `snap_check --save` are main's byte for byte, 11 of them: Beacon Town at 100, 440 and 480 s, the escape
  at 760 and 790 s, the courtyard at 10 and 18 s, Fred Town at 1605 and 1618 s and Sky City at 2380 and 2410 s. Each of
  the 22 restored sessions of both trees writes the same bytes again.
- `route_bench --mirror=1 --mirror-sets=30` from each route's start, with fix-stalepose's pose fix (681971a7e) and
  mirror options (725afcdcf) on top of the branch, finds no difference over the courtyard (850 checks), D1's route
  (3,601), the escape (24,081), Beacon Town past main's stop at 75.46 s (44,578), Fred Town (106,858) and Sky City
  (72,511).
- Captures on Vulkan are byte for byte main's of the same hour, with the same events and audio: D1's 24 frames, Beacon
  Town's 8, Fred Town's 5 and the courtyard's 4. The first capture of Beacon Town differed at 458.00 s in 36 pixels of
  a 15 × 6 area by 1 of 255 in one channel. Its one repeat is main's.

#### Allocation

`alloc_check` of every window over the gate's data mirror, KB a frame of the sim, the build and the UI. Every window is
within its budget.

| Window | Main | Branch |
|---|---|---|
| S1's courtyard | 79.1, 241.5, 51.7 | 79.4, 241.5, 51.7 |
| The Witherstorm escape | 123.9, 590.0, 179.1 | 122.8, 590.0, 179.1 |
| Beacon Town | 89.8, 106.8, 11.5 | 89.8, 106.8, 11.5 |
| Fred Town | 159.4, 187.7, 25.3 | 159.4, 187.8, 25.3 |

The sim's bytes are 0.3 KB above main's in the courtyard and 1.1 KB below in the escape. The alloc lint finds 7 places
fewer in mcsm_runtime than main's baseline, which the branch lowers.

#### Tests and lints

The tests of mcsm_chore (380), mcsm_runtime (105, with a test of the store made again for its entities and its pools),
mcsm_game (643, 12 skipped) and mcsm_look (304) and the player's sim tests (20) pass. The lints `code_shape`, `alloc`
and `game_names` pass on the workstation and `privacy_check` passes on the Mac. `lint analyze` on the workstation fails
as main's tree does there, with the same findings: the flutter packages that the container does not resolve and
`mods/hdr`. `flutter analyze` of the player gives 7 issues, none of them an error or a warning.

#### Not checked in step 2a

- A second pair of Fred Town and Sky City, and a third of Beacon Town on a quiet machine.
- `lint analyze` with every package resolved.
- The release of a set's entity by the finalizer, which no test reaches, and the store's native memory.
- A profile of the sim's reads in place, which would show the share of the own-key reads.


### Step 2b: the values in the records' words

The branch `fix-props2b` is main 383cd04bc with three commits: the words (4439e84f5), the delta's compact key records
(4ec5cdfd0) and a snapshot's references to lists and maps (4c5de9c1d). The checks below ran on 4ec5cdfd0 unless a line
gives another commit. 4c5de9c1d changes only the snapshot's code, the snapshot differ and docs.

`PropRecords` gains `words: pool f64[4]`, and the info gains a fourth word with the value's form. A write puts the value
into the record's four words when the words give back the same Dart value: a bool, an int, a double, a String's id, a
Symbol's or a handle's String ids with the decorative name or file second, or a list of two to four ints and doubles of
element type `double`, `int`, `num` or `dynamic` (`props/prop_words.dart`). Any other value keeps the object form: the
container types, which the game changes in place, maps of a `$type` (`LocationInfo`, `Transform`, the enums), typed
lists and lists of other element types. The words pool places its ranges apart from the crc pool, and a set keeps its
words offset. The store's String table gives a String one id while records hold it and frees the id after. The words
are the data of record. The Dart table of 2a stays as the sim's read memo, rewritten at each write, until the sim's
readers read the words. `PropFloats` and `PropObjects` are not made. A transform or a `LocationInfo` keeps the object
form in the memo.

The replicas' delta is copied from the records (`props/prop_delta.dart`). A key record holds the crc64, the form with
the type id above it and the value words that the form takes, one to four. A value of the object form goes as the
`PropValue`. The delta carries the type names and the Strings new since the last delta. A replica gives a value back
from its words with the same key order, list length and element types. A `List<Object?>` comes back as a
`List<dynamic>`, which `is` cannot tell apart. The sim makes no object per key.

Snapshot format 16 writes each own key with its crc64 and its form. A bool, an int, a double and a String follow as
their type name and value. Any other value is a reference, which keeps a list or a map that two keys or a manifest
share as one object after a restore. `docs/formats/port/snapshot.md` lists the fields. The deep-version memo fields stay
in the bytes until 2c.

`-DMCSM_PROP_WORDS_CHECK=true` reads every value back from its words at its write and fails on a difference.

#### The extraction

The owner stopped the timing of single parts on the RTX. The coordinator times merged parts in batches. One headless
split gives the direction: `route_bench` in JIT with the replica in the same process, at a load of about 15, ms at p50
and p90. Main is main with 2a. The branch is the working tree that became 4439e84f5, with the delta's wide key records.

| Part | Beacon Town, main | Beacon Town, branch | Sky City, main | Sky City, branch |
|---|---|---|---|---|
| Extract | 0.55 / 0.72 | 0.60 / 0.78 | 0.85 / 1.02 | 0.82 / 1.01 |
| The sim store's write | 0.29 / 0.39 | 0.33 / 0.40 | 0.45 / 0.50 | 0.43 / 0.48 |
| The extensions | 0.16 / 0.24 | 0.15 / 0.23 | 0.28 / 0.39 | 0.26 / 0.39 |
| The head | 0.05 / 0.07 | 0.07 / 0.10 | 0.06 / 0.07 | 0.07 / 0.08 |
| `takeDelta` | 0.01 / 0.02 | 0.03 / 0.03 | 0.02 / 0.03 | 0.03 / 0.04 |
| The world | 0.02 | 0.02 | 0.03 | 0.03 |

The property delta is 0.03 ms of the extraction. The head does not read the properties and moves by 0.01 to 0.02 ms,
as much as the whole. The differences are within the load's noise.

#### Exactness

- `route_bench` fingerprints are main's byte for byte in all six windows: the courtyard, D1's route, the escape, Beacon
  Town, Fred Town and Sky City.
- Plan digests over a replica are main's in Beacon Town, the escape and the courtyard, 30 each.
- `snap_check`: each snapshot read back writes the same bytes and 30 frames played on from it are the same, in Beacon
  Town at 100, 440 and 480 s, the escape at 760 and 790 s, the courtyard at 10 and 18 s, Fred Town at 1605 and 1618 s
  and Sky City at 2380 and 2410 s. Beacon Town's snapshot at 440 s has 16,161,283 bytes against 2a's 16,313,237.
- `route_bench --mirror=1 --mirror-sets=30` with the words check from each route's start finds no difference over the
  courtyard (850 checks), D1's route (3,601), the escape (24,081) and Beacon Town (44,578), the counts of 2a's run.
  Fred Town (106,858) has no difference either. Sky City has no difference up to 2350 s of 2417, where the run
  reached its time limit at a load of 55.
- `snap_check` on 4c5de9c1d: the courtyard's snapshots at 10 and 18 s read back write the same bytes and 30 frames
  played on from them are the same.
- `snapshot_data_test` on 4c5de9c1d: a restored session keeps the live object graph.
- Captures were not compared. Main's D1 capture was taken, and the branch's waited for the lock behind gates.

#### Allocation

`alloc_check` of every window over the gate's data mirror, KB a frame of the sim, the build and the UI. Every window is
within its budget.

| Window | Main 383cd04bc | 4439e84f5 | 4ec5cdfd0 |
|---|---|---|---|
| S1's courtyard | 79.4, 241.7, 51.9 | 80.1, 242.3, 52.2 | 79.0, 242.3, 51.6 |
| The Witherstorm escape | 122.8, 590.7, 178.8 | 124.3, 591.1, 179.1 | 122.5, 591.1, 178.7 |
| Beacon Town | 89.8, 106.8, 11.5 | 89.2, 107.9, 11.5 | 87.6, 107.8, 10.8 |
| Fred Town | 159.4, 187.8, 25.3 | | 157.7, 188.8, 25.0 |

On 4ec5cdfd0 the sum of the three is main's or lower in each window. The build is 0.4 to 1.0 KB a frame above main.
Its replica makes the `PropValue`s of the changed keys from the words, which main's build got from the UI's copy of the
message. The UI's part, which includes that copy, is the same or lower. The alloc lint finds fewer places in
mcsm_runtime than main's baseline, which the branch lowers.

Fred Town's window starts from a snapshot in `$MCSM_DATA/reference/alloc/ep204-fred/window.snap`, which has format 15.
The branch does not read it, and the replay from the route's start runs over the check's 20 minutes. The row above
is from a format 16 snapshot that 4ec5cdfd0's code wrote at 1602.0 s, replayed from the route's start in the gate's
container, which has the route's save store. 4c5de9c1d writes lists and maps as references, and its code does not read
that file. The window's snapshot for the branch's head is still to be written with `alloc_run --write-snapshot` at the
window's arguments.

#### Tests and lints

On 4ec5cdfd0 the tests of mcsm_chore, mcsm_runtime and mcsm_look pass. mcsm_game gives 645 passed, 12 skipped and
1 failed: `snapshot_data_test`'s object graph after a restore differed in the words offset, a map that two keys shared
and a `List<Object?>`. 4c5de9c1d fixes it and the test passes there. The lints `code_shape`, `alloc` and `game_names`
pass on the workstation. `alloc`, `code_shape` and `privacy_check` pass on the Mac on 4c5de9c1d, and mcsm_runtime's
tests pass there (101, 6 skipped). `flutter analyze` of the player gives 13 issues on a tree without a player build,
with warnings for the generated asset folders that such a tree lacks.

#### Not checked in step 2b

- Timing on the RTX, which the owner stopped for single parts.
- Sky City's mirror past 2350 s.
- A census of the values by form, with the share of keys that keep the object form.
- `lint analyze` with every package resolved, and `flutter analyze` on a tree with a player build.
- On 4c5de9c1d: the whole mcsm_game suite, which stopped at 214 passed with no failure, and `snap_check` of Beacon Town,
  the escape, Fred Town and Sky City.
- The player's sim tests. The container lacked the engine for the player's shader hook.
- Captures on Vulkan against main's, D1's included.
- Fred Town's window snapshot for 4c5de9c1d and its `alloc_check`.

### Step 2c: the sets as entities

The branch `fix-props2b` has step 2c in d0ed697eb, on 2b's results commit ebce7cf06.

Each set is an entity of the property store's own store from its making on, not from its first key. `Props` holds the
flags, the write target's entity + 1, the version and the memo of the deep version: its value, the clock it was made
at and whether it holds. The versions are f64 fields, exact to 2^53. `PropParents` holds the parents in order as
entities. `PropFound` holds the answers of the parents for keys that the set lacks: the key's crc64, the entity + 1 of
the set that holds it (0 for none, −1 for a forgotten answer) and an open-addressing hash over them
(`props/prop_set_found.dart`). The answers hold while the store's structure clock and its count of snapshot reads are
the ones in the set's row, and a write or removal of a key forgets that key's answer in the set and in every set that
inherits it, as `_InheritedKeys` did. Its file goes. The answers' values are a Dart table beside the found pool, as the
records' values are beside the records.

The set keeps `parents` and its write target as Dart objects as well. They keep the parents and the target alive
while the set lives, as before, and the sim walks them. The flags, the version and the deep memo have no field on the
set any more. A set's records still come at its first key. The store is made again with every component when a pool
or the entities outgrow it. The snapshot's bytes do not change: the set writes the same values from its row. The
snapshot differ compares the row's flags and versions through a view (`PropSetSnap.rowState`).

#### Checks

The owner's queue runs the checks. Before the owner's stop of all runs, mcsm_runtime's tests passed on the Mac (the
whole suite before the new test, `property_store_test` with it). The new test makes the store again with 300 children
that hold answers and checks their parents, answers, write targets, flags, versions and deep versions, and that a
write in the parent reaches every child's answer. After the stop only `dart analyze` ran: mcsm_runtime, mcsm_game and
mcsm_look have no error or warning. The lints `alloc` and `code_shape` pass on the Mac.

#### Not checked in step 2c

- Every check of the queue: fingerprints, digests, `snap_check` with the bytes compared with 2b's, the mirror and the
  suites.
- Timing. An inherited read now reads the answers' two stamps from the set's row and the answer's owner, where
  `_InheritedKeys` read Dart fields.
- The release of a set's entity by the finalizer, which now runs for every set.

#### Steps 3 and 4

Not started. The build and the UI read the sim's sets in place only when the property store's own store is published
to their isolates, which [Publishing the store](#publishing-the-store) designs.

### Publishing the store

The design's steps 1 to 3 are on `fix-props2b` after 2c: the design (11c2551cb), the stamped writes and the frames
(8c3ead5ed), the tables and the readers (dd95f36cc), the new store when every slot is held (301524135) and the bytes
of the object form (d6a3bd282). Its step 4, the plan's steps 3 and 4, has not started.

Beside the design:

- The sim's store keeps 2 slots until its tables are first taken, which makes it again with 6. A replica's store never
  publishes and keeps 2.
- The store's own reader of its last published slot exists from the 6-slot store on. A publish that finds every slot
  held copies that slot into a new store.
- The tables come before the publish in the frame message, and the store's count before the publish. A new store made
  at the publish starts with the next frame's tables.
- A change in place is encoded again once a frame, at the publish, not at each change.

#### Checks

mcsm_runtime's tests pass on the Mac. The new tests cover these cases:

- Every write survives 60 published frames. `PropertyStore.checkRows` compares the rows of the bound slot with the Dart
  objects. A test without the stamp of the words fails at its 9th frame, which shows that the check sees a missing
  stamp.
- A reader reads the published frames in place, across a store made again.
- A reader that holds every slot makes the store again.
- Values of the object form are bytes that a reader decodes, through changes in place and removals.

`dart analyze` of mcsm_runtime, mcsm_game and mcsm_look has no error or warning. The lints `alloc` and `code_shape`
pass on the Mac.

#### Not checked

- Every check of the queue. The frame message now carries the property store's frame and tables, the views bind the
  store's frames, and the sim encodes every value of the object form.
- Timing: the publish's copy forward (`publishCensus`), the stamps, the bytes' encoding and the readers' binds.
- The player across isolates: the build's and the UI's readers on their own isolates, a store made again in a session
  and a busy build isolate that holds every slot. The build isolate waits only for the sim store's slot, so its props
  reader misses the frame after an attach (`PropsReader.missed`).
- The memory of six slots of the sim's store, each about the store's size.

### Steps 3 and 4: the build and the UI read in place

The branch `fix-props3` is main a69ee8b7a with the publishing commits of `fix-props2b` again (the extraction's
`extractor.dart` resolved against main's) and the commits of steps 3 and 4.

- The build isolate waits for the property store's slot of each snapshot as well as the sim store's
  (`GameView.slotArrival`), which pins the frame that it reads.
- The sim store's `LookState` goes. `Visibility.props` holds the entity of the agent's property set. The frame source
  reads the facing flag, the mesh, the mesh list and the shared skeleton's agent in place, and again only when a key's
  record, form, version and words, or for the object form a hash of its bytes, moved.
- Every `GameView` has a `PropsReader` that backs its replica store (`PropertyStore.backing`). `PropSet.get` and `own`
  of a set that the bound frame holds answer from the frame, found by its store key. The UI's binding, PrismUI's
  screens, the camera and the prefs read through these sets, so they read in place too. A set that the frame lacks, such as an agent's set that a read made before the sim did, answers from its own records and walks its
  parents in place. A record's value is a `PropValue` that stays the same object while the record holds the same
  type, form, version and words.
- The replicas apply no delta. The tables carry the frame's written keys, its changed sets with every set that
  inherits from them and its structure moves. A view takes them (`PropertyStore.applyTables`): its key marks and key
  clocks mark the keys, a structure move marks every key, and the changed sets are its applied sets. A set read in
  place gives the published store's deep version, above every version of the replica's own clock, and its
  inheritance.
- The delta goes. The sets no longer track their changes, and `PropDelta`, `PropSetChange`, the tracking fields,
  `takeDelta`, `applyDelta` and the frame message's `props` are gone. The replica tests feed their replicas tables,
  and `tool/snap_size.dart`, which measured the delta, goes.
- A value of the object form goes into the bytes when the tables are taken, as the frame left it: the game changes
  some in place after their write, such as a Location Info's transform. An encoding numbers itself in the record's
  third word.
- The UI mod reads a bound key or an agent's Runtime: Visible again only after a write of that key in any set, a
  structure move, a snapshot's read or another agent (`KeyWatch`, `ShownWatch`).
- The reader compares crc64s and value words as 32-bit halves: an int64 element read of a pool's view boxed values
  above 2^62, which made the build allocate about 50 KB a frame in Beacon Town.

Bugs found and fixed on the way: a publish whose bytes' encoding made the store again published a frame that no
reader could bind; a String's id given again to another String and a value encoded again at the same place read as the
reader's memo's old value.

#### Checks

On the workstation's agent slots, against main a69ee8b7a, on a36cb73a7 (the delta gone):

- Plan digests are main's in Beacon Town, Fred Town and the courtyard (30 each), with no frame missed. The courtyard
  read 189,182 values in place, Beacon Town 1,927,121 and Fred Town 14,505,556.
- The mirror, which for a view that reads in place compares the published store with the game (every set of the
  game's with a store key, its parents, its own keys in order and their values), finds no difference over the
  courtyard (850 checks) and D1's route (3,601).
- The courtyard's fingerprint is main's, and Beacon Town's to 490 s is main's on ab964a7f4.
- mcsm_runtime's tests, the UI mod's tests and mcsm_game's `sim_store_data_test`, `snapshot_data_test`,
  `sim_mirror_data_test` pass.
- `alloc_check` passes. The builds make 259.2 KB a frame in the courtyard (main 241.7), 606.1 in the escape (590.7),
  124.4 in Beacon Town (107.8) and 203.0 in Fred Town (188.8), each within its budget. The sims and the UIs make less
  than main's.
- The extraction in Beacon Town from 430 to 445 s, headless with the mirror, ms at p50 and p90: main 0.27 and 0.41,
  the branch about 0.32 and 0.46 at the same load. The property store's part is 0.01 for the tables and about 0.06
  for the publish, which copies about 400 KB a frame into the next slot. The UI mod's tick and frame are about 0.09.
  Main's delta was 0.01. Four slots copied 360 KB, as most of the pages change every frame, and risk a lagging
  build's binds, so the store keeps six.

The build isolate's frames (`build_isolate.dart`, `_slim`) carried no property store frame, store count or tables
until f09d2d9ed. Its reader then attached to no store, and its reads in place fell back to its own empty sets: the
captures across isolates drew Beacon Town's night sky and default colours, which the inline runs and the headless
checks did not see. `build_isolate_data_test`, which compares the plans of the build isolate with the UI isolate's,
fails on the tree before the fix at frame 2 and passes after it over 900 frames.

#### Not checked in steps 3 and 4

- Timing on a player and the player across isolates: a remote reader's first frame after an attach, a busy build
  isolate that holds every slot and a store made again in a session.
- The whole mcsm_game suite with `joint_kernel_test`, the player's sim tests (`isolate_sim_data_test` now counts the
  reader's sets), captures and the escape's and Sky City's mirrors. The player did not analyze on the Mac, which has
  no Flutter.

### Step 4b: the publish copies what the frame wrote

The branch `fix-props4` is `fix-props3` on ecs-int df02b7a99, where the tick writes the sim store's frame. The
conflicts were the sim store's `LookState`, which goes as in step 3, with the tick's writes of the look keys through
the property store, and the frame message, which keeps the event ring's place and the property store's fields.

A census (`MCSM_PROPS_PAGES=1` in route_bench) found what each frame changed and copied in Beacon Town from 430 to 445
s. The publish copied about 420 KB a frame into the next slot, for a few dozen records that a frame changed:

- The sim's memos, the answers of the parents and the memo of the deep version, changed every frame. They move to a
  store of their own that is never published (`props_memo.yaml`). About 300 KB a frame was left.
- A frame writes about a thousand values over a few dozen records, whose stamps marked about 12 pages of the info and
  the words in five frames. The writes in place of the info, the words and the sets' versions stamp no page and mark
  no row. Each frame logs the records and the sets that it wrote, once each, and a begin copies each once from the
  slot published last. A slot further behind than the log's 8 frames gets both pools whole.
- A set that goes keeps its entity for the next set made, with its components and empty ranges. A despawn moved the
  rows of its chunk and stamped the entities' tables, which the next five begins copied whole.

A probe of the writer's begins, with a pattern in the slot that a begin takes, then found about 4.8 KB in each of
1,123 begins and 1.4 KB of logged records. The mean of the copy stays about 110 KB a frame: the 5 begins that the
probe missed copied most of the store, which the census does not explain yet.

#### Checks

On the workstation's agent slots, against main a69ee8b7a, on 4b8c5493c (the code of the head):

- Plan digests are main's in Beacon Town, Fred Town and the courtyard (30 each), and in Beacon Town and Fred Town
  with `MCSM_PROP_WORDS_CHECK`, with no frame missed.
- The mirror from saved states finds no difference in Beacon Town (1,489 checks), the escape (546) and Fred Town
  (1,058). The courtyard's and Beacon Town's fingerprints are main's.
- mcsm_runtime's tests, the UI mod's tests and mcsm_game's `sim_store_data_test`, `snapshot_data_test`,
  `sim_mirror_data_test` and `joint_kernel_test` pass. `alloc_check` passes with the builds and the sims as on
  `fix-props3`.
- The extraction in Beacon Town from 430 to 445 s, headless with the mirror, back to back with the rebased branch
  before this step (6f8481502) on a loaded machine, ms at p50: the publish 0.07 before, and after it the begin 0.01,
  the writer's publish 0.01 and the logged records 0.01, about 0.03 with the laps between them. The whole extraction
  went from 0.21 to 0.17. The UI mod's tick and frame are about 0.09 to 0.10 in both.

#### Not checked in step 4b

- The publish on a player, and a slot held longer than the log by a reader on another isolate, which a test cannot
  make: the log's whole copy of the pools is unchecked in a run.
- The UI mod's per-frame cost is untouched. Its reads in Beacon Town, timed with `MCSM_UI_PARTS=1`, are about 70
  hidden agents' checks a frame (11 µs), 1 unchanged one and 3 or 4 agents read whole, with most of the time in the
  agent bindings (about 96 µs for 148 bindings) and the scene mirrors (about 80 µs for 8), on a loaded machine.

### Step 4c: the UI mod's frame

The branch `fix-props5` is 570cda516 with the alloc lint's fix (the census's cold markers) and the UI mod's reads.
`MCSM_UI_PARTS=1` times the bindings by kind, the agents' reads by part and the UI model's delta, every 600 frames.
In Beacon Town from 430 to 445 s a frame reads 148 agent bindings, 8 scene mirrors, 13 property bindings and 4 chore
bindings. About 70 agents are hidden and cost their shown check, about 0.1 µs each. One is unchanged. 3 or 4 are
read: their places move every frame, about 25 values each, which the model writes and its delta encodes (about 450
bytes a frame).

- An agent's read writes its place only when its place's inputs moved, and its keys, textures and text only when
  theirs did, about 0.6 agents a frame. It reads its place once, not once a component.
- A camera's place and lens are read once a tick for every agent that it draws, and an agent's scale and alpha again
  only when its chain's version moved. `cameraFov` and `textOf` hash their keys once, and `textOf` keeps the Lua
  bytes of an agent's same Text String.

The timed reads fell (the scene mirrors from about 70 to about 40 µs, the agents read from about 105 to about 70 µs,
the keys and textures from about 32 to about 17 µs), but three pairs of runs back to back show no difference in the
extensions' part of the extraction at p50, about 0.13 ms on the loaded machine for both. What is left is the moving
agents' 25 values each, their writes into the model and the model's delta, about 30 µs, and the bindings' own walk.
A frame where nothing moved costs the walk and the shown checks. Below 0.05 ms for the whole extraction needs the
places off the sim: the UI could project the agents from the published sim store itself, which holds their and the
cameras' places, in place of 25 values an agent from the sim each frame.

#### Checks

On the workstation's agent slots, against main a69ee8b7a, on the UI's code (p6g):

- Plan digests are main's in Beacon Town, Fred Town and the courtyard, also with `MCSM_PROP_WORDS_CHECK`, with no
  frame missed. The mirror from saved states finds no difference in Beacon Town and the escape. `alloc_check`, the
  alloc lint, mcsm_runtime's and mcsm_game's tests and the UI mod's tests pass.

#### Not checked in step 4c

- The UI on a player and the screens' pictures with the reads gated by part.

