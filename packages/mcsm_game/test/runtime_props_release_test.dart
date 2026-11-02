import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// After Agent::Destroy, on scene close, Scene_RemoveAll and the deferred
/// deletes, a transient agent's, or an "Exclude From Save Games" scene's
/// agent's, runtime props R are cleared — keys and key callbacks — so an
/// agent re-created later starts from its scene data (the ui_overlay fade
/// left black by ui_overlay_fadeOut clears at the scene change). Other
/// agents keep R across the close (see formats/telltale/engine-api/
/// properties.md, "Property sets").
void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('a transient agent\'s runtime props go with it', () {
    f.run('''
      AgentCreate("Tmp", "module_x")
      AgentSetProperty("Tmp", "Speed", 9)
    ''');
    final tmp = f.session.scenes.findAgent('Tmp')!;
    final r = f.session.runtime.agentRuntimeSet('Tmp', entry: tmp.data);
    expect(r.ownKeys, isNotEmpty);
    f.run('AgentDestroy("Tmp")');
    f.tick(2);
    expect(f.session.scenes.findAgent('Tmp'), isNull);
    expect(r.ownKeys, isEmpty);
  });

  test('a scene agent\'s runtime props survive its scene\'s close', () {
    f.run('AgentSetProperty("Hero", "Speed", 7)');
    final hero = f.session.scenes.findAgent('Hero')!;
    final r = f.session.runtime.agentRuntimeSet('Hero', entry: hero.data);
    f.run('function b() end SceneOpen("b")');
    f.tick(2);
    expect(r.own(symbolOfLua('Speed'))?.value, 7);
  });
}
