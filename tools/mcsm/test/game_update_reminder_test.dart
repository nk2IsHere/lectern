import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_season_balance.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// `mcsm game update` over a synthetic game folder of S1 and a checkout
/// whose slicer changed after the episodes' last step: a reminder, not a
/// remake.
final _declared = GameSlices(gameDeclarations());

void main() {
  late Directory tmp;
  late String repo, game, installs;
  final commits = <String>[];

  Future<String> git(List<String> args) async {
    final r = await Process.run('git', [
      '-C',
      repo,
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      ...args,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return '${r.stdout}'.trim();
  }

  Future<void> commit(String rel, String text) async {
    (File(
      '$repo/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    await git(['add', rel]);
    await git(['commit', '-q', '-m', rel]);
    commits.add(await git(['rev-parse', '--short=8', 'HEAD']));
  }

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('game_update_reminder');
    // The update deletes what it does not take of the staging, which must
    // not be the data folder's.
    GameUpdateCommand.staging = '${tmp.path}/staging';
    addTearDown(() => GameUpdateCommand.staging = null);
    repo = '${tmp.path}/repo';
    game = '${tmp.path}/game';
    installs = '${tmp.path}/installs';
    Directory(repo).createSync();
    // An install that holds S1: its exe beside an archive of its name.
    Directory('$installs/s1/Archives').createSync(recursive: true);
    File('$installs/s1/GameApp.exe').writeAsBytesSync(const [0x4D, 0x5A]);
    File(
      '$installs/s1/Archives/MCSM_pc_Boot_data.ttarch2',
    ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    await git(['init', '-q']);
    commits.clear();
    await commit('tools/mcsm/lib/src/slice/a.dart', '1');
    await commit('README.md', 'a change outside the slicer');
    await commit('tools/mcsm/lib/src/slice/a.dart', '2');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Every S1 slice of the game folder and each episode's female overlay,
  /// made at [at], with its cooked records newer than its files.
  void folder(String at, {Set<String> skip = const {}}) {
    void write(String rel, String text, DateTime time) =>
        (File('$game/$rel')..parent.createSync(recursive: true))
          ..writeAsStringSync(text)
          ..setLastModifiedSync(time);
    final made = DateTime(2026), cooked = DateTime(2026, 2);
    // The season holds no file. Its content id is the empty text's.
    const empty = 'e3b0c44298fc1c14';
    write(
      's1/metadata.yml',
      '# s1.\nformat: $gameFormat\ncontents: "$empty"\n',
      made,
    );
    for (final s in [
      ..._declared.slices,
      ..._declared.options,
    ].where((s) => s.season == 's1')) {
      if (skip.contains(s.name)) continue;
      write(
        '${s.name}/metadata.yml',
        metadataText(
          '${s.name}: an episode of s1.',
          dependencies: const ['s1'],
          provenance: [(at: at, step: 'made')],
          format: gameFormat,
          base: const {'s1': empty},
        ),
        made,
      );
      write('${s.name}/manifest.json', '{}', made);
      for (final k in cookedNames) {
        write('${s.name}/cooked/$k.json', '{}', cooked);
      }
    }
  }

  Future<(int, String)> update(
    List<String> args, {
    bool checkout = true,
    bool sliceFails = false,
  }) async {
    final out = StringBuffer();
    final sliced = <List<String>>[];
    final code =
        await (CommandRunner<int>('mcsm', '')..addCommand(
              GameCommand(out, (a) async {
                sliced.add(a);
                return 1;
              }),
            ))
            .run([
              'game',
              'update',
              '--out=$game',
              if (checkout) '--repo=$repo',
              ...args,
              if (!args.any((a) => a.startsWith('--installs')))
                '--installs=$installs',
            ]);
    if (!sliceFails) expect(sliced, isEmpty);
    return (code!, '$out');
  }

  test(
    'a folder current at the last slicer commit has nothing to do',
    () async {
      folder(commits.last);
      final (code, out) = await update(['--check']);
      expect(out, contains('game: current'));
      expect(out, isNot(contains('slicer changed')));
      expect(code, 0);
    },
  );

  test(
    'a slicer commit since the last step is a reminder, not a remake',
    () async {
      folder(commits.first);
      final (code, out) = await update(['--check']);
      expect(
        out,
        contains(
          'ep101_male: the slicer changed since its last step (${commits.last} ',
        ),
      );
      expect(out, contains('register a migration if its output changed'));
      expect(out, contains('game: current'));
      expect(code, 0);
      // The update itself makes nothing.
      final (again, text) = await update(const []);
      expect((again, text.contains('game: current')), (0, true));
    },
  );

  test('a missing episode of a made season is made', () async {
    folder(commits.last, skip: {'ep102_male'});
    final (code, out) = await update(['--check']);
    expect(out, contains('ep102_male: missing, to be made from the installs'));
    expect(out, contains('game: 1 to do'));
    expect(code, 1);
  });

  test('an episode stopped before its put in place is made again', () async {
    folder(commits.last, skip: {'ep102_male'});
    // The making wrote its metadata.yml and stopped.
    File('$game/ep102_male/metadata.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '# ep102_male: an episode of s1.\ndependencies: [s1]\n',
      );
    final (code, out) = await update(['--check']);
    expect(out, contains('ep102_male: missing, to be made from the installs'));
    expect(code, 1);
  });

  test('--slice takes several episodes', () async {
    folder(commits.last, skip: {'ep101_male', 'ep102_male', 'ep103_male'});
    final (code, out) = await update([
      '--check',
      '--slice=ep101_male,ep102_male',
    ]);
    expect(out, contains('ep101_male: missing'));
    expect(out, contains('ep102_male: missing'));
    expect(out, isNot(contains('ep103_male: missing')));
    expect(code, 1);
  });

  test('--migrations-only makes no missing episode', () async {
    folder(commits.last, skip: {'ep102_male'});
    final (code, out) = await update(['--check', '--migrations-only']);
    expect(out, isNot(contains('ep102_male: missing')));
    expect((code, out.contains('game: current')), (0, true));
  });

  test(
    'a missing female overlay is made, unless --options leaves it out',
    () async {
      folder(commits.last, skip: {'ep103_female'});
      final (code, out) = await update(['--check']);
      expect(
        out,
        contains('ep103_female: missing, to be made from the installs'),
      );
      expect(out, contains('game: 1 to do'));
      expect(code, 1);
      final (off, text) = await update(['--check', '--options=']);
      expect((off, text.contains('game: current')), (0, true));
    },
  );

  test("a female overlay's slicer commits are a reminder too", () async {
    folder(commits.first);
    final (code, out) = await update(['--check']);
    expect(out, contains('ep101_female: the slicer changed since its last'));
    expect(code, 0);
  });

  test('a release has no history: no reminder of slicer commits', () async {
    final rel = '${tmp.path}/release';
    File('$rel/data/${McsmRelease.infoFile}')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "0.1.0", "commit": "0badf00d"}');
    final saved = GameUpdateCommand.release;
    GameUpdateCommand.release = McsmRelease.find(executable: '$rel/player');
    addTearDown(() => GameUpdateCommand.release = saved);
    folder(commits.first);
    final (code, out) = await update(['--check'], checkout: false);
    expect(out, isNot(contains('slicer changed')));
    expect(out, contains('game: current'));
    expect(code, 0);
    Directory('$game/ep102_male').deleteSync(recursive: true);
    final (missing, text) = await update(['--check'], checkout: false);
    expect(text, contains('ep102_male: missing, to be made from the installs'));
    expect(missing, 1);
  });

  test('a new folder points to the mods before its first season', () async {
    await commit('mods/ui/metadata.yml', '# ui: a mod.\ndependencies: [s1]\n');
    final saved = GameUpdateCommand.staging;
    GameUpdateCommand.staging = '${tmp.path}/staging';
    addTearDown(() => GameUpdateCommand.staging = saved);
    final pointed = <bool>[];
    final out = StringBuffer();
    await (CommandRunner<int>('mcsm', '')..addCommand(
          GameCommand(out, (a) async {
            pointed.add(File('$game/ui.yml').existsSync());
            // The slice fails, as a conversion stopped in its first season.
            return 1;
          }),
        ))
        .run([
          'game',
          'update',
          '--out=$game',
          '--repo=$repo',
          '--installs=$installs',
          '--season=s1',
          '--slice=ep101_male',
          '--options=',
          '--jobs=1',
        ]);
    expect(pointed, [true], reason: '$out');
    expect(File('$game/ui.yml').readAsStringSync(), contains('path: mods/ui'));
  });

  test('a run of a new season makes the season alone', () async {
    final saved = GameUpdateCommand.staging;
    GameUpdateCommand.staging = '${tmp.path}/staging';
    addTearDown(() => GameUpdateCommand.staging = saved);
    final sliced = <String>[];
    final out = StringBuffer();
    final code =
        await (CommandRunner<int>('mcsm', '')..addCommand(
              GameCommand(out, (a) async {
                if (a.first == 'slice') sliced.add(a[2]);
                // The first episode fails, as a stopped run does: the
                // update would make the season's other episodes next.
                return 1;
              }),
            ))
            .run([
              'game',
              'update',
              '--out=$game',
              '--repo=$repo',
              '--installs=$installs',
              '--season=s1',
              '--new-season',
              '--jobs=1',
            ]);
    expect(sliced, hasLength(1), reason: '$out');
    expect('$out', contains('game: 1 not made'));
    expect(code, 1);
  });

  test('a season marked by a stopped run is balanced once its episodes are '
      'made, and only by a run of the whole season', () async {
    folder(commits.last);
    markUnbalanced(game, 's1');
    final (code, out) = await update(['--check']);
    expect(out, contains('s1: to be balanced'));
    expect(out, contains('game: 1 to do'));
    expect(code, 1);
    // A run of some slices or of the migrations leaves it.
    for (final args in [
      ['--check', '--slice=ep101_male'],
      ['--check', '--migrations-only'],
      ['--check', '--no-balance'],
    ]) {
      final (c, text) = await update(args);
      expect((c, text.contains('to be balanced')), (0, false), reason: '$args');
    }
    // With several runs the balance has a run of the tool of its own.
    GameUpdateCommand.command = [
      Platform.resolvedExecutable,
      'run',
      'bin/mcsm.dart',
    ];
    addTearDown(() => GameUpdateCommand.command = null);
    final (made, text) = await update(const ['--jobs=2']);
    expect(text, contains('progress: 0/1 s1 balancing reading'));
    expect(text, contains('s1: 0 units to the season'));
    expect(text, contains('s1: balanced\n'));
    expect(text, contains('game: up to date'));
    expect(made, 0);
    expect(isUnbalanced(game, 's1'), isFalse);
    expect(
      provenanceOf(overlayMetadata('$game/s1')).last.step,
      contains('balanced after its episodes were made'),
    );
  });

  test('a marked season with a missing episode waits for it', () async {
    folder(commits.last, skip: {'ep104_female'});
    markUnbalanced(game, 's1');
    // The slicer fails as a stop would. The season keeps its mark.
    final (code, out) = await update(['--jobs=1'], sliceFails: true);
    expect(out, contains('ep104_female: the slice or its cook failed'));
    expect(out, isNot(contains('s1: balanced')));
    expect(code, 1);
    expect(isUnbalanced(game, 's1'), isTrue);
  });
}
