import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/cook/cook_schedule.dart';
import 'package:test/test.dart';

void main() {
  test('a clip that several skeletons hold resolves to the first by path', () {
    for (final packed in [false, true]) {
      final root = Directory.systemTemp.createTempSync('schedule');
      addTearDown(() => root.deleteSync(recursive: true));
      final slice = '${root.path}/ep201';
      File('$slice/json/preloadpackagerts/adv_x.scene.preloadpackagerts.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'root': {
              'mResources': [
                {
                  'mResourceName': {'name': 'jesse_wave.anm'},
                },
              ],
            },
          }),
        );
      for (final skeleton in ['skM1_petra201', 'skM1_jesse201']) {
        File('$slice/animations/$skeleton/jesse_wave.glb')
          ..createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
      if (packed) {
        // The archive lists Petra's copy first.
        packOverlay(slice, order: ['animations/skM1_petra201/jesse_wave.glb']);
      }
      expect(cookSchedule(slice)['files'], [
        'animations/skM1_jesse201/jesse_wave.glb',
      ], reason: packed ? 'packed' : 'folder');
    }
  });
}
