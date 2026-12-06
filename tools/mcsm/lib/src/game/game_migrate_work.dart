// The work of the migrations' kinds with the slicer and the cook, on the
// game folder of `mcsm game update`.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_balance.dart';
import 'game_metadata.dart';
import 'game_migrate.dart';
import 'game_migrations.dart';
import 'game_pack.dart';
import 'game_remake.dart';
import 'game_rewrite.dart' as game_rewrite;
import 'game_update.dart';

/// The slice of the overlay [name] of the game folder with its season and
/// the arguments of `mcsm slice`: those its `metadata.yml` [meta] records
/// under `slice:`, else those of [slices]. A female overlay
/// (`<episode>_female`) without them is its episode's with `--jesse=female`.
/// Null for an overlay of neither.
GameSlice? sliceOfOverlay(String name, List<GameSlice> slices, {Map? meta}) {
  final season = SliceOverlays.dependenciesOf(
    meta,
  ).where((d) => d == 's1' || d == 's2').firstOrNull;
  if ((season, sliceArgumentsOf(meta)) case (final s?, final args?)) {
    return (season: s, name: name, args: args);
  }
  for (final s in slices) {
    if (s.name == name) return s;
  }
  const female = '_female';
  if (!name.endsWith(female)) return null;
  final base = sliceOfOverlay(
    name.substring(0, name.length - female.length),
    slices,
  );
  if (base == null) return null;
  return (
    season: base.season,
    name: name,
    args: [...base.args, '--jesse=female'],
  );
}

/// The female Jesse's overlays of the whole episodes of [slices]
/// (`ep101_female` beside `ep101`), not of a scene's slice such as the
/// treehouse's.
List<GameSlice> femaleSlices(List<GameSlice> slices) => [
  for (final s in slices)
    if (s.args.isNotEmpty && s.args.first.startsWith('--episode='))
      sliceOfOverlay('${s.name}_female', slices)!,
];

/// [MigrationWork] with `mcsm slice` and `mcsm cook` through [runSlicer] on
/// the game folder [game], the installs in [installs] and staging in
/// [staging].
final class ToolWork implements MigrationWork {
  ToolWork({
    required this.game,
    required this.installs,
    required this.slices,
    required this.runSlicer,
    required this.out,
    required this.progress,
    required this.staging,
    this.commit,
  });

  final String game, staging;

  /// Each season's install by its season (`s1`, `s2`).
  final Map<String, String> installs;
  final List<GameSlice> slices;
  final Slicer runSlicer;
  final StringSink out;
  final void Function(String) progress;
  final String? commit;

  GameSlice? _slice(String name) {
    final s = sliceOfOverlay(
      name,
      slices,
      meta: overlayMetadata('$game/$name'),
    );
    if (s == null) out.writeln('$name: no slice arguments known for it');
    return s;
  }

  @override
  Future<bool> recook(String dir, List<String> steps) async {
    final records = [
      for (final s in steps)
        if (s != 'programs' && s != 'schedule') s,
    ];
    if (records.isNotEmpty) cookRecords(dir, records);
    if (steps.contains('programs') &&
        await runSlicer(['cook', dir, '--programs']) != 0) {
      return false;
    }
    if (steps.contains('schedule')) cookRecords(dir, const ['schedule']);
    return true;
  }

  @override
  Future<bool> refresh(String name, List<String> parts) async {
    final s = _slice(name);
    if (s == null) return false;
    final episode = '$game/$name';
    // Each overlay stages apart, as several may refresh at once (game_jobs.dart).
    final copy = '$staging/copy/$name', made = '$staging/parts/$name';
    for (final d in [copy, made]) {
      if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
    }
    // Only the folders that the parts write are copied and put in place. A
    // packed episode is not unpacked.
    final folders = [for (final p in parts) ...?refreshFolders[p]];
    progress('$name copying ${folders.join(', ')}');
    copyEpisode(episode, copy, only: folders);
    // Each part slices into a folder of its own: a part writes the meshes it
    // reads too, without what another part wrote into them.
    for (final part in parts) {
      progress('$name slicing $part');
      if (await runSlicer([
            'slice',
            installs[s.season]!,
            ...s.args,
            '--only=$part',
            '--out=$made/$part',
            '--into=folder',
          ]) !=
          0) {
        return false;
      }
    }
    // The shaders part writes its folder whole: a folder of programs that an
    // older slicer wrote goes.
    final shaders = Directory('$copy/shaders');
    if (parts.contains('shaders') && shaders.existsSync()) {
      shaders.deleteSync(recursive: true);
    }
    for (final part in parts) {
      final slices = Directory('$made/$part/slices');
      if (!slices.existsSync()) continue;
      final own = refreshFolders[part] ?? const <String>[];
      for (final root in listSlashed(slices).whereType<Directory>()) {
        for (final f in listSlashed(root, recursive: true).whereType<File>()) {
          final rel = f.path.substring(root.path.length + 1);
          if (!underAny(rel, own)) continue;
          final to = File('$copy/$rel');
          if (to.existsSync()) to.deleteSync();
          to.parent.createSync(recursive: true);
          f.copySync(to.path);
        }
      }
    }
    progress('$name putting in place');
    await mergeEpisode(episode, copy, (
      at: null,
      step:
          'refreshed ${parts.join(', ')} (mcsm slice --only'
          '${commit == null ? '' : ' at $commit'})',
    ), only: folders);
    for (final d in [copy, made]) {
      if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
    }
    return true;
  }

  @override
  Future<bool> rewrite(String name, List<String> rewriters) async {
    final dir = '$game/$name';
    for (final r in rewriters) {
      progress('$name rewriting ($r)');
      final n = game_rewrite.rewriters[r]!(dir, needOrder(game, name));
      out.writeln('$name: $r changed $n files');
    }
    return true;
  }

  @override
  Future<bool> remake(String name) async {
    final s = _slice(name);
    if (s == null) return false;
    return remakeEpisode(
      s,
      game: game,
      installs: installs,
      commit: commit ?? 'unknown',
      acceptChanges: true,
      runSlicer: runSlicer,
      out: out,
      progress: progress,
    );
  }

  /// Balances [season] and then packs the new versions that it took into
  /// its archive, where they replace the versions of the format before. The
  /// season then holds every unit in the new format once and an episode
  /// holds only what differs from it.
  @override
  Future<void> balance(String season) async {
    progress('$season balancing');
    final b = await balanceSeason(game, season);
    out.writeln(
      '$season: ${b.moved} units to the season, ${b.removed} '
      "episodes' copies fewer, ${b.added} more",
    );
    final root = '$game/$season';
    if (!PackedLayer.packedAt(root)) return;
    final archives = {
      PackedLayer.metadataFile,
      for (final z in [
        PackedLayer.archivePath(root),
        PackedLayer.cookedPath(root),
      ])
        baseNameOf(z),
    };
    final loose = overlayLooseFiles(root, step: 'pack');
    if (loose.every(archives.contains)) return;
    progress('$season packing');
    final n = packOverlay(root, order: needOrder(game, season), check: true);
    out.writeln('$season: archives written again, $n entries');
  }
}
