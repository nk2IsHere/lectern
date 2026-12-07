import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_jobs.dart';
import '../game/game_metadata.dart';
import '../game/game_migrate.dart';
import '../game/game_migrate_work.dart';
import '../game/game_migrations.dart';
import '../game/game_mods.dart';
import '../game/game_remake.dart';
import '../game/game_update.dart';
import '../game/install_lookup.dart';
import 'game_command.dart' show gameSlices, seasonInstalls;

/// `update [--check] [--season=…] [--slice=…]`: the game folder brought up
/// to date from the installs, the player's `game` step (its
/// prismarine.yaml): a season without a folder made whole, each overlay
/// below the tools' format migrated (`game_migrations.dart`) and each
/// episode's cooked records (agents, symbols, branches) cooked again where
/// missing or older than its records. A folder made here gets its pointers
/// to the mods of the repository or the release (`mcsm game mods`) before
/// its first season. An existing folder gets them only from that command.
/// Each episode's female overlay (`ep101_female`) is made where missing,
/// unless `--no-female`. An episode whose slicer code changed since its
/// last step is not made again: the update prints a reminder to register a
/// migration. `--check` exits 0 only when nothing is to do.
class GameUpdateCommand extends Command<int> {
  GameUpdateCommand(this.out, this.runSlicer) {
    argParser
      ..addFlag('check', help: 'Only say what is stale (exit 1 when any).')
      ..addFlag(
        'migrations-only',
        help:
            'Only migrate the overlays below the format and cook their '
            'stale records: no season or episode is made.',
      )
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption(
        'slice',
        help: 'Only these episodes, separated by commas (`ep101,ep102`).',
      )
      ..addFlag(
        'female',
        defaultsTo: true,
        help:
            "Make each episode's overlay for the female Jesse "
            '(`ep101_female`) where missing. On by default.',
      )
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            'The form of what it makes: archive packs each overlay into its '
            'archives, folder writes files. By default a remade episode '
            'keeps its form and a new season is packed.',
      )
      ..addFlag(
        'stop-with-stdin',
        help:
            'End at once when the standard input closes, as it does when '
            'the program that started the tool ends.',
      )
      ..addOption('out', help: 'The game folder (default: converted/game).')
      ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
      ..addOption('s1', help: "Season One's install folder.")
      ..addOption('s2', help: "Season Two's install folder.")
      ..addOption(
        'installs',
        help:
            r'A folder with the installs as s1/ and s2/, in place of '
            r'$MCSM_INSTALLS.',
      )
      ..addOption(
        'jobs',
        help:
            'How many episodes to migrate or make at once, each in a '
            'process of its own (default: one per processor but one, as '
            'many as the free memory holds). A season follows its episodes.',
      );
  }
  final StringSink out;
  final Slicer runSlicer;

  /// The release that this tool runs from, which tests replace.
  static McsmRelease? release = McsmRelease.current;

  /// The folder that holds each new season's staging, which tests replace.
  /// Null takes `work/game/` of the data folder.
  static String? staging;

  @override
  final name = 'update';
  @override
  final description =
      'Bring the game folder up to date from the installs, or --check.';

  @override
  Future<int> run() async {
    // The player's setup keeps the tool's standard input open while it
    // runs. A player that quits or crashes closes it, and the tool must not
    // go on writing the game folder that the next start continues. The
    // watch has an isolate of its own: the slicer's long synchronous steps
    // would hold back a listener on this one.
    final parent = argResults!['stop-with-stdin'] as bool
        ? await Isolate.spawn(_exitWithStdin, null)
        : null;
    try {
      return await _update();
    } finally {
      parent?.kill(priority: Isolate.immediate);
    }
  }

  Future<int> _update() async {
    // A release has no checkout: its commit is the one it was built from,
    // the commit rule's reminder is left out and no install is looked for
    // beside a checkout.
    final release = GameUpdateCommand.release;
    final repo =
        (argResults!['repo'] as String?) ??
        (release == null ? mcsmRepo() : null);
    if (repo == null && release == null) {
      throw UsageException('not in the mcsm repository or a release', usage);
    }
    final Map<String, String> installs;
    try {
      installs = await seasonInstalls(argResults!, repo, out);
    } on InstallError catch (e) {
      out.writeln('game: $e');
      return 1;
    }
    // `--slice=ep101,ep102` limits the update to those slices.
    final only = (argResults!['slice'] as String?)?.split(',').toSet();
    final into = argResults!['into'] as String?;
    final game = (argResults!['out'] as String?) ?? gameDir();
    final seasons = [
      for (final season in ['s1', 's2'])
        if ((argResults!['season'] == null ||
                argResults!['season'] == season) &&
            installs.containsKey(season))
          season,
    ];
    final female = argResults!['female'] as bool
        ? femaleSlices(gameSlices)
        : const <GameSlice>[];
    // The slices a season is made from, without the female overlays.
    List<GameSlice> seasonSlices(String season) => [
      for (final s in gameSlices)
        if (s.season == season && (only == null || only.contains(s.name))) s,
    ];
    // Each episode is followed by its female overlay, so an episode's two
    // Jesses are made one after the other.
    List<GameSlice> slicesOf(String season) => [
      for (final s in seasonSlices(season)) ...[
        s,
        for (final f in female)
          if (f.name == '${s.name}_female') f,
      ],
      for (final f in female)
        if (f.season == season && only != null && only.contains(f.name)) f,
    ];
    // The plan: seasons to make, episodes to make again, records to cook.
    final makes = !(argResults!['migrations-only'] as bool);
    final fresh = [
      for (final season in seasons)
        if (makes &&
            !File('$game/$season/${SliceOverlays.metadataFile}').existsSync())
          season,
    ];
    // The migrations of the overlays below the tools' format, of the seasons
    // that have a folder.
    final List<(MigrationTarget, MigrationPlan)> migrate;
    try {
      migrate = [
        for (final p in migrationPlans(game))
          if (seasons.contains(p.$1.season) &&
              !fresh.contains(p.$1.season) &&
              (only == null || only.contains(p.$1.name)))
            p,
      ];
    } on NewerFormat catch (e) {
      out.writeln('game: $e');
      return 1;
    }
    for (final (t, plan) in migrate) {
      out.writeln(
        '${t.name}: format ${plan.from} to ${plan.to}, ${planText(plan)}',
      );
    }
    // An episode of a made season without its folder is made. The commit
    // rule is a reminder. It lists the slicer's commits since an episode's
    // last step that no migration covers.
    final pending = {for (final (t, _) in migrate) t.name};
    final missing = <GameSlice>[];
    var reminded = 0;
    for (final season in seasons) {
      // A new season's female overlays are made after the season.
      // A new season is made from its first episode, which makes it
      // playable, then takes its other episodes one by one.
      if (fresh.contains(season)) {
        final first = seasonSlices(season).firstOrNull;
        missing.addAll([
          for (final s in slicesOf(season))
            if (s != first) s,
        ]);
        continue;
      }
      for (final s in slicesOf(season)) {
        if (pending.contains(s.name)) continue;
        final dir = '$game/${s.name}';
        final meta = overlayMetadata(dir);
        // A making stopped between the episode's metadata.yml and its put in
        // place leaves the metadata alone: the episode is made again.
        final unmade =
            meta != null && lastMade(meta) == null && ownFiles(dir).isEmpty;
        final why = unmade ? const ['missing'] : await episodeStale(dir, repo);
        if (why.isEmpty) continue;
        if (meta == null || unmade) {
          if (!makes) continue;
          if (holdOf('$game/${s.name}') case final held?) {
            out.writeln('${s.name}: missing, held ($held)');
            continue;
          }
          missing.add(s);
          out.writeln('${s.name}: missing, to be made from the installs');
          continue;
        }
        reminded++;
        out.writeln(slicerReminder(s.name, why));
      }
    }
    if (reminded > 0) {
      out.writeln(
        'game: the slicer changed and the format did not; register a '
        'migration if its output changed '
        '(tools/mcsm/lib/src/game/game_migrations.dart), else mark the '
        'episodes current (mcsm game mark <episode>… --step=… --at=<commit>)',
      );
    }
    // Each season's records walked once.
    final newest = {
      for (final season in seasons)
        if (!fresh.contains(season)) season: seasonNewest(game, season),
    };
    Map<String, List<String>> records() => {
      for (final season in newest.keys)
        for (final s in slicesOf(season))
          // A missing episode's records come with its making.
          if (Directory('$game/${s.name}').existsSync())
            if (staleRecords('$game/${s.name}', newest[season]!) case final r
                when r.isNotEmpty)
              s.name: r,
    };
    final cook = records();
    for (final season in fresh) {
      out.writeln('$season: no folder yet, to be made from the installs');
    }
    cook.forEach((e, r) => out.writeln('$e: cooked ${r.join(', ')} stale'));
    final todo = fresh.length + migrate.length + missing.length + cook.length;
    if (argResults!['check'] as bool) {
      out.writeln(todo == 0 ? 'game: current' : 'game: $todo to do');
      return todo == 0 ? 0 : 1;
    }
    if (todo == 0) {
      out.writeln('game: current');
      return 0;
    }
    final commit = repo == null
        ? release!.commit
        : (await Process.run('git', [
            '-C',
            repo,
            'rev-parse',
            '--short=8',
            'HEAD',
          ])).stdout.toString().trim();
    var step = 0, failed = 0;
    void progress(String what) => out.writeln('progress: $step/$todo $what');
    final jobs =
        int.tryParse(argResults!['jobs'] as String? ?? '') ?? defaultJobs();
    // Each child's shader compiles take its share of the processors, as the
    // children run side by side.
    final shares = {
      'MCSM_SHADER_JOBS':
          '${(Platform.numberOfProcessors ~/ jobs).clamp(1, 64)}',
    };
    // A child run of one overlay ([runEach]) reads the same folder,
    // installs and checkout as this one.
    List<String> child(
      String name, {
      required bool migrationsOnly,
      bool season = false,
    }) => [
      'game',
      'update',
      if (migrationsOnly) ...['--migrations-only', '--no-female'],
      season ? '--season=$name' : '--slice=$name',
      '--out=$game',
      if (repo != null) '--repo=$repo',
      for (final MapEntry(:key, :value) in installs.entries) '--$key=$value',
      if (into != null) '--into=$into',
      '--jobs=1',
      '--stop-with-stdin',
    ];
    // A game folder made here points to the repository's mods, as
    // `mcsm game mods` would. The pointers come before the first season.
    // The player opens the main menu and plays an episode while the
    // conversion goes on. The menu's kit and the UI in play need the UI
    // mod.
    if (fresh.isNotEmpty) {
      Directory(game).createSync(recursive: true);
      for (final m in repoMods(repo ?? release!.resources)) {
        final pointer = File(modPointer(game, m));
        if (pointer.existsSync()) continue;
        pointer.writeAsStringSync(modPointerText(m));
        out.writeln('$m: wrote ${pointer.path}');
      }
    }
    for (final season in fresh) {
      step++;
      if (!await buildSeason(
        season,
        seasonSlices(season).take(1).toList(),
        game: game,
        installs: installs,
        commit: commit,
        runSlicer: runSlicer,
        out: out,
        progress: progress,
        intoArchive: into != 'folder',
        staging: staging == null ? null : '$staging/$season',
      )) {
        failed++;
      }
    }
    if (migrate.isNotEmpty) {
      // The episodes migrate side by side, each in a run of its own; the
      // seasons and the held remakes follow here, a season after its
      // episodes.
      var plans = migrate;
      final moved = <String>{}, waiting = <String>{};
      final apart = [
        if (jobs > 1)
          for (final (t, p) in migrate)
            if (!t.isSeason && !(p.remake && holdOf(t.dir) != null)) (t, p),
      ];
      if (apart.length > 1) {
        final lost = await runEach(
          [for (final (t, _) in apart) t.name],
          (n) => child(n, migrationsOnly: true),
          jobs: jobs,
          out: out,
          progress: progress,
          environment: shares,
        );
        // The children put the episodes in place anew: what this process
        // read of them before is stale, and a season's balance reads them.
        for (final (t, _) in apart) {
          SliceOverlays.forget(t.dir);
        }
        for (final (t, p) in apart) {
          if (lost.contains(t.name)) {
            waiting.add(t.season);
            failed++;
          } else if (p.remake || p.parts.isNotEmpty) {
            moved.add(t.season);
          }
        }
        final names = {for (final (t, _) in apart) t.name};
        plans = [
          for (final x in migrate)
            if (!names.contains(x.$1.name)) x,
        ];
      }
      // The seasons are balanced and packed side by side, each in a run of
      // its own, once their episodes are in place; a season whose episode
      // failed waits here.
      final both = [
        if (jobs > 1 && plans.every((x) => x.$1.isSeason))
          for (final (t, _) in plans)
            if (!waiting.contains(t.season)) t.name,
      ];
      if (both.length > 1) {
        final lost = await runEach(
          both,
          (n) => child(n, migrationsOnly: true, season: true),
          jobs: jobs,
          out: out,
          progress: progress,
          environment: shares,
        );
        for (final n in both) {
          SliceOverlays.forget('$game/$n');
        }
        failed += lost.length;
        plans = [
          for (final x in plans)
            if (!both.contains(x.$1.name)) x,
        ];
      }
      final run = await runMigrations(
        game,
        ToolWork(
          game: game,
          installs: installs,
          slices: gameSlices,
          runSlicer: runSlicer,
          out: out,
          progress: progress,
          staging: mcsmPath('work/game/migrate'),
          commit: commit,
        ),
        commit: commit,
        out: out,
        progress: progress,
        plans: plans,
        moved: moved,
        waiting: waiting,
      );
      step += migrate.length;
      failed += run.failed;
    }
    // A missing episode, of a new season or of an old one, holds what
    // differs from its season, whose files stay as they are: the season is
    // not balanced after it.
    // Side by side, each episode is made in a run of its own with its female
    // overlay after it, as the run of an episode alone makes both.
    final missingNames = {for (final s in missing) s.name};
    final made = jobs > 1 && missing.length > 1
        ? [
            for (final s in missing)
              if (!s.name.endsWith('_female') ||
                  !missingNames.contains(
                    s.name.substring(0, s.name.length - '_female'.length),
                  ))
                s.name,
          ]
        : const <String>[];
    if (made.length > 1) {
      final lost = await runEach(
        made,
        (n) => child(n, migrationsOnly: false),
        jobs: jobs,
        out: out,
        progress: progress,
        environment: shares,
      );
      for (final s in missing) {
        SliceOverlays.forget('$game/${s.name}');
      }
      step += missing.length;
      failed += lost.length;
    }
    for (final s in made.length > 1 ? const <GameSlice>[] : missing) {
      step++;
      if (!await remakeEpisode(
        s,
        game: game,
        installs: installs,
        commit: commit,
        acceptChanges: true,
        runSlicer: runSlicer,
        out: out,
        progress: progress,
        intoArchive: into == null ? null : into == 'archive',
      )) {
        failed++;
      }
    }
    // The records as the folder now stands (a made season or episode has
    // its agents and symbols cooked, not yet its branches).
    for (final season in seasons) {
      final beneath = seasonNewest(game, season);
      for (final s in slicesOf(season)) {
        final episode = '$game/${s.name}';
        if (!Directory(episode).existsSync()) continue;
        final r = staleRecords(episode, beneath);
        if (r.isEmpty) continue;
        progress('${s.name} cooking ${r.join(', ')}');
        cookRecords(episode, r);
      }
    }
    out.writeln(
      failed == 0 ? 'game: up to date at $commit' : 'game: $failed not made',
    );
    return failed == 0 ? 0 : 1;
  }
}

/// Ends the process once its standard input closes.
void _exitWithStdin(Object? _) {
  stdin.listen((_) {}, onDone: () => exit(1));
}
