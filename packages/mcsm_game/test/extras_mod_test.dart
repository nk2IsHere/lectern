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
      function Peek_Enter() peeking = not refused end
      function Peek_Exit() peeking, speeds = false, { ["Peek - Speed Reverse Up"] = 1.5 } end
      function show()
        rec(AgentGetProperty("", "Peek - Speed Forward Left"), AgentGetProperty("", "Peek - Speed Reverse Up"))
      end
    ''');
    extra('peek.lua');
    expect(run('Peek_Enter() show() Peek_Exit()'), ['1 1.5']);
    // The game refuses a place without the scene of a look.
    expect(
      run(
        'refused, options.quick_peeks = true, true Peek_Enter() Peek_Enter() '
        'refused = false show()',
      ),
      ['1 1.5'],
    );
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
      Callback_OnPostUpdate = { Add = function() end }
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

  test('the dropper of Ride B stands there but for one shot', () {
    h.run('''
      agents, own = { obj_hopper = {}, cam_cutsceneChore = {} }, {}
      function Vector(...) return { ... } end
      function Color(...) return { ... } end
      function AgentExists(n) return agents[n] ~= nil end
      function AgentGetScene() return "scene" end
      function AgentCreate(n, prop, at) agents[n] = { height = at[2], hidden = false } end
      function AgentDestroy(n) agents[n], own[n] = nil, nil end
      function AgentSetProperty(n, k, v) agents[n][k] = v end
      function AgentIsHidden(n) return agents[n].hidden end
      function AgentHide(n, hidden) agents[n].hidden = hidden end
      function AgentGetControllers(n) return n == "cam_cutsceneChore" and playing and { playing } or {} end
      function ControllerGetChore(c) return c[1] end
      function ControllerGetTime(c) return c[2] end
      function ResourceGetName(n) return n end
      function AgentGetTransientProperties(n) own[n] = own[n] or {} return own[n] end
      function PropertyIsLocal(p, k) return p[k] ~= nil end
      function PropertySet(p, k, v) p[k] = v end
      function PropertyCreate(p, k, _, v) p[k] = v end
      function PropertyRemove(p, k) p[k] = nil end
      Callback_OnPostUpdate = { Add = function(_, f) post = f end }
      function show(on, scene, second)
        options.dropper = on
        playing = scene and { "env_wonderLandRideB_use_arrows_" .. scene .. ".chore", second }
        post()
        local low, high = agents.obj_extraDropper, agents.obj_extraHopper
        rec(low and not low.hidden, high and not high.hidden and high.height - low.height,
          (own.obj_hopper or {})["D3D Mesh"] or "own", agents.light_extraDropper and
          own.light_extraDropper["EnvLight - Groups"] == 2 ^ low["Render EnvLight Group"])
      end
    ''');
    extra('s2/scripts/WonderlandRideB.lua');
    const away = 'nil nil own nil', there = 'true 1.5  true';
    const aside = 'false false own true';
    expect(run('show(false) show(true) show(true) show(false)'), [
      away,
      there,
      there,
      away,
    ]);
    // The camera stands beside the place at the end of both answers.
    expect(
      run(
        'show(true, 1, 1.5) show(true, 1, 1.6) show(true, 2, 3.4) '
        'show(true, 2, 3.5) show(true, 4, 1) show(true, 2, 3.5) show(false)',
      ),
      [there, aside, there, aside, there, aside, away],
    );
  });

  test('the falling blocks wait for the hit and go with their option', () {
    h.run('''
      agents, now, pieces = {}, 0, false
      function Vector(x, y, z) return { x = x, y = y, z = z } end
      -- An agent that goes keeps its name until the next frame.
      gone = {}
      function AgentExists(n) return agents[n] ~= nil and not gone[n] end
      function AgentCreate(n) if not agents[n] then agents[n] = {} end end
      function AgentDestroy(n) gone[n] = true end
      function AgentHide(n, hidden) agents[n].hidden = hidden end
      function AgentIsHidden(n) if n:find("reakable") then return pieces end return agents[n].hidden end
      function AgentSetWorldPos(n, at) agents[n].at = at end
      function AgentSetWorldRot() end
      function AgentSetProperty() end
      function AgentGetScene() return "scene" end
      function ShaderOverrideTexture() end
      function GetFrameTime() return 0.1 end
      function ResourceGetName(v) return v end
      function DlgExchangeGetChore(_, node) return node end
      function WaitForNextFrame() coroutine.yield() end
      threads, begins = {}, {}
      function ThreadStart(f, ...) threads[#threads + 1] = coroutine.create(f) assert(coroutine.resume(threads[#threads], ...)) end
      Callback_DialogOnExchangeBegin = { Add = function(_, f) begins[#begins + 1] = f end }
      posts = {}
      Callback_OnPostUpdate = { Add = function(_, f) posts[#posts + 1] = f end }
      function post() for _, f in ipairs(posts) do f() end end
      function scene(name)
        for _, f in ipairs(begins) do f("dialog", "env_beaconTownDamaged_fight_" .. name .. ".chore", 1) end
      end
      function frame(count)
        for _ = 1, count or 1 do
          for n in pairs(gone) do agents[n], gone[n] = nil, nil end
          for _, thread in ipairs({ table.unpack(threads) }) do
            if coroutine.status(thread) == "suspended" then assert(coroutine.resume(thread)) end
          end
          post()
        end
      end
      -- The blocks that are there, those that show and those on the ground.
      function see()
        local count, shown, low = 0, 0, 0
        for n, a in pairs(agents) do if not gone[n] then
          count = count + 1
          if not a.hidden then shown = shown + 1 end
          if a.at.y <= 2 then low = low + 1 end
        end end
        rec(count, shown, low)
      end
    ''');
    extra('s2/scripts/BeaconTownDamaged.lua');
    expect(run('scene("amb_roofSmash_1") frame(20) see()'), ['0 0 0']);
    h.run('options.falling_blocks = true');
    expect(
      run(
        'scene("amb_roofSmash_1") frame(20) see() pieces = true frame() see() '
        'frame(40) see()',
      ),
      ['47 0 0', '47 47 0', '47 47 47'],
    );
    // The same scene again, which the player skips after the hit.
    expect(
      run(
        'pieces = false scene("amb_roofSmash_1") frame(20) see() '
        'pieces = true frame(5) see() scene("cs_jesseRegroups_1") frame(3) see()',
      ),
      ['47 0 0', '47 47 0', '47 47 47'],
    );
    expect(run('options.falling_blocks = false frame(2) see()'), ['0 0 0']);
  });

  group('chips', () {
    setUp(() {
      h.run('''
        local vector = {}
        function Vector(x, y, z) return setmetatable({ x = x, y = y, z = z }, vector) end
        function vector.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
        function vector.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
        function vector.__mul(a, k) return Vector(a.x * k, a.y * k, a.z * k) end
        unpack = table.unpack
        agents, time, waits = {}, 0, {}
        function block(n)
          agents[n] = { pos = Vector(0, 5, 0), ["Extents Min"] = Vector(-0.5, 0, -0.5), ["Extents Max"] = Vector(0.5, 1, 0.5) }
        end
        function AgentExists(n) return agents[n] ~= nil end
        function AgentFind(n) return n end
        function AgentGetName(n) return n end
        function AgentGetProperty(n, k) return agents[n][k] end
        function AgentSetProperty(n, k, v) agents[n][k] = v end
        function AgentHide(n, v) agents[n].hidden = v end
        function AgentIsHidden(n) return agents[n].hidden == true end
        function AgentGetWorldRot() return Vector(0, 0, 0) end
        function AgentSetWorldRot() end
        function AgentSetWorldPos(n, pos) agents[n].pos = pos end
        function AgentLocalToWorld(n, at) return agents[n].pos + at end
        function AgentDuplicate(n, of)
          agents[n] = { pos = agents[of].pos, of = of, hidden = agents[of].hidden }
          return n
        end
        function AgentDestroy(n) agents[n] = nil end
        function GetFrameTime() return 0.05 end
        -- Threads that go on by a frame at each call of `frame`.
        local threads = {}
        function ThreadStart(f, ...)
          local thread = coroutine.create(f)
          threads[#threads + 1] = thread
          assert(coroutine.resume(thread, ...))
        end
        function WaitForNextFrame() coroutine.yield() end
        function frame()
          time = time + 0.05
          for _, thread in ipairs({ table.unpack(threads) }) do
            if coroutine.status(thread) == "suspended" then assert(coroutine.resume(thread)) end
          end
          tick()
        end
        -- The number of chips of a block, the lowest place of one and the mesh.
        function show(of)
          local count, low, mesh = 0, 9, nil
          for _, a in pairs(agents) do
            if a.of == of then count, low, mesh = count + 1, math.min(low, a.pos.y), a["D3D Mesh"] end
          end
          rec(count, count > 0 and low >= 5, mesh)
        end
      ''');
    });

    test('of a wall fall as Jesse breaks a block', () {
      h.run('''
        wall = {}
        for c in ("ABCDEFGHIJKLMN"):gmatch(".") do
          wall[#wall + 1] = "obj_ironBreakable" .. c .. "RideC"
          block(wall[#wall])
        end
        function hide(first, last, v) for i = first, last do agents[wall[i]].hidden = v end end
        function see() show(wall[1]) show(wall[2]) end
      ''');
      extra('s2/scripts/WonderlandRideC.lua');
      const none = '0 false nil';
      expect(run('frame() hide(1, 1, true) frame() hide(1, 1, false) see()'), [
        none,
        none,
      ]);
      expect(
        run(
          'options.block_chips = true frame() hide(1, 1, true) frame() see() '
          'for i = 1, 11 do frame() end see() for i = 1, 9 do frame() end see()',
        ),
        ['12 true nil', none, '8 false nil', none, none, none],
      );
      // The struggle runs backwards, and the block breaks again.
      expect(run('hide(1, 1, false) frame() hide(1, 1, true) frame() see()'), [
        '12 true nil',
        none,
      ]);
      // The scene cuts, and the whole wall is gone.
      expect(
        run('for i = 1, 20 do frame() end hide(1, 14, true) frame() see()'),
        [none, none],
      );
    });

    test('stand in no line', () {
      // Two values that go together have a correlation of 1 or -1.
      expect(
        run('''
          local spread, primes = Mod.Require("chips.lua").spread, { 2, 3, 5, 7, 11, 13, 17 }
          local most = 0
          for i = 1, #primes do
            for j = i + 1, #primes do
              local ab, aa, bb = 0, 0, 0
              for n = 1, 12 do
                local a, b = spread(n, primes[i]) - 0.5, spread(n, primes[j]) - 0.5
                ab, aa, bb = ab + a * b, aa + a * a, bb + b * b
              end
              most = math.max(most, math.abs(ab) / math.sqrt(aa * bb))
            end
          end
          rec(most < 0.8)
        '''),
        ['true'],
      );
    });

    test('of a scene come at their times', () {
      h.run('''
        block("sand") block("painting")
        function ResourceGetName(v) return v end
        function DlgExchangeGetChore() return "a.chore" end
        function DlgIsRunning() return time < 1 end
        function DlgGetCurPlaybackController() return "controller" end
        function ControllerGetChore() return "a.chore" end
        function ControllerGetTime() return time end
        Callback_DialogOnExchangeBegin = { Add = function(_, f) begin = f end }
        Mod.Require("chips.lua").scenes({ ["a.chore"] = {
          { 0.1, "sand" }, { 0.2, "painting", Mod.Require("chips.lua").kind({ count = 4, mesh = "wood" }) }, { 9, "sand" } } })
        function see() show("sand") show("painting") end
      ''');
      expect(run('begin() frame() frame() frame() see()'), [
        for (var i = 0; i < 2; i++) '0 false nil',
      ]);
      expect(
        run(
          'time, options.block_chips = 0, true begin() frame() see() frame() '
          'frame() see() frame() frame() see() for i = 1, 30 do frame() end see()',
        ),
        [
          '0 false nil', '0 false nil', //
          '12 true nil', '0 false nil',
          '12 false nil', '4 true wood',
          '0 false nil', '0 false nil',
        ],
      );
    });
  });

  test('the stand of the headset sounds while its option is on', () {
    h.run('''
      local waiting
      scene = "env_labMesaInterior_use_pressurePlate_3.chore"
      function ResourceGetName(v) return v end
      function DlgExchangeGetChore() return scene end
      function DlgIsRunning() return time < 6.3 end
      function DlgGetCurPlaybackController() return "controller" end
      function ControllerGetChore() return scene end
      function ControllerGetTime() return time end
      function WaitForNextFrame() time = time + 0.25 end
      function ThreadStart(f, ...) f(...) end
      function SoundPlayEventByName(name) rec(time, name:match("[^/]*\$")) end
      Callback_DialogOnExchangeBegin = { Add = function(_, f) begin = f end }
      Callback_OnPostUpdate = { Add = function() end }
    ''');
    extra('s1/scripts/LabMesaInterior.lua');
    expect(run('time = 0 begin()'), isEmpty);
    // The dialog goes on before the last of the three.
    expect(run('options.headset_sounds, time = true, 0 begin()'), [
      '4.75 sfx_headset_piston_hvy_swtnr_01',
      '6 sfx_headset_piston_lite_swtnr_01',
    ]);
  });

  test('Jesse looks into the camera until the cut and is as before then', () {
    h.run('''
      local vector = {}
      function Vector(x) return setmetatable({ x = x }, vector) end
      function vector.__add(a, b) return Vector(a.x + b.x) end
      function vector.__sub(a, b) return Vector(a.x - b.x) end
      function vector.__mul(a, k) return Vector(a.x * k) end
      scene, time, held = "env_beaconTownTwisted_return_cs_finalChoice_28.chore", 8.8, nil
      places = { obj_lookAtJesseEyes = Vector(0), cam_cutsceneChore = Vector(4) }
      clips, count, parent = {}, 0, "obj_lookAtJesse"
      function AgentExists(n) return places[n] ~= nil end
      function AgentCreate(n, _, at) places[n] = at end
      function AgentDestroy(n) places[n] = nil end
      function AgentAttach(_, to) parent = to end
      function AgentGetScene() return "scene" end
      function AgentGetWorldPos(n) return places[n] end
      function AgentSetWorldPos(n, at) places[n] = at end
      function AgentSetPos() end
      function PlayAnimation(_, file)
        -- The wink is a clip of another episode.
        if file:find("blinkRight") and not wink then return end
        count = count + 1
        clips[count] = 0
        return count
      end
      function ControllerSetContribution(c, part) clips[c] = part end
      function ControllerSetTimePercent(c, part) assert(part >= 0 and part <= 1) end
      function ControllerKill(c) clips[c] = nil end
      function ResourceGetName(v) return v end
      function DlgExchangeGetChore() return scene end
      function DlgIsRunning() return time < 9.4 end
      function DlgGetCurPlaybackController() return "controller" end
      function ControllerGetChore() return scene end
      function ControllerGetTime() return time end
      function ControllerGetLength() return 9.38 end
      function ControllerPause(c) if c == "controller" then held = true end end
      function ControllerPlay() held = false end
      function GetFrameTime() return 0.1 end
      function WaitForNextFrame() coroutine.yield() end
      function Sleep(seconds) for _ = 1, seconds * 10 do coroutine.yield() end end
      threads, after = {}, {}
      function ThreadStart(f, ...)
        local thread = coroutine.create(f)
        threads[#threads + 1] = thread
        assert(coroutine.resume(thread, ...))
      end
      Callback_DialogOnExchangeBegin = {
        Add = function(_, f) begin = begin or f end, Remove = function() end }
      Callback_OnPostUpdate = {
        Add = function(_, f) after[#after + 1] = f end,
        Remove = function(_, f) assert(after[1] == f) after = {} end,
      }
      function frame()
        if not held then time = time + 0.1 end
        for _, thread in ipairs({ table.unpack(threads) }) do
          if coroutine.status(thread) == "suspended" then assert(coroutine.resume(thread)) end
        end
        for _, f in ipairs(after) do f() end
      end
      -- The parent of the eyes' target and the clips that count.
      function see(count)
        for _ = 1, count do frame() end
        local playing = 0
        for _, part in pairs(clips) do if part > 0 then playing = playing + 1 end end
        rec(parent, playing)
      end
    ''');
    extra('s2/scripts/BeaconTownTwisted.lua');
    const before = 'obj_lookAtJesse 0';
    expect(run('begin() see(3)'), [before]);
    const on = 'threads, options.camera_look, held = {}, true, nil ';
    // The breath and the head as it sinks come first. The turn, the tilt and
    // the four clips that lower the brows follow, then the left brow. The smile
    // takes the place of three of the four, and the wink comes last.
    expect(
      run(
        '$on wink, time = true, 8.65 begin() see(3) see(6) see(8) see(3) '
        'see(3)',
      ),
      [
        'obj_extraLook 2',
        'obj_extraLook 8',
        'obj_extraLook 9',
        'obj_extraLook 7',
        'obj_extraLook 11',
      ],
    );
    expect(run('see(20)'), [before]);
    // A game folder without Ep202 has no wink.
    expect(run('$on wink, time = nil, 8.65 begin() see(23) see(20)'), [
      'obj_extraLook 10',
      before,
    ]);
  });

  test('the plot of wheat is farmland while its option is on', () {
    h.run('''
      agents, exists = {}, false
      function AgentExists(n) return agents[n] ~= nil end
      function ResourceExists(n) return exists and n == "tile_dirtFarmlandA.d3dtx" end
      function AgentDuplicate(n) agents[n] = {} end
      function AgentDestroy(n) agents[n] = nil end
      function AgentSetProperty() end
      function AgentSetWorldRot() end
      function AgentHide() end
      function AgentSetWorldPos(n, at) agents[n].at = at end
      function ShaderOverrideAllTextures(n, texture) agents[n].texture = texture end
      function Vector(x, y, z) return { x = x, y = y, z = z } end
      function show()
        tick()
        local count, a = -1, nil
        for _ in pairs(agents) do count = count + 1 end
        a = agents.obj_extraFarmland_14 or { at = {} }
        rec(count, a.at.x, a.at.z, a.texture)
      end
    ''');
    extra('s1/scripts/SnowyVillage.lua');
    const none = '0 nil nil nil';
    expect(
      run('''
        options.farmland = true tick()
        agents.obj_stalksWheatA = {} show()
        exists = true show()
        options.farmland = false show()
      '''),
      // Before the scene opens, a game folder without Ep104 and one with it.
      [none, '15 46.5 -11.5 tile_dirtFarmlandA.d3dtx', none],
    );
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
