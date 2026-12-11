import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

/// The keys of a VFX group that, set away from their module default (the
/// group's "unset": −1, zero, identity), replace the same `Emitter - …` key
/// of every emitter the group owns (formats/s2/particles.md "VFX groups").
/// `Emitters - Enabled` and `Emitters - Effect Scale` are the S1 two.
const groupOverrides = [
  'Attach to Camera',
  'Constraint Length',
  'Effect Scale',
  'Fade Far End',
  'Fade Far Start',
  'Fade Near End',
  'Fade Near Start',
  'Force Linear Depth Write',
  'Geometry Camera Bias',
  'Geometry Scale',
  'Global Alpha',
  'Global Intensity',
  'Global Speed Weight',
  'Global Tint',
  'Inherit Agent Scale',
  'Lighting Enable',
  'Local Position',
  'Local Rotation',
  'Local Space',
  'Local Space affects PP Rotation',
  'Max Particles',
  'Max Particles Scale',
  'Pre Roll',
  'Render Depth Test',
  'Render Layer',
  'Soft Depth Test',
  'Spawn Burst Duration',
  'Spawn Delay',
  'Spawn Volume Offset',
  'Spawn Volume Size',
  'Teleport Threshold',
  'Time Scale',
  'Trigger Enable',
];

/// An emitter's keys as Minecraft2.exe's key callbacks store them (the
/// setters' clamps and conversions; formats/s2/particles.md "Keys"), read
/// through [value] (the agent's or the VFX entry's keys) with the 181-key
/// module's defaults.
class EmitterKeys {
  EmitterKeys(this._source) {
    _load();
  }

  Object? Function(String key) _source;

  /// Each key read so far and a copy of the value it gave.
  // alloc: once per emitter's keys
  final _readKeys = <String>[];
  // alloc: once per emitter's keys
  final _readValues = <Object?>[];

  Object? _value(String key) {
    final v = _source(key);
    _readKeys.add(key);
    _readValues.add(keyReadCopy(v));
    return v;
  }

  /// Returns true when [value] gives every key that these keys read the
  /// value it gave them, bit for bit. These keys then read through [value]
  /// from now on and hold what keys made from [value] would hold.
  bool readsSame(Object? Function(String key) value) {
    final keys = _readKeys, values = _readValues;
    for (var i = 0; i < keys.length; i++) {
      if (!sameKeyRead(values[i], value(keys[i]))) return false;
    }
    _source = value;
    return true;
  }

  /// The keys read so far, in the order of the reads.
  List<String> get readKeys => _readKeys;

  /// [readsSame] that skips each read whose entry in [unchanged] is not 0.
  /// The caller knows those reads give the value they gave.
  bool readsSameExcept(
    Object? Function(String key) value,
    Uint8List unchanged,
  ) {
    final keys = _readKeys, values = _readValues;
    for (var i = 0; i < keys.length; i++) {
      if (unchanged[i] != 0) continue;
      if (!sameKeyRead(values[i], value(keys[i]))) return false;
    }
    _source = value;
    return true;
  }

  late bool enabled, killOnDisable, preRoll, localSpace, inheritRotation;
  late bool randomizeInitial, interpolate, rotationRandomDir, faceDirection;
  late bool smooth, softDepth, lowResolution, fog, depthTest, lighting;
  late bool forceUniqueBucket, orientByRotation, agent3dRotation;
  late bool geometryRotationPP, useAgentVisibility, forceLinearDepthWrite;
  late int maxParticles, stride, maxFrom, randomSeed, alphaMode, trigger;
  late int geometry, sort, shape, colorType, animationType, animationSelection;
  late int renderLayer, layerBias, maskTest, envLightGroup;
  late double effectScale, timeScale, lifeUpdate, speedWeight, drag;
  late double dragBySpeed, globalForce, globalAlpha, globalIntensity;
  late double maxScale, rate, rateScaleMin, rateScaleMax, burst, spawnDelay;
  late double spawnDistance, respawnDelay, respawnRandom, teleport;
  late double velocityTimescale, lifeMin, lifeMax, speedMin, speedMax;
  late double scaleMin, scaleMax, scaleRandom, scaleX, scaleY;
  late double rotationMin, rotationMax, rotationSpeedMin, rotationSpeedMax;
  late double intensityMin, intensityMax, alphaMin, alphaMax, alphaRandom;
  late double inheritVelocity, thickness, orderRandom, dirFromPosition;
  late double geometryRotation, geometryScale, cameraBias, pivotX, pivotY;
  late double animationRate, animationCycles, fadeNearStart, fadeNearEnd;
  late double fadeFarStart, fadeFarEnd, cameraAngleAlpha, cameraAngleFalloff;
  late double colorCorrection, lightingContribution, alphaRef, radiusBias;
  late double turbForce, turbSpeed, turbAngleScale, turbForceRandom;
  late bool turbLocal;
  late double globalBounce, bounceMin, bounceMax;

