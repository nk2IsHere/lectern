# SP2f — Render Proof (flutter_scene) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A minimal Flutter macOS app, `apps/render_proof`, renders the converted treehouse (`slices/adv_forestTreehouse/scenes/adv_forestTreehouse.fscene`, with its GLB prefabs and PNG textures) from the external drive. It frames the scene from a Telltale camera agent, poses Jesse with a converted clip, saves a PNG and exits. The output proves the whole SP2 pipeline renders in our target engine.

**Architecture:**
- **Pure helpers** (unit-tested with `flutter test`, no GPU):
  - `args.dart`: the command line;
  - `paths.dart`: path joining and texture-key rebasing on `scene` documents;
  - `camera_params.dart`: a Telltale camera agent → eye, target, up and FOV;
  - `pose_plan.dart`: which clip animation binds where.
- **GPU code** (proven by the end-to-end run):
  - `load.dart`: a file `AssetBundle`, GLB → `SceneDocument` with rebased textures, compose, realize with `telltale.*` placeholder codecs, NEAREST sampling;
  - `capture.dart`: offscreen `Scene.render` into a `PictureRecorder` → PNG;
  - `main.dart`: the CLI that wires them, with exit codes.
- **Builds run on the APFS toolchain image:** `tool/sync.sh` copies the app's sources there, because the internal disk is full.

