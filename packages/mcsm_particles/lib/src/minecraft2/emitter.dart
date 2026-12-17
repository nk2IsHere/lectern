import 'dart:math' as math;

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:vector_math/vector_math.dart';

import '../assets.dart';
import 'affector.dart';
import 'keys.dart';
import 'particle.dart';
import 'store.dart';
import 'xorshift.dart';

/// One emitter as Minecraft2.exe runs it: enabled by its key callback
/// (which seeds its generator), updated once a frame in the render step
/// (the spawn rate, the accumulator and the spawn loop), its particles
/// added to its bucket (formats/s2/particles.md "The emitter update",
/// "The spawn"). The exe seeds from `Emitter - Random Seed` or, when 0, the
/// clock; the port seeds a 0 from [clockSeed], fixed per emitter, so frames
/// repeat.
class Emitter {
  Emitter(
    this.keys,
    this.curves,
    this.sprite, {
    required this.clockSeed,
    required this.store,
  }) {
    id = store.spawnEmitter(this);
  }

  /// The store that holds its particles and its spawns.
  final ParticleStore store;

  /// Its entity in [store], whose records are the particles that its
  /// update spawned in this frame.
  late final int id;

  /// This frame's keys (the caller replaces them when they change).
  EmitterKeys keys;
  final ParticleCurves? curves;
  final SpriteDef? sprite;
  final int clockSeed;

  final rng = Xorshift();

  /// The emitter's world as the update placed it (exe frame, the agent's
  /// node with Local Position and Rotation), and last frame's.
  final world = Matrix4.identity(), _prevWorld = Matrix4.identity();
  final _prevPos = Vector3.zero();

  /// [update]'s scratch.
  final _m = Matrix4.zero(), _local = Matrix4.zero();
  final _rot = Matrix3.zero();
  final _pos = Vector3.zero(), _d = Vector3.zero();
  static final _one = Vector3.all(1);
  final velocity = Vector3.zero();

  /// The jump a world-space bucket adds to its particles this frame.
  final teleport = Vector3.zero();

  /// The velocity turbulence new particles take this frame.
  final turbulence = Vector3.zero();

  /// The particles the Particle spawn shapes (5, 6) pick from and
  /// `Max Particles From` 2 counts: the bucket of `Spawn Volume Agent`'s
  /// emitter, as the frame's emitters set it before the update (null: no
  /// emitter there; formats/s2/particles.md "Particle sources").
  Bucket? source;

  /// `Emitter - Target Agent`'s world place this frame, as the frame's
  /// emitters set it before the update (null: no target).
  Vector3? target;

  /// The target's reach from the emitter this frame ([update]).
  // alloc: once per emitter, kept
  final _toTarget = Vector3.zero();

  /// The agent's world rotation this frame: the 3D rotation path's
  /// particles start from it under Particle Agent 3D Rotation.
  final _agentRotation = Quaternion.identity();
  double _turbPhase = 1.1, _turbRate = 0, _turbMag = 0;
  final _turbPrev = Vector3.zero(), _turbNext = Vector3.zero();

  bool _enabled = false, _requested = false, _placed = false;
  bool _preRolled = false;

  /// Whether its agent shows (`Emitter - Trigger Enable` reads it).
  bool agentVisible = true;
  bool killPending = false;
  double _acc = 0, _delay = 0, _burstElapsed = 0, _burstFrac = 0;
  double _respawn = 0, _rateScale = 1;
  int _counter = 0, _linear = 0;

  /// The sprite frame Type Random's respawns and enables pick (~frame).
  int fixedFrame = -1;

  /// The effective time scale this frame (Time Scale, plus the emitter's
  /// speed times Velocity Timescale Modifier).
  double timeScale = 1;

  /// The farthest its `.particle` curves move a vertex (their position
  /// offsets), for the bucket's box.
  late final double offsetReach = () {
    var m = 0.0;
    for (final a in curves?.animations ?? const <CurveAnimation>[]) {
      for (var c = 0; c < 3; c++) {
        m = math.max(m, math.max(a.range[c].abs(), a.range[12 + c].abs()));
      }
    }
    return m;
  }();

  /// Particles of this emitter alive in its bucket.
  int live = 0;

  /// Whether its agent shows (the fill skips its particles otherwise).
  bool visible = true;

  /// The particles spawned this frame, for the bucket's AddParticles.
  int get spawnedCount => store.count(id);

