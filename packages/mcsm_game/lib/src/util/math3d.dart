// The engine's vector and quaternion math (see formats/telltale/engine-api/
// agents.md, "Transforms and math"): float32 with the exe's operation order,
// the eps rule, its Euler convention.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_math/libm.dart' as libm;

/// `1e-20` as the exe's float constant (0x1e3ce508).
final double _eps = f32(1e-20);

/// rad → deg and deg → rad, the exe's float32 constants.
const double radToDeg = 57.2957763671875;
final double degToRad = f32(0.0174532924);

@pragma('vm:prefer-inline')
double _mul(double a, double b) => f32(a * b);
@pragma('vm:prefer-inline')
double _add(double a, double b) => f32(a + b);
@pragma('vm:prefer-inline')
double _sub(double a, double b) => f32(a - b);

/// The eps rule: `sqrt(n2)` when `n2 − 1e‑20 ≥ 0`, else 1 (NaN too).
double _guardedLength(double n2) =>
    _sub(n2, _eps) >= 0 ? f32(math.sqrt(n2)) : 1.0;

final class Vec {
  const Vec(this.x, this.y, this.z);
  static const zero = Vec(0, 0, 0);
  final double x, y, z;

  Vec operator +(Vec b) => Vec(_add(b.x, x), _add(b.y, y), _add(b.z, z));
  Vec operator -(Vec b) => Vec(_sub(x, b.x), _sub(y, b.y), _sub(z, b.z));
  Vec scale(double s) => Vec(_mul(x, s), _mul(y, s), _mul(z, s));

  /// `(a.y·b.y + a.x·b.x) + a.z·b.z`.
  double dot(Vec b) => _add(_add(_mul(y, b.y), _mul(x, b.x)), _mul(z, b.z));

  Vec cross(Vec b) => Vec(
    _sub(_mul(y, b.z), _mul(z, b.y)),
    _sub(_mul(z, b.x), _mul(x, b.z)),
    _sub(_mul(x, b.y), _mul(y, b.x)),
  );

  /// `(x² + y²) + z²`.
  double get lengthSq => _add(_add(_mul(x, x), _mul(y, y)), _mul(z, z));
  double get length => f32(math.sqrt(lengthSq));

  /// `(hi + lo).scale(0.5)` (a box's centre) into out[at..at + 2], the
  /// same float32 steps without the vectors.
  static void centreInto(Vec lo, Vec hi, Float64List out, int at) {
    out
      ..[at] = _mul(_add(lo.x, hi.x), 0.5)
      ..[at + 1] = _mul(_add(lo.y, hi.y), 0.5)
      ..[at + 2] = _mul(_add(lo.z, hi.z), 0.5);
  }

  /// [length] of (x, y, z) given as numbers.
  static double lengthOf(double x, double y, double z) =>
      f32(math.sqrt(_add(_add(_mul(x, x), _mul(y, y)), _mul(z, z))));

  /// `(y² + x²) + z²` (the guard's and VectorDistance's order).
  double get lengthSqYx => _add(_add(_mul(y, y), _mul(x, x)), _mul(z, z));
  double get guardedLength => _guardedLength(lengthSqYx);

  /// `v·(target/len)` with the eps rule (a zero vector stays zero).
  Vec withLength(double target) => scale(f32(target / guardedLength));
  Vec normalized() => withLength(1);

  @override
  String toString() => 'Vec($x, $y, $z)';
}

/// A world frame composed in place, with [Vec] and [Quat]'s operations and
/// rounding: position ([px], [py], [pz]) and rotation ([qx]…[qw]) (perf:
/// a Vec and a Quat per step of a parent chain).
final class FrameAcc {
  double px = 0, py = 0, pz = 0, qx = 0, qy = 0, qz = 0, qw = 1;

  void set(
    double px,
    double py,
    double pz,
    double qx,
    double qy,
    double qz,
    double qw,
  ) {
    this.px = px;
    this.py = py;
    this.pz = pz;
    this.qx = qx;
    this.qy = qy;
    this.qz = qz;
    this.qw = qw;
  }

