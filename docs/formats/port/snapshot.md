# State snapshots (.snap)

A snapshot file holds the game sim's whole state between two frames of a recorded run, so a replay of that run's route can start there instead of at the beginning.
The file is prismarine_replay's snapshot file with mcsm's format `gameSnapshots` (`packages/mcsm_game/lib/src/persist/snapshot_file.dart`), and `packages/mcsm_game/lib/src/persist/snapshot.dart` defines the body, on the object-graph codec of `prismarine_snap` (prismarine); the snapshot shadow (`apps/mcsm_shadow`), the player's sim (`apps/mcsm_player/lib/src/sim/sim_host.dart`) and `ReplaySnapshots` (`packages/mcsm_game/lib/src/persist/snapshot_replay.dart`) write it, and the player and the route tools read it.
What a snapshot covers and who takes it when is in [runtime](../../areas/runtime.md) "Snapshots".

## Location and name

- A run's snapshots are `runs/<stamp>/snapshots/<frames>.snap` under `$MCSM_DATA`, where `<frames>` is the number of route frames played before the snapshot, zero-padded to nine digits (`000012345.snap`).
- A route finds its snapshots in `snapshots/` beside it, and for a route at `<run>/dumps/<n>/route.jsonl` or `<run>/saves/<n>/route.jsonl` also in `<run>/snapshots/`.
- A file is written to `<name>.tmp` and renamed, so a reader never sees a half-written one.

## File layout

- One JSON header line (UTF-8, ended by a line feed), then the body compressed with zlib (level 6) to the end of the file.
- A reader reads the header up to the first line feed (at most 64 KiB) and skips the file when it is not JSON, its `format` is not `mcsm.snapshot/1`, or its `version` is not this build's `gameSnapshotVersion`.

## Header

| key | value |
|---|---|
| `format` | `mcsm.snapshot/1` |
| `version` | `gameSnapshotVersion`, the body's format version (16) |
| `frames` | route frames played before the snapshot |
| `time` | the game time (`runtime.time`) |
| `frame` | the session's frame count |
| `routeHash` | the route hash after the header and the first `frames` frame lines, as 16 hex digits |
| `logLines` | event-log lines before the snapshot |
| `logKept` | of those, the lines that are not real-time-only |
| `scene` | the bottom scene's name |
| `bodyBytes` | the uncompressed body's size |
| `writeMs` | the time the body took to write, in ms (two decimals) |
| `reason` | why it was taken: `scene`, `periodic`, `periodic (held frame)`, or `asked` |

- The real-time-only event-log lines are those of type `hitch`, `held`, `host` and `warning`; a replay from a snapshot compares a run's log from `logKept` on.

## Belonging to a route

- A snapshot belongs to a route when the route's hash after its header and first `frames` frame lines equals the header's `routeHash`.
- The hash is 64-bit FNV-1a over each line's UTF-16 code units and a line feed, from 0xcbf29ce484222325 ([route](route.md) "Route hash").
- A replay to frame n (or game time t) takes the matching snapshot with the most frames at or before n (or with `time` at or before t), skips the route to its `frames`, and plays on from there.

## Body

The decompressed body is one `prismarine_snap` stream: unsigned integers as LEB128 varints, signed integers zigzag-encoded, doubles as their 8 little-endian bytes, and every object written once and named by its index after that, so shared references and cycles come back as they were.

In order:
1. `gameSnapshotVersion` (uint); a body of another version is refused.
2. The Lua state's flags (int): bit 0, its container metatable was made; bit 1, it is the session's first Lua state (built over stubs of every engine name); bit 2, a UI mod's state of the format before extensions, which this build refuses; bit 3, the session has extensions, whose list follows; bit 4, the event stores have marks of scripts, which follow the list.
3. With bit 3, the extensions in their order: their count (uint), then each extension's id (str) and version (uint), the id of the UI mod's extension being `ui with the mods <id> <version> <hash>, …` in a session with player's mods; a reader whose session's list differs refuses the body.
5. A boot signature (int): FNV-1a over the count, kinds and native names of the Lua state's boot objects; a reader whose build makes the state differently refuses the body.
6. The state of the known roots, which the fresh session already has and both sides register in the same order: the slice, the session, the runtime with its properties, chore engine, world, idle manager and camera director, the dialog manager and its host, the Lua context, VM, script manager, objects and object cache, the scenes, the subtitles, the RNG, the pad poll, with extensions the extensions' host (their next Lua id) and each extension's section (the UI mod's: its state with the bindings, the screens' input functions, the pending UI events and the module files run, then the UI model), then the host's extras.
7. The weak tables, for the keys the stream holds.
8. The event log's tail: the index of its first line (uint), the kept lines before it (uint), then the count and the lines, at most the last 400.
9. The process counters: the next Lua object id, `math.random`'s seed and the next agent serial (ints).
10. A boolean, then, when true, the host's tail object (the audio bridge) as its own section, read once the reader's host has made it.

- Values the slice holds (a manifest agent's property values, a dialog's rule values) are written by their origin and found again in the reader's own slice data.
- A property set's own keys (from version 16): their count (uint), then per key in order its crc64 (int), its value's form (uint) and the value. A bool, an int, a double or a String has its type name (str) and then the value. A value of any other form is a reference: a list, a Symbol's or a handle's map, a container, an embedded set, a map of a `$type` and the rest. Two keys or a manifest can share a list or a map, and a reference keeps that. The form's low byte is the kind: 0 the object form, 1 a bool, 2 an int, 3 a double, 4 a String, 5 a Symbol, 6 a handle and 7 a list. A list holds its length in bits 8 to 11, its ints in bits 12 to 15 and its element type in bits 16 to 19 (`dynamic`, `double`, `num`, `int`). Bit 8 of a Symbol or a handle says that its second key is present.
- With the mod Original Game Fixes the world's section ends with its fades: their count (uint), then per agent its lower-cased name (str), the weight of its last Mover value and that value's place (4 doubles). A session without the mod has none and refuses the snapshot of one with it.
- With the mod's option for quick cuts two bools, a double and an int follow the hold's seconds in the session's section: whether the hold counts frames alone, whether the scene that shows is the one of the last frame the seconds of the hold so far and the frames that it was asked for. The slice's section begins with a bool for the option with the mod.
- A Lua object of a state the session has closed may not appear in a snapshot; writing one fails.
- Bump `gameSnapshotVersion` whenever any codec's bytes change: readers then skip older files instead of misreading them.

## Schedule and pruning

- A playing session takes a snapshot at the first frame after a scene opens (at most one per 20 s of game time) and every 180 s otherwise, on a frame held by RenderDelay when one comes within 30 s (`SnapshotSchedule`).
- `PRISMARINE_SNAPSHOT_EVERY=<s>` (or `MCSM_SNAPSHOT_EVERY`) takes one every s seconds of game time and at scene opens at most that often, without waiting for a held frame.
- Pruning keeps every snapshot of the last 600 s of game time and, before that, the latest of each 300 s span.