  /// The spawned particle [i] read into [out].
  ParticleRecord spawnedAt(int i, [ParticleRecord? out]) =>
      (out ?? ParticleRecord())..readFrom(
        store.f,
        store.fAt(id) + i * fWords,
        store.d,
        store.dAt(id) + i * dWords,
      );

  /// Its Particle Group's affectors this frame (null: none).
  ParticleGroup? group;

  /// The update for [dt] seconds of game time (the frame step times Scene
  /// Time Scale) with the agent's [agentWorld] (exe frame; its rotation
  /// is dropped when Inherit Agent Rotation is off).
  void update(double dt, Matrix4 agentWorld) {
    final k = keys;
    if (_stillIdle(k, agentWorld)) return;
    _idleKeys = null;
    if (store.count(id) != 0) store.setCount(id, 0);
    teleport.setZero();
    // The emitter world: the agent's translation, its rotation when
    // inherited, then Local Position and Rotation.
    // In the emitter's scratch, the same operations as the allocating
    // forms (perf: eight matrices and vectors per emitter a frame).
    final aw = agentWorld.storage;
    final m = _m
      ..setIdentity()
      ..setTranslationRaw(aw[12], aw[13], aw[14]);
    agentWorld.copyRotation(_rot);
    final rot = _rot;
    if (k.inheritRotation) m.setRotation(rot);
    _agentRotation
      ..setFromRotation(rot)
      ..normalize();
    final local = _local
      ..setFromTranslationRotationScale(k.localPosition, k.localRotation, _one);
    world
      ..setFrom(m)
      ..multiply(local);
    final ws = world.storage;
    final pos = _pos..setValues(ws[12], ws[13], ws[14]);
    velocity.setZero();
    if (_placed && dt > 0) {
      velocity
        ..setFrom(pos)
        ..sub(_prevPos)
        ..scale(1 / dt);
      if (k.teleport >= 0 && velocity.length > k.teleport) {
        teleport
          ..setFrom(pos)
          ..sub(_prevPos);
      }
    }
    // The previous matrix follows the emitter while nothing lives (and on
    // enable and after each spawning frame).
    if (!_placed || (live == 0 && keys.spawnDistance == 0)) {
      _prevWorld.setFrom(world);
    }
    _placed = true;
    _prevPos.setFrom(pos);
    // The ToTarget shape's reach: the target's place less the emitter's,
    // in the world. (formats/s2/particles.md "Particle sources")
    if (target case final t?) {
      _toTarget
        ..setFrom(t)
        ..sub(pos);
    } else {
      _toTarget.setZero();
    }
    timeScale = velocity.length * k.velocityTimescale + k.timeScale;
    final dtS = dt * timeScale;
    // Enabled's callback, which fires when the asked state changes (and at
    // setup, before the first update): every disabled → enabled change
    // re-seeds and restarts; disabling with Kill Particles kills them. A
    // burst that finished stays off until the next change.
    final want = requestedEnabled;
    if (want && !_requested) _enable();
    if (!want && _requested) {
      if (_enabled && k.killOnDisable) killPending = true;
      _enabled = false;
    }
    _requested = want;
    _updateTurbulence(dtS);
    if (!_enabled) {
      _preRolled = false;
      _noteIdle(k, agentWorld);
      return;
    }
    final max = maxCount;
    final lifeMax = math.max(k.lifeMax, k.lifeMin);
    final double rs;
    final int pool;
    final automatic = max > 0 && k.rate < 0;
    if (automatic) {
      rs = k.burst > 0 && k.burst < lifeMax
          ? max / k.burst
          : max / lifeMax * k.lifeUpdate;
      pool = max;
    } else if (k.rate > 0) {
      rs = k.rate * k.lifeUpdate;
      pool = (rs * lifeMax).truncate();
    } else {
      rs = 0;
      pool = 0;
    }
    if (_counter >= max) _counter = math.max(max - 1, 0);
    // A respawn's wait, then a fresh burst.
    if (_respawn > 0) {
      _respawn -= dtS;
      if (_respawn > 0) return;
      _restartBurst();
      if (sprite case final s?) {
        fixedFrame = ~(rng.next() % (s.columns * s.rows));
      }
    }
    if (k.burst >= 0 && k.burst < _burstElapsed) {
      if (k.lifeUpdate <= 0) return;
      if (k.respawnDelay < 0) {
        // A finished burst with nothing left alive disables the emitter.
        if (live == 0) _enabled = false;
      } else {
        _respawn =
            k.respawnDelay - rng.scaled(k.respawnDelay * k.respawnRandom);
      }
      return;
    }
    var step = dtS;
    if (k.preRoll && !_preRolled) step += lifeMax;
    _preRolled = true;
    _delay += step;
    if (_delay < k.spawnDelay) return;
    if (k.spawnDistance > 0) {
      final pw = _prevWorld.storage;
      final d = _d..setValues(pos.x - pw[12], pos.y - pw[13], pos.z - pw[14]);
      _acc = d.length2 / k.spawnDistance;
    }
    if (k.burst >= 0) {
      if (k.burst < 1e-6) {
        _acc = pool.toDouble();
        _burstElapsed = 1;
        _burstFrac = 1;
      } else {
        final r = automatic ? rs : rs / k.burst;
        _acc = r * _rateScale * step + _acc;
        _burstElapsed += step;
        _burstFrac = math.min(_burstElapsed / k.burst, 1);
      }
    } else {
      _acc = rs * _rateScale * step + _acc;
    }
    if (automatic) _acc = math.min(_acc, max.toDouble());
    _spawnLoop(step, max);
    if (store.count(id) != 0) _prevWorld.setFrom(world);
  }

