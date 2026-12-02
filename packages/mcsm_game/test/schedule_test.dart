import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

void main() {
  late PreloadSchedule schedule;
  setUpAll(() {
    final dir = Directory.systemTemp.createTempSync('schedule_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/schedule.json')
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'files': [
            'meshes/a.glb',
            'textures/b.ktx2',
            'json/chore/c.chore.json',
          ],
          'scenes': {
            'adv_x.scene': [0, 1],
          },
          'dialogs': {
            'env_x.dlog': {
              'runs': {
                '00000000000000aa': [0, 0, 2, 1, 5, 9, 2, 20, 30],
              },
              'nodes': {
                '00000000000000aa': ['00000000000000aa', 0, 0],
                '00000000000000bb': ['00000000000000aa', 6, 0],
              },
            },
          },
        }),
      );
    schedule = PreloadSchedule.readFile(f.path)!;
  });

  test('a run started lists its files at their first second', () {
    final s = PreloadScheduler(schedule)
      ..node('ENV_X.dlog', 0xaa, 100, NeedSource.dialog);
    expect(s.listedAt, [100, 100, 100]);
    expect(s.needAt, [100, 105, 120]);
  });

  test('a node inside a run lists only what is still to come', () {
    final s = PreloadScheduler(schedule)
      ..node('env_x.dlog', 0xbb, 100, NeedSource.dialog);
    // The mesh was last needed at 2 s, before the node's 6 s.
    expect(s.listedAt[0].isNaN, isTrue);
    expect(s.needAt[1], 100);
    expect(s.needAt[2], 114);
  });

  test('a prediction lists with no time and a preload makes it sooner', () {
    final s = PreloadScheduler(schedule)
      ..scene('adv_x.scene', 10, double.infinity, NeedSource.prediction)
      ..scene('adv_X.scene', 20, 50, NeedSource.preload);
    expect(s.listedAt.sublist(0, 2), [10, 10]);
    expect(s.needAt.sublist(0, 2), [50, 50]);
    expect(s.sources[0], NeedSource.preload.index);
    expect(s.listedBy[NeedSource.prediction.index], 2);
  });

  test('a preload with a time ahead records its scene\'s need, again once '
      'the last one passed', () {
    final s = PreloadScheduler(schedule)
      ..scene('adv_x.scene', 10, double.infinity, NeedSource.prediction)
      ..scene('adv_X.scene', 20, 50, NeedSource.preload)
      ..scene('adv_x.scene', 30, 60, NeedSource.preload);
    expect(s.sceneNeeds, {'adv_x.scene': 50});
    expect(s.scenesChanged, {'adv_X.scene'});
    s
      ..scenesChanged.clear()
      ..scene('adv_y.scene', 40, 45, NeedSource.preload)
      ..scene('adv_x.scene', 70, 90, NeedSource.preload)
      ..scene('adv_z.scene', 80, 80, NeedSource.preload);
    expect(s.sceneNeeds, {'adv_x.scene': 90, 'adv_y.scene': 45});
    expect(s.scenesChanged, {'adv_y.scene', 'adv_x.scene'});
  });

  test('an open lists the scenes that can follow it from the flow, and the '
      'first call the files that every scene reads', () {
    final dir = Directory.systemTemp.createTempSync('schedule_flow_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/schedule.json')
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'files': [
            'textures/random_lookup.ktx2',
            'meshes/a.glb',
            'meshes/b.glb',
          ],
          'common': [0],
          'scenes': {
            'adv_a.scene': [1],
            'adv_b.scene': [2],
          },
          'next': {
            'adv_a.scene': {'adv_B.scene': 30},
          },
          'dialogs': <String, Object?>{},
        }),
      );
    final s = PreloadScheduler(PreloadSchedule.readFile(f.path)!)
      ..scene('adv_A.scene', 10, 10, NeedSource.open);
    expect(s.listedAt, [10, 10, 10]);
    expect(s.needAt, [10, 10, 40]);
    expect(s.sources, [
      NeedSource.flow.index,
      NeedSource.open.index,
      NeedSource.flow.index,
    ]);
    // A prediction lists no follower.
    final p = PreloadScheduler(PreloadSchedule.readFile(f.path)!)
      ..scene('adv_a.scene', 10, double.infinity, NeedSource.prediction);
    expect(p.listedAt[2].isNaN, isTrue);
    expect(p.sceneNeeds, isEmpty);
  });
}
