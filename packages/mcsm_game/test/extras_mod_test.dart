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
    h.run('files = {}');
    for (final f in Directory('${mcsmRepo()}/mods/extras').listSync()) {
      if (f is! File || !f.path.endsWith('.lua')) continue;
      h.vm.globals.set('source', f.readAsStringSync());
      h.run('files["${f.uri.pathSegments.last}"] = source');
    }
    h.run('''
      options, ticks = {}, {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end,
        Require = function(name)
          return assert(load(files[name], "=" .. name))(nil, Mod)
        end,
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

  test('the effects of a scene are stronger while their option is on', () {
    h.run('''
      const = {
        fxg_explosionCreeper = { ["Emitters - Effect Scale"] = 1.5 },
        Creeper01 = { ["Emitters - Effect Scale"] = -1 },
        SpiderCreeper01 = { ["Emitters - Effect Scale"] = -1, ["Emitters - Max Particles"] = -1 },
      }
      function scene()
        agents = {}
        for n, p in pairs(const) do
          agents[n] = {}
          for k, v in pairs(p) do agents[n][k] = v end
        end
      end
      agents = {}
      function AgentExists(n) return agents[n] ~= nil end
      function AgentGetProperty(n, k) return agents[n][k] end
      function AgentSetProperty(n, k, v) agents[n][k] = v end
      function show()
        tick()
        local spider = agents.SpiderCreeper01
        rec(agents.fxg_explosionCreeper["Emitters - Effect Scale"], agents.Creeper01["Emitters - Effect Scale"],
          spider["Emitters - Effect Scale"], spider["Emitters - Max Particles"])
      end
      function set(k, v) options[k] = v end
    ''');
    extra('s2/scripts/BeaconTownOutskirts.lua');
    extra('s2/scripts/PrisonMaze.lua');
    // The scripts run before their scenes open.
    expect(run('tick() scene() show()'), ['1.5 -1 -1 -1']);
    expect(run('set("charged_creepers", true) show() show()'), [
      '3.75 2.5 -1 -1',
      '3.75 2.5 -1 -1',
    ]);
    expect(run('set("maze_smoke", true) show()'), ['3.75 2.5 1.5 45']);
    expect(run('set("charged_creepers", false) show()'), ['1.5 -1 1.5 45']);
    // The scene is loaded again with the option on.
    expect(run('agents = {} tick() scene() show()'), ['1.5 -1 1.5 45']);
  });

  test('a block of the wall in Ride C leaves chips as it breaks', () {
    h.run('''
      agents, hidden = {}, {}
      for c in ("ABCDEFGHIJKLMN"):gmatch(".") do agents["obj_ironBreakable" .. c .. "RideC"] = {} end
      function AgentExists(n) return agents[n] ~= nil end
      function AgentFind(n) return n end
      function AgentGetWorldPos(n) return "at " .. n end
      function AgentIsHidden(n) return hidden[n] == true end
      function AgentCreate(n, prop, pos) agents[n] = { pos = pos } end
      function AgentSetProperty(n, k, v) agents[n][k] = v end
      function Vector() end
      function show()
        tick()
        local a, b = agents.fx_extraChipsA or {}, agents.fx_extraChipsB or {}
        rec(a.pos, a["Emitter - Enabled"], b["Emitter - Enabled"])
      end
      function hide(v) hidden.obj_ironBreakableARideC = v end
    ''');
    extra('s2/scripts/WonderlandRideC.lua');
    expect(run('show() hide(true) show() hide(false)'), [
      'nil nil nil',
      'nil nil nil',
    ]);
    const at = 'at obj_ironBreakableARideC';
    expect(run('options.iron_chips = true show() hide(true) show() show()'), [
      '$at nil nil',
      '$at true nil',
      '$at true nil',
    ]);
    // The struggle runs backwards, and the block breaks again.
    expect(run('hide(false) show() hide(true) show()'), [
      '$at false nil',
      '$at true nil',
    ]);
  });

  test('the inventory of Beacon Town shows the pickaxe and the sword', () {
    h.run('''
      kText, kTextNode = "Text String", "Node"
      eModeFreeBuild, eModeCrafting = "build", "crafting"
      agents = { logic_inventory = { Egg = 0 }, ui_inventory_text = {}, ["adv_beaconTown.scene"] = {} }
      items, modes, play, callbacks = {}, {}, true, {}
      function AgentExists(n) return agents[n] ~= nil end
      function AgentGetProperties(n) return agents[n] end
      AgentGetRuntimeProperties = AgentGetProperties
      function PropertyExists(p, k) return p[k] ~= nil end
      function PropertyCreate(p, k, _, v) p[k] = v end
      function PropertySet(p, k, v) p[k] = v end
      function PropertyRemove(p, k) p[k] = nil end
      function PropertyAddKeyCallback(_, _, f) onNode = f end
      function Game_ModeIsOnStack(m) return modes[m] == true end
      function Game_IsPlayMode() return play end
      function Inventory_GetItemFromName(k) return items[k] end
      function Inventory_InitItem(k) items[k] = {} end
      function Inventory_HasItem(k) return agents.logic_inventory[k] > 0 end
      function Inventory_AddItem(k) agents.logic_inventory[k] = 1 end
      function Inventory_RemoveItem(k) agents.logic_inventory[k] = 0 end
      function Crafting_Enter() rec("table", count()) end
      Callback_OnInventoryRefresh = { Add = function(_, f) refresh = f end }
      function count()
        local p = agents.logic_inventory
        return (p["Inventory - Diamond Pickaxe"] or 0) + (p["Inventory - Diamond Sword"] or 0)
      end
      function show() tick() rec(count()) end
      function list(n) local t = {} for i = 1, n do t[i] = i end refresh(t) end
    ''');
    extra('s2/scripts/BeaconTown.lua');
    expect(run('show() options.jesse_tools = true show()'), ['0', '2']);
    // An item can be placed in the table and in the build.
    expect(run('Crafting_Enter() show() modes.crafting = true show()'), [
      'table 0',
      '0',
      '0',
    ]);
    expect(run('modes = {} show() modes.build = true show()'), ['2', '0']);
    expect(run('modes = {} show() list(11) show() list(9) show()'), [
      '2',
      '0',
      '0',
    ]);
    expect(run('list(8) show() options.jesse_tools = false show()'), [
      '2',
      '0',
    ]);
    // The label is the tool's while its item has it.
    expect(
      run('''
        local label = agents.ui_inventory_text
        onNode(nil, "Inventory - Diamond Sword") rec(label[kText])
        onNode(nil, "Inventory - Egg") rec(label[kText])
      '''),
      ['Diamond Sword', 'nil'],
    );
  });
}
