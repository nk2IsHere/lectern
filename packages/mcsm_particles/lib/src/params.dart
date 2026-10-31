import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// `EnumParticleGeometryType` [EXE 0x5cc540].
enum ParticleGeometry { sprite, quad, streak }

/// `EnumParticleSortMode` [EXE 0x5cc370].
enum ParticleSort { none, byDistance, youngestFirst, oldestFirst }

/// `EnumEmitterSpawnShape`.
enum SpawnShape { box, sphere, cylinder }

/// `EnumEmitterColorType`.
enum ColorType { constant, randomLerp, randomDiscrete, burstLifeLerp }

/// An emitter's `module_particleemitter.prop` keys (REPORT-particles §2.1),
/// read through [value] (the agent's runtime value, its scene keys, then its
/// props) and falling back to the module's own defaults. Values are the
/// slice's JSON shapes or vector_math vectors.
class EmitterParams {
  EmitterParams._(this._value);

  factory EmitterParams.read(Object? Function(String key) value) =>
      EmitterParams._(value).._load();

  final Object? Function(String key) _value;

  late bool enabled, killOnDisable, preRoll, randomizeInitial, localSpace;
  late bool rotationRandomDir, faceDirection, animationSmooth, softDepthTest;
  late int maxParticles, alphaMode;
  late ParticleGeometry geometry;
  late ParticleSort sort;
  late SpawnShape shape;
  late ColorType colorType;
  late double effectScale, timeScale, lifeUpdate, speedWeight, drag;
  late double geometryRotation, pivotX, pivotY;
  late double rate, burst, teleportThreshold, inheritVelocity, scaleBySpeed;
  late double dirFromPosition, thickness;
  late double fadeNearStart, fadeNearEnd, fadeFarStart, fadeFarEnd;
  late double globalAlpha, cameraAngleAlpha;
  late double animationRate, animationCycles;
  late double scaleX, scaleY;
  late (double, double) life, scale, speed, rotation, rotationSpeed;
  late (double, double) intensity, alpha, spawnAngle;
  late Vector3 extentMin, extentMax, volumeSize, volumeOffset, sweep;
  late Vector3 randomization, acceleration, rotationScalar;
  late Vector3 rotationSpeedScalar;
  late Vector4 tint;
  late List<Vector4> colors;
  late List<String> propertyAnimations, spriteAnimations;

  /// The `.particle` and `.sprite` files (null: none).
  late String? properties, sprite;

