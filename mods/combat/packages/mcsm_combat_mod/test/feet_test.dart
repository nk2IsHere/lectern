import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

void main() {
  test('a jump is as high and as long at each number of frames', () {
    for (final frames in [30, 60, 144]) {
      final f = Feet()..place(0, 2, 0), on = OpenGround(2);
      expect(f.jump(1.25), isTrue);
      expect(f.jump(1.25), isFalse, reason: 'not in the air');
      var most = 0.0, time = 0.0;
      while (f.inAir) {
        f.move(on, 0, 0.05, 1 / frames);
        most = math.max(most, f.height);
        time += 1 / frames;
      }
      expect(most, closeTo(1.25, 0.05), reason: '$frames frames');
      expect(time, closeTo(0.6, 1 / frames + 0.01), reason: '$frames frames');
      expect(f.landed, closeTo(8.3, 0.5));
      expect(f.y, 2);
      f.move(on, 0, 0, 1 / frames);
      expect(f.landed, 0);
    }
  });

  test('a small step shows itself over some frames', () {
    final f = Feet()..place(0, 0, 0);
    f.move(OpenGround(-0.04), 0, 0, 1 / 60);
    expect(f.y, -0.04);
    expect(f.shown, closeTo(0, 1e-9));
    for (var i = 0; i < 30; i++) {
      f.move(OpenGround(-0.04), 0, 0, 1 / 60);
    }
    expect(f.shown, closeTo(-0.04, 1e-3));
  });

  test('without a ground below it falls, and a snapshot goes on', () {
    final on = OpenGround(-3), a = Feet()..place(0, 0, 0);
    for (var i = 0; i < 10; i++) {
      a.move(on, 0.1, 0, 1 / 60);
    }
    expect(a.inAir, isTrue);
    final reg = SnapRegistry(), w = SnapWriter(reg);
    a.snapWrite(w);
    w.finish();
    final b = Feet()..snapRead(SnapReader(reg, w.takeBytes()));
    for (var i = 0; i < 30; i++) {
      a.move(on, 0.1, 0, 1 / 60);
      b.move(on, 0.1, 0, 1 / 60);
      expect((b.x, b.y, b.rises), (a.x, a.y, a.rises));
    }
    expect((a.y, a.inAir), (-3, false));
  });
}
