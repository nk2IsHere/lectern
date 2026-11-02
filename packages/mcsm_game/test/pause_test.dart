import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// Scene time scale: `Chore::Play` binds the controller's root to its first
/// agent's scene (AddAnimation); the scene agent's "Scene Time Scale" (Lua's
/// SceneSetTimeScale) reaches the scene at the property flush and scales its
/// controllers (see formats/telltale/engine-api/scenes.md, "Scene time
/// scale").
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  String t() {
    f.out.clear();
    f.run('rec(math.floor(ControllerGetTime(c) * 1000 + 0.5))');
    return f.out.single;
  }

  test('a scene at time scale 0 freezes its chores; 1 resumes them', () {
    f.run('''
      c = ChorePlay("long.chore")
      PropertyCreate(AgentGetRuntimeProperties("a.scene"), "Scene Time Scale", "float", 1)
    ''');
    f.tick(3);
    f.run('AgentSetProperty("a.scene", "Scene Time Scale", 0)');
    // The controllers advance (frame step 2) before the flush applies it.
    f.tick();
    final held = t();
    f.tick(10);
    expect(t(), held);
    f.run('AgentSetProperty("a.scene", "Scene Time Scale", 1)');
    f.tick(10);
    expect(int.parse(t()), greaterThan(int.parse(held)));
  });

  test('a chore of another scene keeps playing', () {
    f.run('''
      function b() end SceneAdd("b")
    ''');
    f.tick();
    f.run('''
      c = ChorePlay("long.chore")
      PropertyCreate(AgentGetRuntimeProperties("b.scene"), "Scene Time Scale", "float", 0)
    ''');
    f.tick(3);
    final at = t();
    f.tick(10);
    expect(int.parse(t()), greaterThan(int.parse(at)));
  });

  // The pause menu's list buttons: their chores play remapped onto clones in
  // ui_menuPause while the template scene (ui_listButton) stays open, hidden,
  // and is paused with the game; AddAnimation binds the root to the found
  // (remapped) agent's scene.
  test('a chore remapped onto another scene\'s agent follows that scene', () {
    f.run('''
      function b() end SceneAdd("b")
    ''');
    f.tick();
    f.run('''
      PropertyCreate(AgentGetRuntimeProperties("a.scene"), "Scene Time Scale", "float", 1)
    ''');
    f.tick();
    f.run('''
      AgentSetProperty("a.scene", "Scene Time Scale", 0)
      c = ChorePlay("long.chore", 100, "Hero", "Widget")
    ''');
    f.tick(3);
    final at = t();
    f.tick(10);
    expect(int.parse(t()), greaterThan(int.parse(at)));
  });
}
