import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import 'assets.dart';
import 'params.dart';
import 'rng.dart';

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
  Float32List positions = Float32List(0), uvs = Float32List(0);
  Float32List colors = Float32List(0);

  /// Per quad: age, life and atlas frame (diagnostics and tests).
  List<double> ages = [], lives = [];
  List<int> frames = [];

  void _reserve(int quads) {
    if (positions.length >= quads * 18) return;
    final n = math.max(quads, positions.length ~/ 18 * 2);
    positions = Float32List(n * 18);
    uvs = Float32List(n * 12);
    colors = Float32List(n * 24);
  }
}

/// A particle emitter and its bucket: the spawn 0x7f1bd0 (REPORT-particles
/// §2.4), the bucket simulation 0x9a85b0 (§2.5) and the vertex fill
/// 0x9a78a0 / 0x9a3420 (§3.3–3.4).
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

  final particles = <Particle>[];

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
  Matrix4 _world = Matrix4.identity();

  /// The emitter world this update saw (a Local Space bucket's transform).
  Matrix4 get world => _world;

  /// The blend mode drawn with: Alpha Mode, or the sprite's when −1
  /// [EXE 0x99f332–0x99f344].
  int get blendMode =>
      params.alphaMode == -1 ? (sprite?.blendMode ?? 0) : params.alphaMode;

  /// The emitter update 0x7f1bd0 for [dt] seconds with the agent's [world]
  /// (Telltale frame). [enabled] defaults to `Emitter - Enabled`.
  void update(double dt, Matrix4 world, {bool? enabled}) {
    final p = params;
    final on = enabled ?? p.enabled;
    final dtS = dt * p.timeScale;
    // Last frame's new particles lose their mark. A particle a spawn rate
    // made (a stream, an automatic rate, a pre-roll) draws in the frame of
    // the update that spawned it, one simulation step older than
    // AddParticles pre-advanced it ([simulate]): Ep105 SkylandTownDestroyed's
    // fx_actorBurn_fire, keyed Enabled at 3.127 s, is added at age 0 in the
    // update of the frame at 3.133 s, filled at 0.0333 and in that frame's
    // picture [ORACLE 2026-10-31, Wine oracle + gdb on 0x7f1bd0, 0x9a78a0,
    // fx3b, fx4]. A particle of an instant burst (Spawn Burst Duration 0)
    // first shows two frames after its spawn: the camera flash keyed on at
    // 1.004 s spawns in the update of the frame at 1.033 s, is filled (at
    // 0.0356) but not shown in the frame at 1.067 s and shows from 1.100 s,
    // three scaled steps old (its brightness and the frame's bloom match the
    // port's frame of that controller time) [ORACLE 2026-10-31, Wine oracle:
    // gdb on 0x7f1bd0 and 0x9a3420, continuous 1/30 s frames from 0.967 s,
    // Ep104 cs_jesseKillsWitherStorm_1, fx4; the earlier "next frame" reading
    // (vfx2) lined frames up through a seek]. What holds the burst back is
    // not traced (the spawn loop 0x7f23e0–0x7f3165 treats both alike).
    for (final q in particles) {
      q.fresh = false;
      if (q.hold > 0) q.hold--;
    }
    _world = world.clone();
    final pos = world.getTranslation();
    // The agent's velocity, and a jump past Teleport Threshold carries the
    // live particles along [EXE 0x7f1ebd].
    if (_setUp && dt > 0) {
      _agentVelocity.setFrom((pos - _prev) / dt);
      if (p.teleportThreshold >= 0 &&
          _agentVelocity.length > p.teleportThreshold) {
        _teleport.add(pos - _prev);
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
      // Enable: the burst and counter restart, plus a random phase
      // [EXE 0x7f12d0, 0xc57990].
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
      // Max; AddParticles grows it [EXE 0x7f23e0–0x7f3165, 0x9a9050].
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
    // AddParticles 0x9a9050: pre-advance by the particle's share of the
    // frame; the vel·age0 term ignores Speed Weight [EXE 0x9a9461].
    final g = p.acceleration;
    position.add(velocity * age0 + g * (0.5 * age0 * age0 * p.speedWeight));
    velocity.add(g * age0);
    rotation += rotationSpeed * age0;
    particles.add(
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

  /// The spawn volume 0x7f06d0 (local space): `centre + size ∘ p`, where a
  /// box scales its unit point by half the size and a sphere or cylinder by
  /// the whole size (the × 0.5 sits in the box branch only, 0x7f0cd7).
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
          // INFERRED: a random axis and face.
          final k = _rng.below(3);
          final s = _rng.next() < 0.5 ? -1.0 : 1.0;
          u[k] = s * (1 - p.thickness) + p.thickness * u[k];
        }
      case SpawnShape.cylinder:
        // 0x7f0946: an angle around local Z, a height in [−1, 1] and a
        // radius 1 − Thickness + Thickness·frac(…) (not area-uniform).
        final angle = sweep(0, 2 * math.pi);
        final z = sweep(2, 2) - 1;
        final r = 1 - p.thickness + p.thickness * frac(sweep(1, 1));
        u.setValues(r * libm.sin(angle), r * libm.cos(angle), z);
      case SpawnShape.sphere:
        // 0x7f0ac5: the same angle, a polar angle acos(…) from the height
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

  /// The spawn cone 0x7f0010 around local +Z.
  Vector3 _spawnDirection() {
    final (ax, ay) = params.spawnAngle;
    final a = math.max(ax, ay) * math.pi / 180;
    if (a <= 0) return Vector3(0, 0, 1);
    // INFERRED: the ellipse factors are the angles' ratios (setter
    // 0x7f0520 not traced).
    final sx = ax * math.pi / 180 / a, sy = ay * math.pi / 180 / a;
    final c = libm.cos(a / 2);
    final z = c + _rng.next() * (1 - c);
    final phi = 2 * math.pi * _rng.next();
    final r = math.sqrt(math.max(0.0, 1 - z * z));
    return Vector3(r * libm.cos(phi) * sx, r * libm.sin(phi) * sy, z)
      ..normalize();
  }

  /// The spawn colour 0x7f01f0 × intensity and alpha.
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

  /// The bucket simulation 0x9a85b0 for [dt] seconds.
  void simulate(double dt) {
    final p = params;
    final s = dt * p.timeScale;
    final dragK = p.drag;
    // Through scratch vectors, each step the operator it stands for (`v * k`
    // is a float32 vector of v·k, then added): the same values without three
    // vectors per particle per frame (perf). The acceleration step is the
    // same vector for every particle.
    final step = _step, acc = _accStep..setFrom(p.acceleration);
    acc.scale(s);
    // Every live particle, this frame's new ones too: the bucket simulation
    // runs after the emitter update and before the fill, so a particle is
    // drawn one step older than AddParticles left it. Ep105
    // SkylandTownDestroyed's fx_actorBurn_fire (automatic rate, Pre Roll,
    // Time Scale 1) is added at age 0 in the update of the frame at 3.133 s
    // and that frame's streak fill (0x9a78a0) reads it at 0.0333; Ep104's
    // camera flash (an instant burst, Time Scale 0.533) is added at age 0,
    // skipped by its spawn frame's fill and first filled the next frame at
    // 0.0356, two scaled steps [ORACLE 2026-10-31, Wine oracle + gdb on
    // 0x9a9050, 0x9a78a0 and 0x9a3420, fx4].
    for (var i = 0; i < particles.length;) {
      final q = particles[i];
      q.age += s * p.lifeUpdate;
      if (_kill) q.age = q.life;
      if (q.age >= q.life) {
        // Swap with the last.
        particles[i] = particles.last;
        particles.removeLast();
        continue;
      }
      if (!p.localSpace) q.position.add(_teleport);
      q.position.add(
        step
          ..setFrom(q.velocity)
          ..scale(s * p.speedWeight),
      );
      q.velocity.add(acc);
      if (dragK != 0 && q.maxSize > 0) {
        q.velocity.add(
          step
            ..setFrom(q.velocity)
            ..scale(-(dragK / q.maxSize) * s),
        );
      }
      q.rotation += q.rotationSpeed * s;
      i++;
    }
    _teleport.setZero();
  }

  final _step = Vector3.zero(), _accStep = Vector3.zero();

  final _sample = Float32List(12);

  // [fill]'s scratch, reused from call to call (perf: it made several
  // vectors per particle and per vertex). Every in-place step is the
  // operator it stands for (vector_math's `a + b` is clone()..add(b),
  // `a * s` clone()..scale(s)), so the values are the same float32s.
  final _wp = <Vector3>[];
  final _keys = <double>[];
  final _depths = <double>[];
  final _order = <int>[];
  final _idx = <int>[];

  // Each kept particle's curve sample (12 floats, as [_sample]), taken once
  // for its position and used again for its quad (perf).
  Float32List _samples = Float32List(0);
  final _t = Vector3.zero(), _w = Vector3.zero(), _vel = Vector3.zero();
  final _dir = Vector3.zero(), _toCam = Vector3.zero();
  final _side = Vector3.zero(), _axisY = Vector3.zero();

  /// The instance colour as the fill stores it: × 0.5 into a UBYTE4N
  /// (truncated), doubled back by the vertex shader. Ep104's camera flash
  /// (white, Global Alpha 0.767) is stored (127, 127, 127, 97) [ORACLE
  /// 2026-10-31, Wine apitrace of its 52-byte instance; vs 3586's `mul r0.xyz,
  /// c23, v2` / `add r0, r0, r0`].
  static double _byte(double v) =>
      (v * 0.5).clamp(0.0, 1.0) * 255 ~/ 1 / 255 * 2;

  /// A world box (Telltale frame: min x, y, z, max x, y, z) that holds every
  /// vertex [fill] can make now, or null when there is no particle. Cheap
  /// (no curve sampling): the particles' positions, widened by the curves'
  /// offset ranges, the world transform for a local-space emitter, then the
  /// largest quad's reach (sizes, the curves' 2x2 ranges, pivots and the
  /// streak's stretch), with a margin. A camera whose view misses it gets
  /// no pixel from the fill (perf: [fill] can be skipped).
  Float64List? bounds() {
    if (particles.isEmpty) return null;
    final p = params;
    final rows = curves?.animations ?? const <CurveAnimation>[];
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = double.negativeInfinity,
        y1 = double.negativeInfinity,
        z1 = double.negativeInfinity;
    var size = 0.0, speed = 0.0;
    for (final q in particles) {
      if (q.hold > 0) continue;
      final v = q.position;
      if (v.x < x0) x0 = v.x;
      if (v.y < y0) y0 = v.y;
      if (v.z < z0) z0 = v.z;
      if (v.x > x1) x1 = v.x;
      if (v.y > y1) y1 = v.y;
      if (v.z > z1) z1 = v.z;
      final sz = math.max(q.size.x.abs(), q.size.y.abs());
      if (sz > size) size = sz;
      final l = q.velocity.length;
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
    final wp = _wp;
    final keys = _keys..clear();
    final depths = _depths..clear();
    final order = _order..clear();
    final curveRows = curves?.animations ?? const <CurveAnimation>[];
    for (var i = 0; i < particles.length; i++) {
      final q = particles[i];
      if (q.hold > 0) continue;
      if (wp.length == order.length) wp.add(Vector3.zero());
      final pos = wp[order.length]..setFrom(q.position);
      if (curveRows.isNotEmpty) {
        curveRows[q.animation.clamp(0, curveRows.length - 1)].sample(
          q.age / q.life,
          _sample,
        );
        pos.add(_t..setValues(_sample[0], _sample[1], _sample[2]));
        final at = order.length * 12;
        if (_samples.length < at + 12) {
          _samples = Float32List(math.max(at + 12, _samples.length * 2))
            ..setAll(0, _samples);
        }
        _samples.setRange(at, at + 12, _sample);
      }
      if (p.localSpace) _world.transform3(pos);
      final d =
          (_t
                ..setFrom(pos)
                ..sub(camera.position))
              .dot(camera.forward);
      // Culled at or inside the near end and at or past the far end.
      if (d <= p.fadeNearEnd || d >= p.fadeFarEnd) continue;
      order.add(i);
      depths.add(d);
      keys.add(switch (p.sort) {
        ParticleSort.byDistance => d,
        ParticleSort.youngestFirst => -q.age,
        ParticleSort.oldestFirst => q.age,
        ParticleSort.none => 0,
      });
    }
    // Sorted descending (0x9a9730); stable so None keeps bucket order.
    final idx = _idx..clear();
    for (var k = 0; k < order.length; k++) {
      idx.add(k);
    }
    if (p.sort != ParticleSort.none) {
      mergeSort(idx, compare: (a, b) => keys[b].compareTo(keys[a]));
    }
    out
      .._reserve(idx.length)
      ..count = idx.length;
    out.ages.clear();
    out.lives.clear();
    out.frames.clear();
    final nx = sprite?.columns ?? 1, ny = sprite?.rows ?? 1;
    final rotWorld = _world.getRotation();
    final positions = out.positions, uvs = out.uvs, colors = out.colors;
    for (var k = 0; k < idx.length; k++) {
      final q = particles[order[idx[k]]];
      final pos = wp[idx[k]];
      final d = depths[idx[k]];
      if (curveRows.isNotEmpty) {
        // The sample the first loop took (the same particle, age and life).
        final at = idx[k] * 12;
        _sample.setRange(0, 12, _samples, at);
      } else {
        _sample
          ..fillRange(0, 12, 0)
          ..[4] = 1
          ..[7] = 1
          ..fillRange(8, 12, 1);
      }
      final o0 = _sample[4], o1 = _sample[5], o2 = _sample[6], o3 = _sample[7];
      // Colour: stored × 0.5, clamped as a byte, doubled in the shader, ×
      // the colour curve; alpha × tint, global alpha and the fades.
      final fadeNear = p.fadeNearStart == p.fadeNearEnd
          ? 1.0
          : ((d - p.fadeNearEnd) / (p.fadeNearStart - p.fadeNearEnd)).clamp(
              0.0,
              1.0,
            );
      final fadeFar = p.fadeFarEnd == p.fadeFarStart
          ? 1.0
          : ((p.fadeFarStart - d) / (p.fadeFarEnd - p.fadeFarStart)).clamp(
              0.0,
              1.0,
            );
      final r = _byte(q.color.x * p.tint.x) * _sample[8];
      final g = _byte(q.color.y * p.tint.y) * _sample[9];
      final b = _byte(q.color.z * p.tint.z) * _sample[10];
      final a =
          _byte(q.color.w * p.tint.w * p.globalAlpha * fadeNear * fadeFar) *
          _sample[11];
      // Frame: x = fmod(rate·age, count) below count − 0.01.
      var x = q.frameCount <= 0 ? 0.0 : (q.frameRate * q.age) % q.frameCount;
      if (x > q.frameCount - 0.01) x = q.frameCount - 0.01;
      final f = q.frameStart + x.floor();
      final col = f % nx, row = (f ~/ nx) % math.max(ny, 1);
      // Axes: angle = geometry rotation (+ the particle's for sprites).
      final angle = p.geometryRotation + (streak ? 0 : q.rotation);
      final c = libm.cos(angle), s = libm.sin(angle);
      final sx = q.size.x, sy = q.size.y;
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
        final vel = _vel..setFrom(q.velocity);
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
          ..[at * 2] = (col + (1 + cx) / 2) / nx
          ..[at * 2 + 1] = (row + (1 - cy) / 2) / ny;
        colors
          ..[at * 4] = r
          ..[at * 4 + 1] = g
          ..[at * 4 + 2] = b
          ..[at * 4 + 3] = a;
      }
      out.ages.add(q.age);
      out.lives.add(q.life);
      out.frames.add(f);
    }
    return out;
  }

  static const _cornerX = [-1.0, 1.0, 1.0, -1.0, 1.0, -1.0];
  static const _cornerY = [-1.0, -1.0, 1.0, -1.0, 1.0, 1.0];
}

/// A stable merge sort (List.sort isn't stable).
void mergeSort(List<int> a, {required int Function(int, int) compare}) {
  if (a.length < 2) return;
  final tmp = List<int>.filled(a.length, 0);
  void sort(int lo, int hi) {
    if (hi - lo < 2) return;
    final mid = (lo + hi) >> 1;
    sort(lo, mid);
    sort(mid, hi);
    var i = lo, j = mid, k = lo;
    while (i < mid && j < hi) {
      tmp[k++] = compare(a[j], a[i]) < 0 ? a[j++] : a[i++];
    }
    while (i < mid) {
      tmp[k++] = a[i++];
    }
    while (j < hi) {
      tmp[k++] = a[j++];
    }
    for (var x = lo; x < hi; x++) {
      a[x] = tmp[x];
    }
  }

  sort(0, a.length);
}
