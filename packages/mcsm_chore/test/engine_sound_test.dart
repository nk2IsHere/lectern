import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  test('voice and sound resources start and end as events', () {
    fx
      ..clip(
        '7',
        x: 0,
        sidecar: {
          'values': [
            {
              'name': 'adabdb16901a7989',
              'kind': 'property',
              'value': kv('String', 'adabdb16901a7989', [
                sample(0, 'AA', 1),
                sample(0.5, 'MM', 1),
              ]),
            },
          ],
        },
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            resource(
              resName: 'bbbb000000000007',
              typeCrc: TypeCrc.languageRes,
              resLength: 2,
              values: [
                kv('float', 'Time', [sample(1, 0.0), sample(3, 1.0)]),
                kv('float', 'contribution', [
                  sample(1, 0.0),
                  sample(1, 1.0),
                  sample(3, 1.0),
                  sample(3, 0.0),
                ]),
              ],
            ),
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 1,
              blocks: [(0.5, 1.5)],
              values: [
                kv('float', 'contribution', [
                  sample(0.5, 0.0),
                  sample(0.5, 1.0),
                  sample(1.5, 1.0),
                  sample(1.5, 0.0),
                ]),
              ],
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final e = engine();
    final log = <(String, String, String, double)>[];
    e.events.listen(
      (ev) => log.add((
        ev is ResourceStarted ? 'start' : 'end',
        ev.nameCrc,
        ev.agent,
        ev.choreTime,
      )),
    );
    final s = playTo(e, 'c.chore', 1.6);
    expect(s['Jesse']!.properties['Speaker - Mouth Shape'], 'MM');
    for (var k = 0; k < 60; k++) {
      e.advance(1 / 30);
      e.evaluate();
    }
    void expectTimes(String crc, double start, double? end) {
      final l = log.where((x) => x.$2 == crc).toList();
      expect(
        [for (final x in l) (x.$1, x.$3)],
        [('start', 'Jesse'), if (end != null) ('end', 'Jesse')],
      );
      expect(l[0].$4, closeTo(start, 1 / 30 + 1e-9));
      if (end != null) expect(l[1].$4, closeTo(end, 1 / 30 + 1e-9));
    }

    expectTimes('bbbb000000000007', 1, 3);
    // A one-shot isn't stopped at its block's end (0x7b1650): it ends with
    // the chore.
    expectTimes('aaaa000000000001', 0.5, null);
    for (var k = 0; k < 30; k++) {
      e.advance(1 / 30);
      e.evaluate();
    }
    expect(log.last, ('end', 'aaaa000000000001', 'Jesse', 4.0));
  });

  test('a sound starts once per block entered, not when its Time runs back '
      '(Ep101 kickedOut_1 cut 2 applause between its blocks)', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        6,
        [
          resource(
            resName: 'aaaa000000000001',
            typeCrc: TypeCrc.soundEvent,
            resLength: 1,
            blocks: [(1, 2), (4, 5)],
            values: [
              kv('float', 'Time', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(4, 0.0),
                sample(5, 1.0),
              ]),
              kv('float', 'contribution', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(4, 0.0),
                sample(4.001, 1.0),
                sample(5, 0.0),
              ]),
            ],
          ),
          resource(
            resName: 'bbbb000000000007',
            typeCrc: TypeCrc.languageRes,
            resLength: 1,
            blocks: [(1, 2)],
            values: [
              kv('float', 'Time', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(3, 0.0),
              ]),
              kv('float', 'contribution', [
                sample(1, 0.0),
                sample(1, 1.0),
                sample(3, 1.0),
                sample(3, 0.0),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0, 1]),
        ],
      ),
    );
    final e = engine();
    final log = <(String, String, double)>[];
    e.events.listen(
      (ev) => log.add((
        ev is ResourceStarted ? 'start' : 'end',
        ev.nameCrc,
        ev.choreTime,
      )),
    );
    playTo(e, 'c.chore', 0);
    for (var k = 0; k < 330; k++) {
      e.advance(1 / 60);
      e.evaluate();
    }
    final sound = [
      for (final x in log)
        if (x.$2 == 'aaaa000000000001') x,
    ];
    expect([for (final x in sound) x.$1], ['start', 'start']);
    expect(sound[0].$3, closeTo(1, 1 / 60 + 1e-9));
    expect(sound[1].$3, closeTo(4, 1 / 60 + 1e-9));
    // The subtitle window follows the contribution only (0x6d9fe0).
    final line = [
      for (final x in log)
        if (x.$2 == 'bbbb000000000007') x,
    ];
    expect([for (final x in line) x.$1], ['start', 'end']);
    expect(line[1].$3, closeTo(3, 1 / 60 + 1e-9));
  });

  Map<String, Object?> mouth(String v, {int flags = 0x5080000}) => {
    'values': [
      {
        'name': 'adabdb16901a7989',
        'kind': 'property',
        'flags': flags,
        'value': kv('String', 'adabdb16901a7989', [
          sample(0, v, 1),
        ], flags: flags),
      },
    ],
  };

  test('a voice line runs at priority 10000: its mouth beats a mood at 95', () {
    fx
      ..clip('7', x: 0, sidecar: mouth('AA'))
      ..clip('mood', x: 0, sidecar: mouth('Happy'))
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('mood', 95, groups: {'AG_Face': 1}),
            resource(
              resName: 'bbbb000000000007',
              typeCrc: TypeCrc.languageRes,
              resLength: 4,
              priority: 1,
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final e = engine();
    final s = playTo(e, 'c.chore', 1);
    expect(s['Jesse']!.properties['Speaker - Mouth Shape'], 'AA');
    expect(e.playing.single.bindings.last.controller.priority, 10000);
  });

  test(
    'properties under a group include are kept (the shipped preference)',
    () {
      fx
        ..clip('mood', x: 0, sidecar: mouth('Happy'))
        ..chore(
          'c.chore',
          chore(
            'c.chore',
            4,
            [
              anm('mood', 95, groups: {'AG_Face': 1}),
            ],
            [
              ('Jesse', [0]),
            ],
          ),
        );
      expect(
        playTo(
          engine(),
          'c.chore',
          1,
        )['Jesse']!.properties['Speaker - Mouth Shape'],
        'Happy',
      );
      final off = ChoreEngine(
        SliceIndex(fx.path),
        groupFilterIncludesNonSkeleton: false,
      );
      expect(
        playTo(off, 'c.chore', 1)['Jesse']!.properties['Speaker - Mouth Shape'],
        isNull,
      );
    },
  );

  test('an additive (0x10000) string value never shows', () {
    fx
      ..clip('base', x: 0, sidecar: mouth('MM'))
      ..clip('add', x: 0, sidecar: mouth('O', flags: 0x5090000))
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('base', 10), anm('add', 90)],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    expect(
      playTo(
        engine(),
        'c.chore',
        1,
      )['Jesse']!.properties['Speaker - Mouth Shape'],
      'MM',
    );
  });
}
