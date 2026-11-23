import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) =>
          fx.json('animations/_props/spin.json', {'length': 2.0, 'values': []}),
    ),
  );
  tearDown(() => f.close());

  // PlayAnimation: a fresh controller of the animation's length, priority
  // (default 0); nil for a missing agent or animation.
  test('PlayAnimation plays an animation on a new controller', () {
    f.run('''
      keep = PlayAnimation("Other", "spin")
      rec(ControllerGetLength(keep), ControllerGetPriority(keep), ControllerIsPlaying(keep),
          PlayAnimation("Other", "nope"), PlayAnimation("Nope", "spin.anm"))
      rec(ControllerGetPriority(PlayAnimation("Other", "spin.anm", 7.9)))
    ''');
    f.tick(4);
    f.run('rec(ControllerGetTime(keep) > 0)');
    expect(f.out, ['2 0 true nil nil', '7', 'true']);
  });

  // A PlayAnimation clip dies with its agent, so a later agent of the name
  // starts without it (QTE_UI_Init's in-world arrows, made at each scene
  // init, gained one more pair of clips each time).
  test('PlayAnimation clips die with their agent', () {
    f.run('''
      keep = PlayAnimation("Other", "spin")
      ControllerPause(keep)
      AgentDestroy(AgentFind("Other"))
    ''');
    f.tick(2);
    f.run('rec(ControllerIsPlaying(keep))');
    expect(f.out, ['false']);
    expect(
      f.session.runtime.engine.clipLayers.where((l) => l.agent == 'Other'),
      isEmpty,
    );
  });

  // AgentSetWorldPosFromLogicalScreenPos: the world point at the screen
  // position and view depth (< 0.001: the agent's own).
  test('screen position setters invert the projection', () {
    f.run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      local function at() local p = AgentGetScreenPos("Other")
        return math.floor(p.x * 1000 + 0.5), math.floor(p.y * 1000 + 0.5), math.floor(p.z * 1000 + 0.5) end
      AgentSetWorldPosFromLogicalScreenPos("Other", Vector(0.75, 0.25, 0)); rec(at())
      AgentSetWorldPosFromLogicalScreenPos("Other", Vector(0.5, 0.5, 0), 2); rec(at())
      AgentSetWorldPosFromScreenPos("Other", Vector(0.25, 0.5, 0), 3); rec(at())
      AgentSetWorldPosFromLogicalScreenPos("Nope", Vector(0.5, 0.5, 0))
    ''');
    expect(f.out, ['750 250 5000', '500 500 2000', '250 500 3000']);
  });

  // In Minecraft2.exe a PlayAnimation clip's movers don't reach its agent
  // (the in-world QTE arrows keep QTE_UI_Init's rotations under their
  // arrowCurved clips); in GameApp.exe they do (Maya's launch clip).
  test('PlayAnimation links the Mover in S1 only', () {
    f.run('keep = PlayAnimation("Other", "spin")');
    expect(f.session.runtime.engine.clipLayers.last.mover, isTrue);
    f.close();
    f = SessionFixture(
      season: 's2',
      prepare: (fx) =>
          fx.json('animations/_props/spin.json', {'length': 2.0, 'values': []}),
    );
    f.run('keep = PlayAnimation("Other", "spin")');
    expect(f.session.runtime.engine.clipLayers.last.mover, isFalse);
  });
}
