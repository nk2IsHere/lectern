import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../assets.dart';
import '../merge_sort.dart';
import 'params.dart';
import 'particles.g.dart';
import 'rng.dart';

part 'particle_fill.dart';
part 'particle_store.dart';

/// A copy of one live particle of a bucket (`ParticleBucketImpl` vertex
/// state).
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
/// corners (−,−) (+,−) (+,+), (−,−) (+,+) (−,+) in (cx, cy)) in the meshes'
/// 72-byte vertex layout: the position with z negated (the renderer's
/// frame), the normal (0, 0, 1), the atlas UV, a second UV of zeros, the
/// vertex colour (× 2 and the colour curve applied, before the texture) and
/// a tangent of zeros.
class ParticleQuads {
  int count = 0;

  /// [stride] floats per vertex, six vertices per quad.
  Float32List vertices = _noFloats;

  /// The floats of one vertex.
  static const stride = 18;

  /// Per quad: age, life and atlas frame (diagnostics and tests).
  List<double> get ages => Float64List.sublistView(_ages, 0, count);
  List<double> get lives => Float64List.sublistView(_lives, 0, count);
  List<int> get frames => Int32List.sublistView(_frames, 0, count);
  Float64List _ages = _noDoubles, _lives = _noDoubles;
  Int32List _frames = _noInts;

  // alloc-cold: tests and diagnostics
  /// Each vertex's position in the Telltale frame, three floats each.
  Float32List get positions => Float32List.fromList([
    for (var i = 0; i < count * 6; i++)
      for (var c = 0; c < 3; c++)
        c == 2 ? -vertices[i * stride + 2] : vertices[i * stride + c],
  ]);

  // alloc-cold: tests and diagnostics
  /// Each vertex's atlas UV, two floats each.
  Float32List get uvs => Float32List.fromList([
    for (var i = 0; i < count * 6; i++) ...[
      vertices[i * stride + 6],
      vertices[i * stride + 7],
    ],
  ]);

  static final _noFloats = Float32List(0);
  static final _noDoubles = Float64List(0);
  static final _noInts = Int32List(0);

  void _reserve(int quads) {
    if (vertices.length < quads * 6 * stride) _grow(quads);
  }

  // alloc-cold: a fill of more quads than any before
  void _grow(int quads) {
    final n = math.max(quads, vertices.length ~/ (6 * stride) * 2);
    vertices = Float32List(n * 6 * stride);
    // The normal's z. The fill writes the position, UV and colour of every
    // vertex it uses, and the other fields stay zero.
    for (var i = 5; i < vertices.length; i += stride) {
      vertices[i] = 1;
    }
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
  ParticleEmitter(
    this.params,
    this.curves,
    this.sprite, {
    int seed = 0,
    S1ParticleStore? store,
  }) : _rng = ParticleRng(seed),
       store = store ?? S1ParticleStore.shared {
    id = this.store.spawn(this);
  }

  /// The store that holds its particles.
  final S1ParticleStore store;

  /// Its entity in [store].
  late final int id;

  /// This frame's values (the caller may replace them every frame).
  EmitterParams params;
  final ParticleCurves? curves;
  final SpriteDef? sprite;
  final ParticleRng _rng;

  /// The live particles.
  int get particleCount => store.tables.particles.count(id);

  // alloc-cold: tests and diagnostics
  /// A copy of each live particle.
  List<Particle> get particles {
    _sync();
    final n = particleCount, o = _o;
    return [
      for (var i = o; i < o + n; i++)
        Particle(
            position: Vector3.array(_positions, i * 3),
            velocity: Vector3.array(_velocities, i * 3),
            color: Vector4.array(_col, i * 4),
            size: Vector2.array(_size, i * 2),
            life: _life[i],
            age: _age[i],
            rotation: _rot[i],
            rotationSpeed: _rotSpeed[i],
            animation: _anim[i],
            frameStart: _frameStart[i],
            frameCount: _frameCount[i],
            frameRate: _rate[i],
          )
          ..hold = _hold[i]
          ..fresh = _fresh[i] != 0,
    ];
  }

  /// The pools of [store] and the first record of the entity's range, as
  /// [_sync] last read them.
  Float32List _positions = _noF32,
      _velocities = _noF32,
      _col = _noF32,
      _size = _noF32;
  Float64List _maxSize = _noF64, _life = _noF64, _age = _noF64;
  Float64List _rot = _noF64, _rotSpeed = _noF64, _rate = _noF64;
  Int32List _anim = _noI32, _frameStart = _noI32, _frameCount = _noI32;
  Int32List _hold = _noI32;
  Uint8List _fresh = _noU8;
  int _o = 0, _moves = -1;

  static final _noF32 = Float32List(0), _noF64 = Float64List(0);
  static final _noI32 = Int32List(0), _noU8 = Uint8List(0);

  /// Reads the pools and the range again when a range of the store moved.
  void _sync() {
    if (_moves == store.moves) return;
    final t = store.tables.particles;
    _moves = store.moves;
    _positions = t.positionData;
    _velocities = t.velocityData;
    _col = t.colorData;
    _size = t.sizeData;
    _maxSize = t.maxSizeData;
    _life = t.lifeData;
    _age = t.ageData;
    _rot = t.rotationData;
    _rotSpeed = t.rotationSpeedData;
    _rate = t.frameRateData;
    _anim = t.animationData;
    _frameStart = t.frameStartData;
    _frameCount = t.frameCountData;
    _hold = t.holdData;
    _fresh = t.freshData;
    // Every pool of the entity is resized together and has the same range.
    _o = t.lifeOffset(id);
    assert(t.positionOffset(id) == _o * 3 && t.colorOffset(id) == _o * 4);
  }

  /// Takes the particle at record [i] of the range out. The last of the [n]
  /// records takes its place.
  void _removeSwap(int i, int n) {
    final last = n - 1;
    store.tables.particles.setCount(id, last);
    if (i == last) return;
    final a = _o + i, b = _o + last;
    _positions.setRange(a * 3, a * 3 + 3, _positions, b * 3);
    _velocities.setRange(a * 3, a * 3 + 3, _velocities, b * 3);
    _col.setRange(a * 4, a * 4 + 4, _col, b * 4);
    _size.setRange(a * 2, a * 2 + 2, _size, b * 2);
    _maxSize[a] = _maxSize[b];
    _life[a] = _life[b];
    _age[a] = _age[b];
    _rot[a] = _rot[b];
    _rotSpeed[a] = _rotSpeed[b];
    _rate[a] = _rate[b];
    _anim[a] = _anim[b];
    _frameStart[a] = _frameStart[b];
    _frameCount[a] = _frameCount[b];
    _hold[a] = _hold[b];
    _fresh[a] = _fresh[b];
  }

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
    _sync();
    final hold = _hold, fresh = _fresh, o = _o;
    final live = particleCount;
    for (var i = o; i < o + live; i++) {
      fresh[i] = 0;
      if (hold[i] > 0) hold[i]--;
    }
    store.tables.particles.setStepped(id, 1);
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
    final n = particleCount;
    store.reserve(id, n + 1);
    _sync();
    final i = _o + n;
    _positions.setRange(i * 3, i * 3 + 3, position.storage);
    _velocities.setRange(i * 3, i * 3 + 3, velocity.storage);
    _col.setRange(i * 4, i * 4 + 4, color.storage);
    _size.setRange(i * 2, i * 2 + 2, size.storage);
    _maxSize[i] = math.max(size.x, size.y);
    _life[i] = life;
    _age[i] = age0;
    _rot[i] = rotation;
    _rotSpeed[i] = rotationSpeed;
    _rate[i] = frameRate;
    _anim[i] = animation;
    _frameStart[i] = run.start;
    _frameCount[i] = run.count;
    _hold[i] = p.burst >= 0 && p.burst < 1e-6 ? 2 : 0;
    _fresh[i] = 1;
    store.tables.particles.setCount(id, n + 1);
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
    store.tables.particles.setStepped(id, 0);
    _simulate(dt);
  }

