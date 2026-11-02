import 'package:test/test.dart';
import 'package:mcsm_game/mcsm_game.dart' show GameSessionBoot;

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('IsScriptObject is the liveness test; AgentIsValid is true or nil', () {
    f.run('''
      keep = AgentFind("Hero"); c = ChorePlay("long")
      rec(IsScriptObject(keep), IsScriptObject(c), IsScriptObject(Vector()), IsScriptObject("Hero"),
          AgentIsValid(keep), AgentIsValid("Nope"))
      function b() end SceneOpen("b")
    ''');
    f.tick(2);
    f.run('rec(IsScriptObject(keep), IsScriptObject(c), AgentIsValid(keep))');
    // The chore goes with Hero, its agent (the AnimationManager's
    // destruction kills its controllers).
    expect(f.out, ['true true false false true nil', 'false false nil']);
  });

  test(
    'AgentGetScene is the scene handle; SceneFind gives nil; scene agent names are sorted',
    () {
      f.run('''
      rec(rawequal(AgentGetScene("Hero"), SceneFind("a")), AgentGetScene("Nope"), select("#", SceneFind("nope")))
      local n = SceneGetAgentNames("a")
      rec(#n, n[1], n[2], n[#n], select("#", SceneGetAgentNames("nope")))
    ''');
      expect(f.out, ['true nil 1', '11 Hero Lamp cam2 0']);
    },
  );

  test(
    'AgentCreate sets up at once: setup callbacks, then a flush, before it returns',
    () {
      f.run('''
      EngineAddOnAgentSetupCallback(function(a) rec("setup", AgentGetName(a)) end)
      function OnKey() rec("flushed") end
      PropertyAddKeyCallback("module_x", "Speed", OnKey)
      PropertySet("module_x", "Speed", 9)
      local d = AgentCreate("Dot", "module_x", Vector(1, 2, 3), Vector(0, 90, 0))
      rec("created", AgentGetName(d), AgentGetPos(d).y, math.floor(AgentGetRot(d).y + 0.5),
          rawequal(AgentFind("Dot"), d), AgentGetProperty(d, "Speed"),
          ResourceGetName(AgentGetScene(d)))
      rec(rawequal(AgentCreate("Dot", "module_x"), d), AgentCreate("X", "nope.prop"))
    ''');
      expect(f.out, [
        'setup Dot',
        'flushed',
        'created Dot 2 90 true 9 a.scene',
        'true nil',
      ]);
    },
  );

  test(
    'AgentDestroy is deferred; destroy callbacks see the live table, then it dies',
    () {
      f.run('''
      local h = AgentFind("Hero")
      AgentAddOnDestroyCallback(h, function(a) rec("destroy", AgentGetName(a), IsScriptObject(a)) end)
      AgentAddOnDestroyCallback(h, "NotAFunction")
      AgentDestroy(h)
      rec("queued", AgentIsValid(h))
      keep = h
    ''');
      f.tick();
      f.run('''
      rec(IsScriptObject(keep), AgentFind("Hero"))
      local n = SceneGetAgentNames("a"); rec(n[1])
    ''');
      expect(f.out, ['queued true', 'destroy Hero true', 'false nil', 'Lamp']);
    },
  );

  test('a chore dies with an agent it plays on, a paused one included '
      '(the AnimationManager kills its controllers)', () {
    f.run('''
      c = ChorePlay("long")
      ControllerPause(c)
      rec(ControllerIsPlaying(c), #AgentGetControllers("Hero"))
      AgentDestroy(AgentFind("Hero"))
    ''');
    f.tick();
    f.run('rec(ControllerIsPlaying(c))');
    expect(f.out, ['true 1', 'false']);
  });

  // CreateAgents binds the agents there are at Play: an agent made later
  // under a chore agent's name doesn't have the chore in its
  // AnimationManager (Ep101 petraStruggle and the struggle UI scene; see
  // formats/telltale/engine-api/combat.md, "A chore dies with any agent it
  // plays on").
  test('a chore lives on when an agent made after its play goes', () {
    f.run('AgentDestroy(AgentFind("Hero"))');
    f.tick();
    f.run('''
      c = ChorePlay("long")
      AgentCreate("Hero", "module_x")
      rec(ControllerIsPlaying(c), #AgentGetControllers("Hero"))
      AgentDestroy(AgentFind("Hero"))
    ''');
    f.tick();
    f.run('rec(ControllerIsPlaying(c))');
    expect(f.out, ['true 0', 'true']);
  });

  test(
    'a scene close destroys every agent; transient created agents are gone on reopen',
    () {
      f.run('''
      AgentCreate("Temp", "module_x")
      AgentCreate("Kept", "module_x", Vector(), Vector(), nil, false, false)
      AgentAddOnDestroyCallback("Other", function(a) rec("closing", AgentGetName(a)) end)
      function b() end SceneOpen("b")
    ''');
      f.tick();
      f.run('function a() end SceneOpen("a")');
      f.tick();
      f.run('rec(AgentFind("Temp"), AgentGetName(AgentFind("Kept")))');
      expect(f.out, ['closing Other', 'nil Kept']);
    },
  );

  // Episode M0 (Review Focus 2): a created agent is (name, creating scene),
  // so its runtime props key `<agent>:<scene>` like a scene agent's.
  test('created agents of one name in two scenes keep their own props', () {
    f.run('''
      AgentCreate("Twin", "module_x", Vector(), Vector(), nil, false, false)
      AgentSetProperty("Twin", "Speed", 5)
      function b() end SceneOpen("b")
    ''');
    f.tick();
    f.run('''
      AgentCreate("Twin", "module_x", Vector(), Vector(), nil, false, false)
      rec(AgentGetProperty("Twin", "Speed"))
      function a() end SceneOpen("a")
    ''');
    f.tick();
    f.run('rec(AgentGetProperty("Twin", "Speed"))');
    expect(f.out, ['2.5', '5']);
    // A single-scene slice's main scene leaves its agents untagged (an
    // added scene's are tagged): the look reads untagged lights as the
    // game scene's.
    expect(
      f.session.slice.allAgents
          .where((e) => e.name == 'Twin')
          .map((e) => e.scene),
      [null, 'b.scene'],
    );
  });

  test(
    'a reset drops the closed state\'s destroy callbacks (lua_close frees them)',
    () {
      f.run(
        'AgentAddOnDestroyCallback("Other", function() rec("old state") end)',
      );
      f.session.loadScript('none');
      f.session.scriptManagerStep();
      f.run('function b() end SceneOpen("b")');
      f.tick(2);
      expect(f.out, isEmpty);
    },
  );
}
