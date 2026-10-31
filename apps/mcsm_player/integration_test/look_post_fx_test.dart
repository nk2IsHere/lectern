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

int byte(double v) => (v.clamp(0.0, 1.0) * 255).round();

/// The scene post keys on the GPU (research/2026-10-14/postfx): FX Color in
/// TtMesh (VAR_COLOR_CORRECTION) and the FX_PostColor pass, against
/// mcsm_look's maths, in the macOS app:
/// `flutter test integration_test/look_post_fx_test.dart -d macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'post FX tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
    await loadTtLook();
  });

  void expectRgb(List<int> got, List<int> want, [String what = '']) {
    for (var i = 0; i < 3; i++) {
      expect(
        (got[i] - want[i]).abs(),
        lessThanOrEqualTo(1),
        reason: '$what $got vs $want',
      );
    }
  }

  /// A TtMesh plane seen from above; the centre pixel's bytes.
  Future<List<int>> meshCentre(
    WidgetTester tester,
    void Function(PreprocessedMaterial m) setup,
  ) async {
    final m = await tester.runAsync(() => loadTtMaterial(blend: false));
    setup(m!);
    final scene = Scene();
    applyTtLook(scene);
    scene.add(Node(mesh: Mesh(PlaneGeometry(width: 2, depth: 2), m)));
    final cam = PerspectiveCamera(
      position: Vector3(0, 4, 0),
      target: Vector3.zero(),
      up: Vector3(0, 0, -1),
    );
    final bytes = await tester.runAsync(() async {
      final image = await renderOffscreen(scene, cam, 64, 64, 4);
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    });
    final o = (32 * 64 + 32) * 4;
    return [for (var i = 0; i < 4; i++) bytes!.getUint8(o + i)];
  }

  final night = Vector4(0.098039, 0.2, 0.419608, 0.8);

  testWidgets('FX Color: the light term\'s alpha exempts (sh0.w, Render Color '
      'Correction), unclamped; a zero plane is the variant\'s absence', (
    tester,
  ) async {
    for (final (shW, ambW) in [
      (0.0, 0.0),
      (0.5, 0.0),
      (1.0, 0.25),
      (0.0, 1.0),
    ]) {
      final px = await meshCentre(tester, (m) {
        m.parameters
          ..setVec4('sh0', Vector4(0.6, 0.5, 0.3, shW))
          ..setVec4('ambient_color', Vector4(0, 0, 0, ambW))
          ..setVec4('color_plane', night);
      });
      final c = colorCorrect(Vector3(0.6, 0.5, 0.3), shW + ambW, night);
      expectRgb(px, [byte(c.x), byte(c.y), byte(c.z)], 'w ${shW + ambW}');
    }
    final off = await meshCentre(tester, (m) {
      m.parameters.setVec4('sh0', Vector4(0.6, 0.5, 0.3, 0));
    });
    expectRgb(off, [byte(0.6), byte(0.5), byte(0.3)]);
  });

  testWidgets('FX Color runs after fog, before exposure (ps 30)', (
    tester,
  ) async {
    final px = await meshCentre(tester, (m) {
      m.parameters
        ..setVec4('sh0', Vector4(0.3, 0.3, 0.3, 0))
        ..setVec4('fog_color', Vector4(1, 0, 0, 1))
        ..setVec4('fog_params', Vector4(0, 1 / 8, 0, 0))
        ..setVec4('misc', Vector4(1, 2, 1, 0))
        ..setVec4('color_plane', night);
    });
    // Fog at view depth 4 of 8: (0.65, 0.15, 0.15), then FX Color, then ×2.
    final c = colorCorrect(Vector3(0.65, 0.15, 0.15), 0, night) * 2.0;
    expectRgb(px, [byte(c.x), byte(c.y), byte(c.z)]);
  });

  // FX_PostColor on a 64×32 grid of 8×8 unlit quads (display bytes in).
  const colors = [
    [51, 102, 153],
    [230, 204, 26],
    [13, 5, 77],
    [255, 255, 255],
    [179, 89, 128],
    [0, 0, 0],
    [128, 128, 128],
    [200, 40, 90],
  ];

  Scene grid() {
    final s = Scene()..antiAliasingMode = AntiAliasingMode.none;
    applyTtLook(s);
    for (var i = 0; i < 32; i++) {
      final x = (i % 8) * 8, y = (i ~/ 8) * 8;
      final rgb = colors[(i * 3) % colors.length];
      final m = UnlitMaterial()
        ..baseColorFactor = Vector4(
          rgb[0] / 255,
          rgb[1] / 255,
          rgb[2] / 255,
          1,
        );
      s.add(
        Node(
          localTransform: Matrix4.translation(
            Vector3(32 - (x + 4), 0, (y + 4) - 16),
          ),
          mesh: Mesh(PlaneGeometry(width: 8, depth: 8), m),
        ),
      );
    }
    return s;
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

  PostKeys keys(String scene) => switch (scene) {
    'wilderness' => PostKeys(
      tonemapEnabled: true,
      tonemapIntensity: 1,
      tonemapBlack: 0.02,
      tonemapWhite: 0.806,
      rgbEnabled: true,
      rgbPivot: Vector3.all(0.5),
      rgbShoulder: Vector3.all(0.3),
      rgbToe: Vector3.all(0.7),
      rgbNegative: const [false, false, true],
      vignetteEnabled: true,
      vignetteFalloff: 2,
      vignetteCorners: 0.75,
    ),
    'theNetherArrival' => PostKeys(
      tonemapEnabled: true,
      tonemapIntensity: 2,
      tonemapBlack: 0.02,
      rgbEnabled: true,
      rgbPivot: Vector3.all(0.5),
      rgbShoulder: Vector3.all(0.4),
      rgbToe: Vector3.all(0.6),
      rgbNegative: const [false, false, true],
      vignetteEnabled: true,
      vignetteFalloff: 0.65,
      vignetteCenter: -0.3,
    ),
    // Type 2 (POST_TONEMAP_FILMIC): Ep106 adv_creepyMansionSwampTile and
    // Ep103 adv_theEndMansion (with levels).
    'swampTile' => PostKeys(
      tonemapEnabled: true,
      tonemapType: 2,
      filmicPivot: 0.2,
      filmicShoulder: 0.5,
      filmicToe: 0.7,
      vignetteEnabled: true,
      vignetteFalloff: 2,
      vignetteCorners: 0.75,
    ),
    'theEndMansion' => PostKeys(
      tonemapEnabled: true,
      tonemapType: 2,
      filmicShoulder: 0.15,
      levelsEnabled: true,
      levelsBlack: -0.025,
      levelsWhite: 0.95,
      vignetteEnabled: true,
      vignetteFalloff: 2,
      vignetteCorners: 0.75,
    ),
    _ => PostKeys(levelsEnabled: true, levelsBlack: -5),
  };

  for (final name in [
    'wilderness',
    'theNetherArrival',
    'theEndLevels',
    'swampTile',
    'theEndMansion',
  ]) {
    testWidgets('FX_PostColor $name: every pixel within ±1 byte of '
        'PostColor.apply', (tester) async {
      final scene = grid();
      final post = PostColor.of(keys(name));
      ttPostColorOf(scene)!.set(post);
      final b = (await tester.runAsync(() async {
        final image = await renderOffscreen(scene, camera, 64, 32, 3);
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      }))!;
      var worst = 0;
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 64; x++) {
          final i = (y ~/ 8) * 8 + x ~/ 8;
          final rgb = colors[(i * 3) % colors.length];
          final want = post.apply(
            Vector3(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255),
            (x + 0.5) / 64,
            (y + 0.5) / 32,
          );
          final o = (y * 64 + x) * 4;
          final got = [for (var c = 0; c < 3; c++) b.getUint8(o + c)];
          final w = [byte(want.x), byte(want.y), byte(want.z)];
          for (var c = 0; c < 3; c++) {
            final d = (got[c] - w[c]).abs();
            if (d > worst) worst = d;
          }
          expectRgb(got, w, '($x, $y)');
        }
      }
      // ignore: avoid_print
      print('$name: worst byte error $worst');
    });
  }

  testWidgets('FX_PostColor off: the image is untouched', (tester) async {
    final scene = grid();
    ttPostColorOf(scene)!.set(null);
    final b = (await tester.runAsync(() async {
      final image = await renderOffscreen(scene, camera, 64, 32, 3);
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    }))!;
    final rgb = colors[0];
    expectRgb([for (var c = 0; c < 3; c++) b.getUint8(c + 4 * 3)], rgb);
  });
}