  /// The keys of the last [update] when it left the emitter idle: off,
  /// with nothing alive or spawned, at rest, without turbulence or target.
  /// Null otherwise.
  EmitterKeys? _idleKeys;

  /// The agent world of the last idle [update].
  final _idleAgent = Matrix4.zero();

  void _noteIdle(EmitterKeys k, Matrix4 agentWorld) {
    if (live != 0 ||
        k.turbForce != 0 ||
        target != null ||
        velocity.x != 0 ||
        velocity.y != 0 ||
        velocity.z != 0) {
      return;
    }
    _idleKeys = k;
    _idleAgent.setFrom(agentWorld);
  }

  /// Whether an [update] under [k] and [agentWorld] would leave every value
  /// as the last idle update left it. The world and its velocity come out
  /// the same, nothing spawns and the asked state does not change.
  bool _stillIdle(EmitterKeys k, Matrix4 agentWorld) {
    if (!identical(_idleKeys, k) ||
        live != 0 ||
        target != null ||
        requestedEnabled != _requested) {
      return false;
    }
    final a = agentWorld.storage, b = _idleAgent.storage;
    for (var i = 0; i < 16; i++) {
      final x = a[i], y = b[i];
      if (x != y || x.isNegative != y.isNegative) return false;
    }
    return true;
  }

  /// MaxCount: round(Max · count scale · Max Particles Scale) ·
  /// round(Stride · stride scale), round(x) = floor(x + 0.5), at LOD 0;
  /// with `Max Particles From` 2 (SpawnVolParticleCount) the source's live
  /// particles stand for Max, none without a source emitter.
  int get maxCount {
    final count = keys.maxFrom == 2 ? source?.count ?? 0 : keys.maxParticles;
    return (count * keys.maxScale + 0.5).floor() * (keys.stride + 0.5).floor();
  }

  /// The state Enabled's callback is asked for: with `Emitter - Trigger
  /// Enable` AgentVis (2) or AgentVisInvert (3) the agent's visibility or
  /// its inverse, which the trigger sets whenever the visibility changes;
  /// otherwise `Emitter - Enabled` (formats/s2/particles.md "VFX groups").
  bool get requestedEnabled => switch (keys.trigger) {
    2 => agentVisible,
    3 => !agentVisible,
    _ => keys.enabled,
  };

  void _enable() {
    _enabled = true;
    rng.seed(keys.randomSeed != 0 ? keys.randomSeed : clockSeed);
    _restartBurst();
    if (keys.randomizeInitial) _acc += rng.range(0, 0.99);
    rng.unit(); // the emitter time (read by fills the port has not traced)
    if (sprite case final s?) fixedFrame = ~(rng.next() % (s.columns * s.rows));
    _prevWorld.setFrom(world);
  }

  void _restartBurst() {
    _delay = 0;
    _burstElapsed = 0;
    _burstFrac = 0;
    _counter = 0;
    _acc = 0;
  }