  void _load() {
    enabled = _bool('Emitter - Enabled', true);
    killOnDisable = _bool('Emitter - Kill Particles on disable', false);
    preRoll = _bool('Emitter - Pre Roll', false);
    randomizeInitial = _bool('Emitter - Spawn Randomize Initial', true);
    localSpace = _bool('Emitter - Local Space', false);
    rotationRandomDir = _bool('Emitter - PP Rotation Random Dir', true);
    faceDirection = _bool('Emitter - PP Face Direction', false);
    animationSmooth = _bool('Emitter - Sprite Animation Smooth', false);
    // Emitter +0x8b, a bucket-key field; the draw takes SOFT_DEPTH_TEST
    // (0x99dd80): its alpha fades by the opaque depth behind it.
    softDepthTest = _bool('Emitter - Soft Depth Test', false);
    maxParticles = _num('Emitter - Max Particles', 1).toInt();
    alphaMode = _enum('Emitter - Alpha Mode', -1);
    geometry = switch (_enum('Emitter - Geometry Type', 1)) {
      2 => ParticleGeometry.quad,
      3 => ParticleGeometry.streak,
      _ => ParticleGeometry.sprite,
    };
    sort = switch (_enum('Emitter - Sort Mode', 2)) {
      1 => ParticleSort.none,
      3 => ParticleSort.youngestFirst,
      4 => ParticleSort.oldestFirst,
      _ => ParticleSort.byDistance,
    };
    shape = switch (_enum('Emitter - Spawn Shape', 1)) {
      2 => SpawnShape.sphere,
      3 => SpawnShape.cylinder,
      _ => SpawnShape.box,
    };
    colorType = switch (_enum('Emitter - PP Color Type', 1)) {
      2 => ColorType.randomLerp,
      3 => ColorType.randomDiscrete,
      4 => ColorType.burstLifeLerp,
      _ => ColorType.constant,
    };
    effectScale = _num('Emitter - Effect Scale', 1);
    timeScale = _num('Emitter - Time Scale', 1);
    lifeUpdate = _num('Emitter - Global Life Update', 1);
    speedWeight = _num('Emitter - Global Speed Weight', 1);
    drag = _num('Emitter - Global Drag', 0);
    // The setter stores radians (× π/180) [EXE 0x7f147b].
    geometryRotation = _num('Emitter - Geometry Rotation', 0) * math.pi / 180;
    pivotX = _num('Emitter - Geometry Pivot X', 0);
    pivotY = _num('Emitter - Geometry Pivot Y', 0);
    rate = _num('Emitter - Spawn Rate', -1);
    burst = _num('Emitter - Spawn Burst Duration', -1);
    teleportThreshold = _num('Emitter - Teleport Threshold', -1);
    inheritVelocity = _num('Emitter - PP Inherit Velocity', 0);
    scaleBySpeed = _num('Emitter - PP Scale By Speed', 0);
    dirFromPosition = _num('Emitter - Spawn Direction from Position', 0);
    thickness = _num('Emitter - Spawn Volume Thickness', 1);
    fadeNearStart = _num('Emitter - Fade Near Start', 1);
    fadeNearEnd = _num('Emitter - Fade Near End', 0.5);
    fadeFarStart = _num('Emitter - Fade Far Start', 299);
    fadeFarEnd = _num('Emitter - Fade Far End', 300);
    globalAlpha = _num('Emitter - Global Alpha', 1);
    cameraAngleAlpha = _num('Emitter - Global Camera Angle Alpha', 0);
    animationRate = _num('Emitter - Sprite Animation Rate', 10);
    animationCycles = _num('Emitter - Sprite Animation Cycles', 0);
    scaleX = _num('Emitter - PP ScaleX', 1);
    scaleY = _num('Emitter - PP ScaleY', 1);
    life = _range('Emitter - PP Lifespan', 1, 1);
    scale = _range('Emitter - PP Scale', 1, 1);
    speed = _range('Emitter - PP Speed', 0, 0);
    rotation = _range('Emitter - PP Rotation', 0, 0);
    rotationSpeed = _range('Emitter - PP Rotation Speed', 0, 0);
    intensity = _range('Emitter - PP Intensity', 1, 1);
    alpha = _range('Emitter - PP Alpha', 1, 1);
    final angle = _vec('Emitter - Spawn Angle', [0, 0]);
    spawnAngle = (angle[0], angle[1]);
    extentMin = _vec3('Emitter - Spawn Extent Min', 0);
    extentMax = _vec3('Emitter - Spawn Extent Max', 0);
    volumeSize = _vec3('Emitter - Spawn Volume Size', 0);
    volumeOffset = _vec3('Emitter - Spawn Volume Offset', 0);
    sweep = _vec3('Emitter - Spawn Volume Sweep', 1);
    randomization = _vec3('Emitter - Spawn Volume Randomization', 1);
    acceleration = _vec3('Emitter - Global Acceleration', 0);
    rotationScalar = _vec3('Emitter - PP Rotation Scalar', 1);
    rotationSpeedScalar = _vec3('Emitter - PP Rotation Speed Scalar', 1);
    final t = _vec('Emitter - Global Tint', [1, 1, 1, 1]);
    tint = Vector4(t[0], t[1], t[2], t.length > 3 ? t[3] : 1);
    colors = [
      for (final c in _list('Emitter - PP Color'))
        if (_floats(c) case final f? when f.length >= 3)
          Vector4(f[0], f[1], f[2], f.length > 3 ? f[3] : 1),
    ];
    // BurstLife_Lerp walks the set in order (std::set<Color> is sorted).
    propertyAnimations = [
      for (final s in _list('Emitter - Property Animations')) ?_sym(s),
    ];
    spriteAnimations = [
      for (final s in _list('Emitter - Sprite Animations')) ?_sym(s),
    ];
    properties = _handle('Emitter - Properties');
    sprite = _handle('Emitter - Sprite');
  }

  /// Particles per second and the pool (REPORT-particles §2.4 step 4,
  /// [EXE 0x7f2156–0x7f21e9]): an automatic rate spreads Max over the
  /// longest life (or the burst); an explicit rate ignores Max.
  double get spawnRate {
    final lifeMax = life.$2;
    if (maxParticles > 0 && rate < 0) {
      return burst > 0 && lifeMax > burst
          ? maxParticles / burst
          : maxParticles / lifeMax * lifeUpdate;
    }
    if (rate > 0) return rate * lifeUpdate;
    return 0;
  }

  /// Whether the rate is the automatic one (Max over the life).
  bool get automatic => maxParticles > 0 && rate < 0;

  int get pool {
    if (automatic) return maxParticles;
    if (rate > 0) return (life.$2 * spawnRate).truncate();
    return 0;
  }

  // --- value shapes ----------------------------------------------------------

  bool _bool(String k, bool d) => switch (_value(k)) {
    final bool b => b,
    _ => d,
  };

  double _num(String k, double d) => switch (_value(k)) {
    final num n => n.toDouble(),
    _ => d,
  };

  int _enum(String k, int d) => switch (_value(k)) {
    {'mVal': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => d,
  };

  (double, double) _range(String k, double dMin, double dMax) =>
      (_num('$k Min', dMin), _num('$k Max', dMax));

  List<double> _vec(String k, List<double> d) => _floats(_value(k)) ?? d;

  Vector3 _vec3(String k, double d) {
    final f = _vec(k, [d, d, d]);
    return Vector3(f[0], f[1], f[2]);
  }

  List<Object?> _list(String k) => switch (_value(k)) {
    final List<Object?> l => l,
    final Iterable<Object?> s => s.toList(),
    _ => const [],
  };

  String? _handle(String k) => switch (_value(k)) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  static String? _sym(Object? v) => switch (v) {
    {r'$sym': final String s} => s,
    final String s => s,
    _ => null,
  };

  static List<double>? _floats(Object? v) => switch (v) {
    final Vector4 x => [x.x, x.y, x.z, x.w],
    final Vector3 x => [x.x, x.y, x.z],
    final Vector2 x => [x.x, x.y],
    final List<Object?> l when l.every((e) => e is num) => [
      for (final e in l) (e as num).toDouble(),
    ],
    _ => null,
  };
}
