// Spike 2f: render converted slice content with flutter_scene on macOS,
// save a PNG, and exit. Throwaway research code (see
// research/2026-10-10/REPORT-flutter-scene-2f.md).
//
// Usage (Dart entrypoint args = process args after the binary):
//   spike2f mesh  <file.glb|file.fsceneb> <out.png> [plain|gltf|doc|cooked]
//   spike2f scene <file.fscene> <out.png> [camnode=<agent>|cam=px,py,pz,tx,ty,tz,fovDeg]
//   spike2f rig   <rig.glb> <clip.glb> <seconds> <out.png> [doc|runtime]
// Flags: --size=WxH --frames=N --capture=offscreen|boundary --norunapp
//   --nearest (point-sample base colour) --fwd=+z|-z (camera agent forward)
//   --fov=deg --pose=<node>:<clip.glb>:<seconds>[;...] --rootclip --bind
//   --dump=<node>,... --nocompose --noplaceholders --imgbase=<dir> --mem
// Env: SPIKE_HIDDEN=1 hides the window (see macos/Runner/AppDelegate.swift).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Animation;
import 'package:flutter/rendering.dart';
import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'loaders.dart';

late final Map<String, String> flags;
late final List<String> positional;

Future<void> main(List<String> args) async {
  flags = {
    for (final a in args.where((a) => a.startsWith('--')))
      a.substring(2).split('=').first: a.contains('=')
          ? a.substring(a.indexOf('=') + 1)
          : 'true',
  };
  positional = args.where((a) => !a.startsWith('--')).toList();
  WidgetsFlutterBinding.ensureInitialized();
  final total = Stopwatch()..start();
  runZonedGuarded(
    () async {
      try {
        await run();
        log('total ${total.elapsedMilliseconds} ms');
        exit(0);
      } catch (e, st) {
        log('FAILED: $e\n$st');
        exit(1);
      }
    },
    (e, st) {
      log('UNCAUGHT: $e\n$st');
      exit(2);
    },
  );
}

