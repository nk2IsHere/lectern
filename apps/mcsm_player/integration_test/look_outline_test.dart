import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show renderOffscreen;
import 'package:vector_math/vector_math.dart';

bool gpuAvailable() {
  try {
    Scene();
    return true;
  } catch (_) {
    return false;
  }
}

final slice =
    Platform.environment['MCSM_SLICE'] ??
    '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';

/// The outline hull end to end (research/2026-10-11/sp3g/REPORT-outline.txt
/// §2.4, §5), in the macOS app:
/// `flutter test integration_test/look_outline_test.dart -d macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'outline tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
  });

  const w = 1920, h = 1080;
  final camera = PerspectiveCamera(
    position: Vector3.zero(),
    target: Vector3(0, 0, 1),
    up: Vector3(0, 1, 0),
    fovRadiansY: 40 * math.pi / 180,
    fovNear: 0.25,
    fovFar: 600,
  );
  final p11 = 1 / math.tan(20 * math.pi / 180), p00 = p11 / (w / h);
  // S1's outlined materials: size 0.8, MinZ 2, MaxZ 5, black.
  final mat = OutlineMaterial(
    color: Vector4(0, 0, 0, 1),
    invertColor: Vector4(0, 0, 0, 1),
    size: 0.8,
    minZ: 2,
    maxZ: 5,
  );

  UnlitMaterial white() => UnlitMaterial()..baseColorFactor = Vector4.all(1);

  Scene sceneOf(List<Node> nodes) {
    final s = Scene()
      ..toneMapping = ToneMappingMode.linear
      ..exposure = 1
      ..environment = EnvironmentMap.empty()
      ..antiAliasingMode = AntiAliasingMode.none;
    // A white backdrop far behind.
    s.add(
      Node(
        name: 'backdrop',
        localTransform: Matrix4.translation(Vector3(0, 0, 80)),
        mesh: Mesh(CuboidGeometry(Vector3(400, 400, 0.1)), white()),
      ),
    );
    for (final n in nodes) {
      s.add(n);
    }
    return s;
  }

  Future<ByteData> render(WidgetTester tester, Scene scene, Camera cam) async =>
      (await tester.runAsync(() async {
        final image = await renderOffscreen(scene, cam, w, h, 2);
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      }))!;

  int lum(ByteData b, int x, int y) => b.getUint8((y * w + x) * 4);

  /// A white box 1 deep whose front face is at view depth [d] and whose front
  /// edges land at x = 719.75 and 1200.25 on the centre row (a quarter pixel
  /// off the pixel boundaries, so coverage doesn't hinge on rounding), and
  /// its hull. Deep enough that the side faces reach inward past the push
  /// (a thin slab's side faces leave a gap at the silhouette).
  Future<(Scene, PreprocessedMaterial)> slab(
    WidgetTester tester,
    double d, {
    bool drawn = true,
  }) async {
    final xe = (2 * 1200.25 / w - 1) * d / p00;
    final geom = CuboidGeometry(Vector3(2 * xe, 1, 1));
    final hull = (await tester.runAsync(
      () => loadTtOutline(blend: false, doubleSided: false),
    ))!;
    setOutlineBuffer(hull, outlineBuffer(mat), drawn: drawn);
    setOutlineCamera(hull, camera, w / h);
    final at = Matrix4.translation(Vector3(0, 0, d + 0.5));
    return (
      sceneOf([
        Node(name: 'slab', localTransform: at, mesh: Mesh(geom, white())),
        Node(name: 'hull', localTransform: at, mesh: Mesh(geom, hull)),
      ]),
      hull,
    );
  }

  /// The dark run on the centre row starting near pixel 1200.
  (int, int) band(ByteData b) {
    var x = 1150;
    while (x < 1300 && lum(b, x, h ~/ 2) > 128) {
      x++;
    }
    final start = x;
    while (x < 1300 && lum(b, x, h ~/ 2) <= 128) {
      x++;
    }
    return (start, x - start);
  }

  for (final (d, px) in [(10.0, 3.5603), (3.0, 5.9338)]) {
    testWidgets(
      'a hull at view depth $d draws a band of ${px.toStringAsFixed(2)} '
      'px beyond the silhouette at 1080p (T1)',
      (tester) async {
        final (scene, _) = await slab(tester, d);
        final (start, run) = band(await render(tester, scene, camera));
        expect(start, inInclusiveRange(1199, 1201));
        expect(run, px.round(), reason: 'run from $start');
      },
    );
  }

  testWidgets('Render Toon Outline false (not drawn) leaves no band (T5)', (
    tester,
  ) async {
    final (scene, _) = await slab(tester, 10, drawn: false);
    final (_, run) = band(await render(tester, scene, camera));
    expect(run, 0);
  });

  testWidgets('the creeper\'s hull follows its skin: with the head moved, '
      'every outline pixel stays next to the mesh (Review Focus 4)', (
    tester,
  ) async {
    final glb = File('$slice/rigs/skM0_creeper.glb');
    if (!glb.existsSync()) {
      markTestSkipped('no slice at $slice');
      return;
    }
    final root = (await tester.runAsync(
      () => Node.fromGlbBytes(glb.readAsBytesSync()),
    ))!;
    final hull = (await tester.runAsync(
      () => loadTtOutline(blend: false, doubleSided: false),
    ))!;
    setOutlineBuffer(hull, outlineBuffer(mat), drawn: true);
    var hulls = 0;
    Node? head;
    void walk(Node n) {
      if (n.name == 'head' || n.name == symbolOf('head')) head ??= n;
      for (final p in n.mesh?.primitives ?? const <MeshPrimitive>[]) {
        if (p.material.name.endsWith('#hull')) {
          p.material = hull;
          hulls++;
        } else {
          p.material = UnlitMaterial()..baseColorFactor = Vector4(1, 0, 0, 1);
        }
      }
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(root);
    expect(hulls, 5);
    expect(head, isNotNull);
    // The creeper ~8 units in front (the band is 3.56 px there).
    root.localTransform = Matrix4.translation(Vector3(0, -1, 8));
    setOutlineCamera(hull, camera, w / h);
    final scene = sceneOf([root]);
    bool isRed(ByteData b, int i) =>
        b.getUint8(i * 4) > 200 && b.getUint8(i * 4 + 1) < 64;
    Set<int> reds(ByteData b) => {
      for (var i = 0; i < w * h; i++)
        if (isRed(b, i)) i,
    };
    final before = reds(await render(tester, scene, camera));
    head!.localTransform =
        Matrix4.translation(Vector3(1.2, 0, 0)) * head!.localTransform;
    final b = await render(tester, scene, camera);
    final red = reds(b);
    expect(red.difference(before).length, greaterThan(500), reason: 'posed');
    final dark = [
      for (var i = 0; i < w * h; i++)
        if (b.getUint8(i * 4) < 64 &&
            b.getUint8(i * 4 + 1) < 64 &&
            b.getUint8(i * 4 + 2) < 64)
          i,
    ];
    expect(dark, isNotEmpty);
    // A hull left at the bind pose would band the head's old place, far
    // from any mesh pixel.
    var far = 0;
    for (final i in dark) {
      final x = i % w, y = i ~/ w;
      var near = false;
      for (var dy = -6; dy <= 6 && !near; dy++) {
        for (var dx = -6; dx <= 6 && !near; dx++) {
          final xx = x + dx, yy = y + dy;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          near = red.contains(yy * w + xx);
        }
      }
      if (!near) far++;
    }
    expect(far, 0);
  });
}
