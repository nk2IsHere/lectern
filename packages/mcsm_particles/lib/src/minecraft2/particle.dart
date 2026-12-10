import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'affector.dart';
import 'emitter.dart';

/// One S2 particle as a bucket holds it: its emitter (whose keys the
/// simulation and fill read), place and velocity (world space, or the
/// emitter's space with Local Space), size, life and age, colour × 0.5,
/// rotation, its `.particle` animation row and its sprite frame run.
class Particle {
  Particle(this.emitter);
  final Emitter emitter;
  final position = Vector3.zero(), velocity = Vector3.zero();
  double sizeX = 0, sizeY = 0, life = 1, age = 0;
  double rotation = 0, rotationSpeed = 0;
  double r = 0.5, g = 0.5, b = 0.5, a = 0.5;
  double animRow = 0.5;

  /// Its bounce (PP Bounce), which a collision's reflected velocity takes.
  double bounce = 1;

  /// The sprite animation's index, or `~frame` for Type Random's fixed
  /// frame.
  int frameIndex = 0;
  double frameRate = 0;

  /// The 3D rotation path's orientation (NORMAL1).
  final quaternion = Quaternion.identity();

  /// The fill's last rotation of this particle and its cosine and sine.
  double fillRotation = double.nan, fillCos = 1, fillSin = 0;

  /// The larger of the two sizes: the drag's and the depth's radius.
  double get radius => math.max(sizeX, sizeY);
}

/// A bucket: the particles of the emitters that share one draw (world-space
/// emitters of one setup, or one emitter of its own), in the order
/// AddParticles appended them and the simulation's swap-removes left them
/// (formats/s2/particles.md "Buckets", "The simulation").
class Bucket {
  Bucket(this.key, {required this.localSpace});

  /// What the exe's bucket key compares (a world-space setup, or the
  /// emitter for a bucket of its own).
  final Object key;
  final bool localSpace;
  final particles = <Particle>[];

  /// The emitters whose particles it holds (each once).
  final emitters = <Emitter>{};

  /// AddParticles: the update's new particles at the end.
  void add(Emitter e) {
    emitters.add(e);
    particles.addAll(e.spawned);
    e.live += e.spawned.length;
  }

  /// The simulation step for a frame of [dt] seconds (the frame step times
  /// Scene Time Scale), clamped to one second, each particle at its
  /// emitter's time scale: velocity first, then position, drag, drag by
  /// speed and rotation; a particle dies at its life.
  void simulate(double dt) {
    final jobDt = math.min(dt, 1.0);
    if (jobDt == 0) return;
    for (var i = 0; i < particles.length;) {
      final q = particles[i];
      final e = q.emitter, k = e.keys;
      final h = jobDt * e.timeScale;
      if (e.killPending) q.age = q.life;
      final lu = k.lifeUpdate;
      q.age += lu > 0 ? lu * h : h;
      if (!(q.life > q.age) && (lu > 0 || e.killPending)) {
        particles[i] = particles.last;
        particles.removeLast();
        e.live--;
        continue;
      }
      final v = q.velocity, p = q.position;
      final planes = e.group?.planes;
      final hit = planes == null ? _free : _collide(q, planes, h);
      if (hit == _killed) {
        particles[i] = particles.last;
        particles.removeLast();
        e.live--;
        continue;
      }
      // A particle that collided this step takes no acceleration, and
      // stops when slower than 0.05.
      final acc = k.acceleration, f = hit == _hit ? 0.0 : h;
      v.setValues(acc.x * f + v.x, acc.y * f + v.y, acc.z * f + v.z);
      if (!localSpace) p.add(e.teleport);
      if (hit == _hit && v.length < 0.05) v.setZero();
      final sw = k.speedWeight;
      p.setValues(
        sw * (h * v.x) + p.x,
        sw * (h * v.y) + p.y,
        sw * (h * v.z) + p.z,
      );
      final maxSize = q.radius;
      final d = ((-1 / maxSize) * k.drag) * h;
      v.setValues(d * v.x + v.x, d * v.y + v.y, d * v.z + v.z);
      final s2 = v.length2;
      final s = s2 < 1e-20 ? 1.0 : math.sqrt(s2);
      final m = ((s * s * 0.615) * (k.dragBySpeed * 0.47)) * maxSize;
      if (m < s && s > 0 && s.isFinite && s.abs() < 1e30) {
        final f = m / s;
        v.setValues(v.x - v.x * f, v.y - v.y * f, v.z - v.z * f);
      } else {
        v.setZero();
      }
      q.rotation = h * q.rotationSpeed + q.rotation;
      i++;
    }
    for (final e in emitters) {
      e.killPending = false;
    }
  }

