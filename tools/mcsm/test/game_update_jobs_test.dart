@TestOn('!windows')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:prismarine_archive/prismarine_archive.dart' show Archive;
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// `mcsm game update --migrations-only` with several runs at once over a
/// packed S1 folder of format 2 in the layout before layers. `ep101` and
/// `ep102` hold the male Jesse's files beside their `_female` overlays.
void main() {
  late Directory tmp;
  late String installs;

  /// Writes the folder into [game].
  void folder(String game) {
    void write(String rel, String text) => (File(
      '$game/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    write('s1/metadata.yml', metadataText('s1.', format: 2));
    write('s1/textures/season.png', 'season');
    write('s1/textures/season.ktx2', 'season ktx2');
    packOverlay('$game/s1');
    for (final (name, look) in [
      ('ep101', 'male'),
      ('ep101_female', 'female'),
      ('ep102', 'male'),
      ('ep102_female', 'female'),
      ('adv_forestTreehouse', 'male'),
    ]) {
      write(
        '$name/metadata.yml',
        metadataText(
          '$name: an episode of s1.',
          dependencies: const ['s1'],
          provenance: const [(at: 'abc12345', step: 'made')],
          format: 2,
        ),
      );
      write('$name/manifest.json', '{"slice": "$name", "season": "s1"}');
      write('$name/assets.json', '[]');
      for (final k in ['agents', 'symbols', 'branches']) {
        write('$name/cooked/$k.json', '{}');
      }
      write('$name/cooked/schedule.json', '{"files": [], "scenes": {}}');
      // The rewrite to format 4 drops each PNG beside its KTX2 file and
      // packs the archive again.
      write('$name/textures/shared.png', 'both');
      write('$name/textures/shared.ktx2', 'both ktx2');
      write('$name/textures/differs.png', look);
      write('$name/textures/differs.ktx2', '$look ktx2');
      packOverlay('$game/$name');
    }
    SliceOverlays.forgetAll();
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_update_jobs');
    installs = '${tmp.path}/installs';
    Directory('$installs/s1/Archives').createSync(recursive: true);
    File('$installs/s1/GameApp.exe').writeAsBytesSync(const [0x4D, 0x5A]);
    File(
      '$installs/s1/Archives/MCSM_pc_Boot_data.ttarch2',
    ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    GameUpdateCommand.runs = '${tmp.path}/runs';
    // A release, with no checkout.
    final rel = '${tmp.path}/release';
    File('$rel/data/${McsmRelease.infoFile}')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "0.4.0", "commit": "0badf00d"}');
    final saved = GameUpdateCommand.release;
    GameUpdateCommand.release = McsmRelease.find(executable: '$rel/player');
    addTearDown(() => GameUpdateCommand.release = saved);
  });
  tearDown(() {
    GameUpdateCommand.runs = null;
    GameUpdateCommand.command = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  Future<(int, String)> update(String game, List<String> args) async {
    final out = StringBuffer();
    final code =
        await (CommandRunner<int>(
          'mcsm',
          '',
        )..addCommand(GameCommand(out, _cookOnly))).run([
          'game',
          'update',
          '--out=$game',
          '--installs=$installs',
          '--migrations-only',
          ...args,
        ]);
    SliceOverlays.forgetAll();
    return (code!, '$out');
  }

  test('no two runs take the same overlay', () async {
    final game = slashed('${tmp.path}/game');
    folder(game);
    // The stand-in notes each run's arguments and fails, as a run that
    // stopped does.
    final log = '${tmp.path}/runs.log';
    final script = File('${tmp.path}/tool.sh')
      ..writeAsStringSync('echo "\$*" >> $log\nexit 1\n');
    GameUpdateCommand.command = ['sh', script.path];
    await update(game, ['--jobs=4']);
    // The overlays that a run of `--slice` takes, as the tool expands them.
    final declared = GameSlices(gameDeclarations());
    final takenBy = <String, List<String>>{};
    final asked = <String>[];
    for (final line in File(log).readAsLinesSync()) {
      final names = RegExp(r'--slice=(\S+)').firstMatch(line)![1]!.split(',');
      asked.addAll(names);
      final taken = {
        for (final n in names) ...[
          declared.overlayNamed(n),
          ?declared.baseOfLayer(declared.overlayNamed(n)),
        ],
      };
      for (final o in taken) {
        (takenBy[o] ??= []).add(line);
      }
    }
    expect(asked.toSet(), {
      'ep101',
      'ep101_female',
      'ep102',
      'ep102_female',
      'adv_forestTreehouse',
    });
    expect({
      for (final MapEntry(:key, :value) in takenBy.entries)
        if (value.length > 1) key: value,
    }, isEmpty);
  });

  test('runs at once leave the folder that one run leaves', () async {
    final one = slashed('${tmp.path}/one'), four = slashed('${tmp.path}/four');
    folder(one);
    folder(four);
    // Each run of the tool notes its arguments and waits for this test,
    // which runs them in this process one at a time.
    final runs = Directory('${tmp.path}/runs-at-once')..createSync();
    final script = File('${tmp.path}/tool.sh')
      ..writeAsStringSync(
        'd=${runs.path}; echo "\$*" > \$d/\$\$.args\n'
        'i=0; while [ ! -f \$d/\$\$.exit ] && [ \$i -lt 1200 ]; do '
        'sleep 0.05; i=\$((i+1)); done\n'
        'exit \$(cat \$d/\$\$.exit 2>/dev/null || echo 2)\n',
      );
    GameUpdateCommand.command = ['sh', script.path];
    final taken = <String>{};
    var busy = false;
    final children = StringBuffer();
    final poll = Timer.periodic(const Duration(milliseconds: 20), (_) async {
      if (busy) return;
      busy = true;
      for (final f in runs.listSync().whereType<File>()) {
        if (!f.path.endsWith('.args') || !taken.add(f.path)) continue;
        final args = f.readAsStringSync().trim().split(' ')
          ..remove('--stop-with-stdin');
        final out = StringBuffer();
        final code = await (CommandRunner<int>(
          'mcsm',
          '',
        )..addCommand(GameCommand(out, _cookOnly))).run(args);
        children.writeln(out);
        File(f.path.replaceFirst('.args', '.exit')).writeAsStringSync('$code');
      }
      busy = false;
    });
    addTearDown(poll.cancel);
    final (a, outA) = await update(one, ['--jobs=1']);
    final (b, outB) = await update(four, ['--jobs=4']);
    expect(a, 0, reason: outA);
    expect(b, 0, reason: '$outB\n$children');
    expect(taken, hasLength(3));
    expect(outB, contains('ep101: split into its base and ep101_male'));
    final x = _files(one), y = _files(four);
    expect(y.keys.toSet(), x.keys.toSet());
    final differ = [
      for (final MapEntry(:key, :value) in x.entries)
        if (value != y[key]) key,
    ];
    expect(
      differ,
      isEmpty,
      reason: [for (final k in differ) '$k\n${x[k]}\n${y[k]}'].join('\n'),
    );
  });
}

/// Each file of [game] by its path, with its text, or for an archive each
/// entry's name, size, CRC-32 and method in entry order. An entry's time is
/// the time of its writing and differs from run to run, as does the day in
/// a text.
Map<String, String> _files(String game) => {
  for (final f in Directory(game).listSync(recursive: true))
    if (f is File)
      f.path.substring(game.length): f.path.endsWith('.zip')
          ? _entries(f.path)
          // A step of a provenance holds the day of its run.
          : String.fromCharCodes(
              f.readAsBytesSync(),
            ).replaceAll(RegExp(r'\d{4}-\d\d-\d\d: '), '<day>: '),
};

String _entries(String zip) {
  final a = Archive.open(zip);
  try {
    return [
      for (final (i, n) in a.names().indexed)
        if (a.entry(i) case final e) '$n ${e.size} ${e.crc} ${e.method}',
    ].join('\n');
  } finally {
    a.close();
  }
}

/// The slicer of the test: a cook of an S1 overlay's scenes writes nothing
/// new and succeeds, any other run fails.
Future<int> _cookOnly(List<String> args) async => args.first == 'cook' ? 0 : 1;