  /// This frame then local (l, b): `(p + q.rotate(l), q * b)`.
  void compose(
    double lx,
    double ly,
    double lz,
    double bx,
    double by,
    double bz,
    double bw,
  ) {
    final x = qx, y = qy, z = qz, w = qw;
    final tx = _mul(_sub(_mul(y, lz), _mul(z, ly)), 2);
    final ty = _mul(_sub(_mul(z, lx), _mul(x, lz)), 2);
    final tz = _mul(_sub(_mul(x, ly), _mul(y, lx)), 2);
    final rx = _add(_add(lx, _mul(w, tx)), _sub(_mul(y, tz), _mul(z, ty)));
    final ry = _add(_add(ly, _mul(w, ty)), _sub(_mul(z, tx), _mul(x, tz)));
    final rz = _add(_add(lz, _mul(w, tz)), _sub(_mul(x, ty), _mul(y, tx)));
    px = _add(rx, px);
    py = _add(ry, py);
    pz = _add(rz, pz);
    qx = _sub(_add(_add(_mul(bw, x), _mul(bx, w)), _mul(bz, y)), _mul(by, z));
    qy = _sub(_add(_add(_mul(bw, y), _mul(by, w)), _mul(z, bx)), _mul(bz, x));
    qz = _sub(_add(_add(_mul(bw, z), _mul(bz, w)), _mul(by, x)), _mul(y, bx));
    qw = _sub(_sub(_sub(_mul(bw, w), _mul(bx, x)), _mul(by, y)), _mul(bz, z));
  }

  /// [toLocal]'s and [toLocalRotation]'s output.
  double lx = 0, ly = 0, lz = 0, lqx = 0, lqy = 0, lqz = 0, lqw = 1;

  /// World rotation b in this frame's axes, `q.conj * b`.
  void toLocalRotation(double bx, double by, double bz, double bw) {
    final x = -qx, y = -qy, z = -qz, w = qw;
    lqx = _sub(_add(_add(_mul(bw, x), _mul(bx, w)), _mul(bz, y)), _mul(by, z));
    lqy = _sub(_add(_add(_mul(bw, y), _mul(by, w)), _mul(z, bx)), _mul(bz, x));
    lqz = _sub(_add(_add(_mul(bw, z), _mul(bz, w)), _mul(by, x)), _mul(y, bx));
    lqw = _sub(_sub(_sub(_mul(bw, w), _mul(bx, x)), _mul(by, y)), _mul(bz, z));
  }

  /// World point t in this frame's axes: `q.conj.rotate(t - p)`.
  void toLocal(double tx, double ty, double tz) {
    final vx = _sub(tx, px), vy = _sub(ty, py), vz = _sub(tz, pz);
    final x = -qx, y = -qy, z = -qz, w = qw;
    final ax = _mul(_sub(_mul(y, vz), _mul(z, vy)), 2);
    final ay = _mul(_sub(_mul(z, vx), _mul(x, vz)), 2);
    final az = _mul(_sub(_mul(x, vy), _mul(y, vx)), 2);
    lx = _add(_add(vx, _mul(w, ax)), _sub(_mul(y, az), _mul(z, ay)));
    ly = _add(_add(vy, _mul(w, ay)), _sub(_mul(z, ax), _mul(x, az)));
    lz = _add(_add(vz, _mul(w, az)), _sub(_mul(x, ay), _mul(y, ax)));
  }
}

final class Quat {
  const Quat(this.x, this.y, this.z, this.w);
  static const identity = Quat(0, 0, 0, 1);
  final double x, y, z, w;

  Quat get conj => Quat(-x, -y, -z, w);

  /// The Hamilton product `this ⊗ b` (QuaternionComposite, parent ⊗ local).
  Quat operator *(Quat b) {
    final a = this;
    return Quat(
      _sub(
        _add(_add(_mul(b.w, a.x), _mul(b.x, a.w)), _mul(b.z, a.y)),
        _mul(b.y, a.z),
      ),
      _sub(
        _add(_add(_mul(b.w, a.y), _mul(b.y, a.w)), _mul(a.z, b.x)),
        _mul(b.z, a.x),
      ),
      _sub(
        _add(_add(_mul(b.w, a.z), _mul(b.z, a.w)), _mul(b.y, a.x)),
        _mul(a.y, b.x),
      ),
      _sub(
        _sub(_sub(_mul(b.w, a.w), _mul(b.x, a.x)), _mul(b.y, a.y)),
        _mul(b.z, a.z),
      ),
    );
  }

  /// Normalise with the eps rule; a failed guard gives the identity.
  Quat normalized() {
    final n2 = _add(_add(_add(_mul(y, y), _mul(x, x)), _mul(z, z)), _mul(w, w));
    if (!(_sub(n2, _eps) >= 0)) return identity;
    final inv = f32(1 / f32(math.sqrt(n2)));
    return Quat(_mul(x, inv), _mul(y, inv), _mul(z, inv), _mul(w, inv));
  }

