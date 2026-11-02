import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// FindNode compares each joint's Symbol with the name's, so a slice
/// skeleton's joints (stored as 16-hex Symbols) are found by their names in
/// any case; the node it returns is the live bone, as posed now (see
/// formats/telltale/engine-api/walking.md, "The look-at node").
/// `PlayAnimation` adds its clip to the agent's AnimationManager, so the
/// clip poses the agent.
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) {
        // skM1_jesse as a converted slice stores it: joint names as Symbols.
        fx.json('skeletons/skM1_jesse.json', {
          'joints': [
            {
              'name': symbolOf('root'),
              'parent': -1,
              'localPos': [0.0, 1.0, 0.0],
              'localQuat': [0.0, 0.0, 0.0, 1.0],
              'animTranslationScale': [1.0, 1.0, 1.0],
              'resourceGroups': {'AG_Root': 1.0},
            },
            {
              'name': symbolOf('head'),
              'parent': 0,
              'localPos': [0.0, 0.5, 0.0],
              'localQuat': [0.0, 0.0, 0.0, 1.0],
              'animTranslationScale': [1.0, 1.0, 1.0],
              'resourceGroups': {'AG_Face': 1.0},
            },
          ],
        });
        fx.clip('lean', x: 1, length: 2);
      },
    ),
  );
  tearDown(() => f.close());

  const r =
      'local function r(x) return math.floor(x * 1000 + 0.5) / 1000 end\n';

  test('a bone is found by its name, in any case', () {
    f.run('''$r
      AgentSetPos("Runner", Vector(3, 0, 0))
      local w = AgentGetWorldPos("Runner", "Head")
      rec(r(w.x), r(w.y), r(w.z))
      rec(AgentHasNode("Runner", "HEAD"), AgentHasNode("Runner", "root"),
          AgentHasNode("Runner", "nope"))
    ''');
    expect(f.out, ['3 1.5 0', 'true true false']);
  });

  group('posed', () {
    late SessionFixture g;
    setUp(
      () =>
          g = SessionFixture(prepare: (fx) => fx.clip('lean', x: 1, length: 2)),
    );
    tearDown(() => g.close());
    test('a bone node is where the agent is posed now', () {
      g.run('''$r
        AgentSetPos("Runner", Vector(3, 0, 0))
        keep = PlayAnimation("Runner", "lean", 20000)
      ''');
      g.tick(2);
      g.run('''$r
        local w = AgentGetWorldPos("Runner", "head")
        rec(r(w.x), r(w.y), r(w.z))
      ''');
      // The clip puts root and head at x = 1 in their parents' space.
      expect(g.out, ['5 0 0']);
    });
  });
}
