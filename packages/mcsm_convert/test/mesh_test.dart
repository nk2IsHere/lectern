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
}
