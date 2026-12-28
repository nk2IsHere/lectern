import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The Lua of Original Game Fixes that corrects the controls, over stand-ins
/// for the functions of the game.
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
      ticks = {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end, Require = requireOf("fixes") }
      function Vector(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
    ''');
  });

  test('the walk rests during a climb and goes on with the held key', () {
    h.run('''
      local dir, active = Vector(), false
      function DirectControl_SetJoystickDirection(d) dir = d end
      function DirectControl_SetDPadDirection(d) DirectControl_SetJoystickDirection(d) end
      function ChoredMovement_IsActive() return active end
      function ChoredMovement_Activate(on) active = on end
      function show() rec(dir.x, dir.y) end
    ''');
    fix('climb.lua');
    // The game changes one vector with each key and gives it to the walk.
    expect(
      run('''
        keys = Vector(0, 1)
        DirectControl_SetDPadDirection(keys)
        show()
        ChoredMovement_Activate(true)
        show()
        keys.x = 1
        show()
        ChoredMovement_Activate(false)
        show()
      '''),
      ['0 1', '0 0', '0 0', '1 1'],
    );
    expect(
      run('''
        DirectControl_SetJoystickDirection(Vector(0, 0.5))
        ChoredMovement_Activate(true)
        ChoredMovement_Activate(false)
        show()
      '''),
      ['0 0.5'],
    );
  });

  group('a direction held on a path', () {
    setUp(() {
      // The game's own rule: 55 degrees around the direction of the path.
      h.run('''
        local stick, move = Vector(), 0
        path, camera = 0, 0
        axisAgent = ""
        function Game_GetPlayer() return "Jesse" end
        function AgentGetCamera() return "camera" end
        function AgentExists(a) return a ~= "" end
        function AgentGetProperty() return axisAgent end
        local yaw = { Jesse = function() return path end, camera = function() return camera end,
          axis = function() return 180 end }
        function AgentGetForwardVec(a)
          local y = math.rad(yaw[a]())
          return Vector(math.sin(y), 0, math.cos(y))
        end
        function AgentGetRightVec(a)
          local y = math.rad(yaw[a]())
          return Vector(-math.cos(y), 0, math.sin(y))
        end
        function ChoredMovement_Start() end
        function ChoredMovement_IsActive() return true end
        function ChoredMovement_GetMoveDir() return move end
        function ChoredMovement_SetJoystickDirection(d) stick = d end
        function frame(p, c)
          path, camera = p, c
          for _, f in ipairs(ticks) do f() end
          move = 0
          if stick.x * stick.x + stick.y * stick.y >= 0.25 then
            local r, f = AgentGetRightVec("camera"), AgentGetForwardVec("camera")
            local x, z = r.x * stick.x + f.x * stick.y, r.z * stick.x + f.z * stick.y
            local a = AgentGetForwardVec(axisAgent ~= "" and axisAgent or "Jesse")
            local cos = (x * a.x + z * a.z) / math.sqrt(x * x + z * z)
            move = cos > math.cos(math.rad(55)) and 1 or cos < -math.cos(math.rad(55)) and -1 or 0
          end
          rec(move)
        end
        function hold(x, y) ChoredMovement_SetJoystickDirection(Vector(x, y)) end
      ''');
    });

    const turn = '''
      hold(-1, 1)
      for _, p in ipairs{20, 20, 0, -20, -45, -70} do frame(p, 0) end
    ''';

    test('stops in the turn without the mod', () {
      expect(run(turn), ['1', '1', '1', '0', '0', '0']);
    });

    test('leads on through the turn', () {
      fix('path.lua');
      expect(run(turn), ['1', '1', '1', '1', '1', '1']);
      expect(run('hold(0, 0) frame(-70, 0)'), ['0']);
    });

    test('leads back as well, and by the axis of a climb', () {
      fix('path.lua');
      expect(run('hold(0, -1) for p = 0, 180, 45 do frame(p, 0) end'), [
        for (var i = 0; i < 5; i++) '-1',
      ]);
      expect(
        run(
          'ChoredMovement_Start() axisAgent = "axis" hold(0, -1) for c = 0, 180, 45 do '
          'frame(0, c) end',
        ),
        ['1', '1', '1', '1', '1'],
      );
    });

    test('is compared with the path again as the player changes it', () {
      fix('path.lua');
      run(turn);
      // Up alone is 70 degrees off now, and the stick back to the left leads
      // on. A small change of the stick is no new direction.
      expect(run('hold(0, 1) for i = 1, 4 do frame(-70, 0) end'), [
        for (var i = 0; i < 4; i++) '0',
      ]);
      expect(
        run(
          'hold(-0.1, 1) frame(0, 0) frame(0, 0) frame(0, 0) '
          'hold(0.1, 1) frame(-90, 0)',
        ),
        ['1', '1', '1', '1'],
      );
    });
  });

  group('on the screen', () {
    // A camera at the origin that looks along z. Its right is at -x.
    setUp(() {
      h.run('''
        agents, props, hidden = {}, {}, {}
        function EnginePostUpdate() end
        function VectorDistance(a, b)
          return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
        end
        function AgentExists(a) return agents[a] ~= nil end
        function AgentIsHidden(a) return hidden[a] == true end
        function AgentGetCamera() return "camera" end
        function AgentGetProperty(a, k) return props[a] and props[a][k] end
        function AgentGetWorldPos(a)
          local p = agents[a]
          return Vector(p.x, p.y, p.z)
        end
        function AgentSetWorldPos(a, p) agents[a] = Vector(p.x, p.y, p.z) end
        function AgentWorldToLocal(_, p) return Vector(p.x, p.y, p.z) end
        AgentLocalToWorld = AgentWorldToLocal
        function CameraGetScreenPosFromWorldPos(_, p)
          return Vector(0.5 - p.x / p.z, 0.5 - p.y / p.z * 16 / 9, p.z)
        end
        function AgentGetScreenPos(a)
          return CameraGetScreenPosFromWorldPos("camera", agents[a])
        end
        AgentGetLogicalScreenPos = AgentGetScreenPos
        function show(a)
          local p = AgentGetScreenPos(a)
          rec(string.format("%.3f %.3f", p.x, p.y))
        end
      ''');
    });

    test('a prompt in the scene stays inside the frame while it is asked', () {
      h.run('''
        for _, n in ipairs{"QTE_UI_ShowPrompt", "QTE_UI_ShowTimedButton",
            "QTE_UI_ShowSuccess", "QTE_UI_ShowFailure",
            "QTE_UI_DoTimedButtonSuccess"} do
          _G[n] = function() end
        end
        function put(x, y, z)
          agents.ui_actionInWorld_b = Vector(x, y, z)
          agents.ui_actionInWorld_b_icon = Vector(x, y, z)
          EnginePostUpdate()
          show("ui_actionInWorld_b_icon")
        end
      ''');
      fix('prompts.lua');
      const at = 'put(-1, 0, 5) put(-2.4, 0, 5) put(-9, 5, 5)';
      // Without a prompt of a quick time event the agents stay in place.
      expect(run(at), ['0.700 0.500', '0.980 0.500', '2.300 -1.278']);
      // Half the prompt is 0.07 of the width and 0.124 of the height there.
      expect(
        run(
          'QTE_UI_ShowPrompt({ mProps = { ["QTE - UI Enable In-World"] '
          '= true } }, "b") $at',
        ),
        ['0.700 0.500', '0.910 0.500', '0.910 0.144'],
      );
      // The answered prompt stays until its chore lets go of it.
      expect(
        run(
          'QTE_UI_ShowSuccess({}, "b") put(-9, 5, 5) put(-90, 5, 100) '
          'put(-9, 5, 5)',
        ),
        ['0.910 0.144', '1.400 0.411', '2.300 -1.278'],
      );
    });

    for (final (season, texts) in [('two', true), ('one', false)]) {
      test('the verbs of Season $season stay inside the frame', () {
        h.run('''
          kExtentsMin, kExtentsMax = "min", "max"
          if $texts then
            function TextGetWorldExtents() return Vector(0, -0.2), Vector(1.35, 0.2) end
          end
          local function verb(name, x, y)
            agents[name] = Vector()
            props[name] = { ["Text Offset"] = Vector(0.75, 0, 0), ["Text String"] = name,
              min = Vector(-0.6, -0.4, 0), max = Vector(0.4, 0.4, 0) }
            return { name = name, x = x, y = y }
          end
          local verbs = { verb("ui_reticle_icon1", -0.5, 0.4), verb("ui_reticle_icon2", -0.5, -0.4),
            verb("ui_reticle_icon3", -9, 9) }
          hidden.ui_reticle_icon3 = true
          function AgentLocalToWorld(a, p)
            local at = agents[a]
            return Vector(at.x + p.x, at.y + p.y, at.z + p.z)
          end
          function AgentSetWorldPosFromLogicalScreenPos(a, p)
            agents[a] = Vector((0.5 - p.x) * 20, (0.5 - p.y) * 20 * 9 / 16, 20)
            for _, v in ipairs(verbs) do
              agents[v.name] = Vector(agents[a].x + v.x, agents[a].y + v.y, 20)
            end
          end
          function open(x, y)
            AgentSetWorldPosFromLogicalScreenPos("ui_reticle_expandParent", Vector(x, y))
            EnginePostUpdate()
            show("ui_reticle_expandParent")
          end
        ''');
        fix('verbs.lua');
        const at =
            'open(0.5, 0.5) open(0.9, 0.5) open(1.46, 0.54) '
            'open(0.02, 0.98)';
        expect(
          run(at),
          texts
              ? ['0.500 0.500', '0.900 0.500', '0.928 0.540', '0.020 0.919']
              : ['0.500 0.500', '0.900 0.500', '0.935 0.540', '0.020 0.919'],
        );
      });
    }
  });

  group('after a change of the input device', () {
    setUp(() {
      h.run('''
        modes, cursor = {}, true
        Callback_OnSetInputMode = { Add = function(_, f) modes[#modes + 1] = f end }
        function Input_UseCursor() return cursor end
        function device(useCursor)
          cursor = useCursor
          for _, f in ipairs(modes) do f(useCursor) end
        end
        -- A controller is a table with its chore, its place in it and whether it plays.
        playing = {}
        function play(chore, at)
          local c = { chore = chore, at = at or 0 }
          playing[#playing + 1] = c
          return c
        end
        function ControllerKill(c)
          for i, p in ipairs(playing) do
            if p == c then table.remove(playing, i) end
          end
        end
        function ControllerPause() end
        function ControllerGetTime(c) return c.at end
        function ControllerGetLength() return 1 end
        function ControllerSetTime(c, t) c.at = t end
        ControllerSetTimePercent = ControllerSetTime
        function show()
          for _, c in ipairs(playing) do rec(c.chore, c.at) end
        end
      ''');
    });

    test('the prompt of a quick time event is that of the new device', () {
      h.run('''
        qte = { mProps = { ["QTE - Showing Next Prompt"] = true } }
        function QTE_UI_ShowPrompt(q, action)
          q.actionUIController = play((cursor and "Key " or "Button ") .. action)
        end
        function QTE_UI_ShowTimedButton() end
        function QTE_UI_ShowSuccess() end
        QTE_UI_ShowPrompt(qte, "a")
      ''');
      fix('device.lua');
      expect(
        run('''
          playing = {}
          QTE_UI_ShowPrompt(qte, "a")
          qte.actionUIController.at = 0.25
          device(true) show()
          device(false) show()
          device(true) show()
        '''),
        ['Key a 0.25', 'Button a 0.25', 'Key a 0.25'],
      );
      // An answered prompt keeps its look.
      expect(run('QTE_UI_ShowSuccess(qte, "a") device(false) show()'), [
        'Key a 0.25',
      ]);
      expect(
        run('''
          playing = {}
          qte.timedButtonUIControllers = { controllerDown = play("Ring", 0.5), controllerLeft = "" }
          QTE_UI_ShowTimedButton(qte, "a", 1, 2)
          device(true)
          rec(qte.timedButtonUIControllers.controllerDown == "", #playing)
        '''),
        ['true 0'],
      );
    });

    for (final (season, function, prefix, key) in [
      ('one', 'Struggle_Enter', 'ui_struggle_', 'ui_action_promptKeyboardQ'),
      (
        'two',
        'StruggleQTE_Enter',
        'ui_quicktimeEvent_struggle',
        'ui_quicktimeEvent_promptKeyboardQ',
      ),
    ]) {
      test('a struggle of Season $season has the button and the meter of the '
          'new device', () {
        final two = season == 'two';
        final button = two ? '${prefix}Mash' : '${prefix}buttonMash';
        final meter = '$prefix${two ? 'M' : 'm'}ashProgressFill';
        h.run('''
          function $function() end
          button, meter = "$button", "$meter"
          props = {}
          function AgentExists(a) return a == button or a == meter end
          function AgentIsHidden() return false end
          function AgentGetProperties() return props end
          function AgentGetProperty() return "X" end
          function PropertyRemove(p, k) p[k] = nil end
          function AgentGetControllers()
            local all = {}
            for i, c in ipairs(playing) do all[i] = c end
            return all
          end
          function ControllerGetChore(c) return c.chore end
          function ResourceGetName(c) return c .. ".chore" end
          function ChorePlay(chore) return play(chore) end
          -- The game keeps the controller that it made as the struggle began.
          game = play(meter .. "Keyboard", 0.2)
          props["D3D Mesh"] = "$key.d3dmesh"
          function step(at)
            ControllerSetTimePercent(game, at)
            rec(tostring(props["D3D Mesh"]))
            for _, c in ipairs(playing) do rec(c.chore:sub(#meter + 1), c.at) end
          end
        ''');
        fix('struggle.lua');
        final pad = two
            ? 'ui_quicktimeEvent_promptFacebuttonLeft.d3dmesh'
            : 'nil';
        expect(
          run('''
            $function("struggle")
            step(0.25) device(false) step(0.5) device(true) step(0.75)
          '''),
          [
            '$key.d3dmesh', 'Keyboard 0.25', //
            pad, ' 0.5',
            '$key.d3dmesh', 'Keyboard 0.75',
          ],
        );
        expect(run('device(false) ControllerKill(game) rec(#playing)'), ['0']);
      });
    }
  });
}
