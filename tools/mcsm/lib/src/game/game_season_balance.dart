// The balance of a season that `mcsm game update` made episodes into. The
// season is marked `unbalanced: true` before the first of them is made and
// is balanced once they are all made, its new versions packed into its
// archive and its mark removed. A stop leaves the mark and the next update
// balances the season again from the files as they stand. With several runs
// at once the update runs each balance in a process of its own
// (`--balance-only`).

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_balance.dart';
import 'game_jobs.dart' show runEach;
import 'game_metadata.dart';
import 'game_migrate.dart';
import 'game_pack.dart';
import 'game_update.dart'
    show cookRecords, cookedNames, seasonNewest, staleRecords;

/// Marks [season] of [game] as waiting for its balance. A season without a
/// `metadata.yml` or with the mark already is left as it is.
void markUnbalanced(String game, String season) {
  final dir = '$game/$season';
  final meta = overlayMetadata(dir);
  if (meta == null || seasonUnbalanced(meta)) return;
  writeMigrationState(
    dir,
    format: overlayFormat(meta),
    migrating: migratingTo(meta),
    unbalanced: true,
  );
}

/// True when [season] of [game] waits for its balance.
bool isUnbalanced(String game, String season) =>
    seasonUnbalanced(overlayMetadata('$game/$season'));

/// Balances [season] of [game] ([balanceSeason]) and packs the new versions
/// that it took into the season's archive, where they replace the versions
/// before. The season then holds every unit once and an episode holds only
/// what differs from it. [progress] gets the steps of [balanceSeason] and
/// `<season> balancing packing`. The pack runs on an isolate of its own.
Future<Balance> balanceAndPack(
  String game,
  String season, {
  required StringSink out,
  required void Function(String) progress,
}) async {
  final root = '$game/$season';
  _dropStoppedArchives(game, season);
  final b = await balanceSeason(
    game,
    season,
    log: out.writeln,
    progress: progress,
  );
  out.writeln(
    '$season: ${b.moved} units to the season, ${b.removed} '
    "episodes' copies fewer, ${b.added} more",
  );
  if (!PackedLayer.packedAt(root)) return b;
  final archives = {
    PackedLayer.metadataFile,
    for (final z in [
      PackedLayer.archivePath(root),
      PackedLayer.cookedPath(root),
    ])
      baseNameOf(z),
  };
  final loose = overlayLooseFiles(root, step: 'pack');
  if (loose.every(archives.contains)) return b;
  progress('$season balancing packing');
  final order = needOrder(game, season);
  final n = await packOverlayApart(root, order: order);
  SliceOverlays.forget(root);
  out.writeln('$season: archives written again, $n entries');
  return b;
}

/// Balances [season] of [game] with [balanceAndPack], cooks the records of
/// its episodes where needed and removes its mark, with a step of its
/// provenance at [commit]. Its last line is `<season>: balanced`. The
/// records of an episode are cooked again when they were stale before the
/// balance or when it reads a path in another spelling after it. The others
/// read the same bytes at the same paths and stay as they are.
Future<Balance> balanceMarked(
  String game,
  String season, {
  required String? commit,
  required StringSink out,
  required void Function(String) progress,
}) async {
  final newest = seasonNewest(game, season);
  final stale = {
    for (final e in seasonEpisodes(game, season))
      if (staleRecords('$game/$e', newest).isNotEmpty) e,
  };
  final b = await balanceAndPack(game, season, out: out, progress: progress);
  final cook = {...stale, ...b.respelled}.toList()..sort();
  if (cook.isNotEmpty) {
    progress('$season balancing records');
    for (final e in cook) {
      progress('$e cooking ${cookedNames.join(', ')}');
      cookRecords('$game/$e', cookedNames);
    }
  }
  out.writeln(
    '$season: records of ${cook.length} of '
    '${seasonEpisodes(game, season).length} episodes cooked again',
  );
  final dir = '$game/$season';
  final meta = overlayMetadata(dir);
  writeMigrationState(
    dir,
    format: overlayFormat(meta),
    migrating: migratingTo(meta),
    unbalanced: false,
    step: (
      at: commit,
      step:
          '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
          'balanced after its episodes were made, ${b.moved} units to the '
          "season, ${b.removed} episodes' copies fewer, ${b.added} more "
          '(mcsm game update)',
    ),
  );
  out.writeln('$season: balanced');
  return b;
}

/// Deletes the archives that a stopped pack of [season] or of its episodes
/// left beside their archives (`<name>.zip.pack`). A pack writes such a file
/// whole before it replaces the archive. The next pack writes it anew.
void _dropStoppedArchives(String game, String season) {
  for (final o in [season, ...seasonEpisodes(game, season)]) {
    final dir = Directory('$game/$o');
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.endsWith('.zip.pack') || f.path.endsWith('.zip.pack.new')) {
        f.deleteSync();
      }
    }
  }
}

/// Runs [balanceMarked] of [season] of [game] as the run of a balance that
/// an update starts (`mcsm game update --balance-only`). Its progress lines
/// carry no count of their own. Returns 0, or 1 after the line
/// `<season>: the balance stopped (…)` when it failed.
Future<int> balanceRun(
  String game,
  String season, {
  required String? commit,
  required StringSink out,
}) async {
  try {
    await balanceMarked(
      game,
      season,
      commit: commit,
      out: out,
      progress: (what) => out.writeln('progress: 0/1 $what'),
    );
    return 0;
  } on Object catch (e) {
    out.writeln(
      '$season: the balance stopped ($e); it runs again at the next update',
    );
    return 1;
  }
}

/// Balances [season] of [game] in a run of this tool of its own with
/// [args], the arguments that give it the game folder and the checkout, so
/// this process goes on with its other runs and lines meanwhile. The run's
/// lines go to [out] and [progress] as [runEach] passes them. Returns
/// whether the balance ended well. A run that failed without saying so
/// gets the line `<season>: the balance stopped (…)` here.
Future<bool> balanceApart(
  String game,
  String season, {
  required List<String> args,
  required StringSink out,
  required void Function(String) progress,
  List<String>? command,
}) async {
  final sink = _Said(out, '$season: the balance stopped');
  final lost = await runEach(
    [season],
    (_) => [
      'game',
      'update',
      '--balance-only',
      '--season=$season',
      '--out=$game',
      ...args,
      '--stop-with-stdin',
    ],
    jobs: 1,
    out: sink,
    progress: progress,
    command: command,
  );
  // The run put the season and its episodes in place anew.
  for (final o in [season, ...seasonEpisodes(game, season)]) {
    SliceOverlays.forget('$game/$o');
  }
  if (lost.isNotEmpty && !sink.said) {
    out.writeln(
      '$season: the balance stopped (its run of the tool failed); it runs '
      'again at the next update',
    );
  }
  return lost.isEmpty;
}

/// Passes each line on to [_to] and notes a line that starts with [_start].
final class _Said implements StringSink {
  _Said(this._to, this._start);
  final StringSink _to;
  final String _start;
  bool said = false;

  @override
  void writeln([Object? line = '']) {
    if ('$line'.startsWith(_start)) said = true;
    _to.writeln(line);
  }

  @override
  void write(Object? object) => _to.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _to.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _to.writeCharCode(charCode);
}
