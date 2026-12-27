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
    h = Harness();
    h.run('''
      ticks = {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end }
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
}
