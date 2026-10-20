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
