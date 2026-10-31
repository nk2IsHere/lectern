import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A camera at the origin looking along world +z (Telltale frame: x right,
/// y up), so view = world.
TileCamera _cam() => TileCamera(
  view: Matrix4.identity(),
  near: 0.1,
  far: 100,
  tanHalfFovY: 0.5,
  aspect: 16 / 9,
);

List<Vector3> _box(Vector3 c, double h) => [
  for (final x in [c.x - h, c.x + h])
    for (final (y, z) in [
      (c.y - h, c.z - h),
      (c.y - h, c.z + h),
      (c.y + h, c.z + h),
      (c.y + h, c.z - h),
    ])
      Vector3(x, y, z),
];

void main() {
  test('a receiver sphere fills the cells its view box reaches', () {
    final g = ReceiverGrid(_cam())..addSphere(Vector3(0, 0, 10), 1);
    // The middle cells (x ≈ 9–10, y ≈ 4–5) hold it, the corners don't.
    expect(g.occupied(4 * tileColumns + 10), isTrue);
    expect(g.occupied(0), isFalse);
    expect(g.min[4 * tileColumns + 10], closeTo(9, 1e-5));
    expect(g.max[4 * tileColumns + 10], closeTo(11, 1e-5));
  });

  test('a caster marks only the cells its swept box reaches', () {
    final cam = _cam();
    final r = ReceiverGrid(cam);
    // A wall of receivers across the view at depth 20.
    for (var x = -12.0; x <= 12; x += 2) {
      for (var y = -6.0; y <= 6; y += 2) {
        r.addSphere(Vector3(x, y, 20), 1.2);
      }
    }
    // Light travelling along +z (away from the camera): the caster's
    // shadow lies straight behind it.
    final g = LightGrid(r, Vector3(0, 0, 1));
    final c = Vector3(0, 0, 10);
    g.markCaster(c, _box(c, 0.5));
    var marked = 0;
    for (var i = 0; i < tileColumns * tileRows; i++) {
      if (g.max[i] >= 0) marked++;
    }
    expect(marked, greaterThan(0));
    expect(marked, lessThan(12));
    // The middle cell is marked, a corner isn't.
    final mid = 4 * tileColumns + 9;
    expect(g.max[mid] >= 0 || g.max[mid + 1] >= 0, isTrue);
    expect(g.max[0], -1);
  });

  test('a map writes no pixel nearer than its own near split', () {
    final cam = _cam();
    final r = ReceiverGrid(cam)..addSphere(Vector3(0, 0, 10), 30);
    final g = LightGrid(r, Vector3(0, -1, 0.2));
    final c = Vector3(0, 3, 12);
    g.markCaster(c, _box(c, 1));
    final i = [
      for (var k = 0; k < tileColumns * tileRows; k++)
        if (g.max[k] >= 0) k,
    ].first;
    final lo = g.min[i];
    // A later cascade starting past the cell's min: depths before its split
    // are left to the earlier ones.
    final u = (g.rect[4 * i] + g.rect[4 * i + 2]) / 2;
    final v = (g.rect[4 * i + 1] + g.rect[4 * i + 3]) / 2;
    expect(g.covers(i, u, v, lo + 0.5, lo + 1, 1000), isFalse);
    expect(g.covers(i, u, v, lo + 1.5, lo + 1, 1000), isTrue);
    // Outside the cell's rectangle: nothing.
    if (g.rect[4 * i] > 0) {
      expect(g.covers(i, 0, v, lo + 1.5, lo + 1, 1000), isFalse);
    }
    // A cascade ending before the cell's min has no quad there.
    expect(g.cellOn(i, 0, lo - 0.1), isFalse);
  });
}
