# Plan: perf3 (spec 2026-10-27-perf3-gbuffer-instancing-design.md)

Each step ends with the 11 capture sets byte-identical against a main build on the same engine, then a commit.

1. Draw census tool (flutter_scene P35, player `MCSM_DRAW_CENSUS`). Done before the spec.
2. Joint pool (flutter_scene P36): `JointPool` in skin.dart, `FrameInfo.joint_base` in the skinned body and SkinnedGeometry.bind, upload before each submission (direct write / row blit), `--joint-pool=on|off`. Unit test for claims, growth and the bytes.
3. Shadow maps across tiles: `tt_skinned_tiled.vert` (mcsm_look_scene bundle; body defines in flutter_scene's skinned body), TtShadows groups the casters' items by draw key, chunks of ≤16 tiles with `mcsmSetViewports`, per-instance (joint base, viewport), tile matrices uniform array; fallback per tile; warm-up builds the instanced pipelines. `--instancing=on|off`.
4. G-buffer pass: `tt_skinned_instanced.vert`; skinned groups in the merged and the separate occlusion pass; static groups through ShadowEncoder's batching by a content key (flutter_scene P37: `ShadowEncoder.batchKey`).
5. Colour pass: instanced TtMesh variant with per-instance constant blocks (fmat emitter option), SceneEncoder grouping by a content key for those materials (P38), skinned per-instance joint base.
6. Merged pass by feature bits (Metal, GLES bit 128, Vulkan); RGBA8 occlusion variants with the info texture for GLES. Linux checks on the workstation (GLES and Vulkan).
7. Closing measurement; docs (status-perf, PATCHES.md, visual.md if a format fact changes), NOTES, report.