  void _spawnLoop(double step, int max) {
    final n = _acc.truncate();
    if (n <= 0) return;
    final dAge = step / _acc;
    final invM = 1 / (max > 1 ? max - 1 : max).toDouble();
    final invN = 1 / n;
    var age = step;
    for (var i = 0; i < n; i++) {
      if (_counter >= max) break;
      final f = 1 - (n - i - 1) * invN;
      final t = _counter * invM;
      _acc -= 1;
      age -= dAge;
      if (_spawn(age, t, f, max)) {
        _counter++;
        if (keys.burst < 0) _counter %= max;
      }
    }
    _rateScale = rng.range(keys.rateScaleMin, keys.rateScaleMax);
  }

  bool _spawn(double age0, double t, double f, int max) {
    final k = keys;
    final life = rng.range(k.lifeMin, k.lifeMax);
    final eff = k.effectScale;
    final r = rng.range(k.scaleMin, k.scaleMax) * eff;
    final lin = (k.scaleMin + (k.scaleMax - k.scaleMin) * t) * eff;
    final scale = ((r - lin) * k.scaleRandom + lin) * (k.twist ? 0.5 : 1);
    if (!(life > age0) || !(scale > 0)) return false;
    final local = _volume(max);
    // ToTarget: the box's point moved the sweep's z share of the order
    // fraction along the reach to the target. (formats/s2/particles.md "Particle sources")
    if (k.shape == 4) local.addScaled(_toTarget, k.sweep.z * _tp);
    // The Particle shapes take a source particle after the volume point;
    // an empty source fails the spawn.
    final picked = k.shape == 5 || k.shape == 6 ? _pick() : _noPick;
    if (picked == null) return false;
    final d = _cone();
    final l2 = local.length2;
    // The steps of `local / |local| - d` (or of `-d`), scaled and added to
    // d, each stored as the vector operators store theirs.
    final t2 = _sTemp;
    if (l2 >= 1e-20) {
      t2
        ..setFrom(local)
        ..scale(1.0 / math.sqrt(l2))
        ..sub(d);
    } else {
      t2
        ..setFrom(d)
        ..negate();
    }
    d.setFrom(
      t2
        ..scale(k.dirFromPosition)
        ..add(d),
    );
    final intensity = rng.range(k.intensityMin, k.intensityMax);
    final aLin = k.alphaMin + (k.alphaMax - k.alphaMin) * t;
    final alpha =
        (rng.range(k.alphaMin, k.alphaMax) - aLin) * k.alphaRandom + aLin;
    final color = _color(t);
    // Bounce, twist and twist speed draw whatever their keys; the bounce
    // as a range [INF: every Ep201 emitter keeps PP Bounce at 1].
    final bounce = rng.range(k.bounceMin, k.bounceMax);
    rng.unit();
    rng.unit();
    // Effect Scale scales the speed less as more of the source particle's
    // velocity is inherited: eff + (1 − eff) · inherit.
    final speed =
        rng.range(k.speedMin, k.speedMax) *
        ((1 - eff) * k.inheritParticleVelocity + eff);
    final q = _q..reset();
    // A source particle's place, into the emitter's frame, joins the volume
    // point [INF: the transform before the emitter's local one taken as
    // the inverse of the emitter's world].
    if (!identical(picked, _noPick)) {
      _inverse.copyInverse(world);
      local.add(_inverse.transform3(picked.position));
    }
    if (k.localSpace) {
      q.position.setFrom(local);
      q.velocity.setFrom(d..scale(speed));
    } else {
      final m = k.interpolate ? _lerpWorld(f) : world;
      // ToTarget's place is its point added to the emitter's place, not
      // turned by the emitter's rotation (its reach to the target is a
      // world one); its velocity turns as any other's
      // (formats/s2/particles.md "Particle sources").
      if (k.shape == 4) {
        q.position
          ..setFrom(local)
          ..add(_pos);
      } else {
        m.transform3(q.position..setFrom(local));
      }
      m.rotate3(q.velocity..setFrom(d));
      q.velocity.scale(speed);
    }
    q.velocity.add(
      t2
        ..setFrom(velocity)
        ..scale(k.inheritVelocity),
    );
    if (!identical(picked, _noPick)) {
      q.velocity.add(
        t2
          ..setFrom(picked.velocity)
          ..scale(k.inheritParticleVelocity),
      );
    }
    q.velocity.add(turbulence);
    // Property animation: one of the emitter's set (or all).
    final rows = curves?.animations.length ?? 0;
    final table = _propertyTable();
    final pick = table.isEmpty ? 0 : table[rng.integer(0, table.length - 1)];
    q.animRow = rows <= 0 ? 0.5 : pick / rows + 0.5 / rows;
    _spriteFrame(q, t, life);
    _rotation(q, life);
    q
      ..life = life
      ..bounce = bounce
      ..age = age0
      ..sizeX = scale * k.scaleX * (sprite?.size.$1 ?? 1)
      ..sizeY = scale * k.scaleY * (sprite?.size.$2 ?? 1)
      ..r = color.x * intensity * 0.5
      ..g = color.y * intensity * 0.5
      ..b = color.z * intensity * 0.5
      ..a = alpha * color.w * 0.5;
    // The source particle's size, by Inherit Particle Scale:
    // own + (source · own − own) · inherit.
    if (!identical(picked, _noPick) && k.inheritParticleScale != 0) {
      final s = k.inheritParticleScale;
      q
        ..sizeX = (picked.sizeX * q.sizeX - q.sizeX) * s + q.sizeX
        ..sizeY = (picked.sizeY * q.sizeY - q.sizeY) * s + q.sizeY;
    }
    // AddParticles' pre-advance: no Particle Group force, so only v·age0;
    // the rotation is not pre-advanced.
    if (age0 > 1e-6) {
      q.position.add(
        t2
          ..setFrom(q.velocity)
          ..scale(age0),
      );
    }
    _push(q);
    return true;
  }

