import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';
import 'support/meta_fixtures.dart';

void main() {
  test('static mesh: one primitive per set, shared attributes, valid', () {
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0],
        indices: [0, 1, 2, 1, 3, 2],
        sets: [(0, 1, -1), (3, 1, -1)],
      ),
    );
    final p = readGlb(convertMeshS1(m));
    expect(validateGltf(p.json, p.bin), isEmpty);
    final prims =
        ((p.json['meshes'] as List).single as Map)['primitives'] as List;
    expect(prims, hasLength(2));
    expect((prims[0] as Map)['attributes'], (prims[1] as Map)['attributes']);
  });

  test('joints follow each set\'s palette', () {
    final root = crc64OfName('root'),
        a = crc64OfName('a'),
        b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(
      skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
    );
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0, 2, 2, 0, 3, 3, 0],
        indices: [0, 1, 2, 3, 4, 5],
        sets: [(0, 1, 0), (3, 1, 1)],
        palettes: [
          [a],
          [b, root],
        ],
        blend: [0, 0, 0, 0, 0, 3],
      ),
    );
    final p = readGlb(convertMeshS1(m, skeleton: skl));
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(jointsOf(p), [
      1,
      1,
      1,
      2,
      2,
      0,
    ]); // a=1, b=2, root=0 via second palette
    for (final n in (p.json['nodes'] as List).cast<Map>()) {
      expect(
        n['children'],
        anyOf(isNull, isNotEmpty),
        reason: 'leaf joints omit children',
      );
    }
  });

  test('unknown palette bone throws with symbol', () {
    final skl = SkeletonInfo.fromMeta(skeletonFile([('root', -1)]));
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, 0)],
        palettes: [
          [crc64OfName('nobody')],
        ],
        blend: [0, 0, 0],
      ),
    );
    expect(
      () => convertMeshS1(m, skeleton: skl),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'm',
          contains(hex64(crc64OfName('nobody'))),
        ),
      ),
    );
  });

  test('empty mesh (no vertices, no sets) becomes a valid node-only glb', () {
    final m = MeshS1.fromMeta(meshFile(positions: [], indices: [], sets: []));
    final p = readGlb(convertMeshS1(m));
    expect(validateGltf(p.json, p.bin), isEmpty);
    expect(p.json['meshes'], isNull);
    expect(((p.json['nodes'] as List).single as Map)['name'], 'synthetic');
  });

  test('weighted skin: unused (zero-weight) joint slots carry joint 0', () {
    final a = crc64OfName('a'), b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(
      skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
    );
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, 0)],
        palettes: [
          [a, b],
        ],
        blend4: [
          [0, 3, 3, 3],
          [3, 0, 0, 0],
          [0, 3, 0, 0],
        ],
        weights: [
          [1, 0, 0, 0],
          [0.5, 0.5, 0, 0],
          [1, 0, 0, 0],
        ],
      ),
    );
    final p = readGlb(convertMeshS1(m, skeleton: skl));
    final prim =
        ((p.json['meshes'] as List).first as Map)['primitives'] as List;
    final acc =
        (p.json['accessors'] as List)[((prim.first as Map)['attributes']
                    as Map)['JOINTS_0']
                as int]
            as Map;
    final view =
        (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
    final bd = ByteData.sublistView(p.bin, (view['byteOffset'] as int?) ?? 0);
    final joints = [
      for (var i = 0; i < 12; i++) bd.getUint16(i * 2, Endian.little),
    ];
    expect(joints, [1, 0, 0, 0, 2, 1, 0, 0, 1, 0, 0, 0]);
  });

  test(
    'UV sets are contiguous TEXCOORD_n; source slots recorded in extras',
    () {
      final m = MeshS1.fromMeta(
        meshFile(
          positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
          indices: [0, 1, 2],
          sets: [(0, 1, -1)],
          detailUv: true,
        ),
      );
      final p = readGlb(convertMeshS1(m));
      expect(validateGltf(p.json, p.bin), isEmpty);
      final prim =
          (((p.json['meshes'] as List).first as Map)['primitives'] as List)
                  .first
              as Map;
      final attrs = (prim['attributes'] as Map).keys
          .where((k) => (k as String).startsWith('TEXCOORD'))
          .toList();
      expect(attrs, ['TEXCOORD_0', 'TEXCOORD_1']);
      final mesh = (p.json['meshes'] as List).first as Map;
      expect((mesh['extras'] as Map)['uvSets'], {'uv0': 0, 'detail': 1});
    },
  );

  test('mesh extras carry the stored mBoundingBox and every bone-palette '
      'entry\'s bone, sphere and vertex count (the shadow caster bounds, '
      'research/2026-10-10/sp3e3/REPORT-caster-bounds.md Q1)', () {
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
        indices: [0, 1, 2],
        sets: [(0, 1, -1)],
        palettes: [
          [0x1234, 0x5678],
        ],
      ),
    );
    final p = readGlb(convertMeshS1(m));
    final extras = ((p.json['meshes'] as List).first as Map)['extras'] as Map;
    final box = extras['boundingBox'] as Map;
    expect(box.keys, containsAll(['min', 'max']));
    final pal = (extras['bonePalettes'] as List).cast<Map>();
    expect(pal.map((e) => e['bone']), ['0000000000001234', '0000000000005678']);
    expect(pal.first['radius'], 1.0);
    expect(pal.first['verts'], 0);
    expect((pal.first['center'] as List).length, 3);
  });

  test('zero source normals become the face normal (or +Y if degenerate)', () {
    final m = MeshS1.fromMeta(
      meshFile(
        // Triangle 0 is a real CCW triangle in the XY plane; triangle 1 is collinear.
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 2, 0, 0, 3, 0, 0, 4, 0, 0],
        indices: [0, 1, 2, 3, 4, 5],
        sets: [(0, 2, -1)],
        normals: [0, 0, 1, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
      ),
    );
    final p = readGlb(convertMeshS1(m));
    expect(validateGltf(p.json, p.bin), isEmpty);
    final mesh = (p.json['meshes'] as List).first as Map;
    final prim = ((mesh['primitives'] as List).first as Map);
    final acc =
        (p.json['accessors'] as List)[(prim['attributes'] as Map)['NORMAL']
                as int]
            as Map;
    final view =
        (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
    final f = Float32List.sublistView(
      p.bin,
      (view['byteOffset'] as int?) ?? 0,
      ((view['byteOffset'] as int?) ?? 0) + 18 * 4,
    );
    expect(f.sublist(3, 6), [0, 0, 1]);
    expect(f.sublist(12, 15), [0, 1, 0]);
    expect(f.sublist(0, 3), [0, 0, 1], reason: 'good normals untouched');
    expect((mesh['extras'] as Map)['repairedZeroNormals'], 2);
  });

  test(
    'zero source tangents become a unit tangent orthogonal to the normal',
    () {
      final m = MeshS1.fromMeta(
        meshFile(
          positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
          indices: [0, 1, 2],
          sets: [(0, 1, -1)],
          normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
          tangents: [1, 0, 0, 1, 0, 0, 0, -1, 1, 0, 0, 1],
        ),
      );
      final p = readGlb(convertMeshS1(m));
      expect(validateGltf(p.json, p.bin), isEmpty);
      final mesh = (p.json['meshes'] as List).first as Map;
      final prim = ((mesh['primitives'] as List).first as Map);
      final acc =
          (p.json['accessors'] as List)[(prim['attributes'] as Map)['TANGENT']
                  as int]
              as Map;
      final view =
          (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
      final off = (view['byteOffset'] as int?) ?? 0;
      final t = Float32List.sublistView(p.bin, off, off + 12 * 4);
      final (x, y, z, w) = (t[4], t[5], t[6], t[7]);
      expect(x * x + y * y + z * z, closeTo(1, 1e-6));
      expect(z, closeTo(0, 1e-6), reason: 'orthogonal to normal (0,0,1)');
      expect(w, -1, reason: 'handedness kept');
      expect(t.sublist(0, 4), [1, 0, 0, 1], reason: 'good tangents untouched');
      expect((mesh['extras'] as Map)['repairedZeroTangents'], 1);
    },
  );

  test(
    'joints come from the set that indexes each vertex, not its vertex range',
    () {
      final root = crc64OfName('root'),
          a = crc64OfName('a'),
          b = crc64OfName('b');
      final skl = SkeletonInfo.fromMeta(
        skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
      );
      final m = MeshS1.fromMeta(
        meshFile(
          positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0, 2, 2, 0, 3, 3, 0],
          indices: [0, 1, 2, 3, 4, 5],
          sets: [(0, 1, 0), (3, 1, 1)],
          palettes: [
            [a],
            [b, root],
          ],
          blend: [0, 0, 0, 0, 0, 3],
          ranges: [(0, 2), (0, 5)], // set 1's range covers set 0's vertices
        ),
      );
      final p = readGlb(convertMeshS1(m, skeleton: skl));
      expect(validateGltf(p.json, p.bin), isEmpty);
      expect(jointsOf(p), [1, 1, 1, 2, 2, 0]);
    },
  );

  test('a vertex shared by sets that bind it to different bones throws', () {
    final a = crc64OfName('a'), b = crc64OfName('b');
    final skl = SkeletonInfo.fromMeta(
      skeletonFile([('root', -1), ('a', 0), ('b', 0)]),
    );
    final m = MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0, 2, 2, 0],
        indices: [0, 1, 2, 2, 3, 4],
        sets: [(0, 1, 0), (3, 1, 1)],
        palettes: [
          [a],
          [b],
        ],
        blend: [0, 0, 0, 0, 0],
      ),
    );
    expect(
      () => convertMeshS1(m, skeleton: skl),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'm',
          contains('vertex 2'),
        ),
      ),
    );
  });

  test(
    'source slots without a glTF semantic travel as _SLOT<n> attributes',
    () {
      final m = MeshS1.fromMeta(
        meshFile(
          positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
          indices: [0, 1, 2],
          sets: [(0, 1, -1)],
          slot12: [0.5, -0.5, 1, 0, 0, 1],
          blend: [3, 0, 6],
        ),
      );
      final p = readGlb(
        convertMeshS1(m),
      ); // no skeleton: blend indices stay as data
      expect(validateGltf(p.json, p.bin), isEmpty);
      final prim =
          (((p.json['meshes'] as List).first as Map)['primitives'] as List)
                  .first
              as Map;
      final attrs = prim['attributes'] as Map;
      expect(attrs.keys, containsAll(['_SLOT12', '_SLOT4']));
      Float32List read(String k) {
        final acc = (p.json['accessors'] as List)[attrs[k] as int] as Map;
        final view =
            (p.json['bufferViews'] as List)[acc['bufferView'] as int] as Map;
        final off = (view['byteOffset'] as int?) ?? 0;
        final n =
            (acc['count'] as int) *
            const {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[acc['type']]!;
        return Float32List.sublistView(p.bin, off, off + 4 * n);
      }

      expect(read('_SLOT12'), [0.5, -0.5, 1, 0, 0, 1]);
      expect(read('_SLOT4'), [3, 0, 0, 0, 0, 0, 0, 0, 6, 0, 0, 0]);
    },
  );

  group('outline hulls (research/2026-10-11/sp3g/REPORT-outline.txt §4.1)', () {
    MeshS1 quad(
      List<int> flags, {
      bool toon = true,
      List<int>? alpha,
      List<int>? blend,
      List<List<int>> palettes = const [],
    }) => MeshS1.fromMeta(
      meshFile(
        positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0],
        indices: [0, 1, 2, 1, 3, 2],
        sets: [
          for (var i = 0; i < flags.length; i++)
            (3 * i, 1, palettes.isEmpty ? -1 : 0),
        ],
        normals: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1],
        toonNormals: toon ? [-1, -1, 0, 1, -1, 0, -1, 1, 0, 1, 1, 0] : null,
        setFlags: flags,
        alphaModes: alpha,
        blend: blend,
        palettes: palettes,
      ),
    );
    List<Map> prims(({Map<String, Object?> json, Uint8List bin}) p) =>
        (((p.json['meshes'] as List).single as Map)['primitives'] as List)
            .cast<Map>();
    Map material(({Map<String, Object?> json, Uint8List bin}) p, Map prim) =>
        (p.json['materials'] as List)[prim['material'] as int] as Map;

    test(
      'bits 20 and 21 (0x3001c0): a hull after the set, on its indices and '
      'POSITION, NORMAL := _TOON_NORMAL, its material marked outlineHull',
      () {
        final p = readGlb(convertMeshS1(quad([0x3001c0])));
        expect(validateGltf(p.json, p.bin), isEmpty);
        final ps = prims(p);
        expect(ps, hasLength(2));
        final (set, hull) = (ps[0], ps[1]);
        final a = set['attributes'] as Map, h = hull['attributes'] as Map;
        expect(h['POSITION'], a['POSITION']);
        expect(h['NORMAL'], a['_TOON_NORMAL']);
        expect(h.containsKey('TEXCOORD_0'), isFalse, reason: 'opaque set');
        expect(hull['indices'], set['indices']);
        final m = material(p, hull);
        expect(
          ((m['extras'] as Map)['telltale'] as Map)['outlineHull'],
          isTrue,
        );
        expect(m['name'], isNot(material(p, set)['name']));
        expect(
          ((material(p, set)['extras'] as Map)['telltale'] as Map).containsKey(
            'outlineHull',
          ),
          isFalse,
        );
      },
    );

    test('bit 21 alone (0x1001c0) gets no hull', () {
      expect(prims(readGlb(convertMeshS1(quad([0x1001c0])))), hasLength(1));
    });

    test('an alpha-tested set\'s hull keeps TEXCOORD_0', () {
      final ps = prims(readGlb(convertMeshS1(quad([0x3001c0], alpha: [2]))));
      expect((ps[1]['attributes'] as Map)['TEXCOORD_0'], isNotNull);
    });

    test('an alpha-blended set\'s hull keeps TEXCOORD_0 (VAR_ALPHA reads '
        'the diffuse alpha)', () {
      final ps = prims(readGlb(convertMeshS1(quad([0x3001c0], alpha: [1]))));
      final a = ps[0]['attributes'] as Map, h = ps[1]['attributes'] as Map;
      expect(h['TEXCOORD_0'], isNotNull);
      expect(h['TEXCOORD_0'], a['TEXCOORD_0']);
    });

    test('a skinned hull shares JOINTS_0 / WEIGHTS_0', () {
      final skl = SkeletonInfo.fromMeta(skeletonFile([('root', -1)]));
      final p = readGlb(
        convertMeshS1(
          quad(
            [0x3001c0],
            blend: [0, 0, 0, 0],
            palettes: [
              [crc64OfName('root')],
            ],
          ),
          skeleton: skl,
        ),
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      final ps = prims(p);
      for (final k in ['JOINTS_0', 'WEIGHTS_0']) {
        expect(
          (ps[1]['attributes'] as Map)[k],
          (ps[0]['attributes'] as Map)[k],
        );
      }
    });

    test('an outlined set without _TOON_NORMAL gets no hull and a named '
        'warning in the mesh extras', () {
      final p = readGlb(convertMeshS1(quad([0x3001c0], toon: false)));
      expect(prims(p), hasLength(1));
      final extras =
          ((p.json['meshes'] as List).single as Map)['extras'] as Map;
      expect(extras['warnings'], [contains('no _TOON_NORMAL')]);
    });
  });

  group('malformed source meshes raise TelltaleFormatError', () {
    test('an index beyond the vertex count', () {
      expect(
        () => MeshS1.fromMeta(
          meshFile(
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            indices: [0, 1, 7],
            sets: [(0, 1, -1)],
            ranges: [(0, 2)],
          ),
        ),
        throwsA(
          isA<TelltaleFormatError>().having(
            (e) => e.message,
            'm',
            contains('index 7'),
          ),
        ),
      );
    });
    test('a triangle set running past the index buffer', () {
      expect(
        () => MeshS1.fromMeta(
          meshFile(
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            indices: [0, 1, 2],
            sets: [(0, 2, -1)],
            ranges: [(0, 2)],
          ),
        ),
        throwsA(
          isA<TelltaleFormatError>().having(
            (e) => e.message,
            'm',
            contains('past the index buffer'),
          ),
        ),
      );
    });
  });
}
