import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../assets.dart';
import '../merge_sort.dart';
import 'params.dart';
import 'rng.dart';

part 'particle_store.dart';

/// One live particle of a bucket (`ParticleBucketImpl` vertex state).
class Particle {
  Particle({
    required this.position,
    required this.velocity,
    required this.color,
    required this.size,
    required this.life,
    required this.age,
    required this.rotation,
    required this.rotationSpeed,
    required this.animation,
    required this.frameStart,
    required this.frameCount,
    required this.frameRate,
  }) : maxSize = math.max(size.x, size.y);

  /// World space (the emitter's local space with Local Space).
  final Vector3 position, velocity;

  /// The spawn colour × intensity / alpha (the exe stores it × 0.5 and the
  /// shader doubles it back).
  final Vector4 color;

  /// Half extents: (ScaleX, ScaleY) · scale · the sprite's size.
  final Vector2 size;
  final double maxSize, life;
  double age, rotation;
  final double rotationSpeed;

  /// Spawned by this frame's update (cleared by the next one). It is
  /// simulated in this frame too, after its pre-advance by its share of the
  /// frame ([ParticleEmitter.simulate]).
  bool fresh = true;

  /// Frames before it is first drawn: 2 for an instant burst's particle
  /// (drawn from the second frame after its spawn), 0 for a rate's
  /// ([ParticleEmitter.update]).
  int hold = 0;

  /// The `.particle` animation row, and the sprite frame run and rate.
  final int animation, frameStart, frameCount;
  final double frameRate;
}

/// The camera a fill faces the quads to (the Telltale frame): position and
/// unit forward/right/up of the view.
class ParticleCamera {
  ParticleCamera({
    required this.position,
    required this.forward,
    required this.right,
    required this.up,
  });
  final Vector3 position, forward, right, up;
}

/// A fill's quads in draw order: six vertices each (two triangles over the
/// corners (−,−) (+,−) (+,+), (−,−) (+,+) (−,+) in (cx, cy)), Telltale-frame
/// positions, atlas UVs and the vertex colour (× 2 and the colour curve
/// applied, before the texture).
class ParticleQuads {
  int count = 0;
  Float32List positions = _noFloats, uvs = _noFloats, colors = _noFloats;

  /// Per quad: age, life and atlas frame (diagnostics and tests).
  List<double> get ages => Float64List.sublistView(_ages, 0, count);
  List<double> get lives => Float64List.sublistView(_lives, 0, count);
  List<int> get frames => Int32List.sublistView(_frames, 0, count);
  Float64List _ages = _noDoubles, _lives = _noDoubles;
  Int32List _frames = _noInts;

  static final _noFloats = Float32List(0);
  static final _noDoubles = Float64List(0);
  static final _noInts = Int32List(0);

  void _reserve(int quads) {
    if (positions.length < quads * 18) _grow(quads);
  }

  // alloc-cold: a fill of more quads than any before
  void _grow(int quads) {
    final n = math.max(quads, positions.length ~/ 18 * 2);
    positions = Float32List(n * 18);
    uvs = Float32List(n * 12);
    colors = Float32List(n * 24);
    _ages = Float64List(n);
    _lives = Float64List(n);
    _frames = Int32List(n);
  }
}

/// A particle emitter and its bucket: the spawn, the bucket simulation and
/// the vertex fill (see formats/telltale/visual/particles.md, "Emitter" and
/// "Drawing").
///
/// Ruling: one bucket per emitter. The exe shares a bucket between emitters
/// with the same render key, which only changes the draw order between
/// their particles (sorting is per bucket).
class ParticleEmitter {
  ParticleEmitter(this.params, this.curves, this.sprite, {int seed = 0})
    : _rng = ParticleRng(seed);

  /// This frame's values (the caller may replace them every frame).
  EmitterParams params;
  final ParticleCurves? curves;
  final SpriteDef? sprite;
  final ParticleRng _rng;

  final _store = _ParticleStore();

  /// The live particles.
  int get particleCount => _store.length;

  // alloc-cold: tests and diagnostics
  /// A copy of each live particle.
  List<Particle> get particles => [
    for (var i = 0; i < _store.length; i++) _store.at(i),
  ];

  /// Particles spawned so far.
  int spawned = 0;

  /// Features the emitter uses that the port doesn't model yet (each once).
  final unsupported = <String>{};