Future<void> run() async {
  log('args: $positional $flags');
  final sw = Stopwatch()..start();
  await Scene.initializeStaticResources();
  await Scene.preload();
  log('initializeStaticResources+preload: ${sw.elapsedMilliseconds} ms');

  final scene = Scene();
  final mode = positional[0];
  late Camera camera;
  late String out;
  sw.reset();
  switch (mode) {
    case 'mesh':
      final path = positional[1];
      out = positional[2];
      final variant = positional.length > 3 ? positional[3] : 'doc';
      final Node node = switch (variant) {
        'plain' => await loadGlbRuntimePlain(path),
        'gltf' => await loadGlbRuntimeWithTextures(path),
        'cooked' => await realizeSceneAsync(
          cookedFileToDocument(path, flags['imgbase']!),
          bundle: FileAssetBundle(),
        ),
        _ => await loadGlbAsDocument(path),
      };
      log(
        'load mesh ($variant): ${sw.elapsedMilliseconds} ms; '
        'root transform ${_m(node.localTransform)}',
      );
      scene.add(node);
      if (flags['nearest'] == 'true') {
        log('forceNearestSampling: ${forceNearestSampling(node)} primitives');
      }
      camera = _frame(node, direction: vm.Vector3(0.6, 0.45, -1));
    case 'scene':
      final path = positional[1];
      out = positional[2];
      if (flags['nocompose'] == 'true') {
        // What happens without composeScene: realize the raw document.
        final raw = readFscene(await File(path).readAsString());
        final bare = await realizeSceneAsync(raw, bundle: FileAssetBundle());
        log('nocompose: realized ${bare.children.length} roots');
        _report(bare);
        return;
      }
      final (root, composed, _) = await loadFsceneFromFile(
        path,
        registry: flags['noplaceholders'] == 'true'
            ? defaultComponentRegistry()
            : null,
      );
      log('scene load total: ${sw.elapsedMilliseconds} ms');
      scene.add(root);
      if (flags['nearest'] == 'true') {
        log('forceNearestSampling: ${forceNearestSampling(root)} primitives');
      }
      _report(root);
      final camArg = positional.firstWhere(
        (a) => a.startsWith('cam='),
        orElse: () => '',
      );
      final camNode = positional.firstWhere(
        (a) => a.startsWith('camnode='),
        orElse: () => '',
      );
      for (final name in (flags['dump'] ?? '').split(',')) {
        if (name.isEmpty) continue;
        final n = root.getChildByName(name);
        if (n == null) {
          log('dump $name: not found');
          continue;
        }
        final t = n.globalTransform.getTranslation();
        log(
          'dump $name: world pos ${_v(t)} fwd(+z) '
          '${_v(n.globalTransform.transformed3(vm.Vector3(0, 0, 1)) - t)}',
        );
      }
      for (final spec in (flags['pose'] ?? '').split(';')) {
        if (spec.isEmpty) continue;
        // --pose=<instance node name>:<clip.glb>:<seconds>
        final parts = spec.split(':');
        final target = root.getChildByName(parts[0]);
        if (target == null) throw StateError('no node ${parts[0]}');
        final clipRoot = await loadGlbAsDocument(parts[1]);
        log('posing ${parts[0]} with ${parts[1]} at ${parts[2]} s');
        poseWithClips(
          target,
          clipRoot.parsedAnimations,
          double.parse(parts[2]),
        );
      }
      if (camNode.isNotEmpty) {
        camera = _telltaleCamera(root, camNode.substring(8));
      } else if (camArg.isNotEmpty) {
        final v = camArg.substring(4).split(',').map(double.parse).toList();
        camera = PerspectiveCamera(
          position: vm.Vector3(v[0], v[1], v[2]),
          target: vm.Vector3(v[3], v[4], v[5]),
          fovRadiansY: v[6] * vm.degrees2Radians,
          fovNear: 0.05,
          fovFar: 2000,
        );
      } else {
        camera = _frame(root, direction: vm.Vector3(0.5, 0.5, -1));
      }
      if (composed.nodes.isEmpty) throw StateError('empty scene');
    case 'rig':
      final rigPath = positional[1];
      final clipPath = positional[2];
      final seconds = double.parse(positional[3]);
      out = positional[4];
      final variant = positional.length > 5 ? positional[5] : 'doc';
      final rig = variant == 'runtime'
          ? await loadGlbRuntimeWithTextures(rigPath)
          : await loadGlbAsDocument(rigPath);
      final clipRoot = variant == 'runtime'
          ? await loadGlbRuntimeWithTextures(clipPath)
          : await loadGlbAsDocument(clipPath);
      log(
        'load rig+clip ($variant): ${sw.elapsedMilliseconds} ms; '
        'clip root has ${clipRoot.parsedAnimations.length} animations',
      );
      scene.add(rig);
      if (flags['nearest'] == 'true') {
        log('forceNearestSampling: ${forceNearestSampling(rig)} primitives');
      }
      final bindPoseBounds = _meshBounds(rig);
      if (flags['bind'] != 'true') {
        poseWithClips(rig, clipRoot.parsedAnimations, seconds);
      }
      camera = _cameraFor(
        bindPoseBounds ??
            vm.Aabb3.minMax(vm.Vector3.all(-1), vm.Vector3.all(1)),
        direction: vm.Vector3(0.0, 0.1, -1),
      );
    default:
      throw ArgumentError('unknown mode $mode');
  }

  final size = (flags['size'] ?? '1280x720').split('x').map(int.parse).toList();
  final frames = int.parse(flags['frames'] ?? '8');
  final capture = flags['capture'] ?? 'offscreen';
  sw.reset();
  final ui.Image image;
  if (capture == 'boundary') {
    image = await _captureBoundary(scene, camera, size[0], size[1], frames);
  } else {
    if (flags['norunapp'] != 'true') runApp(const _Status());
    image = await _captureOffscreen(scene, camera, size[0], size[1], frames);
  }
  log('capture ($capture, $frames frames): ${sw.elapsedMilliseconds} ms');
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await File(out).writeAsBytes(png!.buffer.asUint8List());
  final stats = await _pixelStats(image);
  log('wrote $out (${image.width}x${image.height}) $stats');
  if (flags['mem'] == 'true') log('${takeMemoryReport()}');
}

