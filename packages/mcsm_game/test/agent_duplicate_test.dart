import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// `AgentDuplicate` (see formats/telltale/engine-api/agents.md,
/// "AgentDuplicate"): Hero (module_x, Count 1 at (1, 2, 3)) with Lamp
/// attached under it (start hidden).
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test(
    'two arguments: Hero at its world transform, its first class prop, no children, no scene keys',
    () {
      f.run('''
      local c = AgentDuplicate("HeroCopy", "Hero")
      local p = AgentGetWorldPos(c)
      rec(AgentGetName(c), p.x, p.y, p.z, AgentGetProperty(c, "Speed"),
          AgentGetProperty(c, "Count"), AgentExists("HeroCopy_Lamp"), AgentIsHidden(c))
    ''');
      expect(f.out, ['HeroCopy 1 2 3 2.5 nil false false']);
    },
  );

  test(
    'the Clone form: scene keys, children renamed and attached under the copy',
    () {
      f.run('''
      AgentAttach("Other", "Hero")
      AgentSetPos("Hero", Vector(5, 0, 0))
      local c = AgentDuplicate("H2", "Hero", true, false, true, true, true, "a",
        function(n) return "H2_" .. n end)
      local o = AgentFind("H2_Other")
      local p = AgentGetWorldPos(c)
      rec(AgentGetName(c), p.x, AgentGetProperty(c, "Count"),
          AgentGetName(AgentGetParent(o)), AgentExists("H2_Lamp"))
    ''');
      // b5: the scene file's placement (1, 2, 3), not the current (5, 0, 0);
      // Lamp has no class props: that child fails silently.
      expect(f.out, ['H2 1 1 H2 false']);
      // The copy's Location Info is rewritten to its new parent: S1's menus
      // place cloned buttons through it, not through the template's parent.
      final o = f.session.scenes.findAgent('H2_Other')!;
      final li = f.session.propsOf(o).get(symbolOfLua('Scene: Location Info'));
      expect((li?.value as Map?)?['mAttachmentAgent'], 'H2');
    },
  );

  test('a container of the copy is its own', () {
    f.run('''
      local h = AgentGetSceneProperties("Hero")
      PropertyCreate(h, "Names", "DCArray<String>")
      ContainerInsertElement(PropertyGet(h, "Names"), "one")
      local c = AgentDuplicate("H3", "Hero", false, false, true)
      local own = PropertyGet(AgentGetSceneProperties(c), "Names")
      ContainerInsertElement(own, "two")
      rec(ContainerGetNumElements(own), ContainerGetNumElements(PropertyGet(h, "Names")))
    ''');
    expect(f.out, ['2 1']);
  });

  test(
    'nil for a taken name or an inactive scene; an empty name without a renamer is "_" .. src',
    () {
      f.run('''
      rec(AgentDuplicate("Hero", "Other"), AgentDuplicate("X", "Hero", false, false, false, false, false, "b"))
      rec(AgentGetName(AgentDuplicate(nil, "Other")))
    ''');
      expect(f.out, ['nil nil', '_Other']);
    },
  );
}
