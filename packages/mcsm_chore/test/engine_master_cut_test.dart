import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('master cuts (Chore::Play → GetMasterCut)', () {
    // The file's own top level: Reuben visible true, 2 s. The embedded master
    // cut (resource flags 0x5000): Reuben visible false, 3 s.
    Map<String, Object?> top({bool enabled = true, bool embed = true}) => chore(
      'c.chore',
      2,
      [
        resource(
          resName: '3333333333333333',
          agentResource: true,
          flags: 0x8,
          priority: 100000,
          values: [
            kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
          ],
        ),
        resource(
          resName: '4444444444444444',
          flags: 0x5000,
          enabled: enabled,
          embedded: true,
          embeddedChore: embed
              ? chore(
                  '(Post Ratings) c.chore',
                  3,
                  [
                    resource(
                      resName: '5555555555555555',
                      agentResource: true,
                      flags: 0x8,
                      priority: 100000,
                      values: [
                        kv('bool', 'Runtime: Visible', [sample(0, false, 1)]),
                      ],
                    ),
                  ],
                  [
                    ('Reuben', [0]),
                  ],
                )
              : null,
        ),
      ],
      [
        ('Reuben', [0]),
      ],
    );

    test('play runs the first 0x4000 resource\'s embedded chore: its '
        'length, agents and keys', () {
      fx.chore('c.chore', top());
      final e = engine();
      final c = e.play('c.chore');
      expect(c.length, 3);
      expect(e.lastCut, '(Post Ratings) c.chore');
      e.advance(1 / 30); // the play frame
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], false);
    });

    // Minecraft2.exe: the owner's agent rule keeps the agent out of a cut
    // whose own agents carry no rules (EngineRules.cutsTakeOwnerRules).
    List<String> cutAgents(EngineRules rules) {
      final t = top();
      ((t[r'$extra'] as Map)['agents'] as List)[0]['mAgentEnabledRule'] = rule(
        [('logic_game', 'aa1d549e1dba68cc', 'bool', true)],
      );
      fx.chore('c.chore', t);
      final e = engine()
        ..rules = rules
        ..ruleTest = (_) => false;
      e.play('c.chore');
      e.advance(1 / 30);
      return e.evaluate().keys.toList();
    }

    test('Minecraft2.exe: a cut\'s agent takes its owner\'s enabled rule', () {
      expect(cutAgents(EngineRules.minecraft2), isNot(contains('Reuben')));
    });

    test('GameApp.exe: the cut\'s empty rule enables its agent', () {
      expect(cutAgents(EngineRules.gameApp), contains('Reuben'));
    });

    test('a disabled master-cut resource still substitutes (mbEnabled is '
        'not tested, 0x6ec000)', () {
      fx.chore('c.chore', top(enabled: false));
      expect(engine().play('c.chore').length, 3);
    });

    test('a master-cut resource without an embedded chore falls back to the '
        'top level with a problem', () {
      fx.chore('c.chore', top(embed: false));
      final e = engine();
      expect(e.play('c.chore').length, 2);
      expect(e.lastCut, isNull);
      expect(e.problems.where((p) => p.contains('master cut')), isNotEmpty);
    });

    // outer.chore nests c.chore over 2 s; [flags] is the nested resource's
    // mFlags (0x2000: a cut's own original).
    Map<String, Object?> outer({int flags = 0}) => chore(
      'outer.chore',
      2,
      [
        resource(
          file: 'c.chore',
          typeCrc: TypeCrc.chore,
          flags: flags,
          resLength: 2,
          values: [
            kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)]),
          ],
        ),
      ],
      [
        ('Reuben', [0]),
      ],
    );

    bool visibleNested(EngineRules rules, {int flags = 0}) {
      fx.chore('c.chore', top());
      fx.chore('outer.chore', outer(flags: flags));
      final e = engine()
        ..rules = rules
        ..play('outer.chore');
      e.advance(1 / 30); // the play frame
      return e.evaluate()['Reuben']!.properties['Runtime: Visible'] as bool;
    }

    test('GameApp.exe: a nested chore plays its own top level, not its '
        'master cut', () {
      expect(visibleNested(EngineRules.gameApp), true);
    });

    test('Minecraft2.exe: a nested chore of another file plays its master '
        'cut', () {
      expect(visibleNested(EngineRules.minecraft2), false);
    });

    test('Minecraft2.exe: a cut\'s own original (0x2000) plays the top '
        'level', () {
      expect(visibleNested(EngineRules.minecraft2, flags: 0x2000), true);
    });
  });
}