/// Binds each clip animation to [target] and seeks it to [seconds] (paused,
/// weight 1). A player normalizes by the sum of ALL its clips' weights
/// (animation_player.dart update()), so two weight-1 clips on one node would
/// each apply at 0.5. Our clip GLBs carry a pose animation and a `#root`
/// animation; the `#root` one goes on the root joint's own player instead.
void poseWithClips(Node target, List<Animation> animations, double seconds) {
  for (final animation in animations) {
    var bindTo = target;
    if (animation.name.endsWith('#root') ||
        animation.name.endsWith('#root+additive')) {
      if (flags['rootclip'] != 'true') {
        log('skip clip "${animation.name}" (pass --rootclip to apply)');
        continue;
      }
      final jointName = animation.channels.first.bindTarget.nodeName;
      bindTo = target.getChildByName(jointName) ?? target;
    }
    final clip = bindTo.createAnimationClip(animation)
      ..weight = 1
      ..loop = false
      ..seek(seconds);
    log(
      'clip "${animation.name}": ${animation.channels.length} channels, '
      'endTime ${animation.endTime.toStringAsFixed(3)} s, '
      'seek ${clip.playbackTime} on "${bindTo.name}"',
    );
  }
}

class _Status extends StatelessWidget {
  const _Status();
  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: Text('spike 2f: rendering offscreen...')),
  );
}

