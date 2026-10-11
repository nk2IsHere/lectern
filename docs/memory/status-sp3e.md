---
name: status-sp3e
description: SP3e (look) is done — mcsm_look (pure-Dart BufferLights/SH/groups/probes/composer) + mcsm_look_scene (TtMesh .fmat, LookBinding) render D1 in S1's traced D3D9 shading; shadows/specular/glow/outlines are plan 3e2
type: project
---

As of 2026-10-11 on branch `sp3-runtime`:
- **`packages/mcsm_look`** (pure Dart): GameApp.exe's per-object constants — light agents, 4-slot selection with fade and hysteresis, SH folding, light groups, LightEnv probes (`ProbeSet`, slice `probes/`), the light composer, material classification, `packLighting`/`materialParams`, `LookFrame`, Telltale-frame transforms.
- **`packages/mcsm_look_scene`** (Flutter): `tt_mesh.fmat` / `tt_mesh_blend.fmat` (built by flutter_scene's hook, loaded with `package: 'mcsm_look_scene'`), `LookBinding` (swap before mount, per-frame update, changed-only writes).
- **`apps/mcsm_player`:** `--look=telltale|pbr` (default telltale); the composer's RenderDelay holds presentation; GPU tests are integration tests (`flutter test integration_test/… -d macos` on the image).
- **Slice:** converter tag `3e` (probes, texture header fields); the treehouse probe is the Ep101-mounted one (T 39,127 / P 6,288).
- **Report:** `docs/reports/2026-10-11-sp3e-look.md`.

**Why:** 3f integrates look and audio for footage acceptance; 3e2 adds shadows, specular, glow and outlines from `research/2026-10-10/sp3e2/REPORT-shadows-specular.md`.

**How to apply:**
- Look maths in the Telltale frame (F = diag(1,1,−1)); quaternions in the exe convention (vector_math's `Quaternion.rotated` is the inverse).
- flutter_tester can't load flutter_scene's engine shader bundle: GPU tests run in the app.
- `tools/toolchain/sync.sh` protects `flutter_scene_generated/**`; if a hook-built material is missing, `flutter clean` the image's app mirror.
- Real-time audio underruns on UI hitches are open for 3f.

Related: [[status-sp3d]], [[decision-sp3-runtime]].
