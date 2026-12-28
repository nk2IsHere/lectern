import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/mods/restore_files.dart';
import 'package:test/test.dart';

/// `mcsm mods prepare` for a mod with files of the shipped game.
void main() {
  late Directory tmp;
  late String root;
  late PlayerMod mod;
  const shot = 'env_labMesaUnderground_cs_portalNetwork_16.chore';

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  Map<String, Object?> record() =>
      jsonDecode(
            File('${mod.restored}/${ModRestores.record}').readAsStringSync(),
          )
          as Map<String, Object?>;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mods_restore');
    root = slashed(tmp.path);
    write('game/s1/metadata.yml', '');
    write('game/ep107/metadata.yml', 'options: [male]\n');
    write('game/ep107_male/metadata.yml', 'dependencies: [ep107]\n');
    write('mods/m/metadata.yml', 'title: M\napi: 1\ndependencies: [s1]\n');
    write(
      'mods/m/ep107/restore.yml',
      '- {files: [$shot, none.chore]}\n'
          '- {files: [367535372.anm], skeleton: skM1_harper.skl}\n',
    );
    mod = PlayerMods.read('$root/mods/m');
  });
  tearDown(() {
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  RestoredRun run(String? install) => restoreFiles(
    mod,
    '$root/game',
    stamp: 'now',
    installOf: (season) => season == 's1' ? install : null,
  );

  test('a run without the shipped game leaves a record', () {
    final r = run(null);
    expect((r.made, r.left.length), (0, 3));
    expect(r.left['ep107_male/$shot'], contains('not found'));
    expect(record()['stamp'], 'now');
    expect(record()['files'], isEmpty);
    // A folder that is no shipped game gives its reason too.
    expect(run('$root/game').left, hasLength(3));
  });

  test(
    'the files have the form of the converted game',
    () {
      final r = run(Platform.environment['MCSM_S1']);
      expect(r.left.keys, ['ep107_male/none.chore']);
      expect(record()['files'], {
        'ep107_male': [
          'json/chore/$shot.json',
          'animations/skM1_harper/367535372.glb',
          'animations/skM1_harper/367535372.json',
        ],
      });
      final chore =
          jsonDecode(
                File(
                  '${mod.restored}/ep107_male/json/chore/$shot.json',
                ).readAsStringSync(),
              )
              as Map;
      expect((chore['root'] as Map)['mName'], shot);
    },
    tags: 'gamedata',
    skip: Platform.environment['MCSM_S1'] == null ? 'no install' : false,
  );
}
