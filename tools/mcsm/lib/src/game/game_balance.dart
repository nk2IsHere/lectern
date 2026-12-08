// `mcsm game balance`: a season's folder brought back to the layout's rule
// after episodes were remade one at a time (the one-game-folder spec in
// docs/superpowers/specs): each unit in the season in the version most of
// its episodes hold, each episode holding its own only where it differs.
// A remake puts what it changed into its episode's own folder, so once most
// of a season's episodes are remade, their shared new versions sit in each
// episode and the season keeps the old one; this moves them back. Every
// episode reads the same bytes before and after. A packed overlay gets its
// new files in its archive, copied from the archive that held them with
// their packed bytes, and a folder overlay gets them as loose files. The plan
// knows each file by its size and CRC-32 (game_balance_ids.dart).

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_balance_ids.dart';
import 'game_base.dart';
import 'game_files.dart';
import 'game_folder.dart';
import 'game_jobs.dart' show defaultJobs;
import 'game_pack.dart';
import 'game_remake.dart' show placeGameFile;
import 'game_update.dart' show newestUnder;

/// What [balanceSeason] did: the units whose season version changed, the
/// episodes' copies it removed and those it made, their bytes, and the
/// episodes that read a path in another spelling than before.
typedef Balance = ({
  int moved,
  int removed,
  int added,
  int removedBytes,
  int addedBytes,
  Set<String> respelled,
});

/// The folders of a season whose newest file the cooked records of its
/// episodes are compared with (`seasonNewest`).
const recordFolders = ['json', 'flows', 'scripts'];

/// The overlays of [game] that playable episodes sit on.
List<String> gameSeasons(String game) => {
  for (final d in listSlashed(Directory(game)).whereType<Directory>())
    if (SliceOverlays.playable(d.path))
      for (final b in SliceOverlays.of(d.path).beneath) _name(b),
}.toList()..sort();

/// The playable episodes of [game] that sit on its overlay [season]. A
/// folder whose name holds a dot, such as `ep202.next` of a remake in work,
/// is not an overlay.
List<String> seasonEpisodes(String game, String season) => [
  for (final d in listSlashed(Directory(game)).whereType<Directory>())
    if (!_name(d.path).contains('.') &&
        SliceOverlays.playable(d.path) &&
        SliceOverlays.of(d.path).beneath.any((b) => _name(b) == season))
      _name(d.path),
]..sort();

String _name(String dir) => dir.substring(dir.lastIndexOf('/') + 1);

