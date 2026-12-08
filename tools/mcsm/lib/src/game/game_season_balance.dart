// The balance of a season that `mcsm game update` made episodes into. The
// season is marked `unbalanced: true` before the first of them is made and
// is balanced once they are all made, its new versions packed into its
// archive and its mark removed. A stop leaves the mark and the next update
// balances the season again from the files as they stand.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_balance.dart';
import 'game_metadata.dart';
import 'game_migrate.dart';
import 'game_pack.dart';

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

/// Balances [season] of [game] with [balanceAndPack], runs [records] and
/// removes its mark, with a step of its provenance at [commit]. Its last
/// line is `<season>: balanced`. [records] cooks the episodes' records,
/// which read as older than the season's files once it holds files made
/// after them.
Future<Balance> balanceMarked(
  String game,
  String season, {
  required String? commit,
  required StringSink out,
  required void Function(String) progress,
  void Function()? records,
}) async {
  final b = await balanceAndPack(game, season, out: out, progress: progress);
  if (records != null) {
    progress('$season balancing records');
    records();
  }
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
