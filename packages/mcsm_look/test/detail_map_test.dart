import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A GLB holding only [json] (the look reads the JSON chunk alone).
String _glb(Directory dir, String name, Map<String, Object?> json) {
  var body = utf8.encode(jsonEncode(json));
  final pad = (4 - body.length % 4) % 4;
  body = Uint8List.fromList([...body, ...List.filled(pad, 0x20)]);
  final out = BytesBuilder()
    ..add(_u32s([0x46546c67, 2, 20 + body.length]))
    ..add(_u32s([body.length, 0x4e4f534a]))
    ..add(body);
  final f = File('${dir.path}/$name')..writeAsBytesSync(out.toBytes());
  return f.path;
}

Uint8List _u32s(List<int> v) {
  final b = ByteData(v.length * 4);
  for (var i = 0; i < v.length; i++) {
    b.setUint32(i * 4, v[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  // The enchanted items' glint: obj_enchantedDiamondSwordGlow_idle keys
  // `fx_enchantedWarp_detail - Rotate` 60 and `- Move V` 0 → 1 over 3 s on
  // the sword's detail instance. The texture matrix is T(−so)·S·T(so)·Shear·
  // T(−ro)·R·T(ro) + Move with R from a quaternion about +z of the angle in
  // degrees: row 0 = (cos, sin), row 1 = (−sin, cos)
  // (formats/telltale/visual/materials.md "Detail maps").
  test('textureMatrix rotates by Rotate degrees and adds Move', () {
    final look = AgentLook.read(
      'obj_swordDiamondJesse',
      (a, k) => switch (k) {
        'fx_enchantedWarp_detail - Rotate' => 60.0,
        'fx_enchantedWarp_detail - Move V' => 0.25,
        _ => null,
      },
    );
    final m = look.textureMatrix('fx_enchantedWarp_detail.d3dtx');
    final c = math.cos(math.pi / 3), s = math.sin(math.pi / 3);
    expect(m.m.x, closeTo(c, 1e-6));
    expect(m.m.y, closeTo(s, 1e-6));
    expect(m.m.z, closeTo(-s, 1e-6));
    expect(m.m.w, closeTo(c, 1e-6));
    expect(m.t.x, closeTo(0, 1e-9));
    expect(m.t.y, closeTo(0.25, 1e-9));
    // Without keys: identity.
    final none = AgentLook.read('x', (_, _) => null).textureMatrix('t.d3dtx');
    expect(none.m, Vector4(1, 0, 0, 1));
    expect(none.t, Vector2.zero());
  });

  test('textureMatrix scales and shears about their origins and rotates '
      'about its origin, in that order', () {
    final keys = <String, Object?>{
      't - Scale U': 2.0,
      't - Scale V': 0.5,
      't - Scale Origin U': 0.5,
      't - Scale Origin V': 0.5,
      't - Shear U': 0.25,
      't - Shear Origin V': 0.1,
      't - Rotate': 90.0,
      't - Rotate Origin U': 0.5,
      't - Rotate Origin V': 0.5,
      't - Move U': 0.125,
    };
    final m = AgentLook.read('a', (_, k) => keys[k]).textureMatrix('t.d3dtx');
    Vector2 apply(double u, double v) =>
        Vector2(u * m.m.x + v * m.m.z + m.t.x, u * m.m.y + v * m.m.w + m.t.y);
    Vector2 expected(double u, double v) {
      // Scale about (0.5, 0.5).
      var p = Vector2((u - 0.5) * 2 + 0.5, (v - 0.5) * 0.5 + 0.5);
      // Shear: u += 0.25·(v − 0.1).
      p = Vector2(p.x + 0.25 * (p.y - 0.1), p.y);
      // Rotate 90° about (0.5, 0.5): u' = u·cos − v·sin, v' = u·sin + v·cos.
      final q = p - Vector2(0.5, 0.5);
      p = Vector2(-q.y, q.x) + Vector2(0.5, 0.5);
      return p + Vector2(0.125, 0);
    }

    for (final (u, v) in [(0.0, 0.0), (1.0, 0.0), (0.3, 0.7), (2.0, -1.0)]) {
      final got = apply(u, v), want = expected(u, v);
      expect(got.x, closeTo(want.x, 1e-6), reason: '($u, $v) u');
      expect(got.y, closeTo(want.y, 1e-6), reason: '($u, $v) v');
    }
  });

  test('the detail texel replaces the diffuse colour by detail.a · '
      'sDetailAlpha and keeps the diffuse alpha (ps 842)', () {
    final d = detailBlend(
      Vector4(0.2, 0.8, 0.9, 0.5),
      Vector4(0.6, 0.4, 1.0, 1.0),
      0.5,
    );
    expect(d.x, closeTo(0.4, 1e-6));
    expect(d.y, closeTo(0.6, 1e-6));
    expect(d.z, closeTo(0.95, 1e-6));
    expect(d.w, 0.5);
  });

  group('a set with a detail map', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('detail_map'));
    tearDown(() => dir.deleteSync(recursive: true));

    Map<String, Object?> glb({Map<String, Object?>? uvSets}) => {
      'asset': {'version': '2.0'},
      'materials': [
        {
          'name': 'obj_swordDiamond.d3dmesh#0',
          'extras': {
            'telltale': {'mAlphaMode': 0, 'mFlags': 448},
            'textures': {'detail': '../textures/fx_enchantedWarp_detail.ktx2'},
          },
        },
      ],
      'meshes': [
        {
          'extras': {'uvSets': ?uvSets},
          'primitives': [
            {
              'material': 0,
              'attributes': {
                'POSITION': 0,
                'NORMAL': 1,
                'TEXCOORD_0': 2,
                'TEXCOORD_1': 3,
              },
            },
          ],
        },
      ],
    };

    test('reads it at its detail UV set and keys it by its texture', () {
      final meshes = Directory('${dir.path}/meshes')..createSync();
      final p = _glb(
        meshes,
        'obj_swordDiamond.glb',
        glb(uvSets: {'uv0': 0, 'detail': 1}),
      );
      final tt = TtMaterial.readGlb(p).values.single;
      expect(tt.detail, endsWith('textures/fx_enchantedWarp_detail.ktx2'));
      expect(tt.detailTexture, 'fx_enchantedWarp_detail.d3dtx');
      expect(tt.detailUvSet, 1);
      expect(tt.unsupported, isEmpty);

      // The glow chore's alpha 0.5; GlowOff's 0 leaves the diffuse.
      final look = AgentLook.read(
        'obj_swordDiamondJesse',
        (a, k) => switch (k) {
          'fx_enchantedWarp_detail - Alpha' => 0.5,
          'fx_enchantedWarp_detail - Move V' => 0.5,
          _ => null,
        },
      );
      final params = detailParams(tt, look);
      expect(params.xform, Vector4(1, 0, 0, 1));
      expect(params.move, Vector4(0, 0.5, 0.5, 1));
      // The instance's Alpha defaults to 1 (its registration's default).
      expect(
        detailParams(tt, AgentLook.read('b', (_, _) => null)).move,
        Vector4(0, 0, 1, 1),
      );
    });

    test('without a detail UV set it is not drawn and named', () {
      final p = _glb(dir, 'm.glb', glb(uvSets: {'uv0': 0}));
      final tt = TtMaterial.readGlb(p).values.single;
      expect(tt.detail, isNull);
      expect(tt.unsupported, ['detail map without detail UVs']);
      expect(detailParams(tt, AgentLook.read('b', (_, _) => null)).move.w, 0);
    });
  });
}
