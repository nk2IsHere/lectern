import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_folder.dart';
import '../game/game_metadata.dart';
import '../game/game_remake.dart';

/// One slice of the game tree and how the slicer makes it: the season, the
/// slice's name, and the arguments of `mcsm slice` after the install.
typedef GameSlice = ({String season, String name, List<String> args});

/// The UI and logic scenes the treehouse slice adds (as its reslice records
/// name them).
const _treehouseUi = [
  'logic', 'ui_overlay', 'ui_dialog', 'ui_inventory', 'ui_subtitle', //
  'ui_reticle', 'ui_menuPause', 'ui_bgMusic_menuPause', 'ui_header',
  'ui_headerBig', 'ui_listButton', 'ui_listButtonBig', 'ui_listSlider',
  'ui_listSliderBig', 'ui_listToggle', 'ui_listToggleBig', 'ui_popup',
  'ui_popupBig', 'ui_popupButton', 'ui_popupButtonBig', 'ui_tooltipDisplay',
  'ui_notification', 'ui_struggle', 'ui_action',
];

/// The same for the treasure room.
const _treasureRoomUi = [
  'logic', 'ui_overlay', 'ui_dialog', 'ui_inventory', 'ui_subtitle', //
  'ui_reticle', 'ui_fryingPan', 'audio', 'ui_quicktimeEvent',
  'ui_notification',
];

String _scenes(List<String> names) =>
    '--add-scenes=${[for (final n in names) '$n.scene'].join(',')}';

/// Every slice of the game tree: the eight episodes and five of the two
/// seasons, and the two scene slices the checks use.
final List<GameSlice> gameSlices = [
  for (var e = 1; e <= 8; e++)
    (
      season: 's1',
      name: 'ep10$e',
      args: ['--episode=Minecraft10$e', '--views'],
    ),
  (
    season: 's1',
    name: 'adv_forestTreehouse',
    args: [
      'adv_forestTreehouse.scene',
      '--episode=Minecraft101',
      _scenes(_treehouseUi),
      '--views',
    ],
  ),
  for (var e = 1; e <= 5; e++)
    (
      season: 's2',
      name: 'ep20$e',
      args: ['--episode=Minecraft20$e', '--views'],
    ),
  (
    season: 's2',
    name: 'adv_orderHallTreasureRoom201',
    args: [
      'adv_orderHallTreasureRoom201.scene',
      _scenes(_treasureRoomUi),
      '--views',
    ],
  ),
];

/// `mcsm game build|check|remake|copy|take|tidy`: the one game folder
/// (`converted/game/`, its seasons, episodes and mods side by side as
/// overlays; the one-game-folder spec in docs/superpowers/specs).
class GameCommand extends Command<int> {
  GameCommand(StringSink out, Future<int> Function(List<String>) runSlicer) {
    addSubcommand(_Build(out));
    addSubcommand(_CheckFolder(out));
    addSubcommand(_Remake(out, runSlicer));
    addSubcommand(_Copy(out));
    addSubcommand(_Take(out));
    addSubcommand(_Tidy(out));
  }
  @override
  final name = 'game';
  @override
  final description =
      'The one game folder: build it from slices, check it, remake stale '
      'episodes, copy one out and take it back.';
}

