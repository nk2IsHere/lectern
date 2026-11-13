import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

/// T3 vertex attribute semantics (GFXPlatformAttribute) as S2 meshes use
/// them. [SRC TelltaleToolLib] [LOCAL every S2 mesh]
enum T3VertexSemantic {
  position,
  normal,
  tangent,
  blendWeight,
  blendIndex,
  color,
  texCoord,
}

/// Vertex formats (GFXPlatformFormat) that occur in S2 meshes: components,
/// bytes per component and how a raw component maps to a float.
/// [SRC TelltaleToolLib] [LOCAL every S2 mesh: unit normals, weights summing to 1]
enum T3VertexFormat {
  f32x2(2, 2, 4),
  f32x3(3, 3, 4),
  sn16x2(23, 2, 2),
  un16x2(24, 2, 2),
  sn16x4(25, 4, 2),
  un16x4(26, 4, 2),
  u8x4(32, 4, 1),
  sn8x4(37, 4, 1),
  un8x4(38, 4, 1);

  const T3VertexFormat(this.code, this.count, this.size);
  final int code, count, size;

  static T3VertexFormat? of(int code) =>
      values.where((f) => f.code == code).firstOrNull;
}

/// One vertex attribute of the mesh's vertex state.
class T3VertexAttribute {
  T3VertexAttribute(
    this.semantic,
    this.format,
    this.set,
    this.buffer,
    this.offset,
  );
  final T3VertexSemantic semantic;
  final T3VertexFormat format;
  final int set, buffer, offset;
}

/// One T3MeshBatch: a run of the default (shadow: false) or shadow index
/// buffer drawn with one material.
class T3MeshBatch {
  T3MeshBatch(this.raw, {required this.shadow})
    : usage = raw['mBatchUsage'] as int,
      minVert = raw['mMinVertIndex'] as int,
      maxVert = raw['mMaxVertIndex'] as int,
      startIndex = raw['mStartIndex'] as int,
      numPrimitives = raw['mNumPrimitives'] as int,
      numIndices = raw['mNumIndices'] as int,
      material = raw['mMaterialIndex'] as int;
  final MetaObject raw;
  final bool shadow;
  final int usage, minVert, maxVert, startIndex, numPrimitives, numIndices;
  final int material;
}

/// One T3MeshMaterial with the embedded PropertySet its handle names.
class T3MeshMaterial {
  T3MeshMaterial(this.raw, this.properties);
  final MetaObject raw;
  final MetaPropertySet? properties;

  int get handle => (raw['mhMaterial'] as MetaHandle).crc;
  int get baseName => (raw['mBaseMaterialName'] as MetaSymbol).crc;

  /// The `Handle<T3Texture>` properties: key CRC → texture name CRC.
  Map<int, int> get textures => {
    for (final g in properties?.groups ?? const <MetaPropGroup>[])
      if (g.typeName == 'Handle<T3Texture>')
        for (final (k, v) in g.entries)
          if (v is MetaHandle && v.crc != 0) k: v.crc,
  };
}

/// S2 D3DMesh (v45, v46) with its T3MeshData: vertex attributes, U16 index
/// buffers, batches, materials and skinning palette (see
/// formats/telltale/visual/meshes.md "D3DMesh, S2").
class T3Mesh {
  T3Mesh._(
    this.name,
    this.raw,
    this.data,
    this.attributes,
    this.indices,
    this.batches,
    this.materials,
    this.bones,
    this.vertexCount,
    this._buffers,
    this._uvTransforms,
  );