  /// `Emitter - Particle Group` (16 hex digits; null: none): the group
  /// whose affectors its particles meet.
  late String? particleGroup;

  /// `Emitter - Spawn Volume Agent` (16 hex digits; null: unset, the
  /// emitter's own agent): whose emitter's particles the Particle spawn
  /// shapes (5, 6) spawn on and `Max Particles From` 2 counts.
  late String? volumeAgent;

  /// `Emitter - PP Inherit Particle Velocity` and `Scale`: how much of the
  /// source particle's velocity and size a Particle-shape spawn takes.
  late double inheritParticleVelocity, inheritParticleScale;

  /// `Emitter - Target Agent` (16 hex digits or a name; null: none): the
  /// agent the ToTarget spawn shape (4) spreads its particles towards.
  late String? targetAgent;
  late double linearDepthAlphaScale, linearDepthAlphaBias;
  late Vector2 spawnAngle;
  late Vector3 extentMin, extentMax, volumeSize, volumeOffset, sweep;
  late Vector3 sweepOffset, taper, randomization, acceleration;
  late Vector3 rotationScalar, rotationSpeedScalar, localPosition;
  late Quaternion localRotation, turbDirection;
  late Vector4 tint;
  late List<Vector4> colors;
  late List<String> propertyAnimations, spriteAnimations;

  /// `LOD Platform Low`'s count scale (Mid and Low apply only below the
  /// PC's render level 0, which the port runs at).
  late double lodLowCount;

  /// The `.particle` and `.sprite` files (null: none).
  late String? properties, sprite;

  /// Whether any twist key is set (it halves the spawn scale).
  late bool twist;

  static const _deg = 0.017453292;

