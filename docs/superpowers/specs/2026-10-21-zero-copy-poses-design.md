# Zero-copy pose handover (sim → UI): design

> Status 2026-10-21: the user approved trying it ("we can try"). The assessment is in `docs/memory/status-perf-thread-ownership.md`.

## Goal

- The poses (the bulk of each frame's handover: ~165 KB of ~192 KB in TownFairHall) live in native memory that both isolates address.
  - The sim writes them in place.
  - The UI reads them in place.
  - Nothing is copied across, and nothing becomes Dart garbage.
- Each buffer has one writer at a time. Ownership changes only at frame boundaries, and the release travels with the UI's ordinary messages.
- It all happens in one address space, with no new serialization: the existing messages simply carry a few ints where they carried a Float32List.

Not in scope: the object parts of the snapshot (the property delta, scenes, log lines). They are small and stay messages.

## Today

- The extractor packs every changed pose (a state's pose and absolute pose, the world's poses) into a new `Float32List` (`PackedPose.of`, 7 float32s a joint).
- The SendPort copies it into the UI isolate, and the replica binds it to its skeleton's joint names (`PoseBinder`).
- Both lists are garbage a frame later: ~165 KB on each side.
- Inline mode (captures) sends the engine's own maps, unpacked.

## Design

### The pose store (`mcsm_game` `sim/pose_store.dart`, sim side)

- **Regions.** One region per pose stream: an agent's pose, its absolute pose, or a world-only pose. A region is a native block (`malloc`, 128 B-aligned through the allocation's alignment and a 128 B stride) of `copies × joints × 7` float32s.
- **Copies.** A region starts with 3 copies. Copy *i* starts at a 128 B-aligned offset, so two copies never share a cache line.
- **Writing.** When the extractor packs a stream's pose in frame *F*, it takes a free copy of that stream's region and writes the 7 float32s a joint into it. The copy is stamped *F*, and the PackedPose names it: skeleton id, the copy's address and the joint count.
- **When a copy is free:** when it isn't the stream's newest copy and a newer copy of the stream has frame ≤ the UI's acknowledged frame (the UI no longer reads it).
- **More copies when needed.** If no copy is free (more snapshots in flight than copies), the region grows by one copy: a new block holds the old copies' contents' successors, and the old block is kept until it is free. That is the resize path, which also handles a stream whose skeleton or joint count changes (a new region).
- **Freeing.** A region whose stream is gone (agent destroyed) is freed once the UI has acknowledged the frame that dropped it.

### PackedPose

- It keeps its interface: a read-only `Map<String, JointValue>`, plus `data`, a Float32List of 7 floats a joint.
- Instead of an owned list it carries the copy's **address and length** (plain ints, so it crosses a SendPort as ints). `data` is a view, `Pointer.fromAddress(address).asTypedList(length)`, cached per isolate in an Expando keyed by the PackedPose (an Expando isn't sent).
- The owned-list constructor stays (tests, and the fallback below).

### Acknowledgement (UI → sim)

- **A new input op, `ReleaseOp(frame)`.** The UI posts it after it has applied snapshot *frame* and its binding has consumed the poses. The sim applies ops before its next tick, as for every op. So the release reaches the sim with the next frame request, in order, through the existing message.
- **In isolate mode** the session posts it after the frame's binding apply.
- **Inline** (one isolate): the same op, posted after the apply, applied before the next tick. The slots are the same in both modes.
- **route_bench `--mirror`** posts it after the view's apply.

### Inline mode packs too

Captures run inline. For the same code path in both modes, the extractor packs poses inline as well, into the same store. The values are the engine's float32 bits either way. Captures must stay byte-identical against today's inline captures.

### Debug: poisoning

`MCSM_POSE_POISON=1` fills a copy with NaN when it becomes free. A read of a released copy then shows in captures, fingerprints and `--mirror` (the mirror compares the replica's poses bit for bit every frame).

### Ordering and memory model

- The sim's writes to a copy happen before the SendPort send of the snapshot that names it. The UI's reads happen after the receive. Dart's message passing is the happens-before edge.
- The UI's last read of a copy happens before it posts the release, which is applied on the sim before it reuses the copy.
- So there are no atomics, and no two threads touch a copy at once.

## Checks

- Unit tests:
  - copy reuse only after the release;
  - growth when no copy is free;
  - a region freed after its stream is gone and released;
  - poison fills released copies.
- route_bench `--fingerprint` on 4 routes (the game is untouched).
- route_bench `--mirror=1` with poisoning: no difference on every route.
- Player captures (D1 10.53/40, Ep102 recap 24/31/45/180), inline and isolate, byte-identical to today's.
- Measured through measure.sh, before and after, in the scene bench rows (TownFairHall, TownFair, PreviouslyOn):
  - the player's sim IPC;
  - garbage per frame (headless `--verbose_gc` and the player's GC stats);
  - p95/p99 frame times.

## Files

- **perfsim:**
  - `mcsm_game` `sim/pose_store.dart` (new);
  - `sim/packed_pose.dart` (PackedPose's storage, PosePacker into the store);
  - `sim/extractor.dart` (pack inline too; apply releases);
  - `sim/frame.dart` (ReleaseOp);
  - `extractor.dart`'s `applyInput`;
  - route_bench.
- **perf's, told in advance:**
  - `apps/mcsm_player/lib/src/app/session.dart`: post `ReleaseOp(view.frame)` after the frame's binding apply (one call, both modes).
  - Unchanged: `scene_binding.dart` (`_applyPacked` reads `pose.data` as now) and `PoseBinder`.