  void _simulate(double dt) {
    _sync();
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
    final age = _age, life = _life;
    final pos = _positions, vel = _velocities, o0 = _o;
    var n = particleCount;
    // Every live particle, this frame's new ones too: the bucket simulation
    // runs after the emitter update and before the fill, so a particle is
    // drawn one step older than AddParticles left it
    // [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1].
    for (var j = 0; j < n;) {
      final i = o0 + j;
      age[i] += s * p.lifeUpdate;
      if (_kill) age[i] = life[i];
      if (age[i] >= life[i]) {
        _removeSwap(j, n);
        n--;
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
      final maxSize = _maxSize[i];
      if (dragK != 0 && maxSize > 0) {
        final d = -(dragK / maxSize) * s;
        step[0] = vel[o] * d;
        step[1] = vel[o + 1] * d;
        step[2] = vel[o + 2] * d;
        vel[o] = vel[o] + step[0];
        vel[o + 1] = vel[o + 1] + step[1];
        vel[o + 2] = vel[o + 2] + step[2];
      }
      _rot[i] += _rotSpeed[i] * s;
      j++;
    }
    _teleport.setZero();
  }

  final _step = Vector3.zero(), _accStep = Vector3.zero();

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

  // Each kept particle's curve sample (12 floats), taken once for its
  // position and used again for its quad (perf).
  Float32List _samples = Float32List(0);
  final _t = Vector3.zero(), _vel = Vector3.zero();
  // The float32 rounding of the corner sums.
  final _round = Float32List(2);
  // The angle of the last quad and its cosine and sine.
  double _angle = double.nan, _cos = 1, _sin = 0;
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
    final live = particleCount;
    if (live == 0) return null;
    _sync();
    final p = params, o0 = _o;
    final rows = curves?.animations ?? const <CurveAnimation>[];
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = double.negativeInfinity,
        y1 = double.negativeInfinity,
        z1 = double.negativeInfinity;
    var size = 0.0, speed = 0.0;
    final v = _boundsCorner;
    for (var i = o0; i < o0 + live; i++) {
      if (_hold[i] > 0) continue;
      final x = _positions[i * 3], y = _positions[i * 3 + 1];
      final z = _positions[i * 3 + 2];
      if (x < x0) x0 = x;
      if (y < y0) y0 = y;
      if (z < z0) z0 = z;
      if (x > x1) x1 = x;
      if (y > y1) y1 = y;
      if (z > z1) z1 = z;
      final sz = math.max(_size[i * 2].abs(), _size[i * 2 + 1].abs());
      if (sz > size) size = sz;
      final l =
          (v..setValues(
                _velocities[i * 3],
                _velocities[i * 3 + 1],
                _velocities[i * 3 + 2],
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

  static const _cornerX = [-1.0, 1.0, 1.0, -1.0, 1.0, -1.0];
  static const _cornerY = [-1.0, -1.0, 1.0, -1.0, 1.0, 1.0];
}
