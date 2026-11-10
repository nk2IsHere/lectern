import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'emitter_s2.dart';

/// One S2 particle as a bucket holds it: its emitter (whose keys the
/// simulation and fill read), place and velocity (world space, or the
/// emitter's space with Local Space), size, life and age, colour × 0.5,
/// rotation, its `.particle` animation row and its sprite frame run.
class S2Particle {
  S2Particle(this.emitter);
  final S2Emitter emitter;
  final position = Vector3.zero(), velocity = Vector3.zero();
  double sizeX = 0, sizeY = 0, life = 1, age = 0;
  double rotation = 0, rotationSpeed = 0;
  double r = 0.5, g = 0.5, b = 0.5, a = 0.5;
  double animRow = 0.5;

  /// The sprite animation's index, or `~frame` for Type Random's fixed
  /// frame.
  int frameIndex = 0;
  double frameRate = 0;

  /// The 3D rotation path's orientation (NORMAL1).
  final quaternion = Quaternion.identity();

  /// The larger of the two sizes: the drag's and the depth's radius.
  double get radius => math.max(sizeX, sizeY);
}

/// A bucket: the particles of the emitters that share one draw (world-space
/// emitters of one setup, or one emitter of its own), in the order
/// AddParticles appended them and the simulation's swap-removes left them
/// (formats/s2/particles.md "Buckets", "The simulation").
class S2Bucket {
  S2Bucket(this.key, {required this.localSpace});

  /// What the exe's bucket key compares (a world-space setup, or the
  /// emitter for a bucket of its own).
  final Object key;
  final bool localSpace;
  final particles = <S2Particle>[];

  /// The emitters whose particles it holds (each once).
  final emitters = <S2Emitter>{};

  /// AddParticles: the update's new particles at the end.
  void add(S2Emitter e) {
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
      final acc = k.acceleration;
      v.setValues(acc.x * h + v.x, acc.y * h + v.y, acc.z * h + v.z);
      if (!localSpace) p.add(e.teleport);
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

  /// The box every vertex can reach (min xyz, max xyz in the bucket's
  /// space): each particle's place widened by its radius, the emitter's
  /// Render Radius Bias, times Geometry Scale, and by the farthest offset
  /// its `.particle` curves and camera bias move a vertex; null when empty.
  /// The exe's box takes a factor of the emitter the port has not traced
  /// [INF], so this one is wider rather than narrower.
  List<double>? box() {
    if (particles.isEmpty) return null;
    final b = [
      double.infinity,
      double.infinity,
      double.infinity,
      double.negativeInfinity,
      double.negativeInfinity,
      double.negativeInfinity,
    ];
    for (final q in particles) {
      final k = q.emitter.keys;
      final r =
          (2 * q.radius + k.radiusBias) * k.geometryScale +
          q.emitter.offsetReach +
          k.cameraBias.abs();
      for (var c = 0; c < 3; c++) {
        b[c] = math.min(b[c], q.position[c] - r);
        b[c + 3] = math.max(b[c + 3], q.position[c] + r);
      }
    }
    return b;
  }
}
