// `mcsm game balance`: a season's folder brought back to the layout's rule
// after episodes were remade one at a time (the one-game-folder spec in
// docs/superpowers/specs): each unit in the season in the version most of
// its episodes hold, each episode holding its own only where it differs.
// A remake puts what it changed into its episode's own folder, so once most
// of a season's episodes are remade, their shared new versions sit in each
// episode and the season keeps the old one; this moves them back. Every
// episode reads the same bytes before and after. A packed season gets its
// new versions as loose files, and its archive is written again only when a
// version leaves a path out. A packed episode's archive is written again
// without the copies it drops.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_files.dart';
import 'game_folder.dart';
import 'game_pack.dart';
import 'game_remake.dart' show placeGameFile;

/// What [balanceSeason] did: the units whose season version changed, the
/// episodes' copies it removed and those it made, and their bytes.
typedef Balance = ({
  int moved,
  int removed,
  int added,
  int removedBytes,
  int addedBytes,
});

/// The overlays of [game] that playable episodes sit on.
List<String> gameSeasons(String game) => {
  for (final d in listSlashed(Directory(game)).whereType<Directory>())
    if (SliceOverlays.playable(d.path))
      for (final b in SliceOverlays.of(d.path).beneath) _name(b),
}.toList()..sort();

/// The playable episodes of [game] that sit on its overlay [season].
List<String> seasonEpisodes(String game, String season) => [
  for (final d in listSlashed(Directory(game)).whereType<Directory>())
    if (SliceOverlays.playable(d.path) &&
        SliceOverlays.of(d.path).beneath.any((b) => _name(b) == season))
      _name(d.path),
]..sort();

String _name(String dir) => dir.substring(dir.lastIndexOf('/') + 1);

/// [season] of [game] balanced (see the file's comment). With [dryRun]
/// nothing is written and the result says what would be.
Future<Balance> balanceSeason(
  String game,
  String season, {
  bool dryRun = false,
  void Function(String)? log,
}) async {
  final root = '$game/$season';
  final eps = seasonEpisodes(game, season);
  // Balance deletes and puts files by path in each overlay.
  for (final o in [root, for (final e in eps) '$game/$e']) {
    overlayLooseFiles(o, step: 'balance');
  }
  // Each file by its place, `<episode folder>/<path>` or `<season>/<path>`.
  final at = <String, GameFile>{};
  // Per episode, the units it reads from the season's paths: each path with
  // whether the episode holds its own copy.
  final views = <String, Map<String, Map<String, bool>>>{};
  final contested = <String>{};
  for (final e in eps) {
    final byUnit = views[e] = {};
    for (final p in slicePaths('$game/$e')) {
      final u = unitOf(p);
      if (u == '<own>') continue;
      final own = overlayGameFile('$game/$e', p);
      final inSeason = overlayGameFile(root, p);
      if (own == null && inSeason == null) continue; // an overlay on top's
      if (own != null) at['$game/$e/$p'] = own;
      if (inSeason != null) at['$root/$p'] = inSeason;
      (byUnit[u] ??= {})[p] = own != null;
      if (own != null) contested.add(u);
    }
  }
  log?.call(
    '$season: ${eps.length} episodes, ${contested.length} units held '
    'in more than one version',
  );
  final seasonUnits = {for (final u in contested) u: _seasonFiles(root, u, at)};
  // Each contested unit's version per episode, by content.
  final files = <String>{
    for (final e in eps)
      for (final MapEntry(key: u, value: ps) in views[e]!.entries)
        if (contested.contains(u))
          for (final MapEntry(key: p, value: own) in ps.entries)
            own ? '$game/$e/$p' : '$root/$p',
    for (final ps in seasonUnits.values)
      for (final p in ps) '$root/$p',
  }.toList();
  final hashes = await hashGameFiles([for (final f in files) at[f]!]);
  final hashOf = {for (var i = 0; i < files.length; i++) files[i]: hashes[i]};
  String keyOf(Map<String, String> pathToFile) => ([
    for (final MapEntry(key: p, value: f) in pathToFile.entries)
      '${p.toLowerCase()}\t${hashOf[f]}',
  ]..sort()).join('\n');

  // The paths that leave each packed overlay's archive.
  final dropped = <String, Set<String>>{};
  void drop(String overlay, String p) {
    final f = File('$overlay/$p');
    if (f.existsSync()) f.deleteSync();
    if (at['$overlay/$p']?.packed ?? false) {
      (dropped[overlay] ??= {}).add(p);
    }
  }

  void put(GameFile from, String overlay, String p) {
    final to = '$overlay/$p';
    Directory(to.substring(0, to.lastIndexOf('/'))).createSync(recursive: true);
    if (File(to).existsSync()) File(to).deleteSync();
    placeGameFile(from, to);
    dropped[overlay] ??= {};
  }

  var moved = 0, removed = 0, added = 0, removedBytes = 0, addedBytes = 0;
  for (final u in contested.toList()..sort()) {
    // Each episode's version: the files it reads, from where.
    final read = <String, Map<String, String>>{};
    for (final e in eps) {
      final ps = views[e]![u];
      if (ps == null) continue;
      read[e] = {
        for (final MapEntry(key: p, value: own) in ps.entries)
          p: own ? '$game/$e/$p' : '$root/$p',
      };
    }
    final keys = {for (final e in read.keys) e: keyOf(read[e]!)};
    final seasonNow = {for (final p in seasonUnits[u]!) p: '$root/$p'};
    final seasonKey = seasonNow.isEmpty ? null : keyOf(seasonNow);
    // The most held version; the season's own on a tie.
    final count = <String, int>{};
    for (final k in keys.values) {
      count.update(k, (n) => n + 1, ifAbsent: () => 1);
    }
    final best = count.values.reduce((a, b) => a > b ? a : b);
    final winner = seasonKey != null && count[seasonKey] == best
        ? seasonKey
        : keys.values.firstWhere((k) => count[k] == best);
    if (winner != seasonKey) {
      // Episodes that read the season's version keep it as their own.
      for (final e in keys.keys) {
        if (keys[e] != seasonKey) continue;
        for (final MapEntry(key: p, value: f) in read[e]!.entries) {
          if (f != '$root/$p') continue;
          added++;
          addedBytes += at[f]!.length;
          if (!dryRun) put(at[f]!, '$game/$e', p);
        }
      }
      // The season takes the winner's files from an episode that holds it.
      final from = read[keys.keys.firstWhere((e) => keys[e] == winner)]!;
      if (!dryRun) {
        for (final p in seasonNow.keys) {
          if (!from.containsKey(p)) drop(root, p);
        }
        for (final MapEntry(key: p, value: f) in from.entries) {
          put(at[f]!, root, p);
        }
      }
      moved++;
    }
    // Episodes whose own copy is now the season's drop it.
    for (final e in keys.keys) {
      if (keys[e] != winner) continue;
      for (final MapEntry(key: p, value: f) in read[e]!.entries) {
        if (f != '$game/$e/$p') continue;
        removed++;
        removedBytes += at[f]!.length;
        if (!dryRun) drop('$game/$e', p);
      }
    }
  }
  if (!dryRun) {
    _repack(game, root, dropped, log);
    _check(game, root, eps, views, contested, hashOf);
  }
  return (
    moved: moved,
    removed: removed,
    added: added,
    removedBytes: removedBytes,
    addedBytes: addedBytes,
  );
}