  /// The collision planes' step for [q] (formats/s2/particles.md
  /// "Affectors"): the first plane it is on the far side of moves it back
  /// along its direction (1.01 times the way past, plus 0.001) and
  /// reflects its velocity scaled by the plane's, its own and the
  /// emitter's bounce; a particle more than 0.1 past along its direction
  /// dies, as does one the plane's life drain ages past its life.
  static int _collide(Particle q, List<CollisionPlane> planes, double h) {
    final p = q.position, v = q.velocity, k = q.emitter.keys;
    for (final pl in planes) {
      final n = pl.normal;
      final s = n.y * p.y + n.x * p.x + n.z * p.z + pl.d;
      if (s < 0) continue;
      final s2 = v.length2;
      final len = s2 - 1e-20 < 0 ? 1.0 : math.sqrt(s2);
      final dx = v.x / len, dy = v.y / len, dz = v.z / len;
      var c = n.y * dy + n.x * dx + n.z * dz;
      if (c - 1e-6 < 0) c = 1e-6;
      var t = s / c;
      if (t > 0.1) return _killed;
      t = t * 1.01 + 0.001;
      p.setValues(p.x - t * dx, p.y - t * dy, p.z - t * dz);
      final b = pl.bounce * q.bounce * k.globalBounce;
      final r = (v.x * n.x + v.y * n.y + v.z * n.z) * -2;
      v.setValues(
        (r * n.x + v.x) * b,
        (r * n.y + v.y) * b,
        (r * n.z + v.z) * b,
      );
      if (k.lifeUpdate > 0) {
        q.age += q.life * pl.lifeDrain * h;
        if (q.age > q.life) return _killed;
      }
      return _hit;
    }
    return _free;
  }

  static const _free = 0, _hit = 1, _killed = 2;

  /// The box every vertex can reach (min xyz, max xyz in the bucket's
  /// space): each particle's place widened by its radius, the emitter's
  /// Render Radius Bias, times Geometry Scale, and by the farthest offset
  /// its `.particle` curves and camera bias move a vertex; null when empty.
  /// The exe's simulation makes a narrower box (formats/s2/particles.md
  /// "Checked against the exe"), but how it culls a bucket by it is not
  /// traced and it draws a bucket this box culls, so this one errs wide.
  List<double>? box() {
    final b = Float64List(6);
    return boxInto(b) ? List.of(b) : null;
  }

  /// [box] into [b] (min xyz, max xyz); false when empty (perf: six boxed
  /// doubles per particle a frame in a list).
  bool boxInto(Float64List b) {
    if (particles.isEmpty) return false;
    // In locals, each step the min or max of the same values in the same
    // order (perf: six list reads and writes per particle).
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    var z1 = double.negativeInfinity;
    for (var i = 0; i < particles.length; i++) {
      final q = particles[i];
      final k = q.emitter.keys;
      final r =
          (2 * q.radius + k.radiusBias) * k.geometryScale +
          q.emitter.offsetReach +
          k.cameraBias.abs();
      final p = q.position.storage;
      final px = p[0], py = p[1], pz = p[2];
      x0 = math.min(x0, px - r);
      x1 = math.max(x1, px + r);
      y0 = math.min(y0, py - r);
      y1 = math.max(y1, py + r);
      z0 = math.min(z0, pz - r);
      z1 = math.max(z1, pz + r);
    }
    b
      ..[0] = x0
      ..[1] = y0
      ..[2] = z0
      ..[3] = x1
      ..[4] = y1
      ..[5] = z1;
    return true;
  }
}
