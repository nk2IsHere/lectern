# Dense ids for names: design

The sim, the builder and the runner look things up by their names. A lookup hashes a string, compares it with the
string in the bucket and often lower-cases it first through a memo map of its own. Property keys go through Telltale's
CRC-64 of the name and a hash of that CRC. This design numbers agents, property keys, roles, streams and the other
named things 0 to n in tables of our own and keeps their data in lists by that number. Telltale's names, Symbols and
CRCs stay at the edges: file and resource lookup, Lua, the snapshot files and the logs. The game's results, the plans,
the frames and the snapshots stay byte-identical. Core game logic stays in Dart, the isolates share no memory and their
number stays the same.

## Survey

Perf profiles of five windows on the RTX workstation (2026-12-10, the cliffs at 805 s, Fred Town at 1,605 s, the
damaged town at 405 s, the tower office at 1,605 s and Ep104's chasm, `agents/worst/tmp/t9-*.pkl` on the workstation,
read with `data/evidence/perf5/scripts/prof5.py attrib`) give the samples whose leaf is a hash map, a hash set, a hash
code, a string compare or an Expando. They are 24 % of the build isolate, 24 % of the sim and 7 % of the UI isolate.
The first own caller of each sample sorts them into families.

| Family | Sim | Build | UI | Main callers |
|---|---|---|---|---|
| Agents by name | 11 % | 4.5 % | | `lowerName`, `SceneManager.findAgent` and `agentOf`, `Runtime._agentSet` and `properties`, `SliceIndex.agent`, `AgentWorld`, `GameView.findAgent`, `MapAgentNodes.anchor`, `RuntimeFrameSource` |
| Chore engine by agent and joint name | 2.5 % | | | `ChoreEngineFinish._stateFor`, `_Layer._slot`, `_evaluate`, `_clip`, `PoseStore.hold`, `_posesTo` |
| Scenes by name | 0.7 % | | | `FrameExtractor._scenesChanged`, `_textsOf`, `sceneExact` |
| Property keys | 1.5 % | 1 % | | `keyOf`, `_KeyMap.same`, `_AgentKeys`, `PropertyView._transientOne` |
| Plan codec and frame roles | | 5.8 % | | `PlanWriter._block`, `_roleNative`, `_known`, `_string`, `FrameRole.of`, `ConstantBlock._at`, `DrawKeep._giveOne` |
| Look builder | | 3.8 % | | `meshDrawPlan`, `Expando.[]`, `_gather`, `_lightPasses`, `BuildFrame.lights`, `symbolOf`, `_objectRoleOf` |
| Particles and audio | 0.8 % | 0.8 % | | `FrameParticles._kinds`, `_groupEntries`, `_BridgeSources._madeAgain`, `_agentParams` |
| Runner | | | 2.5 % | `_RunnerPulledAdd._pulledAdd`, `_uniformEntry`, `_SourceShaders.[]`, `Assets.shaderRecord`, `_Record.hashCode` |

The rest of each total is spread thinner, mostly sets of objects and hash codes of records. `lowerName` alone is 4.2 %
of the sim: `FrameExtractor._scenesChanged` calls it through `SliceIndex.isRuntimeAgent` for every agent of every
active scene each frame, `_textsOf` for every text candidate and the scene manager for every agent lookup.

The same name is often looked up through two or three maps in a row. `Runtime.agentSet('Jesse')` looks the string up
in a map by exact string, then `SliceIndex.agent` looks it up in its own map by exact string, then `lowerName` maps it
to its lower-case form, then the scene manager looks that up. A caller that already holds the agent's manifest entry
still goes through an identity map of entries.

## Principles

- Our own dense ids, 0 to n in a table of their owner, number every named thing that a hot path looks up. The data of
  an id is in lists by that id, one list per kind of data, which is the layout of the components of an entity system.
  No entity system comes with this design and none is precluded: the agent's entry index is the entity id.
- An id is given once: at slice load, at scene load, when the game makes an agent or when a builder or runner first
  meets a name. The hot paths read lists by id. An id of an agent stays the same for the life of its slice index, which
  is longer than the life of any of its scenes.
- Names, Symbols and CRCs stay at the edges: Lua, the slice's files, file and resource lookup, the snapshot files, the
  logs and the plan's JSON form. A call from Lua resolves its string to an id with one lookup, as it does today with its
  first map. A walk that the exe makes in CRC order sorts by the CRC column of the ids (below).
- An id decides no order. Every walk keeps the order that it has today, listed under "Iteration order". A list by id
  that indexes an ordered structure holds the same objects as that structure and is used for lookups only.
- No id is written into a snapshot or a save and no id of a local table crosses an isolate. A reader rebuilds its ids
  from what it reads. The snapshot bytes stay the same. A list by id that indexes a map of the snapshot goes on
  `snap_diff.dart`'s ignore list with the other lookup caches.
- Ids of one space are dense from 0. A list by id grows when a new id comes, which happens at a load or a scene's
  setup and not in a steady frame. The alloc lint keeps per-frame code free of allocation.