/// `build [--season=…]`: the game folder made from the live slices
/// (`converted/<season>/slices/`), each file linked, not copied.
class _Build extends Command<int> {
  _Build(this.out) {
    argParser
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'build';
  @override
  final description = 'Make the game folder from the live slices.';

  @override
  Future<int> run() async {
    final game = (argResults!['out'] as String?) ?? gameDir();
    final only = argResults!['season'] as String?;
    for (final season in ['s1', 's2']) {
      if (only != null && season != only) continue;
      if (Directory('$game/$season').existsSync()) {
        out.writeln('$game/$season exists; remove it first');
        return 1;
      }
    }
    await buildGameFolder(game, _liveSlices(only), log: out.writeln);
    return 0;
  }
}

/// `check [--season=…] [--slice=…]`: every file of the live slices read
/// through the game folder's lookup, compared by content.
class _CheckFolder extends Command<int> {
  _CheckFolder(this.out) {
    argParser
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption('slice', help: 'Only this slice.')
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'check';
  @override
  final description =
      'Compare every file of the live slices with what the game folder reads.';

  @override
  Future<int> run() async {
    final game = (argResults!['out'] as String?) ?? gameDir();
    final only = argResults!['slice'] as String?;
    var bad = 0;
    for (final s in _liveSlices(argResults!['season'] as String?)) {
      if (only != null && s.name != only) continue;
      final problems = await checkGameEpisode(game, s);
      problems
          .take(10)
          .forEach((p) => out.writeln('${s.season}/${s.name}: $p'));
      out.writeln(
        '${s.season}/${s.name}: '
        '${problems.isEmpty ? 'same' : '${problems.length} differ'}',
      );
      if (problems.isNotEmpty) bad++;
    }
    return bad == 0 ? 0 : 1;
  }
}

/// The slices of [season] (both when null) in their old place, one folder
/// each (`converted/<season>/slices/<name>`), with an entry in [gameSlices]:
/// what `build` makes the game folder from and `check` compares it with.
List<GameSource> _liveSlices(String? season) => [
  for (final s in gameSlices)
    if ((season == null || s.season == season) &&
        Directory('${convertedSlicesDir(s.season)}/${s.name}').existsSync())
      (
        season: s.season,
        name: s.name,
        dir: '${convertedSlicesDir(s.season)}/${s.name}',
      ),
];

/// `remake [--check] [--season=…] [--slice=…]`: remakes the game folder's
/// stale episodes from the installs (the player-as-app spec in
/// docs/superpowers/specs, track D): an episode whose slicer code changed
/// since the last commit its `metadata.yml`'s `provenance:` names is sliced
/// whole into staging, its programs cooked, and put in place as a new
/// overlay holding what differs from its season. One episode at a time,
/// each put in place whole or not at all. `--check` exits 0 when every
/// episode with an install is current.
class _Remake extends Command<int> {
  _Remake(this.out, this.runSlicer) {
    argParser
      ..addFlag('check', help: 'Only say what is stale (exit 1 when any).')
      ..addFlag(
        'accept-changes',
        help:
            'Take a remake that changes files the episode has (else only one '
            'that adds to it).',
      )
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption('slice', help: 'Only this episode (`ep101`, …).')
      ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
      ..addOption(
        'installs',
        help: 'The folder with the s1/ and s2/ installs (default: the repo).',
      );
  }
  final StringSink out;

  /// Runs `mcsm <args>` (the slice and cook commands) and returns its code.
  final Future<int> Function(List<String> args) runSlicer;

  @override
  final name = 'remake';
  @override
  final description =
      "Remake the game folder's stale episodes from the installs, or --check.";

  @override
  Future<int> run() async {
    final repo =
        (argResults!['repo'] as String?) ??
        mcsmRepo() ??
        (throw UsageException('not in the mcsm repository', usage));
    final installs = (argResults!['installs'] as String?) ?? repo;
    final season = argResults!['season'] as String?;
    final only = argResults!['slice'] as String?;
    final todo = <GameSlice>[];
    for (final s in gameSlices) {
      if (season != null && s.season != season) continue;
      if (only != null && s.name != only) continue;
      if (!Directory('$installs/${s.season}').existsSync()) continue;
      final why = await episodeStale('${gameDir()}/${s.name}', repo);
      if (why.isEmpty) continue;
      todo.add(s);
      out.writeln(
        '${s.name}: stale (${why.length == 1 ? why.first : '${why.length} commits'})',
      );
    }
    if (argResults!['check'] as bool) {
      out.writeln(
        todo.isEmpty ? 'game: current' : 'game: ${todo.length} stale',
      );
      return todo.isEmpty ? 0 : 1;
    }
    final commit = (await Process.run('git', [
      '-C',
      repo,
      'rev-parse',
      '--short=8',
      'HEAD',
    ])).stdout.toString().trim();
    var taken = 0, left = 0;
    for (final (i, s) in todo.indexed) {
      final episode = '${gameDir()}/${s.name}';
      final staging = mcsmPath('work/game/${s.season}');
      final made = '$staging/slices/${s.name}';
      if (Directory(made).existsSync()) {
        Directory(made).deleteSync(recursive: true);
      }
      out.writeln('progress: ${i + 1}/${todo.length} ${s.name} slicing');
      if (await runSlicer([
            'slice',
            '$installs/${s.season}',
            ...s.args,
            '--out=$staging',
          ]) !=
          0) {
        out.writeln('${s.name}: the slice failed; the episode is as it was');
        return 1;
      }
      out.writeln('progress: ${i + 1}/${todo.length} ${s.name} cooking');
      if (await runSlicer(['cook', made, '--programs']) != 0) {
        out.writeln('${s.name}: the cook failed; the episode is as it was');
        return 1;
      }
      // The cook's pulled scene data of an S1 slice stays out of the folder
      // until its arrays shrink (the S1 cook spec, "Open").
      final pulled = Directory('$made/cooked/pulled');
      if (pulled.existsSync()) {
        for (final d in pulled.listSync().whereType<Directory>()) {
          if (!d.path.endsWith('/shaders')) d.deleteSync(recursive: true);
        }
      }
      // A remake replaces the episode on its own only where it adds: every
      // file the episode sees comes out the same, but the listings of what
      // was made. Anything else waits for a look (S2's slices differ from
      // today's slicer throughout).
      if (Directory(episode).existsSync() &&
          !(argResults!['accept-changes'] as bool)) {
        final changed = await remakeChanges(episode, made);
        if (changed.isNotEmpty) {
          changed.take(10).forEach((p) => out.writeln('${s.name}: changes $p'));
          out.writeln(
            '${s.name}: ${changed.length} files change; left as it was '
            '(--accept-changes takes it)',
          );
          Directory(made).deleteSync(recursive: true);
          left++;
          continue;
        }
      }
      out.writeln(
        'progress: ${i + 1}/${todo.length} ${s.name} putting in place',
      );
      await mergeEpisode(episode, made, (
        at: commit,
        step:
            '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
            'made whole by mcsm game remake (mcsm slice ${s.args.join(' ')}; '
            'mcsm cook --programs)',
      ));
      Directory(made).deleteSync(recursive: true);
      out.writeln('${s.name}: made at $commit');
      taken++;
    }
    out.writeln(
      'game: $taken made${left == 0 ? '' : ', $left left as they were'}',
    );
    return left == 0 ? 0 : 1;
  }
}

/// `copy <episode> <dir>`: an episode's whole view put into a new folder,
/// a slice of its own for a refresh tool to write into (APFS clones on
/// macOS: no space until a file changes; copies elsewhere).
class _Copy extends Command<int> {
  _Copy(this.out);
  final StringSink out;
  @override
  final name = 'copy';
  @override
  final description = "Put an episode's whole view into a new folder.";

