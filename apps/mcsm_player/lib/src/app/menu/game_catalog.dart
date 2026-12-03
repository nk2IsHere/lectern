// The game folder as the main menu lists it, each season's episodes in
// order and the scenes sliced on their own such as the treehouse and the
// treasure room, read from the overlays' manifests without a session.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart';

/// An overlay that the player does not play as it is: its [fit] and its
/// [overlay] by name, the episode's own or one it depends on, such as `s1`.
typedef OverlayProblem = ({OverlayFit fit, String overlay});

/// One playable overlay of the game folder.
final class CatalogEntry {
  const CatalogEntry({
    required this.name,
    required this.path,
    required this.season,
    required this.episodeSet,
    required this.scene,
    this.jesse = 'male',
    this.overlays = const {},
    this.problem,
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

  /// The Jesse whose voice sets the slice mounts, `male` or `female`
  /// (its profile's `jesse`). The other Jesse's meshes, chores and lines
  /// are not in it.
  final String jesse;

  /// The overlays of the other Jesse that play the same episode, by
  /// [jesse]'s values, such as `ep101_female` beside `ep101`.
  final Map<String, String> overlays;

  /// The overlay that this player does not play with the reason, the overlay
  /// at [path] or one it depends on. Null when the player plays it.
  final OverlayProblem? problem;

  /// The episode holds [voice]'s Jesse, `male` or `female`, in its own
  /// overlay or in one beside it.
  bool holds(String voice) => voice == jesse || overlays.containsKey(voice);

  /// The entry that plays [voice]'s Jesse: this one, or the same episode
  /// with the overlay of that Jesse. This one when the game folder holds
  /// none.
  CatalogEntry withJesse(String voice) {
    final path = overlays[voice];
    if (voice == jesse || path == null) return this;
    return CatalogEntry(
      name: name,
      path: path,
      season: season,
      episodeSet: episodeSet,
      scene: scene,
      jesse: voice,
      overlays: {...overlays, jesse: this.path}..remove(voice),
      problem: overlayProblem(path),
    );
  }

  /// [path] is the overlay of this entry or of one of its other Jesses.
  bool plays(String path) => path == this.path || overlays.containsValue(path);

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
/// The episodes come first in order, then the scene slices by episode. An
/// overlay sliced for the other Jesse is one of its episode's [overlays],
/// not an entry of its own: the male Jesse's overlay is the entry where the
/// folder holds one.
Map<int, List<CatalogEntry>> readCatalog([String? root]) {
  final dir = Directory(root ?? gameDir());
  final out = <int, List<CatalogEntry>>{};
  if (!dir.existsSync()) return out;
  for (final d in dir.listSync().whereType<Directory>()) {
    final name = d.uri.pathSegments.where((p) => p.isNotEmpty).last;
    final head = _head(d.path);
    if (head == null) continue;
    final season = RegExp(r'"season"\s*:\s*"s(\d)"').firstMatch(head)?[1];
    final set = RegExp(r'"episodeSet"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    final scene = RegExp(r'"scene"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    final jesse = RegExp(r'"jesse"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    if (season == null || set == null) continue;
    final e = CatalogEntry(
      name: name,
      path: '${dir.path}/$name',
      season: int.parse(season),
      episodeSet: set,
      scene: scene ?? '',
      jesse: jesse ?? 'male',
      problem: overlayProblem('${dir.path}/$name'),
    );
    (out[e.season] ??= []).add(e);
  }
  for (final MapEntry(key: season, value: list) in out.entries) {
    final byPlay = <String, List<CatalogEntry>>{};
    for (final e in list) {
      (byPlay['${e.episodeSet}|${e.scene}'.toLowerCase()] ??= []).add(e);
    }
    out[season] = [
      for (final same in byPlay.values)
        if (same.length == 1) same.single else _grouped(same),
    ];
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

/// The entry of [same], the overlays of one episode, with the male Jesse's
/// overlay first and the others as its [CatalogEntry.overlays].
CatalogEntry _grouped(List<CatalogEntry> same) {
  same.sort((a, b) {
    if ((a.jesse == 'male') != (b.jesse == 'male')) {
      return a.jesse == 'male' ? -1 : 1;
    }
    return a.name.length != b.name.length
        ? a.name.length - b.name.length
        : a.name.compareTo(b.name);
  });
  final top = same.first;
  return CatalogEntry(
    name: top.name,
    path: top.path,
    season: top.season,
    episodeSet: top.episodeSet,
    scene: top.scene,
    jesse: top.jesse,
    problem: top.problem,
    overlays: {
      for (final e in same.skip(1))
        if (e.jesse != top.jesse) e.jesse: e.path,
    },
  );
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

/// The first 64 KB of the overlay [dir]'s manifest, a file or an entry of
/// its archive. Its boot facts come before its agents and files. The whole
/// file is megabytes.
String? _head(String dir) {
  final f = overlayGameFile(dir, 'manifest.json');
  if (f == null) return null;
  return utf8.decode(
    f.range(0, math.min(65536, f.length)),
    allowMalformed: true,
  );
}

/// The first overlay of [path] and the overlays it depends on, nearest
/// first, whose files this player does not read ([overlayFit] for
/// [gameFormat]), or null when it reads them all.
OverlayProblem? overlayProblem(String path) {
  final game = path.substring(0, path.lastIndexOf('/'));
  final seen = <String>{};
  OverlayProblem? walk(String name) {
    if (!seen.add(name)) return null;
    final meta = SliceOverlays.metadataOf('$game/$name');
    // A folder without `metadata.yml` is a slice of its own, outside the
    // game folder's formats.
    if (meta == null) return null;
    final fit = overlayFit(meta);
    if (fit != OverlayFit.readable) return (fit: fit, overlay: name);
    for (final d in SliceOverlays.dependenciesOf(meta)) {
      if (walk(d) case final p?) return p;
    }
    return null;
  }

  return walk(path.substring(path.lastIndexOf('/') + 1));
}