/// [season] of [game] balanced (see the file's comment). With [dryRun]
/// nothing is written and the result says what would be. [progress] gets
/// each step as `<season> balancing <step>` with the steps `reading`,
/// `placing`, `archives <done>/<all>` and `checking`.
Future<Balance> balanceSeason(
  String game,
  String season, {
  bool dryRun = false,
  void Function(String)? log,
  void Function(String)? progress,
}) async {
  final root = '$game/$season';
  final eps = seasonEpisodes(game, season);
  progress?.call('$season balancing reading');
  // Balance deletes and puts files by path in each overlay.
  for (final o in [root, for (final e in eps) '$game/$e']) {
    // Another process may have put the overlay in place anew since this one
    // read it, such as a remake run apart (game_jobs.dart).
    SliceOverlays.forget(o);
    for (final rel in overlayLooseFiles(o, step: 'balance')) {
      // A file that a stopped balance did not finish writing.
      if (rel.endsWith(_part) && !dryRun) File('$o/$rel').deleteSync();
    }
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
  final byFolder = <String, Map<String, List<String>>>{};
  final seasonUnits = {
    for (final u in contested) u: _seasonFiles(root, u, at, byFolder),
  };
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
  // The episodes' and the season's archives are written again below while
  // the plan's files are still read from the archives before.
  final held = holdArchives(at.values);
  try {
    return await _balance(
      game,
      season,
      eps,
      at,
      views,
      contested,
      seasonUnits,
      files,
      dryRun: dryRun,
      log: log,
      progress: progress,
    );
  } finally {
    for (final a in held) {
      a.close();
    }
  }
}

Future<Balance> _balance(
  String game,
  String season,
  List<String> eps,
  Map<String, GameFile> at,
  Map<String, Map<String, Map<String, bool>>> views,
  Set<String> contested,
  Map<String, List<String>> seasonUnits,
  List<String> files, {
  required bool dryRun,
  void Function(String)? log,
  void Function(String)? progress,
}) async {
  final root = '$game/$season';
  final (ids, compared) = await fileIdentities([for (final f in files) at[f]!]);
  if (compared > 0) {
    log?.call(
      '$season: $compared files of the same size and CRC compared byte for '
      'byte',
    );
  }
  final hashOf = {for (var i = 0; i < files.length; i++) files[i]: ids[i]};
  String keyOf(Map<String, String> pathToFile) => ([
    for (final MapEntry(key: p, value: f) in pathToFile.entries)
      '${p.toLowerCase()}\t${hashOf[f]}',
  ]..sort()).join('\n');

  // The writes run in three steps once every unit is decided: the episodes
  // that keep the season's version take it before the season changes, then
  // the season drops and takes its new versions, then the episodes drop the
  // copies the season now holds.
  final keep = <String, Map<String, GameFile>>{}, take = <String, GameFile>{};
  // The file of each path that the season takes, by its path in lower case.
  final takeFrom = <String, String>{};
  final seasonDrops = <String>{};
  final episodeDrops = <String, Set<String>>{};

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
      // The season takes the winner's files from an episode that holds it.
      final from = read[keys.keys.firstWhere((e) => keys[e] == winner)]!;
      final fromHash = {
        for (final MapEntry(key: p, value: f) in from.entries)
          p.toLowerCase(): hashOf[f],
      };
      // An episode that reads a file of the unit from the season whose
      // bytes the winner changes or leaves out keeps every file of the unit
      // that it reads from the season, the unit whole. An episode may read
      // only some of a unit's files, as the treehouse reads some of a font's
      // pages.
      for (final e in keys.keys) {
        final fromSeason = {
          for (final MapEntry(key: p, value: f) in read[e]!.entries)
            if (f == '$root/$p') p: f,
        };
        if (!fromSeason.entries.any(
          (x) => fromHash[x.key.toLowerCase()] != hashOf[x.value],
        )) {
          continue;
        }
        for (final MapEntry(key: p, value: f) in fromSeason.entries) {
          added++;
          addedBytes += at[f]!.length;
          (keep['$game/$e'] ??= {})[p] = at[f]!;
        }
      }
      for (final p in seasonNow.keys) {
        if (!fromHash.containsKey(p.toLowerCase())) seasonDrops.add(p);
      }
      for (final MapEntry(key: p, value: f) in from.entries) {
        take[p] = at[f]!;
        takeFrom[p.toLowerCase()] = f;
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
        (episodeDrops['$game/$e'] ??= {}).add(p);
      }
    }
  }
  _verifyPlan(
    game,
    root,
    views,
    contested,
    hashOf,
    seasonHash: {
      for (final ps in seasonUnits.values)
        for (final p in ps) p.toLowerCase(): hashOf['$root/$p']!,
    },
    keep: keep,
    takeFrom: takeFrom,
    seasonDrops: {for (final p in seasonDrops) p.toLowerCase()},
    episodeDrops: episodeDrops,
  );
  var respelled = const <String>{};
  if (!dryRun) {
    progress?.call('$season balancing placing');
    // The files that the season takes into its records, flows and scripts
    // get the time of its newest such file before: its episodes read the
    // same bytes, and their cooked records stay as current as they were.
    final newest = newestUnder(root, recordFolders) ~/ 1000;
    final times = <String, int>{
      for (final MapEntry(key: p, value: f) in take.entries)
        if (newest > 0 &&
            recordFolders.contains(p.split('/').first.toLowerCase()) &&
            f.modified.millisecondsSinceEpoch ~/ 1000 > newest)
          p.toLowerCase(): newest,
    };
    await _write(game, {
      for (final MapEntry(key: o, value: files) in keep.entries)
        o: (add: files, remove: const {}),
    }, log: log);
    await _write(
      game,
      {root: (add: take, remove: seasonDrops)},
      times: times,
      log: log,
    );
    await _write(
      game,
      {
        for (final MapEntry(key: o, value: paths) in episodeDrops.entries)
          o: (add: const {}, remove: paths),
      },
      log: log,
      done: (done, all) {
        progress?.call('$season balancing archives $done/$all');
      },
    );
    progress?.call('$season balancing checking');
    respelled = _check(game, root, eps, views, contested, hashOf, at);
    progress?.call('$season balancing records');
    writeSeasonRecords(root, log: log);
  }
  return (
    moved: moved,
    removed: removed,
    added: added,
    removedBytes: removedBytes,
    addedBytes: addedBytes,
    respelled: respelled,
  );
}

