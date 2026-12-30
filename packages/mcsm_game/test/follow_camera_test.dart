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

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
}

/// A trunk at the places [at], sampled on the way.
final class _Trunk implements CameraRoom {
  _Trunk(this.at);
  final bool Function(double x, double z) at;
  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _until(at, ax, az, bx, bz);

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
}

/// The share of the way from [ax], [az] to [bx], [bz] up to a place of [at].
double _until(
  bool Function(double x, double z) at,
  double ax,
  double az,
  double bx,
  double bz,
) {
  for (var i = 0; i <= 200; i++) {
    final k = i / 200;
    if (at(ax + (bx - ax) * k, az + (bz - az) * k)) return k;
  }
  return 1;
}

/// Leaves at the places [at], sampled on the way.
final class _Leaves implements CameraRoom {
  _Leaves(this.at);
  final bool Function(double x, double z) at;
  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _until(at, ax, az, bx, bz);

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
}

/// A tree at the places [at], which gets a veil.
final class _Tree extends _Leaves {
  _Tree(this.tree) : super((_, _) => false);
  final bool Function(double x, double z) tree;
  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _until(tree, ax, az, bx, bz) < 1;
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
    final f = Quat.fromEuler(c.tilt, c.yaw, 0).rotate(const Vec(0, 0, 1));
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

  /// Whether the head of a character at the start is in the frame, 16 to 9.
  bool shows(FollowCamera c) {
    final sn = math.sin(c.yaw), cs = math.cos(c.yaw);
    final st = math.sin(c.tilt), ct = math.cos(c.tilt);
    final dy = c.values.head - c.y;
    final ahead = -c.x * sn - c.z * cs, right = -c.z * sn + c.x * cs;
    final deep = ahead * ct - dy * st, up = ahead * st + dy * ct;
    final half = math.tan(c.values.half);
    return deep > 0.2 &&
        up.abs() < deep * half &&
        right.abs() < deep * half * 16 / 9;
  }

  /// Goes on in [room] and returns the distance to the head after each frame.
  List<double> aways(FollowCamera c, CameraRoom room, double seconds) => [
    for (var i = 0; i < seconds * 60; i++)
      (c..update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, room)).away,
  ];

  /// The most metres in a second between two of [aways], nearer and farther.
  (double, double) speeds(List<double> aways) {
    var near = 0.0, far = 0.0;
    for (var i = 1; i < aways.length; i++) {
      final v = (aways[i] - aways[i - 1]) * 60;
      near = math.max(near, -v);
      far = math.max(far, v);
    }
    return (near, far);
  }

  test('it comes before a wall and goes back with a limit to its speed', () {
    final c = camera()..yaw = -math.pi / 2;
    go(c, 1);
    expect(c.x, closeTo(4.27, 0.02));
    final wall = _Wall(2.4), came = aways(c, wall, 2.5);
    expect(c.x, lessThan(2.41));
    expect(speeds(came).$1, inInclusiveRange(2, 5.4));
    // It waits a moment before it goes back.
    wall.at = 100;
    final x = c.x, waits = aways(c, wall, 0.4);
    expect(c.x, closeTo(x, 0.15));
    final went = aways(c, wall, 3);
    expect(speeds([...waits, ...went]).$2, lessThan(2.3));
    expect(c.x, closeTo(4.27, 0.05));
  });

  test('without room behind it goes up and never comes near to the head', () {
    for (final at in [1.3, 0.8, 0.4, 0.15]) {
      final c = camera()..yaw = -math.pi / 2;
      go(c, 1);
      final wall = _Wall(at);
      for (var i = 0; i < 180; i++) {
        c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, wall);
        expect(shows(c), isTrue, reason: '$at frame $i');
        expect(c.away, greaterThan(c.values.near - 0.15), reason: '$at $i');
      }
      expect(c.x, lessThan(at + 1e-3), reason: '$at');
      expect(c.lift, greaterThan(0.5), reason: '$at');
    }
  });

  test('a wall behind it that is there for a moment does not count', () {
    final c = camera()..yaw = -math.pi / 2;
    go(c, 1);
    final wall = _Wall(0.5), came = aways(c, wall, 0.35);
    wall.at = 100;
    expect([...came, ...aways(c, wall, 1)].reduce(math.min), greaterThan(1.8));
  });

  test('it goes around a trunk and stays far away', () {
    // A trunk at the right side of the way back.
    final trunk = _Trunk((x, z) => x > 1.5 && x < 2.5 && z < 0.2 && z > -1);
    final c = camera()..yaw = -math.pi / 2;
    go(c, 1);
    expect(c.z, lessThan(0), reason: 'over the right shoulder');
    final came = aways(c, trunk, 2);
    expect(c.z, greaterThan(0.3), reason: 'over the left one');
    expect(came.last, greaterThan(4));
    expect(came.reduce(math.min), greaterThan(3.5));
    // It comes back to the right side when there is room for some time.
    aways(c, const OpenRoom(), 3);
    expect(c.z, lessThan(-0.8));
  });

  test('leaves never bring the camera nearer, and it leaves them', () {
    final c = camera()..yaw = -math.pi / 2;
    go(c, 1);
    final all = _Leaves((x, z) => x > 1);
    expect(aways(c, all, 3).reduce(math.min), greaterThan(4));
    // Leaves at the right side alone, where the camera is.
    final half = _Leaves((x, z) => x > 0.5 && z < -0.3);
    expect(aways(c, half, 3).reduce(math.min), greaterThan(4));
    expect(c.z, greaterThan(0), reason: 'over the left shoulder');
  });

  test('a tree before the view sends it slowly to the other side', () {
    double ends(_Tree tree, {bool watch = false}) {
      final c = camera()..yaw = -math.pi / 2;
      go(c, 2.5);
      if (watch) c.watch(-4, 1.2, -1);
      final was = c.z, came = aways(c, tree, 0.6);
      expect(c.z, closeTo(was, 0.05), reason: 'it waits');
      var last = c.z;
      for (var i = 0; i < 150; i++) {
        c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, tree);
        came.add(c.away);
        expect((c.z - last).abs() * 60, lessThan(2.2));
        last = c.z;
      }
      expect(came.reduce(math.min), greaterThan(4));
      return c.z;
    }

    // Before the character, and before the enemy at its other side.
    final near = _Tree((x, z) => x > 1 && x < 2 && z > -0.8 && z < 0);
    expect(ends(near), greaterThan(0.7));
    final beside = _Tree((x, z) => x < -1 && x > -2 && z > -1.2 && z < -0.8);
    expect(ends(beside, watch: true), greaterThan(0.7));
    // One that does not cover anything does not matter.
    expect(ends(_Tree((x, z) => z < -3)), closeTo(-0.95, 0.02));
  });

  test('with the bow it stays at its side', () {
    final trunk = _Trunk((x, z) => x > 1.5 && x < 2.5 && z < 0.2 && z > -1);
    final c = camera()..yaw = -math.pi / 2;
    for (var i = 0; i < 120; i++) {
      c.update(1 / 60, 0, 0, 0, 4.3, 2.3, 0.95, trunk, keeps: true);
      expect(c.z, lessThan(0));
    }
  });

  test('a leap moves the camera back at once', () {
    double z(double back) {
      final c = camera();
      for (var i = 0; i < 30; i++) {
        c.update(
          1 / 60,
          0,
          0,
          0,
          2.7,
          1.95,
          0.9,
          const OpenRoom(), //
          back: back,
        );
      }
      return c.z;
    }

    expect(z(0) - z(0.4), closeTo(0.4, 1e-6));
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
