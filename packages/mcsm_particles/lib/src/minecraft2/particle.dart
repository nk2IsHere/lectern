import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'emitter.dart';
import 'store.dart';

/// One S2 particle's values outside the store. A spawn makes its particle
/// here before its emitter's records take it. A record can be read back
/// into it. Its place and velocity are in the world, or in the emitter's
/// space with Local Space. Its colour is the colour × 0.5.
class ParticleRecord {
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

  /// The entity of its emitter.
  int emitter = -1;

  /// The larger of the two sizes: the drag's and the depth's radius.
  double get radius => math.max(sizeX, sizeY);

  /// Sets every value as a new particle has it.
  void reset() {
    position.setZero();
    velocity.setZero();
    quaternion.setValues(0, 0, 0, 1);
    sizeX = 0;
    sizeY = 0;
    life = 1;
    age = 0;
    rotation = 0;
    rotationSpeed = 0;
    r = 0.5;
    g = 0.5;
    b = 0.5;
    a = 0.5;
    animRow = 0.5;
    bounce = 1;
    frameIndex = 0;
    frameRate = 0;
    fillRotation = double.nan;
    fillCos = 1;
    fillSin = 0;
  }

  /// Writes the values into the records at [fo] of [f] and [dof] of [d].
  void writeTo(Float32List f, int fo, Float64List d, int dof) {
    final p = position.storage, v = velocity.storage, q = quaternion.storage;
    f
      ..[fo] = p[0]
      ..[fo + 1] = p[1]
      ..[fo + 2] = p[2]
      ..[fo + vX] = v[0]
      ..[fo + vY] = v[1]
      ..[fo + vZ] = v[2]
      ..[fo + qX] = q[0]
      ..[fo + qY] = q[1]
      ..[fo + qZ] = q[2]
      ..[fo + qW] = q[3];
    d
      ..[dof + dSizeX] = sizeX
      ..[dof + dSizeY] = sizeY
      ..[dof + dLife] = life
      ..[dof + dAge] = age
      ..[dof + dRotation] = rotation
      ..[dof + dRotationSpeed] = rotationSpeed
      ..[dof + dR] = r
      ..[dof + dG] = g
      ..[dof + dB] = b
      ..[dof + dA] = a
      ..[dof + dAnimRow] = animRow
      ..[dof + dBounce] = bounce
      ..[dof + dFrameRate] = frameRate
      ..[dof + dFillRotation] = fillRotation
      ..[dof + dFillCos] = fillCos
      ..[dof + dFillSin] = fillSin
      ..[dof + dFrameIndex] = frameIndex + 0.0
      ..[dof + dEmitter] = emitter + 0.0;
  }

  /// Reads the values from the records at [fo] of [f] and [dof] of [d].
  void readFrom(Float32List f, int fo, Float64List d, int dof) {
    position.setValues(f[fo], f[fo + 1], f[fo + 2]);
    velocity.setValues(f[fo + vX], f[fo + vY], f[fo + vZ]);
    quaternion.setValues(f[fo + qX], f[fo + qY], f[fo + qZ], f[fo + qW]);
    sizeX = d[dof + dSizeX];
    sizeY = d[dof + dSizeY];
    life = d[dof + dLife];
    age = d[dof + dAge];
    rotation = d[dof + dRotation];
    rotationSpeed = d[dof + dRotationSpeed];
    r = d[dof + dR];
    g = d[dof + dG];
    b = d[dof + dB];
    a = d[dof + dA];
    animRow = d[dof + dAnimRow];
    bounce = d[dof + dBounce];
    frameRate = d[dof + dFrameRate];
    fillRotation = d[dof + dFillRotation];
    fillCos = d[dof + dFillCos];
    fillSin = d[dof + dFillSin];
    frameIndex = d[dof + dFrameIndex].toInt();
    emitter = d[dof + dEmitter].toInt();
  }
}

/// A bucket: the particles of the emitters that share one draw (world-space
/// emitters of one setup, or one emitter of its own), as the records of its
/// entity in [store], in the order AddParticles appended them and the
/// simulation's swap-removes left them (formats/s2/particles.md "Buckets",
/// "The simulation").
class Bucket {
  Bucket(this.store, this.key, {required this.localSpace})
    : id = store.spawnBucket(local: localSpace);

