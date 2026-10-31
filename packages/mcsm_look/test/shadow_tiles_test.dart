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
  test('a caster\'s swept planes are the exe\'s (0x9f4af0)', () {
    // One call's inputs and output in the Ep106 swamp [ORACLE 2026-10-31,
    // Wine gdb at 0x98a8c0]: the view corners, L (travel, view space), ext,
    // and the 6 planes (n, d) the exe stored, in its order.
    final vc = [
      Vector3(24.1701965, -3.27357483, -4.91349888),
      Vector3(27.9278259, -7.15443659, 12.7802649),
      Vector3(28.2368965, -4.71829128, 13.2489595),
      Vector3(24.4792671, -0.837429047, -4.44480419),
      Vector3(6.92928314, -1.85071754, -0.939956665),
      Vector3(10.6869125, -5.73157883, 16.7538071),
      Vector3(10.9959793, -3.29543352, 17.2225018),
      Vector3(7.23834991, 0.585428238, -0.471261978),
    ];
    final lv = Vector3(0.617994189, -0.379868716, -0.688319027);
    final planes = LightGrid.sweepPlanes(vc, lv, 34.2652473);
    const want = [
      [-0.661563039, 0.221752003, -0.716352046, 29.2176952],
      [-0.569526374, -0.819861948, -0.0588739812, 12.993329],
      [0.569526315, 0.819861948, 0.0588739403, -2.37373734],
      [0.661563575, -0.221750975, 0.716351986, -4.32121992],
      [-0.0481842384, 0.855573356, -0.515434206, 14.0542126],
      [0.0481842458, -0.855573356, 0.515434146, 0.395006895],
    ];
    expect(planes.length, want.length);
    for (var k = 0; k < want.length; k++) {
      final (n, d) = planes[k];
      expect(n.x, closeTo(want[k][0], 2e-6));
      expect(n.y, closeTo(want[k][1], 2e-6));
      expect(n.z, closeTo(want[k][2], 2e-6));
      expect(d, closeTo(want[k][3], 1e-4));
    }
  });

  test('swept planes face the box centre in either handedness', () {
    for (final mirror in [false, true]) {
      final c = Vector3(1, 2, 10);
      final box = [
        for (final p in _box(c, 0.7))
          Vector3(p.x, p.y, mirror ? -p.z : p.z),
      ];
      final centre = Vector3(c.x, c.y, mirror ? -c.z : c.z);
      for (final l in [
        Vector3(0.3, -0.8, 0.5),
        Vector3(0, -1, 0),
        Vector3(0, 0, 1),
        Vector3(-0.6, 0.2, -0.77),
      ]) {
        final planes = LightGrid.sweepPlanes(box, l.normalized(), 20);
        expect(planes, isNotEmpty);
        for (final (n, d) in planes) {
          expect(n.dot(centre) + d, greaterThan(0));
        }
      }
    }
  });
}
