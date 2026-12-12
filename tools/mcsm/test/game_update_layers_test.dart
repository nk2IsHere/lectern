import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/game/game_base.dart';
import 'package:mcsm_tool/src/game/game_layers.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// `mcsm game update` over a packed game folder of S1 with Ep101 in the
/// layout before layers, `ep101` the male Jesse's overlay beside
/// `ep101_female`, from a release with no checkout.
void main() {
  late Directory tmp;
  late String game, installs;

  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  void episode(String name, Map<String, String> files) {
    write(
      '$name/metadata.yml',
      metadataText(
        '$name: an episode of s1.',
        dependencies: const ['s1'],
        provenance: const [(at: 'abc12345', step: 'made')],
        format: 5,
      ),
    );
    write('$name/manifest.json', '{"slice": "$name", "season": "s1"}');
    write('$name/assets.json', '[]');
    for (final k in ['agents', 'symbols', 'branches', 'schedule']) {
      write('$name/cooked/$k.json', '{}');
    }
    for (final MapEntry(:key, :value) in files.entries) {
      write('$name/$key', value);
    }
    packOverlay('$game/$name');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_update_layers');
    game = slashed('${tmp.path}/game');
    installs = '${tmp.path}/installs';
    Directory('$installs/s1/Archives').createSync(recursive: true);
    File('$installs/s1/GameApp.exe').writeAsBytesSync(const [0x4D, 0x5A]);
    File(
      '$installs/s1/Archives/MCSM_pc_Boot_data.ttarch2',
    ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    write('s1/metadata.yml', metadataText('s1.', format: 5));
    write('s1/textures/season.png', 'season');
    packOverlay('$game/s1');
    episode('ep101', {
      'textures/shared.png': 'both',
      'textures/differs.png': 'male',
    });
    episode('ep101_female', {
      'textures/shared.png': 'both',
      'textures/differs.png': 'female',
      'textures/female.png': 'female only',
    });
    SliceOverlays.forgetAll();
    writeBaseRecord('$game/ep101');
    writeBaseRecord('$game/ep101_female');
    final rel = '${tmp.path}/release';
    File('$rel/data/${McsmRelease.infoFile}')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "0.4.0", "commit": "0badf00d"}');
    final saved = GameUpdateCommand.release;
    GameUpdateCommand.release = McsmRelease.find(executable: '$rel/player');
    addTearDown(() => GameUpdateCommand.release = saved);
    GameUpdateCommand.runs = '${tmp.path}/runs';
    addTearDown(() => GameUpdateCommand.runs = null);
  });
  tearDown(() {
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  /// Writes [format] as the `format:` of the overlay [dir].
  void rewriteFormat(String dir, int format) {
    final f = File('$dir/metadata.yml');
    f.writeAsStringSync(
      f.readAsStringSync().replaceFirst(
        RegExp(r'^format: \d+$', multiLine: true),
        'format: $format',
      ),
    );
    SliceOverlays.forgetAll();
  }

  Future<(int, String)> update(List<String> args, {String? from}) async {
    final out = StringBuffer();
    final code =
        await (CommandRunner<int>(
          'mcsm',
          '',
        )..addCommand(GameCommand(out, _cookOnly))).run([
          'game',
          'update',
          '--out=$game',
          '--installs=${from ?? installs}',
          '--season=s1',
          '--slice=ep101',
          '--jobs=1',
          ...args,
        ]);
    SliceOverlays.forgetAll();
    return (code!, '$out');
  }

  test('the migration splits an episode of the layout before layers and '
      'each option reads the same files', () async {
    final male = viewSums('$game/ep101');
    final female = viewSums('$game/ep101_female');
    final (check, plan) = await update(['--check']);
    expect(plan, contains('ep101: format 5 to 7, recook (scenes, schedule)'));
    expect(plan, contains('ep101: to be split into its base and layers'));
    expect(plan, isNot(contains('ep101_male: missing')));
    expect(check, 1);
    final route = File('${tmp.path}/runs/a/route.jsonl')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"mcsmRoute":1,"slice":"$game/ep101"}\n{"dt":0.1}\n',
      );
    final save = File('${tmp.path}/runs/a/saves/1/save.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"t": 1.0, "slice": "ep101_female"}');
    final (code, out) = await update(['--migrations-only']);
    expect(out, contains('ep101: split into its base and ep101_male, '));
    expect(out, contains("runs: 1 records name the episodes' layers"));
    expect(
      route.readAsStringSync(),
      '{"mcsmRoute":1,"slice":"$game/ep101_male"}\n{"dt":0.1}\n',
    );
    expect(save.readAsStringSync(), contains('ep101_female'));
    expect(code, 0, reason: out);
    expect(SliceOverlays.isBase('$game/ep101'), isTrue);
    expect(SliceOverlays.playable('$game/ep101'), isFalse);
    expect(_besidesSchedule(male, viewSums('$game/ep101_male')), isEmpty);
    expect(_besidesSchedule(female, viewSums('$game/ep101_female')), isEmpty);
    final (again, text) = await update(['--check']);
    expect(text, contains('game: current'));
    expect(again, 0);
  });

  test('without an install the migration still splits, and a step that '
      'slices again names the install to choose', () async {
    final none = Directory('${tmp.path}/none')..createSync();
    final male = viewSums('$game/ep101');
    final (check, plan) = await update(['--check'], from: none.path);
    expect(plan, contains('ep101: format 5 to 7, recook (scenes, schedule)'));
    expect(plan, isNot(contains('game: current')));
    expect(check, 1);
    final (code, out) = await update(['--migrations-only'], from: none.path);
    expect(out, contains('ep101: split into its base and ep101_male, '));
    expect(code, 0, reason: out);
    expect(_besidesSchedule(male, viewSums('$game/ep101_male')), isEmpty);
    // A remake needs the install.
    rewriteFormat('$game/ep101_male', 1);
    final (again, text) = await update(['--check'], from: none.path);
    expect(
      text,
      contains(
        'ep101_male: format 1 to 7 slices it again, and the install of '
        'Season One is not found. Choose it in Settings, Game, Installed '
        'Games, or pass --s1=<folder>',
      ),
    );
    expect(text, isNot(contains('game: current')));
    expect(again, 1);
    final (made, after) = await update(const [], from: none.path);
    expect(after, contains('game: 1 not made'));
    expect(made, 1);
  });

  test('a missing option folds the episode, and the run splits it again '
      'whatever its making did', () async {
    await update(['--migrations-only']);
    final male = viewSums('$game/ep101_male');
    Directory('$game/ep101_female').deleteSync(recursive: true);
    final (code, out) = await update(const []);
    expect(out, contains('ep101_female: missing, to be made'));
    expect(out, contains('ep101: folded into ep101_male'));
    expect(out, contains('ep101_female: the slice or its cook failed'));
    expect(out, contains('ep101: split into its base and ep101_male'));
    expect(code, 1);
    expect(optionsOf(overlayMetadata('$game/ep101')!), ['male']);
    expect(_besidesSchedule(male, viewSums('$game/ep101_male')), isEmpty);
  });

  test('a removed option loses its layer alone', () async {
    await update(['--migrations-only']);
    final male = viewSums('$game/ep101_male');
    final (check, plan) = await update(['--check', '--remove-options=female']);
    expect(plan, contains('ep101_female: to be removed'));
    expect(check, 1);
    final (code, out) = await update(['--remove-options=female', '--options=']);
    expect(out, contains('ep101_female: removed'));
    expect(code, 0);
    expect(Directory('$game/ep101_female').existsSync(), isFalse);
    expect(SliceOverlays.isBase('$game/ep101'), isTrue);
    expect(_besidesSchedule(male, viewSums('$game/ep101_male')), isEmpty);
    final (again, text) = await update(['--check', '--options=']);
    expect(text, contains('game: current'));
    expect(again, 0);
    expect(
      () => update(['--remove-options=male']),
      throwsA(isA<UsageException>()),
    );
  });
}

/// The slicer of the test: a cook of an S1 overlay's scenes writes nothing
/// new and succeeds, any other run fails.
Future<int> _cookOnly(List<String> args) async => args.first == 'cook' ? 0 : 1;

/// The differences of the views [before] and [after] but the schedule's,
/// which the migration to format 7 cooks again.
List<String> _besidesSchedule(
  Map<String, FileSum> before,
  Map<String, FileSum> after,
) => [
  for (final l in viewDifferences(before, after))
    if (!l.startsWith('cooked/schedule.json:')) l,
];
