import 'package:mcsm_chore/mcsm_chore.dart' show AgentState, JointValue;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'support/session_fixture.dart';

/// One node per agent: chore movers and Lua setters move the same node.
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('a Lua setter moves the runtime world\'s anchor', () {
    f.run('AgentSetPos("Hero", Vector(5, 0, 0))');
    expect(f.session.runtime.world.local('Hero').translation.storage, [
      5.0,
      0.0,
      0.0,
    ]);
  });

  test('a chore mover moves the agent Lua reads', () {
    f.session.runtime.world.update({
      'Hero': AgentState(
        const {},
        const {},
        JointValue(Quaternion.identity(), Vector3(2, 3, 4)),
      ),
    }, (a, k) => null);
    f.run('local p = AgentGetPos("Hero"); rec(p.x, p.y, p.z)');
    expect(f.out, ['2 3 4']);
  });

  // The scene's runtime "Active Camera" (a chore's camera, "<chore>:<cam>")
  // outranks the Lua camera layer (Camera.lua removes it when it sets a
  // different camera; REPORT-api-engine open 4, INFERRED).
  test(
    'a chore\'s Active Camera is the scene camera; switching fires the callbacks',
    () {
      f.run('''
      SceneAddOnCameraChangeCallback("a", "OnCam")
      function OnCam(name) rec("changed", name) end
      CameraPush("cam1")
      local rp = AgentGetRuntimeProperties("a.scene")
      PropertyCreate(rp, "Active Camera", "String", "x.chore:cam2")
      rec(AgentGetName(SceneGetCamera("a")))
    ''');
      f.tick();
      f.run(
        'PropertyRemove(AgentGetRuntimeProperties("a.scene"), "Active Camera"); rec(AgentGetName(SceneGetCamera("a")))',
      );
      f.tick();
      expect(f.out, [
        'changed cam1',
        'cam2',
        'changed cam2',
        'cam1',
        'changed cam1',
      ]);
    },
  );

  // A camera's "Camera Push" key (0x5f8300): true pushes it on its scene's
  // layer (0x49bd20 → Push), false pops it (0x49bda0) — at setup too.
  test('"Camera Push" pushes a camera at setup and pops it when cleared', () {
    f.run('function ui_test() end SceneAdd("ui_test")');
    f.tick();
    f.run('rec(AgentGetName(SceneGetCamera("ui_test")))');
    f.run('AgentSetProperty("ui_cam", "Camera Push", false)');
    f.tick();
    f.run('rec(SceneGetCamera("ui_test"))');
    expect(f.out, ['ui_cam', 'nil']);
  });

  test('engine key callbacks survive a LoadScript reset; Lua ones don\'t', () {
    f.run('function ui_test() end SceneAdd("ui_test")');
    f.tick();
    f.session.loadScript('none');
    f.session.scriptManagerStep();
    f.run('AgentSetProperty("ui_cam", "Camera Push", false)');
    f.tick();
    f.run('rec(SceneGetCamera("ui_test"))');
    expect(f.out, ['nil']);
  });

  // An emptied "Active Camera" (a chore's end) holds the last chore camera,
  // as SP3's director did; only its removal (Camera.lua) falls back to the
  // layer. The event log's camera events are the game scene's camera.
  test(
    'an empty Active Camera holds the chore camera; a removal falls back; the log follows',
    () {
      f.run('''
      CameraPush("cam1")
      local rp = AgentGetRuntimeProperties("a.scene")
      PropertyCreate(rp, "Active Camera", "String", "x.chore:cam2")
    ''');
      f.tick();
      f.run(
        'PropertySet(AgentGetRuntimeProperties("a.scene"), "Active Camera", ""); rec(AgentGetName(SceneGetCamera("a")))',
      );
      f.tick();
      f.run(
        'PropertyRemove(AgentGetRuntimeProperties("a.scene"), "Active Camera"); rec(AgentGetName(SceneGetCamera("a")))',
      );
      f.tick();
      expect(f.out, ['cam2', 'cam1']);
      expect(
        [
          for (final l in f.session.runtime.log.lines)
            if (l['type'] == 'camera') l['name'],
        ],
        ['cam1', 'cam2', 'cam1'],
      );
    },
  );
}
