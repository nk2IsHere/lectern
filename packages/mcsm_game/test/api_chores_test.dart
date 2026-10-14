import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  test('ChorePlay: 100 with one argument, nil priority is 0', () {
    f.run('''
      rec(ControllerGetPriority(ChorePlay("long")),
          ControllerGetPriority(ChorePlay("long", nil)),
          ControllerGetPriority(ChorePlay("long.chore", "7")),
          ChorePlay("missing"))
    ''');
    expect(f.out, ['100 0 7 nil']);
  });

  test('ChorePlay remaps agent pairs while i < nargs', () {
    f.run('ChorePlay("long", 1, "Hero", "Other", "odd")');
    final inst = f.session.runtime.engine.playing.last;
    expect([for (final a in inst.agents) a.sceneAgent], ['Other']);
  });

  test('ChoreGetAgents is 0-based', () {
    f.run(
      'local t = ChoreGetAgents("long"); rec(t[0], t[1], ChoreGetAgents("nope"))',
    );
    expect(f.out, ['Hero nil nil']);
  });

  test('ChorePlayAndWait resumes in the controllers step after the end', () {
    f.run(
      'ThreadStart(function() ChorePlayAndWait("short"); rec("done", PHASE()) end)',
    );
    f.tick(8);
    expect(f.out, ['done controllers']);
  });

  test('ControllerKill releases a ControllerWait waiter at once (nested)', () {
    f.run('''
      c = ChorePlay("long")
      ThreadStart(function() ControllerWait(c); rec("released") end)
      rec("before"); ControllerKill(c); rec("after")
    ''');
    expect(f.out, ['before', 'released', 'after']);
  });

  test('ControllerStop leaves a waiter blocked', () {
    f.run('''
      c = ChorePlay("long")
      ThreadStart(function() ControllerWait(c); rec("released") end)
      ControllerStop(c)
    ''');
    f.tick(3);
    expect(f.out, isEmpty);
  });

  test(
    'IsPlaying: fresh and paused count; a finished controller reads as missing',
    () {
      f.run('''
      c = ChorePlay("short")
      rec(ControllerIsPlaying(c))
      ControllerPause(c); rec(ControllerIsPlaying(c), ControllerIsPaused(c))
      ControllerPlay(c)
    ''');
      f.tick(10);
      f.run(
        'rec(ControllerIsPlaying(c), ControllerGetTime(c), ControllerGetLength(c))',
      );
      expect(f.out, ['true', 'true true', 'false 0 nil']);
    },
  );

  test('ControllerFadeOut(c, 0) finishes now without releasing waiters', () {
    f.run('''
      c = ChorePlay("long")
      ThreadStart(function() ControllerWait(c); rec("released") end)
      ControllerFadeOut(c, 0)
      rec(ControllerIsPlaying(c))
    ''');
    f.tick(3);
    expect(f.out, ['false']);
  });

  test('time getters and setters', () {
    f.run('''
      c = ChorePlay("long")
      ControllerSetTime(c, 4)
      rec(ControllerGetTime(c), ControllerGetLength(c))
      ControllerSetTimePercent(c, 0.25)
      rec(ControllerGetTime(c), ResourceGetName(ControllerGetChore(c)))
    ''');
    expect(f.out, ['4 10', '2.5 long.chore']);
  });

  test("ControllerSetScene scales the advance by the scene's time scale", () {
    f.session.scenes.scene('a')!.timeScale = 0.5;
    f.run('c = ChorePlay("long"); ControllerSetScene(c, "a")');
    f.tick(3);
    f.run('rec(ControllerGetTime(c))');
    expect(double.parse(f.out.single), closeTo(1 / 30, 1e-6));
  });

  test('the idle slot defaults are set through their tables', () {
    f.run('''
      local bg = IdleGetSlotDefaults("Idle Defaults: Background Slot")
      IdleSetSlotDefaultsBasePriority(bg, -500)
      IdleSetSlotDefaultsTransitionStyle(bg, "in", "immediate")
      local s3 = IdleGetSlotDefaults("Idle Defaults: Idle Slot 3")
      IdleSetSlotDefaultsTransitionStyle(s3, "out", "linear")
      rec(IdleGetSlotDefaults("nope"))
    ''');
    final d = f.session.runtime.idle.defaults;
    expect(d[1]!.basePriority, -500);
    expect(d[1]!.inStyle.name, 'immediate');
    expect(d[4]!.outStyle.name, 'linear');
    expect(f.out, ['nil']);
  });

  test(
    "a character's base layers play from its creation until its scene closes",
    () {
      List<(String, int)> layers() => [
        for (final i in f.session.runtime.engine.playing)
          if (i.data.name == 'walker_idle.chore')
            (i.agents.single.sceneAgent, i.controller.priority),
      ];
      // Torch: a mesh agent with a WalkAnimator plays its idle too.
      expect(layers(), [
        ('Walker', -1000),
        ('Walker', -598),
        ('Torch', -1000),
      ]);
      f.run('function b() end SceneOpen("b")');
      f.tick(2);
      expect(layers(), isEmpty);
    },
  );
}