  /// Appends [q] to this frame's spawns.
  void _push(ParticleRecord q) {
    final n = store.count(id);
    store.reserve(id, n + 1);
    q
      ..emitter = id
      ..writeTo(
        store.f,
        store.fAt(id) + n * fWords,
        store.d,
        store.dAt(id) + n * dWords,
      );
    store.setCount(id, n + 1);
  }

  /// The particle of the spawn under way.
  // alloc: once per emitter, kept for its spawns
  final _q = ParticleRecord();

  /// A Particle shape's source particle: the source bucket's particle at
  /// round(p · (n − 1)) (shape 5) or the blend of those at floor(p · (n −
  /// 1)) and the next by its fraction (shape 6, none when the next is past
  /// the end), p the sweep's x fraction as the box shapes take it; null:
  /// none (no particles), which fails the spawn. Without a source emitter
  /// the volume point alone (as a box) (formats/s2/particles.md "Particle
  /// sources") [INF: shape 6 blends place, velocity and size linearly]
  ParticleRecord? _pick() {
    final src = source;
    if (src == null) return _noPick;
    final k = keys, sw = k.sweep.x, rr = k.randomization.x;
    final p = ucrt.fmodf(
      rng.range(0, sw) * rr + (sw * _tp) * (1 - rr) + k.sweepOffset.x,
      1,
    );
    final n = src.count;
    if (n == 0) return null;
    final x = (n - 1) * p;
    final out = _picked;
    if (k.shape == 5) {
      _into(out, src, (x + 0.5).floor());
      return out;
    }
    final i = x.floor();
    if (i + 1 >= n) return null;
    final fr = x - i, b = _pickedNext;
    _into(out, src, i);
    _into(b, src, i + 1);
    out
      ..sizeX += (b.sizeX - out.sizeX) * fr
      ..sizeY += (b.sizeY - out.sizeY) * fr;
    b.position.sub(out.position);
    out.position.addScaled(b.position, fr);
    b.velocity.sub(out.velocity);
    out.velocity.addScaled(b.velocity, fr);
    return out;
  }

  /// The place and velocity of particle [i] of [src] in the world (a
  /// local-space bucket's are its emitter's) and its size, into [out].
  static void _into(ParticleRecord out, Bucket src, int i) {
    final s = src.store, f = s.f, d = s.d;
    final fo = s.fAt(src.id) + i * fWords, dof = s.dAt(src.id) + i * dWords;
    out.position.setValues(f[fo], f[fo + 1], f[fo + 2]);
    out.velocity.setValues(f[fo + vX], f[fo + vY], f[fo + vZ]);
    final e = s.emitters[d[dof + dEmitter].toInt()]!;
    if (e.keys.localSpace) {
      e.world
        ..transform3(out.position)
        ..rotate3(out.velocity);
    }
    out
      ..sizeX = d[dof + dSizeX]
      ..sizeY = d[dof + dSizeY];
  }

