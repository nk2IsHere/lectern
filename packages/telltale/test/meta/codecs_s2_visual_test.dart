import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s2;

Uint8List u32s(List<int> words) {
  final b = ByteData(4 * words.length);
  for (var i = 0; i < words.length; i++) {
    b.setUint32(4 * i, words[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  test('BitSetBase<N> reads and writes N words', () {
    final bytes = u32s([0x1f, 7]);
    final r = MetaReader(bytes, reg);
    expect(r.read('BitSetBase<2>'), [0x1f, 7]);
    expect(r.pos, 8);
    expect(
      (MetaWriter(reg)..write('BitSetBase<2>', [0x1f, 7])).takeBytes(),
      bytes,
    );
  });

  test('T3MeshTextureIndices keeps its pairs and terminator', () {
    final bytes = u32s([3, 1, 0x80000000 | 0x10]);
    final r = MetaReader(bytes, reg);
    final v = r.read('T3MeshTextureIndices');
    expect(v, [3, 1, 0x80000010]);
    expect(r.pos, bytes.length);
    expect(
      (MetaWriter(reg)..write('T3MeshTextureIndices', v)).takeBytes(),
      bytes,
    );
  });

  test('a class at its alternate version reads and writes its own members', () {
    // T3MeshLOD c73ac2d7 adds mFlags and the atlas size to 7db8ec92.
    final alt = reg.alternateMembers('T3MeshLOD', 0xc73ac2d7)!;
    expect(
      reg.alternateMembers('T3MeshLOD', reg.versionOf('T3MeshLOD')!),
      isNull,
    );
    final names = [for (final m in alt) m.name];
    final base = [for (final m in reg.membersOf('T3MeshLOD')!) m.name];
    expect(names.toSet().difference(base.toSet()), {
      'mFlags',
      'mTextureAtlasWidth',
      'mTextureAtlasHeight',
    });
    final o = MetaObject(
      'T3MeshLOD',
      version: 0xc73ac2d7,
      fields: {
        'mBatches[0]': <Object?>[],
        'mBatches[1]': <Object?>[],
        'mVertexStreams': [1],
        'mBoundingBox': MetaObject(
          'BoundingBox',
          fields: {
            'mMin': [0.0, 0.0, 0.0],
            'mMax': [1.0, 1.0, 1.0],
          },
        ),
        'mBoundingSphere': MetaObject(
          'Sphere',
          fields: {
            'mCenter': [0.0, 0.0, 0.0],
            'mRadius': 1.0,
          },
        ),
        'mFlags': 2,
        'mVertexStateIndex': 0,
        'mNumPrimitives': 0,
        'mNumBatches': 0,
        'mTextureAtlasWidth': 64,
        'mTextureAtlasHeight': 32,
        'mPixelSize': 0.5,
        'mBones': <Object?>[],
      },
    );
    final bytes = (MetaWriter(reg)..writeClass(o)).takeBytes();
    final r = MetaReader(bytes, reg, fileVersions: {'T3MeshLOD': 0xc73ac2d7});
    final back = r.readClass('T3MeshLOD');
    expect(r.pos, bytes.length);
    expect(back.version, 0xc73ac2d7);
    expect(back['mTextureAtlasWidth'], 64);
    expect((MetaWriter(reg)..writeClass(back)).takeBytes(), bytes);
    // An unknown version still fails.
    expect(
      () => MetaReader(
        bytes,
        reg,
        fileVersions: {'T3MeshLOD': 1},
      ).readClass('T3MeshLOD'),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
}
