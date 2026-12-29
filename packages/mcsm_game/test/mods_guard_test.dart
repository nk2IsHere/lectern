import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// No Lua of the mods that come with Lectern ends the game's own work. Each
/// file runs over stand-ins for all functions of the game. Then every
/// stand-in fails but those that the file replaced, and the replaced ones
/// have to be called in any case.
void main() {
  for (final mod in ['fixes', 'extras', 'combat']) {
    final dir = Directory('${mcsmRepo()}/mods/$mod');
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.lua')) continue;
      final name = f.path.substring(dir.path.length + 1).replaceAll(r'\', '/');
      if (!name.contains('/scripts/')) continue;
      test('an error in $mod/$name leaves the game alone', () {
        final h = Harness()..bindMods();
        h.run(_game);
        h.run(
          'Mod = { EveryTick = function() rec("tick ok") end, Get = function() end, '
          'Set = function() end, Option = function() return true end, '
          'Require = requireOf("$mod", "${name.split('/').first}") }',
        );
        h.run('file = "$name" $_check');
        // The guard raises each error once more, for the log.
        expect(h.log.where((l) => !l.contains('/guard.lua:')), isEmpty);
        expect(h.out, isNotEmpty, reason: 'the file adds nothing');
        expect(
          h.out.where((l) => !l.endsWith(' ok') && !_replaced.contains(l)),
          isEmpty,
        );
      });
    }
  }

  // Any mod can ask the game something in each frame, as the dialog log does.
  // A question that a file of ours answers itself could tell it something wrong
  // by that, or change what the game does.
  test('no mod that comes with Lectern takes the place of a question', () {
    final question = RegExp(
      r'_G(?:\.|\[")(\w*(?:^|_|[a-z])(?:Get|Is|Has|Can|Find)[A-Z]\w*)"?\]?\s*=[^=]',
    );
    final found = <String>[];
    for (final f in Directory(
      '${mcsmRepo()}/mods',
    ).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.lua')) continue;
      for (final m in question.allMatches(f.readAsStringSync())) {
        found.add('${f.path}: ${m[1]}');
      }
    }
    expect(found, isEmpty);
    expect(question.hasMatch('_G.Subtitle_GetCurrentID = function()'), isTrue);
    expect(question.hasMatch('_G.Dialog_ActivateChoice = noted('), isFalse);
  });

  test('an error is raised once, and the value of a function comes back', () {
    final h = Harness()..bindMods();
    h.run('''
      Mod = {}
      Mod.Require = requireOf("fixes")
      local guard = Mod.Require("guard.lua")
      local bad = guard(function() assert(false, "fails: here") end)
      rec(guard(function(a, b) return a + b end)(1, 2), tostring(bad()), tostring(bad()))
    ''');
    expect(h.out, ['3 nil nil']);
    expect(h.log.single, endsWith('fails: here'));
  });

  test('the mods have the same guard', () {
    String guard(String mod) =>
        File('${mcsmRepo()}/mods/$mod/guard.lua').readAsStringSync();
    expect(guard('extras'), guard('fixes'));
    expect(guard('combat'), guard('fixes'));
  });
}

/// The functions of the game that a file takes the place of.
const _replaced = [
  'RivalTown_MonitorWalkboxes is not called',
  // The combat mod moves the fighters of its fights and begins their attacks.
  'CombatCharacter_UpdateMovement is not called',
  'CombatCharacter_Attack is not called',
];

/// The stand-ins. An unknown global is a function that gives an empty table,
/// a `Callback_` with its list, or a constant.
const _game = '''
  -- The calls of the combat mod's code, while no fight of it runs.
  FreeCombat = setmetatable({}, { __index = function(_, name)
    return function() assert(not failing or name == "Active", "fails: " .. name) return false end
  end })
  added, stubs, called, failing = {}, {}, {}, false
  function EngineAddOnAgentSetupCallback(f) added[#added + 1] = f end
  function PropertyAddKeyCallback(_, _, f) added[#added + 1] = f end
  setmetatable(_G, { __index = function(_, name)
    local stub = stubs[name]
    if stub ~= nil then return stub end
    if name:find("^Callback_") then
      stub = { Add = function(_, f) added[#added + 1] = f end, Remove = function() end }
    elseif name:find("^k%u") or name:find("^eMode") then
      stub = name
    else
      stub = function()
        if failing and rawget(_G, name) == nil then assert(false, "fails: " .. name) end
        called[name] = true
        return {}
      end
    end
    stubs[name] = stub
    return stub
  end })
''';

/// Runs the file, then its hooks. The exe's `error` raises nothing, so the
/// stand-ins fail through `assert`. The value of a field that a stand-in for an
/// argument does not have is 0.
const _check = '''
  local before = {}
  for name in pairs(_G) do before[name] = true end
  Mod.Require(file)
  local hooks = {}
  for name, f in pairs(_G) do
    if not before[name] and type(f) == "function" then hooks[#hooks + 1] = name end
  end
  local function argument() return setmetatable({}, { __index = function() return 0 end }) end
  failing = true
  for _, name in ipairs(hooks) do
    called = {}
    local ok, why = pcall(rawget(_G, name), argument(), argument(), argument())
    rec(name, ok and (called[name] and "ok" or "is not called") or why)
  end
  for i, f in ipairs(added) do
    local ok, why = pcall(f, argument(), argument(), argument())
    rec("callback " .. i, ok and "ok" or why)
  end
''';
