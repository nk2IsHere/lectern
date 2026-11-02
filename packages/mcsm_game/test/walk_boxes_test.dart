import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/floor.dart';

void main() {
  late WalkBoxes wb;
  setUp(() => wb = WalkBoxes.load(floor())!);

  test(
    'FindTri: inside each tri; outside → −1; a disabled tri still found',
    () {
      expect(wb.findTri(const Vec(0.2, 0, 0.8)), 0);
      expect(wb.findTri(const Vec(1.8, 0, 0.2)), 1);
      expect(wb.findTri(const Vec(3, 0, 3)), -1);
      wb.disableTri(1);
      expect(wb.findTri(const Vec(1.8, 0, 0.2)), 1);
      expect(wb.validate(const Vec(1.8, 0, 0.2)), isFalse);
      wb.enableAll();
      expect(wb.validate(const Vec(1.8, 0, 0.2)), isTrue);
    },
  );

  test('a collinear tri is degenerate (0x40): never found, never nearest', () {
    expect(wb.findTri(const Vec(6, 0, 5)), -1);
    expect(wb.triBlocked(2), isTrue);
  });

  test('nearest: off the floor to its edge; skips disabled tris', () {
    final (exact, p) = wb.nearest(const Vec(1, 0, 3), 0);
    expect(exact, isFalse);
    expect([p.x, p.z], [1.0, 1.0]);
    wb.disableTri(0);
    // Off tri 1 (tri 0 disabled): onto tri 1's diagonal, which tri 0 shares
    // (FindTri takes the first containing tri).
    final q = wb.nearest(const Vec(0.1, 0, 0.9), 0).$2;
    expect(q.x, closeTo(0.44, 1e-9));
    expect(q.z, closeTo(0.22, 1e-9));
  });

  test(
    'a path within one tri is one segment; across tris it crosses the portal',
    () {
      final one = wb.path(const Vec(0.2, 0, 0.8), const Vec(0.5, 0, 0.9))!;
      expect(one.segments, hasLength(1));
      // Across the portal: the line-of-sight prune leaves one straight
      // segment, labelled with the start node's tri.
      final two = wb.path(const Vec(0.2, 0, 0.8), const Vec(1.8, 0, 0.2))!;
      expect(two.segments, hasLength(1));
      expect(two.length, closeTo(Vec(1.6, 0, -0.6).length, 1e-6));
      expect(two.sample(two.length + 5).x, closeTo(1.8, 1e-9));
      expect(two.sample(0).x, closeTo(0.2, 1e-9));
    },
  );

  test(
    'an end in a disabled tri: no portal, no closest tri → no path (nil)',
    () {
      wb.disableTri(1);
      expect(wb.path(const Vec(0.2, 0, 0.8), const Vec(1.8, 0, 0.2)), isNull);
    },
  );

  test(
    'an end beyond a disabled tri: the search falls back once to the closest '
    'reachable point (RF Q1 step 6)',
    () {
      // Two squares along x (tris 0–1, 2–3); the far tri 3 disabled.
      Map<String, Object?> tri(List<int> v, List<int> dest) => {
        'mFlags': 0,
        'mNormal': 0,
        'mVerts': v,
        'mEdgeInfo': [
          for (var j = 0; j < 3; j++) {'mEdgeDest': dest[j]},
        ],
        'mVertOffsets': [0, 0, 0],
        'mVertScales': [1, 1, 1],
      };
      final strip = WalkBoxes.load({
        'mName': 's.wbox',
        'mVerts': [
          for (final p in [
            [0, 0, 0],
            [2, 0, 0],
            [2, 0, 1],
            [0, 0, 1],
            [4, 0, 0],
            [4, 0, 1],
          ])
            {'mFlags': 0, 'mPos': p},
        ],
        'mNormals': [
          [0, 1, 0],
        ],
        'mTris': [
          tri([0, 3, 2], [-1, -1, 1]),
          tri([0, 2, 1], [0, 2, -1]),
          tri([1, 2, 5], [1, -1, 3]),
          tri([1, 5, 4], [2, -1, -1]),
        ],
        'mQuads': [],
      })!;
      const from = Vec(0.2, 0, 0.8), to = Vec(3.8, 0, 0.2);
      expect(strip.findTri(to), 3);
      expect(strip.path(from, to), isNotNull);
      strip.disableTri(3);
      expect(strip.path(from, to, noFallback: true), isNull);
      final p = strip.path(from, to)!;
      expect(strip.findTri(p.end), 2);
      expect(strip.validate(p.end), isTrue);
    },
  );

  // WalkBoxesDisableAreaAroundAgent / EnableAreaAroundAgent: tris
  // overlapping the agent's box in its frame (see formats/telltale/
  // engine-api/walking.md, "Disabling the area around an agent").
  test('setArea disables the tris a placed box overlaps, and enables them', () {
    // A small box over tri 1's corner (1.8, 0, 0.2), placed by a translation.
    wb.setArea(
      const Vec(-0.1, -1, -0.1),
      const Vec(0.1, 1, 0.1),
      Quat.identity,
      const Vec(1.8, 0, 0.2),
      disable: true,
    );
    expect(wb.validate(const Vec(1.8, 0, 0.2)), isFalse);
    expect(wb.validate(const Vec(0.2, 0, 0.8)), isTrue);
    wb.setArea(
      const Vec(-0.1, -1, -0.1),
      const Vec(0.1, 1, 0.1),
      Quat.identity,
      const Vec(1.8, 0, 0.2),
      disable: false,
    );
    expect(wb.validate(const Vec(1.8, 0, 0.2)), isTrue);
    // A box far above the floor touches nothing.
    wb.setArea(
      const Vec(-5, -0.1, -5),
      const Vec(5, 0.1, 5),
      Quat.identity,
      const Vec(0, 3, 0),
      disable: true,
    );
    expect(wb.validate(const Vec(1.8, 0, 0.2)), isTrue);
  });
}