  double _acc = 0, _burstElapsed = 0, _burstFrac = 0;
  int _counter = 0;
  bool _setUp = false, _wasEnabled = false, _preRolled = false;
  bool _kill = false;
  final _prev = Vector3.zero();
  final _agentVelocity = Vector3.zero();
  final _teleport = Vector3.zero();
  final Matrix4 _world = Matrix4.identity();
  final _at = Vector3.zero(), _moved = Vector3.zero();

  /// The emitter world this update saw (a Local Space bucket's transform).
  Matrix4 get world => _world;

  /// The blend mode drawn with: Alpha Mode, or the sprite's when −1.
  int get blendMode =>
      params.alphaMode == -1 ? (sprite?.blendMode ?? 0) : params.alphaMode;

  /// The emitter update for [dt] seconds with the agent's [world]
  /// (Telltale frame). [enabled] defaults to `Emitter - Enabled`.
  void update(double dt, Matrix4 world, {bool? enabled}) {
    final p = params;
    final on = enabled ?? p.enabled;
    final dtS = dt * p.timeScale;
    // Last frame's new particles lose their mark. A particle a spawn rate
    // made (a stream, an automatic rate, a pre-roll) draws in the frame of
    // the update that spawned it, one simulation step older than
    // AddParticles pre-advanced it ([simulate]). A particle of an instant
    // burst (Spawn Burst Duration 0) first shows two frames after its spawn,
    // for an untraced reason (see formats/telltale/visual/particles.md,
    // "Spawn frame: when a new particle is first drawn").
    final st = _store, hold = st.hold;
    for (var i = 0; i < st.length; i++) {
      st.fresh[i] = 0;
      if (hold[i] > 0) hold[i]--;
    }
    _world.setFrom(world);
    final m = world.storage;
    final pos = _at..setValues(m[12], m[13], m[14]);
    // The agent's velocity, and a jump past Teleport Threshold carries the
    // live particles along. In scratch vectors, each step the operator it
    // stands for (`(pos - prev) / dt` scales by 1 / dt).
    if (_setUp && dt > 0) {
      _agentVelocity
        ..setFrom(pos)
        ..sub(_prev)
        ..scale(1.0 / dt);
      if (p.teleportThreshold >= 0 &&
          _agentVelocity.length > p.teleportThreshold) {
        _teleport.add(
          _moved
            ..setFrom(pos)
            ..sub(_prev),
        );
        _agentVelocity.setZero();
      }
    }
    _setUp = true;
    _prev.setFrom(pos);
    _kill = !on && p.killOnDisable;
    if (!on) {
      _wasEnabled = false;
      return;
    }
    if (!_wasEnabled) {
      // Enable: the burst and counter restart, plus a random phase.
      _wasEnabled = true;
      _burstElapsed = 0;
      _burstFrac = 0;
      _counter = 0;
      if (p.randomizeInitial) _acc += _rng.next() * 0.99;
    }
    final rate = p.spawnRate;
    final pool = p.pool;
    if (rate <= 0 && !(p.burst >= 0 && p.burst < 1e-6 && pool > 0)) return;
    var t = dtS;
    if (p.preRoll && !_preRolled) t += p.life.$2;
    _preRolled = true;
    if (p.burst < 0) {
      _acc += rate * t;
    } else if (p.burst < 1e-6) {
      // An instant burst fills the pool once per enable.
      if (_burstElapsed == 0) _acc = pool.toDouble();
      _burstElapsed = 1;
      _burstFrac = 1;
    } else if (_burstElapsed < p.burst) {
      // INFERRED: an explicit rate is spread over the burst.
      _acc += (p.automatic ? rate : rate / p.burst) * t;
      _burstElapsed += t;
      _burstFrac = math.min(_burstElapsed / p.burst, 1);
    }
    if (p.automatic && _acc > p.maxParticles) {
      _acc = p.maxParticles.toDouble();
    }
    final n = _acc.truncate();
    final accBefore = _acc;
    for (var i = 0; i < n; i++) {
      _acc -= 1;
      // No live-count cap: the spawn loop never compares the bucket with
      // Max; AddParticles grows it.
      _spawn(t - (i + 1) * t / accBefore, world);
    }
  }

