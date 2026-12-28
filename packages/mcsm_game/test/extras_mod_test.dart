import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The Lua of Story Mode Extras over stand-ins for the functions of the game.
void main() {
  late Harness h;

  /// Runs the mod's file [name] as `Mod.Require` does.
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
    h = Harness();
    h.run('''
      options, ticks = {}, {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end,
        Option = function(id) return options[id] == true end }
      function tick() for _, f in ipairs(ticks) do f() end end
    ''');
  });

  test('every extra is off until the player turns it on', () {
    final dir = Directory('${mcsmRepo()}/mods/extras');
    final mod = PlayerMods.read(dir.path);
    expect(mod.problem, isNull);
    for (final MapEntry(:key, :value) in mod.options.entries) {
      expect(value, false, reason: key);
    }
    // The scripts ask for options that exist.
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.lua')) continue;
      for (final m in RegExp(
        r'Mod\.Option\("(\w+)"\)',
      ).allMatches(f.readAsStringSync())) {
        expect(mod.options, contains(m[1]), reason: f.path);
      }
    }
  });

  test('a peek takes half its time', () {
    h.run('''
      speeds, peeking = { ["Peek - Speed Reverse Up"] = 1.5 }, false
      function AgentGetProperty(_, k) return speeds[k] or 1 end
      function AgentSetProperty(_, k, v) speeds[k] = v end
      function Game_ModeIsOnStack() return peeking end
      function Peek_Enter() peeking = true end
      function Peek_Exit() peeking, speeds = false, { ["Peek - Speed Reverse Up"] = 1.5 } end
      function show()
        rec(AgentGetProperty("", "Peek - Speed Forward Left"), AgentGetProperty("", "Peek - Speed Reverse Up"))
      end
    ''');
    extra('peek.lua');
    expect(run('Peek_Enter() show() Peek_Exit()'), ['1 1.5']);
    expect(
      run(
        'options.quick_peeks = true Peek_Enter() Peek_Enter() show() '
        'Peek_Exit() show()',
      ),
      ['2 3', '1 1.5'],
    );
  });

  test('charged creepers burst larger while the option is on', () {
    h.run('''
      scales = {}
      function scene()
        scales = { fxg_explosionCreeper = 1.5, Creeper01 = -1 }
      end
      function AgentExists(n) return scales[n] ~= nil end
      function AgentGetProperty(n) return scales[n] end
      function AgentSetProperty(n, _, v) scales[n] = v end
      function show() tick() rec(scales.fxg_explosionCreeper, scales.Creeper01) end
      function set(v) options.charged_creepers = v end
    ''');
    extra('s2/scripts/BeaconTownOutskirts.lua');
    expect(run('scene() show()'), ['1.5 -1']);
    expect(run('set(true) show() show()'), ['3.75 2.5', '3.75 2.5']);
    expect(run('set(false) show()'), ['1.5 -1']);
    // The scene is loaded again with the option on.
    expect(run('set(true) show() scales = {} tick() scene() show()'), [
      '3.75 2.5',
      '3.75 2.5',
    ]);
  });
}
