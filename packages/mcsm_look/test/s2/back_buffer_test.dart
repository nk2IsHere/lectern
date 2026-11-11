// The S2 back buffer takes the window's shape around the 16:9 view, so
// FinalResolve letterboxes instead of the painter stretching; a window in
// pixels sizes the view itself (the screen's resolution, not 1280 x 720).
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test('a 16:9 window: the back buffer is the view', () {
    expect(s2BackBufferFor(1280, 720, 16 / 9), (1280, 720));
  });
  test('a 16:10 window: taller, as the exe capture (1280 x 800)', () {
    expect(s2BackBufferFor(1280, 720, 1.6), (1280, 800));
  });
  test('a 21:9 window: wider at the view height', () {
    expect(s2BackBufferFor(1280, 720, 21 / 9), (1680, 720));
  });
  test('no usable aspect keeps the current size', () {
    expect(s2BackBufferFor(1280, 720, 0), isNull);
    expect(s2BackBufferFor(1280, 720, double.nan), isNull);
  });
  test('a window in pixels: the widest 16:9 view inside it', () {
    expect(s2ViewFor(1280, 800), (1280, 720));
    expect(s2ViewFor(1280, 720), (1280, 720));
    expect(s2ViewFor(3600, 2074), (3600, 2025));
    expect(s2ViewFor(3440, 1440), (2560, 1440));
    expect(s2ViewFor(0, 0), isNull);
  });
}
