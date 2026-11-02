# perf4: the Dart side (sim isolate, UI per-item work, recaps)

Status: decided and built 2026-10-27 (two batches); landed.

## Decision

After mcsm7, perf3 and mcsm8 made draws cheap, the remaining slow frames were sim-bound (TownFairHall, the lab, the portal rooms, SorenCourtyard 104), UI per-item work (TownFair, WildernessTile, the Ellie scenes) or recap scene switches.
The sim isolate's IPC fell in its slow frames with the same work, because the isolate group allocated ~700 MB/s and streamed fresh cache lines through the shared L2.
Decided 2026-10-27: one more round on structural causes only, with no behaviour change (frames, events and audio byte-identical; route fingerprints identical; the game's maths on mcsm_math).

## Current design

- **The sim's critical path (isolate mode):** the sim answers a frame as soon as the snapshot and draw answers exist and runs the audio bridge after; the UI asks for the next frame before its particles step.
  Captures run inline and are unchanged.
- **Allocation:** sim allocation 3.80 → 2.25 MB a frame headless in TownFairHall (no boxed doubles from `?.`/`??`, no capturing closures per item, `forEach` over `.entries`, the extractor's anchors compared in place, the bridge's indexed walk).
  Ground truth is headless AOT `--verbose_gc` bytes; AOT allocation sampling sees only a fraction.
- **Binding:** shared-skeleton copies skip joints they would overwrite; placements are written in place (flutter_scene P40).
- **Event-driven state cached:** trigger boxes built once per placement; the world's attachment scan reads only new views, and a new leaf property set no longer forces a rescan of every agent's Location Info (`PropertyStore.sharedStructClock`); the extractor sends new property agents incrementally.
- **Lazy manifest:** agent entries stay bytes until read; ScenePreload decodes a scene's entries on a worker ahead (headless recap RSS 268 → 186 MB).
- **Loads:** each GLB a scene's look reads is read once.
- **GC pacing** (`apps/mcsm_player/lib/src/app/gc_pacing.dart`; `--gc=paced` default, `--gc=vm` the VM's own policy): the engine's idle notification after every frame made the VM start a full concurrent mark of old space about every 0.6 s; now each frame runs in balanced mode (the VM's own thresholds) and the time between frames in latency mode, which skips the idle notification.
- **GPU memory under pacing:** Flutter GPU memory is freed only at finalization and the VM doesn't count it; when flutter_gpu's tracked bytes (G8 `GpuMemory.totalBytes`) grow by 256 MB, frames let the idle notification through for a while, and the shadow atlases of the last two layouts are reused.

Results (summary, Mac, sim-bound scenes and recaps): frames over 16.7 ms −3 to −26 points, sim tick −11 to −47 %.

Left after perf4:
- Sim-bound scenes on a loaded machine; next structural item there is the Lua stack boxing every number (a VM change).
- UI per-item work spread thin (placement in SceneBinding, per-agent version polls).
- Recaps are load-bound: GC from loads and ~5 MB a frame of snapshot and replica in isolate mode.

Checks used: route_bench fingerprints on 9 routes, `--mirror=1` with pose poisoning, the 11 player capture sets byte-identical, isolate-mode event logs identical.

## Links

- docs/areas/perf.md (measurements, GC, the 60 fps rules)
- docs/areas/runtime.md (the sim isolate)
- [perf3](2026-10-27-perf3-gbuffer-instancing-design.md), [zero-copy poses](2026-10-21-zero-copy-poses-design.md)
