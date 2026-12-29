import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  test('every file of the mod reads without a note', () {
    final base = fightsFile('rules.yml');
    for (final f in Directory('${mcsmRepo()}/mods/combat/fights').listSync()) {
      final name = f.uri.pathSegments.last;
      if (name == 'rules.yml') continue;
      final notes = <String>[];
      final all = FightValues.read(base, fightsFile(name), notes);
      expect(notes, isEmpty, reason: name);
      expect(all, isNotEmpty, reason: name);
      for (final v in all) {
        expect(v.scene, startsWith('adv_'));
        expect(v.steps.clips, isNotEmpty);
      }
    }
  });

  test('a place changes the values that it lists', () {
    final v = rules('''
- scene: Adv_X
  steps: {walk: 3}
  camera: {views: {usual: {distance: 9}}}
''');
    expect((v.scene, v.cameraAgent), ('adv_x', 'cam_combat'));
    expect((v.steps.walk, v.steps.sprint), (3, 5.6));
    expect(v.steps.clips, hasLength(5));
    expect(v.camera.usual.distance, 9);
    expect(v.camera.usual.height, rules().camera.usual.height);
    expect(v.look.up, closeTo(35 * math.pi / 180, 1e-9));
  });

  test('a mistake gets a note and leaves the default', () {
    final notes = <String>[];
    final v = FightValues.read(
      '{steps: {walk: fast, wlak: 3}}',
      '[{scene: a}]',
      notes,
    ).single;
    expect(v.steps.walk, 4.3);
    expect(notes, [
      'steps.walk is not a number',
      'steps.wlak is no value of the mod',
    ]);
    expect(FightValues.read('{a: [}', '', notes..clear()), isEmpty);
    expect(notes.single, startsWith('a mistake in line 1'));
  });
}
