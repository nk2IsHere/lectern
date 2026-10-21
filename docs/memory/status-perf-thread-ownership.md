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

## Separate heap for the sim

- **The VM flag is gone.** Dart 3.13's VM rejects `--no-enable-isolate-groups` / `--enable-isolate-groups` ("Unrecognized flags: enable_isolate_groups"). The entry in Flutter's dart-flag allowlist is dead. Every `Isolate.spawn` shares the group's heap; `Isolate.spawnUri` (a new group) isn't available in Flutter AOT.
- **Without an engine change: a second, headless FlutterEngine** in the runner, with entrypoint `simMain`:
  - Its root isolate is its own isolate group, so it has its own heap and GC. It runs on its own engine UI thread, a dedicated OS thread (QoS or affinity set once).
  - The app's AOT code is shared read-only. Ports are VM-wide, so the UI finds the sim's SendPort through `IsolateNameServer`.
  - Cost: cross-group messages may carry only null/bool/num/String/List/Map/typed data/SendPort/TransferableTypedData. The FrameSnapshot, DrawFrame and the input and debug ops then need a flat encoding: the sim writes a buffer and gives it away (TransferableTypedData moves without a copy). That fits the frame-boundary handover rule. Today's in-group send already copies, so the copy cost moves rather than appears.
  - Worker isolates (mcsm_jobs) spawned by the sim stay in its group: Isolate.exit is still zero-copy into the sim's heap.
  - Runner work on macOS, Linux and Windows.
- **With an engine change (mcsm6 candidate):** a native call that spawns an isolate into a new group from the app's own snapshot (Dart_CreateIsolateGroup with the engine's isolate snapshot). The message restrictions are the same as above, so the flat encoding is needed either way. Of the two, the second engine needs no engine work.

## Ownership audit (sim/runtime side)

| Shared structure | Writer → reader | Per frame | State |
|---|---|---|---|
| Isolate group heap: new space, old space, remembered sets, the GC's marking | both isolates | yes | the main crossing; only a separate group removes it |
| FrameSnapshot / DrawFrame (`--sim=isolate`) | sim → UI, SendPort copy | yes | copied today (in-group fast copy); the target is a flat buffer written by the sim and moved |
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
- A Dart isolate isn't bound to one OS thread (pool threads, which other isolates reuse), so affinity has to be set at each sim message and restored after. A second engine gives the sim its own thread.

## Next

1. Audio atomics on separate cache lines.
2. mcsm_jobs workers at utility QoS on macOS (lower priority elsewhere), measured against preload coverage.
3. The flat snapshot encoding plus a second engine for the sim (a proposal, to be agreed with perf: it touches the player's boundary and runners).
4. Affinity for the sim on Linux/Windows.
