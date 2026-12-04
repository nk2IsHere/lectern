import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

/// The mesh in a glb that holds an S2 mesh's buffers as stored.
String meshStreamsName(String mesh) => '$mesh streams';

/// glTF's component type and whether it is normalised, per stored format.
const _components = {
  T3VertexFormat.f32x2: (5126, false),
  T3VertexFormat.f32x3: (5126, false),
  T3VertexFormat.sn16x2: (5122, true),
  T3VertexFormat.un16x2: (5123, true),
  T3VertexFormat.sn16x4: (5122, true),
  T3VertexFormat.un16x4: (5123, true),
  T3VertexFormat.u8x4: (5121, false),
  T3VertexFormat.sn8x4: (5120, true),
  T3VertexFormat.un8x4: (5121, true),
};

/// The glTF attribute of a stored attribute, `_STORED_<SEMANTIC>_<set>`. An
/// application-specific name starts with an underscore, and these values are
/// as stored, not glTF's. The position is plain floats and every primitive
/// needs one, and it is glTF's `POSITION`.
String meshStreamAttribute(String semantic, int set) =>
    semantic == 'position' && set == 0
    ? 'POSITION'
    : '_STORED_${semantic.toUpperCase()}_$set';

/// [glb] (a new file when null) with [mesh]'s vertex state as shipped, for S2's
/// own shaders (formats/port/slice.md "S2 mesh streams"): Minecraft2.exe binds
/// a mesh's vertex and index buffers unchanged and its input layout converts
/// the stored formats as the GPU reads them, while the glb's own mesh holds
/// decoded floats for the scene graph.
///
/// The buffers go in the binary chunk as stored, with accessors over them; an
/// extra mesh no node uses has a primitive per batch, its index range and its
/// stored attributes, so viewers never draw it. What the renderer needs beyond
/// that rides as plain values in the primitives' and the mesh's extras.
Uint8List withMeshStreams(Uint8List? glb, T3Mesh mesh) {
  final b = glb == null
      ? GltfBuilder(generator: 'mcsm_convert')
      : GltfBuilder.fromGlb(glb);
  final indexViews = [
    for (final ib in mesh.indices) b.addView(_le16(ib), target: 34963),
  ];
  final vertexViews = [
    for (final (stride, bytes) in mesh.buffers)
      b.addView(bytes, target: 34962, stride: stride),
  ];
  final attributes = <String, int>{};
  for (final a in mesh.attributes) {
    final (type, normalized) = _components[a.format]!;
    final name = meshStreamAttribute(a.semantic.name, a.set);
    attributes[name] = b.addAccessor({
      'bufferView': vertexViews[a.buffer],
      'byteOffset': a.offset,
      'componentType': type,
      if (normalized) 'normalized': true,
      'count': mesh.vertexCount,
      'type': a.format.count == 2
          ? 'VEC2'
          : a.format.count == 3
          ? 'VEC3'
          : 'VEC4',
      if (name == 'POSITION') ...?_bounds(mesh, a),
    });
  }
  String hex(int v) =>
      BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(16, '0');
  b.addMesh(
    meshStreamsName(mesh.name),
    [
      for (final (i, batch) in mesh.batches.indexed)
        {
          'attributes': attributes,
          'indices': b.addAccessor({
            'bufferView': indexViews[batch.shadow ? 1 : 0],
            'byteOffset': batch.startIndex * 2,
            'componentType': 5123,
            'count': batch.numIndices,
            'type': 'SCALAR',
          }),
          'extras': {
            'batch': i,
            'shadow': batch.shadow,
            'usage': batch.usage,
            'minVert': batch.minVert,
            'maxVert': batch.maxVert,
            'material': batch.material,
            // Its bounds as T3MeshBatch stores them: the main view culls each
            // batch by its sphere (formats/s2/frame.md "Which batches draw").
            'box': ?_box(batch.raw['mBoundingBox']),
            'sphere': ?_sphere(batch.raw['mBoundingSphere']),
          },
        },
    ],
    extras: {
      'name': mesh.name,
      'flags': mesh.flags,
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
      'boundingBox': ?_box(mesh.data['mBoundingBox']),
      'boundingSphere': ?_sphere(mesh.data['mBoundingSphere']),
      // Each skinning bone's bounds in the bind pose as T3MeshBoneEntry
      // stores them: a rig's self-shadow volume poses their spheres
      // (formats/s2/lighting.md "Cinematic rig shadows").
      'boneBounds': [
        for (final e
            in (mesh.data['mBones'] as List? ?? const []).cast<MetaObject>())
          if (e['mBoneName'] case MetaSymbol(:final crc))
            {
              'bone': hex(crc),
              'box': ?_box(e['mBoundingBox']),
              'sphere': ?_sphere(e['mBoundingSphere']),
            },
      ],
    },
  );
  return b.toGlb();
}

/// glTF's required min and max of a position, from the stored floats.
Map<String, Object?>? _bounds(T3Mesh mesh, T3VertexAttribute a) {
  if (a.format != T3VertexFormat.f32x3 || mesh.vertexCount == 0) return null;
  final (stride, bytes) = mesh.buffers[a.buffer];
  final d = ByteData.sublistView(bytes);
  final lo = List.filled(3, double.infinity);
  final hi = List.filled(3, -double.infinity);
  for (var v = 0; v < mesh.vertexCount; v++) {
    for (var c = 0; c < 3; c++) {
      final x = d.getFloat32(v * stride + a.offset + 4 * c, Endian.little);
      if (x < lo[c]) lo[c] = x;
      if (x > hi[c]) hi[c] = x;
    }
  }
  return {'min': lo, 'max': hi};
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

Uint8List _le16(Uint16List v) {
  final b = ByteData(v.length * 2);
  for (var i = 0; i < v.length; i++) {
    b.setUint16(i * 2, v[i], Endian.little);
  }
  return b.buffer.asUint8List();
}
