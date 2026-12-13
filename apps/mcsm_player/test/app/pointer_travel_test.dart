import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/pointer_travel.dart';

// A 200x100-point render area at the view's origin; the game re-centres to
// (0.5, 0.5) = (100, 50) points.
const area = (left: 0.0, top: 0.0, width: 200.0, height: 100.0);

void main() {
  (double, double) at(PointerTravel t, [double ratio = 1]) =>
      t.cursor(area, ratio)!;

  test('an event made before the warp but handled after it is placed in '
      "the warp's frame: its travel is not counted again", () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    expect(at(t), (0.55, 0.5));
    final id = t.set(0.5, 0.5);
    // The pointer was at 116 when the runner warped it.
    t.warped(id, tx: 100, ty: 50, time: 1000, fromX: 116, fromY: 50);
    // Stale: 5 points past the place the game read, not 15 past the centre.
    t.event(115, 50, 900);
    expect(at(t), (0.525, 0.5));
    // After the warp: 3 points from the centre, plus the 6 before it.
    t.event(103, 50, 1100);
    expect(at(t), (0.545, 0.5));
  });

  test('travel between the frame\'s read and the warp is kept', () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    final id = t.set(0.5, 0.5);
    // The pointer moved 4 more points before the runner warped it.
    t.warped(id, tx: 100, ty: 50, time: 1000, fromX: 114, fromY: 50);
    t.event(100, 50, 1100);
    expect(at(t), (0.52, 0.5));
  });

  test('a warp answered after a later event: that event is already in the '
      "warp's frame", () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    final id = t.set(0.5, 0.5);
    t.event(102, 54, 1100);
    t.warped(id, tx: 100, ty: 50, time: 1000, fromX: 110, fromY: 50);
    expect(at(t), (0.51, 0.54));
    // An event stamped before the warp still comes after it.
    t.event(111, 51, 950);
    expect(at(t), (0.505, 0.51));
  });

  test('frame after frame, the reads add up to the whole-pixel travel: '
      'nothing counted twice, nothing lost', () {
    // dpr 2; each frame the pointer moves 3.3 points right, one stale event
    // (made before the warp) and one after; the warp lands 1.1 points late.
    final t = PointerTravel();
    var x = 100.0, time = 0, sum = 0.0, warp = 0;
    t.event(x, 50, time);
    for (var frame = 0; frame < 50; frame++) {
      t.sample();
      final (cx, _) = at(t, 2);
      sum += cx - 0.5;
      final id = t.set(0.5, 0.5);
      // Pointer moves until the runner's warp: 1.1 points.
      x += 1.1;
      time += 4000;
      final staleTime = time - 1000, staleX = x;
      warp = time;
      t.warped(id, tx: 100, ty: 50, time: warp, fromX: x, fromY: 50);
      x = 100;
      // The stale event arrives after the warp's answer.
      t.event(staleX, 50, staleTime);
      // Then 2.2 points after the warp.
      x += 2.2;
      time += 12000;
      t.event(x, 50, time);
    }
    t.sample();
    sum += at(t, 2).$1 - 0.5;
    // 50 frames of 3.3 points = 165 points = 330 device pixels of 400,
    // less the last read's part of a pixel.
    expect(sum * 400, inInclusiveRange(329 - 1e-6, 330 + 1e-6));
  });

  test('travel is read in whole device pixels, the remainder kept', () {
    final t = PointerTravel()..event(100, 50, 0);
    t.sample();
    t.set(0.5, 0.5);
    t.event(100.3, 50, 10); // 0.6 px
    expect(at(t, 2), (0.5, 0.5));
    t.event(100.6, 50, 20); // 1.2 px
    expect(at(t, 2), (0.5 + 1 / 400, 0.5));
  });

  test('a runner that cannot say when it warped: events count from the '
      'warp target (the pointer\'s place when asked)', () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    final id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50);
    expect(at(t), (0.5, 0.5));
    t.event(104, 50, 900);
    expect(at(t), (0.52, 0.5));
  });

  test('a warp time on another clock than the events is taken as untimed', () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    final id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50, time: 1 << 40, fromX: 110, fromY: 50);
    t.event(104, 50, 900);
    expect(at(t), (0.52, 0.5));
  });

  test('two warps before a stale event: it is shifted by both', () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    var id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50, time: 1000, fromX: 112, fromY: 50);
    // The second frame read no new event: the game read its own centre.
    expect(t.sample(), isFalse);
    id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50, time: 2000, fromX: 101, fromY: 50);
    // Made at 900, before both: 3 points past the read at 110.
    t.event(113, 50, 900);
    expect(at(t), closeTo2(0.515, 0.5));
  });

  test('a visible cursor without warps sits under the pointer', () {
    final t = PointerTravel()..event(110, 50, 800);
    t.sample();
    t.set(0.3, 0.3);
    t.event(120, 50, 900);
    expect(at(t), (0.35, 0.3));
    t.free();
    expect(at(t), (0.6, 0.5));
  });

  test('re-entry (from the panel, another window, the bars): a hidden '
      'cursor (mouse-look) keeps its place — no travel arrives as look; a '
      'visible one goes under the pointer', () {
    final t = PointerTravel()..event(194, 60, 800);
    t.reenter((0.5, 0.5));
    expect(at(t), (0.5, 0.5));
    t.event(196, 60, 900);
    expect(at(t), (0.51, 0.5));
    t.reenter(null);
    expect(at(t), (0.98, 0.6));
  });

  test('back in the render area after warps the player heard no events '
      "for, the pointer's first events count from where they are, whatever "
      'their stamps', () {
    // The owner's Ep201 run at 304.6-305.6 s: the window lost the key
    // window, the pointer left the view, the reticle's warps went on (60
    // points of jumps here, 276 there), and the first events back carried
    // stamps from before those warps; the next fresh event moved the
    // reticle by all of them at once.
    final t = PointerTravel()..event(100, 50, 1000);
    t.sample();
    var id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50, time: 2000, fromX: 140, fromY: 50);
    id = t.set(0.5, 0.5);
    t.warped(id, tx: 100, ty: 50, time: 3000, fromX: 120, fromY: 50);
    // Back: two events at the centre stamped before those warps.
    t.event(100, 50, 1500, back: true);
    t.reenter((0.5, 0.5));
    t.event(101, 50, 1600);
    expect(at(t), (0.505, 0.5));
    // A fresh event 2 points further on: 3 points from the re-entry.
    t.event(103, 50, 4000);
    expect(at(t), (0.515, 0.5));
    // A warp answered now, asked before the pointer came back, moves
    // nothing the re-entry placed.
    t.warped(id, tx: 100, ty: 50, time: 2500, fromX: 130, fromY: 50);
    expect(at(t), (0.515, 0.5));
  });

  test('a cursor that drifted from the pointer while hidden goes under the '
      'pointer when it is freed, and the next read gets it', () {
    // The owner's Ep101 run on Linux: the opening cutscene hides the
    // cursor, the first event keeps the game's cursor at (0, 0) and the
    // pause menu then showed the platform's pointer 0.3 of the screen away
    // from the cursor that the game hit-tested.
    final t = PointerTravel()..event(120, 60, 800);
    t.reenter((0.0, 0.0));
    t.event(140, 60, 900);
    t.sample();
    expect(at(t), (0.1, 0.0));
    t.free();
    expect(t.sample(), isTrue);
    expect(at(t), (0.7, 0.6));
  });

  test('before any event there is no cursor', () {
    expect(PointerTravel().cursor(area, 1), isNull);
  });

  test('the move that answers a warp is no mouse move, a later one is', () {
    final e = WarpEcho()
      ..warped(100, 50)
      ..warped(104, 50);
    // The OS answers both warps of two frames late, then the hand moves.
    expect(e.take(100.4, 50), isTrue);
    expect(e.take(104, 49.6), isTrue);
    expect(e.take(104, 50), isFalse);
    expect(e.take(130, 70), isFalse);
    // A real move between two warps leaves the second one waiting.
    e
      ..warped(10, 10)
      ..warped(20, 20);
    expect(e.take(15, 15), isFalse);
    expect(e.take(20, 20), isTrue);
    expect(e.take(10, 10), isFalse);
  });
}

Matcher closeTo2(double x, double y) => predicate<(double, double)>(
  (c) => (c.$1 - x).abs() < 1e-9 && (c.$2 - y).abs() < 1e-9,
  '($x, $y)',
);