  /// [_pick]'s answer without a source emitter, and its kept answers
  /// (perf: a particle per spawn).
  // alloc: once per emitter, kept for its spawns
  late final _noPick = ParticleRecord();
  // alloc: once per emitter, kept for its spawns
  late final _picked = ParticleRecord(), _pickedNext = ParticleRecord();
  // alloc: once per emitter, kept
  final _inverse = Matrix4.zero();

  /// The volume's order fraction t′ of this spawn ([_volume]).
  double _tp = 0;

  Matrix4 _lerpWorld(double f) {
    final out = _sLerped;
    for (var i = 0; i < 16; i++) {
      out.storage[i] =
          _prevWorld.storage[i] +
          (world.storage[i] - _prevWorld.storage[i]) * f;
    }
    return out;
  }

  /// The spawn volume point (local): the shape's unit point scaled and
  /// offset (formats/s2/particles.md "Spawn shapes").
  Vector3 _volume(int max) {
    final k = keys;
    final eff = k.effectScale;
    final size = _sSize, ctr = _sCentre;
    if (k.volumeSize.length2 == 0 && k.volumeOffset.length2 == 0) {
      size
        ..setFrom(k.extentMax)
        ..sub(k.extentMin)
        ..scale(0.5 * eff);
      ctr
        ..setFrom(k.extentMin)
        ..add(k.extentMax)
        ..scale(0.5 * eff);
    } else {
      size
        ..setFrom(k.volumeSize)
        ..scale(eff);
      ctr
        ..setFrom(k.volumeOffset)
        ..scale(eff);
    }
    if (k.shape != 2 && k.shape != 3) size.scale(0.5);
    final m = max.toDouble();
    final raw = rng.unit();
    final tp = ucrt.fmodf(
      (((raw * m + 0.5).floorToDouble() - _counter) * k.orderRandom +
              _counter) /
          m *
          k.stride,
      1,
    );
    _tp = tp;
    final sw = k.sweep, off = k.sweepOffset, rr = k.randomization;
    final u = _sPoint..setZero();
    final th = k.thickness;
    switch (k.shape) {
      case 2 || 3:
        final ang = _axis(0, sw.x * 2 * math.pi, off.x * 2 * math.pi);
        if (k.shape == 2) {
          final h = _axis(2, sw.z * 2, off.z * 2);
          final rad = th * ucrt.fmodf(_axis(1, sw.y, off.y), 1) + (1 - th);
          final p = ucrt.acosf(ucrt.fmodf(h, 2) - 1);
          u.setValues(
            ucrt.sinf(ang) * ucrt.sinf(p),
            ucrt.cosf(ang) * ucrt.sinf(p),
            ucrt.cosf(p),
          );
          u.scale(rad);
        } else {
          final z =
              (rng.range(0, 2 * sw.z) - 1) * rr.z +
              (2 * sw.z * tp - 1) * (1 - rr.z) +
              off.z;
          final rad = th * ucrt.fmodf(_axis(1, sw.y, off.y), 1) + (1 - th);
          u.setValues(ucrt.sinf(ang) * rad, ucrt.cosf(ang) * rad, z);
        }
      // Particle, ParticleInterpolate, Bones and BoneBoxes: three plain
      // randoms in [−1, 1], one axis pushed to a face by Thickness, no
      // sweeps. (formats/s2/particles.md "Particle sources")
      case 5 || 6 || 7 || 8:
        for (var i = 0; i < 3; i++) {
          u[i] = (rng.unit() - 0.5) * 2;
        }
        final a = rng.next() % 3;
        final s = ((rng.unit() + 0.5).floorToDouble() - 0.5) * 2;
        u[a] = (1 - th) * s + th * u[a];
      default:
        for (var i = 0; i < 3; i++) {
          u[i] = (ucrt.fmodf(_axis(i, sw[i], off[i]), 1) - 0.5) * 2;
        }
        final a = rng.next() % 3;
        final s =
            ((ucrt.fmodf(
                          rng.range(0, sw[a]) * rr[a] +
                              (sw[a] * tp) * (1 - rr[a]),
                          1,
                        ) +
                        0.5)
                    .floorToDouble() -
                0.5) *
            2;
        u[a] = (1 - th) * s + th * u[a];
    }
    _taper(u);
    return u
      ..multiply(size)
      ..add(ctr);
  }