/// Throws before any write when the plan of a balance would change the
/// bytes that an episode reads at a path of a contested unit: [keep] by
/// episode folder, the season's new files [takeFrom] and its [seasonDrops]
/// by path in lower case, and [episodeDrops] by episode folder.
/// [seasonHash] holds the hash of each of the season's files of the
/// contested units by path in lower case, as an episode may spell a path
/// in another case than the season.
void _verifyPlan(
  String game,
  String root,
  Map<String, Map<String, Map<String, bool>>> views,
  Set<String> contested,
  Map<String, String> hashOf, {
  required Map<String, String> seasonHash,
  required Map<String, Map<String, GameFile>> keep,
  required Map<String, String> takeFrom,
  required Set<String> seasonDrops,
  required Map<String, Set<String>> episodeDrops,
}) {
  for (final MapEntry(key: e, value: byUnit) in views.entries) {
    final dir = '$game/$e';
    for (final u in contested) {
      final ps = byUnit[u];
      if (ps == null) continue;
      for (final MapEntry(key: p, value: own) in ps.entries) {
        final before = hashOf[own ? '$dir/$p' : '$root/$p'];
        final low = p.toLowerCase();
        final String? after;
        if (keep[dir]?.containsKey(p) ?? false) {
          after = seasonHash[low];
        } else if (own && !(episodeDrops[dir]?.contains(p) ?? false)) {
          after = before;
        } else if (takeFrom[low] case final f?) {
          after = hashOf[f];
        } else {
          after = seasonDrops.contains(low) ? null : seasonHash[low];
        }
        if (after != before) {
          throw StateError(
            'balance would change what $e reads at $p; nothing was written',
          );
        }
      }
    }
  }
}

/// The ending of a file that [_place] writes before it renames it to its
/// path.
const _part = '.balance-part';

/// Places each of [files] at its path, a file there before replaced, on
/// several isolates, with its time in seconds since 1970 where it has one.
/// A packed file is read through its archive's handle, which this isolate
/// holds open. Each file is written beside its path and renamed over it. A
/// stop leaves either version whole and a reader finds a file at the path
/// throughout.
Future<void> _place(List<(GameFile, String, int?)> files) async {
  if (files.isEmpty) return;
  final dirs = {
    for (final (_, to, _) in files) to.substring(0, to.lastIndexOf('/')),
  };
  for (final d in dirs) {
    Directory(d).createSync(recursive: true);
  }
  final n = defaultJobs().clamp(1, files.length);
  final parts = [
    for (final run in diskRuns([for (final (f, _, _) in files) f], n))
      [for (final i in run) files[i]],
  ];
  await Future.wait([
    for (final part in parts)
      Isolate.run(() {
        for (final (from, to, time) in part) {
          final made = '$to$_part';
          if (File(made).existsSync()) File(made).deleteSync();
          if (time == null) {
            placeGameFile(from, made);
          } else {
            // A copy, as a link would retime the file it shares.
            File(made)
              ..writeAsBytesSync(from.bytes())
              ..setLastModifiedSync(
                DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
              );
          }
          File(made).renameSync(to);
        }
      }),
  ]);
}

