// The rewriters of the migrations' kind `rewrite`. Each changes the files of
// one overlay of the game folder in place from that overlay's own files, with
// no install and no slicer run, and leaves the overlay as the current slicer
// would write it.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_rewrite_ktx2.dart';

/// A rewriter changes the overlay at the folder `dir` in place and returns
/// the count of files it changed or removed. A packed overlay's archive is
/// written again with its entries in the given `order` of first need, then
/// by path.
typedef Rewriter = int Function(String dir, List<String> order);

/// The rewriters that migrations can name, by name.
const rewriters = <String, Rewriter>{
  'dropTextureSidecars': dropTextureSidecars,
  'ktx2Images': ktx2Images,
};

// alloc-cold: once per overlay of a migration.
/// Removes the texture descriptions `textures/<stem>.json` of the overlay
/// [dir] whose `textures/<stem>.ktx2` its view holds, which carries the same
/// values, and their names from its `assets.json`. A packed overlay keeps its
/// form: its archive is written again without them, in [order]. Returns the
/// count of descriptions removed.
int dropTextureSidecars(String dir, List<String> order) {
  final drop = <String>{};
  for (final e in overlayEntries(dir, 'textures')) {
    final rel = e.rel;
    if (e.file == null || !rel.endsWith('.json')) continue;
    final ktx2 = '${rel.substring(0, rel.length - '.json'.length)}.ktx2';
    if (sliceGameFile(dir, ktx2) != null) drop.add(rel);
  }
  if (drop.isEmpty) return 0;
  final lower = {for (final p in drop) p.toLowerCase()};
  final assets = overlayGameFile(dir, assetsFile);
  final packed = PackedLayer.packedAt(dir);
  if (assets != null) {
    final entries = [
      for (final a in jsonDecode(assets.readAsString()) as List)
        (a as Map).cast<String, Object?>(),
    ];
    for (final a in entries) {
      if (a['outputs'] case final List outputs) {
        a['outputs'] = [
          for (final o in outputs)
            if (!lower.contains('$o'.toLowerCase())) o,
        ];
      }
    }
    File('$dir/$assetsFile').writeAsStringSync(assetsJson(entries));
  }
  for (final p in drop) {
    final f = File('$dir/$p');
    if (f.existsSync()) f.deleteSync();
  }
  if (packed) packOverlay(dir, order: order, remove: drop, check: true);
  SliceOverlays.forget(dir);
  PackedLayer.forget(dir);
  return drop.length;
}
