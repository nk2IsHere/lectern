import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_declared.dart';
import '../game/game_episode_layers.dart';
import '../game/game_foreign.dart';
import '../game/game_jobs.dart';
import '../game/game_metadata.dart';
import '../game/game_migrate.dart';
import '../game/game_migrate_work.dart';
import '../game/game_migrations.dart';
import '../game/game_mods.dart';
import '../game/game_rebase.dart';
import '../game/game_remake.dart';
import '../game/game_season_balance.dart';
import '../game/game_stage.dart';
import '../game/game_update.dart';
import '../game/game_update_runs.dart';
import '../game/install_lookup.dart';
import '../game/run_priority.dart';
import 'game_command.dart' show seasonInstalls;
import 'game_update_options.dart';
import 'stdin_watch.dart';

/// `update [--check] [--season=…] [--slice=…]`: the game folder brought up
/// to date from the installs, the player's `game` step: a season without a
/// folder made whole, each overlay below the tools' format migrated and
/// each episode's cooked records cooked again where missing or older than
/// its records. A folder made here gets its pointers to the mods before its
/// first season. Each episode's overlays of the options of `--options`, such
/// as its female Jesse's (`ep101_female`), are made where missing. An episode whose slicer code
/// changed since its last step is not made again: the update prints a
/// reminder to register a migration. A season that the run made episodes
/// into is balanced once they are all made (`game_season_balance.dart`).
/// `--check` exits 0 only when nothing is to do.
class GameUpdateCommand extends Command<int> {
  GameUpdateCommand(this.out, this.runSlicer) {
    addUpdateOptions(argParser);
  }
  final StringSink out;
  final Slicer runSlicer;

  /// The release that this tool runs from, which tests replace.
  static McsmRelease? release = McsmRelease.current;

  /// The folder that holds each new season's staging, which tests replace.
  /// Null takes `work/game/` of the data folder.
  static String? staging;

  /// The folder of the player's runs, whose records of an episode's base
  /// a split moves to its layer, which tests replace. Null takes `runs/`
  /// of the data folder.
  static String? runs;

  /// The command line of the runs that this update starts, which tests
  /// replace. Null starts this tool again.
  static List<String>? command;

  /// The priority of the stages beside a new season's first episode, which
  /// tests replace.
  static RunPriority priority = RunPriority.system;

