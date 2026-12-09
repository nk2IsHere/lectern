// The runs of `mcsm game update` with several tasks while new seasons are
// made. An overlay holds what differs from its season, so an episode of a
// new season is put in place only once the season is made, while its slice
// and cook read the install alone.
//
// A free task takes, in this order, a new season's run, which makes it from
// its first episode, an episode whose slice is staged and whose season is
// made, an episode whose season is made and the stage of a new season's
// episode. The stages that run or wait for their season number at most the
// tasks less the runs of new seasons that go on. An episode whose stage
// failed waits for its own run, which slices it again. An episode of a
// season whose run failed fails without a run.

import 'dart:async';

import 'game_jobs.dart';
import 'run_priority.dart';

/// The kinds of the runs of [runUpdate].
enum UpdateRun {
  /// A new season made from its first episode.
  season,

  /// An episode's overlays made, or taken from staging, and put in place.
  episode,

  /// An episode's own overlay sliced and cooked into staging alone.
  stage,
}

/// Runs the new [seasons] and the [episodes] at most [jobs] at once and
/// returns the names whose run failed. [staged] holds the episodes whose
/// slice a run before staged. [argsOf] and [environmentOf] give each run's
/// arguments and environment. [onEnd] gets each run with whether it
/// succeeded, before a run that waits for it starts. A stage that starts
/// beside a new season's run has a lower [priority] until its own season's
/// run or every new season's run ends. [command] replaces this tool's
/// command in tests.
Future<Set<String>> runUpdate({
  required List<String> seasons,
  required List<String> episodes,
  required String Function(String episode) seasonOf,
  required bool Function(String episode) stageable,
  required int jobs,
  required List<String> Function(String name, UpdateRun kind) argsOf,
  required Map<String, String> Function(String name, UpdateRun kind)
  environmentOf,
  required StringSink out,
  required void Function(String) progress,
  required void Function(String name, UpdateRun kind, bool ok) onEnd,
  Set<String> staged = const {},
  RunPriority priority = const NoPriority(),
  List<String>? command,
}) async {
  final cmd = command ?? selfCommand();
  final queue = [...episodes];
  final toStart = [...seasons];
  final made = <String>{}, lost = <String>{}, failed = <String>{};
  final waiting = {
    for (final e in staged)
      if (queue.contains(e)) e,
  };
  final inStage = <String>{}, tried = <String>{};
  // The stages that run at a lower priority, each with its process and its
  // lowering.
  final lowered = <String, (int, Future<void>)>{};
  var running = 0, runningSeasons = 0;
  Completer<void>? changed;

  bool ready(String season) =>
      !seasons.contains(season) || made.contains(season);

  String? first(bool Function(String e) when) {
    for (final e in queue) {
      if (!inStage.contains(e) && when(e)) return e;
    }
    return null;
  }

  (String, UpdateRun)? next() {
    if (toStart.isNotEmpty) return (toStart.removeAt(0), UpdateRun.season);
    final e =
        first((e) => lost.contains(seasonOf(e))) ??
        first((e) => waiting.contains(e) && ready(seasonOf(e))) ??
        first((e) => ready(seasonOf(e)));
    if (e != null) {
      queue.remove(e);
      waiting.remove(e);
      return (e, UpdateRun.episode);
    }
    final held =
        inStage.length + waiting.where((e) => !ready(seasonOf(e))).length;
    if (held >= jobs - runningSeasons) return null;
    final s = first(
      (e) =>
          !waiting.contains(e) &&
          !tried.contains(e) &&
          stageable(e) &&
          !ready(seasonOf(e)) &&
          !lost.contains(seasonOf(e)),
    );
    if (s == null) return null;
    inStage.add(s);
    tried.add(s);
    return (s, UpdateRun.stage);
  }

  void ended(String name, UpdateRun kind, bool ok) {
    switch (kind) {
      case UpdateRun.season:
        runningSeasons--;
        (ok ? made : lost).add(name);
        // A stage of a made season holds back its episode's play, and the
        // stages of every season once no first episode is made any more.
        for (final e in [...lowered.keys]) {
          if (runningSeasons > 0 && seasonOf(e) != name) continue;
          final (pid, lowering) = lowered.remove(e)!;
          unawaited(lowering.then((_) => priority.raise(pid)));
        }
        if (!ok) failed.add(name);
      case UpdateRun.stage:
        inStage.remove(name);
        lowered.remove(name);
        if (ok) waiting.add(name);
      case UpdateRun.episode:
        if (!ok) failed.add(name);
    }
    onEnd(name, kind, ok);
    changed?.complete();
    changed = null;
  }

  Future<void> worker() async {
    while (true) {
      final pick = next();
      if (pick == null) {
        if (queue.isEmpty && toStart.isEmpty) return;
        // Every run left waits for a run of another task.
        if (running == 0) return;
        await (changed ??= Completer()).future;
        continue;
      }
      final (name, kind) = pick;
      if (kind == UpdateRun.episode && lost.contains(seasonOf(name))) {
        out.writeln('$name: not made, as ${seasonOf(name)} was not made');
        ended(name, kind, false);
        continue;
      }
      running++;
      if (kind == UpdateRun.season) runningSeasons++;
      final low = kind == UpdateRun.stage && runningSeasons > 0;
      final code = await runTool(
        name,
        [if (low) ...priority.prefix, ...cmd, ...argsOf(name, kind)],
        environment: environmentOf(name, kind),
        out: out,
        progress: progress,
        started: (p) {
          if (low) lowered[name] = (p.pid, priority.lower(p.pid));
        },
      );
      running--;
      ended(name, kind, code == 0);
    }
  }

  final n = jobs.clamp(1, 64);
  await Future.wait([for (var i = 0; i < n; i++) worker()]);
  return failed;
}
