// The runner of the game folder's migrations. It runs each season's and
// episode's plan from the format of its `metadata.yml` to the tools' own,
// with a journal (`migrating:`) that a crash leaves for the next run.

import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_base.dart';
import 'game_metadata.dart';
import 'game_migrations.dart';
import 'game_update.dart';

/// A season or an episode of [season] at [dir], an overlay of the game
/// folder that migrations cover.
typedef MigrationTarget = ({
  String name,
  String dir,
  String season,
  bool isSeason,
});

/// The work of the kinds of migration on the game folder. [ToolWork] does
/// it with the slicer and the cook. Tests give their own.
abstract interface class MigrationWork {
  /// Runs the cook [steps] on the episode at [dir] in place.
  Future<bool> recook(String dir, List<String> steps);

  /// Slices [parts] of the episode [name] again over a copy of it and puts
  /// the copy in its place.
  Future<bool> refresh(String name, List<String> parts);

  /// Runs the [rewriters] on the season or episode [name] in place.
  Future<bool> rewrite(String name, List<String> rewriters);

  /// Makes the episode [name] again whole and puts it in place.
  Future<bool> remake(String name);

  /// Moves the versions most of [season]'s episodes hold into the season.
  Future<void> balance(String season);
}

/// The declared seasons in their order.
List<String> get _seasons => [for (final p in gameProfiles()) p.season];

