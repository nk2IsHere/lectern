import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

void main() {
  SkeletonData sk(List<Map<String, double>> groups) => SkeletonData([
    for (final (i, g) in groups.indexed)
      SkeletonJoint('j$i', i - 1, JointValue.identity(), g),
  ]);
  final face = sk([
    {'AG_Root': 1},
    {'AG_Face': 0.5},
    {'AG_Face': 1, 'AG_Brows': 1},
  ]);

  test('no include: no mask', () {
    final m = groupMask(const {}, face);
    expect((m.drop, m.weights), (false, null));
  });

  test('w_b = clamp(Σ include·membership, 0, 1) per bone', () {
    final m = groupMask({'AG_Face': 1, 'AG_Brows': -0.25}, face);
    expect(m.drop, isFalse);
    expect(m.weights, [0, 0.5, 0.75]);
  });

  test('every bone at 1: no mask; every bone at 0: dropped', () {
    expect(groupMask({'AG_Root': 1, 'AG_Face': 2}, face).weights, isNull);
    expect(groupMask({'AG_Root': 1, 'AG_Face': 2}, face).drop, isFalse);
    expect(groupMask({'AG_Face': -10}, face).drop, isTrue);
  });

  test(
    'a non-empty include on an agent without a skeleton drops the value',
    () {
      expect(groupMask({'AG_Face': 1}, null).drop, isTrue);
      expect(groupMask(const {}, null).drop, isFalse);
    },
  );
}
