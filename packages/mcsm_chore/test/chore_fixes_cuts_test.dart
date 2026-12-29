import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// A place [x] units along the first axis.
Map<String, Object?> _at(double x) => {
  r'$type': 'Transform',
  'mRot': [0.0, 0.0, 0.0, 1.0],
  'mTrans': [x, 0.0, 0.0],
};

/// A chore whose camera jumps at 2 s, with [resources] of [agent].
ChoreData _chore(
  List<Map<String, Object?>> resources, {
  String agent = 'Jesse',
}) => ChoreData.fromJson(
  chore(
    'c.chore',
    5,
    [
      resource(
        agentResource: true,
        flags: 0x10,
        values: [
          kv('float', 'contribution', [sample(0.0, 1.0, 1)]),
          kv('Transform', 'absoluteNode', [
            sample(0.0, _at(0), 1),
            sample(2.0, _at(9), 1),
          ]),
        ],
      ),
      ...resources,
    ],
    [
      ('cam_cutsceneChore', [0]),
      (agent, [for (var i = 0; i < resources.length; i++) i + 1]),
    ],
  ),
);

/// A clip with the keys [weight] of its weight and [clock] of its time.
Map<String, Object?> _clip(
  List<Map<String, Object?>> weight, [
  List<Map<String, Object?>>? clock,
]) => resource(
  file: 'walk.anm',
  typeCrc: TypeCrc.animation,
  values: [
    kv('float', 'contribution', weight),
    if (clock != null) kv('float', 'Time', clock),
  ],
);

List<(double, Object?, int)> _keys(ChoreData c, String track, [int r = 1]) => [
  for (final k in c.resources[r].controls[track]!.values.keys)
    (double.parse(k.time.toStringAsFixed(4)), k.value, k.tangent),
];

/// The time at which the switches after the cut at 2 s happen.
const _at2 = 2 + afterCut;

