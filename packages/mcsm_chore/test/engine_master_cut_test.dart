import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('master cuts (Chore::Play 0x6eda60 → GetMasterCut 0x6ec000)', () {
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

    test('a nested chore plays its own top level, not its master cut '
        '(0x6ede50)', () {
      fx.chore('c.chore', top());
      fx.chore(
        'outer.chore',
        chore(
          'outer.chore',
          2,
          [
            resource(
              file: 'c.chore',
              typeCrc: TypeCrc.chore,
              resLength: 2,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)]),
              ],
            ),
          ],
          [
            ('Reuben', [0]),
          ],
        ),
      );
      final e = engine()..play('outer.chore');
      e.advance(1 / 30); // the play frame
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], true);
    });
  });
}