  void _load() {
    enabled = _bool('Emitter - Enabled', true);
    killOnDisable = _bool('Emitter - Kill Particles on disable', false);
    preRoll = _bool('Emitter - Pre Roll', false);
    localSpace = _bool('Emitter - Local Space', false);
    inheritRotation = _bool('Emitter - Inherit Agent Rotation', true);
    randomizeInitial = _bool('Emitter - Spawn Randomize Initial', true);
    interpolate = _bool('Emitter - Spawn Emitter Interpolation', true);
    rotationRandomDir = _bool('Emitter - PP Rotation Random Dir', true);
    faceDirection = _bool('Emitter - PP Face Direction', false);
    smooth = _bool('Emitter - Sprite Animation Smooth', false);
    softDepth = _bool('Emitter - Soft Depth Test', false);
    lowResolution = _bool('Emitter - Low Resolution', false);
    fog = _bool('Emitter - Fog', true);
    depthTest = _bool('Emitter - Render Depth Test', true);
    lighting = _bool('Emitter - Lighting Enable', false);
    forceUniqueBucket = _bool('Emitter - Force Unique Bucket', false);
    orientByRotation = _bool('Emitter - Geometry Orient By Rotation', false);
    agent3dRotation = _bool('Emitter - Particle Agent 3D Rotation', true);
    geometryRotationPP = _bool('Emitter - Geometry Rotation PP', false);
    useAgentVisibility = _bool('Emitter - Use Agent Visibility', true);
    forceLinearDepthWrite = _bool('Emitter - Force Linear Depth Write', false);
    trigger = _enum('Emitter - Trigger Enable', 1);
    maxParticles = _num('Emitter - Max Particles', 1).toInt();
    stride = _num('Emitter - Max Particle Stride', 1).toInt();
    maxFrom = _enum('Emitter - Max Particles From', 1);
    randomSeed = _num('Emitter - Random Seed', 0).toInt();
    alphaMode = _enum('Emitter - Alpha Mode', -1);
    geometry = _enum('Emitter - Geometry Type', 1);
    sort = _enum('Emitter - Sort Mode', 2);
    shape = _enum('Emitter - Spawn Shape', 1);
    colorType = _enum('Emitter - PP Color Type', 1);
    animationType = _enum('Emitter - Sprite Animation Type', 1);
    animationSelection = _enum('Emitter - Sprite Animation Selection', 1);
    renderLayer = _num('Emitter - Render Layer', 0).toInt();
    layerBias = _num('Emitter - Render Layer Bias', 0).toInt();
    maskTest = _enum('Emitter - Mask Test', 1);
    envLightGroup = _enum('Emitter - EnvLight Group', 0);
    effectScale = _num('Emitter - Effect Scale', 1);
    // The setters: Time Scale ≥ 0, Life Update ≤ 0 stores 0, Drag ≤ 10,
    // Drag by Speed ≥ 0, Max Particles Scale ≥ 0, Rate Scale Min ≥ 1e-4,
    // lifespans ≥ 0.001, angles in radians (× 0.017453292).
    timeScale = math.max(_num('Emitter - Time Scale', 1), 0.0);
    lifeUpdate = math.max(_num('Emitter - Global Life Update', 1), 0.0);
    speedWeight = _num('Emitter - Global Speed Weight', 1);
    drag = math.min(_num('Emitter - Global Drag', 0), 10.0);
    dragBySpeed = math.max(_num('Emitter - Global Drag by Speed', 0), 0.0);
    globalForce = _num('Emitter - Global Force', 1);
    globalAlpha = _num('Emitter - Global Alpha', 1);
    globalIntensity = _num('Emitter - Global Intensity', 1);
    maxScale = math.max(_num('Emitter - Max Particles Scale', 1), 0.0);
    rate = _num('Emitter - Spawn Rate', -1);
    rateScaleMin = math.max(_num('Emitter - Spawn Rate Scale Min', 1), 1e-4);
    rateScaleMax = _num('Emitter - Spawn Rate Scale Max', 1);
    burst = _num('Emitter - Spawn Burst Duration', -1);
    spawnDelay = _num('Emitter - Spawn Delay', 0);
    spawnDistance = _num('Emitter - Spawn Distance', 0);
    respawnDelay = _num('Emitter - Respawn Delay', -1);
    respawnRandom = _num('Emitter - Respawn Delay Random Scale', 0);
    teleport = _num('Emitter - Teleport Threshold', -1);
    velocityTimescale = math.max(
      _num('Emitter - Velocity Timescale Modifier', 0),
      0.0,
    );
    lifeMin = math.max(_num('Emitter - PP Lifespan Min', 1), 0.001);
    lifeMax = math.max(_num('Emitter - PP Lifespan Max', 1), 0.001);
    speedMin = _num('Emitter - PP Speed Min', 0);
    speedMax = _num('Emitter - PP Speed Max', 0);
    scaleMin = _num('Emitter - PP Scale Min', 1);
    scaleMax = _num('Emitter - PP Scale Max', 1);
    scaleRandom = _num('Emitter - PP Scale Randomization', 1);
    scaleX = _num('Emitter - PP ScaleX', 1);
    scaleY = _num('Emitter - PP ScaleY', 1);
    rotationMin = _num('Emitter - PP Rotation Min', 0) * _deg;
    rotationMax = _num('Emitter - PP Rotation Max', 0) * _deg;
    rotationSpeedMin = _num('Emitter - PP Rotation Speed Min', 0) * _deg;
    rotationSpeedMax = _num('Emitter - PP Rotation Speed Max', 0) * _deg;
    intensityMin = _num('Emitter - PP Intensity Min', 1);
    intensityMax = _num('Emitter - PP Intensity Max', 1);
    alphaMin = _num('Emitter - PP Alpha Min', 1);
    alphaMax = _num('Emitter - PP Alpha Max', 1);
    alphaRandom = _num('Emitter - PP Alpha Randomization', 1);
    inheritVelocity = _num('Emitter - PP Inherit Velocity', 0);
    thickness = _num('Emitter - Spawn Volume Thickness', 1);
    orderRandom = _num('Emitter - Spawn Volume Order Randomization', 0);
    dirFromPosition = _num('Emitter - Spawn Direction from Position', 0);
    geometryRotation = _num('Emitter - Geometry Rotation', 0) * _deg;
    geometryScale = _num('Emitter - Geometry Scale', 1);
    cameraBias = _num('Emitter - Geometry Camera Bias', 0);
    pivotX = _num('Emitter - Geometry Pivot X', 0);
    pivotY = _num('Emitter - Geometry Pivot Y', 0);
    animationRate = _num('Emitter - Sprite Animation Rate', 10);
    animationCycles = _num('Emitter - Sprite Animation Cycles', 1);
    fadeNearStart = _num('Emitter - Fade Near Start', 1);
    fadeNearEnd = _num('Emitter - Fade Near End', 0.5);
    fadeFarStart = _num('Emitter - Fade Far Start', 299);
    fadeFarEnd = _num('Emitter - Fade Far End', 300);
    cameraAngleAlpha = _num('Emitter - Global Camera Angle Alpha', 0);
    cameraAngleFalloff = _num('Emitter - Global Camera Angle Alpha Falloff', 1);
    colorCorrection = _num('Emitter - Global Color Correction', 0);
    lightingContribution = _num(
      'Emitter - Lighting Contribution',
      1,
    ).clamp(0.0, 1.0);
    alphaRef = _num('Emitter - Alpha Ref', 0);
    radiusBias = _num('Emitter - Render Radius Bias', 0);
    turbForce = _num('Emitter - Velocity Turbulence Force', 0);
    turbSpeed = math.max(_num('Emitter - Velocity Turbulence Speed', 1), 0.001);
    turbAngleScale = _num('Emitter - Velocity Turbulence Angle Scale', 0.4);
    turbForceRandom = _num(
      'Emitter - Velocity Turbulence Force Randomization',
      0.5,
    );
    turbLocal = _bool('Emitter - Velocity Turbulence Local Space', true);
    globalBounce = _num('Emitter - Global Bounce', 1);
    bounceMin = _num('Emitter - PP Bounce Min', 1);
    bounceMax = _num('Emitter - PP Bounce Max', 1);
    particleGroup = switch (_sym(_value('Emitter - Particle Group'))) {
      final s? when s != '0000000000000000' => s,
      _ => null,
    };
    volumeAgent = switch (_sym(_value('Emitter - Spawn Volume Agent'))) {
      final s? when s != '0000000000000000' => s,
      _ => null,
    };
    inheritParticleVelocity = _num('Emitter - PP Inherit Particle Velocity', 0);
    inheritParticleScale = _num('Emitter - PP Inherit Particle Scale', 0);
    targetAgent = switch (_sym(_value('Emitter - Target Agent'))) {
      final s? when s.isNotEmpty && s != '0000000000000000' => s,
      _ => null,
    };
    final fld = _vec('Emitter - Force Linear Depth Alpha Scale Bias', [1, 0]);
    linearDepthAlphaScale = fld[0];
    linearDepthAlphaBias = fld[1];
    final angle = _vec('Emitter - Spawn Angle', [0, 0]);
    spawnAngle = Vector2(angle[0], angle[1]);
    extentMin = _vec3('Emitter - Spawn Extent Min', 0);
    extentMax = _vec3('Emitter - Spawn Extent Max', 0);
    volumeSize = _vec3('Emitter - Spawn Volume Size', 0);
    volumeOffset = _vec3('Emitter - Spawn Volume Offset', 0);
    sweep = _vec3('Emitter - Spawn Volume Sweep', 1);
    sweepOffset = _vec3('Emitter - Spawn Volume Sweep Offset', 0);
    taper = _vec3('Emitter - Spawn Volume Taper', 0);
    randomization = _vec3('Emitter - Spawn Volume Randomization', 1);
    acceleration = _vec3('Emitter - Global Acceleration', 0);
    rotationScalar = _vec3('Emitter - PP Rotation Scalar', 1);
    rotationSpeedScalar = _vec3('Emitter - PP Rotation Speed Scalar', 1);
    localPosition = _vec3('Emitter - Local Position', 0);
    localRotation = _quat('Emitter - Local Rotation');
    turbDirection = _quat('Emitter - Velocity Turbulence Direction');
    final t = _vec('Emitter - Global Tint', [1, 1, 1, 1]);
    tint = Vector4(t[0], t[1], t[2], t.length > 3 ? t[3] : 1);
    colors = [
      for (final c in _list('Emitter - PP Color'))
        if (_floats(c) case final f? when f.length >= 3)
          Vector4(f[0], f[1], f[2], f.length > 3 ? f[3] : 1),
    ];
    propertyAnimations = [
      for (final s in _list('Emitter - Property Animations')) ?_sym(s),
    ];
    spriteAnimations = [
      for (final s in _list('Emitter - Sprite Animations')) ?_sym(s),
    ];
    lodLowCount = switch (_value('Emitter - LOD Platform Low')) {
      {'mCountScale': final num n} => n.toDouble(),
      _ => 1,
    };
    properties = _handle('Emitter - Properties');
    sprite = _handle('Emitter - Sprite');
    twist = [
      'Emitter - PP Twist Min',
      'Emitter - PP Twist Max',
      'Emitter - PP Twist Speed Min',
      'Emitter - PP Twist Speed Max',
    ].any((k) => _num(k, 0) != 0);
  }

