// The slices that wait in staging for their season. A run of
// `mcsm game update --stage` slices and cooks one episode of a season that
// is not made yet. The slice is complete once its `made.ok` holds its
// record, and the episode's own run takes it from there once the season is
// made. A stop leaves either a complete slice with its mark or a folder
// without one, which the next update deletes.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show baseNameOf;

import 'game_update.dart';

/// Slices and cooks [s] into [staging] for the run that puts it in place
/// later. It takes no textures from other overlays, as the overlays of its
/// season may still be in work. [progress] gets the steps and then
/// `<name> staged`. Returns the exit code of the run.
Future<int> stageEpisode(
  GameSlice s, {
  required String game,
  required Map<String, String> installs,
  required String commit,
  required String staging,
  required Slicer runSlicer,
  required StringSink out,
  required void Function(String) progress,
  bool? intoArchive,
}) async {
  final made = await makeSlice(
    s,
    installs: installs,
    staging: staging,
    runSlicer: runSlicer,
    progress: progress,
    intoArchive: remakeForm('$game/${s.name}', intoArchive),
    commit: commit,
  );
  if (made == null) {
    // The episode's own run slices it again.
    dropStaged(staging, s.name);
    out.writeln('game: the stage stopped; its run makes it whole');
    return 1;
  }
  progress('${s.name} staged');
  out.writeln('game: staged at $commit');
  return 0;
}

/// Deletes the slices of [staging] that no make takes. Those are a slice
/// without its [madeOk], one whose mark differs from the record of its name
/// in [keep] and one whose name [keep] lacks. With [among] it looks at
/// those names alone. Returns the names of the slices kept and of those
/// deleted.
({List<String> kept, List<String> dropped}) sweepStaging(
  String staging,
  Map<String, String> keep, {
  Set<String>? among,
}) {
  final dir = Directory('$staging/slices');
  if (!dir.existsSync()) return (kept: const [], dropped: const []);
  final names = <String>{};
  for (final e in dir.listSync()) {
    final base = baseNameOf(e.path);
    if (e is Directory) {
      names.add(base);
    } else if (base.endsWith('.$madeOk')) {
      names.add(base.substring(0, base.length - madeOk.length - 1));
    }
  }
  final kept = <String>[], dropped = <String>[];
  for (final n in names.toList()..sort()) {
    if (among != null && !among.contains(n)) continue;
    if (keep[n] case final r? when stagedOk(staging, n) == r) {
      kept.add(n);
    } else {
      dropStaged(staging, n);
      dropped.add(n);
    }
  }
  return (kept: kept, dropped: dropped);
}

/// Deletes the slices that no make takes from the staging of each of
/// [seasons] ([sweepStaging]) and writes a line to [out] for each. Returns
/// the names of the slices kept.
List<String> sweepSeasons(
  List<String> seasons,
  String Function(String season) stagingOf,
  Map<String, String> keep, {
  Set<String>? among,
  required StringSink out,
}) => [
  for (final season in seasons)
    for (final n in () {
      final swept = sweepStaging(stagingOf(season), keep, among: among);
      for (final d in swept.dropped) {
        out.writeln('$d: its staged slice deleted, as no make takes it');
      }
      return swept.kept;
    }())
      n,
];
