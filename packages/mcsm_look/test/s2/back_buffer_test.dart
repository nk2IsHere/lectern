// The S2 back buffer takes the window's shape around the 16:9 view, so
// FinalResolve letterboxes instead of the painter stretching.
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
}