  /// Whether a spawn takes the 3D rotation path (and the vertex layout its
  /// NORMAL1): Particle Agent 3D Rotation, a quad or strip, or an oriented
  /// streak; the Geometry Type setter decides it only when the type is not
  /// the default sprite (the setter runs on a change).
  bool get rotation3d =>
      geometry != 1 &&
      (agent3dRotation ||
          geometry == 2 ||
          geometry == 4 ||
          (geometry == 3 && orientByRotation));

  /// Whether the emitter gets a bucket of its own (the bucket key holds its
  /// render object): Local Space, Force Unique Bucket, a count from
  /// something other than Max Particles, strips, or the turbulences and
  /// target lerp the fill draws per bucket.
  bool get uniqueBucket =>
      localSpace ||
      forceUniqueBucket ||
      maxFrom != 1 ||
      geometry == 4 ||
      geometry == 5 ||
      _num('Emitter - Geometry Turbulence', 0) != 0 ||
      _num('Emitter - Color Intensity Turbulence', 0) != 0 ||
      _num('Emitter - Color Alpha Turbulence', 0) != 0 ||
      _num('Emitter - Target Render Lerp', 0) != 0;

  // --- value shapes ----------------------------------------------------------

  bool _bool(String k, bool d) => switch (_value(k)) {
    final bool b => b,
    final num n => n != 0,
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

  List<double> _vec(String k, List<double> d) => _floats(_value(k)) ?? d;

  Vector3 _vec3(String k, double d) {
    final f = _vec(k, [d, d, d]);
    return Vector3(f[0], f[1], f[2]);
  }

  Quaternion _quat(String k) {
    final v = _value(k);
    if (v is Quaternion) return v.clone();
    final f = _floats(v);
    if (f == null || f.length < 4) return Quaternion.identity();
    return Quaternion(f[0], f[1], f[2], f[3]);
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
    final Quaternion q => [q.x, q.y, q.z, q.w],
    final Vector4 x => [x.x, x.y, x.z, x.w],
    final Vector3 x => [x.x, x.y, x.z],
    final Vector2 x => [x.x, x.y],
    final List<Object?> l when l.every((e) => e is num) => [
      for (final e in l) (e as num).toDouble(),
    ],
    _ => null,
  };
}

/// [v] turned by [q] as the exe turns a vector (the rotation matrix of
/// [q]; vector_math's `Quaternion.rotated` turns by the inverse).
Vector3 quatRotate(Quaternion q, Vector3 v) =>
    Matrix4.compose(Vector3.zero(), q, Vector3.all(1)).rotated3(v);

/// [entry]'s keys under its VFX [group]: each [groupOverrides] key the
/// group sets away from its module default replaces the entry's
/// `Emitter - …` key, and `Emitters - Enabled` gates the entry's own
/// Enabled (the group's callbacks fire after the emitters' own).
Object? Function(String key) groupKeysOf(
  Object? Function(String key) entry,
  Object? Function(String key) group,
  Object? Function(String key) groupDefaults,
) {
  final over = <String, Object?>{};
  for (final (groupKey, entryKey) in _groupKeyNames) {
    final v = group(groupKey);
    if (v == null || _same(v, groupDefaults(groupKey))) continue;
    over[entryKey] = v;
  }
  final on = group('Emitters - Enabled');
  if (on is bool) over['Emitter - Enabled'] = on;
  return (key) => over.containsKey(key) ? over[key] : entry(key);
}

/// The key of a VFX group whose value [groupKeysOf] and [nestedGroupKeys]
/// give in place of emitter key [key], or null for a key that no group key
/// replaces.
String? groupKeyOf(String key) => _groupKeyOf[key];

final _groupKeyOf = {
  for (final k in [...groupOverrides, 'Enabled'])
    'Emitter - $k': 'Emitters - $k',
};

/// Each [groupOverrides] key's name on a group and on an emitter, made
/// once: the step asks for them per emitter entry and frame.
final _groupKeyNames = [
  for (final k in groupOverrides) ('Emitters - $k', 'Emitter - $k'),
];

/// A nested group's keys (`VFX Group Properties`) under its owner group
/// [owner]: each `Emitters - …` key of [groupOverrides] (and `Emitters -
/// Enabled`) the owner sets away from its module default replaces the
/// nested group's, as the owner's setters push them on to the groups it
/// owns (Trigger Enable traced; the others [INF]).
Object? Function(String key) nestedGroupKeys(
  Object? Function(String key) nested,
  Object? Function(String key) owner,
  Object? Function(String key) groupDefaults,
) {
  final over = <String, Object?>{};
  for (final k in [...groupOverrides, 'Enabled']) {
    final v = owner('Emitters - $k');
    if (v == null || _same(v, groupDefaults('Emitters - $k'))) continue;
    over['Emitters - $k'] = v;
  }
  return (key) => over.containsKey(key) ? over[key] : nested(key);
}

bool _same(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a case {'mVal': final num x}) {
    if (b case {'mVal': final num y}) return x == y;
  }
  final fa = EmitterKeys._floats(a), fb = EmitterKeys._floats(b);
  if (fa != null && fb != null) {
    if (fa.length != fb.length) return false;
    for (var i = 0; i < fa.length; i++) {
      if (fa[i] != fb[i]) return false;
    }
    return true;
  }
  return a == b;
}

