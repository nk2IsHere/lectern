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
      -- An exchange has its chore's name as its node.
      Callback_DialogOnExchangeBegin = { Add = function(_, f) onExchange = f end }
      function DlgExchangeGetChore(_, node) return node end
      function ResourceGetName(r) return r end
      function play(chore) onExchange("dialog", chore, 7) end
    ''');
  });

  group('the lava race', () {
    setUp(() {
      h.run('''
        Callback_OnDeath = { Add = function(_, f) onDeath = f end }
        function Dialog_GetCurrentID() return scene end
        function Death() onDeath() rec("death") end
        function QTE_UI_ShowFailure(_, prompt) rec("fails", prompt) end
        function QTE_UI_DoTimedButtonSuccess(_, prompt, success) rec("timed", prompt, success) end
        function start(part, dialog) play((dialog or "env_arenaLavaRace_action") .. "_" .. part .. "_1.chore") tick() end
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
      run('options.more_hearts = true');
      expect(run('start("cs_atStartingBlocks", "env_arenaLavaRace") show()'), [
        'false 10',
      ]);
      expect(run('start("cs_beginRace") show() rec(cutscenes)'), [
        'true 10',
        'true',
      ]);
      expect(run('start("cs_emFinishesRace") show()'), ['false 10']);
      // A Continue in the middle of the race.
      expect(run('start("cs_welcomeToHell") show()'), ['true 10']);
      expect(run('options.more_hearts = false tick() show()'), ['false 10']);
    });

    test('takes one heart for each missed prompt', () {
      run('options.more_hearts = true start("cs_beginRace")');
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
      run('options.more_hearts = true start("cs_beginRace")');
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
      run('options.more_hearts = true start("cs_beginRace")');
      run('for _ = 1, 10 do miss() end');
      h.out.clear();
      h.walk();
      h.walk();
      h.walk(1);
      expect(h.out, isEmpty);
      h.walk(1);
      expect(h.out, ['death']);
    });

    test('loses all hearts with a fall into the lava', () {
      run('options.more_hearts = true start("cs_beginRace")');
      expect(run('miss() Death() show()'), ['fails a', 'death', 'true 0']);
    });
  });

  test('the hearts stay after the respawn in the walls battle', () {
    h.run('''
      function requireOnly(name)
        return name == "fake_death.lua" or requireOf("extras")(name)
      end
      Mod.Require = requireOnly
      own["Health - Enabled"], own["Health - Current"] = true, 0
      -- The dialog hides the hearts right before the scene of the pit.
      function part(name)
        own["Health - Enabled"], own["Health - Current"] = false, 10
        play("env_arenaWalls_battle_" .. name .. ".chore")
        tick()
      end
    ''');
    extra('s1/scripts/ArenaWalls.lua');
    expect(run('part("cs_respawnPit_1") show() rec(next(above), cutscenes)'), [
      'false 10',
      'nil nil',
    ]);
    run('options.more_hearts = true own["Health - Enabled"] = true tick()');
    expect(run('part("cs_respawnPit_1") show()'), ['true 0']);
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
    expect(run('part("amb_attackOldBuilders_1") show()'), ['true 10']);
    expect(run('options.more_hearts = false tick() show()'), ['false 10']);
    run('options.more_hearts = true own["Health - Enabled"] = true tick()');
    expect(
      run(
        'play("env_arenaWalls_battle_amb_hadrianAvenges_1.chore") tick() '
        'rec(next(above))',
      ),
      ['nil'],
    );
  });

  group('the defeat in the walls battle', () {
    setUp(() {
      h.run('''
        eModeDialogBox, kUIChoreClose = "box", "hide"
        Callback_OnSetInputMode = { mFuncs = { "game" },
          Remove = function(self, f) for i, g in ipairs(self.mFuncs) do if g == f then table.remove(self.mFuncs, i) end end end }
        scene, active, running = { time = 0, chore = "" }, false, true
        function DlgIsRunning() return running end
        function DlgGetCurPlaybackController() return scene end
        function ChoreGetMasterCut(c) return "(cut) " .. c end
        function ControllerGetChore(c) return "(cut) " .. c.chore end
        function ControllerGetTime(c) return c.time end
        function ControllerGetLength() return 10 end
        function ControllerPause(c) rec(c == scene and "stops" or "black") end
        function ControllerPlay(c) rec(c == scene and "goes on" or "clear") end
        function ControllerWait() end
        function Preload_Scene() end
        function SceneAdd(s) table.insert(Callback_OnSetInputMode.mFuncs, "screen") active = true rec("shows", s) end
        function SceneRemove(s) rec("removes", s, #Callback_OnSetInputMode.mFuncs) end
        function SceneGetSceneAgent(s) return s end
        function AgentGetProperty(_, k) return k end
        function ChorePlay(c) return { chore = c } end
        function InputMapperIsActive() return active end
        function InputMapperDeactivate() active = false end
        function Game_PopMode(m) rec("pops", m) end
        function Death_OnButtonPress() rec("loads") end
        function begin(part) scene.chore, scene.time = "env_arenaWalls_battle_cs_" .. part .. ".chore", 0 play(scene.chore) end
      ''');
      extra('fake_death.lua');
    });

    /// The frames of [seconds], a tenth of a second each.
    List<String> wait(double seconds) {
      h.out.clear();
      for (var i = 0; i < seconds * 10; i++) {
        h.run('scene.time = scene.time + 0.1');
        h.walk(0.1);
      }
      expect(h.log, isEmpty);
      return [...h.out];
    }

    test('is the game\'s own without the options', () {
      run('begin("jesseEliminated_2")');
      expect(wait(12), isEmpty);
      run('begin("respawnPit_1")');
      expect(wait(12), isEmpty);
      expect(run('Death_OnButtonPress()'), ['loads']);
    });

    test('shows the screen of a lost game, whose click loads nothing', () {
      run('options.fake_death = true begin("jesseEliminated_2")');
      expect(wait(9.5), isEmpty);
      expect(wait(1), ['stops', 'shows ui_death']);
      expect(wait(3), isEmpty);
      expect(run('Death_OnButtonPress()'), isEmpty);
      expect(wait(1), [
        'black',
        'pops box',
        'goes on',
        'clear',
        'removes ui_death 1',
      ]);
      // The next defeat is a real one.
      expect(run('Death_OnButtonPress()'), ['loads']);
    });

    test('goes on alone when nobody clicks', () {
      run('options.fake_death = true begin("jesseEliminated_2")');
      expect(wait(15), hasLength(2));
      expect(wait(3), contains('goes on'));
    });

    test('has no screen when the dialog stops before', () {
      run('options.fake_death = true begin("jesseEliminated_2")');
      expect(wait(5), isEmpty);
      run('running = false');
      expect(wait(10), isEmpty);
    });

    test('leaves Jesse in the pit for longer', () {
      run('options.longer_defeat = true begin("respawnPit_1")');
      expect(wait(10.5), ['stops']);
      expect(wait(1.5), isEmpty);
      expect(wait(2), ['goes on']);
    });
  });
}