  /// One axis of the volume point. A random share of [s] and the sweep's
  /// share of it by the order fraction are mixed by the axis's
  /// randomization, and [o] is added.
  double _axis(int i, double s, double o) {
    final rr = keys.randomization;
    return rng.range(0, s) * rr[i] + (s * _tp) * (1 - rr[i]) + o;
  }

  void _taper(Vector3 u) {
    final tp = keys.taper;
    if (tp.length2 == 0) return;
    final base = _sBase..setFrom(u);
    for (var j = 0; j < 3; j++) {
      final t = tp[j];
      if (t == 0) continue;
      final u01 = (1 + base[j]) * 0.5;
      final a = 1 - (t + 1) * 0.5 * t.abs();
      final b = 1 - (1 - t) * 0.5 * t.abs();
      final f = (a - b) * u01 + b;
      for (var o = 0; o < 3; o++) {
        if (o != j) u[o] *= f;
      }
    }
  }

  /// The spawn cone around local +Z: two draws always.
  Vector3 _cone() {
    final ax = keys.spawnAngle.x, ay = keys.spawnAngle.y;
    final a = math.max(ax, ay);
    var c = 1.0, sx = 0.0, sy = 0.0;
    if (ax >= 1e-6 || ay >= 1e-6) {
      c = ucrt.cosf(a * 0.5 * 0.017453292);
      sx = ax / a;
      sy = ay / a;
    }
    final z = rng.unit() * (1 - c) + c;
    final r = math.sqrt(1 - z * z);
    final phi = rng.unit() * 6.2831854820251465;
    final x = ucrt.cosf(phi) * r * sx, y = ucrt.sinf(phi) * r * sy;
    final l2 = x * x + y * y + z * z;
    final il = 1 / (l2 - 1e-20 >= 0 ? math.sqrt(l2) : 1);
    return _sDirection..setValues(x * il, y * il, z * il);
  }

  Vector4 _color(double t) {
    final cs = keys.colors, out = _sColor;
    if (cs.isEmpty) return out..setValues(1, 1, 1, 1);
    final n = cs.length;
    if (n == 1) return out..setFrom(cs[0]);
    final span = (n - 1) - 1e-6;
    return switch (keys.colorType) {
      2 => _lerpColor(cs, rng.range(0, span)),
      3 => out..setFrom(cs[(rng.range(0, span) + 0.5).floor().clamp(0, n - 1)]),
      4 when keys.burst > 0 => _lerpColor(cs, span * _burstFrac),
      4 || 5 => _lerpColor(cs, span * t),
      _ => out..setFrom(cs[0]),
    };
  }

  /// The colour at [x] along [cs], `cs[i] + (cs[j] - cs[i]) * (x - i)` with
  /// each step stored as the vector operators store theirs.
  static Vector4 _lerpColor(List<Vector4> cs, double x) {
    final n = cs.length;
    final i = x.floor().clamp(0, n - 1);
    final j = math.min(i + 1, n - 1);
    return _sColor
      ..setFrom(cs[j])
      ..sub(cs[i])
      ..scale(x - i)
      ..add(cs[i]);
  }

  /// The indices of the property animations that the keys ask for, made
  /// again when the keys change.
  List<int> _propertyTable() {
    final wanted = keys.propertyAnimations;
    if (identical(wanted, _propertyWanted)) return _propertyIndices;
    _propertyWanted = wanted;
    return _propertyIndices = _table(wanted, [
      for (final a in curves?.animations ?? const <CurveAnimation>[]) a.name,
    ]);
  }

  List<String>? _propertyWanted, _spriteWanted;
  List<int> _propertyIndices = const [], _spriteIndices = const [];

  /// The indices of the sprite animations that the keys ask for, made again
  /// when the keys change.
  List<int> _spriteTable(List<SpriteAnimation> runs) {
    final wanted = keys.spriteAnimations;
    if (identical(wanted, _spriteWanted)) return _spriteIndices;
    _spriteWanted = wanted;
    return _spriteIndices = _table(wanted, [for (final a in runs) a.name]);
  }

  /// The spawn's scratch. One spawn at a time uses each.
  static final _sTemp = Vector3.zero(), _sPoint = Vector3.zero();
  static final _sSize = Vector3.zero(), _sCentre = Vector3.zero();
  static final _sBase = Vector3.zero(), _sDirection = Vector3.zero();
  static final _sColor = Vector4.zero();
  static final _sLerped = Matrix4.zero();

