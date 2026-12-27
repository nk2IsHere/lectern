import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

/// A chore with the clip `a` that ends at 1 s and the clip `b` that starts at
/// [start], both with fades of 0.1 ms. The clips are resources 0 and 1.
ChoreData _chore(
  double start, {
  int priority = 100,
  List<(String, double)> groups = const [],
  List<(String, List<int>)> agents = const [
    ('Jesse', [0, 1]),
  ],
}) {
  Map<String, Object?> clip(
    String name,
    double from,
    double to,
    int priority,
    List<(String, double)> groups,
  ) => resource(
    file: '$name.anm',
    typeCrc: TypeCrc.animation,
    priority: priority,
    groups: groups,
    values: [
      kv('float', 'contribution', [
        sample(from, 0.0),
        sample(from + 1.001e-4, 1.0, 4),
        sample(to - 1.001e-4, 1.0, 4),
        sample(to, 0.0),
      ]),
    ],
  );
  return ChoreData.fromJson(
    chore('c.chore', 3, [
      clip('a', 0, 1, 100, const []),
      clip('b', start, 3, priority, groups),
    ], agents),
  );
}

double _weight(ChoreData c, int clip, double t) =>
    c.resources[clip].controls['contribution']!.floats!.evalFloat(t);

void main() {
  test('a clip counts until the next one has its whole weight', () {
    final c = _chore(1, priority: 102);
    expect(_weight(c, 0, 0.5), 1);
    expect(_weight(c, 0, 1), 1);
    expect(_weight(c, 0, 1.0001), 1);
    expect(_weight(c, 1, 1.0001), lessThan(1), reason: 'the next one fades in');
    expect(_weight(c, 0, 1.0002), 0);
    expect(_weight(c, 1, 1.0002), 1);
  });

  test('a gap of half a millisecond is closed', () {
    expect(_weight(_chore(1.0005), 0, 1.0004), 1);
  });

  test('a gap of 5 ms stays', () {
    final c = _chore(1.005);
    expect(_weight(c, 0, 1.0004), 0);
    expect(_weight(c, 0, 0.99995), lessThan(1));
  });

  test('a clip of another group filter does not hold it', () {
    expect(_weight(_chore(1, groups: [('Head', 1)]), 0, 1), 0);
  });

  test('a clip that a second agent ends without a next one stays as it is', () {
    final c = _chore(
      1,
      agents: [
        ('Jesse', [0, 1]),
        ('Reuben', [0]),
      ],
    );
    expect(_weight(c, 0, 1), 0);
  });
}