/// Offscreen: Scene.render draws into any dart:ui Canvas (scene.dart:1991),
/// here a PictureRecorder, so no window pixels and no Screen Recording.
Future<ui.Image> _captureOffscreen(
  Scene scene,
  Camera camera,
  int w,
  int h,
  int frames,
) async {
  ui.Image? image;
  for (var i = 0; i < frames; i++) {
    image?.dispose();
    final recorder = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final canvas = Canvas(recorder, rect);
    canvas.drawRect(rect, Paint()..color = const Color(0xFFFF00FF));
    scene.update(1 / 30);
    scene.render(camera, canvas, viewport: rect, pixelRatio: 1.0);
    final picture = recorder.endRecording();
    image = await picture.toImage(w, h);
    picture.dispose();
    // Let on-demand loads land between frames.
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  return image!;
}

/// On-screen: a SceneView inside a RepaintBoundary, read back with toImage.
Future<ui.Image> _captureBoundary(
  Scene scene,
  Camera camera,
  int w,
  int h,
  int frames,
) async {
  final key = GlobalKey();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: w.toDouble(),
            height: h.toDouble(),
            child: SceneView(scene, camera: camera),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < frames; i++) {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return boundary.toImage(pixelRatio: 1.0);
}

/// A camera placed at a telltale.camera agent node: eye = its world position,
/// looking along its local +Z or -Z (--fwd), vertical FOV from the
/// telltale.camera "Field of View" key (assumed vertical degrees; unproven).
Camera _telltaleCamera(Node root, String name) {
  final node = root.getChildByName(name);
  if (node == null) throw StateError('no node named $name');
  final m = node.globalTransform;
  final eye = m.getTranslation();
  final sign = (flags['fwd'] ?? '+z') == '-z' ? -1.0 : 1.0;
  final forward = (m.transformed3(vm.Vector3(0, 0, sign)) - eye)..normalize();
  final up = (m.transformed3(vm.Vector3(0, 1, 0)) - eye)..normalize();
  var fov = 60.0;
  for (final c in node.getComponents<ForeignComponent>()) {
    if (c.spec.type != 'telltale.camera') continue;
    final keys = c.spec.properties['keys'];
    if (keys is MapValue) {
      final f = keys.values['Field of View'];
      final s = keys.values['Field of View Scale'];
      if (f is DoubleValue) fov = f.value;
      if (s is DoubleValue) fov *= s.value;
    }
  }
  if (flags['fov'] != null) fov = double.parse(flags['fov']!);
  log(
    'telltale camera $name: eye ${_v(eye)} fwd ${_v(forward)} '
    'up ${_v(up)} fovY $fov',
  );
  return PerspectiveCamera(
    position: eye,
    target: eye + forward,
    up: up,
    fovRadiansY: fov * vm.degrees2Radians,
    fovNear: 0.05,
    fovFar: 2000,
  );
}

Camera _frame(Node node, {required vm.Vector3 direction}) {
  final bounds =
      _meshBounds(node) ??
      vm.Aabb3.minMax(vm.Vector3.all(-1), vm.Vector3.all(1));
  return _cameraFor(bounds, direction: direction);
}

Camera _cameraFor(vm.Aabb3 bounds, {required vm.Vector3 direction}) {
  log('framing bounds min ${_v(bounds.min)} max ${_v(bounds.max)}');
  final cam = PerspectiveCamera.framing(
    bounds,
    direction: direction,
    fovRadiansY: 40 * vm.degrees2Radians,
    margin: 1.0,
  );
  log('camera eye ${_v(cam.position)} target ${_v(cam.target)}');
  return cam;
}

/// World AABB over every bounded mesh node (skinned ones are unbounded in
/// combinedWorldBounds, so use each mesh's own local bounds instead).
vm.Aabb3? _meshBounds(Node root) {
  vm.Aabb3? result;
  for (final n in root.meshNodes) {
    final local = n.mesh?.localBounds;
    if (local == null) continue;
    final world = vm.Aabb3.copy(local)..transform(n.globalTransform);
    if (!world.min.x.isFinite || !world.max.x.isFinite) continue;
    if (result == null) {
      result = world;
    } else {
      result.hull(world);
    }
  }
  return result;
}

void _report(Node root) {
  var nodes = 0, meshes = 0, skinned = 0, foreign = 0;
  void walk(Node n) {
    nodes++;
    if (n.mesh != null) meshes++;
    if (n.skin != null) skinned++;
    foreign += n.getComponents<ForeignComponent>().length;
    for (final c in n.children) {
      walk(c);
    }
  }

  walk(root);
  log(
    'realized graph: $nodes nodes, $meshes mesh nodes, $skinned skinned, '
    '$foreign telltale.* ForeignComponents',
  );
}

Future<String> _pixelStats(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final b = data!.buffer.asUint8List();
  var magenta = 0, black = 0, white = 0;
  final colors = <int>{};
  for (var i = 0; i < b.length; i += 4) {
    final r = b[i], g = b[i + 1], bl = b[i + 2];
    if (r == 255 && g == 0 && bl == 255) magenta++;
    if (r < 4 && g < 4 && bl < 4) black++;
    if (r > 250 && g > 250 && bl > 250) white++;
    if (colors.length < 5000) colors.add((r << 16) | (g << 8) | bl);
  }
  final n = b.length ~/ 4;
  String pct(int x) => '${(100 * x / n).toStringAsFixed(1)}%';
  return 'pixels: magenta ${pct(magenta)}, black ${pct(black)}, '
      'white ${pct(white)}, distinct colors >= ${colors.length}';
}

String _v(vm.Vector3 v) =>
    '(${v.x.toStringAsFixed(2)}, ${v.y.toStringAsFixed(2)}, '
    '${v.z.toStringAsFixed(2)})';
String _m(vm.Matrix4 m) =>
    'diag(${m.entry(0, 0)}, ${m.entry(1, 1)}, ${m.entry(2, 2)})';
