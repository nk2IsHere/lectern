// The work of the migrations' kinds with the slicer and the cook, on the
// game folder of `mcsm game update`.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_declared.dart' show GameSlices;
import 'game_migrate.dart';
import 'game_migrations.dart';
import 'game_pack.dart';
import 'game_remake.dart';
import 'game_rewrite.dart' as game_rewrite;
import 'game_season_balance.dart';
import 'game_update.dart';

/// [MigrationWork] with `mcsm slice` and `mcsm cook` through [runSlicer] on
/// the game folder [game], the installs in [installs] and staging in
/// [staging].
final class ToolWork implements MigrationWork {
  ToolWork({
    required this.game,
    required this.installs,
    required this.sliceOf,
    required this.runSlicer,
    required this.out,
    required this.progress,
    required this.staging,
    this.commit,
  });

  final String game, staging;

  /// Each season's install by its season (`s1`, `s2`).
  final Map<String, String> installs;

  /// The slice of an overlay of the game folder with the arguments of
  /// `mcsm slice`, from the declarations ([GameSlices.ofOverlay]).
  final GameSlice? Function(String overlay) sliceOf;
  final Slicer runSlicer;
  final StringSink out;
  final void Function(String) progress;
  final String? commit;

  GameSlice? _slice(String name) {
    final s = sliceOf(name);
    if (s == null) {
      out.writeln(
        '$name: no declaration gives this overlay. It is left as it is.',
      );
    }
    return s;
  }

  @override
  Future<bool> recook(String dir, List<String> steps) async {
    final records = [
      for (final s in steps)
        if (!const {'programs', 'scenes', 'schedule'}.contains(s)) s,
    ];
    if (records.isNotEmpty) cookRecords(dir, records);
    final programs = steps.contains('programs');
    final scenes = steps.contains('scenes');
    if ((programs || scenes) &&
        await runSlicer([
              'cook',
              dir,
              if (programs) '--programs',
              if (scenes) '--force',
            ]) !=
            0) {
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
  /// its archive, where they replace the versions of the format before.
  @override
  Future<void> balance(String season) async {
    progress('$season balancing');
    await balanceAndPack(game, season, out: out, progress: progress);
  }
}