  @override
  Future<int> run() async {
    final [name, dir] = switch (argResults!.rest) {
      [final a, final b] => [a, b],
      _ => throw UsageException('copy <episode> <dir>', usage),
    };
    final episode = '${gameDir()}/$name';
    if (overlayMetadata(episode) == null) {
      out.writeln('$episode: no episode there');
      return 1;
    }
    copyEpisode(episode, dir);
    out.writeln('$name: copied to $dir');
    return 0;
  }
}

/// `take <dir> --episode=… --step=… [--at=<commit>]`: a slice made or
/// refreshed outside the folder put in the episode's place over what it
/// sits on, as a remake is; `--step` says what was done and `--at` names
/// the commit of the code that did it, added to the episode's `provenance:`.
class _Take extends Command<int> {
  _Take(this.out) {
    argParser
      ..addOption('episode', mandatory: true)
      ..addOption('step', mandatory: true, help: 'What was done to it.')
      ..addOption('at', help: 'The commit of the code that did it.');
  }
  final StringSink out;
  @override
  final name = 'take';
  @override
  final description = "Put a slice in an episode's place, with what was done.";

  @override
  Future<int> run() async {
    final dir = switch (argResults!.rest) {
      [final d] => d,
      _ => throw UsageException('take <dir> --episode=…', usage),
    };
    final name = argResults!['episode'] as String;
    final episode = '${gameDir()}/$name';
    final meta = overlayMetadata(episode);
    if (meta == null) {
      out.writeln('$episode: no episode there');
      return 1;
    }
    final at = argResults!['at'] as String?;
    await mergeEpisode(episode, dir, (
      at: at,
      step:
          '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
          '${argResults!['step']}',
    ));
    out.writeln('$name: taken from $dir');
    return 0;
  }
}

/// `tidy`: every episode's manifest of the game folder brought to the
/// folder's form in place (the records folded in, the slicer's report
/// parts moved to its slice report), as `build` and `take` write it.
class _Tidy extends Command<int> {
  _Tidy(this.out);
  final StringSink out;
  @override
  final name = 'tidy';
  @override
  final description = "Bring the game folder's manifests to its form.";

  @override
  Future<int> run() async {
    final game = Directory(gameDir());
    for (final d
        in game.listSync().whereType<Directory>().toList()
          ..sort((a, b) => a.path.compareTo(b.path))) {
      if (!SliceOverlays.playable(d.path)) continue;
      final name = d.path.substring(d.path.lastIndexOf('/') + 1);
      switch (tidyEpisode(d.path)) {
        case (final before, final after):
          out.writeln(
            '$name: ${(before / 1e6).toStringAsFixed(1)} MB -> '
            '${(after / 1e6).toStringAsFixed(1)} MB',
          );
        case null:
          out.writeln('$name: in form');
      }
    }
    return 0;
  }
}
