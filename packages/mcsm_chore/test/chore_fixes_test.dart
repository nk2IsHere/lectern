import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// A place [x] units along the first axis.
Map<String, Object?> _at(double x) => {
  r'$type': 'Transform',
  'mRot': [0.0, 0.0, 0.0, 1.0],
  'mTrans': [x, 0.0, 0.0],
};

/// An agent's own places, stepped.
Map<String, Object?> _own(List<(double, double)> keys) => resource(
  agentResource: true,
  flags: 0x10,
  values: [
    kv('float', 'contribution', [sample(0.0, 1.0, 1)]),
    kv('Transform', 'absoluteNode', [
      for (final (t, x) in keys) sample(t, _at(x), 1),
    ]),
  ],
);

/// A chore whose camera jumps at 2 s and in which Jesse has [keys].
ChoreData _chore(List<(double, double)> keys) => ChoreData.fromJson(
  chore(
    'c.chore',
    5,
    [
      _own([(0, 0), (2, 9)]),
      _own(keys),
    ],
    [
      ('cam_cutsceneChore', [0]),
      ('Jesse', [1]),
    ],
  ),
);

List<double> _times(ChoreData c) => [
  for (final k in c.resources[1].controls['absoluteNode']!.values.keys) k.time,
];

void main() {
  test('a jump up to a tenth of a second beside the cut goes on the cut', () {
    for (final t in [1.92, 1.9997, 2.0003, 2.09]) {
      final c = _chore([(0, 0), (t, 1), (4, 1)]);
      expect(holdPlacesToCuts(c), 1, reason: '$t');
      expect(_times(c), [0, 2, 4]);
    }
  });

  test('a jump farther away and a small one stay', () {
    for (final keys in [
      [(0.0, 0.0), (2.11, 1.0)],
      [(0.0, 0.0), (2.05, 0.05)],
    ]) {
      final c = _chore(keys);
      expect(holdPlacesToCuts(c), 0, reason: '$keys');
      expect(_times(c), [for (final (t, _) in keys) t]);
    }
  });

  test('a jump does not pass another key on its way', () {
    final c = _chore([(0, 0), (2.02, 0.05), (2.05, 1)]);
    expect(holdPlacesToCuts(c), 0);
    expect(_times(c), [0, 2.02, 2.05]);
  });

  test('a clip that takes over from the places moves with them', () {
    Map<String, Object?> weight(List<Map<String, Object?>> samples) =>
        kv('float', 'contribution', samples);
    final c = ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          _own([(0, 0), (2, 9)]),
          resource(
            agentResource: true,
            flags: 0x10,
            values: [
              weight([sample(0.0, 1.0, 1), sample(2.03, 0.0, 1)]),
              kv('Transform', 'absoluteNode', [sample(0.0, _at(0), 1)]),
            ],
          ),
          resource(
            file: 'walk.anm',
            typeCrc: TypeCrc.animation,
            values: [
              weight([sample(2.0299, 0.0), sample(2.03, 1.0, 1)]),
              kv('Transform', 'absoluteNode', [
                sample(2.03, _at(3), 1),
              ], flags: 0x7090000),
            ],
          ),
        ],
        [
          ('cam_cutsceneChore', [0]),
          ('Jesse', [1, 2]),
        ],
      ),
    );
    expect(holdPlacesToCuts(c), 1);
    List<double> times(int r) => [
      for (final k in c.resources[r].controls['contribution']!.values.keys)
        k.time,
    ];
    expect(times(1), [0, 2]);
    expect(times(2), [closeTo(1.9999, 1e-9), 2]);
  });

  test('a jump of an agent that is hidden meanwhile stays', () {
    ChoreData arrow(bool shown) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          _own([(0, 0), (2, 9)]),
          _own([(0, 0), (2.05, 1)]),
          resource(
            agentResource: true,
            flags: 8,
            values: [
              kv('bool', 'Runtime: Visible', [
                sample(0.0, shown, 1),
                sample(2.05, true, 1),
              ]),
            ],
          ),
        ],
        [
          ('cam_cutsceneChore', [0]),
          ('obj_arrow', [1, 2]),
        ],
      ),
    );
    expect(holdPlacesToCuts(arrow(false)), 0);
    expect(holdPlacesToCuts(arrow(true)), 1);
  });

  group('gaps', () {
    /// Jesse has places of his own until [end] and a clip from [start] on.
    ChoreData walk(double end, double start) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          resource(
            agentResource: true,
            flags: 0x10,
            values: [
              kv('float', 'contribution', [
                sample(0.0, 1.0, 1),
                sample(end, 0.0, 1),
              ]),
              kv('Transform', 'absoluteNode', [sample(0.0, _at(0), 1)]),
            ],
          ),
          resource(
            file: 'walk.anm',
            typeCrc: TypeCrc.animation,
            values: [
              kv('float', 'contribution', [
                sample(start, 0.0),
                sample(start + 1e-4, 1.0, 1),
              ]),
              kv('Transform', 'absoluteNode', [
                sample(start, _at(3), 1),
              ], flags: 0x7090000),
            ],
          ),
        ],
        [
          ('Jesse', [0, 1]),
        ],
      ),
    );
    double end(ChoreData c) =>
        c.resources[0].controls['contribution']!.values.timeAt(1);

    test('the places of an agent count until its clip starts', () {
      final c = walk(2, 2.2);
      expect(holdPlacesOverGaps(c), 1);
      expect(end(c), closeTo(2.2001, 1e-9));
    });

    test('a longer gap and an overlap stay', () {
      for (final start in [2.4, 1.9]) {
        final c = walk(2, start);
        expect(holdPlacesOverGaps(c), 0);
        expect(end(c), 2);
      }
    });
  });

  test('a mesh that shows for a millisecond does not, an emitter does', () {
    ChoreData shield(String agent) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          resource(
            agentResource: true,
            flags: 8,
            values: [
              kv('bool', 'Runtime: Visible', [
                sample(0.0, false, 1),
                sample(1.0, true, 1),
                sample(1.001, false, 1),
                sample(3.0, true, 1),
              ]),
            ],
          ),
        ],
        [
          (agent, [0]),
        ],
      ),
    );
    final c = shield('obj_shield');
    expect(dropFlashes(c), 1);
    final v = c.resources[0].controls['Runtime: Visible']!.values;
    expect(
      [for (var i = 0; i < 4; i++) v.valueAt(i)],
      [
        false, false, false, true, //
      ],
    );
    expect(dropFlashes(shield('fx_smoke')), 0);
  });
}
