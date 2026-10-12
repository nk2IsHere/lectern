import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// Visibility and the selection list (REPORT-api-engine A, REPORT-freewalk
/// Q5): "Runtime: Visible" runs SetVisible; the pick and the listings walk
/// the Selectable agents.
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('writing "Runtime: Visible" hides and shows the agent after the flush', () {
    f.run(
      'AgentSetProperty("Other", "Runtime: Visible", false); rec(AgentIsHidden("Other"))',
    );
    f.tick();
    f.run(
      'rec(AgentIsHidden("Other")); PropertySet(AgentGetRuntimeProperties("Other"), "Runtime: Visible", true)',
    );
    f.tick();
    f.run('rec(AgentIsHidden("Other"))');
    expect(f.out, ['false', 'true', 'false']);
  });

  test('a flat box is given 0.001 of depth (max = max(max, min + 0.001))', () {
    f.run('''
      AgentSetProperty("Other", "Extents Min", Vector(-1, -1, 0)); AgentSetProperty("Other", "Extents Max", Vector(1, 1, 0))
      local k = AgentGetCorner("Other", 0); rec(k.x, k.y, math.floor(k.z * 10000 + 0.5))
    ''');
    expect(f.out, ['1 1 10']);
  });

  test(
    'the selectable agents of a scene; in camera: visible and in the frustum',
    () {
      f.run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      local all = SceneGetSelectableAgents("a"); rec(#all, AgentGetName(all[1]))
      rec(#SceneGetSelectableAgentsInCamera("a"))
      AgentHide("Other", true); rec(#SceneGetSelectableAgentsInCamera("a"))
      rec(IsAgentAtLogicalScreenPos("Hero", Vector(0.5, 0.5, 0)))
    ''');
      expect(f.out, ['1 Other', '1', '0', 'false']);
    },
  );

  test(
    "IsAgentAtLogicalScreenPos hit-tests one agent; the camera's own agent is never picked",
    () {
      f.run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      rec(IsAgentAtLogicalScreenPos("Other", Vector(0.5, 0.5, 0)), IsAgentAtLogicalScreenPos("Other", Vector(0.02, 0.02, 0)))
    ''');
      expect(f.out, ['true false']);
    },
  );
}
