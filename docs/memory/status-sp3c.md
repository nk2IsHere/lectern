---
name: status-sp3c
description: SP3c (player v1) is done — mcsm_runtime (runtime API, camera director, D1 driver) + apps/mcsm_player (binding, capture/real-time) play the treehouse opening silently; event log matches the chore data; final review fixed (mesh visibility, additive clip movers, task kill, lens zoom)
type: project
---

As of 2026-10-10 on branch `sp3-runtime`:
- **Packages:**
  - `packages/mcsm_slice_scene` (Flutter): the shared slice loader, moved from `render_proof`.
  - `packages/mcsm_runtime` (pure Dart): `Runtime` over `mcsm_chore`. It holds the scheduler, `PropertyView`s, `ChoreHandle`s, idle slots, `CameraDirector` (CameraLens.lua lens FOV) and the event log.
  - `package:mcsm_runtime/d1.dart` is the D1 driver.
- **`apps/mcsm_player`** binds the output to flutter_scene: joints and mover mirrored by F = diag(1,1,−1), a mover anchor (with additive clip movers composed onto it), `Runtime: Visible`, `Mesh <stem> - Visible`, Mouth.lua mouths, camera.
- **Capture mode:**
  - `tools/toolchain/sync.sh` mirrors repo paths to the APFS image, where the app builds;
  - `apps/mcsm_player/tool/run.sh <timeout> --slice=… --capture=<dir> --at=…` writes frames and `events.jsonl` to the drive (`reports/3c/`).
- **D1 result:** the opening plays 50.4 s. The only engine problems are 12 named non-additive clip movers (unrouted by ruling).
  - Line 367345665 at 6.05 s, cut to `cam_olivia_OTS` at 8.28 s, choices at 13.48 s, a 7.0 s timer, then the default choice → `cs_treeHouse_5` → `_7`.
  - Reuben is hidden from the first frame (PROVEN bool before-first-key hold).
- **Report:** `docs/reports/2026-10-10-sp3c-player.md`.

**Why:** 3d (audio) and 3e (look) plug into this runtime and app. 3f checks it against footage.

**How to apply:**
- Drive everything through `Runtime`.
- Build and test the app only on the image (`apps/mcsm_player/tool/sync.sh`).
- **Open:** the FOV axis is unproven. The OTS facing was checked against the data: Jesse faces the armour stand he hits.
- **Deferred minors** are listed in the report; M8 (missing chore agents unlogged) is why Jesse's sword doesn't render.

Related: [[status-sp3b]], [[decision-sp3-runtime]].