**Tech Stack:** Flutter 3.47.7 (Dart 3.13.5) at `/Volumes/mcsm-toolchain/flutter`, `flutter_scene 0.24.3` (exact pin), `scene ^0.4.1`, `vector_math ^2.1.4`.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md`, "Visual proof" and plan row 2f ("Flutter install, minimal flutter_scene viewer, screenshot").
- Research: `research/2026-10-10/REPORT-flutter-scene-2f.md` and its spike source in `research/2026-10-10/flutter/spike2f/`.
- Formats: `docs/formats/visual.md` (frames, cameras).

## Global Constraints

- **App location:** `apps/render_proof/`. It is a standalone Flutter package, not a member of the pure-Dart root workspace, so `dart pub get` at the root never needs Flutter.
- **Disk:** `pub get`, `flutter test` and `flutter build` run only in `/Volumes/mcsm-toolchain/work/render_proof/`, a copy kept in sync by `apps/render_proof/tool/sync.sh` (`rsync --delete`; it never copies `build/` or `.dart_tool/`). Never build on the internal disk or on the exFAT drive.
  - Each command needs `export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`.
  - If the image isn't mounted, run `hdiutil attach -nobrowse /Volumes/external/mcsm-data/toolchain.sparsebundle`.
- **flutter_scene is pinned to exactly `0.24.3`.** `importGlbToSceneDocument` is imported from `package:flutter_scene/src/importer/in_memory_import.dart`, which is not exported.
- **macOS app settings:**
  - `macos/Runner/Info.plist` has `FLTEnableFlutterGPU` = true;
  - `com.apple.security.app-sandbox` is false in `DebugProfile.entitlements` and `Release.entitlements`, so the app can read the slice and write the PNG.
- **Read-only input:** the slice under `/Volumes/external/mcsm-data/converted/s1/slices/` is never written.
- **Output:** screenshots are derived from game files, so they go to `/Volumes/external/mcsm-data/reports/2f/` and are never committed.
- **Exit codes and errors:**
  - exit 0 on success; 64 for a usage error; 1 for any other failure;
  - every failure prints one line starting `render_proof: error:` that names what was missing.
  - The app never hangs: `tool/render.sh` kills it after a timeout.
- **Logging:** use `print`, not `debugPrint`, because throttled lines are lost at `exit()`.

## Review Focus

1. **A missing slice file** (the `.fscene`, a prefab `.glb` or a clip `.glb`) is an error naming the path, with exit 1, not a hang or an untextured render.
2. **An unknown camera agent or pose agent** is an error naming the agent, with exit 1.
3. **A clip that binds zero channels** (a wrong character for the clip) is an error naming the clip, with exit 1, in release builds too (flutter_scene only throws in debug).
4. **Malformed arguments** (a bad `--size`, a pose without seconds, a missing required flag) are a usage error with exit 64.
5. **A camera agent without a `Field of View` key** is an error, not a silent 60°.

---

### Task 1: App scaffold and pure helpers

**Files:**
- Create: `apps/render_proof/` with `flutter create --platforms=macos --project-name render_proof`, run in the work dir and then copied back without `build/`, `.dart_tool/` or `pubspec.lock`.
- Create:
  - `apps/render_proof/lib/src/args.dart`, `paths.dart`, `camera_params.dart`, `pose_plan.dart`;
  - `apps/render_proof/test/helpers_test.dart`;
  - `apps/render_proof/tool/sync.sh` and `tool/render.sh`.
- Modify: `apps/render_proof/pubspec.yaml`, `macos/Runner/Info.plist`, `macos/Runner/DebugProfile.entitlements`, `macos/Runner/Release.entitlements`.

**Interfaces:**
- Produces:
  - `RenderArgs.parse(List<String>) → RenderArgs {slice, scene, camera, out, poses: List<PoseSpec{agent, clip, seconds}>, width, height, frames, nearest}`, which throws `UsageError(message)`;
  - `String joinPath(String dir, String rel)` and `String dirOf(String path)`;
  - `int rebaseTextureKeys(SceneDocument doc, String dir)`;
  - `TelltaleCamera telltaleCamera(Matrix4 world, {double? fieldOfView, double fieldOfViewScale = 1})`, giving `{eye, target, up, fovDegrees}` and throwing `StateError` when `fieldOfView` is null;
  - `PoseBinding bindingOf(String animationName)`, one of `{character, rootJoint, skip}`.

- [ ] **Step 1: Scaffold.** `tool/sync.sh`:

```sh
#!/bin/zsh
# Mirrors apps/render_proof to the APFS toolchain image, where pub get, tests and
# builds run (the internal disk is full; exFAT breaks codesign).
set -e
here=${0:A:h:h}
work=/Volumes/mcsm-toolchain/work/render_proof
[[ -d /Volumes/mcsm-toolchain ]] || hdiutil attach -nobrowse /Volumes/external/mcsm-data/toolchain.sparsebundle >/dev/null
mkdir -p $work
rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock --exclude .flutter-plugins-dependencies "$here/" "$work/"
echo $work
```

`tool/render.sh` runs the release binary with a timeout:

```sh
#!/bin/zsh
# render.sh <timeoutSeconds> <render_proof args…>: runs the release app, kills it on timeout.
app=/Volumes/mcsm-toolchain/work/render_proof/build/macos/Build/Products/Release/render_proof.app/Contents/MacOS/render_proof
t=$1; shift
$app "$@" & pid=$!
for i in $(seq 1 $t); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then echo "render_proof: error: timeout after ${t}s"; kill $pid; sleep 1; kill -9 $pid 2>/dev/null; exit 124; fi
wait $pid
```

In the work dir, run `flutter create --platforms=macos --project-name render_proof --org dev.mcsm .` and copy the generated files back into `apps/render_proof/`, keeping `tool/`. Then:
- **pubspec dependencies:** `flutter_scene: 0.24.3`, `scene: ^0.4.1`, `vector_math: ^2.1.4`; dev: `flutter_test`, `flutter_lints`.
- **Info.plist:** `<key>FLTEnableFlutterGPU</key><true/>`.
- **Both entitlements:** `com.apple.security.app-sandbox` set to `<false/>`.

- [ ] **Step 2: Write the failing helper tests** (`test/helpers_test.dart`):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:render_proof/src/args.dart';
import 'package:render_proof/src/camera_params.dart';
import 'package:render_proof/src/paths.dart';
import 'package:render_proof/src/pose_plan.dart';
import 'package:scene/scene.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('args', () {
    test('parses the full command line', () {
      final a = RenderArgs.parse([
        '--slice=/d/slices/adv_forestTreehouse', '--scene=adv_forestTreehouse',
        '--camera=cam_nav_treeHouse', '--out=/o/x.png', '--size=640x360',
        '--pose=Jesse:animations/skM1_jesse/skM1_idle_jesseSitA.glb:1.5', '--frames=4',
        '--no-nearest',
      ]);
      expect(a.scenePath, '/d/slices/adv_forestTreehouse/scenes/adv_forestTreehouse.fscene');
      expect((a.width, a.height, a.frames, a.nearest), (640, 360, 4, false));
      expect(a.poses.single.agent, 'Jesse');
      expect(a.poses.single.clipPath,
          '/d/slices/adv_forestTreehouse/animations/skM1_jesse/skM1_idle_jesseSitA.glb');
      expect(a.poses.single.seconds, 1.5);
    });
    test('defaults: 1920x1080, 8 frames, nearest', () {
      final a = RenderArgs.parse(['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png']);
      expect((a.width, a.height, a.frames, a.nearest), (1920, 1080, 8, true));
    });
    for (final bad in [
      ['--scene=x', '--camera=c', '--out=/o.png'], // no slice
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--size=640'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--pose=Jesse:a.glb'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--pose=Jesse:a.glb:x'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--frames=0'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--bogus=1'],
    ]) {
      test('usage error: $bad', () => expect(() => RenderArgs.parse(bad), throwsA(isA<UsageError>())));
    }
  });

  group('paths', () {
    test('joinPath normalizes . and ..', () {
      expect(joinPath('/a/b/scenes', '../rigs/x.glb'), '/a/b/rigs/x.glb');
      expect(joinPath('/a/b', './c/../d.png'), '/a/b/d.png');
      expect(joinPath('/a', '/abs.png'), '/abs.png');
      expect(dirOf('/a/b/c.glb'), '/a/b');
    });
    test('rebaseTextureKeys makes external texture keys absolute; others untouched', () {
      final doc = SceneDocument();
      doc.resources[const LocalId(1, 1)] =
          TextureResource(const LocalId(1, 1), asset: const AssetRef('../textures/a.png'));
      doc.resources[const LocalId(1, 2)] =
          TextureResource(const LocalId(1, 2), asset: const AssetRef('/abs/b.png'), content: 'data');
      expect(rebaseTextureKeys(doc, '/s/meshes'), 2);
      final a = doc.resources[const LocalId(1, 1)]! as TextureResource;
      final b = doc.resources[const LocalId(1, 2)]! as TextureResource;
      expect(a.asset!.key, '/s/textures/a.png');
      expect((b.asset!.key, b.content), ('/abs/b.png', 'data'));
    });
  });

  group('telltale camera', () {
    test('identity: looks along local -Z, up +Y', () {
      final c = telltaleCamera(Matrix4.identity(), fieldOfView: 60, fieldOfViewScale: 0.5);
      expect(c.eye, Vector3.zero());
      expect(c.target, Vector3(0, 0, -1));
      expect(c.up, Vector3(0, 1, 0));
      expect(c.fovDegrees, 30);
    });
    test('rotated and moved', () {
      final m = Matrix4.translation(Vector3(1, 2, 3))..rotateY(radians(90));
      final c = telltaleCamera(m, fieldOfView: 45);
      expect(c.eye.x, closeTo(1, 1e-9));
      expect((c.target - c.eye).x, closeTo(-1, 1e-6)); // local -Z rotated +90° about Y
      expect((c.target - c.eye).z, closeTo(0, 1e-6));
    });
    test('no Field of View is an error', () {
      expect(() => telltaleCamera(Matrix4.identity()), throwsStateError);
    });
  });

  test('pose bindings by animation name', () {
    expect(bindingOf('skM1_idle_jesseSitA'), PoseBinding.character);
    expect(bindingOf('skM1_idle_jesseSitA#root'), PoseBinding.rootJoint);
    expect(bindingOf('x#additive'), PoseBinding.skip);
    expect(bindingOf('x#root+additive'), PoseBinding.skip);
  });
}
```

