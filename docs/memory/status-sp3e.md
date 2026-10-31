---
name: status-sp3e
description: SP3e + 3e2 (look) done — mcsm_look (pure-Dart BufferLights/SH/groups/probes/composer/specular/shadow rules) + mcsm_look_scene (TtMesh .fmat, LookBinding, TtShadows per-caster maps) render D1 in S1's traced D3D9 shading; glow/outline/normal maps are rulings or open
type: project
---

As of 2026-10-11 on branch `sp3-runtime`:
- **`packages/mcsm_look`** (pure Dart): GameApp.exe's per-object constants — light agents, 4-slot selection with fade and hysteresis, SH folding, light groups, LightEnv probes (`ProbeSet`, slice `probes/`), material classification (the light composer is S1's own Lua in mcsm_game since 2026-10-16: the Dart copy had its clamp test inverted and overwrote the game's rig; visual.md "Light composer"), `packLighting`/`materialParams`, `LookFrame`, Telltale-frame transforms.
- **`packages/mcsm_look_scene`** (Flutter): `tt_mesh.fmat` / `tt_mesh_blend.fmat` (built by flutter_scene's hook, loaded with `package: 'mcsm_look_scene'`), `LookBinding` (swap before mount, per-frame update, changed-only writes).
- **`apps/mcsm_player`:** `--look=telltale|pbr` (default telltale); the game's RenderDelay holds presentation; GPU tests are integration tests (`flutter test integration_test/… -d macos` on the image).
- **Slice:** converter tag `3e` (probes, texture header fields); the treehouse probe is the Ep101-mounted one (T 39,127 / P 6,288).
- **Plan 3e2 (shadows, specular):** banded specular; per-caster 1024² ortho shadow maps (exe caster bounds from palette spheres, the caster alone in its map (corrected 2026-10-16; was every caster in every map), [1,1023) viewport + 1-texel shift) via flutter_scene's internal `ShadowEncoder`, rendered between `Scene.update` and `Scene.render`; forward receivers (bilinear PCF, MAX over casters). Slice converter tag `3e2-r1` (random_lookup, mesh bounds).
- **3e2 final fixes:** maps drawn by an inset [1,1023) viewport + scissor; casters stop at attached agents; Render Axis × Global Scale applied in the main pass (`SceneBinding.applyRenderScales`) and the fit; degenerate casters skipped with a warning. Synthetic end-to-end test `integration_test/look_shadow_pass_test.dart`.
- **Reports:** `docs/reports/2026-10-11-sp3e-look.md`, `docs/reports/2026-10-11-sp3e2-shadows-specular.md`.

**Why:** 3f integrates look and audio for footage acceptance (real-time audio underruns on UI hitches, glow composite, footage frames).

**How to apply:**
- Look maths in the Telltale frame (F = diag(1,1,−1)); quaternions in the exe convention (vector_math's `Quaternion.rotated` is the inverse).
- flutter_tester can't load flutter_scene's engine shader bundle: GPU tests run in the app.
- `tools/toolchain/sync.sh` protects `flutter_scene_generated/**`; if a hook-built material is missing, `flutter clean` the image's app mirror.
- Real-time audio underruns on UI hitches are open for 3f.
- **All shadow lights (2026-10-31, fx3):** every type-3 and type-9 ("Directional scene shadows", cascades holding every caster) light draws into the one occlusion buffer, up to 12 (visual.md "Type 9"); before, only the first type-3 light drew (no endermite shadows in Ep106, none of the cascade lights in ~40 scenes).
- **Shader includes:** the mcsm_look_scene hook doesn't track `#include`d `.glsl` files (the patched engine's impellerc writes no depfile), and `flutter build` can report success after a failed shader hook: after editing only a `.glsl`, delete the app mirror's `.dart_tool/hooks_runner/mcsm_look_scene`, `.dart_tool/hooks_runner/shared/mcsm_look_scene` and `.dart_tool/flutter_build/*/build_hooks.stamp`, and grep the build log for "Unhandled exception".

Related: [[status-sp3d]], [[decision-sp3-runtime]].