  String _staging(String season) =>
      seasonStaging(season, root: GameUpdateCommand.staging);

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
    // would hold back a listener on this one. It also passes the lines that
    // answer --ask-to-balance.
    final stop = argResults!['stop-with-stdin'] as bool;
    final lines = ReceivePort();
    final reader = stop || argResults!['ask-to-balance'] as bool
        ? await Isolate.spawn(readStdin, (lines.sendPort, stop))
        : null;
    lines.listen((l) {
      if (l is! String) {
        // The input closed and nothing answers any more.
        for (final w in _waits.values) {
          w.complete();
        }
        _waits.clear();
        _closed = true;
      } else if (l.trim().startsWith('balance ')) {
        final season = l.trim().substring('balance '.length);
        _go.add(season);
        _waits.remove(season)?.complete();
      }
    });
    try {
      return await _update();
    } finally {
      reader?.kill(priority: Isolate.immediate);
      lines.close();
    }
  }

  /// The seasons that the standard input allowed to balance and the waits
  /// for the others.
  final _go = <String>{};
  final _waits = <String, Completer<void>>{};
  bool _closed = false;

  /// The run folded episodes and planned again.
  bool _folded = false;

  /// Waits for the line `balance <season>` on the standard input.
  Future<void> _told(String season) => _go.contains(season) || _closed
      ? Future.value()
      : (_waits[season] ??= Completer()).future;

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
    if (argResults!['balance-only'] as bool) {
      final season = argResults!['season'] as String?;
      if (season == null) {
        throw UsageException('--balance-only needs --season', usage);
      }
      return balanceRun(
        (argResults!['out'] as String?) ?? gameDir(),
        season,
        commit: await updateCommit(repo, release),
        out: out,
      );
    }
    final Map<String, String> installs;
    try {
      installs = await seasonInstalls(argResults!, repo, out);
    } on InstallError catch (e) {
      out.writeln('game: $e');
      return 1;
    }
    // The declared slices: those of the scopes to make, and every one to
    // look up an overlay's.
    final declared = GameSlices(
      gameDeclarations(),
      scopes: scopesOf(
        argResults!['scope'] as String?,
        release: release != null,
      ),
    );
    // `--slice=ep101,ep102` limits the update to those slices, a slice
    // with options standing for its default option's layer. A layer's run
    // also takes its episode's base.
    final named = (argResults!['slice'] as String?)?.split(',');
    final only = named
        ?.map(declared.overlayNamed)
        .expand((n) => [n, ?declared.baseOfLayer(n)])
        .toSet();
    final into = argResults!['into'] as String?;
    final game = (argResults!['out'] as String?) ?? gameDir();
    final check = argResults!['check'] as bool;
    final no = declared.refused(named, game, argResults!['season'] as String?);
    no.map((why) => 'game: $why').forEach(out.writeln);
    if (no.isNotEmpty) return 1;
    if (argResults!['stage'] as bool) {
      final s = declared.slices.where((s) => only?.contains(s.name) ?? false);
      if (s.length != 1) {
        throw UsageException('--stage needs one episode in --slice', usage);
      }
      return stageEpisode(
        s.single,
        game: game,
        installs: installs,
        commit: await updateCommit(repo, release),
        staging: _staging(s.single.season),
        runSlicer: runSlicer,
        out: out,
        progress: (what) => out.writeln('progress: 0/1 $what'),
        intoArchive: into == null ? null : into == 'archive',
      );
    }
    // An overlay whose swap a stop left half done is put back first. A run
    // of one season or of some slices, which may run beside others, looks
    // at its own overlays alone, and a run of a new season at none.
    final mine =
        only ??
        switch (argResults!['season'] as String?) {
          final String season => {
            season,
            for (final s in [...declared.slices, ...declared.options])
              if (s.season == season) s.name,
          },
          null => null,
        };
    if (!check && !(argResults!['new-season'] as bool)) {
      for (final n in recoverSwaps(game, only: mine)) {
        out.writeln('$n: put back after a stopped swap');
      }
    }
    // A season with a folder is planned without its install too: its
    // marks, rewrites, splits and cooks need none.
    final seasons = [
      for (final season in declared.seasons)
        if ((argResults!['season'] == null ||
                argResults!['season'] == season) &&
            (installs.containsKey(season) &&
                    (only == null || declared.anyOf(season, only)) ||
                File(
                  '$game/$season/${SliceOverlays.metadataFile}',
                ).existsSync()))
          season,
    ];
    // The steps that slice from a season's install wait for it.
    String noInstall(String season) =>
        'the install of ${declared.declarations.season(season)?.label ?? season} '
        'is not found. Choose it in Settings, Game, Installed Games, or pass '
        '--$season=<folder>';
    final blocked = <String>[];
    final removed = {
      ...?(argResults!['remove-options'] as String?)
          ?.split(',')
          .where((o) => o.isNotEmpty),
    };
    final chosen =
        ((argResults!['options'] as String?)
                    ?.split(',')
                    .where((o) => o.isNotEmpty)
                    .toSet() ??
                declared.madeByDefault)
            .difference(removed);
    final optionSlices = [
      for (final o in declared.options)
        if (chosen.contains(declared.optionIdOf(o.name))) o,
    ];
    // The slices a season is made from, without the options' overlays.
    List<GameSlice> seasonSlices(String season) => [
      for (final s in declared.slices)
        if (s.season == season && (only == null || only.contains(s.name))) s,
    ];
    // Each episode is followed by its options' overlays, so an episode's
    // overlays are made one after the other.
    List<GameSlice> slicesOf(String season) => [
      for (final s in seasonSlices(season)) ...[
        s,
        for (final f in optionSlices)
          if (declared.optionOf(f.name) == s.name) f,
      ],
      for (final f in optionSlices)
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
    for (final (t, plan) in [...migrate]) {
      if (!installs.containsKey(t.season) &&
          (plan.remake || plan.parts.isNotEmpty)) {
        migrate.remove((t, plan));
        blocked.add(t.name);
        out.writeln(
          '${t.name}: format ${plan.from} to ${plan.to} slices it again, and '
          '${noInstall(t.season)}',
        );
        continue;
      }
      out.writeln(
        '${t.name}: format ${plan.from} to ${plan.to}, ${planText(plan)}',
      );
    }
    // A season whose files changed without its content id gets the id of
    // its files, and its episodes are checked as foreign ones.
    final staleIds = {
      for (final MapEntry(:key, :value) in staleContents(game).entries)
        if (seasons.contains(key)) key: value,
    };
    for (final MapEntry(key: b, value: id) in staleIds.entries) {
      out.writeln('$b: its files differ from its content id, now $id');
      if (!check) rewriteMetadata('$game/$b', contents: id);
    }
    // The overlays made over other files of their season, as ones copied
    // from another computer, and those without the Metal libraries that
    // this computer compiles.
    final foreign = [
      for (final n in foreignOverlays(game))
        if (seasons.contains(seasonOfOverlay(game, n)) &&
            (only == null || only.contains(n)))
          n,
    ];
    for (final n in foreign) {
      out.writeln(
        '$n: made over other files of ${seasonOfOverlay(game, n)}, to be '
        'rebuilt',
      );
    }
    final metal = metalToAdd(game, names: only);
    for (final n in metal) {
      out.writeln('$n: its Metal bundles carry no Metal libraries');
    }
    // The episodes with options. A run that the update starts leaves them
    // folded, and the update splits them at its end. The default option's
    // files may still be in the base's folder of the layout before layers.
    final keepFolded = argResults!['keep-folded'] as bool;
    final standing = [
      for (final season in seasons)
        if (!fresh.contains(season)) season,
    ];
    final layered = gameEpisodeLayers(
      game,
      declared.declarations,
      seasons: standing,
      only: only,
    );
    final splits = [
      if (!keepFolded)
        for (final e in layered)
          if (needsSplit(game, e)) e,
    ];
    final List<String> removals;
    try {
      removals = layersToRemove(
        game,
        declared.declarations,
        removed,
        seasons: standing,
        only: only,
      );
    } on ArgumentError catch (e) {
      throw UsageException('${e.message}', usage);
    }
    for (final n in removals) {
      out.writeln('$n: to be removed');
    }
    // An episode of a made season without its folder is made. The commit
    // rule is a reminder. It lists the slicer's commits since an episode's
    // last step that no migration covers.
    final pending = {
      for (final (t, _) in migrate) t.name,
      ...foreign,
      for (final e in layered)
        for (final o in e.options)
          if (o.from != o.layer) o.layer,
    };
    final missing = <GameSlice>[];
    var reminded = 0;
    for (final season in seasons) {
      // A new season's options' overlays are made after the season.
      // A new season is made from its first episode, which makes it
      // playable, then takes its other episodes one by one.
      if (fresh.contains(season)) {
        final first =
            seasonSlices(
              season,
            ).where((s) => s.name == declared.baseOf(season)).firstOrNull ??
            seasonSlices(season).firstOrNull;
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
        final unmade = unmadeEpisode(dir);
        final why = unmade ? const ['missing'] : await episodeStale(dir, repo);
        if (why.isEmpty) continue;
        if (meta == null || unmade) {
          if (!makes) continue;
          if (holdOf('$game/${s.name}') case final held?) {
            out.writeln('${s.name}: missing, held ($held)');
            continue;
          }
          if (!installs.containsKey(season)) {
            blocked.add(s.name);
            out.writeln('${s.name}: missing, and ${noInstall(season)}');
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
          // A missing or unmade episode's records come with its making.
          if (Directory('$game/${s.name}').existsSync() &&
              uncooked('$game/${s.name}', s.name) == null)
            if (staleRecords('$game/${s.name}', newest[season]!) case final r
                when r.isNotEmpty)
              s.name: r,
    };
    final cook = records();
    for (final season in fresh) {
      out.writeln('$season: no folder yet, to be made from the installs');
    }
    cook.forEach((e, r) => out.writeln('$e: cooked ${r.join(', ')} stale'));
    // A season marked before its new episodes is balanced once they are
    // all made. A run of some slices or of the migrations alone leaves it.
    final balance = makes && only == null && argResults!['balance'] as bool;
    final unbalanced = [
      for (final season in seasons)
        if (balance && !fresh.contains(season) && isUnbalanced(game, season))
          season,
    ];
    for (final season in unbalanced) {
      out.writeln('$season: to be balanced');
    }
    for (final e in splits) {
      out.writeln('${e.base}: to be split into its base and layers');
    }
    final todo =
        fresh.length +
        migrate.length +
        staleIds.length +
        foreign.length +
        metal.length +
        missing.length +
        cook.length +
        unbalanced.length +
        removals.length +
        splits.length +
        blocked.length;
    if (check) {
      out.writeln(todo == 0 ? 'game: current' : 'game: $todo to do');
      return todo == 0 ? 0 : 1;
    }
    if (todo == 0) {
      out.writeln('game: current');
      return 0;
    }
    for (final n in removals) {
      Directory('$game/$n').deleteSync(recursive: true);
      out.writeln('$n: removed');
    }
    // A run that writes a season's episodes folds their bases back into
    // their layers first and plans again on the folded episodes. A mark
    // rewrites each overlay's metadata.yml alone and folds nothing.
    final writes = {
      for (final (t, plan) in migrate)
        if (plan.remake ||
            plan.parts.isNotEmpty ||
            plan.rewriters.isNotEmpty ||
            plan.cook.isNotEmpty)
          t.season,
      for (final s in missing) s.season,
      ...unbalanced,
    };
    final fold = [
      for (final e in layered)
        if (e.hasBase && writes.contains(e.slice.season)) e,
    ];
    if (fold.isNotEmpty && !_folded) {
      _folded = true;
      foldEpisodes(game, fold, out: out);
      SliceOverlays.forgetAll();
      return _update();
    }
    // The plan read every overlay of the folder. A run of one episode goes
    // on for many minutes. An archive that a balance replaces meanwhile keeps
    // its space while this process holds it open.
    SliceOverlays.forgetAll();
    final commit = await updateCommit(repo, release);
    var step = 0, failed = 0;
    void progress(String what) => out.writeln('progress: $step/$todo $what');
    final jobs =
        int.tryParse(argResults!['jobs'] as String? ?? '') ?? defaultJobs();
    // Each child's shader compiles and workers take its share of the
    // processors, as the children run side by side.
    final share = '${(Platform.numberOfProcessors ~/ jobs).clamp(1, 64)}';
    final shares = {'MCSM_SHADER_JOBS': share, 'MCSM_THREADS': share};
    // A child run of an overlay ([runEach]), or of the overlays of one
    // episode ([GameSlices.runsApart]), reads the same folder, installs and
    // checkout as this one. A run of an episode looks at its own season
    // alone: the other season may have no folder yet while its first
    // episode is made, which the run would take as its own to make.
    List<String> child(
      String name, {
      required bool migrationsOnly,
      bool season = false,
    }) => [
      'game',
      'update',
      if (migrationsOnly) ...['--migrations-only', '--options='],
      season ? '--season=$name' : '--slice=$name',
      if (!season)
        if (declared.ofOverlay(declared.overlayNamed(name.split(',').first))
            case final s?)
          '--season=${s.season}',
      '--out=$game',
      if (repo != null) '--repo=$repo',
      for (final MapEntry(:key, :value) in installs.entries) '--$key=$value',
      if (into != null) '--into=$into',
      '--jobs=1',
      '--no-balance',
      '--keep-folded',
      '--stop-with-stdin',
    ];
    // The made overlays' records, cooked again where stale.
    void cookSeason(String season) {
      final beneath = seasonNewest(game, season);
      for (final s in slicesOf(season)) {
        final episode = '$game/${s.name}';
        if (!Directory(episode).existsSync()) continue;
        if (uncooked(episode, s.name) case final why?) {
          out.writeln(why);
          continue;
        }
        final r = staleRecords(episode, beneath);
        if (r.isEmpty) continue;
        progress('${s.name} cooking ${r.join(', ')}');
        cookRecords(episode, r);
      }
    }

    // Every overlay of the season that this run makes is made.
    bool complete(String season) => slicesOf(season).every((s) {
      final dir = '$game/${s.name}';
      final meta = overlayMetadata(dir);
      return meta != null &&
          (lastMade(meta) != null || ownFiles(dir).isNotEmpty);
    });
    // The balances run one after another, each once its season's
    // overlays are made. A season whose runs end while another season's go
    // on is balanced beside them. Its records are cooked within its
    // balance, as nothing writes its overlays after it.
    var balances = Future<void>.value();
    final balanced = <String>{};
    void balanceOnce(String season) {
      if (!balance || !balanced.add(season)) return;
      balances = balances.then((_) async {
        for (final s in slicesOf(season)) {
          SliceOverlays.forget('$game/${s.name}');
        }
        SliceOverlays.forget('$game/$season');
        if (!isUnbalanced(game, season) || !complete(season)) return;
        try {
          if (argResults!['ask-to-balance'] as bool) {
            out.writeln('$season: ready to balance');
            await _told(season);
          }
          progress('$season balancing');
          // With several runs at once the balance has a run of its own. This
          // process goes on starting runs and passing their lines meanwhile.
          if (jobs > 1) {
            final ok = await balanceApart(
              game,
              season,
              args: [if (repo != null) '--repo=$repo'],
              out: out,
              progress: progress,
              command: command,
            );
            if (!ok) failed++;
          } else {
            await balanceMarked(
              game,
              season,
              commit: commit,
              out: out,
              progress: progress,
              records: () => cookSeason(season),
            );
          }
        } on Object catch (e) {
          out.writeln(
            '$season: the balance stopped ($e); it runs again at the next '
            'update',
          );
          failed++;
        }
      });
    }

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
    // With several runs at once, each new season is a run of its own in the
    // runs of the missing episodes below. One at a time, it is made here
    // from its first episode.
    final pooled = jobs > 1 && fresh.isNotEmpty;
    for (final season in pooled ? const <String>[] : fresh) {
      step++;
      final built = await buildSeason(
        season,
        seasonSlices(season).take(1).toList(),
        game: game,
        installs: installs,
        commit: commit,
        runSlicer: runSlicer,
        out: out,
        progress: progress,
        intoArchive: into != 'folder',
        staging: _staging(season),
      );
      if (!built) failed++;
    }
    // A run of a new season alone leaves the rest to the update that
    // started it.
    if (argResults!['new-season'] as bool) {
      out.writeln(
        failed == 0 ? 'game: up to date at $commit' : 'game: $failed not made',
      );
      return failed == 0 ? 0 : 1;
    }
    // A foreign overlay is rebased where this folder holds every file that
    // it reads, else made again from the install as a missing one.
    for (final n in foreign) {
      step++;
      progress('$n rebuilding');
      try {
        if (rebuildForeign(game, n, commit: commit, out: out)) continue;
      } on Object catch (e) {
        out.writeln('$n: the rebuild stopped ($e); as it was');
        failed++;
        continue;
      }
      final s = declared.ofOverlay(n);
      if (s == null) {
        out.writeln('$n: not an overlay that the tools make; as it was');
        failed++;
        continue;
      }
      if (!installs.containsKey(s.season)) {
        out.writeln('$n: as it was, and ${noInstall(s.season)}');
        failed++;
        continue;
      }
      missing.add(s);
      step--;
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
      final runs = declared.runsApart([for (final (t, _) in apart) t.name]);
      if (runs.length > 1) {
        final lost = {
          for (final n in await runEach(
            runs.keys.toList(),
            (n) => child(runs[n]!.join(','), migrationsOnly: true),
            jobs: jobs,
            out: out,
            progress: progress,
            command: command,
            environment: shares,
          ))
            ...runs[n]!,
        };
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
          command: command,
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
          sliceOf: declared.ofOverlay,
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
    // The slices that a stopped update left in staging. A complete one that
    // this commit made for a make to come is taken, any other is deleted. A
    // run of some slices looks at theirs alone, and a run of the migrations
    // alone leaves them for the make.
    final missingNames = {for (final s in missing) s.name};
    final staged = <String>{};
    if (makes) {
      final keep = {
        if (pooled)
          for (final season in fresh)
            if (seasonSlices(
                  season,
                ).where((s) => s.name == declared.baseOf(season)).firstOrNull
                case final f?)
              f.name: stagedRecord(
                f,
                installs: installs,
                intoArchive: false,
                commit: commit,
              ),
        for (final s in missing)
          s.name: stagedRecord(
            s,
            installs: installs,
            intoArchive: remakeForm(
              '$game/${s.name}',
              into == null ? null : into == 'archive',
            ),
            commit: commit,
          ),
      };
      for (final n in sweepSeasons(
        seasons,
        _staging,
        keep,
        among: mine == null
            ? null
            : {
                ...mine,
                for (final n in mine)
                  for (final o in declared.optionsOf(n)) o.name,
              },
        out: out,
      )) {
        if (!missingNames.contains(n)) continue;
        staged.add(n);
        progress('$n staged');
      }
    }
    // A missing episode, of a new season or of an old one, holds what
    // differs from its season. The season is marked before the first of
    // them is made and balanced once they are all made. A season that a run
    // makes below is marked as that run ends.
    for (final season in {for (final s in missing) s.season}) {
      if (!pooled || !fresh.contains(season)) markUnbalanced(game, season);
    }
    // Side by side, each episode is made in a run of its own with its
    // options' overlays after it, as the run of an episode alone makes them.
    // A new season's run comes first. Its episodes are put in place once it
    // is made, whatever the other season's runs do, and a task that waits
    // for it meanwhile stages the slice of one of them
    // (game_update_runs.dart).
    final runOf = declared.runsApart([
      for (final s in missing)
        if (declared.optionOf(s.name) case final of
            when of == null || !missingNames.contains(of))
          s.name,
    ]);
    final episodeRuns = runOf.keys.toList();
    final apart = jobs > 1 && (pooled || episodeRuns.length > 1);
    if (apart) {
      final seasonOf = {
        for (final s in missing) s.name: s.season,
        for (final season in fresh) season: season,
      };
      // The overlays that each run makes, which the count of steps follows.
      final overlays = {
        for (final n in [if (pooled) ...fresh, ...episodeRuns])
          n: fresh.contains(n)
              ? 1
              : [
                  for (final m in runOf[n]!) ...[
                    m,
                    for (final o in declared.optionsOf(m))
                      if (missingNames.contains(o.name)) o.name,
                  ],
                ].length,
      };
      final runsLeft = <String, int>{};
      for (final n in overlays.keys) {
        runsLeft.update(seasonOf[n]!, (k) => k + 1, ifAbsent: () => 1);
      }
      final lostSeasons = <String>{};
      // A new season's run has the processors that the new seasons share,
      // as it starts beside the other new season's alone.
      final seasonShare =
          '${(Platform.numberOfProcessors ~/ fresh.length.clamp(1, 2)).clamp(1, 64)}';
      final lost = await runUpdate(
        seasons: pooled ? fresh : const [],
        episodes: episodeRuns,
        seasonOf: (n) => seasonOf[n]!,
        stageable: (n) =>
            declared.optionOf(n) == null && fresh.contains(seasonOf[n]),
        staged: staged,
        jobs: jobs,
        argsOf: (n, kind) => switch (kind) {
          UpdateRun.season => [
            ...child(n, migrationsOnly: false, season: true),
            '--new-season',
          ],
          UpdateRun.episode => child(
            runOf[n]!.join(','),
            migrationsOnly: false,
          ),
          UpdateRun.stage => [...child(n, migrationsOnly: false), '--stage'],
        },
        environmentOf: (n, kind) => kind == UpdateRun.season
            ? {'MCSM_SHADER_JOBS': seasonShare, 'MCSM_THREADS': seasonShare}
            : shares,
        out: out,
        progress: progress,
        priority: priority,
        command: command,
        onEnd: (n, kind, ok) {
          // A staged slice waits for its episode's run.
          if (kind == UpdateRun.stage) return;
          step += overlays[n]!;
          final season = seasonOf[n]!;
          if (!ok) lostSeasons.add(season);
          runsLeft[season] = runsLeft[season]! - 1;
          // A new season's episodes are put in place once it is marked.
          if (ok && n == season && runsLeft[season]! > 0) {
            SliceOverlays.forget('$game/$season');
            markUnbalanced(game, season);
          }
          if (runsLeft[season] == 0 && !lostSeasons.contains(season)) {
            balanceOnce(season);
          }
        },
      );
      for (final n in [...fresh, ...missingNames]) {
        SliceOverlays.forget('$game/$n');
      }
      failed += lost.length;
    }
    final oneByOne = apart ? const <GameSlice>[] : missing;
    for (final (i, s) in oneByOne.indexed) {
      step++;
      // The textures that its season's base slice and, for an option's
      // overlay, the overlay that the option reuses made at this commit are
      // taken as they are.
      final first = declared.baseOf(s.season);
      final male = declared.reusedBy(s.name);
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
        reuse: [
          if (first != s.name) '$game/$first',
          if (male != null && male != first) '$game/$male',
        ],
        staging: _staging(s.season),
      )) {
        failed++;
      }
      if (!oneByOne.skip(i + 1).any((x) => x.season == s.season)) {
        balanceOnce(s.season);
        await balances;
      }
    }
    // A season marked by a run that stopped is balanced here.
    seasons.forEach(balanceOnce);
    await balances;
    for (final n in metal) {
      step++;
      // A remake on this Mac has made them.
      if (metalOf(overlayMetadata('$game/$n')) != false) continue;
      progress('$n compiling Metal libraries');
      if (!await addMetal(game, n, out: out)) failed++;
    }
    // The records as the folder now stands (a made season or episode has
    // its agents and symbols cooked, not yet its branches).
    for (final season in seasons) {
      cookSeason(season);
    }
    // The episodes with options split again, those that this run made too.
    if (!keepFolded) {
      failed += splitAll(
        game,
        declared.declarations,
        seasons: seasons,
        only: only,
        planned: {for (final e in splits) e.base},
        runs: runs ?? mcsmPath('runs'),
        out: out,
        progress: (base, isPlanned) {
          if (isPlanned) step++;
          progress('$base splitting');
        },
      );
    }
    failed += blocked.length;
    out.writeln(
      failed == 0 ? 'game: up to date at $commit' : 'game: $failed not made',
    );
    return failed == 0 ? 0 : 1;
  }
}
