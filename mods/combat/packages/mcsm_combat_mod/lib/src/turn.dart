import 'package:prismarine_math/libm.dart' as libm;

import 'gait.dart' show rootOf;

/// A rotation whose numbers change in place, thus a frame makes none.
final class Turn {
  Turn([this.x = 0, this.y = 0, this.z = 0, this.w = 1]);
  double x, y, z, w;

  /// The vector that [rotate] gave last.
  double vx = 0, vy = 0, vz = 0;

  /// A name of its own keeps the numbers out of boxes: the compiler makes them for
  /// each `set`, as one of the engine's is called without its type.
  void put(double qx, double qy, double qz, double qw) {
    x = qx;
    y = qy;
    z = qz;
    w = qw;
  }

  void setFrom(Turn o) => put(o.x, o.y, o.z, o.w);

  void setYaw(double angle) =>
      put(0, libm.sin(angle / 2), 0, libm.cos(angle / 2));

  /// Sets this to [a] after [b]. Each of them can be this one.
  void setProduct(Turn a, Turn b) => put(
    a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
    a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
    a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
    a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
  );

  /// Sets this to [b] as seen from [a], the inverse of [a] after [b].
  void setWithin(Turn a, Turn b) => put(
    a.w * b.x - a.x * b.w - a.y * b.z + a.z * b.y,
    a.w * b.y + a.x * b.z - a.y * b.w - a.z * b.x,
    a.w * b.z - a.x * b.y + a.y * b.x - a.z * b.w,
    a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z,
  );

  /// Sets this to the shortest turn from the direction [ax], [ay], [az] to
  /// [bx], [by], [bz], both of length 1.
  void setBetween(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final d = ax * bx + ay * by + az * bz;
    if (d < -0.9999) {
      // Any axis across does it.
      ax.abs() < 0.8 ? _norm(0, az, -ay, 0) : _norm(-az, 0, ax, 0);
      return;
    }
    _norm(ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx, 1 + d);
  }

  /// Sets this to the turn that brings +z to the direction [zx], [zy], [zz] of
  /// length 1 and +y as near to the height as that allows.
  void setFacing(double zx, double zy, double zz) {
    final flat = rootOf(zx * zx + zz * zz);
    final yaw = libm.atan2(zx, zz) / 2, pitch = libm.atan2(-zy, flat) / 2;
    final sy = libm.sin(yaw), cy = libm.cos(yaw);
    final sp = libm.sin(pitch), cp = libm.cos(pitch);
    put(sp * cy, cp * sy, -sp * sy, cp * cy);
  }

  /// Sets this to the turn in the first nine numbers of [m], a matrix of 16 by
  /// columns whose axes have the length 1.
  void setMatrix(List<double> m) {
    final a = m[0], b = m[5], c = m[10];
    if (a + b + c > 0) {
      _norm(m[6] - m[9], m[8] - m[2], m[1] - m[4], 1 + a + b + c);
    } else if (a > b && a > c) {
      _norm(1 + a - b - c, m[1] + m[4], m[8] + m[2], m[6] - m[9]);
    } else if (b > c) {
      _norm(m[1] + m[4], 1 + b - a - c, m[6] + m[9], m[8] - m[2]);
    } else {
      _norm(m[8] + m[2], m[6] + m[9], 1 + c - a - b, m[1] - m[4]);
    }
  }

  /// Sets this between [a] and [b], at the share [k] of the way.
  void setMix(Turn a, Turn b, double k) {
    final near = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w < 0 ? -k : k;
    final j = 1 - k;
    _norm(
      a.x * j + b.x * near,
      a.y * j + b.y * near,
      a.z * j + b.z * near,
      a.w * j + b.w * near,
    );
  }

  /// Gives it the length 1 again.
  void normalize() => _norm(x, y, z, w);

  void _norm(double qx, double qy, double qz, double qw) {
    final l = rootOf(qx * qx + qy * qy + qz * qz + qw * qw);
    if (l < 1e-9) return put(0, 0, 0, 1);
    put(qx / l, qy / l, qz / l, qw / l);
  }

  /// Turns the vector [ax], [ay], [az] into [vx], [vy] and [vz].
  void rotate(double ax, double ay, double az) {
    final tx = 2 * (y * az - z * ay);
    final ty = 2 * (z * ax - x * az);
    final tz = 2 * (x * ay - y * ax);
    vx = ax + w * tx + y * tz - z * ty;
    vy = ay + w * ty + z * tx - x * tz;
    vz = az + w * tz + x * ty - y * tx;
  }
}
