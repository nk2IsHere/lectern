import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../materials/materials.dart';
import '../shadows/shadows.dart';
import 'skinned_bounds.dart';

/// A GLB file as the look reads it: its JSON chunk decoded once, and its
/// bytes read only when a reader needs the binary chunk (perf4: a scene's
/// load read every GLB whole three times, once each for the materials,
/// the caster bounds and the skinned bounds, and decoded its JSON three
/// times; only the skinned bounds read the binary, and only for a GLB with
/// skins).
final class GlbSource {
  GlbSource._(this.path, this.json, this.jsonLength);

  /// Reads [path]'s header and JSON chunk.
  factory GlbSource.read(String path) {
    final f = File(path).openSync();
    try {
      final head = f.readSync(20);
      final len = ByteData.sublistView(head).getUint32(12, Endian.little);
      final json = jsonDecode(utf8.decode(f.readSync(len)));
      return GlbSource._(path, json as Map<String, Object?>, len);
    } finally {
      f.closeSync();
    }
  }

  final String path;

  /// The JSON chunk.
  final Map<String, Object?> json;

  /// The JSON chunk's length (the binary chunk's header follows it).
  final int jsonLength;

  /// The whole file (read when first asked).
  late final Uint8List bytes = File(path).readAsBytesSync();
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