/// The seasons and episodes of [game] in the order migrations run, each
/// season after its episodes. An episode is an overlay with its
/// own boot that depends on a season, or the base of an episode's layers. Mods carry no format. A folder whose
/// name holds a dot, such as `ep202.next` of another run's swap, is not an
/// overlay.
List<MigrationTarget> migrationTargets(String game) {
  final dir = Directory(game);
  if (!dir.existsSync()) return const [];
  final episodes = <MigrationTarget>[];
  final seasons = <MigrationTarget>[];
  final names = [
    for (final d in listSlashed(dir).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.')) baseNameOf(d.path),
  ]..sort();
  for (final name in names) {
    final at = '$game/$name';
    // A season's `metadata.yml` may hold its comment alone.
    if (!File('$at/${SliceOverlays.metadataFile}').existsSync()) continue;
    final meta = overlayMetadata(at) ?? const {};
    if (_seasons.contains(name)) {
      seasons.add((name: name, dir: at, season: name, isSeason: true));
      continue;
    }
    // A layer lies on its episode's base, which lies on the season.
    final deps = SliceOverlays.dependenciesOf(meta);
    final season = [
      ...deps,
      for (final d in deps)
        if (SliceOverlays.isBase('$game/$d'))
          ...SliceOverlays.dependenciesOf(SliceOverlays.metadataOf('$game/$d')),
    ].where(_seasons.contains).firstOrNull;
    // A base holds no manifest of its own. A run that writes its season's
    // episodes folds it into its layers first, and a mark marks it.
    if (season == null ||
        (overlayGameFile(at, 'manifest.json') == null &&
            !SliceOverlays.isBase(at))) {
      continue;
    }
    episodes.add((name: name, dir: at, season: season, isSeason: false));
  }
  return [
    for (final s in _seasons) ...[
      ...episodes.where((e) => e.season == s),
      ...seasons.where((e) => e.season == s),
    ],
  ];
}

/// The plan of each overlay of [game] that is not current, with its
/// target. Throws [NewerFormat] for an overlay of a newer format.
List<(MigrationTarget, MigrationPlan)> migrationPlans(
  String game, {
  List<Migration> registry = migrations,
  int current = gameFormat,
  int below = remakeBelow,
}) => [
  for (final t in migrationTargets(game))
    if (planFor(
          t.name,
          overlayFormat(overlayMetadata(t.dir)),
          t.season,
          registry: registry,
          current: current,
          below: below,
          isSeason: t.isSeason,
        )
        case final plan?)
      (t, plan),
];

/// Writes the `metadata.yml` of the overlay [dir] again with its [format],
/// its [compatible] (by default the one it has), the journal's [migrating],
/// a season's [unbalanced] (by default the one it has) and [step] added to
/// its provenance. Its other keys and its first comment stay. The new text
/// replaces the file whole, as a stop while it is written would leave a
/// part of it.
void writeMigrationState(
  String dir, {
  required int format,
  int? compatible,
  int? migrating,
  bool? unbalanced,
  MadeStep? step,
}) {
  final f = File('$dir/${SliceOverlays.metadataFile}');
  final first = f.readAsLinesSync().firstOrNull ?? '';
  final meta = overlayMetadata(dir) ?? const {};
  final made = File('${f.path}.$pid.new');
  made.writeAsStringSync(
    metadataText(
      first.startsWith('# ')
          ? first.substring(2)
          : '${dir.substring(dir.lastIndexOf('/') + 1)}.',
      dependencies: SliceOverlays.dependenciesOf(meta),
      options: optionsOf(meta),
      provenance: [...provenanceOf(meta), ?step],
      hold: meta['hold'] as String?,
      format: format,
      compatible: compatible ?? compatibleOf(meta),
      migrating: migrating,
      unbalanced: unbalanced ?? seasonUnbalanced(meta),
      contents: contentsOf(meta),
      base: baseOf(meta),
      metal: metalOf(meta),
    ),
  );
  replaceFile(made.path, f.path);
}

/// The counts of a run of the migrations. [done] overlays reached the
/// format, [held] ones wait for their `hold:` and [failed] ones run again.
typedef MigrationRun = ({int done, int held, int failed});

/// Runs the plan of each overlay of [game] that is not current with
/// [work]. The journal `migrating:` is written first, then the work runs,
/// then the overlay gets the new format and a provenance step at the tools'
/// [commit] (none in a release), from which `game update`'s reminder lists
/// the slicer's commits. A season follows its episodes: it runs its plan's
/// rewriters, is balanced after a refresh or a remake of one of them, takes
/// their lowest format and waits while one of them is held or failed. An
/// overlay left with `migrating:` by a crash runs its plan again from its
/// start. [plans] runs those plans alone, by default every plan of
/// [migrationPlans]. [moved] and [waiting] name the seasons whose episodes
/// runs apart from this one (game_jobs.dart) refreshed or remade, or failed:
/// such a season is balanced, or waits.
Future<MigrationRun> runMigrations(
  String game,
  MigrationWork work, {
  String? commit,
  required StringSink out,
  required void Function(String) progress,
  List<(MigrationTarget, MigrationPlan)>? plans,
  List<Migration> registry = migrations,
  int current = gameFormat,
  int below = remakeBelow,
  Set<String> moved = const {},
  Set<String> waiting = const {},
}) async {
  plans ??= migrationPlans(
    game,
    registry: registry,
    current: current,
    below: below,
  );
  var done = 0, held = 0, failed = 0;
  waiting = {...waiting};
  moved = {...moved};
  final date = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  MadeStep stepOf(MigrationPlan p) => (
    at: commit,
    step:
        '$date: migrated from format ${p.from} to ${p.to}: ${planText(p)} '
        '(mcsm game update${commit == null ? '' : ' at $commit'})',
  );
  for (final (i, (t, plan)) in plans.indexed) {
    progress('migration ${i + 1}/${plans.length} ${t.name} ${planText(plan)}');
    if (t.isSeason) {
      if (waiting.contains(t.season)) {
        out.writeln('${t.name}: waits for its episodes');
        continue;
      }
      writeMigrationState(t.dir, format: plan.from, migrating: current);
      if (plan.rewriters.isNotEmpty &&
          !await work.rewrite(t.name, plan.rewriters)) {
        out.writeln(
          '${t.name}: the migration to format $current failed; it runs again '
          'at the next update',
        );
        failed++;
        continue;
      }
      if (moved.contains(t.season) || plan.remake || plan.parts.isNotEmpty) {
        await work.balance(t.season);
      }
      final lowest = [
        for (final e in migrationTargets(game))
          if (!e.isSeason && e.season == t.season)
            overlayFormat(overlayMetadata(e.dir)),
      ].fold(current, (a, b) => a < b ? a : b);
      writeMigrationState(
        t.dir,
        format: lowest,
        compatible: compatibleWith(lowest, registry: registry),
        step: stepOf(plan),
      );
      // The season and its episodes as they now stand, whose records a
      // migration from below the format that records them writes first.
      if (lowest >= baseRecordFormat) {
        progress('${t.name} writing records');
        writeSeasonRecords(t.dir, log: out.writeln);
      }
      out.writeln('${t.name}: format ${plan.from} to $lowest');
      done++;
      continue;
    }
    if (plan.remake) {
      if (holdOf(t.dir) case final why?) {
        out.writeln('${t.name}: its remake is held ($why)');
        waiting.add(t.season);
        held++;
        continue;
      }
    }
    writeMigrationState(t.dir, format: plan.from, migrating: current);
    var ok = true;
    if (plan.remake) {
      ok = await work.remake(t.name);
    } else {
      if (plan.parts.isNotEmpty) ok = await work.refresh(t.name, plan.parts);
      if (ok && plan.rewriters.isNotEmpty) {
        ok = await work.rewrite(t.name, plan.rewriters);
      }
      if (ok && plan.cook.isNotEmpty) ok = await work.recook(t.dir, plan.cook);
    }
    if (!ok) {
      out.writeln(
        '${t.name}: the migration to format $current failed; it runs again '
        'at the next update',
      );
      waiting.add(t.season);
      failed++;
      continue;
    }
    if (plan.remake || plan.parts.isNotEmpty) moved.add(t.season);
    writeMigrationState(
      t.dir,
      format: current,
      compatible: compatibleWith(current, registry: registry),
      step: stepOf(plan),
    );
    // An overlay from below the format that records its base is taken as
    // made over the season beside it. Its season's step writes the records
    // again after its own work.
    if (plan.from < baseRecordFormat && current >= baseRecordFormat) {
      writeBaseRecord(t.dir);
    }
    out.writeln(
      '${t.name}: format ${plan.from} to $current (${planText(plan)})',
    );
    done++;
  }
  return (done: done, held: held, failed: failed);
}
