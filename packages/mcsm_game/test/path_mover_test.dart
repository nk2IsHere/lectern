import 'package:test/test.dart';

import 'support/floor.dart';
import 'support/session_fixture.dart';

/// The PathMover and PathTo. The fixture's Hero has no WalkAnimator, so its
/// speed is the exe's 1.0 m/s.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx.json('json/wbox/t.wbox.json', {'root': floor()}),
    );
    f.run(
      'SceneSetWalkBoxes("a", "t.wbox"); AgentSetPos("Hero", Vector(0.2, 0, 0.8))',
    );
  });
  tearDown(() => f.close());

  String pos(String a) =>
      'local p = AgentGetWorldPos("$a"); rec(math.floor(p.x * 1000 + 0.5), math.floor(p.z * 1000 + 0.5))';

  test(
    'PathAgentTo: a looping controller at -549, length 1; the agent moves 1 m/s along the path',
    () {
      f.run('''
      c = PathAgentTo("Hero", Vector(1.8, 0, 0.2))
      rec(ControllerGetPriority(c), ControllerGetLength(c), PathAgentIsPathing("Hero"))
    ''');
      f.tick(15);
      f.run(pos('Hero'));
      // 15 frames of 1/30 s at 1 m/s: 0.5 m along (0.2,0.8) → (1.8,0.2).
      final d = 0.5 / 1.7088007490635062;
      final x = 0.2 + 1.6 * d, z = 0.8 - 0.6 * d;
      expect(f.out, [
        '-549 1 true',
        '${(x * 1000).round()} ${(z * 1000).round()}',
      ]);
    },
  );

  test(
    'arrival: the frame after the end the controller is killed and the waiter resumes',
    () {
      f.run('''
      ThreadStart(function() PathAgentToAndWait("Hero", Vector(0.5, 0, 0.9)); rec("arrived", PathAgentIsPathing("Hero")) end)
    ''');
      f.tick(20);
      f.run(pos('Hero'));
      expect(f.out, ['arrived false', '500 900']);
    },
  );

  test('PathAgentStop and a new PathAgentTo release the waiter at once', () {
    f.run('''
      ThreadStart(function() PathAgentToAndWait("Hero", Vector(1.8, 0, 0.2)); rec("released") end)
      PathAgentStop("Hero"); rec("after stop", PathAgentIsPathing("Hero"))
    ''');
    expect(f.out, ['released', 'after stop false']);
  });

  test(
    'destroying a pathing agent kills its path controller: the waiter resumes',
    () {
      f.run('''
      ThreadStart(function() PathAgentToAndWait("Hero", Vector(1.8, 0, 0.2)); rec("released") end)
      AgentDestroy("Hero")
    ''');
      f.tick(3);
      expect(f.out, ['released']);
    },
  );

  test('PathAgentToAndWait with no path returns at once', () {
    f.run('''
      PropertyCreate(AgentGetProperties("Hero"), "Enable Pathing", "bool", false)
      ThreadStart(function() PathAgentToAndWait("Hero", Vector(1.8, 0, 0.2)); rec("back") end)
    ''');
    expect(f.out, ['back']);
  });

  test('facing turns toward the path by slerp(min(dt · Turn Dampen, 1)) '
      '(the 0.01 guard is on the normalised direction)', () {
    // Hero faces −x; the path runs +x.
    f.run('''
      AgentSetRot("Hero", Vector(0, -90, 0))
      PathAgentTo("Hero", Vector(1.8, 0, 0.8))
    ''');
    f.tick(10);
    f.run('''
      local v = AgentGetForwardVec("Hero", true)
      rec(math.floor(v.x * 100 + 0.5), math.floor(v.z * 100 + 0.5))
    ''');
    final xz = f.out.single.split(' ').map(int.parse).toList();
    expect(xz[0], greaterThanOrEqualTo(99));
    expect(xz[1].abs(), lessThanOrEqualTo(2));
  });

  test('speed scale: get-or-create 1.0; 0 is ignored; 2 doubles the speed', () {
    f.run('''
      rec(PathAgentGetSpeedScale("Hero")); PathAgentSetSpeedScale("Hero", 0); rec(PathAgentGetSpeedScale("Hero"))
      PathAgentSetSpeedScale("Hero", 2); PathAgentTo("Hero", Vector(1.8, 0, 0.2))
    ''');
    f.tick(15);
    f.run(pos('Hero'));
    final d = 1.0 / 1.7088007490635062;
    expect(f.out.take(2), ['1', '1']);
    expect(
      f.out.last,
      '${((0.2 + 1.6 * d) * 1000).round()} ${((0.8 - 0.6 * d) * 1000).round()}',
    );
  });

  test(
    'use position: target + its use direction × both walk radii; FacePos snaps; no path → nil',
    () {
      f.run('''
      PropertyCreate(AgentGetProperties("Hero"), "Walk Radius", "float", 0.5)
      PropertyCreate(AgentGetProperties("Other"), "Walk Radius", "float", 0.6)
      AgentSetPos("Other", Vector(1, 0, 0))
      local u = PathAgentGetUsePosition("Hero", "Other")
      rec(math.floor(u.x * 1000 + 0.5), math.floor(u.z * 1000 + 0.5))
      PathAgentFacePos("Hero", Vector(5.2, 0, 0.8)); rec(math.floor(AgentGetRot("Hero").y + 0.5))
      PropertyCreate(AgentGetProperties("Hero"), "Enable Pathing", "bool", false)
      rec(PathAgentTo("Hero", Vector(1.8, 0, 0.2)))
    ''');
      expect(f.out, ['1000 1100', '90', 'nil']);
    },
  );

  // A use chore's blocking can leave the walker leaning (Ep101 Backstage
  // use_axel_1 ends with Jesse rolled 12°); PathAgentFacePos is a level
  // FacePoint in his own plane, so DirectControl's first face drops the roll
  // (formats/telltale/engine-api/combat.md "Facing and turning").
  test('PathAgentFacePos replaces a leaning rotation: roll goes, yaw kept', () {
    f.run('''
      AgentSetPos("Hero", Vector(0, 0, 0)); AgentSetRot("Hero", Vector(0, 90, 12))
      PathAgentFacePos("Hero", Vector(5, 0, 0))
      local r = AgentGetRot("Hero")
      rec(math.floor(r.x * 1000 + 0.5), math.floor(r.y + 0.5), math.floor(r.z * 1000 + 0.5))
    ''');
    expect(f.out, ['0 90 0']);
  });

  // S2's PathMover updates before the script step but writes its place into
  // a value of its own, which reaches the node at the Movers: the frame's
  // Lua reads where the walker stood after the last frame, the post-update
  // the new place (formats/s2/bindings.md, "Pathing and movers") [ORACLE2
  // ep201 Beacon Town - Freewalk].
  test(
    'S2: the script step reads the last frame\'s place, the post-update the new one',
    () {
      f.close();
      f = SessionFixture(
        season: 's2',
        prepare: (fx) => fx.json('json/wbox/t.wbox.json', {'root': floor()}),
      );
      f.run('''
      SceneSetWalkBoxes("a", "t.wbox"); AgentSetPos("Hero", Vector(0.2, 0, 0.8))
      local function x() return math.floor(AgentGetWorldPos("Hero").x * 1000 + 0.5) end
      PathAgentTo("Hero", Vector(1.8, 0, 0.2))
      ThreadStart(function() while true do Yield() rec("script", x()) end end)
      function EnginePostUpdate() rec("post", x()) end
    ''');
      f.session.postUpdate = true;
      f.tick(2);
      final d = (1 / 30) / 1.7088007490635062;
      final x1 = ((0.2 + 1.6 * d) * 1000).round();
      final x2 = ((0.2 + 3.2 * d) * 1000).round();
      expect(f.out, ['script 200', 'post $x1', 'script $x1', 'post $x2']);
    },
  );
}
