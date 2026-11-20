import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// module_trigger.prop as shipped: a Selectable (via module_selectable,
/// here ±0.5) with the trigger box (−.5, 0, −.5)..(.5, .25, .5).
void _triggerSlice(SliceFixture fx) {
  fx.json('json/prop/module_trigger.prop.json', {
    'root': {
      'flags': 0,
      'parents': [
        {
          r'$handle': hex64(symbolOfLua('module_selectable.prop')),
          'file': 'module_selectable.prop',
        },
      ],
      'props': [
        for (final (k, t, v) in <(String, String, Object?)>[
          ('Trigger Entered Callback', 'String', ''),
          ('Trigger Exited Callback', 'String', ''),
          ('Trigger Target Name', 'String', ''),
          ('Game Selectable', 'bool', false),
          ('Trigger Enabled', 'bool', true),
          ('Extents Max', 'Vector3', [0.5, 0.25, 0.5]),
          ('Extents Min', 'Vector3', [-0.5, 0.0, -0.5]),
        ])
          {
            'key': {r'$sym': hex64(symbolOfLua(k))},
            'type': t,
            'value': v,
          },
      ],
    },
  });
}

/// Triggers: frame step 18 tests each trigger's box against its target's and
/// calls Enter/Exit as new threads.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(prepare: _triggerSlice);
    f.run('''
      function OnIn(a, b) rec("in", AgentGetName(a), b and AgentGetName(b) or "nil", PHASE()) end
      function OnOut(a, b) rec("out", AgentGetName(a), b and AgentGetName(b) or "nil") end
    ''');
  });
  tearDown(() => f.close());

  /// A trigger at the origin targeting [target] with OnIn/OnOut.
  void trigger({String target = 'Other', String enter = 'OnIn'}) => f.run('''
    t = AgentCreate("trig", "module_trigger.prop")
    AgentSetProperty(t, "Trigger Target Name", "$target")
    AgentSetProperty(t, "Trigger Entered Callback", "$enter")
    AgentSetProperty(t, "Trigger Exited Callback", "OnOut")
  ''');

  test('an overlapping target enters on the first update; leaving exits', () {
    trigger();
    f.tick();
    f.tick();
    f.run('AgentSetPos("Other", Vector(5, 0, 0))');
    f.tick();
    expect(f.out, ['in trig nil triggers', 'out trig nil']);
  });

  test('a disabled trigger is skipped and keeps its list', () {
    trigger();
    f.tick();
    f.run('''
      AgentSetProperty(t, "Trigger Enabled", false)
      AgentSetPos("Other", Vector(5, 0, 0))
    ''');
    f.tick(2);
    f.run('rec("enable"); AgentSetProperty(t, "Trigger Enabled", true)');
    f.tick();
    expect(f.out, ['in trig nil triggers', 'enable', 'out trig nil']);
  });

  test('a hidden target is not inside', () {
    trigger();
    f.tick();
    f.run('AgentHide("Other", true)');
    f.tick();
    f.run('AgentHide("Other", false)');
    f.tick();
    expect(f.out, [
      'in trig nil triggers',
      'out trig nil',
      'in trig nil triggers',
    ]);
  });

  test(
    'an empty target name tests every scene Selectable: (target, trigger)',
    () {
      trigger(target: '');
      f.tick();
      expect(f.out, ['in Other trig triggers']);
    },
  );

  test('an empty callback name calls <target>Entered<trigger>', () {
    trigger(enter: '');
    f.run('function OtherEnteredtrig(...) rec("concat", select("#", ...)) end');
    f.tick();
    expect(f.out, ['concat 0']);
  });

  test('a target-name change keeps the old entry, with no Exit', () {
    trigger();
    f.tick();
    f.run('''
      AgentSetProperty(t, "Trigger Target Name", "Hero")
      AgentSetPos("Other", Vector(5, 0, 0))
    ''');
    f.tick(2);
    f.run('rec("back"); AgentSetProperty(t, "Trigger Target Name", "Other")');
    f.tick();
    expect(f.out, ['in trig nil triggers', 'back', 'out trig nil']);
  });

  test('a destroyed target leaves the list with no Exit', () {
    trigger();
    f.tick();
    f.run('AgentDestroy("Other")');
    f.tick(2);
    expect(f.out, ['in trig nil triggers']);
    expect(f.session.triggers.single.inside, isEmpty);
  });

  // Minecraft2.exe's trigger test sends Exit to a target inside a disabled
  // trigger, as if it no longer overlapped (the snow golem's camera pitch
  // trigger stops its chore when the fight's last cutscene disables it).
  // (formats/telltale/engine-api/walking.md "Triggers")
  test('Minecraft2.exe: a disabled trigger sends its targets inside Exit', () {
    final g = SessionFixture(season: 's2', prepare: _triggerSlice);
    addTearDown(g.close);
    g.run('''
      function OnIn(a, b) rec("in", AgentGetName(a)) end
      function OnOut(a, b) rec("out", AgentGetName(a)) end
      t = AgentCreate("trig", "module_trigger.prop")
      AgentSetProperty(t, "Trigger Target Name", "Other")
      AgentSetProperty(t, "Trigger Entered Callback", "OnIn")
      AgentSetProperty(t, "Trigger Exited Callback", "OnOut")
    ''');
    g.tick();
    g.run('AgentSetProperty(t, "Trigger Enabled", false)');
    g.tick(2);
    g.run('rec("enable"); AgentSetProperty(t, "Trigger Enabled", true)');
    g.tick();
    expect(g.out, ['in trig', 'out trig', 'enable', 'in trig']);
  });
}
