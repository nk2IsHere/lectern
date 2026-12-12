import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/cook/cook_into.dart';
import 'package:mcsm_tool/src/game/game_base.dart';
import 'package:mcsm_tool/src/game/game_layers.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// `mcsm game update --migrations-only` over a packed game folder of S1
/// whose Ep101 is split into its base and layers at format 6, with a cook
/// that writes a scene's pool and record as `mcsm cook --force` writes them:
/// loose into the overlay, then folded into its cooked archive.
void main() {
  late Directory tmp;
  late String game, installs;
  late List<List<String>> cooks;
  late bool fixed;

  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  void episode(String name, Map<String, String> files, {String season = 's1'}) {
    write(
      '$name/metadata.yml',
      metadataText(
        '$name: an episode of $season.',
        dependencies: [season],
        provenance: const [(at: 'abc12345', step: 'made')],
        format: 5,
      ),
    );
    write('$name/manifest.json', '{"slice": "$name", "season": "$season"}');
    write('$name/assets.json', '[]');
    for (final k in ['agents', 'symbols', 'branches']) {
      write('$name/cooked/$k.json', '{}');
    }
    write(
      '$name/cooked/schedule.json',
      '{"files": [], "scenes": {}, "dialogs": {}}',
    );
    for (final MapEntry(:key, :value) in files.entries) {
      write('$name/$key', value);
    }
    packOverlay('$game/$name');
  }

  /// Writes [format] as the `format:` of every overlay of the folder.
  void rewriteFormats(int format) {
    for (final d in Directory(game).listSync().whereType<Directory>()) {
      final f = File('${d.path}/metadata.yml');
      if (!f.existsSync()) continue;
      f.writeAsStringSync(
        f.readAsStringSync().replaceFirst(
          RegExp(r'^format: \d+$', multiLine: true),
          'format: $format',
        ),
      );
    }
    SliceOverlays.forgetAll();
  }

  /// The cook of a scene: with the cook's fix ([fixed]) the shared pool
  /// comes out the same for each option and the record names the option.
  /// Without it the files stay as they are.
  Future<int> cook(List<String> args) async {
    cooks.add(args);
    if (args case ['cook', final String dir, ...] when !fixed) return 0;
    if (args case ['cook', final String dir, ...]) {
      final name = baseNameOf(dir);
      Directory('$dir/cooked/adv_fair').createSync(recursive: true);
      File('$dir/cooked/adv_fair/pool_0.glb.gz').writeAsStringSync('read');
      File(
        '$dir/cooked/adv_fair/cooked.json',
      ).writeAsStringSync('{"of": "$name", "cook": 2}');
      foldCook(dir, {});
      return 0;
    }
    return 1;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_update_recook');
    game = slashed('${tmp.path}/game');
    installs = '${tmp.path}/installs';
    cooks = [];
    fixed = false;
    Directory('$installs/s1/Archives').createSync(recursive: true);
    File('$installs/s1/GameApp.exe').writeAsBytesSync(const [0x4D, 0x5A]);
    File(
      '$installs/s1/Archives/MCSM_pc_Boot_data.ttarch2',
    ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    write('s1/metadata.yml', metadataText('s1.', format: 5));
    write('s1/textures/season.png', 'season');
    packOverlay('$game/s1');
    for (final (name, jesse) in [
      ('ep101', 'male'),
      ('ep101_female', 'female'),
    ]) {
      episode(name, {
        'textures/shared.png': 'both',
        'textures/differs.png': jesse,
        'cooked/adv_fair/pool_0.glb.gz': 'whole',
        'cooked/adv_fair/cooked.json': '{"of": "$jesse"}',
        'cooked/adv_fair/textures/array_4x4_133_1.ktx2': 'array',
      });
    }
    SliceOverlays.forgetAll();
    writeBaseRecord('$game/ep101');
    writeBaseRecord('$game/ep101_female');
    final rel = '${tmp.path}/release';
    File('$rel/data/${McsmRelease.infoFile}')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "0.4.6", "commit": "0badf00d"}');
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

  Future<(int, String)> update(
    List<String> args, {
    String season = 's1',
  }) async {
    final out = StringBuffer();
    final code =
        await (CommandRunner<int>(
          'mcsm',
          '',
        )..addCommand(GameCommand(out, cook))).run([
          'game',
          'update',
          '--out=$game',
          '--installs=$installs',
          '--season=$season',
          '--jobs=1',
          ...args,
        ]);
    SliceOverlays.forgetAll();
    return (code!, '$out');
  }

  test('format 7 cooks the scenes of each layer of a split episode again; '
      'only its pools, scene records and schedule change, and the episode is split '
      'again with the shared pool in its base', () async {
    // The folder of format 6: the episode split into its base and layers.
    final (split, text) = await update(['--migrations-only']);
    expect(split, 0, reason: text);
    expect(SliceOverlays.isBase('$game/ep101'), isTrue);
    rewriteFormats(6);
    cooks.clear();
    fixed = true;
    final male = viewSums('$game/ep101_male');
    final female = viewSums('$game/ep101_female');

    final (check, plan) = await update(['--check', '--migrations-only']);
    expect(
      plan,
      contains('ep101_male: format 6 to 7, recook (scenes, schedule)'),
    );
    expect(
      plan,
      contains('ep101_female: format 6 to 7, recook (scenes, schedule)'),
    );
    expect(check, 1);
    final (code, out) = await update(['--migrations-only']);
    expect(code, 0, reason: out);
    expect([
      for (final c in cooks) '${baseNameOf(c[1])} ${c.skip(2).join(' ')}',
    ], unorderedEquals(['ep101_male --force', 'ep101_female --force']));
    expect(out, contains('ep101: folded into '));
    expect(out, contains('ep101: split into its base and ep101_male, '));
    for (final (name, before, jesse) in [
      ('ep101_male', male, 'male'),
      ('ep101_female', female, 'female'),
    ]) {
      final after = viewSums('$game/$name');
      // The schedule is cooked again after the scenes. A stand-in's
      // schedule may come out of the first update's cook already.
      expect(
        [
          for (final l in viewDifferences(before, after))
            if (l.split(':').first case final p
                when p != 'cooked/schedule.json')
              p,
        ],
        unorderedEquals([
          'cooked/adv_fair/pool_0.glb.gz',
          'cooked/adv_fair/cooked.json',
        ]),
      );
      final dir = '$game/$name';
      expect(sliceGameFile(dir, 'cooked/adv_fair/pool_0.glb.gz')!.bytes(), [
        ...'read'.codeUnits,
      ]);
      expect(
        sliceGameFile(dir, 'cooked/adv_fair/cooked.json')!.readAsString(),
        '{"of": "$name", "cook": 2}',
      );
      expect(sliceGameFile(dir, 'textures/differs.png')!.readAsString(), jesse);
      expect(overlayFormat(overlayMetadata(dir)), 7);
      expect(compatibleFormat(overlayMetadata(dir)), 6);
    }
    // The pool that both layers cooked alike is the base's alone.
    expect(
      overlayGameFile('$game/ep101', 'cooked/adv_fair/pool_0.glb.gz'),
      isNotNull,
    );
    for (final l in ['ep101_male', 'ep101_female']) {
      expect(
        overlayGameFile('$game/$l', 'cooked/adv_fair/pool_0.glb.gz'),
        isNull,
      );
    }
    expect(overlayFormat(overlayMetadata('$game/s1')), 7);
    final (again, after) = await update(['--check', '--migrations-only']);
    expect(after, contains('game: current'));
    expect(again, 0);
  });

  test("format 7 marks S2's split episodes, their base too, and folds "
      'nothing', () async {
    write('s2/metadata.yml', metadataText('s2.', format: 5));
    write('s2/textures/season.png', 'season');
    packOverlay('$game/s2');
    for (final (name, jesse) in [
      ('ep201', 'male'),
      ('ep201_female', 'female'),
    ]) {
      episode(name, {
        'textures/shared.png': 'both',
        'textures/differs.png': jesse,
      }, season: 's2');
    }
    SliceOverlays.forgetAll();
    writeBaseRecord('$game/ep201');
    writeBaseRecord('$game/ep201_female');
    final (split, text) = await update(['--migrations-only'], season: 's2');
    expect(split, 0, reason: text);
    expect(SliceOverlays.isBase('$game/ep201'), isTrue);
    rewriteFormats(6);
    cooks.clear();
    final archives = {
      for (final f in Directory(game).listSync(recursive: true))
        if (f is File && f.path.endsWith('.zip') && f.path.contains('/ep201'))
          f.path: f.readAsBytesSync(),
    };
    final (check, plan) = await update([
      '--check',
      '--migrations-only',
    ], season: 's2');
    for (final o in ['ep201', 'ep201_male', 'ep201_female']) {
      expect(plan, contains('$o: format 6 to 7, mark'));
    }
    expect(check, 1);
    final (code, out) = await update(['--migrations-only'], season: 's2');
    expect(code, 0, reason: out);
    expect(out, isNot(contains('folded')));
    expect(cooks, isEmpty);
    for (final o in ['s2', 'ep201', 'ep201_male', 'ep201_female']) {
      expect(overlayFormat(overlayMetadata('$game/$o')), 7, reason: o);
    }
    for (final MapEntry(:key, :value) in archives.entries) {
      expect(File(key).readAsBytesSync(), value, reason: key);
    }
    final (again, after) = await update([
      '--check',
      '--migrations-only',
    ], season: 's2');
    expect(after, contains('game: current'));
    expect(again, 0);
  });
}