- A step changes the lookup and the storage behind it, not the meaning. A table that groups agents by case-folded name
  today groups them by agent key; a table keyed by manifest entry today is keyed by entry index.

## Id spaces

| Space | Owner | Assigned | Lifetime | Across isolates |
|---|---|---|---|---|
| Entry index (the entity id) | `SliceIndex` | `SliceAgent.index`, the place in `allAgents` (exists today) | the slice index | equal (exists today) |
| Agent key | `SliceIndex` | each distinct case-folded agent name of the manifest in manifest order, then each new name of `addRuntimeAgent` | the slice index | equal, see below |
| Scene index | `SliceIndex` | the place of a scene in the manifest's scene list | the slice index | equal |
| File key | `SliceIndex` | each case-folded file name of the manifest's listing and of `putChore` | the slice index | not sent |
| Property key | `PropKeys`, one table per isolate | each distinct key CRC on first sight, with its CRC kept in a column | the isolate | not sent |
| Name id | `NameIds` of `prismarine_kept`, one table per owner | each distinct string on first sight | the owner | not sent |
| Frame role id | `prismarine_frame` | `FrameRole.id`, one per role name in the isolate in the order of making | the isolate | not sent |

### Entry indexes and agent keys

`SliceAgent.index` exists and is equal on every isolate. Data that belongs to one manifest entry today, such as the
runtime's maps of entries (`_xOf`, `_viewOf`, `_eOf`), goes into lists by entry index.

An agent key stands for a case-folded agent name: every entry whose name lower-cases to the same string has the same
key. The scene manager, the runtime's sets, the world and the chore engine group agents by such names today through
`lowerName`, as the exe finds agents by name. The key keeps that grouping. `SliceAgent.key` holds the key of an entry,
and `SliceIndex.agentKey(name)` gives the key of any string or -1 for a name that no entry has. That lookup is one map
by exact string, filled on the first miss from a map by case-folded name. A string that is not an agent's name keeps
the code path that it takes today, which holds the few names that Lua uses before an agent exists.

Every isolate that holds a `SliceIndex` reads the same manifest and gives the manifest's names the same keys. The sim
adds run-time agents with `addRuntimeAgent` and the replicas on the UI and build isolates add them in the same order
from the frame message's `runtimeEntries`. A new name takes the next key on each side. The frame message carries each
run-time entry's key once with the entry and the replica fails loudly when its own key differs. A snapshot read adds
the snapshot's run-time agents in their order in `allAgents`, which is the order in which a replica built after the
restore receives them. A message between isolates may then carry an entry index or an agent key in place of a name.

`SliceIndex.isRuntimeKey(key)` holds whether `addRuntimeAgent` made an agent of the key's name, which is what
`isRuntimeAgent(name)` answers today for every entry of that name. The extractor's per-frame checks read it by the
entry's key.

### Scene indexes and file keys

A `GameScene` gets the index of its entry in the scene list. Per-scene memos keyed by lower-cased scene names become
lists by that index. A scene's flags that code derives from its name each frame, such as a `ui_` scene, become
fields. File keys number the chores, props, clips and skeletons that the slice index loads by name. Their caches
become lists by file key. A chore instance holds the keys of its resources from its start.

### Property keys

`PropKeys` numbers property keys 0 to n in the isolate and keeps each key's CRC in an `Int64List` column. A property
set keeps its own keys in insertion order, as `_KeyMap` does today, by property key in place of CRC. The key's CRC is
read only at the edges: Lua passes and receives Symbols, the snapshot writes the CRC of each key, the property delta
carries CRCs that the replica turns into its own keys. The walks in CRC order sort by the column. A key that
the code knows, such as `Text String` or `Scene: Location Info`, gets its property key once in a static field. The
string memo `keyOf(name)` gives a property key.

### Changes per key

A property set's version moves when any of its keys changes, and a reader that holds values of the set reads every key
that it holds again and compares it. In Ep205's tower office `_agentKeysIn` and `_AgentKeys._holds` take 7 % of the
build isolate, and the particles' `readsSame` pays the same way. With dense property keys a set keeps the version at
which each of its own keys last changed, in a list by the key's place in the set, and a store keeps a version per
property key for the writes in any set. A reader keeps the version at which it read each key and reads again only the
keys whose versions moved. A change of a set's parents or a clear of its keys still makes every reader read all its keys
again, as the structure clock does today. The replica's sets take the same versions from the property delta, which
lists each changed key. This step comes after the property keys and changes no value that a reader gets.

### Name ids

`NameIds` in `prismarine_kept` gives each distinct string of one owner a dense id: `idOf(text)` assigns, `find(text)`
returns -1 for a string it has not seen and `text(id)` gives the string back. An owner that folds case asks
`lowerId(id)`, which interns the lower-cased string once. The builder's and runner's names use such tables: the joint
names of a pose, the audio bridge's parameter names, the particle groups' keys, the mesh streams and the runner's shader
ids and uniform names. Each table belongs to the object that needs it, which keeps its ids dense for lists of its own
size.

