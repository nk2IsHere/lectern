import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// A glb as withMeshStreams writes one: index buffer 0 at 0 (6 indices),
/// index buffer 1 at 12 (3), a vertex buffer at 20 (stride 16, 2 vertices);
/// [box]: its stored bounding box; [flags]: T3MeshData's flags.
Uint8List glb({List<num>? box, int? flags}) {
  final json = {
    'asset': {'version': '2.0'},
    'buffers': [
      {'byteLength': 52},
    ],
    'bufferViews': [
      {'buffer': 0, 'byteOffset': 0, 'byteLength': 12},
      {'buffer': 0, 'byteOffset': 12, 'byteLength': 6},
      {'buffer': 0, 'byteOffset': 20, 'byteLength': 32, 'byteStride': 16},
    ],
    'accessors': [
      {'bufferView': 2, 'componentType': 5126, 'count': 2, 'type': 'VEC3'},
      {
        'bufferView': 2,
        'byteOffset': 12,
        'componentType': 5120,
        'normalized': true,
        'count': 2,
        'type': 'VEC4',
      },
      {
        'bufferView': 0,
        'byteOffset': 4,
        'componentType': 5123,
        'count': 4,
        'type': 'SCALAR',
      },
      {'bufferView': 1, 'componentType': 5123, 'count': 3, 'type': 'SCALAR'},
    ],
    'meshes': [
      {
        'name': 'a.d3dmesh streams',
        'primitives': [
          {
            'attributes': {'POSITION': 0, '_STORED_NORMAL_0': 1},
            'indices': 3,
            'extras': {
              'batch': 1,
              'shadow': true,
              'material': 0,
              'minVert': 0,
              'maxVert': 1,
            },
          },
          {
            'attributes': {'POSITION': 0, '_STORED_NORMAL_0': 1},
            'indices': 2,
            'extras': {
              'batch': 0,
              'shadow': false,
              'material': 1,
              'minVert': 0,
              'maxVert': 1,
            },
          },
        ],
        'extras': {
          'name': 'a.d3dmesh',
          'bones': ['00000000000000ff'],
          'boneBounds': [
            {
              'bone': '00000000000000ff',
              'box': [-1, 0, -1, 1, 2, 1],
              'sphere': [0, 1, 0, 1.5],
            },
          ],
          'materials': [
            {'handle': 'aa'},
          ],
          'uvTransforms': {
            '0': [1, 1, 0, 0],
          },
          'boundingBox': ?box,
          'flags': ?flags,
        },
      },
    ],
  };
  var text = utf8.encode(jsonEncode(json));
  text = Uint8List.fromList([...text, ...List.filled(-text.length & 3, 0x20)]);
  final bin = Uint8List.fromList(List.generate(52, (i) => i));
  final out = Uint8List(28 + text.length + bin.length);
  final d = ByteData.sublistView(out);
  d.setUint32(0, 0x46546c67, Endian.little);
  d.setUint32(4, 2, Endian.little);
  d.setUint32(8, out.length, Endian.little);
  d.setUint32(12, text.length, Endian.little);
  d.setUint32(16, 0x4e4f534a, Endian.little);
  out.setRange(20, 20 + text.length, text);
  d.setUint32(20 + text.length, bin.length, Endian.little);
  d.setUint32(24 + text.length, 0x004e4942, Endian.little);
  out.setRange(28 + text.length, out.length, bin);
  return out;
}

void main() {
  final s = MeshStreams.parse(glb());

  test('the streams mesh reads back as the stored header', () {
    expect(s.name, 'a.d3dmesh');
    expect(s.vertexCount, 2);
    expect(s.skinned, isTrue);
    expect(s.materialHandles, ['aa']);
    expect(s.uvTransforms[0], [1, 1, 0, 0]);
    expect(s.boneSpheres!.single.bone, '00000000000000ff');
    expect(s.boneSpheres!.single.sphere, [0, 1, 0, 1.5]);
  });

  test('attributes keep their stored format and place', () {
    final n = s.attribute('NORMAL', 0)!;
    expect(n.format, 'sn8x4');
    expect(n.offset, 12);
    expect(n.buffer, 0);
    expect(s.attribute('POSITION', 0)!.format, 'f32x3');
  });

  test('batches come in order with their index ranges', () {
    expect(s.batches.map((b) => b.shadow), [false, true]);
    expect(s.batches[0].startIndex, 2);
    expect(s.batches[0].numIndices, 4);
    expect(s.batches[1].material, 0);
  });

  test('buffers are the stored bytes', () {
    final (stride, bytes) = s.vertexBuffer(0);
    expect(stride, 16);
    expect(bytes.first, 20);
    expect(bytes.length, 32);
    expect(s.indexBuffer(1), [12, 13, 14, 15, 16, 17]);
    expect(s.indexBuffer(0).length, 12);
  });

  test("flags are T3MeshData's, bit 0 a deformable mesh", () {
    expect(s.flags, 0);
    expect(MeshStreams.parse(glb(flags: 0x21)).flags & 1, 1);
  });

  test('a header made apart reads as the parsed one', () {
    final header = MeshStreams.headerOf(MeshStreams.headOf(glb()));
    expect(jsonEncode(header), jsonEncode(s.header));
    final bytes = glb(box: [0, 0, 0, 1, 1, 1]);
    final apart = MeshStreams.parse(
      bytes,
      header: MeshStreams.headerOf(MeshStreams.headOf(bytes)),
    );
    expect(apart.boundingBox, [0, 0, 0, 1, 1, 1]);
    expect(apart.indexBuffer(1), [12, 13, 14, 15, 16, 17]);
  });

  test('a mesh with no batches parses to no streams', () {
    // Ep205's skM1_lawrence_armor.d3dmesh: no primitives, buffers or
    // accessors in its glb.
    final text = utf8.encode(
      jsonEncode({
        'asset': {'version': '2.0'},
        'meshes': [
          {
            'name': 'e.d3dmesh streams',
            'primitives': <Object?>[],
            'extras': {
              'name': 'e.d3dmesh',
              'materials': <Object?>[],
              'boundingBox': [0, 0, 0, 0, 0, 0],
              'boundingSphere': [0, 0, 0, 0],
            },
          },
        ],
      }),
    );
    final padded = [...text, ...List.filled(-text.length & 3, 0x20)];
    final out = Uint8List(20 + padded.length);
    ByteData.sublistView(out)
      ..setUint32(0, 0x46546c67, Endian.little)
      ..setUint32(4, 2, Endian.little)
      ..setUint32(8, out.length, Endian.little)
      ..setUint32(12, padded.length, Endian.little)
      ..setUint32(16, 0x4e4f534a, Endian.little);
    out.setAll(20, padded);
    final e = MeshStreams.parse(out);
    expect(e.vertexCount, 0);
    expect(e.attributes, isEmpty);
    expect(e.boundingBox, [0, 0, 0, 0, 0, 0]);
  });
}