  final ParticleStore store;

  /// The bucket's entity in [store].
  final int id;

  /// What the exe's bucket key compares (a world-space setup, or the
  /// emitter for a bucket of its own).
  final Object key;
  final bool localSpace;

  /// The emitters whose particles it holds (each once).
  final emitters = <Emitter>{};

  /// Its live particles.
  int get count => store.count(id);

  /// AddParticles: the update's new particles at the end.
  void add(Emitter e) {
    emitters.add(e);
    final n = store.count(e.id);
    if (n == 0) return;
    final at = store.count(id);
    store.reserve(id, at + n);
    final f = store.f, d = store.d;
    final fo = store.fAt(id) + at * fWords, dof = store.dAt(id) + at * dWords;
    final so = store.fAt(e.id), sd = store.dAt(e.id);
    copyRecords(f, fo, so, d, dof, sd, n);
    store.setCount(id, at + n);
    e.live += n;
  }

  /// Appends [q] as a particle of [e].
  void append(Emitter e, ParticleRecord q) {
    emitters.add(e);
    final at = store.count(id);
    store.reserve(id, at + 1);
    q
      ..emitter = e.id
      ..writeTo(
        store.f,
        store.fAt(id) + at * fWords,
        store.d,
        store.dAt(id) + at * dWords,
      );
    store.setCount(id, at + 1);
  }

  /// Particle [i] read into [out].
  ParticleRecord at(int i, [ParticleRecord? out]) => (out ?? ParticleRecord())
    ..readFrom(
      store.f,
      store.fAt(id) + i * fWords,
      store.d,
      store.dAt(id) + i * dWords,
    );

  /// Takes [e] out of [emitters] and its particles out of the records. The
  /// other particles keep their order.
  void remove(Emitter e) {
    emitters.remove(e);
    final n = store.count(id);
    final f = store.f, d = store.d;
    final f0 = store.fAt(id), d0 = store.dAt(id);
    final who = e.id + 0.0;
    var kept = 0;
    for (var i = 0; i < n; i++) {
      if (d[d0 + i * dWords + dEmitter] == who) continue;
      if (kept != i) {
        copyRecords(
          f,
          f0 + kept * fWords,
          f0 + i * fWords,
          d,
          d0 + kept * dWords,
          d0 + i * dWords,
          1,
        );
      }
      kept++;
    }
    store.setCount(id, kept);
  }

  /// The simulation step for a frame of [dt] seconds of this bucket alone
  /// ([BucketStep]).
  void simulate(double dt) {
    if (math.min(dt, 1.0) == 0) return;
    store.simulateOne(id, dt);
    for (final e in emitters) {
      e.killPending = false;
    }
  }

  /// Lets the bucket's entity go.
  void dispose() => store.despawn(id);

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

  /// [box] into [b] (min xyz, max xyz); false when empty. It reads the
  /// emitters' look columns ([ParticleStore.writeLooks]).
  bool boxInto(Float64List b) {
    final n = store.count(id);
    if (n == 0) return false;
    final f = store.f, d = store.d, em = store.tables.emitter;
    final f0 = store.fAt(id), d0 = store.dAt(id);
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    var z1 = double.negativeInfinity;
    var last = -1;
    var bias = 0.0, scale = 0.0, reach = 0.0, camera = 0.0;
    for (var i = 0; i < n; i++) {
      final fo = f0 + i * fWords, dof = d0 + i * dWords;
      final e = d[dof + dEmitter].toInt();
      if (e != last) {
        last = e;
        bias = em.look(e, lRadiusBias);
        scale = em.look(e, lGeometryScale);
        reach = em.look(e, lReach);
        camera = em.look(e, lCameraBias).abs();
      }
      final radius = math.max(d[dof + dSizeX], d[dof + dSizeY]);
      final r = (2 * radius + bias) * scale + reach + camera;
      final px = f[fo], py = f[fo + 1], pz = f[fo + 2];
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
