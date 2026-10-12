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
    expect(f.session.runtime.world.local('Hero').translation.storage, [5.0, 0.0, 0.0]);
  });

  test('a chore mover moves the agent Lua reads', () {
    f.session.runtime.world.update({
      'Hero': AgentState(const {}, const {}, JointValue(Quaternion.identity(), Vector3(2, 3, 4))),
    }, (a, k) => null);
    f.run('local p = AgentGetPos("Hero"); rec(p.x, p.y, p.z)');
    expect(f.out, ['2 3 4']);
  });

  // The scene's runtime "Active Camera" (a chore's camera, "<chore>:<cam>")
  // outranks the Lua camera layer (Camera.lua removes it when it sets a
  // different camera; REPORT-api-engine open 4, INFERRED).
  test('a chore\'s Active Camera is the scene camera; switching fires the callbacks', () {
    f.run('''
      SceneAddOnCameraChangeCallback("a", "OnCam")
      function OnCam(name) rec("changed", name) end
      CameraPush("cam1")
      local rp = AgentGetRuntimeProperties("a.scene")
      PropertyCreate(rp, "Active Camera", "String", "x.chore:cam2")
      rec(AgentGetName(SceneGetCamera("a")))
    ''');
    f.tick();
    f.run('PropertyRemove(AgentGetRuntimeProperties("a.scene"), "Active Camera"); rec(AgentGetName(SceneGetCamera("a")))');
    f.tick();
    expect(f.out, ['changed cam1', 'cam2', 'changed cam2', 'cam1', 'changed cam1']);
  });
}
