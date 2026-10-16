// mcsm patch P1 (PATCHES.md): run-stable draw-order keys.
import 'package:flutter_scene/src/render/draw_order_keys.dart';
import 'package:flutter_scene/src/render/pipeline_warm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keys number objects in the order of first use and never change', () {
    final a = Object(), b = Object(), c = Object();
    final ka = drawOrderKeyOf(a);
    final kb = drawOrderKeyOf(b);
    expect(kb, ka + 1);
    expect(drawOrderKeyOf(a), ka);
    final kc = drawOrderKeyOf(c);
    expect(kc, kb + 1);
    expect([drawOrderKeyOf(c), drawOrderKeyOf(b)], [kc, kb]);
  });

  test('equal objects that are not identical get their own keys', () {
    final x = [1], y = [1];
    expect(drawOrderKeyOf(x), isNot(drawOrderKeyOf(y)));
  });

  test('a warm-up frame (P6) numbers nothing the shown frames see', () {
    final seen = Object(), first = Object(), next = Object();
    final kSeen = drawOrderKeyOf(seen);
    PipelineWarm.active = true;
    try {
      expect(drawOrderKeyOf(seen), kSeen);
      final scratch = drawOrderKeyOf(first);
      expect(drawOrderKeyOf(first), scratch);
      expect(scratch, greaterThan(kSeen));
    } finally {
      PipelineWarm.active = false;
    }
    // After it, keys continue as if it never ran.
    expect(drawOrderKeyOf(first), kSeen + 1);
    expect(drawOrderKeyOf(next), kSeen + 2);
  });
}
