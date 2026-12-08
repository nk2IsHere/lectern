// The game folder as the main menu lists it, each season's episodes in
// order and the scenes sliced on their own such as the treehouse and the
// treasure room, read from the overlays' manifests without a session.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_paths/mcsm_paths.dart';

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

  /// The season's place in the order of the declared seasons, from 1.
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

  /// The declaration of the overlay, its slice and option, or null for an
  /// overlay that no declaration gives.
  ({DeclaredSlice slice, DeclaredOption? option})? get declared =>
      _declaredOf(name);

  /// The purpose of the overlay's slice, or null for an overlay that no
  /// declaration gives.
  SlicePurpose? get purpose => declared?.slice.purpose;

  /// The menus show the play slices, and with Enable Developer Options
  /// [developer] the check slices and the overlays that no declaration
  /// gives, too.
  bool shownWith({required bool developer}) =>
      developer || purpose == SlicePurpose.play;

  /// The episode's number within its season, the place of its slice among
  /// the season's declared episodes. A scene slice takes the number of the
  /// episode of its set, else 1.
  int get number {
    final d = gameDeclarations();
    if (declared?.slice case final s?) {
      if (d.episodeNumber(s) case final n?) return n;
    }
    for (final s in d.slices) {
      if (s.isEpisode && s.episode!.toLowerCase() == episodeSet.toLowerCase()) {
        return d.episodeNumber(s)!;
      }
    }
    return 1;
  }

  /// A declared episode slice plays the episode from its start. Any other
  /// overlay is one scene sliced on its own, played from its start.
  bool get isEpisode => declared?.slice.isEpisode ?? false;

  /// The scene slice's name in the menus: its declared label, else its
  /// scene's name in words, "Order Hall Treasure Room" for
  /// `adv_orderHallTreasureRoom201`.
  String get sceneWords {
    if (declared?.slice.label case final l?) return l;
    var s = scene.replaceAll('.scene', '').replaceFirst(RegExp(r'^adv_'), '');
    s = s.replaceAll(RegExp(r'\d+$'), '');
    s = s.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    return s.isEmpty ? name : s[0].toUpperCase() + s.substring(1);
  }
}

/// The option of a slice made with every choice's default, the default
/// option of the episodes' first choice, such as the male Jesse.
String defaultVoice() {
  final d = gameDeclarations();
  final choice = d.slices
      .where((s) => s.isEpisode)
      .expand((s) => s.choices)
      .firstOrNull;
  return choice == null ? '' : d.defaultOf(choice).option;
}

/// The declarations of the overlays by name, made again when the
/// declarations change.
final _declaredByName =
    <String, ({DeclaredSlice slice, DeclaredOption? option})?>{};
Declarations? _declaredFrom;

({DeclaredSlice slice, DeclaredOption? option})? _declaredOf(String name) {
  final d = gameDeclarations();
  if (!identical(d, _declaredFrom)) {
    _declaredByName.clear();
    _declaredFrom = d;
  }
  return _declaredByName.putIfAbsent(name, () => d.overlayOf(name));
}

/// The playable overlays of [root], by default the game folder, by season.
/// The episodes come first in order, then the scene slices by episode. An
/// overlay sliced for the other Jesse is one of its episode's [overlays],
/// not an entry of its own: the male Jesse's overlay is the entry where the
/// folder holds one.
Map<int, List<CatalogEntry>> readCatalog([String? root]) {
  final dir = Directory(slashed(root ?? gameDir()));
  final out = <int, List<CatalogEntry>>{};
  if (!dir.existsSync()) return out;
  for (final d in listSlashed(dir).whereType<Directory>()) {
    final name = baseNameOf(d.path);
    // A folder that a tool writes beside an overlay, such as `ep202.next`.
    if (name.contains('.')) continue;
    final head = _head(d.path);
    if (head == null) continue;
    final String season;
    try {
      season = sliceSeasonName(d.path);
    } on StateError {
      // A manifest without its season is not offered. Opening it says how
      // to make it again.
      continue;
    }
    final set = RegExp(r'"episodeSet"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    final scene = RegExp(r'"scene"\s*:\s*"([^"]+)"').firstMatch(head)?[1];
    // The overlay's option by its declaration, else the Jesse that its
    // slicer recorded, in `jesse` or in its `options`.
    final jesse =
        _declaredOf(name)?.option?.option ??
        (_declaredOf(name) == null
            ? (RegExp(r'"jesse"\s*:\s*"([^"]+)"').firstMatch(head)?[1])
            : null);
    if (set == null) continue;
    // A season that no declaration gives is not offered.
    final number = gameDeclarations().seasonNumber(season);
    if (number == 0) continue;
    final e = CatalogEntry(
      name: name,
      path: '${dir.path}/$name',
      season: number,
      episodeSet: set,
      scene: scene ?? '',
      jesse: jesse ?? defaultVoice(),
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

/// The entry of [same], the overlays of one episode, with the default
/// Jesse's overlay first and the others as its [CatalogEntry.overlays].
CatalogEntry _grouped(List<CatalogEntry> same) {
  same.sort((a, b) {
    final first = defaultVoice();
    if ((a.jesse == first) != (b.jesse == first)) {
      return a.jesse == first ? -1 : 1;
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

/// The Jesse whose voice sets the slice [slice] of [catalog] mounts.
String jesseOf(Map<int, List<CatalogEntry>> catalog, String slice) {
  for (final l in catalog.values) {
    for (final e in l) {
      if (e.path == slice) return e.jesse;
      for (final MapEntry(key: j, value: p) in e.overlays.entries) {
        if (p == slice) return j;
      }
    }
  }
  return defaultVoice();
}

/// The episode after [e] in its season of [catalog], or null after the
/// last.
CatalogEntry? nextEpisodeOf(
  Map<int, List<CatalogEntry>> catalog,
  CatalogEntry? e,
) {
  if (e == null || !e.isEpisode) return null;
  final list = [...?catalog[e.season]?.where((x) => x.isEpisode)];
  final i = list.indexWhere((x) => x.name == e.name);
  return i < 0 || i + 1 >= list.length ? null : list[i + 1];
}
