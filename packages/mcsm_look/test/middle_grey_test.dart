import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// A `FramePost` block with [rows] at their places and zeros elsewhere.
Uint8List _block(Map<int, List<double>> rows) {
  final f = Float32List(21 * 4);
  rows.forEach((at, row) => f.setAll(at * 4, row));
  return f.buffer.asUint8List();
}

void main() {
  test('a grading without curves leaves a middle grey as it is', () {
    for (final displayValues in [false, true]) {
      expect(
        middleGreyStops(_block(const {}), displayValues: displayValues),
        closeTo(0, 1e-6),
      );
    }
  });

  test('a linear tone map to a white of 0.5 is one stop', () {
    final block = _block({
      0: [0, 1, 0, 0],
      2: [0, 0, 0, 2],
    });
    expect(middleGreyStops(block, displayValues: false), closeTo(1, 1e-6));
    // A factor on display values is about 2.2 times the stops.
    expect(middleGreyStops(block, displayValues: true), closeTo(2, 0.3));
  });

  test('a curve through the origin with the slope 1 changes nothing', () {
    final block = _block({
      0: [0, 3, 0, 0],
      12: [1, 0, 0, 1],
      14: [0.5, 1, 0, 0],
    });
    expect(middleGreyStops(block, displayValues: false), closeTo(0, 1e-6));
  });

  test('a grading to black stays in its limits', () {
    final block = _block({
      0: [0, 1, 0, 0],
    });
    expect(middleGreyStops(block, displayValues: false), -2);
  });
}
