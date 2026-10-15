# flutter_scene 0.24.3, vendored

The engine the port renders with: [flutter_scene](https://github.com/bdero/flutter_scene) 0.24.3 (MIT, © 2023 Brandon DeRosier; `LICENSE`, `THIRD_PARTY_NOTICES.md`), copied from the pub.dev archive and patched for mcsm. The project owns its tooling (docs/memory/feedback-own-the-tooling.md), so engine changes live here as reviewable patches rather than in a pub cache.

**What was copied:** `lib/`, `shaders/`, `assets/`, `hook/`, `bin/`, `pubspec.yaml`, the license files, `README.md`, `analysis_options.yaml`, `dartdoc_options.yaml` and the `flutter_scene_generated/` skeleton (its `.gitignore` files; the build hook writes the engine's shader bundles there). The upstream `test/`, `tool/`, `example/`, `skills/` and `screenshots/` were left out.

**Wiring:** `apps/mcsm_player`, `apps/render_proof`, `packages/mcsm_look_scene` and `packages/mcsm_slice_scene` depend on it by path. The players' `tool/sync.sh` mirror it with them.

**To see every change:** `diff -ru $PUB_CACHE/hosted/pub.dev/flutter_scene-0.24.3/lib third_party/flutter_scene/lib` (the pristine archive is in the project's pub cache, `data/pub-cache`).

Each patch is marked `mcsm P<n>` in the code.

## P0: a standalone path package

`pubspec.yaml` drops `resolution: workspace`: the archive's pubspec carries it from upstream's own workspace, and a path dependency with it fails to resolve.

## P1: run-stable draw order

`lib/src/render/draw_order_keys.dart` (new); `render/render_scene.dart` (`RenderItem.geometryIdentity`, `materialIdentity`); `scene_encoder.dart` (the opaque records' `geometryKey`, `materialKey`, `pipelineKey`).

The opaque, shadow and depth-prepass sorts keyed draws by `identityHashCode` of their pipeline, material and geometry. Those hashes differ from run to run, so surfaces at exactly equal depth drew in a different order each run: HEAD's own captures differed in up to 16 pixels (docs/formats/visual.md). The keys now number each object the first time a sort asks for it, which follows the order the scene creates and mounts them, and that order is the same in every run that loads the same way.

- **Measured:** three captures each of the TownFair route (5 frames) and the treehouse D1 (2 frames, events, audio) are byte-identical run to run.
- **Faithful:** the exe's order among equal-depth surfaces isn't traced; each frame P1 produces is one HEAD also produced (every frame matches one of HEAD's run variants).

## P2: `MaterialParameters.bindSampler`

`material/material_parameters.dart`. Binds one of a material's samplers to another shader's slot exactly as `bind` would: its texture or declared placeholder, its sampler or the default. A custom pass can then take only the samplers it reads.

## P3: a shadow pass's own binder and vertex choice

`render/shadow_encoder.dart`: two optional `ShadowEncoder` hooks.

- **`surfaceBinder(item, pass, fragment, transients) → bool`** binds a depth surface's fragment inputs in place of the material's `bindDepthSurface`, which binds its whole parameter block and every sampler. Returning false leaves the draw to the material.

TtShadows (packages/mcsm_look_scene) uses them for S1's caster maps and the occlusion pass. Each Flutter GPU binding costs a native call, plus a metadata copy at every draw; the TtMesh block has 40 members.

## Tests

- `test/draw_order_keys_test.dart` covers P1.
- `packages/mcsm_look_scene/test/shadow_caster_layout_test.dart` checks the P3 surfaces' inputs.
