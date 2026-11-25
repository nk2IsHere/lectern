// `mcsm game balance`: a season's folder brought back to the layout's rule
// after episodes were remade one at a time (the one-game-folder spec in
// docs/superpowers/specs): each unit in the season in the version most of
// its episodes hold, each episode holding its own only where it differs.
// A remake puts what it changed into its episode's own folder, so once most
// of a season's episodes are remade, their shared new versions sit in each
// episode and the season keeps the old one; this moves them back. Every
// episode reads the same bytes before and after.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'file_link.dart';
import 'game_files.dart';
import 'game_folder.dart';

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
  for (final d in Directory(game).listSync().whereType<Directory>())
    if (SliceOverlays.playable(d.path))
      for (final b in SliceOverlays.of(d.path).beneath) _name(b),
}.toList()..sort();

/// The playable episodes of [game] that sit on its overlay [season].
List<String> seasonEpisodes(String game, String season) => [
  for (final d in Directory(game).listSync().whereType<Directory>())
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
  // Per episode, the units it reads from the season's paths: each path with
  // whether the episode holds its own copy.
  final views = <String, Map<String, Map<String, bool>>>{};
  final contested = <String>{};
  for (final e in eps) {
    final byUnit = views[e] = {};
    for (final p in slicePaths('$game/$e')) {
      final u = unitOf(p);
      if (u == '<own>') continue;
      final own = File('$game/$e/$p').existsSync();
      final inSeason = File('$root/$p').existsSync();
      if (!own && !inSeason) continue; // an overlay on top's
      (byUnit[u] ??= {})[p] = own;
      if (own) contested.add(u);
    }
  }
  log?.call(
    '$season: ${eps.length} episodes, ${contested.length} units held '
    'in more than one version',
  );
  // Each contested unit's version per episode, by content.
  final files = <String>{
    for (final e in eps)
      for (final MapEntry(key: u, value: ps) in views[e]!.entries)
        if (contested.contains(u))
          for (final MapEntry(key: p, value: own) in ps.entries)
            own ? '$game/$e/$p' : '$root/$p',
    for (final u in contested)
      for (final p in _seasonFiles(root, u)) '$root/$p',
  }.toList();
  final hashes = await hashFiles(files);
  final hashOf = {for (var i = 0; i < files.length; i++) files[i]: hashes[i]};
  String keyOf(Map<String, String> pathToFile) => ([
    for (final MapEntry(key: p, value: f) in pathToFile.entries)
      '${p.toLowerCase()}\t${hashOf[f]}',
  ]..sort()).join('\n');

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
    final seasonNow = {for (final p in _seasonFiles(root, u)) p: '$root/$p'};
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
          addedBytes += File(f).lengthSync();
          if (!dryRun) _link(f, '$game/$e/$p');
        }
      }
      // The season takes the winner's files from an episode that holds it.
      final from = read[keys.keys.firstWhere((e) => keys[e] == winner)]!;
      if (!dryRun) {
        for (final f in seasonNow.values) {
          File(f).deleteSync();
        }
        for (final MapEntry(key: p, value: f) in from.entries) {
          _link(f, '$root/$p');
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
        removedBytes += File(f).lengthSync();
        if (!dryRun) File(f).deleteSync();
      }
    }
  }
  if (!dryRun) _check(game, root, eps, views, contested, hashOf);
  return (
    moved: moved,
    removed: removed,
    added: added,
    removedBytes: removedBytes,
    addedBytes: addedBytes,
  );
}

/// The season's files of unit [u], as paths under [root].
List<String> _seasonFiles(String root, String u) {
  final slash = u.lastIndexOf('/');
  final dir = Directory('$root/${u.substring(0, slash)}');
  // A folder unit (a bank, an Enlighten scene) is its folder.
  final whole = Directory('$root/$u');
  if (whole.existsSync() && !File('$root/$u').existsSync()) {
    return [
      for (final f in whole.listSync(recursive: true).whereType<File>())
        f.path.substring(root.length + 1),
    ];
  }
  if (!dir.existsSync()) return const [];
  return [
    for (final f in dir.listSync().whereType<File>())
      if (unitOf(f.path.substring(root.length + 1)) == u)
        f.path.substring(root.length + 1),
  ];
}

void _link(String from, String to) {
  Directory(to.substring(0, to.lastIndexOf('/'))).createSync(recursive: true);
  linkFile(from, to);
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
    for (final u in contested) {
      final ps = views[e]![u];
      if (ps == null) continue;
      for (final MapEntry(key: p, value: own) in ps.entries) {
        final before = hashOf[own ? '$game/$e/$p' : '$root/$p'];
        final now = File(sliceFile('$game/$e', p));
        if (!now.existsSync() || hashFile(now.path) != before) {
          throw StateError('balance changed what $e reads at $p');
        }
      }
    }
  }
}
