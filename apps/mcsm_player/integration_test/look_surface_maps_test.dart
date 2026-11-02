import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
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

/// GPU tests of S1's environment and normal maps in TtMesh and of the
/// type-6 projector pass (TtGoboColor) with a synthetic gobo texture, in the
/// macOS app: `flutter test integration_test/look_surface_maps_test.dart -d
/// macos`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test('needs a GPU', () => markTestSkipped('no Impeller GPU context'));
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
    await loadTtLook();
  });

  gpu.Texture texture(int w, int h, List<int> rgba) => Texture2D.fromPixels(
    Uint8List.fromList(rgba),
    w,
    h,
    content: TextureContent.data,
    sampling: const TextureSampling(mipmaps: false),
  ).sampledTexture!;

  final nearest = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );

  /// A 2×2 plane at y = 0 facing +Y with tangent +X (w = 1).
  Geometry plane() => MeshGeometry.fromArrays(
    positions: Float32List.fromList([
      -1, 0, -1, 1, 0, -1, -1, 0, 1, 1, 0, 1, //
    ]),
    normals: Float32List.fromList([0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0]),
    texCoords: Float32List.fromList([0, 0, 1, 0, 0, 1, 1, 1]),
    tangents: Float32List.fromList([
      1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1, //
    ]),
    indices: [2, 3, 1, 2, 1, 0],
  );

  /// The plane seen from 4 units above; the RGBA bytes at [px], [py] of a
  /// 64×64 frame.
  Future<List<List<int>>> render(
    WidgetTester tester,
    void Function(PreprocessedMaterial m) setup, {
    Future<void> Function(Scene s)? extra,
    List<(int, int)> at = const [(32, 32)],
  }) async {
    final m = await tester.runAsync(() => loadTtMaterial(blend: false));
    setup(m!);
    final scene = Scene();
    applyTtLook(scene);
    scene.add(Node(mesh: Mesh(plane(), m)));
    if (extra != null) await tester.runAsync(() => extra(scene));
    final cam = PerspectiveCamera(
      position: Vector3(0, 4, 0),
      target: Vector3.zero(),
      up: Vector3(0, 0, -1),
    );
    final bytes = await tester.runAsync(() async {
      final image = await renderOffscreen(scene, cam, 64, 64, 4);
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    });
    return [
      for (final (x, y) in at)
        [for (var i = 0; i < 4; i++) bytes!.getUint8((y * 64 + x) * 4 + i)],
    ];
  }

  void expectRgb(List<int> got, List<int> want, [String what = '']) {
    for (var i = 0; i < 3; i++) {
      expect(
        (got[i] - want[i]).abs(),
        lessThanOrEqualTo(1),
        reason: '$what $got vs $want',
      );
    }
  }

  testWidgets('ENV_TEXTURE: env(R.xy·(0.5, −0.5) + 0.5).rgb × env(uv).a × '
      'sMaterialSpecularIntensity, added to the lit colour (ps 655)', (
    tester,
  ) async {
    // Seen straight from above, R = +Y: the map's top row.
    final env = texture(1, 2, [200, 100, 50, 255, 0, 0, 255, 255]);
    final px = await render(tester, (m) {
      m.parameters
        ..setVec4('sh0', Vector4(0.2, 0.2, 0.2, 0))
        ..setVec4('aux', Vector4(1, 0, 0, 0))
        ..setVec4('spec', Vector4(1, 0, 0.5, 0))
        ..setTexture('aux_map', env, sampler: nearest);
    });
    expectRgb(px[0], [
      byte(0.2 + 200 / 255 * 0.5),
      byte(0.2 + 100 / 255 * 0.5),
      byte(0.2 + 50 / 255 * 0.5),
    ]);
  });

  testWidgets('BUMP_TEXTURE: the lights take the bumped normal (T/√2 row), '
      'the specular × the map\'s red (ps 295/299)', (tester) async {
    // A light straight above, wrap 0, unattenuated.
    void light(PreprocessedMaterial m) => m.parameters
      ..setVec4('mode', Vector4(0, 1, 0, 0))
      ..setVec4('light_py', Vector4(0, 0, 0, 10))
      ..setVec4('light_r', Vector4(0, 0, 0, 1))
      ..setVec4('light_g', Vector4(0, 0, 0, 1))
      ..setVec4('light_b', Vector4(0, 0, 0, 1))
      ..setVec4('light_min', Vector4(0, 0, 0, 256))
      ..setVec4('light_inv', Vector4(0, 0, 0, -256 / 300));
    // (r, g, b = z, a) = (1, 1, 1, 0.5) with depth 1: n ∝ T/√2 + N, so
    // N·L = 1/√1.5.
    final tilt = texture(1, 1, [255, 255, 255, 128]);
    final a = await render(tester, (m) {
      light(m);
      m.parameters
        ..setVec4('aux', Vector4(0, 1, 1, 0))
        ..setTexture('aux_map', tilt, sampler: nearest);
    });
    final b = 128 / 255 * 2 - 1; // the alpha's small step
    final n = bumpedNormal(
      normal: Vector3(0, 1, 0),
      tangent: Vector3(1, 0, 0),
      sign: 1,
      texel: Vector4(1, 1, 1, 128 / 255),
      depth: 1,
    );
    expect(b.abs(), lessThan(0.01));
    expectRgb(a[0], [byte(n.y), byte(n.y), byte(n.y)], 'tilted');
    expect(n.y, closeTo(1 / math.sqrt(1.5), 0.01));
    // A flat texel with red 0.5: the specular term halves.
    final flat = texture(1, 1, [128, 255, 128, 128]);
    final s = await render(tester, (m) {
      light(m);
      m.parameters
        ..setVec4('diffuse_color', Vector4(0, 0, 0, 1))
        ..setVec4('aux', Vector4(0, 1, 1, 0))
        ..setVec4('light_sr', Vector4(0, 0, 0, 1))
        ..setVec4('light_sg', Vector4(0, 0, 0, 1))
        ..setVec4('light_sb', Vector4(0, 0, 0, 1))
        ..setVec4('spec', Vector4(1, 0, 1, 1))
        ..setVec4('spec_color', Vector4(1, 1, 1, 0))
        ..setTexture('aux_map', flat, sampler: nearest);
    });
    expectRgb(s[0], [byte(128 / 255), byte(128 / 255), byte(128 / 255)]);
  });

  testWidgets('Gobo Color (type 6, ps 5633): a synthetic gobo multiplies the '
      'display colour inside the projector\'s square frustum; outside, the '
      'gutter (1) leaves it', (tester) async {
    final l = TtLight(
      name: 'synthetic_gobo',
      type: 6,
      groups: {'g'},
      color: Vector4(1, 1, 1, 1),
      colorDark: Vector4(0, 0, 0, 1),
      intensity: 1,
      dimmer: 1,
      colorCorrection: 0,
      diffuseIntensity: 1,
      specularIntensity: 1,
      minDistance: 0,
      maxDistance: 10,
      wrap: 0,
      on: true,
      dynamicOnLightmap: false,
      keyLight: false,
      spotTexture: 'synthetic.d3dtx',
      spotOuterRadius: 30,
      spotAlphaMode: 6,
    );
    // 3 above the plane looking down (+Z → −Y): the 30° frustum covers
    // |x|, |z| ≤ 3·tan 15° ≈ 0.8 of the plane's ±1.
    l
      ..position = Vector3(0, 3, 0)
      ..rotation = Quaternion(
        math.sin(math.pi / 4),
        0,
        0,
        math.cos(math.pi / 4),
      );
    final gobo = texture(1, 1, [255, 128, 0, 255]);
    // The centre and a pixel on the plane near its corner (x, z ≈ 0.95).
    const at = [(32, 32), (32 + 18, 32 + 18)];
    final px = await render(
      tester,
      (m) => m.parameters.setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0)),
      extra: (s) async => s.addRenderPass(await TtGoboColor.load(l, gobo)),
      at: at,
    );
    final d = byte(0.5) / 255;
    expectRgb(px[0], [byte(d), byte(d * 128 / 255), 0], 'inside');
    expectRgb(px[1], [byte(0.5), byte(0.5), byte(0.5)], 'outside');
  });
}