// alloc-cold: once per key that a new emitter's keys read.
/// A copy of a key's value [v] that [sameKeyRead] compares with a later
/// value. A value of another kind compares as changed.
Object? keyReadCopy(Object? v) => switch (v) {
  null || bool() || String() || num() => v,
  final Quaternion q => _KeyFloats(0, [q.x, q.y, q.z, q.w]),
  final Vector4 x => _KeyFloats(1, [x.x, x.y, x.z, x.w]),
  final Vector3 x => _KeyFloats(2, [x.x, x.y, x.z]),
  final Vector2 x => _KeyFloats(3, [x.x, x.y]),
  final List<Object?> l => [for (final e in l) keyReadCopy(e)],
  final Map<Object?, Object?> m => _KeyMap(
    [...m.keys],
    [for (final k in m.keys) keyReadCopy(m[k])],
  ),
  _ => _changed,
};

/// Whether [v] is the value that [copy] ([keyReadCopy]) was made from:
/// numbers of the same type and bits, the same strings and bools, vectors
/// of the same type and floats, lists and maps of such values.
bool sameKeyRead(Object? copy, Object? v) => switch (copy) {
  null => v == null,
  final bool b => v is bool && v == b,
  final String x => v is String && v == x,
  final int i => v is int && v == i,
  final double d => v is double && v == d && v.isNegative == d.isNegative,
  final _KeyFloats f => f.same(v),
  final List<Object?> l => v is List<Object?> && _sameList(l, v),
  final _KeyMap m => v is Map<Object?, Object?> && m.same(v),
  _ => false,
};

