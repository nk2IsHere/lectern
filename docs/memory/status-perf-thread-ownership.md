---
name: status-perf-thread-ownership
description: The sim/runtime side of "threads never share cache" (2026-10-21) — measured why the player's sim runs at ~half headless IPC (hardware cache/memory traffic from the other threads, plus the isolate group's GC for the tails), what a separate heap would take (no VM flag left; a second engine), the ownership audit of everything the sim shares, and what thread placement can do per OS
type: project
---

Started 2026-10-21 by perfsim, after the user's direction in [goal-60fps](goal-60fps.md) ("never cross cache boundaries on different threads"). The measure is the player's sim IPC against headless.

## What the sim's slowdown is (measured)

- **Counters:** `--profile` records per sim tick `sim.tickCpu` (thread CPU, `clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)`), `sim.tickGHz` and `sim.tickIPC` (`thread_selfcounts`), and `sim.qosLow` (macOS; apps/mcsm_player `sim/sim_host.dart`). Headless: the same counters in a scratch route_bench build.
- **TownFairHall bench route, M2 Pro:**
  - Headless: 3.67 ms at 3.40 GHz, IPC 3.94.
  - Player sim isolate: 7.03 ms wall, 6.96 ms CPU, 3.26 GHz (p10–p90 3.23–3.33), IPC 2.29.
  - PreviouslyOn: IPC 2.03.
  - QoS stays user-interactive on every frame.
  - So: the same instructions on a P-core at full clock, without waiting, at about half the IPC. For scale, E-cores (taskpolicy -b) are 5× slower at 1.3 GHz.
- **Recap switch ticks:** 85–120 ms wall for 78–106 ms of CPU (headless Linux AOT 40–48 ms). Mostly the same reduced IPC; a few waits (one 58 ms tick had 9 ms of CPU).
- **Isolate-group GC vs other traffic** (M2 Pro, TownFairHall route_bench, a churn loop allocating ~200 × 20,000 short-lived lists a second, interleaved twice):
  - None: 4.01–4.11 ms p50, IPC 3.55–3.63.
  - Churn in another process: 4.10–4.13 ms, IPC 3.56–3.58. No effect.
  - Churn in the same isolate group: p50 4.54–4.67 (+12 %), p90 8.7–9.7 (vs 4.9–5.3), p95 10.9–12.6 (vs 5.3–5.8), IPC 3.34–3.35.
  - So sharing the heap costs the tails mostly (stop-the-group scavenges, marking work, store-buffer and card scans). The player's UI side runs ~26 group scavenges a second (perf's profiles: 29–34 ms/s of CollectNewGeneration).
- **Hardware traffic** (Ryzen 5800X, the sim pinned to core 2, a stressor of random read-modify-write over N MB on other cores; TownFairHall game.total p50; 4.30 ms alone):

  | Stressor | game.total p50 |
  |---|---|
  | SMT sibling (core 10), 1 MB | 10.23 ms (2.4×) |
  | SMT sibling, 64 MB | 8.99 ms |
  | Another core, 1 MB | 4.80 ms (+12 %) |
  | Another core, 64 MB | 5.98 ms (+39 %) |
  | Five other cores, 64 MB each | 11.91 ms (2.8×) |
  | Five other cores, 2 MB each | 5.29 ms (+23 %) |

  The sim's working set lives in the last-level cache, so other threads streaming large data evict it.

## Separate heaps: rejected (user, 2026-10-21)

