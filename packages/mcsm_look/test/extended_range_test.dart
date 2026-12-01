import 'dart:typed_data';

import 'package:mcsm_look/src/post/extended_range.dart';
import 'package:test/test.dart';

void main() {
  test('a curve continued past its white point keeps its value and slope', () {
    // A shoulder of the filmic kind: a rational segment flattening out.
    const abde = [1.6, 0.02, 1.2, 0.5];
    const white = 0.85;
    final slope = rationalSlope(white, abde);
    expect(slope, greaterThan(0));
    final at = rationalAt(white, abde);
    expect(continuedCurve(white, white, abde, slope), closeTo(at, 1e-12));
    // The slope below the white point meets the line's above it.
    const h = 1e-6;
    final below = (at - rationalAt(white - h, abde)) / h;
    final above = (continuedCurve(white + h, white, abde, slope) - at) / h;
    expect(below, closeTo(slope, 1e-4));
    expect(above, closeTo(slope, 1e-9));
    // Below the white point the curve is the segment itself.
    expect(continuedCurve(0.4, white, abde, slope), rationalAt(0.4, abde));
  });

  test('the grading block of the extended range sets the flag and slopes', () {
    final f = Float32List(21 * 4);
    // A per-channel curve with the same toe in each channel and no shoulder.
    for (var k = 0; k < 3; k++) {
      f[3 * 4 + k] = 1.6;
      f[4 * 4 + k] = 0.02;
      f[5 * 4 + k] = 1.2;
      f[6 * 4 + k] = 0.5;
      f[11 * 4 + k] = 2;
    }
    f[11 * 4 + 3] = 0.85;
    // The filmic curve, its toe in one row, its cutoff above the white point.
    f.setAll(12 * 4, [1.6, 0.02, 1.2, 0.5]);
    f[14 * 4] = 2;
    f[14 * 4 + 1] = 0.85;
    final sdr = Uint8List.fromList(f.buffer.asUint8List());
    final extended = Float32List.sublistView(extendedFramePost(sdr));
    final slope = rationalSlope(0.85, const [1.6, 0.02, 1.2, 0.5]);
    expect(extended[18 * 4 + 2], 1);
    for (var k = 0; k < 3; k++) {
      expect(extended[(3 + k) * 4 + 3], closeTo(slope, 1e-5));
    }
    expect(extended[14 * 4 + 2], closeTo(slope, 1e-5));
    // The SDR block is left as it was.
    expect(Float32List.sublistView(sdr)[18 * 4 + 2], 0);
  });
}
