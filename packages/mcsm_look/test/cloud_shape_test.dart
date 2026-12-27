import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

import '../tool/effect_table.dart';

/// A box from [x] and [z] with the width [w] and the depth [d] in the form of
/// S1's clouds. Its solid side at [solid] has the alpha 0.8 and the side at
/// [clear] none. [tops] leaves the clear side out when false.
CloudPart _box({
  double x = 0,
  double z = 0,
  double w = 40,
  double d = 20,
  double solid = 0,
  double clear = 2,
  bool tops = true,
}) {
  final corners = <double>[], colours = <double>[];
  void quad(List<(double, double, double)> p) {
    for (final i in [0, 1, 2, 2, 1, 3]) {
      final (a, b, c) = p[i];
      corners.addAll([a, b, c]);
      colours.addAll([1, 1, 1, b == solid ? 0.8 : 0]);
    }
  }

  void level(double y) =>
      quad([(x, y, z), (x + w, y, z), (x, y, z + d), (x + w, y, z + d)]);
  level(solid);
  if (tops) level(clear);
  for (final (x0, z0, x1, z1) in [
    (x, z, x + w, z),
    (x, z + d, x + w, z + d),
    (x, z, x, z + d),
    (x + w, z, x + w, z + d),
  ]) {
    quad([(x0, solid, z0), (x1, solid, z1), (x0, clear, z0), (x1, clear, z1)]);
  }
  return (
    corners: Float32List.fromList(corners),
    colours: Float32List.fromList(colours),
  );
}

/// The texel of [s] at a place of the mesh.
List<int> _at(CloudShape s, double x, double z) {
  final u = ((x - s.x) / s.texel).floor(), v = ((z - s.z) / s.texel).floor();
  return s.texels.sublist((v * s.width + u) * 4, (v * s.width + u) * 4 + 4);
}

void main() {
  test(
    'a layer has the density, the thickness and the height of its boxes',
    () {
      final s = CloudShape.of([
        _box(),
        _box(x: 60, w: 8, d: 8, solid: 1, clear: 5),
      ])!;
      expect((s.usual, s.thickest, s.low, s.spread), (2, 4, 0, 1));
      expect(s.alpha, closeTo(0.8, 1e-6));
      expect(s.up, isTrue);
      // Red falls from the middle of a cloud to its edge and is 0 beside it.
      final middle = _at(s, 20, 10),
          edge = _at(s, 20, 0.3),
          sky = _at(s, 50, 10);
      expect(middle[0], greaterThan(40));
      expect(edge[0], lessThan(middle[0] ~/ 4));
      expect(sky[0], 0);
      expect(middle[1] / 255 * s.thickest, closeTo(2, 0.02));
      expect(middle[2], 0);
      final small = _at(s, 64, 4);
      expect(small[1] / 255 * s.thickest, closeTo(4, 0.02));
      expect(small[2], 255);
    },
  );

  test('a hanging layer is not up and wide clouds differ from blocks', () {
    expect(CloudShape.of([_box(solid: 2, clear: 0)])!.up, isFalse);
    expect(CloudShape.of([_box()])!.wide, isTrue);
    expect(CloudShape.of([_box(w: 6, d: 6)])!.wide, isFalse);
  });

  test('a mesh of another form is no layer of clouds', () {
    // Without the clear sides the view from above has nothing to enter.
    expect(CloudShape.of([_box(tops: false)]), isNull);
    final plain = _box();
    for (var i = 3; i < plain.colours.length; i += 4) {
      plain.colours[i] = 1;
    }
    expect(CloudShape.of([plain]), isNull);
    expect(CloudShape.of([]), isNull);
  });

  test("the program's block has the rows that the builder fills", () {
    final text = File(
      '$effectsDir/mesh/mesh_cloud_soft.frag',
    ).readAsStringSync();
    final block = text.substring(
      text.indexOf('uniform CloudSlab {'),
      text.indexOf('cloudSlab;'),
    );
    expect(
      [
        for (final m in RegExp(r'vec4 (\w+)(?:\[(\d)\])?;').allMatches(block))
          '${m[1]} ${m[2] ?? 1}',
      ],
      ['toMesh 3', 'map 1', 'slab 1', 'box 1'],
    );
  });
}
