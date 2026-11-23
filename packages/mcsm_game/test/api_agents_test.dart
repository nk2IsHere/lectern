import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('AgentExists takes names, not tables', () {
    f.run(
      'rec(AgentExists("hero"), AgentExists(AgentFind("Hero")), AgentExists("Nope"))',
    );
    expect(f.out, ['true false false']);
  });

  test(
    'AgentGetPos is local and fresh; AgentSetPos takes vectors, tables and strings',
    () {
      f.run('''
      local h = AgentFind("Hero")
      local p = AgentGetPos(h)
      rec(p.x, p.y, p.z, rawequal(p, AgentGetPos(h)))
      AgentSetPos(h, "4,5,6"); p = AgentGetPos(h); rec(p.x, p.z)
      AgentSetPos(h, {x = 7, y = 8, z = 9}); rec(AgentGetPos(h).y)
      AgentSetPos(h, true); p = AgentGetPos(h); rec(p.x, p.y, p.z)
      rec(AgentGetPos("Nope"))
    ''');
      expect(f.out, ['1 2 3 false', '4 6', '8', '0 0 0', 'nil']);
    },
  );

  test(
    'agent properties read through parents; writes need an existing key',
    () {
      f.run('''
      local h = AgentFind("Hero")
      rec(AgentGetProperty(h, "Speed"), AgentHasProperty(h, "Speed"), AgentHasProperty(h, "Nope"))
      AgentSetProperty(h, "Count", 5); AgentSetProperty(h, "Nope", 1)
      rec(AgentGetProperty(h, "Count"), AgentGetProperty(h, "Nope"))
      rec(rawequal(h.mProps, AgentGetProperties(h)), AgentGetProperties("Nope"))
      AgentSetSelectable(h, true); rec(h.mProps["Game Selectable"])
      rec(AgentIsParentProperty(h, "module_x"), AgentIsParentProperty(h, "other"))
    ''');
      expect(f.out, [
        '2.5 true false',
        '5 nil',
        'true nil',
        'true',
        'true false',
      ]);
    },
  );

  test(
    'AgentHide: immediate flag, runtime Visible, scene agents hide their scene',
    () {
      f.run('SceneAdd("b")');
      f.tick();
      final visible = symbolOfLua('Runtime: Visible');
      f.session.agentProps('Hero').addKeyCallback(visible, (PropSet s, int k) {
        f.out.add('cb ${s.get(k)!.value}');
      });
      f.run('''
      local h = AgentFind("Hero")
      rec(AgentIsHidden(h), AgentIsHidden("Nope"))
      AgentHide(h, true)
      rec(AgentIsHidden(h), AgentGetProperty(h, "Runtime: Visible"))
      AgentHide(SceneGetSceneAgent("b"), true)
      rec(SceneIsHidden("b"), ResourceGetName(SceneGetBottomScene()))
    ''');
      expect(f.out, ['false nil', 'true false', 'true a.scene']);
      f.session.flush();
      expect(f.out.last, 'cb false');
      f.run(
        'AgentHide(AgentFind("Hero")); rec(AgentIsHidden(AgentFind("Hero")))',
      );
      expect(f.out.last, 'false');
    },
  );

  test('AgentHide recursive reaches attached agents', () {
    f.run('''
      AgentHide("Lamp", false)
      AgentHide("Hero", true, true)
      rec(AgentIsHidden("Lamp"))
    ''');
    expect(f.out, ['true']);
  });

  test('AgentRestore(a, 1) puts the agent back at its scene position now', () {
    f.run('''
      local h = AgentFind("Hero")
      AgentSetPos(h, "9,9,9"); AgentRestore(h, 1)
      local p = AgentGetPos(h); rec(p.x, p.y, p.z)
    ''');
    expect(f.out, ['1 2 3']);
  });

  // GameDialog's SetParentPosition: AgentRestore(parent, 1), then
  // AgentSetPos(parent, pos + subtitle height). RestoreAgent processes the
  // Location Info callbacks inside the call (see formats/telltale/engine-api/
  // properties.md, "Key callbacks and flushes"), so nothing re-applies the
  // scene position after the Lua's move.
  test('AgentRestore(a, 1) then AgentSetPos: the move survives the frame', () {
    f.run('''
      local h = AgentFind("Panel")
      AgentRestore(h, 1); AgentSetPos(h, "0,5,0")
    ''');
    f.session.tick(1 / 30);
    f.run('local p = AgentGetPos(AgentFind("Panel")); rec(p.x, p.y, p.z)');
    expect(f.out, ['0 5 0']);
  });

  // Ep205's light composer attaches its look dummies at a scene open and
  // BeaconTownTwisted.lua's scene init restores every agent of the scene
  // the frame after: in Minecraft2.exe the dummies end unattached.
  test('AgentRestore(a, 1) of an agent Lua made drops what Lua attached it '
      'to, or goes back to the info Lua captured', () {
    f.run('''
      local d = AgentCreate("Dummy", "module_x", Vector(0, 0, 0), Vector(0, 0, 0), "a")
      AgentAttach(d, AgentFind("Hero"), false)
      rec(AgentGetName(AgentGetParent(d)))
      AgentRestore(d, 1)
      rec(AgentGetParent(d))
      local k = AgentCreate("Kept", "module_x", Vector(0, 0, 0), Vector(0, 0, 0), "a")
      AgentAttach(k, AgentFind("Hero"), false)
      SceneCaptureAgentInfo("a", k, 1)
      AgentRestore(k, 1)
      rec(AgentGetName(AgentGetParent(k)))
    ''');
    expect(f.out, ['Hero', 'nil', 'Hero']);
  });

  // QTE_UI_Init runs once per QTE agent: its second run captures the in-world
  // arrows' turns, and each show's AgentRestore keeps them; an agent captured
  // before its AgentSetRot goes back to the captured rotation [ORACLE2 ep203
  // Prison Maze - Return, AgentRestore from Lua].
  test('AgentRestore(a) of an agent Lua made goes back to the transform '
      'Lua captured', () {
    f.run('''
      local k = AgentCreate("Turned", "module_x", Vector(0, 0, 0), Vector(0, 0, 0), "a")
      AgentAttach(k, AgentFind("Hero"), false)
      AgentSetRot(k, Vector(0, 90, 0))
      SceneCaptureAgentInfo("a", k, 1)
      AgentRestore(k)
      rec(math.floor(AgentGetRot(k).y + 0.5))
      local b = AgentCreate("Late", "module_x", Vector(0, 0, 0), Vector(0, 0, 0), "a")
      SceneCaptureAgentInfo("a", b, 1)
      AgentSetRot(b, Vector(0, 45, 0)); AgentSetPos(b, Vector(1, 2, 3))
      AgentRestore(b)
      local p = AgentGetPos(b)
      rec(math.floor(AgentGetRot(b).y + 0.5), p.x, p.y, p.z)
    ''');
    expect(f.out, ['90', '0 0 0 0']);
  });

  test('CameraPush fires the change callbacks inside the call', () {
    f.run('''
      function OnCam(name) rec("cam", name) end
      SceneAddOnCameraChangeCallback("a", "OnCam")
      CameraPush(AgentFind("cam1")); rec("pushed")
      CameraPush(AgentFind("cam2"))
      CameraPop(AgentFind("cam1")); rec("popped other")
      rec(AgentGetName(SceneGetCamera("a")))
      CameraPop(AgentFind("cam2"))
      rec(AgentGetName(SceneGetCamera("a")))
      CameraPush(AgentFind("Hero")); rec("not a camera")
    ''');
    expect(f.out, [
      'cam cam1',
      'pushed',
      'cam cam2',
      'popped other',
      'cam2',
      '',
      'not a camera',
    ]);
  });

  test('CameraActivate replaces the layer', () {
    f.run('''
      function OnCam(name) rec("cam", name) end
      SceneAddOnCameraChangeCallback("a", "OnCam")
      CameraPush(AgentFind("cam1")); CameraPush(AgentFind("cam2"))
      CameraActivate(AgentFind("cam1"))
      CameraActivate(AgentFind("cam1"))
      CameraPop(AgentFind("cam1"))
      rec(SceneGetCamera("a"))
    ''');
    // An empty layer fires nothing.
    expect(f.out, ['cam cam1', 'cam cam2', 'cam cam1', 'nil']);
  });

  test('the session exposes the scene cameras', () {
    f.run('CameraPush(AgentFind("cam2"))');
    expect(f.session.scenes.scene('a')!.camera?.name, 'cam2');
    expect(f.session.scenes.findAgent('cam2'), isA<GameAgent>());
  });
}
