import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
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

/// TtGlow end to end on research/2026-10-11/sp3g/REPORT-glow.txt §6.2's
/// 64×32 cases, in the macOS app:
/// `flutter test integration_test/look_glow_test.dart -d macos`.
/// Unlit quads give the display colour C byte for byte; the pass gets each
/// quad's g.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'TtGlow tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
  });

  double toLinear(int byte) {
    final c = byte / 255;
    return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4) * 1;
  }

  /// A quad over pixels [x, x + w) × [y, y + h) of the 64×32 view, showing
  /// display bytes [rgb]; [layer] lifts it toward the camera.
  (Node, UnlitMaterial) quad(
    int x,
    int y,
    int w,
    int h,
    List<int> rgb, {
    double layer = 1,
  }) {
    final m = UnlitMaterial()
      ..baseColorFactor = Vector4(
        toLinear(rgb[0]),
        toLinear(rgb[1]),
        toLinear(rgb[2]),
        1,
      );
    // Seen from +Y with up −Z: screen right is −X, screen down is +Z.
    final node = Node(
      name: 'q$x.$y',
      localTransform: Matrix4.translation(
        Vector3(32 - (x + w / 2), layer, (y + h / 2) - 16),
      ),
      mesh: Mesh(PlaneGeometry(width: w.toDouble(), depth: h.toDouble()), m),
    );
    return (node, m);
  }

  final camera = OrthographicCamera(
    projection: OrthographicProjection.bounds(
      left: -32,
      right: 32,
      bottom: -16,
      top: 16,
    ),
    position: Vector3(0, 10, 0),
    target: Vector3.zero(),
    up: Vector3(0, 0, -1),
  );

  Scene sceneOf(List<Node> nodes) {
    final s = Scene()
      ..toneMapping = ToneMappingMode.linear
      ..exposure = 1
      ..environment = EnvironmentMap.empty()
      ..antiAliasingMode = AntiAliasingMode.none;
    for (final n in nodes) {
      s.add(n);
    }
    return s;
  }

  Future<ByteData> render(WidgetTester tester, Scene scene) async =>
      (await tester.runAsync(() async {
        final image = await renderOffscreen(scene, camera, 64, 32, 3);
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      }))!;

  List<int> at(ByteData b, int x, int y) => [
    for (var c = 0; c < 3; c++) b.getUint8((y * 64 + x) * 4 + c),
  ];

  Matcher near(List<int> want) => predicate<List<int>>(
    (got) => [
      for (var c = 0; c < 3; c++) (got[c] - want[c]).abs() <= 1,
    ].every((ok) => ok),
    'within ±1 of $want',
  );

  /// Case A (black) or B (sky with a 2×2 C = (4, 2, .5) → display
  /// (255, 255, 128), G = 1), each with the 6×6 C = (1, .843, .29), G = .25
  /// square at x 20–25, y 12–17.
  Future<(Scene, TtGlow)> build(
    WidgetTester tester, {
    required bool sky,
  }) async {
    final (bg, _) = quad(
      0,
      0,
      64,
      32,
      sky ? [183, 165, 255] : [0, 0, 0],
      layer: 0,
    );
    final (sun, sunM) = quad(20, 12, 6, 6, [255, 215, 74]);
    final nodes = [bg, sun];
    final scene = sceneOf(nodes);
    final glow = (await tester.runAsync(() => TtGlow.load(scene)))!;
    glow.glow[sunM] = .25;
    if (sky) {
      final (hot, hotM) = quad(50, 4, 2, 2, [255, 255, 128]);
      scene.add(hot);
      glow.glow[hotM] = 1;
    }
    scene.addRenderPass(glow);
    return (scene, glow);
  }

  testWidgets('case A (black): the square brightens and haloes (§6.2)', (
    tester,
  ) async {
    final (scene, glow) = await build(tester, sky: false);
    glow.enabled = false;
    final off = await render(tester, scene);
    // The quads land where §6.2 puts them.
    expect(at(off, 22, 14), near([255, 215, 74]));
    expect(at(off, 22, 11), [0, 0, 0]);
    glow.enabled = true;
    final on = await render(tester, scene);
    expect(at(on, 22, 14), near([255, 255, 94]));
    expect(at(on, 22, 11), near([5, 5, 2]));
  });

  testWidgets('case B (sky): the halo over the sky (§6.2)', (tester) async {
    final (scene, _) = await build(tester, sky: true);
    final on = await render(tester, scene);
    expect(at(on, 22, 11), near([188, 169, 255]));
  });

  testWidgets('a disabled glow leaves the frame unchanged (Review Focus 3)', (
    tester,
  ) async {
    final (scene, glow) = await build(tester, sky: true);
    final plain = sceneOf([
      quad(0, 0, 64, 32, [183, 165, 255], layer: 0).$1,
      quad(20, 12, 6, 6, [255, 215, 74]).$1,
      quad(50, 4, 2, 2, [255, 255, 128]).$1,
    ]);
    final reference = await render(tester, plain);
    glow.enabled = false;
    final off = await render(tester, scene);
    expect(
      off.buffer.asUint8List(),
      orderedEquals(reference.buffer.asUint8List()),
    );
  });
}
