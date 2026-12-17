import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'affector.dart';
import 'emitter.dart';
import 'particles.g.dart';
import 'store.dart';

/// The bucket simulation over each bucket's records for a frame of [dt]
/// seconds (the frame step times Scene Time Scale), clamped to one second.
/// Each particle steps at its emitter's time scale. The velocity steps
/// first, then the position, the drag, the drag by speed and the rotation. A particle dies at its life
/// and the last record takes its place. It reads the emitters' keys through
/// [emitters] and runs on the store's isolate.
final class BucketStep extends ChunkSystem {
  // alloc-cold: once per store
  BucketStep(this.t, this.emitters)
    : super(
        'bucket step',
        Query(t.particles.store, all: [t.particles, t.bucket]),
        writes: [t.particles],
      );

  final S2particlesTables t;
  final List<Emitter?> emitters;
  double dt = 0;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    final b = t.bucket..view(chunk);
    for (var r = from; r < to; r++) {
      final n = p.countAt(r);
      if (n == 0) continue;
      final left = _bucket(p.fOffsetAt(r), p.dOffsetAt(r), n, b.localAt(r));
      if (left != n) p.setCountAt(r, left);
    }
  }

  /// Steps bucket [id] alone.
  void runBucket(int id) {
    final p = t.particles;
    final n = p.count(id);
    if (n == 0) return;
    final left = _bucket(p.fOffset(id), p.dOffset(id), n, t.bucket.local(id));
    if (left != n) p.setCount(id, left);
  }

  /// Steps the [n] records at [f0] and [d0]. Returns the records left.
  int _bucket(int f0, int d0, int n, int local) {
    final jobDt = math.min(dt, 1.0);
    if (jobDt == 0) return n;
    final f = t.particles.fData, d = t.particles.dData;
    final es = emitters;
    for (var i = 0; i < n;) {
      final fo = f0 + i * fWords, dof = d0 + i * dWords;
      final e = es[d[dof + dEmitter].toInt()]!, k = e.keys;
      final h = jobDt * e.timeScale;
      if (e.killPending) d[dof + dAge] = d[dof + dLife];
      final lu = k.lifeUpdate;
      d[dof + dAge] += lu > 0 ? lu * h : h;
      if (!(d[dof + dLife] > d[dof + dAge]) && (lu > 0 || e.killPending)) {
        n = _removeSwap(f, d, f0, d0, i, n);
        e.live--;
        continue;
      }
      final planes = e.group?.planes;
      final hit = planes == null
          ? _free
          : _collide(f, fo, d, dof, e, planes, h);
      if (hit == _killed) {
        n = _removeSwap(f, d, f0, d0, i, n);
        e.live--;
        continue;
      }
      // A particle that collided this step takes no acceleration, and
      // stops when slower than 0.05.
      final acc = k.acceleration.storage, g = hit == _hit ? 0.0 : h;
      f
        ..[fo + vX] = acc[0] * g + f[fo + vX]
        ..[fo + vY] = acc[1] * g + f[fo + vY]
        ..[fo + vZ] = acc[2] * g + f[fo + vZ];
      if (local == 0) {
        final tp = e.teleport.storage;
        f
          ..[fo] += tp[0]
          ..[fo + 1] += tp[1]
          ..[fo + 2] += tp[2];
      }
      if (hit == _hit) {
        final x = f[fo + vX], y = f[fo + vY], z = f[fo + vZ];
        if (math.sqrt(x * x + y * y + z * z) < 0.05) {
          f
            ..[fo + vX] = 0
            ..[fo + vY] = 0
            ..[fo + vZ] = 0;
        }
      }
      final sw = k.speedWeight;
      final px = sw * (h * f[fo + vX]) + f[fo];
      final py = sw * (h * f[fo + vY]) + f[fo + 1];
      final pz = sw * (h * f[fo + vZ]) + f[fo + 2];
      f
        ..[fo] = px
        ..[fo + 1] = py
        ..[fo + 2] = pz;
      final maxSize = math.max(d[dof + dSizeX], d[dof + dSizeY]);
      final dr = ((-1 / maxSize) * k.drag) * h;
      final ax = dr * f[fo + vX] + f[fo + vX];
      final ay = dr * f[fo + vY] + f[fo + vY];
      final az = dr * f[fo + vZ] + f[fo + vZ];
      f
        ..[fo + vX] = ax
        ..[fo + vY] = ay
        ..[fo + vZ] = az;
      final vx = f[fo + vX], vy = f[fo + vY], vz = f[fo + vZ];
      final s2 = vx * vx + vy * vy + vz * vz;
      final s = s2 < 1e-20 ? 1.0 : math.sqrt(s2);
      final m = ((s * s * 0.615) * (k.dragBySpeed * 0.47)) * maxSize;
      if (m < s && s > 0 && s.isFinite && s.abs() < 1e30) {
        final q = m / s;
        f
          ..[fo + vX] = vx - vx * q
          ..[fo + vY] = vy - vy * q
          ..[fo + vZ] = vz - vz * q;
      } else {
        f
          ..[fo + vX] = 0
          ..[fo + vY] = 0
          ..[fo + vZ] = 0;
      }
      d[dof + dRotation] = h * d[dof + dRotationSpeed] + d[dof + dRotation];
      i++;
    }
    return n;
  }

  /// Puts the last of [n] records in the place of record [i]. Returns the
  /// records left.
  static int _removeSwap(
    Float32List f,
    Float64List d,
    int f0,
    int d0,
    int i,
    int n,
  ) {
    final last = n - 1;
    if (i != last) {
      copyRecords(
        f,
        f0 + i * fWords,
        f0 + last * fWords,
        d,
        d0 + i * dWords,
        d0 + last * dWords,
        1,
      );
    }
    return last;
  }

  /// The collision planes' step for the record at [fo] and [dof]
  /// (formats/s2/particles.md "Affectors"). The first plane that it is on
  /// the far side of moves it back along its direction, 1.01 times the way
  /// past plus 0.001. The plane reflects its velocity scaled by the plane's,
  /// its own and the emitter's bounce. A particle more than 0.1 past along
  /// its direction dies, as does one that the plane's life drain ages past
  /// its life.
  static int _collide(
    Float32List f,
    int fo,
    Float64List d,
    int dof,
    Emitter e,
    List<CollisionPlane> planes,
    double h,
  ) {
    final k = e.keys;
    for (final pl in planes) {
      final n = pl.normal.storage;
      final s = n[1] * f[fo + 1] + n[0] * f[fo] + n[2] * f[fo + 2] + pl.d;
      if (s < 0) continue;
      final vx = f[fo + vX], vy = f[fo + vY], vz = f[fo + vZ];
      final s2 = vx * vx + vy * vy + vz * vz;
      final len = s2 - 1e-20 < 0 ? 1.0 : math.sqrt(s2);
      final dx = vx / len, dy = vy / len, dz = vz / len;
      var c = n[1] * dy + n[0] * dx + n[2] * dz;
      if (c - 1e-6 < 0) c = 1e-6;
      var tt = s / c;
      if (tt > 0.1) return _killed;
      tt = tt * 1.01 + 0.001;
      final px = f[fo] - tt * dx, py = f[fo + 1] - tt * dy;
      final pz = f[fo + 2] - tt * dz;
      f
        ..[fo] = px
        ..[fo + 1] = py
        ..[fo + 2] = pz;
      final b = pl.bounce * d[dof + dBounce] * k.globalBounce;
      final r = (vx * n[0] + vy * n[1] + vz * n[2]) * -2;
      f
        ..[fo + vX] = (r * n[0] + vx) * b
        ..[fo + vY] = (r * n[1] + vy) * b
        ..[fo + vZ] = (r * n[2] + vz) * b;
      if (k.lifeUpdate > 0) {
        d[dof + dAge] += d[dof + dLife] * pl.lifeDrain * h;
        if (d[dof + dAge] > d[dof + dLife]) return _killed;
      }
      return _hit;
    }
    return _free;
  }

  static const _free = 0, _hit = 1, _killed = 2;
}