  void _spawn(double age0, Matrix4 world) {
    final p = params;
    final life = _rng.lerp(p.life);
    final scale = _rng.lerp(p.scale) * p.effectScale;
    if (life <= age0 || scale <= 0) return;
    final local = _spawnPosition();
    var d = _spawnDirection();
    if (p.dirFromPosition != 0 && local.length2 > 0) {
      d = d + (local.normalized() - d) * p.dirFromPosition;
    }
    final speed = _rng.lerp(p.speed) * p.effectScale;
    final Vector3 position, velocity;
    if (p.localSpace) {
      position = local;
      velocity = d * speed;
    } else {
      final r = world.getRotation();
      velocity =
          (r.transformed(d) + _agentVelocity * p.inheritVelocity) * speed;
      position = world.transformed3(local);
    }
    final color = _spawnColor();
    // The `.particle` and sprite animations: the emitter's set (empty: all).
    final curveRows = curves?.animations ?? const <CurveAnimation>[];
    final animation = _pick(p.propertyAnimations, [
      for (final a in curveRows) a.name,
    ]);
    final runs = sprite?.animations ?? const <SpriteAnimation>[];
    final run = runs.isEmpty
        ? const SpriteAnimation('', 0, 1)
        : runs[_pick(p.spriteAnimations, [for (final a in runs) a.name])];
    // INFERRED: PP Rotation / Rotation Speed in degrees, the random
    // direction flips the speed.
    var rotation = _rng.lerp(p.rotation) * p.rotationScalar.x * math.pi / 180;
    var rotationSpeed =
        _rng.lerp(p.rotationSpeed) *
        p.rotationSpeedScalar.x *
        math.pi /
        180 /
        life;
    if (p.rotationRandomDir && _rng.next() < 0.5) {
      rotationSpeed = -rotationSpeed;
    }
    final frameRate = p.animationCycles > 0
        ? (run.count - (p.animationSmooth ? 1 : 0)) * p.animationCycles / life
        : p.animationRate;
    final ss = sprite?.size ?? (1.0, 1.0);
    final size = Vector2(p.scaleX * scale * ss.$1, p.scaleY * scale * ss.$2);
    // AddParticles: pre-advance by the particle's share of the frame; the
    // vel·age0 term ignores Speed Weight.
    final g = p.acceleration;
    position.add(velocity * age0 + g * (0.5 * age0 * age0 * p.speedWeight));
    velocity.add(g * age0);
    rotation += rotationSpeed * age0;
    _store.add(
      Particle(
        position: position,
        velocity: velocity,
        color: color,
        size: size,
        life: life,
        age: age0,
        rotation: rotation,
        rotationSpeed: rotationSpeed,
        animation: animation,
        frameStart: run.start,
        frameCount: run.count,
        frameRate: frameRate,
      )..hold = p.burst >= 0 && p.burst < 1e-6 ? 2 : 0,
    );
    spawned++;
  }

  int _pick(List<String> wanted, List<String> names) {
    if (names.isEmpty) return 0;
    final table = [
      for (final w in wanted)
        if (names.indexOf(w) case final i when i >= 0) i,
    ];
    if (table.isEmpty) return _rng.below(names.length);
    return table[_rng.below(table.length)];
  }

  /// The spawn volume (local space; see the formats' "Spawn shapes"):
  /// `centre + size ∘ p`, where a box scales its unit point by half the size
  /// and a sphere or cylinder by the whole size.
  Vector3 _spawnPosition() {
    final p = params;
    final Vector3 size, centre;
    if (p.extentMin.length2 == 0 && p.extentMax.length2 == 0) {
      size = p.volumeSize.clone();
      centre = p.volumeOffset.clone();
    } else {
      size = p.extentMax - p.extentMin;
      centre = p.extentMin + size * 0.5;
    }
    size.scale(p.effectScale);
    centre.scale(p.effectScale);
    final maxP = p.maxParticles;
    final ti = maxP > 1 ? _counter / (maxP - 1) : 0.0;
    _counter++;
    // One axis' sweep: t·Sweep·(1 − Rand) + rand·Sweep·Rand.
    double sweep(int k, double scale) {
      final sw = p.sweep[k] * scale, rk = p.randomization[k];
      return ti * sw * (1 - rk) + _rng.next() * sw * rk;
    }

    double frac(double x) => x - x.floorToDouble();
    final u = Vector3.zero();
    switch (p.shape) {
      case SpawnShape.box:
        size.scale(0.5);
        for (var k = 0; k < 3; k++) {
          u[k] = 2 * frac(sweep(k, 1)) - 1;
        }
        if (p.thickness < 1) {
          // A random axis and face [INF].
          final k = _rng.below(3);
          final s = _rng.next() < 0.5 ? -1.0 : 1.0;
          u[k] = s * (1 - p.thickness) + p.thickness * u[k];
        }
      case SpawnShape.cylinder:
        // An angle around local Z, a height in [−1, 1] and a
        // radius 1 − Thickness + Thickness·frac(…) (not area-uniform).
        final angle = sweep(0, 2 * math.pi);
        final z = sweep(2, 2) - 1;
        final r = 1 - p.thickness + p.thickness * frac(sweep(1, 1));
        u.setValues(r * libm.sin(angle), r * libm.cos(angle), z);
      case SpawnShape.sphere:
        // The same angle, a polar angle acos(…) from the height
        // sweep, the direction rescaled to the radius.
        final angle = sweep(0, 2 * math.pi);
        final polar = libm.acos((sweep(2, 2) - 1).clamp(-1.0, 1.0));
        final d = Vector3(
          libm.sin(angle) * libm.sin(polar),
          libm.cos(angle) * libm.sin(polar),
          libm.cos(polar),
        );
        final r = 1 - p.thickness + p.thickness * frac(sweep(1, 1));
        final len2 = d.length2;
        u.setFrom(d * (r / (len2 - 1e-20 >= 0 ? math.sqrt(len2) : 1)));
    }
    return centre + Vector3(size.x * u.x, size.y * u.y, size.z * u.z);
  }