  /// `conj.rotate(a - b).scale(s)` written into [out] (x, y, z): the same
  /// float32 steps without the vectors and quaternion between (perf: a
  /// walker's velocity each frame).
  void conjRotateDiffScaledInto(Vec a, Vec b, double s, Float64List out) {
    final vx = _sub(a.x, b.x), vy = _sub(a.y, b.y), vz = _sub(a.z, b.z);
    final cx = -x, cy = -y, cz = -z;
    final tx = _mul(_sub(_mul(cy, vz), _mul(cz, vy)), 2);
    final ty = _mul(_sub(_mul(cz, vx), _mul(cx, vz)), 2);
    final tz = _mul(_sub(_mul(cx, vy), _mul(cy, vx)), 2);
    out
      ..[0] = _mul(
        _add(_add(vx, _mul(w, tx)), _sub(_mul(cy, tz), _mul(cz, ty))),
        s,
      )
      ..[1] = _mul(
        _add(_add(vy, _mul(w, ty)), _sub(_mul(cz, tx), _mul(cx, tz))),
        s,
      )
      ..[2] = _mul(
        _add(_add(vz, _mul(w, tz)), _sub(_mul(cx, ty), _mul(cy, tx))),
        s,
      );
  }

  /// [conjRotateDiffScaledInto] of Quat(x, y, z, w) with a = (ax, ay, az).
  static void conjRotateDiffScaledOf(
    double x,
    double y,
    double z,
    double w,
    double ax,
    double ay,
    double az,
    Vec b,
    double s,
    Float64List out,
  ) {
    final vx = _sub(ax, b.x), vy = _sub(ay, b.y), vz = _sub(az, b.z);
    final cx = -x, cy = -y, cz = -z;
    final tx = _mul(_sub(_mul(cy, vz), _mul(cz, vy)), 2);
    final ty = _mul(_sub(_mul(cz, vx), _mul(cx, vz)), 2);
    final tz = _mul(_sub(_mul(cx, vy), _mul(cy, vx)), 2);
    out
      ..[0] = _mul(
        _add(_add(vx, _mul(w, tx)), _sub(_mul(cy, tz), _mul(cz, ty))),
        s,
      )
      ..[1] = _mul(
        _add(_add(vy, _mul(w, ty)), _sub(_mul(cz, tx), _mul(cx, tz))),
        s,
      )
      ..[2] = _mul(
        _add(_add(vz, _mul(w, tz)), _sub(_mul(cx, ty), _mul(cy, tx))),
        s,
      );
  }

  /// `p + rotate(Vec(vx, vy, vz))` into out[at], out[at + 1], out[at + 2]:
  /// the same float32 steps without the vectors (perf: corners and points
  /// placed each frame).
  void placeInto(
    Vec p,
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final tx = _mul(_sub(_mul(y, vz), _mul(z, vy)), 2);
    final ty = _mul(_sub(_mul(z, vx), _mul(x, vz)), 2);
    final tz = _mul(_sub(_mul(x, vy), _mul(y, vx)), 2);
    out
      ..[at] = _add(
        _add(_add(vx, _mul(w, tx)), _sub(_mul(y, tz), _mul(z, ty))),
        p.x,
      )
      ..[at + 1] = _add(
        _add(_add(vy, _mul(w, ty)), _sub(_mul(z, tx), _mul(x, tz))),
        p.y,
      )
      ..[at + 2] = _add(
        _add(_add(vz, _mul(w, tz)), _sub(_mul(x, ty), _mul(y, tx))),
        p.z,
      );
  }

  /// `conj.rotate(Vec(vx, vy, vz) - p)` into out[at..at + 2]: a world point
  /// in this frame (the same float32 steps without the vectors).
  void toLocalInto(
    Vec p,
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final dx = _sub(vx, p.x), dy = _sub(vy, p.y), dz = _sub(vz, p.z);
    final cx = -x, cy = -y, cz = -z;
    final tx = _mul(_sub(_mul(cy, dz), _mul(cz, dy)), 2);
    final ty = _mul(_sub(_mul(cz, dx), _mul(cx, dz)), 2);
    final tz = _mul(_sub(_mul(cx, dy), _mul(cy, dx)), 2);
    out
      ..[at] = _add(_add(dx, _mul(w, tx)), _sub(_mul(cy, tz), _mul(cz, ty)))
      ..[at + 1] = _add(_add(dy, _mul(w, ty)), _sub(_mul(cz, tx), _mul(cx, tz)))
      ..[at + 2] = _add(
        _add(dz, _mul(w, tz)),
        _sub(_mul(cx, ty), _mul(cy, tx)),
      );
  }