  static List<int> _table(List<String> wanted, List<String> names) {
    if (wanted.isEmpty) return [for (var i = 0; i < names.length; i++) i];
    return [
      for (final w in wanted)
        if (names.indexOf(w) case final i when i >= 0) i,
    ];
  }

  void _spriteFrame(ParticleRecord q, double t, double life) {
    final runs = sprite?.animations ?? const <SpriteAnimation>[];
    final k = keys;
    if (k.animationType == 2) {
      final s = sprite;
      q.frameIndex = ~rng.integer(0, s == null ? 0 : s.columns * s.rows - 1);
      q.frameRate = 1;
      return;
    }
    final table = _spriteTable(runs);
    final n = table.length;
    final idx = n == 0
        ? -1
        : table[switch (k.animationSelection) {
            2 => _linear++ % n,
            3 => ((n - 1) * t + 0.5).floor(),
            4 => 0,
            _ => rng.integer(0, n - 1),
          }];
    q.frameIndex = idx < 0 ? 0 : idx;
    if (k.animationCycles > 0 && idx >= 0) {
      final frames = runs[idx].count - (k.smooth ? 1 : 0);
      q.frameRate = frames * k.animationCycles * (1 / life);
    } else {
      q.frameRate = k.animationRate;
    }
  }

  void _rotation(ParticleRecord q, double life) {
    final k = keys;
    if (k.rotation3d) {
      // The 3D path: three angles, three speeds and three directions into
      // the particle's quaternion; the plain fields keep the minimums.
      final e = Vector3.zero();
      for (var i = 0; i < 3; i++) {
        e[i] = k.rotationMin != k.rotationMax
            ? rng.range(k.rotationMin, k.rotationMax) * k.rotationScalar[i]
            : k.rotationMin * k.rotationScalar[i];
      }
      for (var i = 0; i < 3; i++) {
        if (k.rotationSpeedMin != k.rotationSpeedMax) {
          rng.range(k.rotationSpeedMin, k.rotationSpeedMax);
        }
      }
      for (var i = 0; i < 3; i++) {
        if (k.rotationRandomDir) rng.unit();
      }
      if (e.length2 != 0) q.quaternion.setEuler(e.y, e.x, e.z);
      // Particle Agent 3D Rotation: the agent's world rotation, then the
      // angles' (formats/s2/particles.md "The spawn") [INF the order].
      if (k.agent3dRotation) {
        q.quaternion.setFrom(_agentRotation * q.quaternion);
      }
      q
        ..rotation = k.rotationMin
        ..rotationSpeed = k.rotationSpeedMin;
      return;
    }
    final rot =
        (k.rotationMin != k.rotationMax
            ? rng.range(k.rotationMin, k.rotationMax)
            : k.rotationMin) *
        k.rotationScalar.x;
    var rs = k.rotationSpeedMin != k.rotationSpeedMax
        ? rng.range(k.rotationSpeedMin, k.rotationSpeedMax)
        : k.rotationSpeedMin;
    if (k.rotationRandomDir && rng.scaled(1) > 0.5) rs = -rs;
    q
      ..rotation = rot
      ..rotationSpeed = rs * k.rotationSpeedScalar.x * (1 / life);
  }

  /// The emitter's velocity turbulence: a random walk between unit
  /// directions, run every update and added to new particles only.
  void _updateTurbulence(double dtS) {
    final k = keys;
    final force = k.turbForce;
    if (force == 0) {
      turbulence.setZero();
      return;
    }
    _turbPhase += dtS * _turbRate;
    if (_turbPhase > 1) {
      _turbPhase -= _turbPhase.floorToDouble();
      _turbPrev.setFrom(_turbNext);
      _turbNext
        ..setValues(rng.unit() * 2 - 1, rng.unit() * 2 - 1, rng.unit() * 2 - 1)
        ..normalize();
      _turbRate = k.turbSpeed * (rng.unit() * 1.5 + 0.5);
      _turbMag = (rng.unit() * force - force) * k.turbForceRandom + force;
    }
    final n = (_turbPrev + (_turbNext - _turbPrev) * _turbPhase)..normalize();
    final axis = k.turbLocal
        ? world.rotated3(Vector3(0, 0, 1))
        : Vector3(0, 0, 1);
    final r = quatRotate(k.turbDirection, axis);
    turbulence
      ..setFrom(
        (n - r)
          ..scale(k.turbAngleScale)
          ..add(r),
      )
      ..normalize()
      ..scale(_turbMag);
  }
}
