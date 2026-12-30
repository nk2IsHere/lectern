// The box of a mesh file of the game.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart' show sliceGameFile;

// alloc-cold: some times in a game
/// The lowest and the highest corner of the places in the mesh [mesh] of [slice],
/// from the head of its glb. Null for a mesh that is not there.
List<double>? meshBox(String slice, String mesh) {
  const own = '.d3dmesh';
  final stem = mesh.endsWith(own)
      ? mesh.substring(0, mesh.length - own.length)
      : mesh;
  final file = sliceGameFile(slice, 'meshes/$stem.glb');
  if (file == null || file.length < 20) return null;
  final n = ByteData.sublistView(
    file.range(0, 20),
  ).getUint32(12, Endian.little);
  final root = jsonDecode(utf8.decode(file.range(20, n))) as Map;
  final accessors = root['accessors'] as List;
  final box = [
    for (var i = 0; i < 6; i++)
      i < 3 ? double.infinity : double.negativeInfinity,
  ];
  for (final m in root['meshes'] as List) {
    for (final p in (m as Map)['primitives'] as List) {
      final at =
          accessors[((p as Map)['attributes'] as Map)['POSITION'] as int];
      final low = (at as Map)['min'], high = at['max'];
      if (low is! List || high is! List) continue;
      for (var i = 0; i < 3; i++) {
        box[i] = math.min(box[i], (low[i] as num).toDouble());
        box[3 + i] = math.max(box[3 + i], (high[i] as num).toDouble());
      }
    }
  }
  return box.first.isFinite ? box : null;
}