- [ ] **Step 3: Run them to see them fail**

Run: `w=$(apps/render_proof/tool/sync.sh) && cd $w && flutter pub get && flutter test test/helpers_test.dart`
Expected: FAIL. The compile errors name the missing `RenderArgs` and friends.

- [ ] **Step 4: Implement the helpers**

`lib/src/args.dart`:

```dart
import 'paths.dart';

class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => '$message\n$usage';
}

const usage =
    'usage: render_proof --slice=<slice dir> --scene=<name> --camera=<camera agent> '
    '--out=<png> [--pose=<agent>:<clip.glb relative to slice>:<seconds>]... '
    '[--size=WxH] [--frames=N] [--no-nearest]';

class PoseSpec {
  PoseSpec(this.agent, this.clipPath, this.seconds);
  final String agent, clipPath;
  final double seconds;
}

class RenderArgs {
  RenderArgs._(this.slice, this.scene, this.camera, this.out, this.poses,
      this.width, this.height, this.frames, this.nearest);
  final String slice, scene, camera, out;
  final List<PoseSpec> poses;
  final int width, height, frames;
  final bool nearest;

  String get scenePath => joinPath(slice, 'scenes/$scene.fscene');

  static RenderArgs parse(List<String> args) {
    final single = <String, String>{};
    final poses = <PoseSpec>[];
    var nearest = true;
    for (final a in args) {
      if (a == '--no-nearest') {
        nearest = false;
        continue;
      }
      final eq = a.indexOf('=');
      if (!a.startsWith('--') || eq < 0) throw UsageError('bad argument "$a"');
      final key = a.substring(2, eq), value = a.substring(eq + 1);
      switch (key) {
        case 'pose':
          final parts = value.split(':');
          final seconds = parts.length == 3 ? double.tryParse(parts[2]) : null;
          if (seconds == null || parts[0].isEmpty || parts[1].isEmpty) {
            throw UsageError('bad --pose "$value" (want agent:clip.glb:seconds)');
          }
          poses.add(PoseSpec(parts[0], parts[1], seconds));
        case 'slice' || 'scene' || 'camera' || 'out' || 'size' || 'frames':
          single[key] = value;
        default:
          throw UsageError('unknown flag --$key');
      }
    }
    String need(String k) => single[k] ?? (throw UsageError('missing --$k'));
    final slice = need('slice');
    final size = (single['size'] ?? '1920x1080').split('x').map(int.tryParse).toList();
    if (size.length != 2 || size.any((v) => v == null || v <= 0)) {
      throw UsageError('bad --size "${single['size']}" (want WxH)');
    }
    final frames = int.tryParse(single['frames'] ?? '8');
    if (frames == null || frames < 1) throw UsageError('bad --frames "${single['frames']}"');
    return RenderArgs._(
      slice, need('scene'), need('camera'), need('out'),
      [for (final p in poses) PoseSpec(p.agent, joinPath(slice, p.clipPath), p.seconds)],
      size[0]!, size[1]!, frames, nearest,
    );
  }
}
```

