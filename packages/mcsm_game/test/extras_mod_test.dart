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
    h = Harness()..bindMods();
    h.run('''
      options, ticks = {}, {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end,
        Require = requireOf("extras"),
        Option = function(id) return options[id] == true end }
      function tick() for _, f in ipairs(ticks) do f() end end
      function EngineAddOnAgentSetupCallback(f) setup = f end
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
        rec(agents.fxg_explosionCreeper["Emitters - Effect Scale"], agents.Creeper01["Emitters - Effect Scale"])
      end
      function set(k, v) options[k] = v end
    ''');
    extra('s2/scripts/BeaconTownOutskirts.lua');
    // The script runs before its scene opens.
    expect(run('tick() scene() show()'), ['1.5 -1']);
    expect(run('set("charged_creepers", true) show() show()'), [
      '3.75 2.5',
      '3.75 2.5',
    ]);
    // The scene is loaded again with the option on.
    expect(run('agents = {} tick() scene() show()'), ['3.75 2.5']);
    expect(run('set("charged_creepers", false) show()'), ['1.5 -1']);
  });

  test('the button of Ride B is of wood while its option is on', () {
    h.run('''
      props, exists = {}, false
      function AgentExists() return true end
      function ResourceExists(n) return exists and n == "obj_buttonWood201.d3dmesh" end
      function AgentGetTransientProperties() return props end
      function PropertyIsLocal(p, k) return p[k] ~= nil end
      function PropertySet(p, k, v) p[k] = v end
      function PropertyRemove(p, k) p[k] = nil end
      function show() tick() rec(props["D3D Mesh"]) end
    ''');
    extra('s2/scripts/WonderlandRideB.lua');
    expect(
      run(
        'show() options.wooden_button = true show() exists = true show() '
        'options.wooden_button = false show()',
      ),
      // A game folder without Ep203 has no wooden button.
      ['nil', 'nil', 'obj_buttonWood201.d3dmesh', 'nil'],
    );
  });

  group('chips', () {
    const on = 'Emitter - Enabled', sprites = 'Emitter - Sprite Animations';

    setUp(() {
      h.run('''
        -- An agent has the values of its scene, and own ones that count above them.
        agents, hidden, places = {}, {}, {}
        local function own(n) return agents[n].own end
        function AgentExists(n) return agents[n] ~= nil end
        function AgentFind(n) return n end
        function AgentGetScene() return "scene" end
        function AgentGetWorldPos(n) return "at " .. n end
        function AgentSetWorldPos(n, pos) agents[n].pos = pos end
        function AgentGetProperty(n, k) return agents[n][k] end
        function AgentIsHidden(n) return hidden[n] == true end
        function AgentCreate(n, prop, pos) agents[n] = { own = {}, prop = prop, pos = pos } end
        AgentGetTransientProperties = own
        function PropertySet(p, k, v) p[k] = v end
        function PropertyGet(p, k) return p[k] end
        function PropertyIsLocal(p, k) return p[k] ~= nil end
        function PropertyRemove(p, k) p[k] = nil end
        function PropertyCreate(p, k) p[k] = {} end
        function ContainerInsertElement(list, v) list[#list + 1] = v end
        function Vector() end
        function Color(r, g, b) return ("%.2f %.2f %.2f"):format(r, g, b) end
        function show(n)
          local a = agents[n] or { own = {} }
          rec(a.pos, a.own["$on"], (a.own["$sprites"] or {})[1], a.own["Emitter - Global Tint"])
        end
      ''');
    });

    test('of a wall start as Jesse breaks a block', () {
      h.run('''
        for c in ("ABCDEFGHIJKLMN"):gmatch(".") do agents["obj_ironBreakable" .. c .. "RideC"] = {} end
        a, b = "obj_ironBreakableARideC", "obj_ironBreakableBRideC"
        function see() tick() show("fx_extraChips_" .. a) show("fx_extraChips_" .. b) end
      ''');
      extra('s2/scripts/WonderlandRideC.lua');
      const none = 'nil nil nil nil';
      expect(run('see() hidden[a] = true see() hidden[a] = false'), [
        for (var i = 0; i < 4; i++) none,
      ]);
      const first = 'at obj_ironBreakableARideC';
      const second = 'at obj_ironBreakableBRideC';
      expect(
        run('options.block_chips = true see() hidden[a] = true see() see()'),
        [
          for (final broken in [false, true, true]) ...[
            '$first $broken nil nil',
            '$second false nil nil',
          ],
        ],
      );
      // The struggle runs backwards, and the block breaks again.
      expect(run('hidden[a] = false see() hidden[a] = true see()'), [
        '$first false nil nil',
        '$second false nil nil',
        '$first true nil nil',
        '$second false nil nil',
      ]);
      // The scene cuts, and the whole wall is gone.
      expect(
        run('''
          for n in pairs(agents) do hidden[n] = false end tick()
          for n in pairs(agents) do hidden[n] = true end see()
        '''),
        ['$first false nil nil', '$second false nil nil'],
      );
    });

    test('of a scene come at their times and give its emitter back', () {
      h.run('''
        frames, time = {}, 0
        agents.block, agents.dirt, agents.fx = {}, {}, { own = {} }
        function ResourceGetName(v) return v end
        function DlgExchangeGetChore() return "a.chore" end
        function DlgIsRunning() return time < 5 end
        function DlgGetCurPlaybackController() return "controller" end
        function ControllerGetChore() return "a.chore" end
        function ControllerGetTime() return time end
        function see(name) rec(("%.2f"):format(time)) show(name) end
        function WaitForNextFrame() time = time + 0.25 end
        function Sleep() rec("sleep") show("fx") end
        function ThreadStart(f, ...) f(...) end
        Callback_DialogOnExchangeBegin = { Add = function(_, f) begin = f end }
        local set = PropertySet
        function PropertySet(p, k, v)
          set(p, k, v)
          if k == "$on" and v then rec(("%.2f"):format(time)) end
        end
        Mod.Require("chips.lua").scenes({ ["a.chore"] = {
          { 1, "block", "sand", "fx" }, { 2.1, "dirt", "dirt" }, { 9, "block", "sand", "fx" } } })
      ''');
      expect(run('begin() show("fx")'), ['nil nil nil nil']);
      expect(
        run(
          'options.block_chips = true begin() show("fx") '
          'show("fx_extraChips_dirt")',
        ),
        [
          '1.25',
          '2.50',
          'sleep',
          'at block true nil 0.93 0.86 0.64',
          'at block nil nil nil',
          'at dirt true dirt nil',
        ],
      );
    });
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

  group('the free builds', () {
    setUp(() {
      h.run('''
        function Vector(x, y, z) return { x = x, y = y, z = z } end
        function PropertyHasGlobal(p, k) return p[k] == true end
        function PropertyAddKeyCallback(p, k, f) p.keys[k] = f end
        function PropertyExists(p, k) return p[k] ~= nil end
        function PropertyGet(p, k) return p[k] end
        function AgentGetName(a) return a.name end
        function AgentGetChildren(a) return a.children end
        function AgentExists(n) return agents[n] ~= nil end
        function AgentGetProperty(a, k) return a.mProps[k] end
        function AgentSetProperty(a, k, v) a.mProps[k] = v end
        function AgentGetPos(a) return Vector(a.pos.x, a.pos.y, a.pos.z) end
        function AgentSetPos(a, v) a.pos = v end
        function AgentHide(n, v) hidden[n] = v end
        function SaveLoad_GetSlotValue(n) return saves[n] end
        agents, hidden, saves = {}, {}, {}
        function build(name)
          local a = { name = name, pos = Vector(0, 1, 0), children = {},
            mProps = { ["freeBuild.prop"] = true, keys = {}, ["Free Build - Dimensions"] = Vector(7, 7, 7) } }
          setup(a)
          return a
        end
        function key(a, k, v) a.mProps.keys["Free Build - " .. k](k, v) end
        function show(a) local d = a.mProps["Free Build - Dimensions"] rec(d.x, d.y, d.z, a.pos.y) end
        block = { mProps = { ["build_renderable.prop"] = true } }
      ''');
      extra('s2/scripts/Build.lua');
    });

    test('the grid of Fred\'s head is larger, and keeps its size', () {
      expect(
        run('''
          local a = build("freeBuild_fredHead")
          key(a, "Active", true) show(a)
          options.bigger_head = true
          key(a, "Active", true) show(a)
          -- The size of a build that has blocks holds.
          a.children = { block } options.bigger_head = false
          key(a, "Active", true) show(a)
        '''),
        ['7 7 7 1', '9 7 9 1', '9 7 9 1'],
      );
      // A Continue has the size of the saved build, whatever the option is.
      expect(
        run('''
          local a = build("freeBuild_fredHead")
          key(a, "Load", true) show(a)
          saves.freeBuild_fredHead = { ["Free Build - Dimensions"] = Vector(9, 7, 9) }
          key(a, "Load", false) show(a)
          key(a, "Load", true) show(a)
        '''),
        ['7 7 7 1', '7 7 7 1', '9 7 9 1'],
      );
    });

    test('the statue stands on the ground in its own town alone', () {
      const lua = '''
        local a = build("obj_freebuild_statue")
        key(a, "Active", true) show(a)
        options.statue_on_ground = true
        key(a, "Active", false) show(a)
        key(a, "Active", true) key(a, "Load", true) show(a) rec(hidden.obj_pedestalHouseSurfShop)
        options.statue_on_ground = false
        key(a, "Active", true) show(a) rec(hidden.obj_pedestalHouseSurfShop)
      ''';
      expect(run('agents.obj_pedestalHouseSurfShop = {} $lua'), [
        '7 7 7 1',
        '7 7 7 1',
        '7 7 7 1',
        'nil',
        '7 7 7 1',
        'nil',
      ]);
      expect(run('agents["adv_beaconTown.scene"] = {} $lua'), [
        '7 7 7 1',
        '7 7 7 1',
        '7 7 7 0',
        'true',
        '7 7 7 1',
        'false',
      ]);
    });

    test('the other builds stay as they are', () {
      expect(
        run('''
          local a = { name = "freeBuild_mushroom", mProps = { ["freeBuild.prop"] = true, keys = {} } }
          setup(a)
          rec(next(a.mProps.keys))
        '''),
        ['nil'],
      );
    });
  });

  test('a click on the weak spot counts beside the key', () {
    h.run('''
      agents, cursor, tired = {}, true, false
      function Vector() end
      function AgentGetName(a) return a.name end
      function AgentGetScene() end
      function AgentExists(n) return agents[n] ~= nil end
      function AgentCreate(n, prop) agents[n] = prop end
      function AgentAttach(n, to) rec(n, to) end
      function AgentSetPos() end
      function AgentSetProperty() end
      function PropertyAddKeyCallback(_, k, f) if k == "QTE Prompt - 3" then onPrompt = f end end
      function Input_UseCursor() return cursor end
      function QTE_PlayerSucks() return tired end
      function QTE_UI_ShowSuccess(_, action) rec("shows", action) end
      qte = { name = "quickTimeEvent", mProps = {} }
      function beat(fails, value)
        qte.mProps = { ["QTE - On Failure Play Dialog"] = fails, ["QTE Prompt - 3"] = value }
        onPrompt("QTE Prompt - 3", value)
        rec(qte.mProps["QTE Prompt - 3"])
      end
    ''');
    extra('weak_spot.lua');
    run('setup(qte)');
    const jump = 'beat("cs_failGhastParkour", "a")';
    expect(run(jump), ['a']);
    expect(run('options.weak_spot = true $jump'), ['a']);
    expect(run('agents.SuperGhast = "" $jump $jump'), [
      'obj_extraWeakSpot SuperGhast',
      'obj_extraWeakSpot,a',
      'obj_extraWeakSpot,a',
    ]);
    // Another beat, a controller, and the help after three failures.
    expect(run('beat("cs_failBringItDownJesse", "a")'), ['a']);
    expect(run('cursor = false $jump cursor = true'), ['a']);
    expect(run('tired = true $jump'), ['a']);
    expect(
      run(
        'QTE_UI_ShowSuccess(qte, "obj_extraweakspot") QTE_UI_ShowSuccess(qte, "b")',
      ),
      ['shows a', 'shows b'],
    );
  });
}
