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
        function Vector() end
        function Game_GetScene() end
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
      expect(run('at(1.76) at(1.8) at(4.1) at(4.2)'), ['holds', 'lets go']);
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
}
