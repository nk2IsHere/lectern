import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The Lua of Original Game Fixes that corrects the reticle, the inventory,
/// crafting and the free build, over stand-ins for the functions of the game.
void main() {
  late Harness h;

  /// Runs the mod's file [name] as `Mod.Require` does.
  void fix(String name) {
    h.vm.globals.set(
      'source',
      File('${mcsmRepo()}/mods/fixes/$name').readAsStringSync(),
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
      ticks, now = {}, 0
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end, Require = requireOf("fixes") }
      function tick(seconds)
        now = now + (seconds or 0)
        for _, f in ipairs(ticks) do f() end
      end
      function GetTotalTime() return now end
      function EnginePostUpdate() end
      function Vector(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
      agents, hidden = {}, {}
      function AgentExists(a) return agents[a] ~= nil end
      function AgentIsHidden(a) return hidden[a] == true end
      function AgentFind(a) return agents[a] end
      function AgentGetName(a) return a.name or a end
      function AgentGetProperty(a, k) return agents[a][k] end
      function AgentSetProperty(a, k, v) agents[a][k] = v end
      function ControllerKill() end
      function Input_UseTouch() return false end
      function Input_UseCursor() return true end
    ''');
  });

  test('one verb of Season One is lit at a time', () {
    h.run('''
      under = "ui_reticle_icon1"
      function ReticleController_GetScreenPos() end
      function AgentAtLogicalScreenPos() return under end
      agents.ui_reticle_icon1 = { ["Text Color"] = { b = 1 } }
      agents.ui_reticle_icon4 = { ["Text Color"] = { b = 1 } }
      function ChorePlayOnAgent(chore, a)
        agents[a]["Text Color"] = { b = chore == "ui_reticle_iconSelect.chore" and 0.5 or 1 }
      end
      -- The game lights the verb under the pointer and forgets the other one.
      function point(at)
        under = at
        if at then ChorePlayOnAgent("ui_reticle_iconSelect.chore", at) end
        EnginePostUpdate()
        rec(agents.ui_reticle_icon1["Text Color"].b, agents.ui_reticle_icon4["Text Color"].b)
      end
    ''');
    const moves =
        'point("ui_reticle_icon1") point("ui_reticle_icon4") '
        'point("ui_reticle_icon1")';
    expect(run(moves), ['0.5 1', '0.5 0.5', '0.5 0.5']);
    fix('reticle_s1.lua');
    expect(run(moves), ['0.5 1', '1 0.5', '0.5 1']);
  });

  group('the reticle of Season Two', () {
    setUp(() {
      h.run('''
        combat, selected = false, "horse"
        kExtentsMin, kExtentsMax = "min", "max"
        function Reticle_IsCombatMode() return combat end
        function Reticle_GetSelectedAgent() return selected end
        function TextGetWorldExtents() return Vector(0, 0), Vector(1, 0) end
        function ControllerSetSoundVolume(_, v) rec("volume", v) end
        function ChoreGoToPauseAndKill(chore, share, _, a) rec(chore, share, a) end
        function ChorePlayOnAgent(chore, a)
          rec(chore, a)
          agents[a]["Text Color"] = { r = 0, g = 0, b = 0 }
        end
        agents.ui_reticle_textNoun = { ["Text String"] = "Alcove", ["Text Alpha Multiply"] = 1,
          ["Render Constant Alpha"] = 1 }
        noun = agents.ui_reticle_textNoun
        function box() EnginePostUpdate() rec(noun["Render Constant Alpha"]) end
      ''');
      fix('reticle_s2.lua');
    });

    test('takes the box of a name away with the name', () {
      expect(
        run('''
          box()
          noun["Text Alpha Multiply"] = 0.2 box()
          noun["Text Alpha Multiply"] = 0 box()
          noun["Text Alpha Multiply"] = 0.5 box()
          noun["Text String"] = "" box()
        '''),
        ['1', '1', '0', '1', '0'],
      );
    });

    test('lights a single verb, and only that', () {
      h.run('''
        for i = 1, 2 do
          agents["ui_reticle_icon" .. i] = { min = Vector(-1), max = Vector(3),
            ["Text Color"] = { r = 1, g = 1, b = 1 } }
        end
      ''');
      expect(run('EnginePostUpdate()'), isEmpty);
      expect(
        run('hidden.ui_reticle_icon2 = true combat = true EnginePostUpdate()'),
        isEmpty,
      );
      expect(run('combat = false EnginePostUpdate() EnginePostUpdate()'), [
        'ui_reticle_iconSelect.chore ui_reticle_icon1',
        'volume 0',
        'ui_reticle_verbBackingLength 0.25 ui_reticle_icon1',
      ]);
    });
  });

  test('a new item shows again after a scene cut its time short', () {
    h.run('''
      agents.logic_inventory = { ["Inventory - Time Out"] = true }
      agents.ui_inventory_icon1 = {}
      hidden.ui_inventory_icon1 = true
      play = true
      function Game_IsPlayMode() return play end
      function Inventory_Show() end
      function Inventory_Hide() hidden.ui_inventory_icon1 = true end
      function Inventory_EnableTimeOut(on)
        agents.logic_inventory["Inventory - Time Out"] = on
        rec("time out", tostring(on))
      end
      function scene()
        play = false Inventory_Hide() tick()
        play = true Inventory_Show() tick() tick() tick()
      end
    ''');
    fix('s2/scripts/Inventory.lua');
    // Nothing was open.
    expect(run('scene()'), isEmpty);
    expect(run('hidden.ui_inventory_icon1 = false scene()'), [
      'time out false',
      'time out true',
    ]);
    expect(run('scene()'), isEmpty);
  });

  test('the items of the crafting table have sizes that fit each other', () {
    h.run('''
      crafting = true
      function Game_ModeIsOnStack() return crafting end
      function ResourceGetName(r) return r end
      agents.obj_craftingCubeTop = { ["Render Global Scale"] = 0.2 }
      agents.ui_crafting_objConfirm = { ["Render Global Scale"] = 2 }
      function put(agent, item)
        agents[agent]["D3D Mesh"] = item and "obj_" .. item .. "Crafting201.d3dmesh"
        tick()
        rec(string.format("%.2f", agents[agent]["Render Global Scale"]))
      end
    ''');
    fix('s2/scripts/Crafting.lua');
    expect(
      run('''
        put("obj_craftingCubeTop", "wheat") put("obj_craftingCubeTop", "egg")
        put("obj_craftingCubeTop", nil) put("ui_crafting_objConfirm", "cake")
      '''),
      ['0.20', '0.40', '0.20', '1.50'],
    );
  });

  test('the Exit button of the free build answers the pointer', () {
    h.run('''
      button = "ui_freeBuild_backOutButton"
      agents[button] = { ["Render Global Scale"] = 2 }
      function Build_OnRollOn() end
      function Build_OnRollOff() end
      function Build_OnComplete() end
      function EngineAddOnAgentSetupCallback() end
      function Notification_ShowTutorial() end
      function size() rec(string.format("%.2f", agents[button]["Render Global Scale"])) end
    ''');
    fix('s2/scripts/Build.lua');
    expect(
      run('''
        Build_OnRollOn({ agent = "ui_inventory_icon1" }) tick() size()
        Build_OnRollOn({ agent = button }) tick() size()
        Build_OnRollOff({ agent = button }) tick() size()
      '''),
      ['2.00', '2.30', '2.00'],
    );
    // It swells while the tutorial asks for it.
    expect(
      run('''
        Notification_ShowTutorial("tut_freebuild1", 0.2, 6) tick(0.4) size()
        Notification_ShowTutorial("tut_freebuild3", 0.2, 6) tick(0.8) size() tick(0.4) size()
        tick(6) size()
      '''),
      ['2.00', '2.24', '2.00', '2.00'],
    );
  });
}
