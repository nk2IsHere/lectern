import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_balance.dart';
import '../game/game_folder.dart';
import '../game/game_metadata.dart';
import '../game/game_migrate_work.dart' show femaleSlices;
import '../game/game_read_check.dart';
import '../game/game_remake.dart';
import '../game/game_update.dart';
import '../game/install_lookup.dart';
import 'game_import_command.dart';
import 'game_migrations_command.dart';
import 'game_mods_command.dart';
import 'game_pack_command.dart';
import 'game_update_command.dart';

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

/// `mcsm game <command>` (build, check, remake, copy, take, tidy, balance,
/// update, mods, pack, unpack, mark, migrations, import): the one game folder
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
    addSubcommand(_Balance(out));
    addSubcommand(GameUpdateCommand(out, runSlicer));
    addSubcommand(GameModsCommand(out));
    addSubcommand(GamePackCommand(out));
    addSubcommand(GameUnpackCommand(out));
    addSubcommand(GameMarkCommand(out));
    addSubcommand(GameMigrationsCommand(out));
    addSubcommand(GameImportCommand(out));
  }
  @override
  final name = 'game';
  @override
  final description =
      'The one game folder: build it from slices, check it, remake stale '
      'episodes, copy one out and take it back, pack and unpack overlays.';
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
      ..addOption('out', help: 'The game folder (default: converted/game).')
      ..addFlag(
        'files',
        help:
            'Read every file of every overlay whole, which checks each '
            "archive entry's CRC, in place of the comparison with the live "
            'slices.',
      );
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
    if (argResults!['files'] as bool) {
      final damaged = readEveryFile(game, out);
      damaged.forEach(out.writeln);
      return damaged.isEmpty ? 0 : 1;
    }
    final only = argResults!['slice'] as String?;
    var bad = 0;
    for (final s in _liveSlices(
      argResults!['season'] as String?,
      female: true,
    )) {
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
/// each (`converted/<season>/slices/<name>`), with an entry in [gameSlices]
/// or the female Jesse's slice of one (`ep101_female`): what `build` makes
/// the game folder from and `check` compares it with.
List<GameSource> _liveSlices(String? season, {bool female = false}) => [
  for (final s in gameSlices)
    if (season == null || s.season == season)
      for (final name in [s.name, if (female) '${s.name}_female'])
        if (Directory('${convertedSlicesDir(s.season)}/$name').existsSync())
          (
            season: s.season,
            name: name,
            dir: '${convertedSlicesDir(s.season)}/$name',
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
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            'The form of a remade episode: archive packs it, folder writes '
            'files. By default it keeps its form.',
      )
      ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
      ..addOption('s1', help: "Season One's install folder.")
      ..addOption('s2', help: "Season Two's install folder.")
      ..addOption(
        'installs',
        help:
            r'A folder with the installs as s1/ and s2/, in place of '
            r'$MCSM_INSTALLS.',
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
    final Map<String, String> installs;
    try {
      installs = await seasonInstalls(argResults!, repo, out);
    } on InstallError catch (e) {
      out.writeln('game: $e');
      return 1;
    }
    final season = argResults!['season'] as String?;
    final only = argResults!['slice'] as String?;
    final todo = <GameSlice>[];
    final female = femaleSlices(gameSlices);
    for (final s in [...gameSlices, ...female]) {
      if (season != null && s.season != season) continue;
      if (only != null && s.name != only) continue;
      if (!installs.containsKey(s.season)) continue;
      // A missing female overlay is made by `mcsm game update`.
      if (s.name.endsWith('_female') &&
          !Directory('${gameDir()}/${s.name}').existsSync()) {
        continue;
      }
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
      final ok = await remakeEpisode(
        s,
        game: gameDir(),
        installs: installs,
        commit: commit,
        acceptChanges: argResults!['accept-changes'] as bool,
        runSlicer: runSlicer,
        out: out,
        progress: (w) => out.writeln('progress: ${i + 1}/${todo.length} $w'),
        intoArchive: switch (argResults!['into']) {
          null => null,
          final v => v == 'archive',
        },
      );
      ok ? taken++ : left++;
    }
    out.writeln(
      'game: $taken made${left == 0 ? '' : ', $left left as they were'}',
    );
    return left == 0 ? 0 : 1;
  }
}

/// `copy <episode> <dir> [--only=<folder>,…]`: an episode's whole view put
/// into a new folder, a slice of its own for a refresh tool to write into
/// (APFS clones on macOS: no space until a file changes; copies elsewhere).
/// `--only` copies those folders of the view alone, for a `take` with the
/// same `--only`.
class _Copy extends Command<int> {
  _Copy(this.out) {
    argParser
      ..addMultiOption(
        'only',
        help: 'Copy only these folders, such as textures or json/prop.',
      )
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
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
    final episode = '${(argResults!['out'] as String?) ?? gameDir()}/$name';
    if (overlayMetadata(episode) == null) {
      out.writeln('$episode: no episode there');
      return 1;
    }
    copyEpisode(episode, dir, only: _folders(argResults!['only']));
    out.writeln('$name: copied to $dir');
    return 0;
  }
}

/// `take <dir> --episode=… --step=… [--at=<commit>] [--only=<folder>,…]`: a
/// slice made or refreshed outside the folder put in the episode's place
/// over what it sits on, as a remake is; `--step` says what was done and
/// `--at` names the commit of the code that did it, added to the episode's
/// `provenance:`. With `--only`, the folder holds those folders of the
/// episode alone (`copy --only`), which replace the episode's there.
class _Take extends Command<int> {
  _Take(this.out) {
    argParser
      ..addOption('episode', mandatory: true)
      ..addOption('step', mandatory: true, help: 'What was done to it.')
      ..addOption('at', help: 'The commit of the code that did it.')
      ..addMultiOption(
        'only',
        help: 'The folder holds only these folders of the episode.',
      )
      ..addOption('out', help: 'The game folder (default: converted/game).')
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            'The form of the episode: archive packs it with the entries of a '
            'packed slice copied raw, folder writes files. By default it '
            'keeps its form.',
      );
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
    final episode = '${(argResults!['out'] as String?) ?? gameDir()}/$name';
    final meta = overlayMetadata(episode);
    if (meta == null) {
      out.writeln('$episode: no episode there');
      return 1;
    }
    final at = argResults!['at'] as String?;
    await mergeEpisode(
      episode,
      dir,
      (
        at: at,
        step:
            '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
            '${argResults!['step']}',
      ),
      intoArchive: switch (argResults!['into']) {
        null => null,
        final v => v == 'archive',
      },
      only: _folders(argResults!['only']),
    );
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
        in listSlashed(game).whereType<Directory>().toList()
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

class _Balance extends Command<int> {
  _Balance(this.out) {
    argParser
      ..addMultiOption('season', help: 'The seasons (default: every one).')
      ..addFlag('dry-run', help: 'Say what would move, write nothing.');
  }
  final StringSink out;
  @override
  final name = 'balance';
  @override
  final description =
      "Put each unit's most held version in its season, each episode's own "
      'copy only where it differs (after remakes; what each episode reads '
      'stays the same).';

  @override
  Future<int> run() async {
    final game = gameDir();
    final seasons = argResults!['season'] as List<String>;
    for (final s in seasons.isEmpty ? gameSeasons(game) : seasons) {
      final b = await balanceSeason(
        game,
        s,
        dryRun: argResults!['dry-run'] as bool,
        log: out.writeln,
      );
      out.writeln(
        '$s: ${b.moved} units to the season; episodes ${b.removed} copies '
        'fewer (${(b.removedBytes / 1e9).toStringAsFixed(2)} GB), '
        '${b.added} more (${(b.addedBytes / 1e9).toStringAsFixed(2)} GB)',
      );
    }
    return 0;
  }
}

/// The folders of an `--only` option, without a trailing slash.
List<String> _folders(Object? only) => [
  for (final f in only as List<String>)
    f.endsWith('/') ? f.substring(0, f.length - 1) : f,
];

/// Each season's install for a `game` command by [findSeasonInstalls], its
/// options `--s1`, `--s2` and `--installs` first and the setup's
/// `settings.json` of the data folder, with a line in [out] of the place
/// each came from. Without a checkout [repo] (a release) the installs
/// beside a checkout are not looked for.
Future<Map<String, String>> seasonInstalls(
  ArgResults args,
  String? repo,
  StringSink out,
) async {
  final env = {
    ...Platform.environment,
    if (args['installs'] case final String i) 'MCSM_INSTALLS': i,
  };
  final found = await findSeasonInstalls(
    const ['s1', 's2'],
    flags: {'s1': args['s1'] as String?, 's2': args['s2'] as String?},
    env: env,
    settings: mcsmPath('settings.json'),
    repo: repo,
  );
  for (final MapEntry(:key, :value) in found.entries) {
    out.writeln('$key: the install in ${value.dir} (from ${value.by})');
  }
  return {for (final MapEntry(:key, :value) in found.entries) key: value.dir};
}
