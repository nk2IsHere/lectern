import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The hearts of Story Mode Extras over stand-ins for the functions of the
/// game.
void main() {
  late Harness h;

  void extra(String name) {
    h.vm.globals.set(
      'source',
      File('${mcsmRepo()}/mods/extras/$name').readAsStringSync(),
    );
    h.run('assert(load(source, "=$name"))(nil, Mod)');
    expect(h.log, isEmpty);
  }

  List<String> run(String lua) {
    h.out.clear();
    h.run(lua);
    expect(h.log, isEmpty);
    return [...h.out];
  }

  setUp(() {
    h = Harness()..bindMods();
    h.run('''
      options, ticks, time = {}, {}, 0
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end,
        Require = requireOf("extras"),
        Option = function(id) return options[id] == true end }
      function tick() for _, f in ipairs(ticks) do f() end end
      -- The transient properties of Jesse count above those of the game.
      above = {}
      own = { ["Health - Enabled"] = false, ["Health - Current"] = 10 }
      function AgentGetTransientProperties() return above end
      function AgentGetRuntimeProperties() return own end
      function PropertyGet(p, k) return p[k] end
      function PropertySet(p, k, v) p[k] = v end
      function PropertyRemove(p, k) p[k] = nil end
      function PropertyIsLocal(p, k) return p[k] ~= nil end
      function Health_ShowDuringCutscenes(on) cutscenes = on end
      function show()
        local on = above["Health - Enabled"]
        if on == nil then on = own["Health - Enabled"] end
        rec(on, above["Health - Current"] or own["Health - Current"])
      end
      function GetTotalTime() return time end
    ''');
  });

  group('the lava race', () {
    setUp(() {
      h.run('''
        Callback_DialogOnStartNodeBegin = { Add = function(_, f) onStart = f end }
        Callback_OnDeath = { Add = function(_, f) onDeath = f end }
        function DlgGetNodeName(_, node) return node end
        function DlgGetCurPlaybackController(id) return id end
        function ResourceGetName(r) return r end
        function Dialog_GetCurrentID() return scene end
        function Dialog_GetAmbient() return "fight" end
        function ControllerSetEndPause(c) rec("holds", c) end
        function Death() onDeath() rec("death") end
        function QTE_UI_ShowFailure(_, prompt) rec("fails", prompt) end
        function QTE_UI_DoTimedButtonSuccess(_, prompt, success) rec("timed", prompt, success) end
        function start(node, dialog) onStart(dialog or "env_arenaLavaRace_action.dlog", node) tick() end
        qte = { actionActivateTime = 0 }
        -- A prompt that shows for `length` seconds and fails.
        function miss(length, ...)
          time = time + 1
          qte.actionActivateTime = time - (length or 1)
          QTE_UI_ShowFailure(qte, "a")
          tick()
        end
      ''');
      extra('s1/scripts/ArenaLavaRace.lua');
    });

    test('has the game\'s own scene without the option', () {
      expect(run('start("cs_beginRace") miss() show()'), [
        'fails a',
        'false 10',
      ]);
      expect(run('rec(next(above), cutscenes)'), ['nil nil']);
    });

    test('shows ten hearts from its start to its end', () {
      run('options.race_hearts = true');
      expect(
        run('start("cs_atStartingBlocks", "env_arenaLavaRace.dlog") show()'),
        ['false 10'],
      );
      expect(run('start("cs_beginRace") show() rec(cutscenes)'), [
        'true 10',
        'true',
      ]);
      expect(run('start("cs_emFinishesRace") show()'), ['false 10']);
      // A Continue in the middle of the race.
      expect(run('start("cs_welcomeToHell") show()'), ['true 10']);
      expect(run('options.race_hearts = false tick() show()'), ['false 10']);
    });

    test('takes one heart for each missed prompt', () {
      run('options.race_hearts = true start("cs_beginRace")');
      expect(run('miss() show() miss() show()'), [
        'fails a',
        'true 9',
        'fails a',
        'true 8',
      ]);
      // A prompt with two answers fails for each of them in one frame.
      expect(run('miss() QTE_UI_ShowFailure(qte, "b") show()'), [
        'fails a',
        'fails b',
        'true 7',
      ]);
      // A prompt of a few frames, which nobody can answer.
      expect(run('miss(0.07) show()'), ['fails a', 'true 7']);
      expect(
        run('''
          time = time + 1
          QTE_UI_DoTimedButtonSuccess(qte, "a", true) show()
          QTE_UI_DoTimedButtonSuccess(qte, "a", false) show()
        '''),
        ['timed a true', 'true 7', 'timed a false', 'true 6'],
      );
    });

    test('is lost without a heart, after the scene of the failure', () {
      run('options.race_hearts = true start("cs_beginRace")');
      run('scene = "cs_failTakeEmOut" for _ = 1, 9 do miss() end');
      expect(run('miss() show()'), ['fails a', 'true 0']);
      h.out.clear();
      h.walk();
      h.walk();
      expect(h.out, ['death']);
      // The next failures belong to a race that is lost already.
      expect(run('miss() show()'), ['fails a', 'true 0']);
    });

    test('is lost a moment after the last hit of a fight', () {
      run('options.race_hearts = true start("cs_beginRace")');
      run('for _ = 1, 10 do miss() end');
      h.out.clear();
      h.walk();
      h.walk();
      expect(h.out, ['holds fight']);
      h.walk(1);
      expect(h.out, ['holds fight']);
      h.walk(1);
      expect(h.out, ['holds fight', 'death']);
    });

    test('loses all hearts with a fall into the lava', () {
      run('options.race_hearts = true start("cs_beginRace")');
      expect(run('miss() Death() show()'), ['fails a', 'death', 'true 0']);
    });
  });

  test('the hearts stay after the respawn in the walls battle', () {
    h.run('''
      function Checkpoint(node) rec("saves", node) end
      own["Health - Enabled"], own["Health - Current"] = true, 0
      -- The dialog hides the hearts right after its checkpoint.
      function respawn()
        Checkpoint("cs_respawnPit")
        own["Health - Enabled"], own["Health - Current"] = false, 10
        tick()
      end
    ''');
    extra('s1/scripts/ArenaWalls.lua');
    expect(run('respawn() show() rec(next(above), cutscenes)'), [
      'saves cs_respawnPit',
      'false 10',
      'nil nil',
    ]);
    run('options.respawn_hearts = true own["Health - Enabled"] = true');
    expect(run('respawn() show()'), ['saves cs_respawnPit', 'true 0']);
    h
      ..walk()
      ..walk(1)
      ..walk(1);
    expect(run('tick() show()'), ['true 10']);
    // The next fight has hearts of the game again.
    expect(run('own["Health - Enabled"] = true tick() rec(next(above))'), [
      'nil',
    ]);
    // A Continue before that fight, and one in it.
    run('own["Health - Enabled"] = false');
    expect(run('Checkpoint("amb_attackOldBuilders") tick() show()'), [
      'saves amb_attackOldBuilders',
      'true 10',
    ]);
    expect(run('options.respawn_hearts = false tick() show()'), ['false 10']);
    run('options.respawn_hearts = true own["Health - Enabled"] = true tick()');
    expect(run('Checkpoint("amb_hadrianAvenges") tick() rec(next(above))'), [
      'saves amb_hadrianAvenges',
      'nil',
    ]);
  });
}
