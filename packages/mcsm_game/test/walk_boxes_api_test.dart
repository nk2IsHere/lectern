import 'package:test/test.dart';

import 'support/floor.dart';
import 'support/session_fixture.dart';

/// The walk-box bindings (REPORT-api-rest D6, REPORT-freewalk Q1).
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) => fx.json('json/wbox/t.wbox.json', {'root': floor()}),
    ),
  );
  tearDown(() => f.close());

  test(
    'no walk boxes: WalkBoxesPosOnWalkBoxes gives (0,0,0); PathAgentGetWalkBoxes nil',
    () {
      f.run('''
      local p = WalkBoxesPosOnWalkBoxes(Vector(1, 0, 3), 0); rec(p.x, p.y, p.z)
      rec(PathAgentGetWalkBoxes("Hero"))
    ''');
      expect(f.out, ['0 0 0', 'nil']);
    },
  );

  test(
    "the scene's walk boxes: nearest and the down-ray; the agent's boxes",
    () {
      f.run('''
      SceneSetWalkBoxes("a", "t.wbox")
      local p = WalkBoxesPosOnWalkBoxes(Vector(1, 0, 3), 0); rec(p.x, p.y, p.z)
      local wb = PathAgentGetWalkBoxes("Hero"); rec(ResourceGetName(wb))
      p = WalkBoxesPosOnWalkBoxes(Vector(1, 0, 3), 0, wb, 1); rec(p.x, p.y, p.z)
      rec(WalkBoxesValidatePosition(wb, Vector(1.8, 0, 0.2)))
      WalkBoxesDisableTri(wb, 1); rec(WalkBoxesValidatePosition(wb, Vector(1.8, 0, 0.2)))
      WalkBoxesEnableAll(wb); rec(WalkBoxesValidatePosition(wb, Vector(1.8, 0, 0.2)))
      p = WalkBoxesPosOnWalkBoxes(Vector(1, 0, 3), 0, nil); rec(p.x, p.y, p.z)
    ''');
      expect(f.out, [
        '1 0 1',
        't.wbox',
        '1 0 1',
        'true',
        'false',
        'true',
        '0 0 0',
      ]);
    },
  );

  // LuaToHandle<WalkBoxes> sets `.wbox` on a bare name: Ep104's maze dialog
  // runs WalkBoxesDisableTri("adv_farlandsMazeTop", 69) and ForestCave
  // WalkBoxesEnableAll("adv_forestCave").
  test('walk boxes named without the extension', () {
    f.run('''
      SceneSetWalkBoxes("a", "t")
      local wb = PathAgentGetWalkBoxes("Hero"); rec(ResourceGetName(wb))
      WalkBoxesDisableTri("t", 1); rec(WalkBoxesValidatePosition(wb, Vector(1.8, 0, 0.2)))
      WalkBoxesEnableAll("t"); rec(WalkBoxesValidatePosition(wb, Vector(1.8, 0, 0.2)))
    ''');
    expect(f.out, ['t.wbox', 'false', 'true']);
  });
}