  /// `conj.rotate(Vec(vx, vy, vz))` into out[at..at + 2] (the same float32
  /// steps without the vectors).
  void conjRotateInto(
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final cx = -x, cy = -y, cz = -z;
    final tx = _mul(_sub(_mul(cy, vz), _mul(cz, vy)), 2);
    final ty = _mul(_sub(_mul(cz, vx), _mul(cx, vz)), 2);
    final tz = _mul(_sub(_mul(cx, vy), _mul(cy, vx)), 2);
    out
      ..[at] = _add(_add(vx, _mul(w, tx)), _sub(_mul(cy, tz), _mul(cz, ty)))
      ..[at + 1] = _add(_add(vy, _mul(w, ty)), _sub(_mul(cz, tx), _mul(cx, tz)))
      ..[at + 2] = _add(
        _add(vz, _mul(w, tz)),
        _sub(_mul(cx, ty), _mul(cy, tx)),
      );
  }

  /// `p + Quat(x, y, z, w).rotate(Vec(vx, vy, vz))` into out[at..at + 2]
  /// from numbers ([placeInto]'s steps).
  static void placeOf(
    double x,
    double y,
    double z,
    double w,
    double px,
    double py,
    double pz,
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final tx = _mul(_sub(_mul(y, vz), _mul(z, vy)), 2);
    final ty = _mul(_sub(_mul(z, vx), _mul(x, vz)), 2);
    final tz = _mul(_sub(_mul(x, vy), _mul(y, vx)), 2);
    out
      ..[at] = _add(
        _add(_add(vx, _mul(w, tx)), _sub(_mul(y, tz), _mul(z, ty))),
        px,
      )
      ..[at + 1] = _add(
        _add(_add(vy, _mul(w, ty)), _sub(_mul(z, tx), _mul(x, tz))),
        py,
      )
      ..[at + 2] = _add(
        _add(_add(vz, _mul(w, tz)), _sub(_mul(x, ty), _mul(y, tx))),
        pz,
      );
  }

  /// `Quat(x, y, z, w).rotate(Vec(vx, vy, vz))` into out[at..at + 2] from
  /// numbers ([rotate]'s steps).
  static void rotateOf(
    double x,
    double y,
    double z,
    double w,
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final tx = _mul(_sub(_mul(y, vz), _mul(z, vy)), 2);
    final ty = _mul(_sub(_mul(z, vx), _mul(x, vz)), 2);
    final tz = _mul(_sub(_mul(x, vy), _mul(y, vx)), 2);
    out
      ..[at] = _add(_add(vx, _mul(w, tx)), _sub(_mul(y, tz), _mul(z, ty)))
      ..[at + 1] = _add(_add(vy, _mul(w, ty)), _sub(_mul(z, tx), _mul(x, tz)))
      ..[at + 2] = _add(_add(vz, _mul(w, tz)), _sub(_mul(x, ty), _mul(y, tx)));
  }

  /// `Quat(x, y, z, w).conj.rotate(Vec(vx, vy, vz) - p)` into
  /// out[at..at + 2] from numbers ([toLocalInto]'s steps).
  static void toLocalOf(
    double x,
    double y,
    double z,
    double w,
    double px,
    double py,
    double pz,
    double vx,
    double vy,
    double vz,
    Float64List out,
    int at,
  ) {
    final dx = _sub(vx, px), dy = _sub(vy, py), dz = _sub(vz, pz);
    final cx = -x, cy = -y, cz = -z;
    final tx = _mul(_sub(_mul(cy, dz), _mul(cz, dy)), 2);
    final ty = _mul(_sub(_mul(cz, dx), _mul(cx, dz)), 2);
    final tz = _mul(_sub(_mul(cx, dy), _mul(cy, dx)), 2);
    out
      ..[at] = _add(_add(dx, _mul(w, tx)), _sub(_mul(cy, tz), _mul(cz, ty)))
      ..[at + 1] = _add(_add(dy, _mul(w, ty)), _sub(_mul(cz, tx), _mul(cx, tz)))
      ..[at + 2] = _add(
        _add(dz, _mul(w, tz)),
        _sub(_mul(cx, ty), _mul(cy, tx)),
      );
  }

