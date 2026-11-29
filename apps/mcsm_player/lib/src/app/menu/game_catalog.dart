// The game folder as the main menu lists it, each season's episodes in
// order and the scenes sliced on their own such as the treehouse and the
// treasure room, read from the overlays' manifests without a session.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// One playable overlay of the game folder.
final class CatalogEntry {
  const CatalogEntry({
    required this.name,
    required this.path,
    required this.season,
    required this.episodeSet,
    required this.scene,
  });

  /// The overlay's folder name, such as `ep201` or `adv_forestTreehouse`.
  final String name;
  final String path;

  /// 1 or 2.
  final int season;

  /// The episode's resource set, such as `Minecraft201`.
  final String episodeSet;

  /// The overlay's first scene, for a scene slice the one it plays.
  final String scene;

  /// The episode's number within its season, from its set's last digits.
  int get number =>
      int.tryParse(episodeSet.substring(episodeSet.length - 2)) ?? 1;

  /// An episode slice (`ep<n>`) plays the episode from its start. Any other
  /// overlay is one scene sliced on its own, played from its seed.
  bool get isEpisode => RegExp(r'^ep\d{3}$').hasMatch(name);

  /// The scene's name in words, "Order Hall Treasure Room" for
  /// `adv_orderHallTreasureRoom201`.
  String get sceneWords {
    var s = scene.replaceAll('.scene', '').replaceFirst(RegExp(r'^adv_'), '');
    s = s.replaceAll(RegExp(r'\d+$'), '');
    s = s.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    return s.isEmpty ? name : s[0].toUpperCase() + s.substring(1);
  }
}

/// The playable overlays of [root], by default the game folder, by season.
/// The episodes come first in order, then the scene slices by episode.
Map<int, List<CatalogEntry>> readCatalog([String? root]) {
  final dir = Directory(root ?? gameDir());
  final out = <int, List<CatalogEntry>>{};
  if (!dir.existsSync()) return out;
  for (final d in dir.listSync().whereType<Directory>()) {
    final name = d.uri.pathSegments.where((p) => p.isNotEmpty).last;
    final head = _head(File('${d.path}/manifest.json'));
    if (head == null) continue;
    final season = RegExp(r'"season"\s*:\s*"s(\d)"').firstMatch(head)?[1];
    final set = RegExp(r'"episodeSet"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    final scene = RegExp(r'"scene"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    if (season == null || set == null) continue;
    final e = CatalogEntry(
      name: name,
      path: '${dir.path}/$name',
      season: int.parse(season),
      episodeSet: set,
      scene: scene ?? '',
    );
    (out[e.season] ??= []).add(e);
  }
  for (final list in out.values) {
    list.sort((a, b) {
      if (a.isEpisode != b.isEpisode) return a.isEpisode ? -1 : 1;
      final n = a.number.compareTo(b.number);
      return n != 0 ? n : a.name.compareTo(b.name);
    });
  }
  return out;
}

/// The episode slice of [catalog] that plays [episodeSet], or null.
CatalogEntry? episodeOf(
  Map<int, List<CatalogEntry>> catalog,
  String episodeSet,
) {
  for (final list in catalog.values) {
    for (final e in list) {
      if (e.isEpisode &&
          e.episodeSet.toLowerCase() == episodeSet.toLowerCase()) {
        return e;
      }
    }
  }
  return null;
}

/// The manifest's first 64 KB. Its boot facts come before its agents and
/// files, and the whole file is megabytes.
String? _head(File f) {
  if (!f.existsSync()) return null;
  final raf = f.openSync();
  try {
    return utf8.decode(raf.readSync(65536), allowMalformed: true);
  } finally {
    raf.closeSync();
  }
}
