# Zero-copy pose handover (sim → UI)

Status: approved as an experiment 2026-10-21; built the same day; on by default.
As built, the store is refined from the original "copies per stream" to pooled blocks per packed pose with slot reference counts.

## Decision

The poses are most of each frame's sim → UI handover (~165 KB of ~192 KB in TownFairHall).
Copied through a SendPort, they became garbage on both isolates every frame.
Decided 2026-10-21: poses live in native memory both isolates address; the sim writes them in place, the UI reads them in place, and ownership changes only at frame boundaries.
- One address space, one writer per buffer at a time, ownership swaps instead of copies; no separate heaps or processes (see docs/memory/decisions.md).
- The object parts of the snapshot (property deltas, scenes, log lines) stay ordinary messages.

## Current design

`packages/mcsm_game/lib/src/sim/pose_store.dart`:
- A PoseStore of malloc'd, 128 B-aligned blocks (package:ffi), pooled by size, so two blocks never share a cache line.
- The extractor writes each packed pose (7 float32s a joint) into a block.
- `PackedPose.at(skeleton, address, floats)` crosses the isolate boundary as ints; `data` is a `Pointer.asTypedList` view made where it is read.
- The extractor holds each replica slot's block (`s:`/`a:` per state's pose and absolute pose, `w:`/`wa:` per world pose); a dropped state or world pose drops its slot.
- `GameView.apply` posts `ReleaseOp(frame)` through its input; in isolate mode the op travels with the next frame request, inline it applies at once.
  Blocks dropped at or before that frame return to the pool.
- Inline mode (captures) packs into the same store, so both modes share one path.

Memory model: the sim's writes happen before the send that names a block, the UI's reads after the receive; the UI's last read happens before its release, which the sim applies before reusing the block.
Dart message passing gives the ordering; no atomics are needed.

Switches: `MCSM_POSE_POISON=1` fills returned blocks with NaN (a read of a released block then shows in captures, fingerprints and `route_bench --mirror`); `MCSM_POSE_STORE=off` packs into owned lists as before.

Checks: unit tests (`test/pose_store_test.dart`), `sim_mirror_data_test` with poisoning, `route_bench --mirror=1` with poisoning, fingerprints identical, captures byte-identical.

Open: writing the engine's final poses straight into the blocks (the extractor still copies them in once).

## Links

- docs/areas/perf.md (thread ownership, GC)
- docs/areas/runtime.md (the sim isolate and its replica)
