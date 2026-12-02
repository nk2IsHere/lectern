@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/dump.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

/// The debug dump: the game's state as JSON, with its route.
void main() {
  test(
    'the state dump: time, scenes, playing chores, agents, camera, log',
    () {
      final g = GameSession(_slice, log: (_) {}, timeSeed: fixedTimeSeed)
        ..boot()
        ..controls.focused = true;
      for (var i = 0; i < 90; i++) {
        g.tick(1 / 30);
      }
      final d = stateDump(g);
      // Round-trips as JSON.
      final j = jsonDecode(jsonEncode(d)) as Map<String, Object?>;
      expect(j['time'], closeTo(3, 0.01));
      expect(j['frame'], 90);
      final scenes = (j['scenes'] as List).cast<Map>();
      expect(
        scenes.firstWhere((s) => s['name'] == 'adv_forestTreehouse.scene'),
        containsPair('active', true),
      );
      final chores = (j['chores'] as List).cast<Map>();
      // Dialog chores carry their node's prefix, "(Post Ratings) …".
      expect(
        chores.map((c) => c['name']),
        contains(endsWith('env_forestTreehouse_cs_treeHouse_1.chore')),
      );
      final jesse = (j['agents'] as List).cast<Map>().firstWhere(
        (a) => a['name'] == 'Jesse',
      );
      expect(jesse['position'], hasLength(3));
      expect(jesse['scene'], 'adv_forestTreehouse.scene');
      expect(j['camera'], isNotNull);
      expect((j['log'] as List), isNotEmpty);
    },
    skip: (overlayGameFile(_slice, 'manifest.json') != null)
        ? false
        : 'no slice',
  );
}
