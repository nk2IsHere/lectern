import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

/// A wall at x = [at] with the open side below it.
final class _Wall implements CameraRoom {
  _Wall(this.at);
  double at;
  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => bx <= at + 1e-6 ? 1 : math.max(0, (at - ax) / (bx - ax));

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;
}

void main() {
  FollowCamera camera() =>
      FollowCamera()..cut(0, 0, 0, distance: 4.3, height: 2.3, aside: 0.95);

  void go(FollowCamera c, double seconds, {CameraRoom? room, double fps = 60}) {
    for (var t = 0.0; t < seconds; t += 1 / fps) {
      c.update(1 / fps, 0, 0, 0, 4.3, 2.3, 0.95, room ?? const OpenRoom());
    }
  }

  test('it stands behind the character with the shoulder on the left', () {
    final c = camera();
    // It looks along +z, where the left of the frame is +x.
    expect(c.z, closeTo(-4.27, 0.02));
    expect(c.y, closeTo(2.3, 0.02));
    expect(c.x, closeTo(-0.95, 1e-9));
    c
      ..yaw = math.pi / 2
      ..update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, const OpenRoom());
    expect(c.x, closeTo(-4.27, 0.02));
    expect(c.z, closeTo(0.95, 1e-9));
    final f = c.rotation.rotate(const Vec(0, 0, 1));
    expect(f.x, closeTo(math.cos(c.tilt), 1e-6));
    expect(f.y, lessThan(0));
  });

  test('a look up stays over the ground and a look down has a limit', () {
    final c = camera()..turn(0, -2);
    go(c, 0.1);
    expect(c.pitch, c.values.up);
    expect(c.y, greaterThanOrEqualTo(c.values.ground - 1e-9));
    c.turn(0, 9);
    go(c, 0.1);
    expect(c.pitch, c.values.down);
    expect(c.y, greaterThan(4));
  });

  test('another view comes smoothly and equally at each frame rate', () {
    double after(double fps, double seconds) {
      final c = camera();
      for (var i = 0; i < (seconds * fps).round(); i++) {
        c.update(1 / fps, 0, 0, 0, 7, 4.6, 0.6, const OpenRoom());
      }
      return c.away;
    }

    expect(after(60, 0.05), closeTo(4.38, 0.15));
    expect(after(60, 0.2), closeTo(after(120, 0.2), 0.03));
    expect(after(30, 0.2), closeTo(after(120, 0.2), 0.08));
    final c = camera();
    for (var i = 0; i < 180; i++) {
      c.update(1 / 60, 0, 0, 0, 7, 4.6, 0.6, const OpenRoom());
    }
    expect(c.y, closeTo(4.6, 0.02));
  });

  test('it comes in front of a wall at once and goes back slowly', () {
    final c = camera()..yaw = -math.pi / 2;
    go(c, 1);
    expect(c.x, closeTo(4.27, 0.02));
    final wall = _Wall(1.5);
    c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, wall);
    expect(c.x, closeTo(1.5, 1e-6));
    wall.at = 100;
    var last = c.x;
    for (var i = 0; i < 90; i++) {
      c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, wall);
      expect(c.x - last, lessThan(0.12));
      last = c.x;
    }
    expect(c.x, closeTo(4.27, 0.05));
    // Before a wall right behind the character it goes up and looks down.
    final tilt = c.tilt;
    wall.at = 0.1;
    c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, wall);
    expect(c.away, closeTo(c.values.near, 1e-6));
    expect(c.x, closeTo(0.1, 1e-6));
    expect(c.y, greaterThan(c.values.head + 0.8));
    expect(c.lift, greaterThan(0.7));
    expect(c.tilt, greaterThan(tilt + 0.1));
  });

  test('the way up over the character begins without a jump', () {
    final c = camera()..yaw = -math.pi / 2, wall = _Wall(4);
    double? y, tilt;
    for (; wall.at > 0.05; wall.at -= 0.02) {
      c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, wall);
      if (y != null) {
        expect((c.y - y).abs(), lessThan(0.12), reason: '${wall.at}');
        expect((c.tilt - tilt!).abs(), lessThan(0.05), reason: '${wall.at}');
      }
      y = c.y;
      tilt = c.tilt;
    }
    expect(c.lift, greaterThan(0.7));
  });

  test('the head of a character that jumps stays in the frame', () {
    // The share of the way from the middle to the top edge at which the top of
    // the head is, and the height of the camera, for a jump seen from [away].
    (double, double) jump(double away, double most) {
      final c = FollowCamera()
        ..cut(0, 0, 0, distance: away, height: 2.1, aside: 0.7);
      final v = c.values, low = c.y;
      var top = 0.0, up = 0.0, was = c.y;
      for (var t = 0.0; t < 0.6; t += 1 / 60) {
        final h = most * 4 * t * (0.6 - t) / 0.36;
        c.update(
          1 / 60,
          0,
          h * 0.45,
          0,
          away,
          2.1,
          0.7,
          const OpenRoom(), //
          over: h * 0.55,
        );
        final flat = math.sqrt(c.x * c.x + c.z * c.z);
        final at = math.atan2(h + v.crown - c.y, flat) + c.tilt;
        top = math.max(top, math.tan(at) / math.tan(v.half));
        up = math.max(up, c.y - low);
        expect((c.y - was).abs(), lessThan(0.12), reason: 'without a jerk');
        was = c.y;
      }
      return (top, up);
    }

    final (near, _) = jump(2.4, 1.25);
    expect(near, lessThan(1));
    final (far, calm) = jump(4.9, 1.25);
    expect(far, lessThan(1));
    expect(calm, lessThan(0.6));
  });

  test('a snapshot goes on in the same way', () {
    final c = camera()..turn(1, 0.2);
    go(c, 0.2);
    final reg = SnapRegistry();
    final w = SnapWriter(reg);
    c.snapWrite(w);
    w.finish();
    final d = FollowCamera()..snapRead(SnapReader(reg, w.takeBytes()));
    go(c, 0.1);
    go(d, 0.1);
    expect([d.x, d.y, d.z, d.tilt, d.yaw], [c.x, c.y, c.z, c.tilt, c.yaw]);
  });

  test('the turns wrap at half a circle', () {
    final c = camera()..turn(3, 0);
    c.turn(1, 0);
    expect(c.yaw, closeTo(4 - 2 * math.pi, 1e-12));
    c.turn(-5, 0);
    expect(c.yaw, closeTo(-1, 1e-12));
  });

  test('the nearest place on walk boxes and the room around them', () {
    final boxes = _boxes();
    final out = Float64List(3);
    expect(boxes.nearestFlat(1, 0, 1, out), 0);
    expect(out, [1, 0.5, 1]);
    expect(boxes.nearestFlat(6, 0, 2, out), 2);
    expect(out, [4, 0.5, 2]);
    expect(boxes.nearestFlat(-3, 0, -4, out), 5);
    expect(out, [0, 0.5, 0]);
    final room = WalkRoom(boxes, margin: 1);
    expect(room.free(1, 1.6, 1, 3, 2, 3), 1);
    expect(room.free(2, 1.6, 2, 8, 2, 2), closeTo(0.5, 0.02));
    expect(room.free(3.5, 1.6, 2, 9.5, 2, 2), closeTo(0.25, 0.02));
  });
}

/// A floor of 4 by 4 at the height 0.5 of two triangles.
WalkBoxes _boxes() => WalkBoxes.load({
  'mName': 'x',
  'mVerts': [
    for (final (x, z) in [(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)])
      {
        'mPos': [x, 0.5, z],
      },
  ],
  'mNormals': [
    [0.0, 1.0, 0.0],
  ],
  'mTris': [
    for (final v in [
      [0, 2, 1],
      [0, 3, 2],
    ])
      {
        'mVerts': v,
        'mEdgeInfo': [
          for (var i = 0; i < 3; i++) {'mEdgeDest': -1},
        ],
        'mNormal': 0,
        'mFlags': 0,
        'mVertOffsets': [0, 0, 0],
        'mVertScales': [0.0, 0.0, 0.0],
      },
  ],
})!;
