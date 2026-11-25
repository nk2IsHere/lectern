import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_folder.dart';
import '../store/store.dart';
import '../store/store_parts.dart';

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

/// `mcsm game build|check|remake`: the one game folder
/// (`converted/game/<season>/`, its episodes in `episodes/<name>/`; the
/// one-game-folder spec in docs/superpowers/specs).
class GameCommand extends Command<int> {
  GameCommand(StringSink out, Future<int> Function(List<String>) runSlicer) {
    addSubcommand(_Build(out));
    addSubcommand(_CheckFolder(out));
    addSubcommand(_Remake(out, runSlicer));
  }
  @override
  final name = 'game';
  @override
  final description =
      'The one game folder: build it from slices, check it, remake stale '
      'episodes.';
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

/// The live slices of [season] (both when null) with an `episodes` entry
/// in [gameSlices].
List<GameSource> _liveSlices(String? season) => [
  for (final s in gameSlices)
    if ((season == null || s.season == season) &&
        Directory(convertedSlice(s.name, season: s.season)).existsSync())
      (
        season: s.season,
        name: s.name,
        dir: convertedSlice(s.name, season: s.season),
      ),
];

/// `remake [--check] [--season=…] [--slice=…]`: makes the game tree's
/// stale slices from the installs (the player-as-app spec in
/// docs/superpowers/specs, track D): each slice whose map is missing or
/// whose parts `store stale` lists is sliced whole into a staging folder,
/// its programs cooked, taken into the store and put in place
/// (`store take`), stamped with the repository's commit. One slice at a
/// time, each taken whole or not at all, so a stop loses only the slice in
/// work. `--check` exits 0 when every slice with an install is current.
class _Remake extends Command<int> {
  _Remake(this.out, this.runSlicer) {
    argParser
      ..addFlag('check', help: 'Only say what is stale (exit 1 when any).')
      ..addFlag(
        'accept-changes',
        help:
            'Take a remake whose files differ from the live slice (else '
            'only one that adds to it).',
      )
      ..addOption('season', allowed: ['s1', 's2'])
      ..addOption('slice', help: 'Only this slice (`ep101`, …).')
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
      "Make the game tree's stale slices from the installs, or --check.";

  @override
  Future<int> run() async {
    final repo =
        (argResults!['repo'] as String?) ??
        mcsmRepo() ??
        (throw UsageException('not in the mcsm repository', usage));
    final installs = (argResults!['installs'] as String?) ?? repo;
    final season = argResults!['season'] as String?;
    final only = argResults!['slice'] as String?;
    final store = Store(mcsmPath('converted/store'));
    final todo = <GameSlice>[];
    for (final s in gameSlices) {
      if (season != null && s.season != season) continue;
      if (only != null && s.name != only) continue;
      if (!Directory('$installs/${s.season}').existsSync()) continue;
      final ep = '${s.season}/${s.name}';
      final why = !File(store.mapPath(ep)).existsSync()
          ? const {
              'map': ['none'],
            }
          : await store.stale(ep, repo);
      if (why.isEmpty) continue;
      todo.add(s);
      out.writeln('$ep: ${why.keys.join(', ')} stale');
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
      final ep = '${s.season}/${s.name}';
      final staging = mcsmPath('work/game/${s.season}');
      final made = '$staging/slices/${s.name}';
      final live = convertedSlice(s.name, season: s.season);
      if (Directory(made).existsSync()) {
        Directory(made).deleteSync(recursive: true);
      }
      out.writeln('progress: ${i + 1}/${todo.length} $ep slicing');
      if (await runSlicer([
            'slice',
            '$installs/${s.season}',
            ...s.args,
            '--out=$staging',
          ]) !=
          0) {
        out.writeln('$ep: the slice failed; the live tree is as it was');
        return 1;
      }
      out.writeln('progress: ${i + 1}/${todo.length} $ep cooking');
      if (await runSlicer(['cook', made, '--programs']) != 0) {
        out.writeln('$ep: the cook failed; the live tree is as it was');
        return 1;
      }
      // The cook's pulled scene data of an S1 slice stays out of the tree
      // until its arrays shrink (the S1 cook spec, "Open").
      final pulled = Directory('$made/cooked/pulled');
      if (pulled.existsSync()) {
        for (final d in pulled.listSync().whereType<Directory>()) {
          if (!d.path.endsWith('/shaders')) d.deleteSync(recursive: true);
        }
      }
      // A remake replaces the live slice on its own only where it adds: every
      // file the live slice has comes out the same, but the listings of
      // what was made. Anything else waits for a look (S2's slices differ
      // from today's slicer throughout).
      if (File(store.mapPath(ep)).existsSync() &&
          !(argResults!['accept-changes'] as bool)) {
        final changed = await _changedFiles(store, ep, made);
        if (changed.isNotEmpty) {
          changed.take(10).forEach((p) => out.writeln('$ep: changes $p'));
          out.writeln(
            '$ep: ${changed.length} live files change; left as it was '
            '(--accept-changes takes it)',
          );
          Directory(made).deleteSync(recursive: true);
          left++;
          continue;
        }
      }
      _record(live, made, commit);
      out.writeln('progress: ${i + 1}/${todo.length} $ep taking in');
      await store.add(made, ep);
      store.stamp(ep, commit);
      final problems = await store.replace(ep, live);
      if (problems.isNotEmpty) {
        problems.take(10).forEach(out.writeln);
        out.writeln('$ep: not put in place');
        return 1;
      }
      Directory(made).deleteSync(recursive: true);
      out.writeln('$ep: made at $commit');
      taken++;
    }
    out.writeln(
      'game: $taken made${left == 0 ? '' : ', $left left as they were'}',
    );
    return left == 0 ? 0 : 1;
  }

  /// The listings a remake writes anew whatever it holds.
  static const _listings = {
    'RESLICE_COMMAND.txt',
    'manifest.json',
    'symbols.json',
    'audit.json',
  };

  /// The files of [ep]'s live map that [made] lacks or holds with other
  /// bytes, its listings aside.
  static Future<List<String>> _changedFiles(
    Store store,
    String ep,
    String made,
  ) async {
    final live = [
      for (final e in store.readMap(ep))
        if (e.hash != Store.folder && !_listings.contains(e.path)) e,
    ];
    final present = [
      for (final e in live)
        if (File('$made/${e.path}').existsSync()) e,
    ];
    final hashes = await Store.hashFiles([
      for (final e in present) '$made/${e.path}',
    ]);
    final same = <String>{
      for (var i = 0; i < present.length; i++)
        if (hashes[i] == present[i].hash) present[i].path,
    };
    return [
      for (final e in live)
        if (!same.contains(e.path)) e.path,
    ];
  }

  /// The live slice's reslice record carried into [made], with a line for
  /// this remake.
  static void _record(String live, String made, String commit) {
    final old = File('$live/RESLICE_COMMAND.txt');
    final f = File('$made/RESLICE_COMMAND.txt');
    final text = old.existsSync() ? old.readAsStringSync() : '';
    f.writeAsStringSync(
      '$text${text.isEmpty || text.endsWith('\n') ? '' : '\n'}'
      '# ${DateTime.now().toUtc().toIso8601String().substring(0, 10)} '
      '(main $commit): made whole by mcsm game (slice, cook --programs, '
      'store take)\n',
    );
  }
}