/// Writes the archives of the packed overlays that [dropped] lists again:
/// an episode's without the paths it dropped and with the files it took
/// loose, the season's only when it dropped a path (its new versions stay
/// loose otherwise).
void _repack(
  String game,
  String root,
  Map<String, Set<String>> dropped,
  void Function(String)? log,
) {
  for (final MapEntry(key: dir, value: paths) in dropped.entries) {
    SliceOverlays.forget(dir);
    if (!PackedLayer.packedAt(dir) || (dir == root && paths.isEmpty)) continue;
    final name = dir.substring(dir.lastIndexOf('/') + 1);
    log?.call('$name: archives written again');
    // Read back before it replaces an archive: a season's archive holds
    // what every episode reads.
    packOverlay(
      dir,
      order: needOrder(game, name),
      remove: paths,
      reorder: false,
      check: true,
    );
  }
  SliceOverlays.forget(root);
}

/// The season's files of unit [u], as paths under [root], each recorded in
/// [at].
List<String> _seasonFiles(String root, String u, Map<String, GameFile> at) {
  final slash = u.lastIndexOf('/');
  // A folder unit (a bank, an Enlighten scene) is its folder.
  final whole = overlayGameFile(root, u) == null
      ? overlayEntries(root, u, recursive: true)
      : const <({String rel, GameFile? file})>[];
  final entries = whole.isNotEmpty
      ? whole
      : [
          for (final e in overlayEntries(root, u.substring(0, slash)))
            if (e.file != null && unitOf(e.rel) == u) e,
        ];
  final out = <String>[];
  for (final e in entries) {
    if (e.file case final f?) {
      at['$root/${e.rel}'] = f;
      out.add(e.rel);
    }
  }
  return out;
}

/// Every episode reads each contested unit's files with the bytes it read
/// before; a difference is a fault of this tool and stops it.
void _check(
  String game,
  String root,
  List<String> eps,
  Map<String, Map<String, Map<String, bool>>> views,
  Set<String> contested,
  Map<String, String> hashOf,
) {
  for (final e in eps) {
    SliceOverlays.forget('$game/$e');
    for (final u in contested) {
      final ps = views[e]![u];
      if (ps == null) continue;
      for (final MapEntry(key: p, value: own) in ps.entries) {
        final before = hashOf[own ? '$game/$e/$p' : '$root/$p'];
        final now = sliceGameFile('$game/$e', p);
        if (now == null || hashGameFile(now) != before) {
          throw StateError('balance changed what $e reads at $p');
        }
      }
    }
  }
}
