// Spike 2f (hook variant): the build-hook path. `dart run flutter_scene:init`
// installed hook/build.dart (buildScenes), which cooks every .glb/.fscene
// under assets/ into flutter_scene_generated/*.fsceneb. Load by source path
// with loadScene, render offscreen, save a PNG, exit.
//
//   spike2f_hook <sourcePath> <out.png> [remap]
// `remap` passes a bundle that maps the GLBs' `../textures/x.png` image keys
// onto the bundled `assets/slice/textures/x.png`.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Animation;
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

void log(String m) {
  // ignore: avoid_print
  print('[hook] $m');
}

class RemapBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    const prefix = '../textures/';
    if (key.startsWith(prefix)) {
      final mapped = 'assets/slice/textures/${key.substring(prefix.length)}';
      return rootBundle.load(mapped);
    }
    return rootBundle.load(key);
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  runZonedGuarded(
    () async {
      try {
        await run(args);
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

Future<void> run(List<String> args) async {
  await Scene.initializeStaticResources();
  await Scene.preload();
  final sw = Stopwatch()..start();
  final root = await loadScene(
    args[0],
    bundle: args.length > 2 && args[2] == 'remap' ? RemapBundle() : null,
  );
  log(
    'loadScene(${args[0]}): ${sw.elapsedMilliseconds} ms, '
    'root transform diag(${root.localTransform.entry(0, 0)}, '
    '${root.localTransform.entry(1, 1)}, ${root.localTransform.entry(2, 2)})',
  );
  final scene = Scene()..add(root);
  final camera = PerspectiveCamera(
    position: vm.Vector3(14, 16, -22),
    target: vm.Vector3(0, 6, 0),
    fovRadiansY: 40 * vm.degrees2Radians,
  );
  const w = 1280, h = 720;
  ui.Image? image;
  for (var i = 0; i < 8; i++) {
    image?.dispose();
    final recorder = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final canvas = Canvas(recorder, rect)
      ..drawRect(rect, Paint()..color = const Color(0xFFFF00FF));
    scene.render(camera, canvas, viewport: rect, pixelRatio: 1);
    final picture = recorder.endRecording();
    image = await picture.toImage(w, h);
    picture.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  final png = await image!.toByteData(format: ui.ImageByteFormat.png);
  await File(args[1]).writeAsBytes(png!.buffer.asUint8List());
  log('wrote ${args[1]}');
}
