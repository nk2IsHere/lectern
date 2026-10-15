---
name: target-engine-flutter-scene
description: What flutter_scene (fscene.dev) provides that the port builds on, and its version/toolchain constraints
type: reference
---

- Package: `flutter_scene` on pub.dev (latest seen 0.24.3, Oct 2026), repo github.com/bdero/flutter_scene, docs fscene.dev. Editor app: fscene.dev/editor (desktop; its version tracks the package).
- **Vendored since 2026-10-15:** `third_party/flutter_scene` is 0.24.3 plus mcsm patches (`PATCHES.md`: run-stable draw order, lean shadow-pass binding, joints on demand). The apps and the `_scene` packages depend on it by path; change the engine there, as a numbered patch.
- Requires Flutter >= 3.47 (Dart ^3.10). Renders through Flutter GPU / Impeller; web via WebGL2.
- Formats: glTF (`.glb`/`.gltf`) at runtime or pre-cooked by build hooks into `.fsceneb`; `.fscene` scene documents (the engine-agnostic model is the pure-Dart `scene` package); `.fmat` GLSL materials; KTX2 / ETC1S textures; HDR/EXR environments.
- Animation: skinned meshes, morph targets, blended clips with per-clip playback control.
- Audio: positional audio via `flutter_scene_soloud` or `flutter_scene_fmod` (FMOD Studio). The original games use FMOD Studio banks, so the FMOD backend may play them as-is.
- Also: physics (Rapier/box3d), widgets on 3D surfaces, video/platform textures as material inputs, an MCP server in the editor.
- Dart 3.13.5 is installed via Homebrew. Flutter 3.47.7 (stable, Dart 3.13.5) has been installed since 2026-10-10 in the APFS image on the external drive: `/Volumes/mcsm-toolchain/flutter/bin/flutter`, with `PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache` (see [[storage-data-location]]).
- **Proven on this machine** (2026-10-10, flutter_scene 0.24.3; `research/2026-10-10/REPORT-flutter-scene-2f.md`):
  - **Build:** the macOS app needs `FLTEnableFlutterGPU = true` in Info.plist and the App Sandbox off, so it can read the slice from the drive.
  - **Loading:** `loadFsceneAsset` does NOT compose prefab instances. Call `composeSceneAsync(load:)` yourself; the in-memory `importGlbToSceneDocument` comes from `src/`, so pin the version.
  - **Textures:** they are external `../textures/*.png` URIs and need their keys rebased to absolute paths, loaded through a file `AssetBundle`. The document path drops glTF samplers, so NEAREST has to be re-applied after realizing.
  - **Clips** bind joints by node name under the bind root. Use `seek(t)` for a still pose. A node's `AnimationPlayer` divides by the sum of its clips' weights.
  - **Screenshots:** `Scene.render` into a `PictureRecorder`, then `toImage` and PNG. This needs no Screen Recording permission.
  - **Components:** `telltale.*` types are skipped unless registered. `PlaceholderComponentCodec` keeps them as `ForeignComponent`s.