`lib/src/paths.dart`:

```dart
import 'package:scene/scene.dart';

String dirOf(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? '.' : path.substring(0, slash);
}

/// Joins [rel] onto [dir], resolving `.` and `..`. An absolute [rel] wins.
String joinPath(String dir, String rel) {
  if (rel.startsWith('/')) return rel;
  final out = <String>[];
  for (final s in [...dir.split('/'), ...rel.split('/')]) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(s);
  }
  return '/${out.join('/')}';
}

/// Our GLBs name textures by URI relative to the GLB (`../textures/x.png`); the
/// realizer loads keys through an AssetBundle. Make each key absolute against [dir]
/// (the GLB's directory). Returns how many textures were rewritten.
int rebaseTextureKeys(SceneDocument doc, String dir) {
  var n = 0;
  for (final e in doc.resources.entries.toList()) {
    final r = e.value;
    if (r is TextureResource && r.asset != null) {
      doc.resources[e.key] = TextureResource(
        r.id,
        asset: AssetRef(joinPath(dir, r.asset!.key)),
        content: r.content,
        unknown: r.unknown,
      );
      n++;
    }
  }
  return n;
}
```

`lib/src/camera_params.dart`:

```dart
import 'package:vector_math/vector_math.dart';

class TelltaleCamera {
  TelltaleCamera(this.eye, this.target, this.up, this.fovDegrees);
  final Vector3 eye, target, up;
  final double fovDegrees;
}

/// A Telltale camera agent's view from its world matrix in the `.fscene` frame: it
/// looks along local −Z with local +Y up (docs/formats/visual.md "Cameras"). FOV is
/// `Field of View` × `Field of View Scale`, in degrees, taken as vertical (unproven).
TelltaleCamera telltaleCamera(
  Matrix4 world, {
  double? fieldOfView,
  double fieldOfViewScale = 1,
}) {
  if (fieldOfView == null) throw StateError('camera has no Field of View');
  final eye = world.getTranslation();
  final forward = (world.transformed3(Vector3(0, 0, -1)) - eye)..normalize();
  final up = (world.transformed3(Vector3(0, 1, 0)) - eye)..normalize();
  return TelltaleCamera(eye, eye + forward, up, fieldOfView * fieldOfViewScale);
}
```

