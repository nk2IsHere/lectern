import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The prompts that Story Mode Extras adds to scenes, over stand-ins for the
/// functions of the game.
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
      options, ticks = {}, {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end,
        Require = requireOf("extras"),
        Option = function(id) return options[id] == true end }
      function tick() for _, f in ipairs(ticks) do f() end end
      -- An exchange has its chore's name as its node, and a chore is its own controller.
      time = 0
      Callback_DialogOnExchangeBegin = { Add = function(_, f) onExchange = f end }
      function DlgExchangeGetChore(_, node) return node end
      function ResourceGetName(r) return r end
      function DlgGetCurPlaybackController(id) return playing and id end
      function ControllerGetTime() return time end
      function play(chore) playing, time = chore, 0 onExchange("dialog", chore, 7) end
      function at(t) time = t tick() end
    ''');
  });

  group('the struggle for Reuben', () {
    const first = 'env_witherstormInterior_cs_reubensUltimateSacrifice_1.chore';
    const second =
        'env_witherstormInterior_cs_reubensUltimateSacrifice_1B.chore';
    setUp(() {
      h.run('''
        agents = {}
        function Vector(x, y) return y end
        function Game_GetScene() end
        function AgentExists(n) return n == "ui_struggle_parent" end
        function AgentSetPos(n, y) rec(n, y) end
        function AgentFind(n) return agents[n] end
        function AgentCreate(n) agents[n] = { ["Button Mash - Current Percentage"] = 0 } return n end
        function AgentGetProperty(n, k) return agents[n][k] end
        function AgentSetProperty(n, k, v) agents[n][k] = v end
        function Preload_Scene(s) rec("loads", s) end
        function Struggle_Enter() rec("holds") end
        function Struggle_Exit() rec("lets go") end
        function show()
          local a = agents.struggle_extraReuben
          rec(string.format("%.2f of %.2f", a["Button Mash - Current Percentage"], a["Button Mash - Max Percentage"]))
        end
        function mash() agents.struggle_extraReuben["Button Mash - Current Percentage"] = 0.6 end
      ''');
      extra('s1/scripts/WitherstormInterior.lua');
    });

    test('is absent without the option', () {
      expect(
        run('play("$first") play("$second") at(1) at(2) at(3.5) at(5)'),
        isEmpty,
      );
    });

    test('starts and ends with the shots of the scene', () {
      run('options.hold_reuben = true');
      expect(run('play("$first") at(2)'), ['loads ui_struggle']);
      expect(run('play("$second") at(1.7)'), isEmpty);
      expect(run('at(1.76) at(1.8) at(4.1) at(4.2)'), [
        'holds',
        'ui_struggle_parent -2.5',
        'lets go',
      ]);
      expect(run('at(5) play("another.chore") at(2)'), isEmpty);
    });

    test('sinks at the end whatever the player does', () {
      run('options.hold_reuben = true play("$second") at(1.8)');
      expect(run('mash() at(3) show()'), ['0.60 of 0.75']);
      expect(run('at(3.7) show() mash() at(4) show()'), [
        '0.37 of 0.37',
        '0.01 of 0.01',
      ]);
    });

    test('ends with a scene that is cut short', () {
      run('options.hold_reuben = true play("$second") at(1.8)');
      expect(run('playing = nil tick()'), ['lets go']);
      expect(run('tick()'), isEmpty);
    });
  });

  group('the prompts on a path', () {
    const path = 'env_caveWonders_return_amb_choredRun_1.chore';
    setUp(() {
      h.run('''
        eModeQTE = "events"
        controller = { name = "$path" }
        function ChoredMovement_GetController() return moving and controller end
        function ControllerGetChore(c) return c.name end
        function GetFrameTime() return 0.5 end
        function AgentSetProperty(n, k, v) rec(n, k, v) end
        function QTE_SetActivated(on) active = on end
        function QTE_UI_ShowPrompt(_, b) rec("asks", b) end
        function QTE_UI_ShowSuccess(_, b) rec("right", b) end
        function QTE_UI_ShowFailure(p, b) rec(p.mProps["QTE - UI Show Failure"] and "wrong" or "gone", b) end
        function Death_InProgress() return dead end
        function Game_IsPaused() return paused end
        function Game_ModeIsOnStack() return false end
        function SceneHide() end
        function AgentGetPos() return { y = 0 } end
        function AgentSetPos() end
        function AgentRestore() end
        for _, k in ipairs{ "KeyE", "KeyQ", "ButtonA", "ButtonB", "ButtonX", "ButtonY" } do
          _G["QTE_" .. k] = function() rec("game", k) end
        end
        dead, paused, moving = false, false, true
      ''');
      extra('path_prompts.lua');
    });

    test('are absent without the option', () {
      expect(run('for t = 0, 17 do at(t) end QTE_KeyE()'), ['game KeyE']);
      expect(run('rec(active)'), ['nil']);
    });

    test('keep Jesse moving with an answer in time', () {
      run('options.more_buttons = true at(1)');
      expect(run('at(5.2) at(5.4)'), ['asks a']);
      // Another key, and those of the walk, do not count.
      expect(run('QTE_KeyQ() at(5.5) rec(active)'), ['game KeyQ', 'true']);
      expect(run('QTE_KeyE() at(5.8) at(6) rec(active)'), [
        'Jesse Chored Movement - Paused false',
        'right a',
        'game KeyE',
        'false',
      ]);
      expect(run('QTE_KeyE() at(8.4) QTE_ButtonX() at(9.3)'), [
        'game KeyE',
        'asks x',
        'Jesse Chored Movement - Paused false',
        'right x',
        'game ButtonX',
      ]);
    });

    test('let Jesse go on after a moment without an answer', () {
      run('options.more_buttons = true at(1)');
      expect(run('at(5.2) at(5.87) at(5.87)'), [
        'asks a',
        'Jesse Chored Movement - Paused true',
      ]);
      expect(
        run('paused = true for _ = 1, 9 do tick() end paused = false'),
        isEmpty,
      );
      expect(run('at(5.87) at(6)'), [
        'Jesse Chored Movement - Paused false',
        'wrong a',
      ]);
      expect(run('at(8.4)'), ['asks x']);
    });

    test('go with the path and with a lost game', () {
      run('options.more_buttons = true at(1) at(5.2)');
      expect(run('moving = false tick() tick()'), [
        'Jesse Chored Movement - Paused false',
        'gone a',
      ]);
      expect(run('moving = true at(1) at(5.2)'), ['asks a']);
      expect(run('dead = true tick() tick()'), hasLength(2));
      // A Continue that starts behind a prompt does not show it.
      expect(
        run(
          'dead, moving = false, false tick() moving = true for _ = 1, 3 do at(9.5) end',
        ),
        isEmpty,
      );
      expect(run('at(10.5)'), ['asks a']);
    });
  });

  group('the golem on the wall of the maze', () {
    const scene = 'env_prisonMaze_cs_lookStairs_2.chore';
    setUp(() {
      h.run('''
        qte, prefs = {}, { ["QTE - Failure Count"] = 1 }
        function GetPreferences() return prefs end
        function DlgIsRunning() return playing end
        function ControllerGetChore() return playing end
        function ChoreGetMasterCut(c) return c end
        function AgentExists(n) return n == "quickTimeEvent" end
        function AgentGetProperty(_, k) return qte[k] end
        function AgentSetProperty(_, k, v)
          if k == "QTE - Showing Next Prompt" then
            if v then rec("asks", qte["QTE Prompt - 1"])
            elseif qte["QTE - Previously Won Prompt"] == 0 then
              rec("fails")
              prefs["QTE - Failure Count"] = prefs["QTE - Failure Count"] + 1
            end
          end
          qte[k] = v
        end
        function answer() qte["QTE - Previously Won Prompt"] = 1 end
      ''');
      extra('golem.lua');
    });

    /// The frames until [to] seconds of the scene, a tenth of a second each.
    List<String> until(double to) {
      h.out.clear();
      while (h.vm.globals.get('time')! as double < to) {
        h
          ..run('time = time + 0.1')
          ..walk(0.1);
      }
      expect(h.log, isEmpty);
      return [...h.out];
    }

    test('is absent without the option', () {
      run('play("$scene")');
      expect(until(9), isEmpty);
    });

    test('catches the last prompt, whatever came before', () {
      run('options.golem = true play("$scene")');
      expect(until(2.5), isEmpty);
      expect(until(3), ['asks left']);
      run('answer()');
      expect(until(4), ['asks right']);
      run('answer()');
      expect(until(9), ['asks down', 'fails']);
      // The help with later prompts stays as it was.
      expect(run('rec(prefs["QTE - Failure Count"])'), ['1']);
    });

    test('fails once without an answer', () {
      run('options.golem = true play("$scene")');
      expect(until(9), ['asks left', 'fails']);
    });
  });
}
