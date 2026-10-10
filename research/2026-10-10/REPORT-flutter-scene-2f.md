# Spike 2f: rendering the treehouse slice with flutter_scene on macOS

Spike subagent report for plan 2f. I saved it here because the subagent couldn't write files.

**Setup:**
- **Date:** 2026-10-10.
- **Toolchain:** Flutter 3.47.7 stable (Dart 3.13.5) at `/Volumes/mcsm-toolchain/flutter`, Xcode 27, macOS 27 on Apple Silicon.
- **Package:** `flutter_scene 0.24.3`, which depends on `scene 0.4.1`.
- **Projects:** the throwaway projects live in `/Volumes/mcsm-toolchain/spike-2f/`. `spike2f/` is the runtime loader and `spike2f_hook/` is the build-hook path. Their source is in `research/2026-10-10/flutter/`.
- **Source references** below are `file:line`. Paths are relative to `pub-cache/hosted/pub.dev/flutter_scene-0.24.3/lib/src/` unless stated otherwise.

## Summary

**Works, and was run on this machine:**
- **The app:** a macOS desktop app built with Flutter 3.47.7 and flutter_scene 0.24.3. It renders through Impeller/Metal; the log says "Using the Impeller rendering backend (MetalSDF)". One Info.plist key turns Flutter GPU on.
- **The full treehouse `.fscene` loads from the file system at runtime, with nothing bundled:**
  - the scene's 3,173 nodes and 2,931 prefab instances (2,886 meshes and 45 rigs, from 871 distinct GLBs) compose into 5,493 nodes, including 3,303 mesh nodes, 417 of them skinned;
  - all 683 visibility overrides and the 1 attachment apply, with no warnings;
  - textures resolve from `../textures/*.png`;
  - loading takes 1.0–1.3 s in a release build, and about 1.6–1.8 s in debug;
  - the app renders offscreen to a PNG and exits by itself with exit code 0.
- **A posed character:** Jesse's rig is posed with a clip from a separate `animations/skM1_jesse/<clip>.glb`, both inside the composed scene and on its own. Joints bind by name, and the still pose comes from `clip.seek(t)`.
- **Camera direction:** Telltale camera agents frame the scene correctly when they look along local −Z in the `.fscene` frame. Text on the in-game banners and posters ("EC", "GABRIEL") reads correctly, so the image isn't mirrored.
- **Screenshot without Screen Recording permission:** `Scene.render` draws into a `ui.PictureRecorder`, then `Picture.toImage` and `toByteData(png)` give the file. This also works without `runApp` and with the window hidden.

