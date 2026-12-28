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

  group('lenses', () {
    ChoreData camera(Map<String, Object?> values) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          _own([(0, 0), (2, 9)]),
          resource(agentResource: true, flags: 8, values: [values]),
        ],
        [
          ('cam_cutsceneChore', [0, 1]),
        ],
      ),
    );
    List<double> times(ChoreData c, String name) => [
      for (final k in c.resources[1].controls[name]!.values.keys) k.time,
    ];

    test('a lens that changes beside the cut changes on the cut', () {
      for (final t in [1.93, 1.9996, 2.003, 2.08]) {
        final c = camera(
          kv('String', 'Lens', [sample(0.0, 'a', 1), sample(t, 'b', 1)]),
        );
        expect(holdLensesToCuts(c), 1, reason: '$t');
        expect(times(c, 'Lens'), [0, 2]);
      }
      final far = camera(
        kv('String', 'Lens', [sample(0.0, 'a', 1), sample(2.2, 'b', 1)]),
      );
      expect(holdLensesToCuts(far), 0);
    });

    test('a focus that eases stays, a fast switch of it moves as a pair', () {
      final eased = camera(
        kv('float', 'Focus', [sample(1.0, 1.0, 2), sample(2.05, 3.0, 2)]),
      );
      expect(holdLensesToCuts(eased), 0);
      final fast = camera(
        kv('float', 'Focus', [
          sample(0.0, 1.0, 2),
          sample(2.0499, 1.0, 2),
          sample(2.05, 3.0, 2),
        ]),
      );
      expect(holdLensesToCuts(fast), 1);
      expect(times(fast, 'Focus').last, 2);
      expect(times(fast, 'Focus')[1], closeTo(1.9999, 1e-6));
    });
  });

  group('gaps', () {
    /// Jesse has places of his own until [end] and a clip from [start] on.
    ChoreData walk(
      double end,
      double start, {
      List<(double, double)> places = const [(0, 0)],
      String name = 'c.chore',
    }) => ChoreData.fromJson(
      chore(
        name,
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
              kv('Transform', 'absoluteNode', [
                for (final (t, x) in places) sample(t, _at(x), 1),
              ]),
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

    test('a chore whose clock is the place of the player stays', () {
      for (final (name, to) in [
        ('env_x_cs_1.chore', 2.2001),
        ('bg_x_navCam_choreBox_z.chore', 2.0),
        ('cam_nav_farm_x_depth.chore', 2.0),
      ]) {
        final c = walk(2, 2.2, name: name);
        fixChore(c);
        expect(end(c), closeTo(to, 1e-9));
      }
    });

    test('a clip that starts within a millisecond starts at once', () {
      final c = walk(2, 2);
      expect(holdPlacesOverGaps(c), 1);
      expect(end(c), 2);
      final weight = c.resources[1].controls['contribution']!.floats!;
      expect(weight.evalFloat(2), 1);
      expect(weight.evalFloat(1.9998), 0);
    });

    /// Jesse's own places end at 2 s, where a later place is keyed, and his
    /// clip starts at 2.2 s and at the place [clip]. The camera cuts at [cut].
    ChoreData late(double cut, {double clip = 8}) => ChoreData.fromJson(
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
                sample(2.0, 0.0, 1),
                sample(4.0, 1.0, 1),
              ]),
              kv('Transform', 'absoluteNode', [
                sample(0.0, _at(0), 1),
                sample(2.0, _at(9), 1),
              ]),
            ],
          ),
          resource(
            file: 'walk.anm',
            typeCrc: TypeCrc.animation,
            values: [
              kv('float', 'contribution', [
                sample(0.0, 0.0, 1),
                sample(2.2, 1.0, 1),
              ]),
              kv('Transform', 'absoluteNode', [
                sample(2.2, _at(clip), 1),
              ], flags: 0x7090000),
            ],
          ),
          _own([(0, 0), (cut, 9)]),
        ],
        [
          ('Jesse', [0, 1]),
          ('cam_cutsceneChore', [2]),
        ],
      ),
    );

    test('a later place that is keyed at the end moves unless a cut asks for '
        'it', () {
      for (final (cut, place) in [(3.0, 2.2), (2.0, 2.0)]) {
        final c = late(cut);
        expect(holdPlacesOverGaps(c), 1);
        final own = c.resources[0].controls;
        expect(own['contribution']!.values.timeAt(1), closeTo(2.2, 1e-9));
        expect(own['absoluteNode']!.values.timeAt(1), closeTo(place, 1e-9));
      }
    });

    test('a place keyed at a cut moves when the next clip starts nearer to the '
        'one before', () {
      final c = late(2, clip: 0.5);
      expect(holdPlacesOverGaps(c), 1);
      final own = c.resources[0].controls;
      expect(own['contribution']!.values.timeAt(1), closeTo(2.2, 1e-9));
      expect(own['absoluteNode']!.values.timeAt(1), closeTo(2.2, 1e-9));
    });

    test('the first place of a chore counts from its start', () {
      final c = walk(0.0001, 0.2, places: [(0, 0), (0.0001, 5)]);
      expect(holdPlacesOverGaps(c), 1);
      final own = c.resources[0].controls;
      expect(own['contribution']!.values.timeAt(1), closeTo(0.2001, 1e-9));
      expect(own['absoluteNode']!.values.timeAt(1), 0.0001);
    });

    test('a clip that starts its next cycle in the gap does not count on', () {
      Map<String, Object?> clip(List<Map<String, Object?>> keys, double x) =>
          resource(
            file: 'walk.anm',
            typeCrc: TypeCrc.animation,
            values: [
              kv('float', 'contribution', keys),
              if (x == 0)
                kv('float', 'Time', [
                  sample(0.0, 0.0, 2),
                  sample(2.0, 1.0, 2),
                  sample(2.0001, 0.0, 2),
                  sample(4.0, 1.0, 2),
                ]),
              kv('Transform', 'absoluteNode', [
                sample(0.0, _at(x), 1),
              ], flags: 0x7090000),
            ],
          );
      final c = ChoreData.fromJson(
        chore(
          'c.chore',
          5,
          [
            clip([sample(0.0, 1.0, 1), sample(2.0, 0.0, 1)], 0),
            clip([sample(0.0, 0.0, 1), sample(2.2, 1.0, 1)], 3),
          ],
          [
            ('Enderman06', [0, 1]),
          ],
        ),
      );
      expect(holdPlacesOverGaps(c), 0);
      expect(end(c), 2);
    });

    test('a longer gap and an overlap stay', () {
      for (final start in [2.4, 1.9]) {
        final c = walk(2, start);
        expect(holdPlacesOverGaps(c), 0);
        expect(end(c), 2);
      }
    });
  });

  test('a clip counts in full until it ends and its clock steps back', () {
    ChoreData clip(List<Map<String, Object?>> values) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          resource(
            file: 'walk.anm',
            typeCrc: TypeCrc.animation,
            priority: 1,
            values: values,
          ),
        ],
        [
          ('Petra', [0]),
        ],
      ),
    );
    final c = clip([
      kv('float', 'contribution', [
        sample(0.0, 0.0, 2),
        sample(0.0001, 1.0, 4),
        sample(1.9999, 1.0, 4),
        sample(2.0, 0.0, 2),
      ]),
      kv('float', 'Time', [
        sample(0.0, 0.0, 2),
        sample(0.8, 1.0, 2),
        sample(0.8001, 0.0, 2),
        sample(1.6, 1.0, 2),
      ]),
    ]);
    expect(switchAtOnce(c), 2);
    final weight = c.resources[0].controls['contribution']!.floats!;
    expect(weight.evalFloat(0.00005), inExclusiveRange(0.4, 0.7));
    expect(weight.evalFloat(1.99995), 1);
    expect(weight.evalFloat(2), 0);
    final clock = c.resources[0].controls['Time']!.floats!;
    expect(clock.evalFloat(0.4), closeTo(0.5, 1e-6));
    expect(clock.evalFloat(0.80005), 1);
    expect(clock.evalFloat(0.8001), 0);
    // What places the agent starts at once too.
    final placed = clip([
      kv('float', 'contribution', [
        sample(1.0, 0.0, 2),
        sample(1.0003, 1.0, 2),
      ]),
      kv('Transform', 'absoluteNode', [
        sample(1.0, _at(3), 1),
      ], flags: 0x7090000),
    ]);
    expect(switchAtOnce(placed), 1);
    final start = placed.resources[0].controls['contribution']!.floats!;
    expect(start.evalFloat(1.0002), 0);
    expect(start.evalFloat(1.0003), 1);
    // A slow end stays a fade.
    final slow = clip([
      kv('float', 'contribution', [sample(1.0, 1.0, 2), sample(1.2, 0.0, 2)]),
    ]);
    expect(switchAtOnce(slow), 0);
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