`lib/src/pose_plan.dart`:

```dart
/// Where one animation of a converted clip GLB binds (research/2026-10-10/
/// REPORT-flutter-scene-2f.md §4):
/// - the pose layer binds on the character node;
/// - `#root` binds on the root joint's own node, because a node's player divides by
///   the sum of its clips' weights;
/// - additive layers are skipped, since flutter_scene's resolvers are absolute.
enum PoseBinding { character, rootJoint, skip }

PoseBinding bindingOf(String animationName) => animationName.endsWith('additive')
    ? PoseBinding.skip
    : animationName.endsWith('#root')
    ? PoseBinding.rootJoint
    : PoseBinding.character;
```

- [ ] **Step 5: Run them to see them pass**

Run: `dart format apps/render_proof/lib apps/render_proof/test && w=$(apps/render_proof/tool/sync.sh) && cd $w && flutter analyze && flutter test`
Expected: PASS, and analyze reports "No issues found". Formatting runs on the repo copy (Homebrew `dart format` needs no package resolution), so the synced copy is never edited.

- [ ] **Step 6: Commit**

```bash
git add apps/render_proof && git commit -m "render_proof: macOS app scaffold (Flutter GPU, no sandbox), tested CLI/path/camera/pose helpers"
```

### Task 2: Load, pose, capture; the treehouse render

**Files:**
- Create: `apps/render_proof/lib/src/load.dart`, `lib/src/capture.dart`
- Modify: `apps/render_proof/lib/main.dart` (replace the template)

**Interfaces:**
- Consumes: everything in Task 1.
- Produces:
  - `Future<Node> loadSlice(String fscenePath, {required bool nearest, void Function(String) log})`;
  - `void pose(Node root, PoseSpec spec, List<Animation> animations)`;
  - `Camera cameraFromAgent(Node root, String name)`;
  - `Future<ui.Image> renderOffscreen(Scene, Camera, int w, int h, int frames)`.

**Behaviour** (port of `research/2026-10-10/flutter/spike2f/lib/loaders.dart` + `main.dart`, with these rules):
- **`FileAssetBundle.load(key)`** throws `FileSystemException` naming the key when the file is missing.
- **`loadSlice`:**
  - checks that the `.fscene` exists, with an error naming it;
  - calls `readFscene`, then `composeSceneAsync(load:)`. The load callback resolves `joinPath(dirOf(fscene), ref.key)`, fails naming that path if it's missing, then runs `importGlbToSceneDocument` and `rebaseTextureKeys(doc, dirOf(glb))`;
  - calls `realizeSceneAsync(composed, registry: builtins + PlaceholderComponentCodec for telltale.agent/light/camera/scene/clips, bundle: FileAssetBundle())`;
  - calls `forceNearestSampling` when `nearest`;
  - logs the counts: nodes, mesh nodes, skinned, ForeignComponents and timings.
- **`cameraFromAgent`:**
  - finds the agent node by name; if absent, errors naming it;
  - reads `Field of View` and `Field of View Scale` from its `telltale.camera` ForeignComponent `keys`;
  - calls `telltaleCamera(node.globalTransform, …)` and returns `PerspectiveCamera(position: eye, target: target, up: up, fovRadiansY: fov°, fovNear: 0.05, fovFar: 2000)`.
- **`pose`:**
  - finds the agent node; errors naming it if absent;
  - for each animation, applies `bindingOf(name)`. For `rootJoint`, it binds on `node.getChildByName(firstChannel.bindTarget.nodeName)`;
  - `createAnimationClip(a)..weight = 1..loop = false..seek(spec.seconds)`;
  - a clip whose bound channel count is 0 is an error naming the clip and agent;
  - at least one `character` binding is required.
- **`renderOffscreen`:** `frames` iterations of `scene.update(1/30)` → `scene.render(camera, canvas, viewport: rect, pixelRatio: 1)` into a `PictureRecorder` → `toImage`, with 16 ms between frames. It returns the last image.
- **`main`:**
  - `WidgetsFlutterBinding.ensureInitialized()`;
  - parses arguments (on `UsageError`: print it and exit 64);
  - `Scene.initializeStaticResources()` and `Scene.preload()`;
  - load, pose, camera, render;
  - writes the PNG, creating the output directory;
  - prints `render_proof: wrote <out> <w>x<h>` and exits 0;
  - any other error prints `render_proof: error: <e>` and exits 1, including errors from a `runZonedGuarded` zone.

- [ ] **Step 1: Implement `load.dart`, `capture.dart` and `main.dart`** as described, keeping each pure decision in the Task 1 helpers.

- [ ] **Step 2: Build**

Run: `w=$(apps/render_proof/tool/sync.sh) && cd $w && flutter analyze && flutter test && flutter build macos --release`
Expected: no analyzer issues, tests pass, `✓ Built build/macos/Build/Products/Release/render_proof.app`.

- [ ] **Step 3: Error paths** (Review Focus 1–4, against the real slice). Each command below runs `apps/render_proof/tool/render.sh 60 --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse` followed by its flags, with `--out=/Volumes/external/mcsm-data/reports/2f/err.png`:
  - `--scene=nope --camera=cam_nav_treeHouse`: exit 1, and the error names `…/scenes/nope.fscene`.
  - `--scene=adv_forestTreehouse --camera=nope`: exit 1, and the error names `nope`.
  - `--scene=adv_forestTreehouse --camera=cam_nav_treeHouse --pose=Jesse:animations/skM1_jesse/nope.glb:1`: exit 1, and the error names the clip path.
  - `--size=12`: exit 64, with the usage text.

  Run each and compare its exit code and output with the expectation.

- [ ] **Step 4: The proof render**

Run, after choosing a Jesse clip with `ls /Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/animations/skM1_jesse/ | grep -i idle`:

```sh
apps/render_proof/tool/render.sh 120 \
  --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse \
  --scene=adv_forestTreehouse --camera=cam_cutsceneChore \
  --pose=Jesse:animations/skM1_jesse/skM1_idle_jesseSitA.glb:1.0 \
  --out=/Volumes/external/mcsm-data/reports/2f/treehouse-jesse.png
