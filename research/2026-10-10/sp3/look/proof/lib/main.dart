// SP2f render proof: renders a converted slice with flutter_scene and saves a PNG.
// See docs/superpowers/plans/2026-10-10-sp2f-render-proof.md and `usage`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide Animation;
import 'package:flutter_scene/scene.dart';

import 'src/args.dart';
import 'src/capture.dart';
import 'src/load.dart';
import 'src/look.dart';
import 'src/manifest.dart';
import 'src/paths.dart';

// print, not debugPrint: throttled lines are lost at exit().
// ignore: avoid_print
void log(String message) => print('look: $message');

var telltaleLook = false;

Future<void> main(List<String> argv) async {
  WidgetsFlutterBinding.ensureInitialized();
  final RenderArgs args;
  telltaleLook = argv.contains('--telltale');
  argv = [for (final a in argv) if (a != '--telltale') a];
  try {
    args = RenderArgs.parse(argv);
  } on UsageError catch (e) {
    log('error: $e');
    exit(64);
  }
  runZonedGuarded(
    () async {
      try {
        await render(args);
        exit(0);
      } catch (e) {
        log('error: $e');
        exit(1);
      }
    },
    (e, _) {
      log('error: $e');
      exit(1);
    },
  );
}

Future<void> render(RenderArgs a) async {
  final total = Stopwatch()..start();
  // Check every pose against the manifest before the (1–2 s) scene load.
  if (a.poses.isNotEmpty) {
    final path = joinPath(a.slice, 'manifest.json');
    final file = File(path);
    if (!file.existsSync()) throw FileSystemException('missing manifest', path);
    final manifest =
        jsonDecode(sliceText(file.readAsBytesSync())) as Map<String, Object?>;
    for (final p in a.poses) {
      final error = poseSkeletonError(manifest, p.agent, p.clip);
      if (error != null) throw StateError(error);
    }
  }
  await Scene.initializeStaticResources();
  await Scene.preload();
  final scene = Scene();
  if (telltaleLook) glbMaterialHook = collectGlbMaterials;
  final root = await loadSlice(a.scenePath, nearest: a.nearest, log: log);
  // Swap materials before mounting: MeshComponent registers render items on mount.
  if (telltaleLook) await Look(a.slice, a.scene).apply(scene, root, log: log);
  scene.add(root);
  for (final p in a.poses) {
    await pose(root, p, log: log);
  }
  final camera = cameraFromAgent(root, a.camera, log: log);
  final image = await renderOffscreen(
    scene,
    camera,
    a.width,
    a.height,
    a.frames,
  );
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final out = File(a.out);
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(png!.buffer.asUint8List());
  log(
    'wrote ${a.out} ${a.width}x${a.height} in ${total.elapsedMilliseconds} ms',
  );
}