/// Gives each overlay of [work] the files of its `add` by path and takes
/// the paths of its `remove` out of it. A packed overlay gets them in its
/// archives, written again with each entry read back, its added files
/// copied with their packed bytes. A folder overlay gets them as loose
/// files. An added file whose lower-cased path [times] holds gets that time
/// in seconds since 1970. The overlays are written side by side, each
/// archive on an isolate of its own, their orders of first need read first.
/// [done] gets the count of overlays written and of all.
Future<void> _write(
  String game,
  Map<String, ({Map<String, GameFile> add, Set<String> remove})> work, {
  Map<String, int> times = const {},
  void Function(String)? log,
  void Function(int done, int all)? done,
}) async {
  final packs = <(String, List<String>, Map<String, GameFile>, Set<String>)>[];
  for (final MapEntry(key: dir, value: w) in work.entries) {
    SliceOverlays.forget(dir);
    if (w.add.isEmpty && w.remove.isEmpty) continue;
    if (PackedLayer.packedAt(dir)) {
      final name = dir.substring(dir.lastIndexOf('/') + 1);
      packs.add((dir, needOrder(game, name), w.add, w.remove));
      continue;
    }
    for (final p in w.remove) {
      if (File('$dir/$p') case final f when f.existsSync()) f.deleteSync();
    }
    await _place([
      for (final MapEntry(key: p, value: f) in w.add.entries)
        (f, '$dir/$p', times[p.toLowerCase()]),
    ]);
    SliceOverlays.forget(dir);
  }
  final queue = [...packs];
  var written = 0;
  done?.call(0, packs.length);
  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final (dir, order, add, remove) = queue.removeAt(0);
      log?.call(
        '${dir.substring(dir.lastIndexOf('/') + 1)}: archives written again',
      );
      await packOverlayApart(
        dir,
        order: order,
        add: add,
        remove: remove,
        times: times,
        reorder: false,
      );
      SliceOverlays.forget(dir);
      done?.call(++written, packs.length);
    }
  }

  await Future.wait([
    for (var i = 0; i < min(defaultJobs(), packs.length); i++) worker(),
  ]);
}

/// The season's files of unit [u], as paths under [root], each recorded in
/// [at]. [byFolder] keeps each listed folder's files by unit, as a folder
/// such as `animations/` holds tens of thousands of units.
List<String> _seasonFiles(
  String root,
  String u,
  Map<String, GameFile> at,
  Map<String, Map<String, List<String>>> byFolder,
) {
  final slash = u.lastIndexOf('/');
  // A folder unit (a bank, an Enlighten scene) is its folder. A folder that
  // only has a unit's name holds other units, as a font's pages are in the
  // folder of its `.fnt` file's name.
  final whole = overlayGameFile(root, u) == null
      ? [
          for (final e in overlayEntries(root, u, recursive: true))
            if (unitOf(e.rel) == u) e,
        ]
      : const <({String rel, GameFile? file})>[];
  if (whole.isEmpty) {
    final folder = byFolder.putIfAbsent(u.substring(0, slash), () {
      final units = <String, List<String>>{};
      for (final e in overlayEntries(root, u.substring(0, slash))) {
        if (e.file case final f?) {
          (units[unitOf(e.rel)] ??= []).add(e.rel);
          at['$root/${e.rel}'] = f;
        }
      }
      return units;
    });
    return folder[u] ?? const [];
  }
  final out = <String>[];
  for (final e in whole) {
    if (e.file case final f?) {
      at['$root/${e.rel}'] = f;
      out.add(e.rel);
    }
  }
  return out;
}

/// Every episode reads each contested unit's files with the bytes it read
/// before. A difference is a fault of this tool and stops it. Each file
/// that an episode reads now has the size and CRC of the one it read
/// before in its archive's index. The new archives' entries were read back
/// against the files that they came from as they were written, and a file
/// whose size and CRC alone could not tell it apart is hashed again.
/// Returns the episodes that read a path
/// in another spelling than before.
Set<String> _check(
  String game,
  String root,
  List<String> eps,
  Map<String, Map<String, Map<String, bool>>> views,
  Set<String> contested,
  Map<String, String> idOf,
  Map<String, GameFile> at,
) {
  final respelled = <String>{};
  for (final e in eps) {
    SliceOverlays.forget('$game/$e');
    for (final u in contested) {
      final ps = views[e]![u];
      if (ps == null) continue;
      for (final MapEntry(key: p, value: own) in ps.entries) {
        final now = sliceGameFile('$game/$e', p);
        final was = own ? '$game/$e/$p' : '$root/$p';
        final before = idOf[was]!;
        final same =
            now != null &&
            (before.contains(comparedMark)
                    ? comparedId(now)
                    : '${now.length}:${crcOf(now)}') ==
                before;
        if (!same) throw StateError('balance changed what $e reads at $p');
        if (spellingOf(now, p) != spellingOf(at[was]!, p)) respelled.add(e);
      }
    }
  }
  return respelled;
}
