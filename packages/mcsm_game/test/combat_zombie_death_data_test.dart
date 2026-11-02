@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// A zombie's death function as the shipped game runs it. Combat.lua's
/// local RunFunction does `DoString(func .. "(\"" .. AgentGetName(agent) ..
/// "\")")` in a new thread, so ZombieDeath gets the agent's NAME. The
/// shipped CombatZombieAI.lua (minecraft_107) then indexes the string
/// (`agentName.mProps[...]`, bytecode line 147). The exe's string metatable
/// is stock, so this is the shipped script's own error: the thread dies before
/// ChorePlayOnAgent(skM1_action_zombieDies). The death on screen comes from
/// the zombie's Death Dialog (the cs_zombieDeathBlow cutscenes), which
/// Combat_DoDeath runs on its own thread whatever the function does.
void main() {
  test('ZombieDeath("<name>") fails as shipped; no zombieDies chore', () {
    final log = <String>[];
    final g = GameSession(_slice, timeSeed: fixedTimeSeed, log: log.add)
      ..bootDebugEntry(
        'Minecraft101',
        'Wilderness',
        'LogicSet( "1 - Told Reuben to Run", true );',
      )
      ..controls.focused = true;
    for (var i = 0; i < 120; i++) {
      g.tick(1 / 30);
    }
    expect(g.currentScript, 'Wilderness.lua');
    log.clear();
    g.lua.sm.doString(
      'ThreadStart(function() DoString(\'ZombieDeath("Zombie01")\') end)',
    );
    for (var i = 0; i < 10; i++) {
      g.tick(1 / 30);
    }
    expect(log.where((l) => l.startsWith('ScriptError')), [
      'ScriptError: ...aft_107/allplatforms/_project/scripts/'
          "combatzombieai.lua:147: attempt to index field 'mProps' "
          '(a nil value)',
    ]);
    expect(
      g.runtime.log.lines.where(
        (l) =>
            l['type'] == 'chore_start' && '${l['file']}'.contains('zombieDies'),
      ),
      isEmpty,
    );
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');
}
