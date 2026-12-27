import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../materials/materials.dart';
import '../shadows/shadows.dart';
import 'skinned_bounds.dart';

/// A GLB file as the look reads it: its JSON chunk decoded once, and its
/// bytes read only when a reader needs the binary chunk: the materials, the
/// caster bounds and the skinned bounds share one read, and only the skinned
/// bounds of a GLB with skins need the binary.
final class GlbSource {
  GlbSource._(this.file, this.json, this.jsonLength);

  /// Reads [path]'s header and JSON chunk.
  factory GlbSource.read(String path) => GlbSource.of(GameFile.file(path));

  /// Reads [file]'s header and JSON chunk.
  factory GlbSource.of(GameFile file) {
    final head = file.range(0, 20);
    final len = ByteData.sublistView(head).getUint32(12, Endian.little);
    final json = jsonDecode(utf8.decode(file.range(20, len)));
    return GlbSource._(file, json as Map<String, Object?>, len);
  }

  final GameFile file;

  /// The JSON chunk.
  final Map<String, Object?> json;

  /// The JSON chunk's length (the binary chunk's header follows it).
  final int jsonLength;

  /// The whole file (read when first asked).
  late final Uint8List bytes = file.bytes();

  // alloc-cold: once per primitive that a look asks for.
  /// The corners of the triangles of primitive [number] in mesh then
  /// primitive order, three numbers each, or null without plain positions.
  Float32List? cornersOf(int number) => _cornerValues(number, 'POSITION', 3);

  // alloc-cold: as [cornersOf].
  /// The colours of the corners that [cornersOf] gives, four numbers from 0 to 1
  /// each, or null for a primitive without them.
  Float32List? cornerColours(int number) => _cornerValues(number, 'COLOR_0', 4);

  // alloc-cold: as [cornersOf].
  /// The joints of the corners that [cornersOf] gives, four numbers each, or
  /// null for a primitive without a skin.
  Float32List? cornerJoints(int number) => _cornerValues(number, 'JOINTS_0', 4);

  // alloc-cold: as [cornersOf].
  Float32List? _cornerValues(int number, String attribute, int size) {
    final primitives = [
      for (final m in (json['meshes'] as List? ?? const []).cast<Map>())
        ...(m['primitives'] as List).cast<Map>(),
    ];
    if (number >= primitives.length) return null;
    final p = primitives[number];
    final values = _data((p['attributes'] as Map)[attribute] as int?);
    final indices = _data(p['indices'] as int?);
    if (values == null || indices == null) return null;
    final (points, start, stride, _, kind) = values;
    final (list, first, _, count, indexKind) = indices;
    final width = switch (kind) {
      5126 => 4,
      5123 => 2,
      5121 => 1,
      _ => 0,
    };
    if (width == 0 || attribute == 'POSITION' && width != 4) return null;
    final unit = attribute == 'COLOR_0';
    final out = Float32List(count * size);
    for (var i = 0; i < count; i++) {
      final v = switch (indexKind) {
        5123 => list.getUint16(first + 2 * i, Endian.little),
        5125 => list.getUint32(first + 4 * i, Endian.little),
        _ => list.getUint8(first + i),
      };
      final row = start + v * (stride == 0 ? width * size : stride);
      for (var k = 0; k < size; k++) {
        out[size * i + k] = switch (kind) {
          5126 => points.getFloat32(row + 4 * k, Endian.little),
          5123 =>
            points.getUint16(row + 2 * k, Endian.little) / (unit ? 65535 : 1),
          _ => points.getUint8(row + k) / (unit ? 255 : 1),
        };
      }
    }
    return out;
  }

  // alloc-cold: as [cornersOf].
  /// The bytes of accessor [at] with its first byte, its stride, its count
  /// and its component type.
  (ByteData, int, int, int, int)? _data(int? at) {
    if (at == null) return null;
    final a = (json['accessors'] as List)[at] as Map;
    final view = a['bufferView'] as int?;
    if (view == null) return null;
    final v = (json['bufferViews'] as List)[view] as Map;
    final bytes = file.range(
      20 + jsonLength + 8 + (v['byteOffset'] as int? ?? 0),
      v['byteLength'] as int,
    );
    return (
      ByteData.sublistView(bytes),
      a['byteOffset'] as int? ?? 0,
      v['byteStride'] as int? ?? 0,
      a['count'] as int,
      a['componentType'] as int,
    );
  }
}

/// The materials, caster bounds and skinned bounds of the GLB at [path]
/// ([TtMaterial.readGlb], [MeshBounds.readGlb], [SkinnedMeshBounds.readGlb]
/// from one read).
(
  Map<String, TtMaterial>,
  Map<String, MeshBounds>,
  Map<String, SkinnedMeshBounds>,
)
readLookGlb(String path) {
  final g = GlbSource.read(path);
  return (
    TtMaterial.fromGlb(g),
    MeshBounds.fromGlb(g),
    SkinnedMeshBounds.fromGlb(g),
  );
}
