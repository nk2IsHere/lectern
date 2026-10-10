import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';
import 'half.dart';

class VertexComponentS1 {
  VertexComponentS1(this.slot, this.buffer, this.offset, this.count, this.type);
  final int slot, buffer, offset, count, type;
}

class TextureRefS1 {
  TextureRefS1(this.texture, this.flags, this.nameSymbol);
  final int texture, flags, nameSymbol;
}

class TriangleSetS1 {
  TriangleSetS1(this.raw)
    : flags = raw['mFlags'] as int,
      bonePalette = raw['mBonePaletteIndex'] as int,
      minVert = raw['mMinVertIndex'] as int,
      maxVert = raw['mMaxVertIndex'] as int,
      startIndex = raw['mStartIndex'] as int,
      numPrimitives = raw['mNumPrimitives'] as int,
      txIndex = (raw['mTxIndex'] as List).cast<int>();
  final MetaObject raw;
  final int flags, bonePalette, minVert, maxVert, startIndex, numPrimitives;
  final List<int> txIndex;
}

/// S1 D3DMesh (v18) — docs/formats/visual.md.
class MeshS1 {
  MeshS1._(
    this.name,
    this.flags,
    this.sets,
    this.textures,
    this.bonePalettes,
    this.indices,
    this.vertexCount,
    this._buffers,
    this._components,
    this.raw,
  );

  factory MeshS1.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'D3DMesh') {
      throw TelltaleFormatError('not a D3DMesh (${o.type})');
    }
    final idx = o.extra['indexData'] as Uint8List;
    final indices = Uint16List.fromList([
      for (var i = 0; i < idx.length; i += 2) idx[i] | (idx[i + 1] << 8),
    ]);
    final vbs = (o.extra['vertexBuffers'] as List)
        .cast<(MetaObject, Uint8List)>();
    final components = <int, VertexComponentS1>{};
    var vertexCount = 0;
    final buffers = <(int stride, Uint8List data)>[];
    for (var b = 0; b < vbs.length; b++) {
      final (vb, data) = vbs[b];
      final n = vb['mNumVerts'] as int;
      if (n > 0) {
        if (vertexCount != 0 && n != vertexCount) {
          throw TelltaleFormatError(
            'vertex buffers disagree on vertex count ($vertexCount vs $n)',
          );
        }
        vertexCount = n;
      }
      buffers.add((vb['mVertSize'] as int, data));
      final comps = (vb['mVertexComponents'] as List).cast<MetaObject>();
      for (var slot = 0; slot < comps.length; slot++) {
        final c = comps[slot];
        if ((c['mCount'] as int) > 0 && n > 0) {
          components[slot] = VertexComponentS1(
            slot,
            b,
            c['mOffset'] as int,
            c['mCount'] as int,
            c['mType'] as int,
          );
        }
      }
    }
    return MeshS1._(
      o['mName'] as String,
      o['mFlags'] as int,
      [
        for (final s in (o['mTriangleSets'] as List).cast<MetaObject>())
          TriangleSetS1(s),
      ],
      [
        for (final slot in (o['mTextures'] as List).cast<List>())
          [
            for (final t in slot.cast<MetaObject>())
              TextureRefS1(
                (t['mName'] as MetaHandle).crc,
                t['mFlags'] as int,
                (t['mNameSymbol'] as MetaSymbol).crc,
              ),
          ],
      ],
      [
        for (final p in (o['mBonePalettes'] as List).cast<List>())
          [
            for (final e in p.cast<MetaObject>())
              (e['mBoneName'] as MetaSymbol).crc,
          ],
      ],
      indices,
      vertexCount,
      buffers,
      components,
      o,
    );
  }

  final String name;
  final int flags;
  final List<TriangleSetS1> sets;
  final List<List<TextureRefS1>> textures;
  final List<List<int>> bonePalettes;
  final Uint16List indices;
  final int vertexCount;
  final List<(int, Uint8List)> _buffers;
  final Map<int, VertexComponentS1> _components;
  final MetaObject raw;

  VertexComponentS1? component(int slot) => _components[slot];

  /// Decoded floats, `count` per vertex (U8N → [0,1], S16N → [-1,1], F16/F32 as is).
  Float32List attribute(int slot) {
    final c =
        _components[slot] ??
        (throw TelltaleFormatError('mesh $name has no vertex slot $slot'));
    final (stride, data) = _buffers[c.buffer];
    final bd = ByteData.sublistView(data);
    final out = Float32List(vertexCount * c.count);
    for (var v = 0; v < vertexCount; v++) {
      final base = v * stride + c.offset;
      for (var k = 0; k < c.count; k++) {
        out[v * c.count + k] = switch (c.type) {
          1 => bd.getFloat32(base + 4 * k, Endian.little),
          3 => data[base + k] / 255.0,
          4 => (bd.getInt16(base + 2 * k, Endian.little) / 32767.0).clamp(
            -1.0,
            1.0,
          ),
          8 => data[base + k].toDouble(),
          11 => halfToDouble(bd.getUint16(base + 2 * k, Endian.little)),
          _ => throw TelltaleFormatError(
            'mesh $name: unknown vertex component type ${c.type} (slot $slot)',
          ),
        };
      }
    }
    return out;
  }

  /// Raw unsigned bytes of a U8/U8N slot (blend indices), `count` per vertex.
  Uint8List attributeBytes(int slot) {
    final c =
        _components[slot] ??
        (throw TelltaleFormatError('mesh $name has no vertex slot $slot'));
    if (c.type != 3 && c.type != 8) {
      throw TelltaleFormatError('slot $slot is not a byte component');
    }
    final (stride, data) = _buffers[c.buffer];
    final out = Uint8List(vertexCount * c.count);
    for (var v = 0; v < vertexCount; v++) {
      out.setRange(v * c.count, (v + 1) * c.count, data, v * stride + c.offset);
    }
    return out;
  }
}
