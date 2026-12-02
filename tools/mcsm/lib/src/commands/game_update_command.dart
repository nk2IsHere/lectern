import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_balance.dart';
import '../game/game_migrate.dart';
import '../game/game_migrate_work.dart';
import '../game/game_migrations.dart';
import '../game/game_mods.dart';
import '../game/game_remake.dart';
import '../game/game_update.dart';
import 'game_command.dart' show gameSlices;

/// `update [--check] [--season=…] [--slice=…]`: the game folder brought up
/// to date from the installs, the player's `game` step (its
/// prismarine.yaml): a season without a folder made whole, each overlay
/// below the tools' format migrated (`game_migrations.dart`), each episode
/// whose slicer code changed since its `provenance:` made again, and each
/// episode's cooked records (agents, symbols, branches) cooked again where
/// missing or older than its records. A folder made here also gets its
/// pointers to the repository's mods (`mcsm game mods`); an existing folder
/// gets them only from that command. `--check` prints what is stale and
/// exits 0 only when nothing is.
class GameUpdateCommand extends Command<int> {
  GameUpdateCommand(this.out, this.runSlicer) {
    argParser
      ..addFlag('check', help: 'Only say what is stale (exit 1 when any).')
      ..addFlag(
        'accept-changes',
        help: 'Take a remake that changes files the episode has.',
      )
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption('slice', help: 'Only this episode (`ep101`, …).')
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            'The form of what it makes: archive packs each overlay into its '
            'archives, folder writes files. By default a remade episode '
            'keeps its form and a new season is packed.',
      )
      ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
      ..addOption(
        'installs',
        help:
            'The folder with the s1/ and s2/ installs (default: '
            r'$MCSM_INSTALLS, else the repo).',
      );
  }
  final StringSink out;
  final Slicer runSlicer;
  @override
  final name = 'update';
  @override
  final description =
      'Bring the game folder up to date from the installs, or --check.';

  @override
  Future<int> run() async {
    final repo =
        (argResults!['repo'] as String?) ??
        mcsmRepo() ??
        (throw UsageException('not in the mcsm repository', usage));
    final installs =
        (argResults!['installs'] as String?) ??
        Platform.environment['MCSM_INSTALLS'] ??
        repo;
    final only = argResults!['slice'] as String?;
    final into = argResults!['into'] as String?;
    final game = gameDir();
    final seasons = [
      for (final season in ['s1', 's2'])
        if ((argResults!['season'] == null ||
                argResults!['season'] == season) &&
            Directory('$installs/$season').existsSync())
          season,
    ];
    List<GameSlice> slicesOf(String season) => [
      for (final s in gameSlices)
        if (s.season == season && (only == null || s.name == only)) s,
    ];
    // The plan: seasons to make, episodes to make again, records to cook.
    final fresh = [
      for (final season in seasons)
        if (!File('$game/$season/${SliceOverlays.metadataFile}').existsSync())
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
              (only == null || p.$1.name == only))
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
    final stale = <GameSlice>[];
    for (final season in seasons) {
      if (fresh.contains(season)) continue;
      for (final s in slicesOf(season)) {
        final why = await episodeStale('$game/${s.name}', repo);
        if (why.isEmpty) continue;
        if (holdOf('$game/${s.name}') case final held?) {
          out.writeln('${s.name}: stale, held ($held)');
          continue;
        }
        stale.add(s);
        out.writeln(
          '${s.name}: stale (${why.length == 1 ? why.first : '${why.length} commits'})',
        );
      }
    }
    // Each season's records walked once.
    final newest = {
      for (final season in seasons)
        if (!fresh.contains(season)) season: seasonNewest(game, season),
    };
    Map<String, List<String>> records() => {
      for (final season in newest.keys)
        for (final s in slicesOf(season))
          if (staleRecords('$game/${s.name}', newest[season]!) case final r
              when r.isNotEmpty)
            s.name: r,
    };
    final cook = records();
    for (final season in fresh) {
      out.writeln('$season: no folder yet, to be made from the installs');
    }
    cook.forEach((e, r) => out.writeln('$e: cooked ${r.join(', ')} stale'));
    final todo = fresh.length + migrate.length + stale.length + cook.length;
    if (argResults!['check'] as bool) {
      out.writeln(todo == 0 ? 'game: current' : 'game: $todo to do');
      return todo == 0 ? 0 : 1;
    }
    if (todo == 0) {
      out.writeln('game: current');
      return 0;
    }
    final commit = (await Process.run('git', [
      '-C',
      repo,
      'rev-parse',
      '--short=8',
      'HEAD',
    ])).stdout.toString().trim();
    var step = 0, failed = 0;
    void progress(String what) => out.writeln('progress: $step/$todo $what');
    for (final season in fresh) {
      step++;
      if (!await buildSeason(
        season,
        slicesOf(season),
        game: game,
        installs: installs,
        commit: commit,
        runSlicer: runSlicer,
        out: out,
        progress: progress,
        intoArchive: into != 'folder',
      )) {
        failed++;
      }
    }
    // A game folder made here points to the repository's mods, as
    // `mcsm game mods` would.
    if (fresh.isNotEmpty) {
      for (final m in repoMods(repo)) {
        final pointer = File(modPointer(game, m));
        if (pointer.existsSync()) continue;
        pointer.writeAsStringSync(modPointerText(m));
        out.writeln('$m: wrote ${pointer.path}');
      }
    }
    if (migrate.isNotEmpty) {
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
        plans: migrate,
      );
      step += migrate.length;
      failed += run.failed;
    }
    final remade = <String>{};
    for (final s in stale) {
      step++;
      // A remake that changes the episode is left for a look (recorded in
      // its provenance), not a failure of the update.
      if (await remakeEpisode(
        s,
        game: game,
        installs: installs,
        commit: commit,
        acceptChanges: argResults!['accept-changes'] as bool,
        runSlicer: runSlicer,
        out: out,
        progress: progress,
        intoArchive: into == null ? null : into == 'archive',
      )) {
        remade.add(s.season);
      }
    }
    // A remake puts its changes in its episode: the season takes back the
    // versions most of its episodes now hold.
    for (final season in remade) {
      progress('$season balancing');
      final b = await balanceSeason(game, season);
      out.writeln(
        '$season: ${b.moved} units to the season, ${b.removed} '
        "episodes' copies fewer, ${b.added} more",
      );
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