`lowerName` stays for code that holds only a string. The hot callers stop calling it once they hold an id.

### Frame roles and the plan codec

`FrameRole` gets a dense `id` in the isolate. `PlanWriter` keeps the bytes it last sent for each role in a list by
role id in place of an identity map of role blocks. The codec's maps of byte blocks by identity are not about names and
stay out of this design: an id on a `Uint8List` needs a change of the plan model, which the retained rendering design
owns. The writer's string table stays a map by string. A kept draw or pass that the writer sends by reference already
skips its strings.

### Runner

The runner looks up a draw's shader records and uniform entries by name. A draw that the plan keeps from frame to
frame holds the runner's objects in `runnerState`. The runner keeps the resolved entries there in a list by the
stage's uniform index. Draws made new each frame resolve through a `NameIds` of the runner.

## Iteration order

The walks below decide the order of an update, a draw, a message or a Lua callback. Each keeps its order as follows.

| Walk | Order today | Kept by |
|---|---|---|
| `SceneManager.liveAgents` and `liveAgentsByName` (the drawn agents, the replica's live list) | insertion order of the map by case-folded name; a name is never removed | the map stays; the list by agent key holds the same list objects for lookups |
| `GameScene.agents`, the destroy queue, the camera layer | lists | unchanged |
| The chore engine's states (`Map<String, AgentState>`), sent as `stateOrder` | the order in which the engine makes states | the map stays; the engine keeps lists by agent key beside it |
| `applyChoreProperties` | creation serial, ties in the states' order (properties.md "Order of the agents") | the same sort; the serial is read by agent key |
| A property set's own keys (the replica's key order, the key callback records, the snapshot) | insertion order, a removed key added again goes last | `_KeyMap`'s order by property key, the same entries in the same order |
| `PropSet.keys`, `PropertyGetKeys`, the dialog rules' item keys | ascending unsigned CRC (properties.md, dialog-runtime.md) | sorted by the CRC column |
| `PropertyStore._sets` (tracking start, the snapshot) and the flush queue | insertion order, a list | unchanged |
| `Runtime._views`, `propertyAgentList` (the world's attachment scan) | insertion order | unchanged; the lists by entry index are lookups |
| `AgentWorld`'s maps of attachments and poses, sent in `WorldDelta` | insertion order by case-folded name | the maps stay where a delta walks them; lookups go through lists by agent key |
| Lua tables and `pairs` | Lua object ids (`LuaObject.id`) | unchanged; no Lua value holds one of these ids |
| The localization registry, `BundleGetResources`, `ResourceSetGetAll`, `QueryEventLog` | Symbol order, as the exe's `std::map` | unchanged; these are edges and keep their CRCs |
| The audio bridge's emitters, the particles' groups and emitters | the order of their agents and of the scene's lists | unchanged; ids index their state only |
| The plan's passes, draws and rows | the builder's order | unchanged |

A step that turns one of these maps into a list by id must give the list the walk's order, or keep the map for the
walk. A list by id is never walked in id order where the walk's order is visible.

## Snapshots and saves

A snapshot writes names and CRCs as it does today. `SliceIndex.snapRead` gives the run-time agents that it reads their
keys. `SceneManager.snapRead` reads its map of live agents by name and fills its list by key from it. A property set
reads CRCs and turns each into a property key. The runtime's lists by entry index fill again on the first lookup, as
the identity maps did. Save files hold no id. Existing snapshot files stay readable and `gameSnapshotVersion` does not
change. The object graph check of a restored session leaves the lists by id out, as it leaves out `_xByExact`.

## Lua

Lua passes and receives names and Symbols. A binding that takes an agent name calls the same function as today, which
resolves the name to its key at its start. A binding that takes a key Symbol turns it into a property key once. No Lua
value holds one of our ids.

## Exactness and proof

Each step proves the same results as main before its timing:

- `route_bench --fingerprint` over the routes of both seasons, with `--mirror=1` for the replica;
- the snapshot tests and `snap_check --diff` at one moment of each season;
- `route_plan --digests` of the build windows and `route_plan --codec` digests for the codec;
- D1 against `data/reference/d1/5b29b26c` and the capture sets of `perf7/scripts/verify.sh` byte for byte on the Mac,
  the Linux capture sets of `p7-caps.sh` and `p7-capcmp.sh` on the workstation;
- `corpus_ws.dart check <tree> --gate` on the workstation after each step that touches the sim, the full corpus once at
  the end.

The timing proof is back-to-back pairs of main and the step: `route_bench` `game.total` over the sim windows and
`route_plan --codec --native` over the build windows on the Mac, both on the workstation. The build isolate's p50
and p90 in the player on the RTX is the third, with the load noted.

## Out of scope

- The plan model and the codec's tables of objects (the retained rendering design).
- An entity system. The ids and lists by id leave room for one.
- Strings inside the Lua VM.