  /// The spawn cone around local +Z.
  Vector3 _spawnDirection() {
    final (ax, ay) = params.spawnAngle;
    final a = math.max(ax, ay) * math.pi / 180;
    if (a <= 0) return Vector3(0, 0, 1);
    // The ellipse factors are the angles' ratios; their setter is not
    // traced [INF].
    final sx = ax * math.pi / 180 / a, sy = ay * math.pi / 180 / a;
    final c = libm.cos(a / 2);
    final z = c + _rng.next() * (1 - c);
    final phi = 2 * math.pi * _rng.next();
    final r = math.sqrt(math.max(0.0, 1 - z * z));
    return Vector3(r * libm.cos(phi) * sx, r * libm.sin(phi) * sy, z)
      ..normalize();
  }

  /// The spawn colour × intensity and alpha.
  Vector4 _spawnColor() {
    final p = params;
    final cs = p.colors;
    Vector4 c;
    if (cs.isEmpty) {
      c = Vector4(1, 1, 1, 1);
    } else {
      final n = cs.length;
      switch (p.colorType) {
        case ColorType.constant:
          c = cs[0].clone();
        case ColorType.randomLerp:
          final x = _rng.next() * (n - 1 - 1e-6);
          final i = x.floor().clamp(0, n - 1);
          final j = math.min(i + 1, n - 1);
          c = cs[i] + (cs[j] - cs[i]) * (x - i);
        case ColorType.randomDiscrete:
          c = cs[(_rng.next() * (n - 1)).round().clamp(0, n - 1)].clone();
        case ColorType.burstLifeLerp:
          final x = _burstFrac * (n - 1);
          final i = x.floor().clamp(0, n - 1);
          final j = math.min(i + 1, n - 1);
          c = cs[i] + (cs[j] - cs[i]) * (x - i);
      }
    }
    final k = _rng.lerp(p.intensity);
    c
      ..x *= k
      ..y *= k
      ..z *= k
      ..w *= _rng.lerp(p.alpha);
    return c;
  }

  /// The bucket simulation for [dt] seconds.
  void simulate(double dt) {
    final p = params;
    final s = dt * p.timeScale;
    final dragK = p.drag;
    // Through scratch vectors, each step the operator it stands for (`v * k`
    // is a float32 vector of v·k, then added): the same values without three
    // vectors per particle per frame. The acceleration step is the
    // same vector for every particle.
    final step = _step.storage, acc = _accStep..setFrom(p.acceleration);
    acc.scale(s);
    final a = acc.storage, tp = _teleport.storage;
    final st = _store;
    final age = st.age, life = st.life;
    final pos = st.position, vel = st.velocity;
    // Every live particle, this frame's new ones too: the bucket simulation
    // runs after the emitter update and before the fill, so a particle is
    // drawn one step older than AddParticles left it
    // [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1].
    for (var i = 0; i < st.length;) {
      age[i] += s * p.lifeUpdate;
      if (_kill) age[i] = life[i];
      if (age[i] >= life[i]) {
        st.removeSwap(i);
        continue;
      }
      final o = i * 3;
      if (!p.localSpace) {
        pos[o] = pos[o] + tp[0];
        pos[o + 1] = pos[o + 1] + tp[1];
        pos[o + 2] = pos[o + 2] + tp[2];
      }
      // Vector3's setFrom, scale and add: each product rounds to a float32
      // in the scratch before the sum.
      final k = s * p.speedWeight;
      step[0] = vel[o] * k;
      step[1] = vel[o + 1] * k;
      step[2] = vel[o + 2] * k;
      pos[o] = pos[o] + step[0];
      pos[o + 1] = pos[o + 1] + step[1];
      pos[o + 2] = pos[o + 2] + step[2];
      vel[o] = vel[o] + a[0];
      vel[o + 1] = vel[o + 1] + a[1];
      vel[o + 2] = vel[o + 2] + a[2];
      final maxSize = st.maxSize[i];
      if (dragK != 0 && maxSize > 0) {
        final d = -(dragK / maxSize) * s;
        step[0] = vel[o] * d;
        step[1] = vel[o + 1] * d;
        step[2] = vel[o + 2] * d;
        vel[o] = vel[o] + step[0];
        vel[o + 1] = vel[o + 1] + step[1];
        vel[o + 2] = vel[o + 2] + step[2];
      }
      st.rotation[i] += st.rotationSpeed[i] * s;
      i++;
    }
    _teleport.setZero();
  }