- A second headless engine for the sim (its own isolate group) was specced. The user rejected it: "its not a solution to the problem! we are literally making 2 ipcs communicating - it will kill any further attempts at realtime sync". No separate isolate groups or heaps in any form, and no new serialization boundaries.
- The goal is met within shared memory: one address space; every per-frame structure with exactly one writer; handovers by an ownership swap at the frame boundary (zero-copy); cache-line separation where two threads must touch neighbouring data. See "Zero-copy handover" below.
- Facts kept from that work:
  - Dart 3.13's VM has no `--[no-]enable-isolate-groups` any more.
  - The group GC costs the sim's tails (above).
  - TownFairHall's snapshot is ~192 KB a frame as flat bytes. ~165 KB of it is poses: 5,890 joints × 7 float32.
  - The game mutates container property values in place (`ContainerInsertElement` and friends act on the PropValue's own list, as the exe does) without a store write. A replica that got a copy (`--sim=isolate`) keeps the old contents until the key is written again. Seen on `group_genericcharacters`' runtime props in TownFairHall. Nothing the player reads so far, captures identical.

## Zero-copy handover: assessment (for the user's decision; no code)

**What crosses today (`--sim=isolate`):**
- Each frame, the sim builds a FrameSnapshot (changed agent states with packed poses, the property delta, world delta, scenes, log tail) and a DrawFrame. A SendPort copies them into the UI isolate's part of the shared heap.
- Measured on TownFairHall, M2 Pro, headless model: extraction 0.55–0.65 ms on the sim (finding the changes, packing the poses); the in-group copy at send 0.09 ms p50; the receive ~0; GameView.apply 0.10 ms. The copy is ~400 KB of objects a frame, about 20 MB/s of garbage against the UI's ~650 MB/s.
- The bulk is the poses: ~165 KB of ~192 KB (5,890 joints × 7 float32).

**The design within one process:**
- **A ring of 3 native slots** (malloc'd, 128 B-aligned) per frame-sized stream: poses, world transforms and anchors, then the scalar parts. Dart reads and writes them through `Pointer.asTypedList` views: no copy and no GC.
- **The sim owns the slot it is writing.** The chore engine's final poses go straight into it (today: engine pose → PackedPose Float32List → copy). The extractor writes the rest.
- **At the frame boundary the sim gives the slot to the UI.** The existing per-frame message shrinks to slot numbers plus the small object parts: the property delta, the scene list, log lines. Message passing gives the happens-before ordering, so no atomics are needed in Dart. The UI's next request carries the slot it released.
- **Three slots:** one being written, one being read, one in flight.
- **The replica reads the slot in place.** GameView's states map PackedPose views over the slot; the binding reads joint values from it. The slot is held until the UI releases it, after its paint.
- **Cache lines:** each slot's header (frame number, lengths) sits on its own line. The two sides never write the same slot at the same time.
- **Moving the object parts too** (the property delta, the scene list) would need flat layouts for JSON-shaped values. That is serialization again, so they stay messages: they are small.

**Determinism:** the same float32 bits move as today (the packed poses are already float32). Captures run inline (one isolate), where the same slots work without a hand-off. Byte-identical across inline and isolate is checked as now (captures, events, audio). route_bench `--mirror` checks the replica against the game each frame.

**Expected gain** (measured costs above): small in CPU, ~0.1 ms of copy a frame and part of the 0.55–0.65 ms extraction. 20 MB/s less garbage, so slightly fewer group scavenges. The cross-core reads stay: the UI still reads ~165 KB the sim wrote, once, after the hand-off. The main contention sources are elsewhere: the UI side's ~650 MB/s of allocation (the group's scavenges), the UI and raster threads' working sets, and the sim's own ~3 MB a frame of allocation (~180 MB/s).

**Risk:** lifetimes. A view read after its slot was reused shows the wrong frame, so release has to be explicit: the UI's "done with slot n" travels with its next request, and a debug mode poisons released slots, as the chore engine's arena does. A native slot is fixed-size, so a scene with more joints than a slot holds needs a resize protocol. The packed-pose reader in the binding (perf's code) changes from an owned Float32List to a borrowed view.

**Recommendation:** worth doing for the rule (one writer, ownership swap, no per-frame copy), but it isn't the big IPC lever. The bigger ones are fewer allocations on both sides (fewer stop-the-group scavenges) and keeping other threads' traffic off the sim's cache (QoS on macOS, affinity on Linux and Windows).

## Ownership audit (sim/runtime side)

| Shared structure | Writer → reader | Per frame | State |
|---|---|---|---|
| Isolate group heap: new space, old space, remembered sets, the GC's marking | both isolates | yes | the main crossing; only a separate group removes it |
| FrameSnapshot / DrawFrame (`--sim=isolate`) | sim → UI, SendPort copy | yes | deep-copied each frame (~192 KB as flat bytes in TownFairHall); the target is shared buffers handed over by ownership swap (below) |
| Packed poses (Float32List per changed agent) | sim → UI, inside the snapshot | yes | copied with it |
| Input/touch/log ops | UI → sim, SendPort | yes | small |
| Job results (chores, clips, prop records) | worker → sim, Isolate.exit | at loads | zero-copy into the shared heap; the workers run at the default QoS on the same cores |
| Audio commands | sim → render thread, crossbeam ArrayQueue (head and tail CachePadded) | yes | single producer and single consumer per ring |
| Audio `Shared` atomics (gen, position, consumed, paused, muted) | render thread writes position/consumed, the Dart side reads; Dart writes gen/paused/muted | ~100–200 writes a second | adjacent in one struct: false sharing between writer sides; each needs its own cache line |
| Source `View` atomics (taps, clock) | render thread → poster/service | per callback | adjacent per source |
| Decoded-audio cache | service/decode threads → render thread | at loads | basedrop handover |

## Thread placement

- **macOS:** no core pinning (affinity tags don't work on Apple Silicon); QoS only. User-interactive keeps the sim on P-cores (checked), but it shares the P-cluster's L2 with the UI and raster threads. What can move: background work to utility QoS, which places it on the E-cluster and its L2. Candidates: the mcsm_jobs workers (default QoS today, six at once at a scene switch), flutter_scene's mip-chain workers, the audio decode threads (already utility).
- **Linux/Windows:** affinity works. The SMT sibling is the worst neighbour (2.4×). Pin the sim to a physical core whose sibling stays free, and keep the UI and raster threads on other cores. The L3 is shared on a single-CCD Ryzen, so large streams elsewhere still cost +40 % or more.
- A Dart isolate isn't bound to one OS thread (pool threads, which other isolates reuse), so affinity has to be set at each sim message and restored after.

## Zero-copy poses (2026-10-21, approved by the user: "we can try")

- Spec: `docs/superpowers/specs/2026-10-21-zero-copy-poses-design.md`. As built, the design is refined from the spec's "copies per stream" to blocks per packed pose with slot reference counts. That's safe however states and world poses share or replace pose maps.
- `mcsm_game` `sim/pose_store.dart`:
  - A PoseStore of malloc'd, 128 B-aligned blocks (package:ffi), pooled by size.
  - The extractor writes each packed pose into a block. `PackedPose.at(skeleton, address, floats)` crosses the boundary as ints, and `data` is a `Pointer.asTypedList` view made where it's read.
  - The extractor `hold`s each replica slot's block: `s:`/`a:` per state's pose and absolute pose, `w:`/`wa:` per world pose. A dropped state or world pose drops its slot.
  - GameView.apply posts `ReleaseOp(frame)` through its onInput. In isolate mode the op travels with the next request; inline it applies at once. Blocks dropped at or before that frame come back.
  - `MCSM_POSE_POISON=1` fills returned blocks with NaN. `MCSM_POSE_STORE=off` packs into owned lists, as before.
  - Inline mode now packs too, into the same store.
  - No session.dart change: the release comes from GameView.
- Checked so far:
  - Unit tests (`test/pose_store_test.dart`).
  - sim_mirror_data_test with poisoning.
  - route_bench `--mirror=1` with poisoning: no difference on TownFairHall 0–34 s and the treehouse seed 0–60 s. Blocks stable: TownFairHall 244 (122 free) at 10 s and at 34 s.
  - Fingerprints identical on 4 routes.
  - Captures and the before/after bench at the end of the session: see the final report.

## Done and next

- Done 2026-10-21:
  - The mixer's cross-thread atomics are on separate cache lines (393415e4).
  - mcsm_jobs' preload and background jobs run at utility QoS on macOS (d41a5b44). Player sim IPC: TownFairHall 2.28–2.31 → 2.32–2.41; recap 2.06–2.10 → 2.13–2.18.
- Done since: a container value changed in place now queues its keys for the replica (de067572).
- Next:
  - **Linux affinity (written, not measured; a WIP commit).** mcsm_jobs `thread_affinity.dart`:
    - `linuxCpuPlan`: the last physical core for the sim, its SMT sibling unused, the rest for everything else; `MCSM_SIM_CPU=<n>|off`.
    - `setThreadCpus` and `setProcessThreadsCpus` through `/proc/self/task`.
    - `JobPool.workerCpus`.
    - The sim isolate (`isolate_sim.dart`) pins itself per request and restores after.
    - Also in the WIP: thread CPU time on Linux.
    - To measure: the Linux player in the workstation container (`agents/perfsim/runplayer.sh`, `buildplayer.sh`), with `MCSM_SIM_CPU=off` against on. Windows isn't done (SetThreadAffinityMask).
  - **Zero-copy, still to do:**
    - The measured before/after (sim IPC, garbage per frame, p95/p99): agents/perfsim benchZ-c16-* against benchZ-c17-*.
    - Writing the engine's final poses straight into the blocks (today the extractor copies them in once).
  - **The sim's allocation and working set** (~3 MB a frame headless): the chore gather, the props MixEntry lists, Lua.
  - Windows affinity.