bool _sameList(List<Object?> copy, List<Object?> v) {
  if (copy.length != v.length) return false;
  for (var i = 0; i < copy.length; i++) {
    if (!sameKeyRead(copy[i], v[i])) return false;
  }
  return true;
}

/// A map value's keys and the copies of their values.
final class _KeyMap {
  const _KeyMap(this.keys, this.values);
  final List<Object?> keys, values;

  bool same(Map<Object?, Object?> v) {
    if (keys.length != v.length) return false;
    for (var i = 0; i < keys.length; i++) {
      final k = keys[i];
      if (!v.containsKey(k) || !sameKeyRead(values[i], v[k])) return false;
    }
    return true;
  }
}

/// A vector value's kind and floats.
final class _KeyFloats {
  const _KeyFloats(this.kind, this.floats);
  final int kind;
  final List<double> floats;

  bool same(Object? v) {
    final Float32List f;
    if (v is Quaternion && kind == 0) {
      f = v.storage;
    } else if (v is Vector4 && kind == 1) {
      f = v.storage;
    } else if (v is Vector3 && kind == 2) {
      f = v.storage;
    } else if (v is Vector2 && kind == 3) {
      f = v.storage;
    } else {
      return false;
    }
    if (f.length != floats.length) return false;
    for (var i = 0; i < floats.length; i++) {
      final a = floats[i], b = f[i];
      if (a != b || a.isNegative != b.isNegative) return false;
    }
    return true;
  }
}

/// A value that compares as changed.
final _changed = Object();