**Doesn't work out of the box, and each has a workaround proven in a run:**
1. **Prefabs:** `loadFsceneAsset` / `realizeScene` don't compose prefab instances. Our scene came out as 3,174 empty nodes with 0 meshes. You have to call `composeSceneAsync(load: …)` yourself.
2. **External image URIs in our GLBs:**
   - The runtime importer (`Node.fromGlbBytes`) gives every texture a 1×1 white placeholder.
   - The cooked path (the build hook's `.fsceneb` or the importer CLI) keeps the key `../textures/x.png`. That isn't a valid bundle key, so it also gives white placeholders and "Unable to load asset" errors.
   - Fixes: rebase the keys and load through a custom `AssetBundle`, or use `Node.fromGltfBytes` with a resolver.
3. **Samplers:** the document/cooked path drops glTF samplers (`TODO(gltf-sampler)`, `importer/src/fscene_emitter/fscene_emitter.dart:90`). Our GLBs ask for NEAREST but render trilinear. The fix is to re-bind each base-colour texture with a point sampler after realizing.
4. **Not exported:** the in-memory GLB→`SceneDocument` importer (`importGlbToSceneDocument`) is only reachable from `src/`. A fully public path also works: pre-cook with `dart run flutter_scene:import`, then call `readFsceneb`.
5. **Clip weights:** `AnimationPlayer` divides by the sum of *all* clip weights on a node. A pose clip and a `#root` clip, both weight 1, on one node would each apply at 0.5. Putting `#root` on the root joint's own player avoids that.

## 1. Version and macOS build requirements

- **Version:** `flutter_scene: ^0.24.3` is the latest on pub.dev. It needs Flutter `>=3.47.0` and SDK `^3.10.0`, and pulls in `scene ^0.4.0` (0.4.1 resolves).
  - The `.fscene` files our converter writes with `scene 0.4.1` load unchanged.
  - Add `scene: ^0.4.1` and `vector_math` as direct dependencies.
- **Flutter GPU** is off by default on macOS. Turn it on with `<key>FLTEnableFlutterGPU</key><true/>` in `macos/Runner/Info.plist`.
  - The engine reads this key at `engine/src/flutter/shell/platform/darwin/macos/framework/Source/FlutterDartProject.mm:90-97`, defaulting to NO.
  - The alternative is `flutter run --enable-flutter-gpu`.
- **Impeller** is on by default on macOS: `FLTEnableImpeller` defaults to YES, and the log confirms Metal Impeller.
- **Configuration:** no `flutter config` switches are needed. Don't pass `--enable-experiment=native-assets`; the package's own skill says it breaks Dart 3.10+ builds.
- **Shaders:** flutter_scene's own `hook/build.dart` (`buildOwnEngineAssets`) compiles the engine shader bundles automatically during the first app build.
  - It writes them to `pub-cache/.../flutter_scene-0.24.3/flutter_scene_generated/metal_desktop/` (4.6 MB).
  - Runtime loading doesn't need `dart run flutter_scene:init`. That command only installs the app's own asset hook.
- **App Sandbox:** the template's sandbox blocks file access outside the app container (`PathAccessException … Operation not permitted`). Set `com.apple.security.app-sandbox` to `false` in both `DebugProfile.entitlements` and `Release.entitlements`.
- **Builds:**

  | Build | Time |
  |---|---|
  | First `flutter build macos --debug`, engine shaders included | 1 min 57 s |
  | Incremental | about 25–40 s |
  | `--release` | about 37 s |

  - The release app is 50.9 MB.
  - Run the built binary directly: `…/<app>.app/Contents/MacOS/<app> <args>`. Process arguments reach Dart `main(args)`, and `print` goes to stdout.
- **Disk:** the internal disk only gets about 116 KB of logs per project, in `~/Library/Developer/Xcode/DerivedData/Runner-*`. All build output stays in the project's `build/`.

## 2. Loading a `.fscene` from a file-system path at runtime

**What the package provides:**
- **`loadFsceneAsset(path, bundle:)`** (`fscene/realize/loader.dart:27-38`) reads the text with `bundle.loadString`, then calls `realizeSceneAsync`. **It never composes prefabs.**
  - `realizeScene` prints `node … is an unexpanded eager prefab instance; run composeScene (or load via loadScene) before realizing` (`fscene/realize/realize.dart:144-155`).
  - Run 12 confirms it: 3,174 nodes, 0 mesh nodes.
- **`loadScene(sourcePath)`** (`importer/scene_registry.dart:231-304`) does compose, but only for scenes cooked into the app by the build hook.
- **Debug-only "source-direct" loading** (`--dart-define=FLUTTER_SCENE_SOURCE_ROOT=<dir>`) reads `.fscene`/`.fsceneb` from disk. But "`.glb` references stay on the built DataAsset", so it can't load our GLB prefabs.
- **The public seams:**
  - the `AssetBundle` parameter on `realizeSceneAsync`, `loadFsceneAsset` and `loadScene`;
  - `composeSceneAsync(document, load: AsyncPrefabLoader)` (`scene-0.4.1/lib/src/compose/compose.dart:87-112`);
  - `ResourceRealizer(textureLoader:, …)`;
  - `GltfResourceResolver`.

**What works** (`spike2f/lib/loaders.dart`, `loadFsceneFromFile`):
```dart
final doc = readFscene(await File(fscenePath).readAsString());
final composed = await composeSceneAsync(doc, load: (ref) async =>
    glbFileToDocument(joinPath(dirOf(fscenePath), ref.key)));   // ../rigs/x.glb
final root = await realizeSceneAsync(composed,
    registry: telltaleRegistry(), bundle: FileAssetBundle());
scene.add(root);
```
- **`glbFileToDocument`:**
  - calls `importGlbToSceneDocument(bytes)`. It's pure Dart, uses the same emitter the build hook uses, and outputs native coordinates (`importer/in_memory_import.dart:22-37`). It isn't exported, so import it from `package:flutter_scene/src/importer/in_memory_import.dart`;
  - rewrites each `TextureResource.asset` key from `../textures/x.png` to an absolute path.
- **`FileAssetBundle`** is a `CachingAssetBundle` whose `load(key)` reads `File(key)`.

**Measured** (release, run 15):

| Step | Time |
|---|---|
| `readFscene` | 173 ms |
| `composeSceneAsync`, importing 871 GLBs in memory | 627 ms |
| `realizeSceneAsync`, uploading 1,252 texture resources | 438 ms |
| **Total** | **1,240 ms** |

- Reading straight from the exFAT drive (run 16) took 1,046 ms.
- 8 offscreen frames at 1280×720 take 180–220 ms.

**Fully public alternative, also proven:**
- pre-cook each GLB with `dart run flutter_scene:import -i x.glb -o x.fsceneb` (about 0.4 s per file once warm);
- call `readFsceneb(bytes)` in the same loader;
- run 19 renders this correctly.

**Build-hook path (proven):** `.glb` and `.fscene` under `assets/` cook to `.fsceneb`, and `loadScene` composes them.
- External GLB images aren't rebased in this path either. Run 17 failed with "Unable to load asset: ../textures/…" and the mesh rendered white.
- A remapping bundle fixes it.
- But this path means putting slice data under the app's `assets/`. That conflicts with the rule against committing game-derived files, if the app lives in the repo.

## 3. External image URIs (`../textures/x.png`)

- **`Node.fromGlbBytes`:** the importer passes `resolveUri: null`. Each external image logs "no resource resolver was provided. Using placeholder." and gets a shared 1×1 white texture. There's no failure (run 01).
- **Runtime-importer fix (run 02):** rewrap the GLB as multi-file glTF and call `Node.fromGltfBytes(json, resolveUri: …)`.
  - This path honours glTF samplers.
  - But it outputs a `Node`, not a `SceneDocument`, so it can't feed `composeSceneAsync`.
- **Document path:** the texture becomes `TextureResource(asset: AssetRef('../textures/x.png'))`, loaded through `bundle.load(key)`.
  - Rebasing the key and using `FileAssetBundle` fixes loading.
  - Samplers are dropped in this path. `forceNearestSampling()` re-binds each `PhysicallyBasedMaterial.baseColorTexture` with a nearest sampler.
- **Duplication:** the composed treehouse has 1,252 texture resources but only 184 distinct image files, because each prefab document gets its own resource IDs. Dedupe them by key before realizing.

## 4. Skinned rig plus a clip from a separate GLB

- **Loading:** load the rig like any prefab, or let the `.fscene` compose it. The document path builds the skin and marks the joints.
- **Clip files:** import the clip GLB the same way and use its root's `parsedAnimations`. Each of our clip files holds two animations:
  - `<clip>`: a pose layer, 84 channels on 42 joints;
  - `<clip>#root`: 2 channels on the root joint.
- **Binding is by node name**, never by index:
  - `buildAnimation` names each channel from the clip document's node name;
  - `createAnimationClip` resolves the names with a depth-first `getChildByName` under the bind root;
  - our joint names are hashes and are identical in rig and clip;
  - every character on the skM1 skeleton shares those names, so bind to the character's instance node, never the scene root;
  - a clip with zero bound channels throws a `StateError` in debug.
- **Still pose:**
  ```dart
  final clip = characterNode.createAnimationClip(anim)
    ..weight = 1
    ..loop = false
    ..seek(t);
  ```
  - Leave `playing = false`.
  - The `AnimationPlayer` applies the pose on every scene tick, so call `scene.update(dt)` or render at least once.
- **The weight trap:** a node's player divides by the sum of all its clips' weights. Bind `#root` to the root joint node, which has its own player.
- **Additive layers:** there's no built-in support; the resolvers are absolute.
- **Coordinates:** import rig and clip through the same path, so they share a frame.
- **Proof runs:**
  - run 09: bind pose;
  - run 10: `skM1_idle_jesseSitA` at 1.0 s;
  - runs 11 and 16: Jesse posed inside the composed scene, with the instance's visibility overrides hiding the unused variant meshes.

## 5. Camera, up-axis and handedness

- **Native frame:** +Y up, left-handed, view space +Z forward.
- **glTF to native:** `F = diag(1,1,−1)`, so `z → −z` and quaternions become `(−x, −y, z, w)` (`importer/src/gltf/coordinate_policy.dart:36-62`).
  - This is exactly the mirror our SP2d-2 writer applies, so `.fscene` transforms and prefab content agree.
  - Evidence: furniture sits inside the treehouse, characters stand on the ground, and text reads correctly.
  - Left and right against the original game are still unverified.
- **Runtime importer:** it keeps glTF values and adds a root with `setEntry(2,2,-1)`. Don't overwrite that root's transform.
- **Camera API:** `PerspectiveCamera(position:, target:, up:, fovRadiansY:, fovNear:, fovFar:)`, with the FOV in radians. `PerspectiveCamera.framing(aabb, direction:)` frames given bounds.
- **Telltale camera agents (found by trial):**
  - eye = the agent's global translation;
  - **forward = local −Z** (+Z shows sky in run 05; −Z shows the interior in run 06);
  - up = local +Y.
  - FOV = `Field of View` × `Field of View Scale` from `telltale.camera`: 60° for `cam_nav_treeHouse`, 35° for `cam_cutsceneChore`. I treated it as vertical; that is **unproven**.
- **Scale:** the scene is about 635 × 400 × 600 units, inside a sky dome. Characters are about 2.26 units tall. The treehouse floor is at about y = 19.

## 6. Screenshot without Screen Recording permission

```dart
final recorder = ui.PictureRecorder();
final canvas = Canvas(recorder, rect);
scene.update(1 / 30);
scene.render(camera, canvas, viewport: rect, pixelRatio: 1.0);
final image = await recorder.endRecording().toImage(w, h);
final png = await image.toByteData(format: ui.ImageByteFormat.png);
File(out).writeAsBytesSync(png!.buffer.asUint8List()); exit(0);
```
- `Scene.render` draws into any `dart:ui` Canvas. It renders offscreen, then calls `drawImageRect`, so no window pixels are read and no permission prompt appears.
- I render 8 frames with a 16 ms gap so shaders and textures settle. `scene.warmUp` can front-load that.
- This works without `runApp` (run 21) and with the window hidden and no Dock icon (run 22).
- Pixels with no geometry stay transparent.
- **Other options:**
  - `RepaintBoundary` plus `toImage` also works (run 14), but depends on the window size;
  - `integration_test` wasn't needed.
- **Debug output:** `debugPrint` is throttled, so its queued lines are lost at `exit()`. Use `print` instead.

## 7. Unknown component types (`telltale.*`)

- **Skipped with no error:** `realizeScene` logs `fscene: no codec for component "telltale.agent"; skipping`.
- **To keep the data, register an inert placeholder per type:**
  ```dart
  registry.register(PlaceholderComponentCodec(ComponentSchema('telltale.agent')))
  ```
  Each one realizes as a `ForeignComponent` holding the verbatim `ComponentSpec`. Run 15 had 397 of them: 287 agent, 41 clips, 40 light, 28 camera and 1 scene.
- **For real behaviour:** write a `ComponentCodec` per type.

## Recommended approach for plan 2f

**App:**
- a Flutter macOS app with `FLTEnableFlutterGPU` set and the sandbox off;
- dependencies: `flutter_scene` pinned exactly to 0.24.3 (because of the `src/` import), `scene ^0.4.1` and `vector_math`;
- command-line arguments: slice directory, scene, camera agent, poses, output PNG and size.

**Loading:**
1. `readFscene`.
2. `composeSceneAsync` with a loader that resolves each `ref.key` relative to the `.fscene`, runs `importGlbToSceneDocument` and rebases texture keys to absolute paths.
3. Dedupe textures.
4. `realizeSceneAsync` with `FileAssetBundle` and placeholder codecs.
5. `forceNearestSampling`.

**Pose:** find the character's instance node, import the clip, call `createAnimationClip(pose)..seek(t)`, and put `#root` on the root joint's node.

**Camera:** from a `telltale.camera` agent, looking along local −Z.

**Capture:** `Scene.initializeStaticResources()` and `Scene.preload()`, render N frames into a `PictureRecorder`, write the PNG, then `exit(0)`.

## Risks and unknowns

- **`src/` import:** `importGlbToSceneDocument` may move. Pin the version, or use the CLI pre-cook path.
- **Fidelity:** none of Telltale's look is reproduced:
  - lights;
  - fog;
  - lightmaps (in material `extras.textures.lightmap`);
  - toon outlines;
  - tone/LUT.

  The renders use the default image-based lighting and PBR instead. That mapping is sub-project 3 work.
- **Unproven:**
  - whether the FOV is vertical;
  - left/right against the original game;
  - additive clips;
  - memory use from duplicated textures.
- **Upstream samplers:** samplers are lost on every document path until flutter_scene fixes `TODO(gltf-sampler)`.
- **Import clash:** `package:flutter/material.dart` clashes with flutter_scene's `Animation`. Use `hide Animation`.
- **Missing files:** a render job should fail clearly if a slice file is missing. The slice was briefly incomplete while `mcsm slice` re-ran.

## Screenshots

These are game-derived, so they're kept on the APFS image (`/Volumes/mcsm-toolchain/spike-2f/shots/`), not in the repo. The key ones:

| File | What it shows |
|---|---|
| `06-scene-camnav-mz.png` | The interior, seen from `cam_nav_treeHouse` looking along −Z |
| `11-scene-jesse-holdSword-nearest.png` | Jesse posed in the full scene, NEAREST sampling |
| `15-release-scene-camnav-nearest.png` | 1920×1080 release render of the interior |
| `16-release-external-drive-cutscene.png` | 1920×1080 release render read straight from the drive, with Jesse sitting |
