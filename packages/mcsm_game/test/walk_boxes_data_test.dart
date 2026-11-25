@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// The treehouse walk box against a model of the exe's code (see
/// formats/telltale/engine-api/walking.md, "Walk boxes").
void main() {
  final f = File(
    sliceFile(slicePath, 'json/wbox/adv_forestTreeHouse.wbox.json'),
  );
  final skip = f.existsSync() ? false : 'no walk box at ${f.path}';
  late WalkBoxes wb;
  setUpAll(() {
    if (f.existsSync()) {
      wb = WalkBoxes.load(
        (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map,
      )!;
    }
  });

  test('19 tris, 20 verts on the floor at y = 16', () {
    expect((wb.triCount, wb.vertCount), (19, 20));
    expect(wb.findTri(const Vec(1.648, 16.004, 0.479)), 0);
  }, skip: skip);

  test('paths match the reference model: segments, tris, lengths', () {
    void check(Vec a, Vec b, double length, List<int> tris) {
      final p = wb.path(a, b)!;
      expect(p.length, closeTo(length, 1e-3), reason: '$a → $b');
      expect([for (final s in p.segments) s.$3], tris, reason: '$a → $b');
    }

    check(const Vec(-2.6, 16, -2), const Vec(-2, 16, 3.5), 5.7076, [13, 4, 3]);
    check(const Vec(4.2, 16, 3.8), const Vec(4.2, 16, -1), 4.8425, [
      11,
      12,
      10,
      14,
    ]);
    // Jesse to the trapdoor's use position: one segment.
    check(const Vec(1.648, 16.004, 0.479), const Vec(0, 16, -0.4), 1.8678, [0]);
    // An end just off the box snaps to the nearest point first.
    check(const Vec(1.648, 16.004, 0.479), const Vec(3.987, 16, 1.5), 2.5520, [
      10,
    ]);
    check(const Vec(0, 16, 0), const Vec(9, 16, 9), 6.1618, [2]);
  }, skip: skip);

  test(
    'on-box points: nearest is exact; off-box points come back onto the box',
    () {
      final (exact, p) = wb.nearest(const Vec(4.2, 16, 3.8), 0);
      expect(exact, isTrue);
      expect([p.x, p.y, p.z], [4.2, 16.0, 3.8]);
      final q = wb.position(const Vec(9, 16, 9), 0)!;
      expect(wb.findTri(q), isNot(-1));
      final r = wb.downRay(const Vec(9, 16, 9), 1).$2;
      expect(r.y, 16.0);
      expect(wb.findTri(r), isNot(-1));
    },
    skip: skip,
  );
}
