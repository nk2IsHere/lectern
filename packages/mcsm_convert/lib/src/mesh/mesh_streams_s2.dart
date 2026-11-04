import 'dart:convert';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// The magic of an S2 mesh-stream file (`meshes/<stem>.s2vtx`).
const meshStreamsMagic = 0x5632534d; // 'MS2V'

/// The format tag in its header.
const meshStreamsFormat = 'mcsm.s2mesh/1';

/// An S2 D3DMesh's vertex state as shipped, for S2's own shaders
/// (formats/port/slice.md "S2 mesh streams"): Minecraft2.exe binds the
/// mesh's vertex and index buffers unchanged and its input layout converts
/// the stored formats (SN16, UN8 and kin) as the GPU reads them, while the
/// GLB beside it holds decoded, repaired floats for the scene graph
/// (formats/telltale/visual/meshes.md "D3DMesh, S2").
///
/// Layout: `u32 magic 'MS2V', u32 version 1, u32 n`, n bytes of UTF-8 JSON
/// (the header below), zero padding to a multiple of 16, then the payload:
/// each index buffer and vertex buffer as stored, each starting on a
/// multiple of 16 bytes at the offset its header entry gives.
Uint8List encodeMeshStreamsS2(MeshS2 mesh) {
  final payload = BytesBuilder(copy: false);
  int put(Uint8List bytes) {
    final at = payload.length;
    payload.add(bytes);
    final pad = (16 - payload.length % 16) % 16;
    if (pad > 0) payload.add(Uint8List(pad));
    return at;
  }

  final indexBuffers = [
    for (final ib in mesh.indices)
      {'offset': put(Uint8List.sublistView(_le16(ib))), 'count': ib.length},
  ];
  final vertexBuffers = [
    for (final (stride, bytes) in mesh.buffers)
      {'offset': put(bytes), 'stride': stride, 'size': bytes.length},
  ];
  // Dart's ints are signed 64-bit: a CRC above 2^63 goes through BigInt.
  String hex(int v) =>
      BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(16, '0');
  final header = {
    'format': meshStreamsFormat,
    'name': mesh.name,
    'vertexCount': mesh.vertexCount,
    'flags': mesh.flags,
    'indexBuffers': indexBuffers,
    'vertexBuffers': vertexBuffers,
    'attributes': [
      for (final a in mesh.attributes)
        {
          'semantic': a.semantic.name,
          'format': a.format.name,
          'set': a.set,
          'buffer': a.buffer,
          'offset': a.offset,
        },
    ],
    'batches': [
      for (final b in mesh.batches)
        {
          'shadow': b.shadow,
          'startIndex': b.startIndex,
          'numIndices': b.numIndices,
          'minVert': b.minVert,
          'maxVert': b.maxVert,
          'material': b.material,
          'usage': b.usage,
          // Its bounds as T3MeshBatch stores them: the main view culls each
          // batch by its sphere (formats/s2/frame.md "Which batches draw").
          'box': _box(b.raw['mBoundingBox']),
          'sphere': _sphere(b.raw['mBoundingSphere']),
        },
    ],
    'materials': [
      for (final m in mesh.materials)
        {'handle': hex(m.handle), 'baseName': hex(m.baseName)},
    ],
    'bones': [for (final b in mesh.bones) hex(b)],
    'uvTransforms': {
      for (final MapEntry(key: set, value: (scale, offset))
          in mesh.uvTransforms.entries)
        '$set': [...scale, ...offset],
    },
    'positionScale': mesh.data['mPositionScale'],
    'positionOffset': mesh.data['mPositionOffset'],
    'positionWScale': mesh.data['mPositionWScale'],
    // The mesh's bounds as T3MeshData stores them: the cascade cull reads
    // the sphere per batch and the shadow fit the box (formats/s2/
    // lighting.md "The key light's cascades").
    'boundingBox': _box(mesh.data['mBoundingBox']),
    'boundingSphere': _sphere(mesh.data['mBoundingSphere']),
  };
  final json = utf8.encode(jsonEncode(header));
  final headLen = 12 + json.length;
  final pad = (16 - headLen % 16) % 16;
  final out = BytesBuilder(copy: false)
    ..add(_u32s([meshStreamsMagic, 1, json.length]))
    ..add(json)
    ..add(Uint8List(pad))
    ..add(payload.takeBytes());
  return out.takeBytes();
}

List<double>? _vec(Object? v) =>
    v is List ? [for (final x in v) (x as num).toDouble()] : null;

/// A BoundingBox as min then max, null when the mesh lacks one.
List<double>? _box(Object? b) {
  if (b is! MetaObject) return null;
  final lo = _vec(b['mMin']), hi = _vec(b['mMax']);
  return lo == null || hi == null ? null : [...lo, ...hi];
}

/// A Sphere as centre then radius, null when the mesh lacks one.
List<double>? _sphere(Object? s) {
  if (s is! MetaObject) return null;
  final c = _vec(s['mCenter']);
  final r = s['mRadius'];
  return c == null || r is! num ? null : [...c, r.toDouble()];
}

Uint8List _u32s(List<int> v) {
  final b = ByteData(v.length * 4);
  for (var i = 0; i < v.length; i++) {
    b.setUint32(i * 4, v[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

Uint8List _le16(Uint16List v) {
  final b = ByteData(v.length * 2);
  for (var i = 0; i < v.length; i++) {
    b.setUint16(i * 2, v[i], Endian.little);
  }
  return b.buffer.asUint8List();
}
