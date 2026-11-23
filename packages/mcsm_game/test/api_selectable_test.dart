import 'package:mcsm_game/mcsm_game.dart' show keepVerbGapsPref;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// `r(x)` rounds to 1e-3 so float32 noise doesn't reach the text.
const _round =
    'local function r(x) return math.floor(x * 1000 + 0.5) / 1000 end\n';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  void run(String code) => f.run(_round + code);

  test(
    'the selection centre is local, or world only with a truthy second argument',
    () {
      run('''
      AgentSetProperty("Other", "Extents Min", Vector(0, 0, -1))
      AgentSetProperty("Other", "Extents Max", Vector(2, 2, 1))
      AgentSetPos("Other", Vector(3, 0, 0)); AgentSetRot("Other", Vector(0, 180, 0))
      local c = AgentGetSelectionCenter("Other"); rec(r(c.x), r(c.y), r(c.z))
      c = AgentGetSelectionCenter("Other", true); rec(r(c.x), r(c.y), r(c.z))
      c = AgentGetSelectionCenter("Other", false); rec(r(c.x), r(c.y), r(c.z))
      rec(AgentGetSelectionCenter("Hero"), AgentGetSelectionCenter("Nope"))
    ''');
      expect(f.out, ['1 1 0', '2 1 0', '1 1 0', 'nil nil']);
    },
  );

  test(
    'corners pick min on a set bit, max on a clear one; no box gives zero',
    () {
      run('''
      AgentSetProperty("Other", "Extents Min", Vector(0, 0, -1))
      AgentSetProperty("Other", "Extents Max", Vector(2, 2, 1))
      for _, n in ipairs({0, 1, 6, 7}) do local k = AgentGetCorner("Other", n); rec(k.x, k.y, k.z) end
      local k = AgentGetCorner("Hero", 3); rec(k.x, k.y, k.z)
      k = AgentGetCorner("Nope", 3); rec(k.x, k.y, k.z)
    ''');
      expect(f.out, ['2 2 1', '0 2 1', '2 0 -1', '0 0 -1', '0 0 0', '0 0 0']);
    },
  );

  test(
    'on-screen tests the box against the frustum; no box is never on screen',
    () {
      run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, -1)); rec(AgentIsOnScreen("Other"))
      AgentSetProperty("Other", "Extents Max", Vector(1, 1, 5)); rec(AgentIsOnScreen("Other"))
      AgentSetPos("Hero", Vector(0, 0, 5)); rec(AgentIsOnScreen("Hero"))
    ''');
      expect(f.out, ['false', 'true', 'false']);
    },
  );

  test(
    'pixel scale: 0.2 · depth · tan(½ · FOV · 0.75π/180 · aspect); 1 without a camera',
    () {
      run('''
      rec(AgentGetPixelScale("Other"), AgentGetPixelScale("Nope"))
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5)); rec(math.floor(AgentGetPixelScale("Other") * 1000 + 0.5))
      PropertyCreate(AgentGetRuntimeProperties("cam1"), "Aspect Ratio", "float", 1); rec(math.floor(AgentGetPixelScale("Other") * 1000 + 0.5))
    ''');
      expect(f.out, ['1 1', '839', '414']);
    },
  );

  test('screen queries without a scene camera give a zero vector', () {
    run('''
      local p = AgentGetScreenPos("Other"); rec(p.x, p.y, p.z)
      p = AgentGetSelectionScreenPos("Other"); rec(p.x, p.y, p.z)
      rec(AgentGetScreenPos("Nope"), AgentGetSelectionScreenPos("Nope"))
    ''');
    expect(f.out, ['0 0 0', '0 0 0', 'nil nil']);
  });

  test(
    'the selection screen position projects the box centre, else the origin',
    () {
      run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, -1, 5)); AgentSetProperty("Other", "Extents Max", Vector(0.5, 2.5, 0.5))
      local a, b = AgentGetScreenPos("Other"), AgentGetSelectionScreenPos("Other")
      rec(r(a.y) > 0.5, r(b.y), r(b.x), r(b.z))
      AgentSetPos("Hero", Vector(0, 1, 5))
      a, b = AgentGetScreenPos("Hero"), AgentGetSelectionScreenPos("Hero")
      rec(a.x == b.x and a.y == b.y and a.z == b.z)
    ''');
      expect(f.out, ['true 0.5 0.5 5', 'true']);
    },
  );

  test(
    'distance to a screen position: zero on a projected edge, +inf without a box',
    () {
      run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      local c = CameraGetLogicalScreenPos("cam1", Vector(0.5, 0.5, 4.5))
      rec(AgentDistanceToScreenPos("Other", c) < 1e-6)
      rec(AgentDistanceToScreenPos("Other", Vector(0.5, 0.1, 0)) > 0.1)
      rec(AgentDistanceToScreenPos("Hero", c) == math.huge, AgentDistanceToScreenPos("Nope", c) == math.huge)
    ''');
      expect(f.out, ['true', 'true', 'true true']);
    },
  );

  // CameraGetScreenPosFromWorldPos: the same projection as
  // CameraGetLogicalScreenPos, but nil without a Camera.
  test('CameraGetScreenPosFromWorldPos projects like the logical one, nil '
      'without a camera', () {
    run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      local w = Vector(0.3, -0.2, 4.5)
      local a, b = CameraGetScreenPosFromWorldPos("cam1", w), CameraGetLogicalScreenPos("cam1", w)
      rec(a.x == b.x and a.y == b.y and a.z == b.z, CameraGetScreenPosFromWorldPos("Hero", w),
          CameraGetScreenPosFromWorldPos("Nope", w))
    ''');
    expect(f.out, ['true nil nil']);
  });

  test(
    'collide is an oriented-box test; containing needs the whole box inside',
    () {
      run('''
      AgentCreate("Box", "module_selectable", Vector(1.1, 0, 0))
      rec(AgentCollide("Other", "Box"))
      AgentSetRot("Box", Vector(0, 45, 0)); rec(AgentCollide("Other", "Box"), AgentCollide("Box", "Other"))
      AgentSetPos("Box", Vector(3, 0, 0)); rec(AgentCollide("Other", "Box"))
      rec(AgentCollide("Other", "Hero"), AgentCollide("Other", "Nope"))
      AgentSetPos("Box", Vector(0.5, 0, 0)); AgentSetRot("Box", Vector(0, 0, 0))
      AgentSetProperty("Other", "Extents Min", Vector(-2, -2, -2)); AgentSetProperty("Other", "Extents Max", Vector(2, 2, 2))
      rec(AgentContaining("Other", "Box"), AgentContaining("Box", "Other"), AgentContaining("Other", "Hero"))
    ''');
      expect(f.out, [
        'false',
        'true true',
        'false',
        'false false',
        'true false false',
      ]);
    },
  );

  test(
    'picking: the frontmost box under the point; selectable-only skips unselectable; hidden never',
    () {
      run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      local mid = Vector(0.5, 0.5, 0)
      rec(AgentGetName(AgentAtLogicalScreenPos(mid)), AgentGetName(AgentAtScreenPos({x = 0.5, y = 0.5})))
      rec(AgentAtLogicalScreenPos(Vector(0.02, 0.02, 0)))
      local g = AgentCreate("Ghost", "module_selectable", Vector(0, 0, 3))
      rec(AgentGetName(AgentAtLogicalScreenPos(mid)))
      AgentSetProperty(g, "Game Selectable", false)
      rec(AgentGetName(AgentAtLogicalScreenPos(mid)), AgentGetName(AgentAtLogicalScreenPos(mid, false)))
      AgentHide("Other", true); rec(AgentAtLogicalScreenPos(mid))
    ''');
      expect(f.out, ['Other Other', 'nil', 'Ghost', 'Other Ghost', 'nil']);
    },
  );

  // The verb icons stand 0.5 apart with boxes ±0.22 high, as in
  // ui_reticle.scene (docs/quirks/Q-ui-s2-reticle-verb-gap.md); icon2 sits
  // a whole slot above the column's top.
  const verbs = '''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentHide("Other", true)
      for i, y in pairs({[1] = -0.5, [4] = 0, [3] = 0.5, [2] = 1.5}) do
        local a = AgentCreate("ui_reticle_icon" .. i, "module_selectable", Vector(0, y, 5))
        AgentSetProperty(a, "Extents Min", Vector(-1, -0.22, -0.1))
        AgentSetProperty(a, "Extents Max", Vector(1, 0.22, 0.1))
      end
      function probe(y)
        local p = CameraGetLogicalScreenPos("cam1", Vector(0, y, 5))
        local a = AgentAtLogicalScreenPos(p)
        rec(a and AgentGetName(a) or "-", IsAgentAtLogicalScreenPos("ui_reticle_icon4", p),
            IsAgentAtLogicalScreenPos("ui_reticle_icon3", p))
      end
      for _, y in ipairs({0.2, 0.23, 0.24, 0.26, 0.27, 0.6, 0.76, 0.8}) do probe(y) end
  ''';
  const on =
      'PropertyCreate(GetPreferences(), "$keepVerbGapsPref", "int", 1)\n';

  test("verb gaps: off, the strip between two stacked icons is neither's "
      '(the exe)', () {
    run(verbs);
    expect(f.out, [
      'ui_reticle_icon4 true false',
      '- false false',
      '- false false',
      '- false false',
      '- false false',
      'ui_reticle_icon3 false true',
      '- false false',
      '- false false',
    ]);
  });

  test('verb gaps: on, the strip is split between its two icons; the outer '
      'edges and a wider strip stay as they are', () {
    run(on + verbs);
    expect(f.out, [
      'ui_reticle_icon4 true false',
      'ui_reticle_icon4 true false',
      'ui_reticle_icon4 true false',
      'ui_reticle_icon3 false true',
      'ui_reticle_icon3 false true',
      'ui_reticle_icon3 false true',
      '- false false',
      '- false false',
    ]);
    // Off again (the panel removes the key): the exe's strip.
    f.out.clear();
    run('PropertyRemove(GetPreferences(), "$keepVerbGapsPref"); probe(0.24)');
    expect(f.out, ['- false false']);
  });

  test('verb gaps: on, a hidden neighbour leaves the strip as it is', () {
    run('$on$verbs\nAgentHide("ui_reticle_icon3", true); probe(0.24)');
    expect(f.out.last, '- false false');
  });
}
