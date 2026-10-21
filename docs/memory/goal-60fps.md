---
name: goal-60fps
description: Hard performance target — at least 60 fps on the user's machine (M2 Pro, 16 GB) in every scene, not an average
type: project
---

User, 2026-10-20: "performance target is at least 60fps on my machine. its a hard target. and every scene should show it."

**Why:** the game had felt laggy through many play-tests (run 20261020-002116: 27–48 fps with 100 ms spikes in Ep102), and earlier perf work stopped at averages over chosen stretches.

**How to apply:** a change counts as done for performance only when every scene of every sliced episode holds frame time ≤ 16.7 ms (p99 and max, not p50) on the user's M2 Pro, measured on a quiet machine with the per-scene benchmark (the `perf` agent builds it; see [[status-perf]]). Check new work against it, and say plainly when a scene is still below 60 and what blocks it.

**Memory (user, 2026-10-20):** the player reached 11.24 GB ("started eating ram very hard"), and the 16 GB machine swapped (16.2 of 17.4 GB swap used). Memory must stay bounded through a whole episode, with no growth per scene change, and well below the point where the machine swaps while an IDE also runs. The per-scene benchmark reports peak and steady memory too.

**Yardstick (user, 2026-10-20):** "this game is from 2015 and at that time wasn't demanding at all. and we are having a lot of troubles running it on a fairly powerful hardware." Machine load from agents is no excuse: the original ran comfortably on 2015 PCs (D3D9, a 32-bit process), so a cost far above what that engine needed is waste to fix at the root, even if it means reworking a subsystem.

**Dart level (user, 2026-10-20):** "take a look at dart and its outputs - aot is great and all, but obviously we will need work on tweaking it, work on allocations and so on." Performance work reads what the AOT compiler produces for hot paths (gen_snapshot's flow graphs, disassembly, inlining traces), removes boxing, dynamic dispatch and per-frame allocation, and reports bytes allocated per frame and GC time. Nothing counts as "already optimized" without that: the chore engine was 76 % of a TownFairHall sim tick after earlier passes.

**Data layout and SIMD (user, 2026-10-20):** "look after basic allocation and compute profiling into cache coherence, avx optimizations and so on - things achievable with proper approach for entity and components handling, if our structure allows it." Where measured to pay, hot systems (agents and properties, chore channels, poses, look constants) move to data-oriented layouts: struct-of-arrays in typed lists indexed by dense ids, linear iteration, hot and cold data split. SIMD is NEON on the M2 Pro and SSE/AVX on x86, through Dart's Float32x4 or Rust kernels. It must stay bit-identical to the scalar reference ([[decision-portable-float]]: no FMA, the same operation order). Large restructurings start from a written assessment.

**Resolution is not the fix (user, 2026-10-20):** asked whether to render 3D below native Retina resolution: "really? on a macbook that can run cyberpunk?" 3D stays at native resolution. Being GPU-limited there is our waste to find per pass and cut, not a setting to trade away. `--render-scale` is a debug tool only. Also: no time estimates in plans or reports ("do not count time"); say what's done and what's next.

**Engine patch (user, 2026-10-21):** approved, but only once the current perf agents finish ("maybe something else will surface"). It is a patched Flutter engine plus a new GitHub release, `mcsm6`. Planned contents: mixed colour-attachment formats per render pass (an 8-bit occlusion buffer beside a float linear depth, as the exe has them), and a larger Dart new generation allowed in release builds (fewer scavenges, and scavenges stop the whole isolate group). Collect anything else that surfaces into the same release.

**Threads never share cache (user, 2026-10-21):** after perfsim measured the player's sim at about half the IPC of headless (the same instructions, full P-core clock, no waiting: cache and memory contention with the UI and raster threads and the isolate group's stop-the-world scavenges), the user said: "we will need to find a way to never cross cache boundaries on different threads." Each thread's hot data is owned and touched by that thread only: no shared writable memory, no false sharing (cache-line alignment, 128 B on Apple Silicon and 64 B on x86, where memory is shared at all), handovers only at frame boundaries through buffers one side writes and then gives away, and separate heaps per thread where possible (the sim in its own isolate group). The measure of success is the player's sim reaching headless IPC.

**Rejected (user, 2026-10-21):** running the sim in a second headless FlutterEngine to give it its own isolate group and heap ("this design with 2 processes. i disapprove."). Separation has to come within one engine: single-owner data, frame-boundary handovers, less allocation, QoS and affinity, false-sharing fixes, and engine patches the user approves.
