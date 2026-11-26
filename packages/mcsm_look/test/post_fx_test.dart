import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'lighting_test.dart' show light;
import 'support/post_vectors.dart';

// Scene post-effect keys: FX_PostColor (its features, BufferPost constants
// and RGB curves, ps 4072–4149) and FX Color (VAR_COLOR_CORRECTION, ps
// 22/30/918/4007); formats/telltale/visual/post.md "FX_PostColor".
// Expected values come from an independent Python reference.
void main() {
  PostColor post(String scene) =>
      PostColor.of(PostKeys.read((k) => postScenes[scene]![k]));

  for (final MapEntry(key: name, value: v) in postVectors.entries) {
    test('$name: features, BufferPost constants and the pass on samples', () {
      final p = post(name);
      expect({
        if (p.tonemap) 'POST_TONEMAP',
        if (p.tonemapIntensity) 'POST_TONEMAP_INTENSITY',
        if (p.tonemapFilmic) 'POST_TONEMAP_FILMIC',
        if (p.tonemapRgb) 'POST_TONEMAP_RGB',
        if (p.levels) 'POST_LEVELS',
        if (p.vignette) 'POST_VIGNETTE_TINT',
      }, v.features.toSet());
      for (var i = 0; i < 4; i++) {
        expect(p.tonemapParams[i], closeTo(v.tonemap[i], 1e-6), reason: 'P$i');
      }
      for (var c = 0; c < 3; c++) {
        for (var i = 0; i < 4; i++) {
          expect(p.rgb[c].toe[i], closeTo(v.toe[c][i], 1e-6));
          expect(p.rgb[c].shoulder[i], closeTo(v.shoulder[c][i], 1e-6));
        }
        expect(p.rgb[c].cutoff, closeTo(v.cutoff[c], 1e-6));
      }
      expect(p.levelScalar, closeTo(v.levels[0], 1e-6));
      expect(p.levelAdder, closeTo(v.levels[1], 1e-6));
      expect(p.levelIntensity, closeTo(v.levels[2], 1e-6));
      expect(p.vignetteStart, closeTo(v.vignette[0], 1e-6));
      expect(p.vignetteRange, closeTo(v.vignette[1], 1e-6));
      expect(p.vignetteFalloff, closeTo(v.vignette[2], 1e-6));
      for (final (uv, c, out) in v.samples) {
        final r = p.apply(Vector3(c[0], c[1], c[2]), uv[0], uv[1]);
        for (var i = 0; i < 3; i++) {
          expect(r[i], closeTo(out[i], 1e-6), reason: '$uv $c ch$i');
        }
      }
    });
  }

  test('a filmic RGB curve meets its pivot value at the cutoff and reaches '
      '1 at the white point, both signs', () {
    for (final negative in [false, true]) {
      final c = FilmicCurve.fromKeys(
        black: 0.02,
        white: 0.9,
        pivot: 0.4,
        shoulder: 0.3,
        toe: 0.7,
        negative: negative,
      );
      expect(c.eval(0.02, 10), closeTo(0, 1e-6));
      expect(c.eval(0.9, 10), closeTo(1, 1e-6));
      final below = c.eval(0.4 - 1e-7, 10), above = c.eval(0.4, 10);
      expect(below, closeTo(above, 1e-5));
    }
  });

  test('the setters\' clamps: Tonemap Intensity ≥ 0 (a chore keys −0.4), '
      'White Point ≥ 1e-6, Black Point ≥ 0; Signs are x < 0', () {
    final k = PostKeys.read(
      (key) => switch (key) {
        'FX Tonemap Intensity' => -0.4,
        'FX Tonemap White Point' => 0.0,
        'FX Tonemap Black Point' => -1.0,
        'FX Tonemap RGB Signs' => [1.0, -1.0, 0.0],
        _ => null,
      },
    );
    expect(k.tonemapIntensity, 0);
    expect(k.tonemapWhite, 1e-6);
    expect(k.tonemapBlack, 0);
    expect(k.rgbNegative, [false, true, false]);
  });

  test('the pass runs only with After Effects Enabled and a feature; '
      'identity levels select no POST_LEVELS', () {
    final keys = {...postScenes['wilderness']!, 'After Effects Enabled': true};
    final scene = _scene(keys);
    expect(postColorFor(scene), isNotNull);
    expect(
      postColorFor(_scene({...keys, 'After Effects Enabled': false})),
      isNull,
    );
    final plain = _scene({
      ...postScenes['treehouse']!,
      'After Effects Enabled': true,
    });
    expect(postColorFor(plain), isNull);
    expect(post('treehouse').levels, isFalse);
  });

  test('the FramePost block packs its vec4s in the shader\'s order', () {
    final p = post('wilderness');
    final u = p.framePost(carry: false);
    expect(u.length, 21 * 4);
    // The per-channel tonemap, the intensity curve, the vignette, no levels.
    expect(u.sublist(0, 4), [1, 2, 1, 0]);
    expect(u.sublist(4, 8), [1, 0, 0, 1]); // premultiplied, no 8-bit store
    expect(u[8], closeTo(p.tonemapParams.x, 1e-6));
    expect(u[12 + 2], closeTo(p.rgb[2].toe.x, 1e-6)); // toe c0, blue
    // Shoulder c1, green, as added to the toe above the cutoff.
    expect(u[28 + 4 + 1], closeTo(p.rgb[1].shoulder.y - p.rgb[1].toe.y, 1e-6));
    expect(u[47], closeTo(0.806, 1e-6)); // the RGB clamp: Tonemap White Point
    expect(u.sublist(64, 67), [0, 0.75, 2]); // vignette start, range, falloff
    expect(p.framePost(carry: true)[5], 1);
  });

  test('Type 2 (POST_TONEMAP_FILMIC): the Ep106 swamp\'s keys give the '
      'exe\'s BufferPost c5/c6/c9.x and one curve on every channel', () {
    // adv_creepyMansionSwampTile.scene; the constants are the exe's own,
    // from the post pass of the cs_Enter_1 shot: c5 (0.1814815, 0, −0.3,
    // 0.2), c6 (0.6888889, −0.07037039, 0.8, 0.1), c9.x 0.2, c37.w 1
    // [ORACLE ep106 adv_creepyMansionSwampTile frame trace].
    final k = PostKeys.read(
      (key) => switch (key) {
        'FX Tonemap Enabled' => true,
        'FX Tonemap Type' => {'mVal': 2},
        'FX Tonemap White Point' => 1.0,
        'FX Tonemap Filmic Pivot' => 0.2,
        'FX Tonemap Filmic Shoulder Intensity' => 0.5,
        'FX Tonemap Filmic Toe Intensity' => 0.7,
        'FX Tonemap Filmic Sign' => 1.0,
        'FX Vignette Tint Enabled' => true,
        'FX Vignette Corners' => 0.75,
        'FX Vignette Falloff' => 2.0,
        _ => null,
      },
    );
    final p = PostColor.of(k);
    expect(p.tonemapFilmic, isTrue);
    expect(p.tonemapIntensity, isFalse);
    final c5 = [0.1814815, 0.0, -0.3, 0.2];
    final c6 = [0.6888889, -0.07037039, 0.8, 0.1];
    for (var i = 0; i < 4; i++) {
      expect(p.filmic.toe[i], closeTo(c5[i], 1e-6), reason: 'c5[$i]');
      expect(
        p.filmic.shoulder[i] - p.filmic.toe[i],
        closeTo(c6[i], 1e-6),
        reason: 'c6[$i]',
      );
    }
    expect(p.filmic.cutoff, closeTo(0.2, 1e-7));
    final u = p.framePost(carry: false);
    expect(u[1], 3); // the filmic curve
    expect(u.sublist(48, 52), [for (final x in c5) closeTo(x, 1e-6)]);
    expect(u.sublist(52, 56), [for (final x in c6) closeTo(x, 1e-6)]);
    expect(u[56], closeTo(0.2, 1e-7));
    // The middle of the screen (no vignette): each channel on its own,
    // (x·c0 + c1)/(x·c2 + c3) with the toe below 0.2 and the shoulder above.
    final r = p.apply(Vector3(0.1, 0.2, 0.3), 0.5, 0.5);
    expect(r.x, closeTo(0.01814815 / 0.17, 1e-6));
    expect(r.y, closeTo(0.2592593, 1e-6)); // k at the pivot
    expect(r.z, closeTo((0.3 * 0.8703704 - 0.07037039) / 0.45, 1e-6));
    expect(p.apply(Vector3.all(1), 0.5, 0.5).x, closeTo(1, 1e-6));
  });

  test('FX Color: c + (1 − w)·a·(lum(c)·tint − c), unclamped w', () {
    final plane = Vector4(
      colorCorrectionPlane[0],
      colorCorrectionPlane[1],
      colorCorrectionPlane[2],
      colorCorrectionPlane[3],
    );
    for (final (c, w, out) in colorCorrectionVectors) {
      final r = colorCorrect(Vector3(c[0], c[1], c[2]), w, plane);
      for (var i = 0; i < 3; i++) {
        expect(r[i], closeTo(out[i], 1e-6));
      }
    }
    // The outline (ps 4007) applies it without the light-alpha factor.
    final (inp, out) = outlineCorrectionVector;
    final r = colorCorrect(Vector3(inp[0], inp[1], inp[2]), 0, plane);
    for (var i = 0; i < 3; i++) {
      expect(r[i], closeTo(out[i], 1e-6));
    }
  });

  test('the colour plane: off → 0; the scene\'s keys; an enabled camera '
      'override wins', () {
    final off = _scene({});
    expect(colorPlane(off), Vector4.zero());
    final night = _scene({
      'FX Color Enabled': true,
      'FX Color Tint': [0.098039, 0.2, 0.419608, 1.0],
      'FX Color Opacity': 0.8,
    });
    expect(colorPlane(night), Vector4(0.098039, 0.2, 0.419608, 0.8));
    final cam = CameraFxColor(true, Vector4(1, 1, 1, 1), 0.25);
    expect(colorPlane(off, camera: cam), Vector4(1, 1, 1, 0.25));
    expect(
      colorPlane(night, camera: CameraFxColor(false, Vector4(1, 1, 1, 1), 1)),
      Vector4(0.098039, 0.2, 0.419608, 0.8),
    );
  });

  test('the light term\'s alpha: folded Light Color Correction projects '
      'like the colour; the local ambient adds its own; the scene ambient '
      'adds none', () {
    final moon = light('moon', type: 0)
      ..direction = Vector3(0, 1, 0)
      ..colorCorrection = 1.25;
    final amb = light('amb', type: 2)..colorCorrection = 0.5;
    final o = lightObject(
      lights: [moon, amb],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
      sceneAmbient: Vector3(0.01, 0.01, 0.01),
    );
    // The moon's colour is white, so its alpha is 1.25 × its red channel;
    // the DC also has the ambient light (white, alpha 0.5) and the scene
    // ambient (alpha 0).
    for (var k = 1; k < 9; k++) {
      expect(o.shCc[k], closeTo(o.sh[k].x * 1.25, 1e-6), reason: 'sh$k');
    }
    final dcMoon = o.sh[0].x - 1 - 0.01;
    expect(o.shCc[0], closeTo(dcMoon * 1.25 + 0.5, 1e-6));
    expect(o.shMinCc, 0);
    final p = packLighting(o);
    expect(p['sh1']!.w, closeTo(o.shCc[1], 1e-6));
    expect(p['cc_params']!.x, 0);
  });

  test('slot lanes carry final.a × fade × diffuse intensity, zero when the '
      'slot is unlit', () {
    final key = light('key', at: Vector3(1, 0, 0))..colorCorrection = 0.5;
    final off = light('off', at: Vector3(2, 0, 0))..colorCorrection = 1;
    final p = packLighting(
      ObjectLighting(
        [LightSlot(key, 0.5, lit: true), LightSlot(off, 1, lit: false)],
        [for (var k = 0; k < 9; k++) Vector3.zero()],
        Vector3.zero(),
        null,
        false,
      ),
    );
    expect(p['light_cc'], Vector4(0, 0, 0, 0.25));
  });

  test('material constants: Render Color Correction is the ambient alpha; '
      'Render FX Color Enabled false drops the plane', () {
    Map<String, Vector4> params(Map<String, Object?> keys) => materialParams(
      family: Family.vertexLit,
      alphaTest: false,
      vertexColor: false,
      lightmapScale: 1,
      lightmapOnUv1: false,
      materialDiffuse: Vector4.all(1),
      materialAmbient: Vector4(0, 0, 0, 1),
      agent: AgentLook.read('A', (a, k) => keys[k]),
      sceneFog: (enabled: false, near: 0, far: 1, color: Vector4.zero()),
      emissiveIntensity: 0,
      exposure: 1,
      colorPlane: Vector4(0.1, 0.2, 0.4, 0.8),
    );
    final on = params({'Render Color Correction': 0.3});
    expect(on['ambient_color']!.w, closeTo(0.3, 1e-6));
    expect(on['color_plane'], Vector4(0.1, 0.2, 0.4, 0.8));
    final optOut = params({'Render FX Color Enabled': false});
    expect(optOut['ambient_color']!.w, 0);
    expect(optOut['color_plane'], Vector4.zero());
  });

  group('LookFrame.refresh', () {
    late SliceFixture fx;
    setUp(() => fx = SliceFixture());
    tearDown(() => fx.close());

    test('re-reads its own scene agent of an episode slice', () {
      Map<String, Object?> sceneAgent(String name, double fog) => {
        'name': name,
        'kind': 'scene',
        'skeleton': null,
        'scene': name,
        'keys': {'Fog Near Plane': fog, 'FX Color Enabled': fog > 1},
      };
      fx.json('manifest.json', {
        'scene': 'a.scene',
        'scenes': [
          {'name': 'a.scene', 'kind': '3d'},
          {'name': 'b.scene', 'kind': '3d'},
        ],
        'agents': [sceneAgent('a.scene', 1), sceneAgent('b.scene', 2)],
      });
      final slice = SliceIndex(fx.path);
      Object? v(String n, String k) =>
          slice.agentValueOf(slice.agent(n, scene: 'b.scene')!, k);
      final frame = LookFrame(slice, v, sceneName: 'b.scene');
      expect(frame.scene.fogNear, 2);
      frame.refresh();
      expect(frame.scene.fogNear, 2);
      expect(frame.scene.fxColorEnabled, isTrue);
    });
  });
}

SceneLook _scene(Map<String, Object?> keys) {
  final fx = SliceFixture();
  try {
    fx.json('manifest.json', {
      'scene': 's.scene',
      'agents': [
        {'name': 's.scene', 'kind': 'scene', 'skeleton': null, 'keys': {}},
      ],
    });
    return SceneLook.read(SliceIndex(fx.path), (a, k) => keys[k]);
  } finally {
    fx.close();
  }
}
