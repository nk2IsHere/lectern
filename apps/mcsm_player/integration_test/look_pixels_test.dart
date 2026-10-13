import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// Float textures for the shadow atlas (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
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

/// sRGB-encoded display byte of a gamma-space value (what D3D9 writes).
int byte(double v) => (v.clamp(0.0, 1.0) * 255).round();

/// GPU pixel tests of the TtMesh materials, in the real macOS app (engine and
/// build hooks as shipped): `flutter test integration_test/look_pixels_test.dart
/// -d macos` (on the toolchain image).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'TtMesh pixel tests need a GPU (--enable-impeller --enable-flutter-gpu)',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
    await loadTtLook();
  });

  gpuTexture(List<int> rgba) => Texture2D.fromPixels(
    Uint8List.fromList(rgba),
    1,
    1,
    content: TextureContent.data,
    sampling: const TextureSampling(mipmaps: false),
  ).sampledTexture!;

  /// A 2×2 plane (normal +Y, corners at (±1, 0, ±1)) seen from 4 units
  /// above; returns the centre pixel's RGBA bytes.
  Future<List<int>> centre(
    WidgetTester tester,
    void Function(PreprocessedMaterial m) setup, {
    bool empty = false,
    void Function(PreprocessedMaterial m)? over,
  }) async {
    final m = await tester.runAsync(() => loadTtMaterial(blend: false));
    setup(m!);
    final scene = Scene();
    applyTtLook(scene);
    if (!empty) {
      scene.add(Node(mesh: Mesh(PlaneGeometry(width: 2, depth: 2), m)));
    }
    // A TtMeshBlend plane 0.5 above the first one.
    if (over != null) {
      final b = await tester.runAsync(() => loadTtMaterial(blend: true));
      over(b!);
      scene.add(
        Node(
          mesh: Mesh(PlaneGeometry(width: 2, depth: 2), b),
          localTransform: Matrix4.translation(Vector3(0, 0.5, 0)),
        ),
      );
    }
    final cam = PerspectiveCamera(
      position: Vector3(0, 4, 0),
      target: Vector3.zero(),
      up: Vector3(0, 0, -1),
    );
    final bytes = await tester.runAsync(() async {
      final image = await renderOffscreen(scene, cam, 64, 64, 4);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!;
    });
    final o = (32 * 64 + 32) * 4;
    return [for (var i = 0; i < 4; i++) bytes!.getUint8(o + i)];
  }

  void expectRgb(List<int> got, List<int> want) {
    for (var i = 0; i < 3; i++) {
      expect(
        (got[i] - want[i]).abs(),
        lessThanOrEqualTo(1),
        reason: '$got vs $want',
      );
    }
  }

  testWidgets('lightmapped: (lm·s·a)² + DC, times the diffuse texel (ps 908)', (
    tester,
  ) async {
    final px = await centre(tester, (m) {
      m.parameters
        ..setTexture('diffuse_map', gpuTexture([128, 64, 32, 255]))
        ..setTexture('light_map', gpuTexture([100, 100, 100, 255]))
        ..setVec4('mode', Vector4(1, 0, 0, 0))
        ..setVec4('lm', Vector4(1.6, 0.5, 1, 0))
        ..setVec4('sh0', Vector4(0.05, 0.05, 0.05, 0));
    });
    final l = math.pow(100 / 255 * 1.6, 2) + 0.05;
    expectRgb(px, [
      byte(l * 128 / 255),
      byte(l * 64 / 255),
      byte(l * 32 / 255),
    ]);
  });

  testWidgets('vertex-lit: a point light above, wrap 0, unattenuated '
      '(c0 = 256, c1 = −256/300)', (tester) async {
    final px = await centre(tester, (m) {
      m.parameters
        ..setVec4('light_py', Vector4(0, 0, 0, 10))
        ..setVec4('light_r', Vector4(0, 0, 0, 0.5))
        ..setVec4('light_g', Vector4(0, 0, 0, 0.25))
        ..setVec4('light_min', Vector4(0, 0, 0, 256))
        ..setVec4('light_inv', Vector4(0, 0, 0, -256 / 300));
    });
    // Every corner sees the light at N·L = 10/√102; the centre interpolates.
    final ndl = 10 / math.sqrt(102);
    expectRgb(px, [byte(0.5 * ndl), byte(0.25 * ndl), 0]);
  });

  testWidgets('fog: linear in planar view depth, after lighting', (
    tester,
  ) async {
    final px = await centre(tester, (m) {
      m.parameters
        ..setVec4('sh0', Vector4(0.3, 0.3, 0.3, 0))
        ..setVec4('fog_color', Vector4(1, 0, 0, 1))
        ..setVec4('fog_params', Vector4(0, 1 / 8, 0, 0))
        ..setVec4('misc', Vector4(1, 1, 1, 0));
    });
    expectRgb(px, [byte(0.65), byte(0.15), byte(0.15)]);
  });

  testWidgets('alpha test: tex.a × vertex alpha ≤ ref is discarded', (
    tester,
  ) async {
    final bg = await centre(tester, (_) {}, empty: true);
    final cut = await centre(tester, (m) {
      m.parameters
        ..setTexture('diffuse_map', gpuTexture([255, 255, 255, 102]))
        ..setVec4('mode', Vector4(0, 0, 1, 0))
        ..setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0));
    });
    expectRgb(cut, bg);
    final kept = await centre(tester, (m) {
      m.parameters
        ..setTexture('diffuse_map', gpuTexture([255, 255, 255, 153]))
        ..setVec4('mode', Vector4(0, 0, 1, 0))
        ..setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0));
    });
    expectRgb(kept, [byte(0.5), byte(0.5), byte(0.5)]);
  });

  testWidgets('per vertex vs per pixel: a short-range light over the centre '
      'misses every corner (vertex-lit stays dark), but lights the centre '
      'pixel when skinned', (tester) async {
    void light(PreprocessedMaterial m) => m.parameters
      ..setVec4('light_py', Vector4(0, 0, 0, 0.5))
      ..setVec4('light_r', Vector4(0, 0, 0, 1))
      ..setVec4('light_g', Vector4(0, 0, 0, 1))
      ..setVec4('light_b', Vector4(0, 0, 0, 1))
      ..setVec4('light_min', Vector4(0, 0, 0, 1))
      ..setVec4('light_inv', Vector4(0, 0, 0, -1));
    final vtx = await centre(tester, light);
    expectRgb(vtx, [0, 0, 0]);
    final pix = await centre(tester, (m) {
      light(m);
      m.parameters.setVec4('mode', Vector4(0, 1, 0, 0));
    });
    // d = 0.5 → att = sat(1 − 0.5)² = 0.25; N·L = 1.
    expectRgb(pix, [byte(0.25), byte(0.25), byte(0.25)]);
  });

  testWidgets('exposure multiplies after fog (sExposure = 2^Exposure)', (
    tester,
  ) async {
    final px = await centre(tester, (m) {
      m.parameters
        ..setVec4('sh0', Vector4(0.2, 0.2, 0.2, 0))
        ..setVec4('misc', Vector4(1, 2, 0, 0));
    });
    expectRgb(px, [byte(0.4), byte(0.4), byte(0.4)]);
  });

  testWidgets('banded specular (VAR_SPECULAR_LIGHT): sat(R·L̂·A + B)² · att '
      '× light specular × sat(colour remap) × intensity, after the albedo', (
    tester,
  ) async {
    final px = await centre(tester, (m) {
      m.parameters
        ..setVec4('mode', Vector4(0, 1, 0, 0))
        ..setVec4('light_py', Vector4(0, 0, 0, 10))
        ..setVec4('light_sr', Vector4(0, 0, 0, 1))
        ..setVec4('light_sg', Vector4(0, 0, 0, 1))
        ..setVec4('light_sb', Vector4(0, 0, 0, 1))
        ..setVec4('light_min', Vector4(0, 0, 0, 256))
        ..setVec4('light_inv', Vector4(0, 0, 0, -256 / 300))
        ..setVec4('spec', Vector4(1, 0, 1, 1))
        ..setVec4('spec_color', Vector4(0.5, 0.5, 0.5, 0));
    });
    // Light and camera straight above: R = N, R·L̂ = 1, att = 1; no diffuse.
    expectRgb(px, [byte(0.5), byte(0.5), byte(0.5)]);
  });

  // A 3×3 atlas of one texel per tile: tile (0,0) and (2,0) at light depth
  // 0.2, the rest cleared to 1 (lit).
  gpu.Texture atlas() {
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      3,
      3,
      format: gpu.PixelFormat.r32Float,
    );
    final d = Float32List(9)..fillRange(0, 9, 1);
    d[0] = 0.2;
    d[2] = 0.2;
    t.overwrite(ByteData.sublistView(d));
    return t;
  }

  /// Casters' rows: every point maps to (0.5, 0.5, 0.5) of tile (tile, 0).
  gpu.Texture info(List<int> tiles) {
    final t = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      4,
      16,
      format: gpu.PixelFormat.r32g32b32a32Float,
    );
    final d = Float32List(4 * 16 * 4);
    for (final (i, tx) in tiles.indexed) {
      for (var r = 0; r < 3; r++) {
        d[(i * 4 + r) * 4 + 3] = 0.5;
      }
      d[(i * 4 + 3) * 4] = tx.toDouble();
    }
    t.overwrite(ByteData.sublistView(d));
    return t;
  }

  Future<List<int>> shadowed(
    WidgetTester tester,
    List<int> tiles, {
    bool receives = true,
  }) => centre(tester, (m) {
    final nearest = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.nearest,
      magFilter: gpu.MinMagFilter.nearest,
    );
    m.parameters
      ..setTexture('tt_shadow_atlas', atlas(), sampler: nearest)
      ..setTexture('tt_shadow_info', info(tiles), sampler: nearest)
      ..setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0))
      // casters, receives, light intensity, doublesided
      ..setVec4(
        'shadow',
        Vector4(tiles.length.toDouble(), receives ? 1 : 0, 0.6, 0),
      )
      // toward the light (Telltale frame), material shadow intensity
      ..setVec4('shadow_light', Vector4(0, 1, 0, 1))
      ..setVec4('shadow_color', Vector4(0, 0, 0, 0));
  });

  testWidgets('shadow receivers (effect 48 forward): a caster whose map is '
      'nearer the light darkens by intensity × N·L; a cleared map is lit; '
      'casters combine by MAX; a non-receiver is untouched', (tester) async {
    expectRgb(await shadowed(tester, [0]), [byte(0.2), byte(0.2), byte(0.2)]);
    expectRgb(await shadowed(tester, [1]), [byte(0.5), byte(0.5), byte(0.5)]);
    // MAX, not 1 − (1 − 0.6)²: 0.5·0.4, not 0.5·0.16.
    expectRgb(await shadowed(tester, [0, 2]), [
      byte(0.2),
      byte(0.2),
      byte(0.2),
    ]);
    expectRgb(await shadowed(tester, [0], receives: false), [
      byte(0.5),
      byte(0.5),
      byte(0.5),
    ]);
  });

  // GameApp.exe blends in display (gamma) space: Gamma Correct is false and
  // the back buffer holds gamma values (SrcAlpha/InvSrcAlpha, 0x4f67a0). The
  // block-break crack (alpha 0.7, dark) over a mid-grey block.
  testWidgets('alpha blending happens in display space (the crack overlay)', (
    tester,
  ) async {
    final px = await centre(
      tester,
      (m) => m.parameters.setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0)),
      over: (b) => b.parameters
        ..setTexture('diffuse_map', gpuTexture([255, 255, 255, 179]))
        ..setVec4('sh0', Vector4(0.065, 0.065, 0.065, 0)),
    );
    final a = 179 / 255;
    final v = a * 0.065 + (1 - a) * 0.5;
    expectRgb(px, [byte(v), byte(v), byte(v)]);
  });

  testWidgets('the blend material loads', (tester) async {
    final m = await tester.runAsync(() => loadTtMaterial(blend: true));
    expect(m, isA<PreprocessedMaterial>());
  });
}
