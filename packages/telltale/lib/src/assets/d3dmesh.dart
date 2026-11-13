import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';
import 'half.dart';

class D3dVertexComponent {
  D3dVertexComponent(
    this.slot,
    this.buffer,
    this.offset,
    this.count,
    this.type,
  );
  final int slot, buffer, offset, count, type;
}

class D3dTextureRef {
  D3dTextureRef(this.texture, this.flags, this.nameSymbol);
  final int texture, flags, nameSymbol;
}

class D3dTriangleSet {
  D3dTriangleSet(this.raw)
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

/// Bytes per component for the S1 vertex component types (F32, U8N, S16N, U8, F16).
const _typeSize = {1: 4, 3: 1, 4: 2, 8: 1, 11: 2};

/// S1 D3DMesh (v18) — docs/formats/visual.md.
class D3dMesh {
  D3dMesh._(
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

  factory D3dMesh.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'D3DMesh') {
      throw TelltaleFormatError('not a D3DMesh (${o.type})');
    }
    final name = o['mName'] as String;
    final idx = o.extra['indexData'] as Uint8List;
    final indices = Uint16List.fromList([
      for (var i = 0; i < idx.length; i += 2) idx[i] | (idx[i + 1] << 8),
    ]);
    final vbs = (o.extra['vertexBuffers'] as List)
        .cast<(MetaObject, Uint8List)>();
    final components = <int, D3dVertexComponent>{};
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
      final stride = vb['mVertSize'] as int;
      if (data.length < n * stride) {
        throw TelltaleFormatError(
          '$name: vertex buffer $b holds ${data.length} bytes, needs ${n * stride}',
        );
      }
      for (var slot = 0; slot < comps.length; slot++) {
        final c = comps[slot];
        final count = c['mCount'] as int, type = c['mType'] as int;
        if (count > 0 && n > 0) {
          final size = _typeSize[type];
          if (size == null || count > 4) {
            throw TelltaleFormatError(
              '$name: vertex slot $slot has type $type × $count',
            );
          }
          if ((c['mOffset'] as int) + count * size > stride) {
            throw TelltaleFormatError(
              '$name: vertex slot $slot overruns the $stride-byte vertex',
            );
          }
          components[slot] = D3dVertexComponent(
            slot,
            b,
            c['mOffset'] as int,
            count,
            type,
          );
        }
      }
    }
    final sets = [
      for (final s in (o['mTriangleSets'] as List).cast<MetaObject>())
        D3dTriangleSet(s),
    ];
    final palettes = (o['mBonePalettes'] as List).length;
    for (var i = 0; i < sets.length; i++) {
      final s = sets[i];
      final end = s.startIndex + 3 * s.numPrimitives;
      if (s.startIndex < 0 || end > indices.length) {
        throw TelltaleFormatError(
          '$name: triangle set $i [${s.startIndex}, $end) runs past the index buffer (${indices.length})',
        );
      }
      if (s.bonePalette < -1 || s.bonePalette >= palettes) {
        throw TelltaleFormatError(
          '$name: triangle set $i uses bone palette ${s.bonePalette} of $palettes',
        );
      }
      for (var k = s.startIndex; k < end; k++) {
        if (indices[k] >= vertexCount) {
          throw TelltaleFormatError(
            '$name: triangle set $i has index ${indices[k]} >= vertex count $vertexCount',
          );
        }
      }
    }
    return D3dMesh._(
      name,
      o['mFlags'] as int,
      sets,
      [
        for (final slot in (o['mTextures'] as List).cast<List>())
          [
            for (final t in slot.cast<MetaObject>())
              D3dTextureRef(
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
  final List<D3dTriangleSet> sets;
  final List<List<D3dTextureRef>> textures;
  final List<List<int>> bonePalettes;
  final Uint16List indices;
  final int vertexCount;
  final List<(int, Uint8List)> _buffers;
  final Map<int, D3dVertexComponent> _components;
  final MetaObject raw;

  D3dVertexComponent? component(int slot) => _components[slot];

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