  /// `Quat(ax, ay, az, aw) * Quat(bx, by, bz, bw)` into out[at..at + 3]
  /// from numbers ([operator *]'s steps).
  static void productOf(
    double ax,
    double ay,
    double az,
    double aw,
    double bx,
    double by,
    double bz,
    double bw,
    Float64List out,
    int at,
  ) {
    out
      ..[at] = _sub(
        _add(_add(_mul(bw, ax), _mul(bx, aw)), _mul(bz, ay)),
        _mul(by, az),
      )
      ..[at + 1] = _sub(
        _add(_add(_mul(bw, ay), _mul(by, aw)), _mul(az, bx)),
        _mul(bz, ax),
      )
      ..[at + 2] = _sub(
        _add(_add(_mul(bw, az), _mul(bz, aw)), _mul(by, ax)),
        _mul(ay, bx),
      )
      ..[at + 3] = _sub(
        _sub(_sub(_mul(bw, aw), _mul(bx, ax)), _mul(by, ay)),
        _mul(bz, az),
      );
  }

  /// `rotate(q, v)`: `t = 2·(q.xyz × v)`, `v + q.w·t + q.xyz × t`;
  /// q isn't normalised.
  Vec rotate(Vec v) {
    final tx = _mul(_sub(_mul(y, v.z), _mul(z, v.y)), 2);
    final ty = _mul(_sub(_mul(z, v.x), _mul(x, v.z)), 2);
    final tz = _mul(_sub(_mul(x, v.y), _mul(y, v.x)), 2);
    return Vec(
      _add(_add(v.x, _mul(w, tx)), _sub(_mul(y, tz), _mul(z, ty))),
      _add(_add(v.y, _mul(w, ty)), _sub(_mul(z, tx), _mul(x, tz))),
      _add(_add(v.z, _mul(w, tz)), _sub(_mul(x, ty), _mul(y, tx))),
    );
  }

  /// `Quaternion::SetEuler(X, Y, Z)`, radians: qY ⊗ qZ ⊗ qX,
  /// float half-angle sines and cosines, double products, then normalised.
  factory Quat.fromEuler(double bx, double hy, double az) {
    double c(double a) => f32(libm.cos(f32(a * 0.5)));
    double s(double a) => f32(libm.sin(f32(a * 0.5)));
    final cX = c(bx),
        sX = s(bx),
        cY = c(hy),
        sY = s(hy),
        cZ = c(az),
        sZ = s(az);
    return Quat(
      f32(cZ * cY * sX + sZ * sY * cX),
      f32(sZ * cY * sX + cZ * sY * cX),
      f32(sZ * cY * cX - cZ * sY * sX),
      f32(cZ * cY * cX - sZ * sY * sX),
    ).normalized();
  }

  /// `Quaternion::GetEuler` → (X, Y, Z) radians, with the 0.499
  /// pole test and +π/2 attitude at both poles.
  (double, double, double) toEuler() {
    final ww = _mul(w, w), xx = _mul(x, x), yy = _mul(y, y), zz = _mul(z, z);
    final unit = ((yy + xx) + zz) + ww;
    final test = _add(_mul(y, x), _mul(z, w));
    if (test > 0.499 * unit) {
      return (0, f32(2 * libm.atan2(x, w)), f32(math.pi / 2));
    }
    if (test < -0.499 * unit) {
      return (0, f32(-2 * libm.atan2(x, w)), f32(math.pi / 2));
    }
    final heading = libm.atan2(
      _sub(_mul(_mul(y, 2), w), _mul(_mul(x, 2), z)),
      f32(xx - yy - zz + ww),
    );
    final attitude = libm.asin(f32(test * 2.0 / unit));
    final bank = libm.atan2(
      _sub(_mul(_mul(x, 2), w), _mul(_mul(y, 2), z)),
      f32(yy - xx - zz + ww),
    );
    return (f32(bank), f32(heading), f32(attitude));
  }

  @override
  String toString() => 'Quat($x, $y, $z, $w)';
}

/// An axis-angle rotation, normalised with the eps rule (the axis isn't).
Quat axisAngle(Vec axis, double halfAngle) {
  final s = f32(libm.sin(halfAngle)), c = f32(libm.cos(halfAngle));
  return Quat(
    _mul(axis.x, s),
    _mul(axis.y, s),
    _mul(axis.z, s),
    c,
  ).normalized();
}
