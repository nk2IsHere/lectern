import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'particles.g.dart';
import 'store.dart';

/// The bucket simulation over each bucket's records for a frame of the
/// bucket's dt seconds (the frame step times Scene Time Scale), clamped to
/// one second. Each particle steps at its emitter's time scale. The
/// velocity steps first, then the position, the drag, the drag by speed
/// and the rotation. A particle dies at its life and the last record takes
/// its place. It reads the emitters' values from their columns
/// ([ParticleStore] writes them before each step) and lists the emitter of
/// each death in its bucket's dead.
final class BucketStep extends ChunkSystem {
  // alloc-cold: once per store
  BucketStep(this.t)
    : super(
        'bucket step',
        Query(t.particles.store, all: [t.particles, t.bucket]),
        writes: [t.particles, t.bucket],
        readsOthers: [t.emitter],
        parallelRows: 2,
      );

  final S2particlesTables t;

  /// The emitter whose values [_load] read last, and those values.
  int _emitter = -1;
  final _v = Float64List(_values);
  int _planesAt = 0, _planes = 0;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final p = t.particles..view(chunk);
    final b = t.bucket..view(chunk);
    for (var r = from; r < to; r++) {
      final n = p.countAt(r);
      if (n == 0) continue;
      final left = _bucket(
        p.fOffsetAt(r),
        p.dOffsetAt(r),
        n,
        b.localAt(r),
        b.dtAt(r),
        b.deadOffsetAt(r),
      );
      if (left != n) {
        p.setCountAt(r, left);
        b.setDeathsAt(r, n - left);
      }
    }
  }

  /// Steps bucket [id] alone.
  void runBucket(int id) {
    final p = t.particles, b = t.bucket;
    final n = p.count(id);
    if (n == 0) return;
    final left = _bucket(
      p.fOffset(id),
      p.dOffset(id),
      n,
      b.local(id),
      b.dt(id),
      b.deadOffset(id),
    );
    if (left != n) {
      p.setCount(id, left);
      b.setDeaths(id, n - left);
    }
  }

  /// Reads the values of emitter [id] into [_v].
  void _load(int id) {
    _emitter = id;
    final e = t.emitter, v = _v;
    for (var k = 0; k < EmitterTable.stepStride; k++) {
      v[k] = e.step(id, k);
    }
    v[_kill] = e.kill(id) + 0.0;
    _planesAt = e.planesOffset(id);
    _planes = e.planesLength(id);
  }

  /// Steps the [n] records at [f0] and [d0] for [dt] seconds. Lists the
  /// emitter of each death from [dead0] of the bucket's dead. Returns the
  /// records left.
  int _bucket(int f0, int d0, int n, int local, double dt, int dead0) {
    final jobDt = math.min(dt, 1.0);
    if (jobDt == 0) return n;
    final f = t.particles.fData, d = t.particles.dData;
    final dead = t.bucket.deadData, planes = t.emitter.planesData;
    final v = _v;
    var deaths = dead0;
    _emitter = -1;
    for (var i = 0; i < n;) {
      final fo = f0 + i * fWords, dof = d0 + i * dWords;
      final id = d[dof + dEmitter].toInt();
      if (id != _emitter) _load(id);
      final h = jobDt * v[eTimeScale];
      final kill = v[_kill] != 0;
      if (kill) d[dof + dAge] = d[dof + dLife];
      final lu = v[eLifeUpdate];
      d[dof + dAge] += lu > 0 ? lu * h : h;
      if (!(d[dof + dLife] > d[dof + dAge]) && (lu > 0 || kill)) {
        n = _removeSwap(f, d, f0, d0, i, n);
        dead[deaths++] = id;
        continue;
      }
      final hit = _planes == 0
          ? _free
          : _collide(f, fo, d, dof, planes, _planesAt, _planes, v, h);
      if (hit == _killed) {
        n = _removeSwap(f, d, f0, d0, i, n);
        dead[deaths++] = id;
        continue;
      }
      // A particle that collided this step takes no acceleration, and
      // stops when slower than 0.05.
      final g = hit == _hit ? 0.0 : h;
      f
        ..[fo + vX] = v[eAccelerationX] * g + f[fo + vX]
        ..[fo + vY] = v[eAccelerationX + 1] * g + f[fo + vY]
        ..[fo + vZ] = v[eAccelerationX + 2] * g + f[fo + vZ];
      if (local == 0) {
        f
          ..[fo] += v[eTeleportX]
          ..[fo + 1] += v[eTeleportX + 1]
          ..[fo + 2] += v[eTeleportX + 2];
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
      final sw = v[eSpeedWeight];
      final px = sw * (h * f[fo + vX]) + f[fo];
      final py = sw * (h * f[fo + vY]) + f[fo + 1];
      final pz = sw * (h * f[fo + vZ]) + f[fo + 2];
      f
        ..[fo] = px
        ..[fo + 1] = py
        ..[fo + 2] = pz;
      final maxSize = math.max(d[dof + dSizeX], d[dof + dSizeY]);
      final dr = ((-1 / maxSize) * v[eDrag]) * h;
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
      final m = ((s * s * 0.615) * (v[eDragBySpeed] * 0.47)) * maxSize;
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
  /// (formats/s2/particles.md "Affectors") over the [count] planes at [at]
  /// of [planes]. The first plane that it is on the far side of moves it
  /// back along its direction, 1.01 times the way past plus 0.001. The
  /// plane reflects its velocity scaled by the plane's, its own and the
  /// emitter's bounce. A particle more than 0.1 past along its direction
  /// dies, as does one that the plane's life drain ages past its life.
  static int _collide(
    Float32List f,
    int fo,
    Float64List d,
    int dof,
    Float64List planes,
    int at,
    int count,
    Float64List v,
    double h,
  ) {
    for (var j = 0; j < count; j++) {
      final o = at + j * EmitterTable.planesStride;
      final nx = planes[o], ny = planes[o + 1], nz = planes[o + 2];
      final s = ny * f[fo + 1] + nx * f[fo] + nz * f[fo + 2] + planes[o + 3];
      if (s < 0) continue;
      final vx = f[fo + vX], vy = f[fo + vY], vz = f[fo + vZ];
      final s2 = vx * vx + vy * vy + vz * vz;
      final len = s2 - 1e-20 < 0 ? 1.0 : math.sqrt(s2);
      final dx = vx / len, dy = vy / len, dz = vz / len;
      var c = ny * dy + nx * dx + nz * dz;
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
      final b = planes[o + 4] * d[dof + dBounce] * v[eBounce];
      final r = (vx * nx + vy * ny + vz * nz) * -2;
      f
        ..[fo + vX] = (r * nx + vx) * b
        ..[fo + vY] = (r * ny + vy) * b
        ..[fo + vZ] = (r * nz + vz) * b;
      if (v[eLifeUpdate] > 0) {
        d[dof + dAge] += d[dof + dLife] * planes[o + 5] * h;
        if (d[dof + dAge] > d[dof + dLife]) return _killed;
      }
      return _hit;
    }
    return _free;
  }

  static const _free = 0, _hit = 1, _killed = 2;

  /// The place of the kill mark in [_v], after the step values.
  static const _kill = EmitterTable.stepStride, _values = _kill + 1;
}