  final _step = Vector3.zero(), _accStep = Vector3.zero();

  final _sample = Float32List(12);
  late final _sampleBits = Int32List.view(_sample.buffer);
  Int32List _samplesBits = Int32List(0);

  /// The sample of no curves: no offset, the identity 2x2, white.
  static final _noCurves = Float32List.fromList(const [
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
  ]);

  // [fill]'s scratch, reused from call to call (perf: it made several
  // vectors per particle and per vertex). Every in-place step is the
  // operator it stands for (vector_math's `a + b` is clone()..add(b),
  // `a * s` clone()..scale(s)), so the values are the same float32s.
  // Per kept particle: its position (3 floats, as the Vector3 that made it
  // stored them), its depth, sort key and index.
  Float32List _wp = Float32List(0);
  Float64List _keys = Float64List(0), _depths = Float64List(0);
  Int32List _order = Int32List(0);
  final _pos = Vector3.zero();
  final _idx = <int>[];

  // alloc-cold: a fill of more particles than any before
  void _growKept(int n) {
    _wp = Float32List(n * 3)..setAll(0, _wp);
    _keys = Float64List(n)..setAll(0, _keys);
    _depths = Float64List(n)..setAll(0, _depths);
    _order = Int32List(n)..setAll(0, _order);
  }

  /// num.clamp(0.0, 1.0): NaN and above 1 give 1, below 0 or -0.0 give 0.
  static double _unit(double x) =>
      x < 0 || (x == 0 && x.isNegative) ? 0.0 : (x > 1 || x.isNaN ? 1.0 : x);

  // Each kept particle's curve sample (12 floats, as [_sample]), taken once
  // for its position and used again for its quad (perf).
  Float32List _samples = Float32List(0);
  final _t = Vector3.zero(), _w = Vector3.zero(), _vel = Vector3.zero();
  final _dir = Vector3.zero(), _toCam = Vector3.zero();
  final _side = Vector3.zero(), _axisY = Vector3.zero();

  /// The instance colour as the fill stores it: × 0.5 into a UBYTE4N
  /// (truncated), doubled back by the vertex shader
  /// [ORACLE ep104 cs_jesseKillsWitherStorm_1].
  /// The clamp keeps num.clamp's order: NaN and above 1 give 1, below 0 or
  /// -0.0 give 0.
  static double _byte(double v) {
    final h = v * 0.5;
    final c = h < 0 ? 0.0 : (h > 1 || h.isNaN ? 1.0 : h);
    return (c * 255).truncate() / 255 * 2;
  }

