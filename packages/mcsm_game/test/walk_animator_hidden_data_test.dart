@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP105_SLICE'] ??
    convertedSlice('ep105_male', season: 's1');

/// Playing: active (a hidden agent's layers stay registered, stopped).
bool _plays(GameSession g, String chore) => g.runtime.engine.playing.any(
  (c) =>
      c.controller.active && c.data.name.toLowerCase() == chore.toLowerCase(),
);

/// A WalkAnimator's base layers follow its agent's visibility (see
/// formats/telltale/engine-api/walking.md, "Hidden agents"): at Ep105's "New
/// World" debug start group_mobs is hidden and its idle adv_newWorld_mobsFall
/// doesn't play; AgentHide(false) starts it, AgentHide(true) stops it. The
/// idle keys the mobs-falling emitter (a mob-death poof each time its Play
/// turns on) [ORACLE ep105 New World].
void main() {
  test(
    'a hidden agent plays no WalkAnimator idle until shown',
    () {
      final log = <String>[];
      final g = GameSession(_slice, timeSeed: fixedTimeSeed, log: log.add)
        ..bootDebugEntry('Minecraft105', 'NewWorld', 'LogicSet( kAct, 3 );')
        ..controls.focused = true;
      for (var i = 0; i < 150; i++) {
        g.tick(1 / 30);
      }
      expect(g.currentScript, 'NewWorld.lua');
      final mobs = g.scenes.findAgent('group_mobs')!;
      expect(mobs.hidden, isTrue);
      expect(_plays(g, 'adv_newWorld_mobsFall.chore'), isFalse);

      g.lua.sm.doString('AgentHide(AgentFind("group_mobs"), false)');
      for (var i = 0; i < 5; i++) {
        g.tick(1 / 30);
      }
      expect(mobs.hidden, isFalse);
      expect(_plays(g, 'adv_newWorld_mobsFall.chore'), isTrue);

      g.lua.sm.doString('AgentHide(AgentFind("group_mobs"), true)');
      for (var i = 0; i < 5; i++) {
        g.tick(1 / 30);
      }
      expect(_plays(g, 'adv_newWorld_mobsFall.chore'), isFalse);
    },
    skip: overlayGameFile(_slice, 'manifest.json') == null
        ? 'no Ep105 slice at $_slice'
        : false,
  );
}
