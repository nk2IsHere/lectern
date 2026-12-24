import 'package:mcsm_look/src/render/surface_look.dart';
import 'package:test/test.dart';

// As `litWideCells` and `litLevel` of bodies/lit_texels.glsl read it, with the
// 24 bits that a float of the block has.
(double, double, double) _read(double packed) {
  double fract(double v) => v - v.floorToDouble();
  final inner = fract(packed) * 32;
  return (packed.floorToDouble(), inner.floorToDouble(), fract(inner));
}

void main() {
  test(
    'the shader reads back the cells and the step of the light of lamps',
    () {
      for (final cells in [8.0, 16.0]) {
        for (final wide in [0.0, 2.0, 8.0, 16.0]) {
          for (final step in [0.0, 0.25, 0.59375, 0.96875]) {
            expect(_read(packCells(cells, wide, step)), (cells, wide, step));
          }
        }
      }
      expect(_read(packCells(16, 40, 3)).$2, 16);
      expect(packCells(0, 8, 0.6), 0, reason: 'smooth shadows have no cells');
    },
  );
}