void main() {
  test('a switch soon after a cut happens just after the cut', () {
    // A step, then a pair of keys within a ten-thousandth of a second.
    final c = _chore([
      _clip([sample(0.0, 1.0, 1), sample(2.04, 0.0, 1)]),
      _clip([sample(0.0, 0.0), sample(2.0499, 0.0), sample(2.05, 1.0)]),
    ]);
    expect(settleAtCuts(c), 2);
    expect(_keys(c, 'contribution'), [(0, 1.0, 1), (_at2, 0.0, 1)]);
    // The game's first frame of the shot mostly has one that comes sooner.
    final soon = _chore([
      _clip([sample(0.0, 1.0, 1), sample(2.005, 0.0, 1)]),
    ]);
    expect(settleAtCuts(soon), 1);
    final early = soon.resources[1].controls['contribution']!.floats!;
    expect([early.evalFloat(2), early.evalFloat(2 + onCut)], [1, 0]);
    final w = c.resources[2].controls['contribution']!.floats!;
    expect([w.evalFloat(2), w.evalFloat(_at2), w.evalFloat(3)], [0, 1, 1]);
    expect(c.switches, isEmpty);
  });

  test('a track that begins after the cut keeps its first value before it', () {
    // A walk that ends in a stand after the camera's cut.
    final c = _chore([
      _clip([sample(2.03, 0.0), sample(2.0301, 1.0), sample(4.0, 1.0)]),
    ]);
    expect(settleAtCuts(c), 1);
    final w = c.resources[1].controls['contribution']!.floats!;
    expect(
      [
        for (final t in [0.0, 1.0, 2.0]) w.evalFloat(t),
      ],
      [0, 0, 0],
    );
    expect(
      [
        for (final t in [_at2, 2.02, 3.0, 5.0]) w.evalFloat(t),
      ],
      [1, 1, 1, 1],
    );
  });

  test('a way that starts after the cut keeps its time', () {
    final c = _chore([
      _clip([sample(0.0, 0.2, 1), sample(2.05, 0.6), sample(3.05, 1.0)]),
    ]);
    expect(settleAtCuts(c), 1);
    final w = c.resources[1].controls['contribution']!.floats!;
    expect(w.evalFloat(1.9), closeTo(0.2, 1e-6));
    expect(w.evalFloat(_at2), closeTo(0.6, 1e-6));
    expect(w.evalFloat(2.05), closeTo(0.6, 1e-6));
    expect(w.evalFloat(2.55), closeTo(0.8, 1e-3));
  });

  test('a walk goes to its end when nothing else places the character', () {
    ChoreData walks({required bool next}) {
      final c = _chore([
        _clip(
          [sample(1.0, 1.0, 1), sample(2.05, 0.0, 1)],
          [sample(1.05, 0.0), sample(2.05, 1.0)],
        ),
        if (next) _clip([sample(0.0, 0.0, 1), sample(2.05, 1.0, 1)]),
      ]);
      // Both clips move the character from a place of the scene.
      for (final r in c.resources.skip(1)) {
        r.targetedBlocking = c.resources[0].controls['absoluteNode'];
      }
      return c;
    }

    final alone = walks(next: false);
    expect(settleAtCuts(alone), 0);
    expect(alone.switches, contains(closeTo(2.05, 1e-6)));
    final followed = walks(next: true);
    expect(settleAtCuts(followed), 2);
    expect(followed.switches, isNot(contains(closeTo(2.05, 1e-6))));
  });

  test('a switch before the cut and one a tenth of a second after it stay', () {
    for (final t in [1.98, 2.11]) {
      final c = _chore([
        _clip([sample(0.0, 1.0, 1), sample(t, 0.0, 1)]),
      ]);
      expect(settleAtCuts(c), 0, reason: '$t');
      expect(_keys(c, 'contribution').last.$1, t);
      expect(c.switches, [t]);
    }
  });

  test('a clock that runs keeps its pace before the cut', () {
    final c = _chore([
      _clip(
        [sample(0.0, 1.0, 1)],
        [
          sample(0.0, 0.0),
          sample(2.0499, 0.5),
          sample(2.05, 0.9),
          sample(4.0, 1.0),
        ],
      ),
    ]);
    expect(settleAtCuts(c), 1);
    final t = c.resources[1].controls['Time']!.floats!;
    expect(t.evalFloat(1), closeTo(0.2439, 1e-3));
    expect(t.evalFloat(1.999), closeTo(0.4876, 1e-3));
    expect(t.evalFloat(_at2), closeTo(0.9, 1e-6));
  });

  test(
    'a clock that goes back within a frame after the cut is there at once',
    () {
      Map<String, Object?> walk(double end) => _clip(
        [sample(0.0, 1.0, 1)],
        [
          sample(0.0, 0.0),
          sample(2.0, 0.5),
          sample(end, 0.2),
          sample(5.0, 0.4),
        ],
      );
      final c = _chore([walk(2 + 1 / 60), walk(2.09)]);
      expect(settleAtCuts(c), 1);
      final clock = c.resources[1].controls['Time']!.floats!;
      expect(clock.evalFloat(1.999), closeTo(0.5, 1e-3));
      expect(clock.evalFloat(_at2), closeTo(0.2, 1e-3));
      expect(clock.evalFloat(5), closeTo(0.4, 1e-3));
      // A clip that runs backwards for longer keeps its way.
      final slow = c.resources[2].controls['Time']!.floats!;
      expect(slow.evalFloat(2.045), closeTo(0.35, 1e-2));
    },
  );

  test('a clip that starts its next cycle goes on as it was', () {
    final c = _chore([
      _clip(
        [sample(0.0, 1.0, 1)],
        [
          sample(0.0, 0.0),
          sample(2.0299, 1.0),
          sample(2.03, 0.0),
          sample(4.06, 1.0),
        ],
      ),
    ]);
    expect(settleAtCuts(c), 0);
    expect(c.switches, isEmpty);
  });

  test('a switch behind a move stays, and the frame is held until then', () {
    final c = _chore([
      resource(
        agentResource: true,
        flags: 8,
        values: [
          kv('float', 'Light Intensity', [
            sample(0.0, 0.0, 1),
            sample(2.01, 0.2),
            sample(2.04, 0.6, 1),
            sample(2.05, 0.0, 1),
          ]),
        ],
      ),
    ]);
    expect(settleAtCuts(c), 0);
    expect(c.switches.last, 2.05);
    expect(_keys(c, 'Light Intensity'), hasLength(4));
  });

  test('a place that the clip itself leads to stays with its cycle', () {
    final c = _chore([
      resource(
        file: 'run.anm',
        typeCrc: TypeCrc.animation,
        values: [
          kv('float', 'contribution', [sample(0.0, 1.0, 1)]),
          kv('float', 'Time', [
            sample(0.0, 0.0),
            sample(2.0339, 1.0, 1),
            sample(2.034, 0.0),
            sample(4.0, 1.0),
          ]),
          kv('Transform', 'absoluteNode', [
            sample(0.0, _at(0), 1),
            sample(2.034, _at(3), 1),
          ], flags: 0x7090000),
        ],
      ),
    ]);
    expect(settleAtCuts(c), 0);
    expect(c.switches, [2.034]);
  });

  test('a weight that fades in soon after the cut is whole at the cut', () {
    final c = _chore([
      _clip([sample(0.0, 0.0, 1), sample(2.0, 0.0), sample(2.03, 1.0, 1)]),
      // This one goes on after the time that a cut hides.
      _clip([sample(0.0, 0.0, 1), sample(2.0, 0.0), sample(2.25, 1.0, 1)]),
    ]);
    expect(settleAtCuts(c), 1);
    final w = c.resources[1].controls['contribution']!.floats!;
    expect([w.evalFloat(2), w.evalFloat(_at2)], [0, 1]);
    expect(_keys(c, 'contribution', 2), hasLength(3));
  });

  test('the start of a chore with a camera is a cut', () {
    Map<String, Object?> scene() => resource(
      agentResource: true,
      flags: 8,
      values: [
        kv('String', 'Active Camera', [sample(0.0, 'cam_a', 1)]),
      ],
    );
    ChoreData c(bool camera) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          if (camera) scene(),
          _clip([sample(0.0, 0.0, 1), sample(0.03, 1.0, 1)]),
        ],
        [
          ('Jesse', [camera ? 1 : 0]),
          if (camera) ('adv_a.scene', [0]),
        ],
      ),
    );
    final with_ = c(true), without = c(false);
    expect((settleAtCuts(with_), settleAtCuts(without)), (1, 0));
    final weight = with_.resources[1].controls['contribution']!.floats!;
    // The frame that begins the shot still has the game's own state.
    expect([weight.evalFloat(0), weight.evalFloat(afterCut)], [0, 1]);
    expect(with_.cuts, [0]);
  });

  test('the shot before that ends under the new one ends with the cut', () {
    Map<String, Object?> shot(
      int priority,
      List<Map<String, Object?>> weight,
    ) => resource(
      file: 'shot.chore',
      typeCrc: TypeCrc.chore,
      priority: priority,
      values: [kv('float', 'contribution', weight)],
    );
    ChoreData c(int last) => ChoreData.fromJson(
      chore(
        'c.chore',
        5,
        [
          shot(last, [sample(0.0, 1.0, 1), sample(2.0625, 0.0, 1)]),
          shot(2, [sample(0.0, 0.0, 1), sample(2.0, 1.0, 1)]),
        ],
        [
          ('cam_cutsceneChore', [0, 1]),
        ],
      ),
    );
    final under = c(1);
    expect(settleAtCuts(under), 1);
    expect(_keys(under, 'contribution', 0), [(0, 1.0, 1), (_at2, 0.0, 1)]);
    expect(_keys(under, 'contribution'), [(0, 0.0, 1), (2, 1.0, 1)]);
    // No frame waits for a second cut.
    expect([...under.cuts, ...under.switches], [2]);
    // The end of the one that counts more is a cut of its own.
    final over = c(3);
    expect(settleAtCuts(over), 0);
    expect(over.cuts, [2.0625]);
  });

  test('sounds and the interface stay', () {
    final line = resource(
      resName: '00000000000000aa',
      typeCrc: TypeCrc.languageRes,
      values: [
        kv('float', 'contribution', [
          sample(0.0, 0.0, 1),
          sample(2.03, 1.0, 1),
        ]),
      ],
    );
    expect(settleAtCuts(_chore([line])), 0);
    final shows = _clip([sample(0.0, 0.0, 1), sample(2.03, 1.0, 1)]);
    expect(settleAtCuts(_chore([shows], agent: 'ui_icon')), 0);
    expect(settleAtCuts(_chore([shows], agent: 'audio_wind')), 0);
    expect(settleAtCuts(_chore([shows])), 1);
  });
}
