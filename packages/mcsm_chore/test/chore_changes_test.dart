import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A chore with the clip `Walk.anm` for Jesse and Petra that counts from 1 to
/// 3 s, and with a track of Jesse's own.
ChoreData _chore() => ChoreData.fromJson(
  chore(
    'c.chore',
    5,
    [
      resource(
        file: 'Walk.anm',
        typeCrc: TypeCrc.animation,
        priority: 1,
        values: [
          kv('float', 'contribution', [
            sample(1.0, 0.0),
            sample(2.0, 1.0, 4),
            sample(3.0, 0.0),
          ]),
        ],
      ),
    ],
    [
      ('Jesse', [0]),
      ('Petra', [0]),
    ],
  ),
);

List<(double, Object?, int)> _keys(ChoreData c) => [
  for (final k in c.resources[0].controls['contribution']!.values.keys)
    (k.time, k.value, k.tangent),
];

List<String> _apply(
  ChoreData c,
  String keys, {
  String who = 'clip: walk.ANM',
}) => applyChoreChanges(
  c,
  readModChores(
    '- {chore: c.chore, $who, track: Contribution, keys: [$keys]}',
    mod: 'fixes',
  ),
);

void main() {
  test('a key gets a new time, value and tangent, and a new key its place', () {
    final c = _chore();
    expect(
      _apply(
        c,
        '{at: 2.00004, was: 1, to: 1.5, now: 0.5, tangent: stepped}, '
        '{at: 1.75, now: 1, tangent: linear}',
      ),
      isEmpty,
    );
    expect(_keys(c), [(1, 0, 2), (1.5, 0.5, 1), (1.75, 1, 2), (3, 0, 2)]);
  });

  test('a change that does not fit is left out as a whole', () {
    String left(String keys, {String who = 'clip: Walk.anm'}) {
      final c = _chore(), before = _keys(c);
      final lines = _apply(c, keys, who: who);
      expect(_keys(c), before);
      return lines.single;
    }

    const fits = '{at: 2, was: 1, to: 2.5}';
    expect(
      left('$fits, {at: 3, was: 1, now: 0}'),
      'mod fixes: a change of c.chore is left out, the contribution of '
      'walk.anm has no key at 3.0 s with the value of the record',
    );
    expect(left('{at: 2, was: 1, to: 3.5}'), contains('would pass the key'));
    expect(left('{at: 2, now: 1, tangent: flat}'), contains('already'));
    expect(
      left('{at: 2.5, now: true, tangent: flat}'),
      contains('values of another kind'),
    );
    expect(left(fits, who: 'clip: Run.anm'), contains('has no run.anm'));
    expect(
      left(fits, who: 'clip: Walk.anm, agent: Axel'),
      contains('has no walk.anm for axel'),
    );
    expect(left(fits, who: 'agent: Jesse'), contains('has no jesse with'));
  });

  test('the agent of a record finds the clip that it has a part in', () {
    final c = _chore();
    expect(
      _apply(
        c,
        '{at: 2, was: 1, to: 2.5}',
        who: 'clip: Walk.anm, agent: PETRA',
      ),
      isEmpty,
    );
    expect(_keys(c)[1].$1, 2.5);
  });

  test('new keys alone make a track for an agent without one', () {
    final c = _chore();
    List<String> own(String who, String track, String keys) =>
        applyChoreChanges(
          c,
          readModChores(
            '- {chore: c.chore, agent: $who, track: "$track", keys: [$keys]}',
            mod: 'fixes',
          ),
        );
    const place =
        '{at: 1, now: {place: [1, 2, 3], turn: [0, 0, 0, 1]}, '
        'tangent: stepped}';
    expect(own('Jesse', 'absoluteNode', place), isEmpty);
    expect(own('Jesse', 'contribution', '{at: 0, was: 1, now: 0}'), isEmpty);
    expect(
      own(
        'obj_Sword',
        'Runtime: Visible',
        '{at: 0, now: false, tangent: stepped}',
      ),
      isEmpty,
    );
    final [_, blocking, visible] = c.resources;
    expect(blocking.kind, ResourceKind.blocking);
    expect(blocking.controls['contribution']!.floats!.valueAt(0), 0);
    expect(visible.controls['Runtime: Visible']!.values.valueAt(0), false);
    expect(
      [for (final a in c.agents) (a.name, a.resources.length)],
      [('Jesse', 2), ('Petra', 1), ('obj_Sword', 1)],
    );
    expect(
      own('Petra', 'Time', '{at: 0, now: 1, tangent: stepped}').single,
      contains('no new track time'),
    );
  });

  test('a new property passes with the chore or lasts', () {
    final c = _chore();
    for (final lasts in [false, true]) {
      expect(
        applyChoreChanges(
          c,
          readModChores(
            '- {chore: c.chore, agent: Petra, track: "Glow $lasts", '
            'lasting: $lasts, keys: [{at: 0, now: 0.2, tangent: stepped}]}',
            mod: 'fixes',
          ),
        ),
        isEmpty,
      );
    }
    final [passing, lasting] = [
      for (final r in c.resources.skip(1)) r.controls.values.single,
    ];
    expect((passing.name, passing.type), ('Glow false', 'float'));
    expect(passing.flags & 0x100000, isNot(0));
    expect(lasting.flags & 0x100000, 0);
  });

  test('a new key hangs an agent on a node of another one', () {
    final c = _chore();
    expect(
      applyChoreChanges(
        c,
        readModChores(
          '- {chore: c.chore, agent: obj_Sword, track: "Scene: Location Info", '
          'lasting: true, keys: [{at: 0, now: {on: Jesse, node: wrist_R}, '
          'tangent: stepped}]}',
          mod: 'fixes',
        ),
      ),
      isEmpty,
    );
    final track = c.resources.last.controls['Scene: Location Info']!;
    expect(track.flags, 0x5480000);
    expect(
      track.values.valueAt(0),
      allOf(
        containsPair('mAttachmentAgent', 'Jesse'),
        containsPair('mAttachmentNode', {
          r'$sym': '35f49fbb806ff800',
          'name': 'wrist_R',
        }),
      ),
    );
  });

  test('new keys of a target aim only the clips without one', () {
    final c = _chore();
    List<String> aim(double at) => applyChoreChanges(
      c,
      readModChores(
        '- {chore: c.chore, clip: walk.anm, track: target, keys: [{at: $at, '
        'now: {place: [1, 2, 3], turn: [0, 0, 0, 1]}, tangent: stepped}]}',
        mod: 'fixes',
      ),
    );
    expect(aim(1), isEmpty);
    final target = c.resources[0].targetedBlocking!;
    expect((target.values.valueAt(0)! as Trs).translation, [1, 2, 3]);
    expect(aim(2), isEmpty);
    expect(c.resources[0].targetedBlocking!.values.length, 2);
  });
}