  factory T3Mesh.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'D3DMesh' || o.extra['meshData'] is! MetaObject) {
      throw TelltaleFormatError('not an S2 D3DMesh (${o.type})');
    }
    final name = o['mName'] as String;
    final md = o.extra['meshData'] as MetaObject;
    final lods = (md['mLODs'] as List).cast<MetaObject>();
    final states = (md.extra['vertexStates'] as List).cast<MetaObject>();
    if (lods.length > 1 || states.length > 1) {
      throw TelltaleFormatError(
        '$name: ${lods.length} LODs, ${states.length} vertex states',
      );
    }
    final vertexCount = md['mVertexCount'] as int;
    final attrs = <T3VertexAttribute>[];
    final indices = <Uint16List>[];
    final buffers = <(int, Uint8List)>[];
    var pos = 0;
    Uint8List take(int n) {
      if (pos + n > f.async.length) {
        throw TelltaleFormatError(
          '$name: buffers need ${pos + n} bytes, async section ${f.async.length}',
        );
      }
      return Uint8List.sublistView(f.async, pos, pos += n);
    }

    for (final vs in states) {
      for (final b in (vs.extra['indexBuffers'] as List).cast<MetaObject>()) {
        if (b['mBufferFormat'] != 16 || b['mStride'] != 2) {
          throw TelltaleFormatError(
            '$name: index buffer format ${b['mBufferFormat']} stride ${b['mStride']}',
          );
        }
        final bytes = take((b['mCount'] as int) * 2);
        final bd = ByteData.sublistView(bytes);
        indices.add(
          Uint16List.fromList([
            for (var i = 0; i < bytes.length; i += 2)
              bd.getUint16(i, Endian.little),
          ]),
        );
      }
      for (final b in (vs.extra['vertexBuffers'] as List).cast<MetaObject>()) {
        final count = b['mCount'] as int, stride = b['mStride'] as int;
        if (count != vertexCount) {
          throw TelltaleFormatError(
            '$name: vertex buffer of $count, mesh has $vertexCount vertices',
          );
        }
        buffers.add((stride, take(count * stride)));
      }
      for (final a in (vs.extra['attributes'] as List).cast<List>()) {
        final x = a.cast<int>();
        final fmt =
            T3VertexFormat.of(x[1]) ??
            (throw TelltaleFormatError('$name: vertex format ${x[1]}'));
        if (x[0] < 0 || x[0] >= T3VertexSemantic.values.length) {
          throw TelltaleFormatError('$name: vertex attribute ${x[0]}');
        }
        if (x[3] >= buffers.length ||
            x[4] + fmt.count * fmt.size > buffers[x[3]].$1) {
          throw TelltaleFormatError(
            '$name: attribute ${x[0]}/${x[2]} outside buffer ${x[3]}',
          );
        }
        attrs.add(
          T3VertexAttribute(
            T3VertexSemantic.values[x[0]],
            fmt,
            x[2],
            x[3],
            x[4],
          ),
        );
      }
    }
    if (pos != f.async.length) {
      throw TelltaleFormatError(
        '$name: ${f.async.length - pos} bytes after the vertex buffers',
      );
    }
    final batches = <T3MeshBatch>[];
    for (final lod in lods) {
      for (final (k, shadow) in const [(0, false), (1, true)]) {
        for (final b in (lod['mBatches[$k]'] as List).cast<MetaObject>()) {
          final batch = T3MeshBatch(b, shadow: shadow);
          final ib = indices.length > k ? indices[k] : null;
          final end = batch.startIndex + batch.numIndices;
          if (ib == null ||
              end > ib.length ||
              batch.numIndices != 3 * batch.numPrimitives) {
            throw TelltaleFormatError(
              '$name: batch [${batch.startIndex}, $end) outside index buffer $k',
            );
          }
          for (var i = batch.startIndex; i < end; i++) {
            if (ib[i] >= vertexCount) {
              throw TelltaleFormatError(
                '$name: index ${ib[i]} >= vertex count $vertexCount',
              );
            }
          }
          batches.add(batch);
        }
      }
    }
    final resources = {
      for (final (s, _, v)
          in (o.extra['internalResources'] as List)
              .cast<(MetaSymbol, String, Object?)>())
        s.crc: v,
    };
    final materials = [
      for (final m in (md['mMaterials'] as List).cast<MetaObject>())
        T3MeshMaterial(
          m,
          resources[(m['mhMaterial'] as MetaHandle).crc] as MetaPropertySet?,
        ),
    ];
    for (final b in batches) {
      if (b.material < 0 || b.material >= materials.length) {
        throw TelltaleFormatError('$name: batch material ${b.material}');
      }
    }
    final pScale = (md['mPositionScale'] as List).cast<double>();
    final pOffset = (md['mPositionOffset'] as List).cast<double>();
    final pW = (md['mPositionWScale'] as List).cast<double>();
    if (pScale.any((v) => v != 1) ||
        pOffset.any((v) => v != 0) ||
        pW.any((v) => v != 0)) {
      throw TelltaleFormatError('$name: quantised positions');
    }
    return T3Mesh._(
      name,
      o,
      md,
      attrs,
      indices,
      batches,
      materials,
      [
        for (final lod in lods)
          for (final b in (lod['mBones'] as List).cast<MetaSymbol>()) b.crc,
      ],
      vertexCount,
      buffers,
      {
        for (final (set, t)
            in (md.extra['texCoordTransforms'] as List)
                .cast<(int, MetaObject)>())
          set: (
            (t['mScale'] as List).cast<double>(),
            (t['mOffset'] as List).cast<double>(),
          ),
      },
    );
  }

  final String name;

  /// The D3DMesh object (lightmap members, internal resources) and its
  /// T3MeshData.
  final MetaObject raw, data;
  final List<T3VertexAttribute> attributes;

  /// Index buffer 0 (default batches) and 1 (shadow batches), when present.
  final List<Uint16List> indices;
  final List<T3MeshBatch> batches;
  final List<T3MeshMaterial> materials;

  /// The skinning palette: blend index k names bone symbol [bones][k].
  final List<int> bones;
  final int vertexCount;
  final List<(int, Uint8List)> _buffers;
  final Map<int, (List<double>, List<double>)> _uvTransforms;

  /// The vertex buffers as shipped: (stride, bytes), in buffer order.
  List<(int, Uint8List)> get buffers => _buffers;

  /// Every texture coordinate set's UV transform (scale, offset).
  Map<int, (List<double>, List<double>)> get uvTransforms => _uvTransforms;

  int get flags => data['mFlags'] as int;
  bool get skinned => bones.isNotEmpty;

  T3VertexAttribute? attribute(T3VertexSemantic s, [int set = 0]) =>
      attributes.where((a) => a.semantic == s && a.set == set).firstOrNull;

  /// The UV transform (scale, offset) of texture coordinate [set], if any.
  (List<double>, List<double>)? uvTransform(int set) => _uvTransforms[set];

  /// Decoded floats, `format.count` per vertex: F32 as is, SN16 / 32767 and
  /// SN8 / 127 (clamped to −1), UN16 / 65535, UN8 / 255, U8 raw; texture
  /// coordinates then × scale + offset of their set's UV transform.
  /// [LOCAL formats/telltale/visual/meshes.md "UV dequantisation"]
  Float32List decode(T3VertexAttribute a) {
    final (stride, data) = _buffers[a.buffer];
    final bd = ByteData.sublistView(data);
    final n = a.format.count;
    final out = Float32List(vertexCount * n);
    for (var v = 0; v < vertexCount; v++) {
      final base = v * stride + a.offset;
      for (var k = 0; k < n; k++) {
        out[v * n + k] = switch (a.format) {
          T3VertexFormat.f32x2 ||
          T3VertexFormat.f32x3 => bd.getFloat32(base + 4 * k, Endian.little),
          T3VertexFormat.sn16x2 || T3VertexFormat.sn16x4 =>
            (bd.getInt16(base + 2 * k, Endian.little) / 32767.0).clamp(-1, 1),
          T3VertexFormat.un16x2 || T3VertexFormat.un16x4 =>
            bd.getUint16(base + 2 * k, Endian.little) / 65535.0,
          T3VertexFormat.sn8x4 => (bd.getInt8(base + k) / 127.0).clamp(-1, 1),
          T3VertexFormat.un8x4 => data[base + k] / 255.0,
          T3VertexFormat.u8x4 => data[base + k].toDouble(),
        };
      }
    }
    final t = a.semantic == T3VertexSemantic.texCoord
        ? uvTransform(a.set)
        : null;
    if (t != null && n == 2) {
      final (scale, offset) = t;
      for (var v = 0; v < vertexCount; v++) {
        out[v * 2] = out[v * 2] * scale[0] + offset[0];
        out[v * 2 + 1] = out[v * 2 + 1] * scale[1] + offset[1];
      }
    }
    return out;
  }

  /// The raw bytes of a U8×4 / UN8×4 attribute (blend indices, colours),
  /// four per vertex.
  Uint8List bytes(T3VertexAttribute a) {
    if (a.format.size != 1) {
      throw TelltaleFormatError('$name: ${a.format} is not a byte attribute');
    }
    final (stride, data) = _buffers[a.buffer];
    final out = Uint8List(vertexCount * 4);
    for (var v = 0; v < vertexCount; v++) {
      out.setRange(v * 4, v * 4 + 4, data, v * stride + a.offset);
    }
    return out;
  }

  /// [b]'s indices into the vertex buffers.
  Uint16List batchIndices(T3MeshBatch b) => Uint16List.sublistView(
    indices[b.shadow ? 1 : 0],
    b.startIndex,
    b.startIndex + b.numIndices,
  );
}
