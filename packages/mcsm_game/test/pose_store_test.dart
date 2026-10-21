// The zero-copy pose store (spec 2026-10-21-zero-copy-poses-design): a
// block comes back only after the UI released the frame that replaced it.
import 'package:mcsm_chore/mcsm_chore.dart' show JointValue;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

List<JointValue> _joints(double x, int n) => [
  for (var i = 0; i < n; i++)
    JointValue(Quaternion(x, 0, 0, 1), Vector3(i.toDouble(), x, 0)),
];

PackedPose _pose(PoseStore s, double x, [int n = 3]) {
  final (a, f) = s.write(_joints(x, n));
  return PackedPose.at(0, a, f);
}

void main() {
  test('a pose reads back in place, 7 floats a joint', () {
    final s = PoseStore(poison: false);
    final p = _pose(s, 0.5);
    expect(p.native, isTrue);
    expect(p.data.length, 21);
    expect(p.data.sublist(0, 7), [0.5, 0, 0, 1, 0, 0.5, 0]);
    expect(p.address % 128, 0);
    s.dispose();
  });

  test('a replaced block comes back only after the release', () {
    final s = PoseStore(poison: true);
    final a = _pose(s, 1);
    s.hold('s:jesse', a.address, 1);
    final b = _pose(s, 2);
    s.hold('s:jesse', b.address, 2);
    expect(s.freeBlocks, 0);
    s.release(1); // the UI still read frame 1's pose
    expect(s.freeBlocks, 0);
    expect(a.data[0], 1);
    s.release(2);
    expect(s.freeBlocks, 1);
    // Poisoned: a read of the released block shows.
    expect(a.data[0].isNaN, isTrue);
    expect(b.data[0], 2);
    // The next pose of that size reuses it.
    final c = _pose(s, 3);
    expect(c.address, a.address);
    expect(s.blocks, 2);
    s.dispose();
  });

  test('a block held by two slots stays until both dropped it', () {
    final s = PoseStore(poison: false);
    final a = _pose(s, 1);
    s
      ..hold('s:jesse', a.address, 1)
      ..hold('w:jesse', a.address, 1);
    final b = _pose(s, 2);
    s.hold('s:jesse', b.address, 2);
    s.release(5);
    expect(s.freeBlocks, 0);
    s.hold('w:jesse', 0, 6);
    s.release(6);
    expect(s.freeBlocks, 1);
    s.dispose();
  });

  test('dropped, held again, dropped again: recycled once', () {
    final s = PoseStore(poison: false);
    final a = _pose(s, 1);
    s
      ..hold('s:x', a.address, 1)
      ..hold('s:x', 0, 2)
      ..hold('w:x', a.address, 2)
      ..hold('w:x', 0, 3);
    s.release(3);
    expect(s.freeBlocks, 1);
    s.release(4);
    expect(s.freeBlocks, 1);
    s.dispose();
  });

  test('sizes pool apart', () {
    final s = PoseStore(poison: false);
    final small = _pose(s, 1, 2);
    s
      ..hold('s:a', small.address, 1)
      ..hold('s:a', 0, 2)
      ..release(2);
    final big = _pose(s, 1, 40);
    expect(big.address, isNot(small.address));
    s.dispose();
  });
}
