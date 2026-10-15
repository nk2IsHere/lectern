# flutter_scene 0.24.3, vendored

The engine the port renders with: [flutter_scene](https://github.com/bdero/flutter_scene) 0.24.3 (MIT, © 2023 Brandon DeRosier; `LICENSE`, `THIRD_PARTY_NOTICES.md`), copied from the pub.dev archive and patched for mcsm. The project owns its tooling (docs/memory/feedback-own-the-tooling.md), so engine changes live here as reviewable patches rather than in a pub cache.

**What was copied:** `lib/`, `shaders/`, `assets/`, `hook/`, `bin/`, `pubspec.yaml`, the license files, `README.md`, `analysis_options.yaml`, `dartdoc_options.yaml` and the `flutter_scene_generated/` skeleton (its `.gitignore` files; the build hook writes the engine's shader bundles there). The upstream `test/`, `tool/`, `example/`, `skills/` and `screenshots/` were left out.

**Wiring:** `apps/mcsm_player`, `apps/render_proof`, `packages/mcsm_look_scene` and `packages/mcsm_slice_scene` depend on it by path. The players' `tool/sync.sh` mirror it with them.

**To see every change:** `diff -ru $PUB_CACHE/hosted/pub.dev/flutter_scene-0.24.3/lib third_party/flutter_scene/lib` (the pristine archive is in the project's pub cache, `data/pub-cache`).

Each patch is marked `mcsm P<n>` in the code.

## P0: a standalone path package

`pubspec.yaml` drops `resolution: workspace`: the archive's pubspec carries it from upstream's own workspace, and a path dependency with it fails to resolve.

