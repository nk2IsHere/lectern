import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/viewport.dart';

void main() {
  test('16:9 within 0.01 fills the window (0x489720)', () {
    expect(
      viewport169(const Size(1280, 720)),
      const Rect.fromLTWH(0, 0, 1280, 720),
    );
    expect(
      viewport169(const Size(1283, 720)),
      const Rect.fromLTWH(0, 0, 1283, 720),
    );
  });

  test('letterbox and pillarbox rects: centred, 16:9', () {
    // Taller than 16:9 → letterbox (bars top and bottom).
    final l = viewport169(const Size(1000, 1000));
    expect(l.width, 1000);
    expect(l.height, closeTo(562.5, 1e-9));
    expect(l.top, closeTo((1000 - 562.5) / 2, 1e-9));
    // Wider → pillarbox.
    final p = viewport169(const Size(2000, 720));
    expect(p.height, 720);
    expect(p.width, closeTo(1280, 1e-9));
    expect(p.left, closeTo(360, 1e-9));
  });
}
