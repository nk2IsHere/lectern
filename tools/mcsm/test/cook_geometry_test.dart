import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart' show GameFile;
import 'package:mcsm_tool/src/cook/cook_geometry.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

/// A one-mesh GLB of [positions] (x, y, z per vertex) and two primitives
/// over them, [interleaved] when the positions sit in a strided view.
Uint8List _mesh(List<double> positions, {bool interleaved = false}) {
  final b = GltfBuilder();
  final n = positions.length ~/ 3;
  final int pos;
  if (interleaved) {
    // Each position followed by one padding float: stride 16.
    final data = Float32List(n * 4);
    for (var v = 0; v < n; v++) {
      data.setRange(v * 4, v * 4 + 3, positions, v * 3);
    }
    final view = b.addView(data.buffer.asUint8List(), stride: 16);
    pos = b.addAccessor({
      'bufferView': view,
      'componentType': 5126,
      'type': 'VEC3',
      'count': n,
    });
  } else {
    pos = b.addFloatAccessor(Float32List.fromList(positions), 'VEC3');
  }
  final a = b.addIndexAccessor(Uint16List.fromList([0, 1, 2]));
  final c = b.addIndexAccessor(Uint16List.fromList([2, 1, 0]));
  b.addMesh('m', [
    {
      'attributes': {'POSITION': pos},
      'indices': a,
      'material': 0,
    },
    {
      'attributes': {'POSITION': pos},
      'indices': c,
      'material': 1,
    },
  ]);
  return b.toGlb();
}

void main() {
  test('meshes of one layout share a pool at their own base vertex', () {
    final dir = Directory.systemTemp.createTempSync('cook');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(
      '${dir.path}/a.glb',
    ).writeAsBytesSync(_mesh([0, 0, 0, 1, 0, 0, 0, 1, 0]));
    File('${dir.path}/b.glb').writeAsBytesSync(
      _mesh([5, 5, 5, 6, 5, 5, 5, 6, 5, 9, 9, 9], interleaved: true),
    );
    final skipped = <String>[];
    final r = cookGeometry(
      {
        'a': (file: GameFile.file('${dir.path}/a.glb'), mesh: null, name: 'a'),
        'b': (file: GameFile.file('${dir.path}/b.glb'), mesh: null, name: 'b'),
      },
      dir.path,
      skipped,
    );
    expect(skipped, isEmpty);
    expect(r.pools, hasLength(1));
    expect(r.pools.single.vertexCount, 7);
    expect(r.pools.single.indexCount, 12);
    final b = r.meshes['b']!;
    expect([b[0].firstIndex, b[0].baseVertex, b[1].firstIndex], [6, 3, 9]);
    expect([b[0].material, b[1].material], [0, 1]);
    // The pool is written gzipped (`pool_<i>.glb.gz`).
    final pool = readGlb(
      gzip.decode(File('${dir.path}/${r.pools.single.file}').readAsBytesSync())
          as Uint8List,
    );
    final xs = Float32List.sublistView(pool.bin, 0, 7 * 12);
    // b's vertex 1 is the pool's vertex 4, de-interleaved.
    expect(xs.sublist(12, 15), [6, 5, 5]);
  });

  // S1's pools hold the vertices its old look imported (fsceneVertices):
  // without normals each triangle gets its own vertices and normal; z is
  // negated and the winding swapped; the colour defaults to opaque white.
  test('S1: the .fscene frame and the old look\'s defaults', () {
    final dir = Directory.systemTemp.createTempSync('cook');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(
      '${dir.path}/a.glb',
    ).writeAsBytesSync(_mesh([0, 0, 1, 1, 0, 1, 0, 1, 1]));
    final r = cookGeometry(
      {'a': (file: GameFile.file('${dir.path}/a.glb'), mesh: null, name: 'a')},
      dir.path,
      [],
      fscene: true,
    );
    expect(r.pools, hasLength(1));
    expect([r.pools.single.vertexCount, r.pools.single.indexCount], [6, 6]);
    // Named as the runner names S1's primitives: one batch each from 0.
    expect(r.meshes.keys, ['a#0', 'a#1']);
    expect(
      [r.meshes['a#0']!.single.baseVertex, r.meshes['a#1']!.single.baseVertex],
      [0, 3],
    );
    expect(r.meshes['a#1']!.single.startIndex, 0);
    // The pool is written gzipped (`pool_<i>.glb.gz`).
    final pool = readGlb(
      gzip.decode(File('${dir.path}/${r.pools.single.file}').readAsBytesSync())
          as Uint8List,
    );
    final doc = GltfDocument(pool.json, [pool.bin]);
    final attrs =
        (((pool.json['meshes']! as List).single as Map)['primitives'] as List)
                .single['attributes']
            as Map;
    Float32List stream(String n) => doc.floats(attrs[n] as int);
    expect(stream('POSITION').sublist(0, 9), [0, 0, -1, 1, 0, -1, 0, 1, -1]);
    expect(stream('NORMAL').sublist(0, 3), [0, 0, -1]);
    expect(stream('COLOR_0').sublist(0, 4), [1, 1, 1, 1]);
    expect(
      doc
          .uints(
            (((pool.json['meshes']! as List).single as Map)['primitives']
                        as List)
                    .single['indices']
                as int,
          )
          .sublist(0, 3),
      [0, 2, 1],
    );
  });

  // Each primitive of an S1 GLB has the vertices of the whole mesh; its
  // pool takes only the range that its indices read.
  test('S1: a primitive keeps the vertex range that it reads', () {
    final dir = Directory.systemTemp.createTempSync('cook');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = GltfBuilder();
    final pos = b.addFloatAccessor(
      Float32List.fromList([for (var i = 0; i < 18; i++) i.toDouble()]),
      'VEC3',
    );
    final nrm = b.addFloatAccessor(
      Float32List.fromList([
        for (var i = 0; i < 6; i++) ...[0, 1, 0],
      ]),
      'VEC3',
    );
    final a = b.addIndexAccessor(Uint16List.fromList([0, 1, 2]));
    final c = b.addIndexAccessor(Uint16List.fromList([3, 4, 5]));
    b.addMesh('m', [
      {
        'attributes': {'POSITION': pos, 'NORMAL': nrm},
        'indices': a,
      },
      {
        'attributes': {'POSITION': pos, 'NORMAL': nrm},
        'indices': c,
      },
    ]);
    File('${dir.path}/a.glb').writeAsBytesSync(b.toGlb());
    final r = cookGeometry(
      {'a': (file: GameFile.file('${dir.path}/a.glb'), mesh: null, name: 'a')},
      dir.path,
      [],
      fscene: true,
    );
    expect(r.pools.single.vertexCount, 6);
    expect(
      [r.meshes['a#0']!.single.baseVertex, r.meshes['a#1']!.single.baseVertex],
      [0, 3],
    );
    final pool = readGlb(
      gzip.decode(File('${dir.path}/${r.pools.single.file}').readAsBytesSync())
          as Uint8List,
    );
    final doc = GltfDocument(pool.json, [pool.bin]);
    final prim =
        ((pool.json['meshes']! as List).single as Map)['primitives'] as List;
    final attrs = prim.single['attributes'] as Map;
    // The second primitive's first vertex is the mesh's fourth.
    expect(doc.floats(attrs['POSITION'] as int).sublist(9, 12), [9, 10, -11]);
    expect(doc.uints(prim.single['indices'] as int).sublist(3, 6), [0, 2, 1]);
  });
}
