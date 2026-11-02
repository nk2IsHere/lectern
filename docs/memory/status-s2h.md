---
name: status-s2h
description: S2h Enlighten — phase 1 (research + design) done 2026-11-02 — .enl decoded (reader 30/30), the exe's per-frame runtime traced, oracle dumps of the solver's outputs (Outskirts zero, Rival Town lit, 5-frame bounce convergence), design spec with phases E1–E6
type: project
---

Agent s2h1 on `fix-s2h1`; roadmap row S2h ([decision-s2-roadmap](decision-s2-roadmap.md), Q1 reimplement). Spec: `docs/superpowers/specs/2026-11-02-s2h-enlighten-design.md`; facts: docs/formats/enlighten.md (format and "The runtime in Minecraft2.exe"); evidence `data/evidence/s2h1/`; tools `research/2026-11-02/s2h1/`.

**Done (phase 1):**
- **Format:** `.enl` = MSV6 `EnlightenData` → systems and probe sets → Enlighten 3.05 object blobs (struct image + 16-byte-aligned data blocks with stale pointers). `enl_reader.py` walks all 30 files with 0 failures: 91 systems, 20 probe sets, 2.74 M input points, 157 k clusters, 812 k probes.
- **Runtime traced:** the main thread's update 0x1401e3280 gathers lights; then input lighting, solve and probe jobs run on job threads. The output is a 2-slice RGBA8 RGBM×8 texture (irradiance + directional) that meshes sample through `MeshSceneEnlightenData` (system Symbol + UV transform).
- **Oracle:** S2 harness + gdb through 64-bit winedbg. Breakpoints go on the main thread only; worker-thread ones break gdb's step-over.
  - Only Moveable lights with Enlighten Intensity > 0 feed Enlighten.
  - beaconTownOutskirts and caveWondersTunnels give all-zero output at the moments checked.
  - adv_rivalTown is lit (its sun), and `RenderEnlighten(false)` visibly removes the bounce there.
  - After a Lua property change, the bounce converges in about 5 frames.

**Next:** E1 (slice + Rust loader) → E2 input lighting → E3 solver (XL) → E4 probes → E5 runtime → E6 look (with S2d). Acceptance moves from Outskirts (zero) to Rival Town and the moving-light scenes; stage tests against the gdb dumps within tolerance, plain float maths (no SSE-approximation emulation, [[feedback-middleware-math]]).

**How to apply:** start E1 from the spec. Get the files with `dart run tools/mcsm/bin/mcsm.dart extract s2 --glob='*.enl' --out=<dir>` (about 5 s; the extracted copies were deleted) and run `python3 -I research/2026-11-02/s2h1/enl_reader.py <dir>`. Reuse `oracle/hold.sh` (hold the S2 slot), `s2gdb.sh` and `gdb/seq.gdb` for new dumps. Never put gdb breakpoints on worker threads.
