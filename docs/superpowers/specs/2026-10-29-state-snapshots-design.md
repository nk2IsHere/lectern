# Game-state snapshots

Status: decided 2026-10-28; built 2026-10-30; on by default.
The original plan to write snapshots in the sim isolate (or a shadow isolate) was replaced by a separate shadow process.

## Decision

Reproducing a reported moment replayed the whole route from the episode start (~12 min or more for a late Ep105 dump, several times per bug).
Decided 2026-10-28: the sim's full state is written during play at scene changes and every few minutes, and a replay loads the latest snapshot before its target and plays only the rest of the route.

How to save a Dart game's state:
- Generic reflection: no `dart:mirrors` in AOT; kept only as the JIT checker.
- The VM's serialisers can't write a graph to bytes and read it back.
- Generated codecs: Dart can't make an object without a constructor, and most state has `final` fields, so construction would be hand-written anyway.
- **Chosen:** hand-written codecs beside each class, on a small identity-keeping framework, plus a reflection-based checker that compares a restored session with the original field by field.

How a reader gets what data can't make (closures, Lua natives, the session's wiring):
- **Chosen:** restore into a fresh `GameSession` (constructor only, no boot), find the objects it already has by key and make the rest.
- Closures in state are made through `snapFn(fn, kind, args)` recipes; a closure without a recipe is a write error.

Parameters (decided without a check-in): 180 s of game time between periodic snapshots plus scene opens (at least 20 s apart); pruning as below; no build id (validity is the route hash); the renderer's state is not saved.

## Current design

**Framework:** `packages/mcsm_snap` (shared references and cycles kept, typed containers, typed data byte-exact, closures by recipe, records, weak tables); codecs as `snapWrite`/`snapRead` or in each package's `src/snapshot.dart`; `packages/mcsm_game/lib/src/snapshot*.dart`.

**What a snapshot holds:** everything the next sim frame reads, at a frame boundary after the tick and the audio bridge's update:
- Lua: tables with their raw node layout, closures, upvalues, coroutines with frames, userdata, prototypes by chunk (reloaded by name and hash), object ids, `math.random`'s seed; only the current Lua state (an object of a closed state is a write error).
- Runtime: property store and views, world, camera director, idle manager, event-log tail.
- Chores, dialogs, the game session's scenes, agents, scripts and threads, walk and input state, saves, resource sets, the engine RNG, render-delay state.
- Audio bridge (the sim side): channels, emitters, music, ambience, fades, RNG, as the snapshot's tail.
- Values from the manifest or a dialog's tables are written as their origin and read from the reader's slice data.
- Left out: slice data, caches and memos, the replica side, the preloader, the renderer and mixer.

**File:** `runs/<stamp>/snapshots/<route frames>.snap`: a JSON header line (format, frames, game time, route hash, event-log counts, scene, sizes, reason), then a zlib body.
A snapshot belongs to a route when the hash of the route's header and first `frames` lines matches, so a dump's or debug save's route finds its run's snapshots.
`gameSnapshotVersion` is bumped when the format changes; older snapshots are skipped for the full replay.

**When:** the first frame after a scene open (at most one per 20 s) and every 180 s, preferring a RenderDelay frame within 30 s (`MCSM_SNAPSHOT_EVERY=<s>` for checks).
Pruning keeps the last 600 s of game time and the latest of each 300 s before.

**Who writes them in real time:** the snapshot shadow, a separate process (`apps/mcsm_shadow`) that receives the run's recording line by line and replays it at utility QoS.
A replay is exact, so its state is the playing game's; the game never stops for a write.
Writing in the sim isolate cost 70–150 ms per snapshot (more late in an episode), and a shadow isolate's collections stopped the whole isolate group.
Captures write in process.

**Who reads them:**
- `route_check`, `route_bench`, `route_audio` start at the latest valid snapshot before their target (`--snapshots=<dir>`, `--snapshot=<file>`, `--snapshots=off` for the full replay); `route_check --write-snapshots` adds snapshots to an older run.
- The player: `--start-at=t:<s>` along a recording, `--dump-at`, `--capture`, F1 restart and debug-save loads restore the latest snapshot before the target and fast-forward the rest; its own recording continues from the route's prefix (`--snapshots=on|off|read|write`).
- Every fast-forward runs the audio bridge into a dropping sink and resyncs the output at the target, so what was playing plays on.

**Exactness:** `tool/snap_check.dart` (restore, field-by-field diff, re-snapshot bytes, frames forward), `tool/snap_compare.dart`, `tool/snap_bench.dart`; `test/snapshot_data_test.dart` restores a treehouse run mid-cutscene, mid-dialog, at an open choice and in free walk.
Proven on a full Ep105 run: events, route fingerprints and bridge commands identical from 12 snapshots; treehouse D1 frames and audio byte-identical with snapshots on and off.
A late Ep105 dump is reached in about 80 s instead of 36 min.

**Caveats:**
- A snapshot holds what the recording build computed; to verify a fix whose effect starts earlier, replay with `--snapshots=off`.
- After a restore or fast-forward the playing sounds restart at their positions (resync), not sample-exact.

**Adding state:** a field the sim keeps between frames goes into its class's codec; a closure kept in state gets a `snapFn` recipe; `snapshot_data_test` and `snap_check --diff` show what was missed.

## Links

- docs/areas/runtime.md (snapshot format, schedule, adding state)
- docs/areas/testing.md (route tools and their flags)
- docs/areas/player.md (`--start-at`, debug saves)