  /// A world box (Telltale frame: min x, y, z, max x, y, z) that holds every
  /// vertex [fill] can make now, or null when there is no particle. Cheap
  /// (no curve sampling): the particles' positions, widened by the curves'
  /// offset ranges, the world transform for a local-space emitter, then the
  /// largest quad's reach (sizes, the curves' 2x2 ranges, pivots and the
  /// streak's stretch), with a margin. A camera whose view misses it gets
  /// no pixel from the fill (perf: [fill] can be skipped).
  Float64List? bounds() {
    final st = _store;
    if (st.length == 0) return null;
    final p = params;
    final rows = curves?.animations ?? const <CurveAnimation>[];
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = double.negativeInfinity,
        y1 = double.negativeInfinity,
        z1 = double.negativeInfinity;
    var size = 0.0, speed = 0.0;
    final v = _boundsCorner;
    for (var i = 0; i < st.length; i++) {
      if (st.hold[i] > 0) continue;
      final x = st.position[i * 3],
          y = st.position[i * 3 + 1],
          z = st.position[i * 3 + 2];
      if (x < x0) x0 = x;
      if (y < y0) y0 = y;
      if (z < z0) z0 = z;
      if (x > x1) x1 = x;
      if (y > y1) y1 = y;
      if (z > z1) z1 = z;
      final sz = math.max(st.size[i * 2].abs(), st.size[i * 2 + 1].abs());
      if (sz > size) size = sz;
      final l =
          (v..setValues(
                st.velocity[i * 3],
                st.velocity[i * 3 + 1],
                st.velocity[i * 3 + 2],
              ))
              .length;
      if (l > speed) speed = l;
    }
    // The curves' position offsets (channels 0-2) and 2x2 (channels 4-7).
    var o = rows.isEmpty ? 1.0 : 0.0;
    if (rows.isNotEmpty) {
      var ox0 = double.infinity, oy0 = double.infinity, oz0 = double.infinity;
      var ox1 = double.negativeInfinity,
          oy1 = double.negativeInfinity,
          oz1 = double.negativeInfinity;
      for (final c in rows) {
        final r = c.range;
        ox0 = math.min(ox0, r[0]);
        oy0 = math.min(oy0, r[1]);
        oz0 = math.min(oz0, r[2]);
        ox1 = math.max(ox1, r[12]);
        oy1 = math.max(oy1, r[13]);
        oz1 = math.max(oz1, r[14]);
        for (var i = 4; i < 8; i++) {
          o = math.max(o, math.max(r[i].abs(), r[12 + i].abs()));
        }
      }
      x0 += ox0;
      y0 += oy0;
      z0 += oz0;
      x1 += ox1;
      y1 += oy1;
      z1 += oz1;
    }
    if (p.localSpace) {
      var wx0 = double.infinity, wy0 = double.infinity, wz0 = double.infinity;
      var wx1 = double.negativeInfinity,
          wy1 = double.negativeInfinity,
          wz1 = double.negativeInfinity;
      final c = _boundsCorner;
      for (var i = 0; i < 8; i++) {
        c.setValues(
          i & 1 == 0 ? x0 : x1,
          i & 2 == 0 ? y0 : y1,
          i & 4 == 0 ? z0 : z1,
        );
        _world.transform3(c);
        wx0 = math.min(wx0, c.x);
        wy0 = math.min(wy0, c.y);
        wz0 = math.min(wz0, c.z);
        wx1 = math.max(wx1, c.x);
        wy1 = math.max(wy1, c.y);
        wz1 = math.max(wz1, c.z);
      }
      x0 = wx0;
      y0 = wy0;
      z0 = wz0;
      x1 = wx1;
      y1 = wy1;
      z1 = wz1;
    }
    // A corner's offset from its particle: |aa|, |bb| <= 2·size; |xx|, |yy|
    // <= (|aa| + |bb|)·o, then × (1 + |pivot|); xx × the streak's stretch.
    final pivot = 1 + math.max(p.pivotX.abs(), p.pivotY.abs());
    // A local-space emitter's velocities go through the world's 3x3 (its
    // Frobenius norm bounds how much it lengthens them).
    if (p.localSpace) {
      final m = _world.storage;
      var f = 0.0;
      for (final i in const [0, 1, 2, 4, 5, 6, 8, 9, 10]) {
        f += m[i] * m[i];
      }
      speed *= math.sqrt(f);
    }
    final stretch = 1 + speed * p.scaleBySpeed.abs();
    var reach = 4 * size * o * pivot * (stretch + 1);
    final extent = math.max(
      math.max((x1 - x0).abs(), (y1 - y0).abs()),
      (z1 - z0).abs(),
    );
    // Float rounding (float32 positions and vertices): a margin.
    reach += 1e-3 + 1e-4 * (extent + reach);
    if (!reach.isFinite || !extent.isFinite) return null;
    return Float64List.fromList([
      x0 - reach,
      y0 - reach,
      z0 - reach,
      x1 + reach,
      y1 + reach,
      z1 + reach,
    ]);
  }

  static final _boundsCorner = Vector3.zero();

