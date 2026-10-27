# perf4: the Dart side (sim isolate, UI per-item work, recap switches)

Date: 2026-10-27. Branch `fix-perf4`. Approved by the user as one more performance round after mcsm7/perf3/mcsm8 made draws cheap ([goal-60fps](../../memory/goal-60fps.md), [feedback-perf-focus](../../memory/feedback-perf-focus.md)).

## What the measurements say (before)

perf3's closing bench, slow frames (gap > 16.7 ms) against all frames:

- **Sim-bound scenes** (TownFairHall(+Redux), the lab, the portal rooms, SorenCourtyard 104): the sim's tick is 6–7.5 ms p50 and ~10 ms in its slow frames. In those frames every phase grows by the same ratio and the tick's IPC drops (2.6 → 2.2) at the same clock: the work is the same, it runs slower. On top of the tick, the sim's frame does the extraction (~1 ms) and the audio bridge (0.7–1.6 ms) before it answers, and the UI asks for the next frame only after its particles step.
- **The isolate group allocates ~700 MB/s** in TownFairHall (release, `--verbose_gc`: a 64 MB scavenge every ~85 ms, ~1.2 ms each, stopping both isolates). Headless, the sim alone allocates 3.8 MB a frame. perfsim (2026-10-21) measured what another allocating isolate in the group costs the sim: +12 % p50, ×2 p95. The allocation stream also streams fresh cache lines through the shared L2, which is what lowers the sim's IPC.
- **UI-bound scenes** (TownFair, WildernessTile, the Ellie scenes): loop ~6–7 ms p50, 11–13.6 ms in slow frames: binding, look, the passes' per-item work.
- **Recaps**: p99 23–37 ms at scene switches.

## Design

Structural causes only; no behaviour change (frames, events, audio byte-identical; route fingerprints identical; the game's maths on mcsm_math).

1. **The sim's critical path.** In isolate mode the sim answers a frame as soon as its snapshot and draw answers exist; the audio bridge runs after the answer is sent (it writes only its own channels, the audio commands and the footsteps it consumes; nothing in the answer reads them). The UI asks for the next frame as soon as its hosts synced, before its particles step (they post nothing to the game). Captures run inline and are unchanged.
2. **Allocation per frame, both isolates.** Find the per-frame allocation sites with ground-truth tools (headless AOT `--verbose_gc` bytes per frame; AOT disassembly of the hot functions from the profile gen_snapshot with IL comments; heap-delta census and full allocation traces from a profile build compiled without inline allocation), and remove them where they are per binding, per joint, per agent or per item: boxed doubles from nullable coalescing, closures and contexts, map/iterable walks, objects rebuilt each frame for values that didn't change (the extractor's anchors), per-joint matrices in the binding.
3. **Per-frame recomputation of event-driven state** (sim and UI): cache what only changes on events, keyed by the versions the code already keeps.
4. **Recap switches**: find what still blocks the switch frame and move it off the frame or pace it, as the scene-load-off-the-frame work did.
5. **GC policy (found while measuring).** The engine notifies the VM of idle time after every frame; the VM's idle policy starts a concurrent mark of all of old space once it grew by two pages since the last collection (vm/heap/pages.cc). With ~580–770 MB of old space that was a full mark every ~0.6 s plus several idle scavenges a second, the marker threads streaming the heap through the caches the sim runs in, and a stop-the-world finalize per mark. The player holds the latency performance mode (the engine then skips the idle notification) and switches to balanced and back once a frame, which runs the VM's own threshold check: collections at the VM's normal growth policy, none started by idle time (`--gc=paced|vm`). Revised in the second batch: each frame runs balanced and only the time between frames is latency (held throughout, a recap's marks fell behind); GPU memory the VM doesn't count (textures freed at finalization) gets a relief: when flutter_gpu's tracked bytes grow by 256 MB, frames let the idle notification through for a while; and the shadow atlases of recent layouts are reused instead of made again.
6. **Live heap (found while measuring).** Each isolate decoded every agent entry of the episode manifest at load (~180 MB of objects across both in a recap) though a session reads only the scenes it opens: entries stay bytes until read, scenes' transient filters run when the scene's agents are first read, and ScenePreload / scene hosts decode their scenes' entries on workers ahead.

## Checks

- Headless: route_bench fingerprints identical on TownFairHall, the lab, the portal room, SorenCourtyard 104, the Ep102 recap, TownFair, EllieWitherstorm; `--mirror=1` with pose poisoning.
- Player: the capture sets perf3/engine7 used (D1, recap, TF, WC, lab, valley, chasm, portal, Ellie, TFH, NTO) byte-identical; isolate-mode real-time route replays with identical event logs.
- One closing measurement (measure.sh, interleaved main vs branch per scene) on the heavy scenes plus light controls, written to status-perf.md "perf4".