```

Expected:
- exit 0;
- log counts of 5,493 nodes, 3,303 mesh nodes, 417 skinned and 397 ForeignComponents, plus a `wrote` line;
- viewing the PNG shows the forest and characters with Jesse posed (not in bind pose), with point-sampled textures.

Also render `--camera=cam_nav_treeHouse` without a pose to `…/2f/treehouse-interior.png`. Viewing it shows the interior, with banner text reading correctly.

- [ ] **Step 5: Commit**

```bash
git add apps/render_proof && git commit -m "render_proof: load the slice from disk, pose from clips, Telltale camera, offscreen PNG"
```

### Task 3: Report, memory, spec ruling

**Files:**
- Create: `docs/reports/2026-10-10-sp2f-render-proof.md`, `docs/memory/status-sp2f.md`
- Modify: `CLAUDE.md` (memory index)

- [ ] **Step 1: Write the report.** It covers:
  - what was rendered and the command lines;
  - load and capture timings;
  - the PNG paths on the drive;
  - the ruling that screenshots aren't committed (the spec says `docs/reports/`, but CLAUDE.md forbids committing anything derived from game files);
  - what isn't faithful yet: Telltale lights, fog, lightmaps, toon outlines, LUT, additive layers and texture dedupe;
  - the open checks: left/right against the original, and whether the FOV is vertical.

  Then write the memory file and its index line.

- [ ] **Step 2: Commit**

```bash
git add docs CLAUDE.md && git commit -m "SP2f: report and status memory"
```