  /// The vertex fill for [camera]: sorted, faded and expanded quads.
  ParticleQuads fill(ParticleCamera camera, [ParticleQuads? into]) {
    final out = into ?? ParticleQuads();
    final p = params;
    if (p.geometry == ParticleGeometry.quad) {
      unsupported.add('quad geometry (rotation 3D; drawn as sprites)');
    }
    if (p.cameraAngleAlpha != 0) unsupported.add('camera angle alpha');
    if (p.animationSmooth) unsupported.add('smooth sprite animation');
    final streak = p.geometry == ParticleGeometry.streak || p.faceDirection;
    // Sprites (with or without Face Direction: PARTICLE_FACING alone) pivot
    // the corner; streaks and quads the expanded offset (see the fill below).
    final pivotOnCorner = p.geometry == ParticleGeometry.sprite;
    final curveRows = curves?.animations ?? const <CurveAnimation>[];
    final st = _store, sp = st.position;
    if (_order.length < st.length) {
      _growKept(math.max(st.length, _order.length * 2));
    }
    final wp = _wp, keys = _keys, depths = _depths, order = _order;
    final lastRow = curveRows.length - 1;
    var kept = 0;
    for (var i = 0; i < st.length; i++) {
      if (st.hold[i] > 0) continue;
      final pos = _pos..setValues(sp[i * 3], sp[i * 3 + 1], sp[i * 3 + 2]);
      if (curveRows.isNotEmpty) {
        final row = st.animation[i];
        curveRows[row < 0 ? 0 : (row > lastRow ? lastRow : row)].sample(
          st.age[i] / st.life[i],
          _sample,
        );
        pos.add(_t..setValues(_sample[0], _sample[1], _sample[2]));
        final at = kept * 12;
        if (_samples.length < at + 12) {
          _samples = Float32List(math.max(at + 12, _samples.length * 2))
            ..setAll(0, _samples);
          _samplesBits = Int32List.view(_samples.buffer);
        }
        final from = _sampleBits, to = _samplesBits;
        for (var c = 0; c < 12; c++) {
          to[at + c] = from[c];
        }
      }
      if (p.localSpace) _world.transform3(pos);
      final d =
          (_t
                ..setFrom(pos)
                ..sub(camera.position))
              .dot(camera.forward);
      // Culled at or inside the near end and at or past the far end.
      if (d <= p.fadeNearEnd || d >= p.fadeFarEnd) continue;
      wp
        ..[kept * 3] = pos.x
        ..[kept * 3 + 1] = pos.y
        ..[kept * 3 + 2] = pos.z;
      order[kept] = i;
      depths[kept] = d;
      keys[kept] = switch (p.sort) {
        ParticleSort.byDistance => d,
        ParticleSort.youngestFirst => -st.age[i],
        ParticleSort.oldestFirst => st.age[i],
        ParticleSort.none => 0,
      };
      kept++;
    }
    // Sorted descending; stable so None keeps bucket order.
    final idx = _idx..clear();
    for (var k = 0; k < kept; k++) {
      idx.add(k);
    }
    if (p.sort != ParticleSort.none) {
      mergeSort(idx, compare: (a, b) => keys[b].compareTo(keys[a]));
    }
    out
      .._reserve(idx.length)
      ..count = idx.length;
    final nx = sprite?.columns ?? 1, ny = sprite?.rows ?? 1;
    // The ints as the arithmetic below converts them, once.
    final nxD = nx.toDouble(), nyD = ny.toDouble();
    final rotWorld = _world.getRotation();
    final positions = out.positions, uvs = out.uvs, colors = out.colors;
    for (var k = 0; k < idx.length; k++) {
      final j = idx[k];
      final q = order[j];
      final pos = _pos..setValues(wp[j * 3], wp[j * 3 + 1], wp[j * 3 + 2]);
      final d = depths[j];
      // The sample the first loop took (the same particle, age and life),
      // else the identity's.
      final sv = curveRows.isNotEmpty ? _samples : _noCurves;
      final so = curveRows.isNotEmpty ? j * 12 : 0;
      final o0 = sv[so + 4], o1 = sv[so + 5], o2 = sv[so + 6], o3 = sv[so + 7];
      // Colour: stored × 0.5, clamped as a byte, doubled in the shader, ×
      // the colour curve; alpha × tint, global alpha and the fades.
      final fadeNear = p.fadeNearStart == p.fadeNearEnd
          ? 1.0
          : _unit((d - p.fadeNearEnd) / (p.fadeNearStart - p.fadeNearEnd));
      final fadeFar = p.fadeFarEnd == p.fadeFarStart
          ? 1.0
          : _unit((p.fadeFarStart - d) / (p.fadeFarEnd - p.fadeFarStart));
      final cl = st.color;
      final r = _byte(cl[q * 4] * p.tint.x) * sv[so + 8];
      final g = _byte(cl[q * 4 + 1] * p.tint.y) * sv[so + 9];
      final b = _byte(cl[q * 4 + 2] * p.tint.z) * sv[so + 10];
      final a =
          _byte(cl[q * 4 + 3] * p.tint.w * p.globalAlpha * fadeNear * fadeFar) *
          sv[so + 11];
      // Frame: x = fmod(rate·age, count) below count − 0.01.
      final age = st.age[q], frameCount = st.frameCount[q];
      final fc = frameCount.toDouble();
      var x = frameCount <= 0 ? 0.0 : (st.frameRate[q] * age) % fc;
      if (x > fc - 0.01) x = fc - 0.01;
      final f = st.frameStart[q] + x.floor();
      final col = f % nx, row = (f ~/ nx) % math.max(ny, 1);
      final colD = col.toDouble(), rowD = row.toDouble();
      // Axes: angle = geometry rotation (+ the particle's for sprites).
      final angle = p.geometryRotation + (streak ? 0 : st.rotation[q]);
      final c = libm.cos(angle), s = libm.sin(angle);
      final sx = st.size[q * 2], sy = st.size[q * 2 + 1];
      final double v11, v12, v13, v14;
      if (streak) {
        v11 = c * sx;
        v12 = s * sy;
        v13 = s * sx;
        v14 = -c * sy;
      } else {
        v11 = c * sx;
        v12 = -s * sy;
        v13 = s * sx;
        v14 = c * sy;
      }
      Vector3 axisX, axisY;
      var stretch = 1.0;
      if (streak) {
        final vel = _vel
          ..setValues(
            st.velocity[q * 3],
            st.velocity[q * 3 + 1],
            st.velocity[q * 3 + 2],
          );
        if (p.localSpace) rotWorld.transform(vel);
        final dir = vel.length2 > 0
            ? (_dir
                ..setFrom(vel)
                ..normalize())
            : (_dir..setFrom(camera.up));
        final toCam = _toCam
          ..setFrom(camera.position)
          ..sub(pos)
          ..normalize();
        final side = dir.crossInto(toCam, _side);
        axisX = dir;
        axisY = side.length2 > 0
            ? (_axisY
                ..setFrom(side)
                ..normalize())
            : (_axisY..setFrom(camera.right));
        stretch = 1 + vel.length * p.scaleBySpeed;
      } else {
        axisX = camera.right;
        axisY = camera.up;
      }
      for (var v = 0; v < 6; v++) {
        var cx = _cornerX[v], cy = _cornerY[v];
        // The pivot (c31.zw): a sprite's shader moves the corner itself
        // (c + |c|·pivot, i.e. the quad shifted by pivot half-sizes in its
        // own rotated frame: vs 3455/3488/3586/3602 `mad r2, |r2.xxyy|,
        // c31.zzww, r2.xxyy` on v4), the streak's and the quad's (FACING_3D,
        // ROTATION_3D: vs 3504/3618/3682/3762) the offset after the axes and
        // the orientation sample ((X, Y) += |X, Y|·pivot). Ep106's fireflies
        // (Pivot X 5, Rotation Speed 800) drew as triangles with the second
        // rule.
        if (pivotOnCorner) {
          cx += cx.abs() * p.pivotX;
          cy += cy.abs() * p.pivotY;
        }
        final aa = cx * v11 + cy * v13;
        final bb = cx * v12 + cy * v14;
        var xx = aa * o0 + bb * o2;
        var yy = aa * o1 + bb * o3;
        if (!pivotOnCorner) {
          xx += xx.abs() * p.pivotX;
          yy += yy.abs() * p.pivotY;
        }
        final at = (k * 6 + v);
        // pos + axisX·(xx·stretch) + axisY·yy, step by step.
        final world = _w
          ..setFrom(pos)
          ..add(
            _t
              ..setFrom(axisX)
              ..scale(xx * stretch),
          )
          ..add(
            _t
              ..setFrom(axisY)
              ..scale(yy),
          );
        positions
          ..[at * 3] = world.x
          ..[at * 3 + 1] = world.y
          ..[at * 3 + 2] = world.z;
        uvs
          ..[at * 2] = (colD + (1 + cx) / 2) / nxD
          ..[at * 2 + 1] = (rowD + (1 - cy) / 2) / nyD;
        colors
          ..[at * 4] = r
          ..[at * 4 + 1] = g
          ..[at * 4 + 2] = b
          ..[at * 4 + 3] = a;
      }
      out._ages[k] = age;
      out._lives[k] = st.life[q];
      out._frames[k] = f;
    }
    return out;
  }

  static const _cornerX = [-1.0, 1.0, 1.0, -1.0, 1.0, -1.0];
  static const _cornerY = [-1.0, -1.0, 1.0, -1.0, 1.0, 1.0];
}
