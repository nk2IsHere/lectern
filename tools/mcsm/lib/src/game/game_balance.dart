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
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_files.dart';
import 'game_folder.dart';
import 'game_jobs.dart' show defaultJobs;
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
    // Another process may have put the overlay in place anew since this one
    // read it, such as a remake run apart (game_jobs.dart).
    SliceOverlays.forget(o);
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

  // The writes run in three steps once every unit is decided, each step's
  // files side by side: the episodes that keep the season's version take
  // it before the season changes, then the season drops and takes its new
  // versions, then the episodes drop the copies the season now holds.
  final keep = <(GameFile, String)>[], take = <(GameFile, String)>[];
  final seasonDrops = <String>[], episodeDrops = <(String, String)>[];
  void put(
    List<(GameFile, String)> step,
    GameFile from,
    String overlay,
    String p,
  ) {
    step.add((from, '$overlay/$p'));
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
          if (!dryRun) put(keep, at[f]!, '$game/$e', p);
        }
      }
      // The season takes the winner's files from an episode that holds it.
      final from = read[keys.keys.firstWhere((e) => keys[e] == winner)]!;
      if (!dryRun) {
        for (final p in seasonNow.keys) {
          if (!from.containsKey(p)) seasonDrops.add(p);
        }
        for (final MapEntry(key: p, value: f) in from.entries) {
          put(take, at[f]!, root, p);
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
        if (!dryRun) episodeDrops.add(('$game/$e', p));
      }
    }
  }
  if (!dryRun) {
    await _place(keep);
    for (final p in seasonDrops) {
      drop(root, p);
    }
    await _place(take);
    for (final (overlay, p) in episodeDrops) {
      drop(overlay, p);
    }
    await _repack(game, root, dropped, log);
    await _check(game, root, eps, views, contested, hashOf);
  }
  return (
    moved: moved,
    removed: removed,
    added: added,
    removedBytes: removedBytes,
    addedBytes: addedBytes,
  );
}

/// Places each of [files] at its path, a file there before replaced, on
/// several isolates. A packed file is read through its archive's handle,
/// which this isolate holds open.
Future<void> _place(List<(GameFile, String)> files) async {
  if (files.isEmpty) return;
  final dirs = {
    for (final (_, to) in files) to.substring(0, to.lastIndexOf('/')),
  };
  for (final d in dirs) {
    Directory(d).createSync(recursive: true);
  }
  final n = defaultJobs().clamp(1, files.length);
  final parts = List.generate(n, (_) => <(GameFile, String)>[]);
  for (var i = 0; i < files.length; i++) {
    parts[i % n].add(files[i]);
  }
  await Future.wait([
    for (final part in parts)
      Isolate.run(() {
        for (final (from, to) in part) {
          if (File(to).existsSync()) File(to).deleteSync();
          placeGameFile(from, to);
        }
      }),
  ]);
}

/// Writes the archives of the packed overlays that [dropped] lists again:
/// an episode's without the paths it dropped and with the files it took
/// loose, the season's only when it dropped a path (its new versions stay
/// loose otherwise). The overlays are packed side by side, each on an
/// isolate of its own; their orders of first need are read first, as a
/// season's reads its episodes' schedules.
Future<void> _repack(
  String game,
  String root,
  Map<String, Set<String>> dropped,
  void Function(String)? log,
) async {
  final work = <(String, List<String>, Set<String>)>[];
  for (final MapEntry(key: dir, value: paths) in dropped.entries) {
    SliceOverlays.forget(dir);
    if (!PackedLayer.packedAt(dir) || (dir == root && paths.isEmpty)) continue;
    final name = dir.substring(dir.lastIndexOf('/') + 1);
    work.add((dir, needOrder(game, name), paths));
  }
  final queue = [...work];
  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final (dir, order, paths) = queue.removeAt(0);
      log?.call(
        '${dir.substring(dir.lastIndexOf('/') + 1)}: archives written again',
      );
      // Read back before it replaces an archive: a season's archive holds
      // what every episode reads.
      await Isolate.run(
        () => packOverlay(
          dir,
          order: order,
          remove: paths,
          reorder: false,
          check: true,
        ),
      );
      SliceOverlays.forget(dir);
    }
  }

  await Future.wait([
    for (
      var i = 0;
      i < defaultJobs().clamp(1, work.isEmpty ? 1 : work.length);
      i++
    )
      worker(),
  ]);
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
/// before; a difference is a fault of this tool and stops it. The files are
/// hashed on several isolates.
Future<void> _check(
  String game,
  String root,
  List<String> eps,
  Map<String, Map<String, Map<String, bool>>> views,
  Set<String> contested,
  Map<String, String> hashOf,
) async {
  final reads = <(String, String, String?)>[];
  final files = <GameFile>[];
  for (final e in eps) {
    SliceOverlays.forget('$game/$e');
    for (final u in contested) {
      final ps = views[e]![u];
      if (ps == null) continue;
      for (final MapEntry(key: p, value: own) in ps.entries) {
        final now = sliceGameFile('$game/$e', p);
        if (now == null) {
          throw StateError('balance changed what $e reads at $p');
        }
        reads.add((e, p, hashOf[own ? '$game/$e/$p' : '$root/$p']));
        files.add(now);
      }
    }
  }
  final hashes = await hashGameFiles(files);
  for (var i = 0; i < reads.length; i++) {
    final (e, p, before) = reads[i];
    if (hashes[i] != before) {
      throw StateError('balance changed what $e reads at $p');
    }
  }
}
