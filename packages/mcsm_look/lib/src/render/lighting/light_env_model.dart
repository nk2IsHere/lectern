import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';

/// EnvLight types (`EnvLight - Type`).
abstract final class LightType {
  static const point = 0, spot = 1, directional = 2, ambient = 3;

  /// The type whose ambient light has a direction (spherical-harmonic lobe).
  static const ambientLobe = 4;
}

/// `EnvLight - Mobility`.
abstract final class LightMobility {
  static const static_ = 0, stationary = 1, moveable = 2;
}

/// An EnvLight as the exe's light block holds it (formats/s2/lighting.md
/// "The light block"): its keys, in float32, and its world frame.
class EnvLight {
  EnvLight({
    required this.name,
    this.type = LightType.point,
    this.mobility = LightMobility.stationary,
    this.shadowType = 0,
    this.shadowQuality = 0,
    this.lodBehavior = 0,
    required this.position,
    this.rotation = const [0, 0, 0, 1],
    required this.axisX,
    required this.axisY,
    required this.axisZ,
    this.colour = const [1, 1, 1, 1],
    this.intensity = 1,
    this.dimmer = 1,
    this.diffuse = 1,
    this.specular = 1,
    this.nprBanding = 0,
    this.nprThresholds = const [0.1, 0.3, 0.6],
    this.wrap = 0,
    this.radius = 1,
    this.opacity = 0,
    this.falloff = 2,
    this.innerAngle = 0,
    this.outerAngle = 0,
    this.shadowModulated = 1,
    this.shadowSoftness = 0,
    this.shadowNearClip = 0.2,
    this.shadowDepthBias = 0,
    this.priority = 0,
    this.groups = 1,
    this.flags = 7,
    this.hbao = 0,
    this.enlighten = 1,
    this.shadowLayers = const [-1, -1, -1],
    this.internalFlags = const [0, 0, 0],
  });

  /// Moves with each [moveTo]: a keep that holds a light compares it, the
  /// light being the same object before and after.
  int version = 0;

  /// [fromKeys]' placement again for a light made by it whose keys hold
  /// ([key] the same values): its position, rotation and axes refilled in
  /// place, [version] moved (perf: a light, its lists and boxed doubles
  /// per moving light a frame).
  void moveTo(KeyValue key, List<double> position, List<double> rotation) {
    final q = _moveQ;
    for (var i = 0; i < 4; i++) {
      q[i] = ucrt.r32(rotation[i]);
    }
    final p = this.position;
    for (var i = 0; i < 3; i++) {
      p[i] = ucrt.r32(position[i]);
    }
    final local = key('EnvLight - Local Position');
    if (local is List && local.length >= 3) {
      final o = quatRotate(q, [
        for (var i = 0; i < 3; i++) ucrt.r32(_d(local[i])),
      ]);
      for (var i = 0; i < 3; i++) {
        p[i] = ucrt.r32(p[i] + o[i]);
      }
    }
    final lq = key('EnvLight - Local Rotation');
    final world = lq is List && lq.length >= 4
        ? _mul(q, [for (var i = 0; i < 4; i++) ucrt.r32(_d(lq[i]))])
        : q;
    final r = this.rotation;
    for (var i = 0; i < 4; i++) {
      r[i] = world[i];
    }
    quatRotateInto(world, 1, 0, 0, axisX);
    quatRotateInto(world, 0, 1, 0, axisY);
    quatRotateInto(world, 0, 0, 1, axisZ);
    version++;
  }

  static final _moveQ = Float64List(4);

  /// The light from its agent's keys and world frame ([position], and
  /// [rotation] as a quaternion x, y, z, w, the agent node's, as floats);
  /// [visible] is the agent's Runtime: Visible. The light's own Local
  /// Position and Rotation are composed onto the frame. [INF]
  factory EnvLight.fromKeys(
    String name,
    KeyValue key, {
    required List<double> position,
    required List<double> rotation,
    bool visible = true,
  }) {
    double f(String k, double d) => ucrt.r32(_num(key('EnvLight - $k'), d));
    bool b(String k) => key('EnvLight - $k') != false;
    final q = [for (final x in rotation) ucrt.r32(x)];
    final local = key('EnvLight - Local Position');
    final p = [for (final x in position) ucrt.r32(x)];
    if (local is List && local.length >= 3) {
      final o = quatRotate(q, [
        for (var i = 0; i < 3; i++) ucrt.r32(_d(local[i])),
      ]);
      for (var i = 0; i < 3; i++) {
        p[i] = ucrt.r32(p[i] + o[i]);
      }
    }
    final lq = key('EnvLight - Local Rotation');
    final world = lq is List && lq.length >= 4
        ? _mul(q, [for (var i = 0; i < 4; i++) ucrt.r32(_d(lq[i]))])
        : q;
    final internal = key('__T3LightEnvInternalData__');
    final layers = [-1, -1, -1];
    final iflags = [0, 0, 0];
    if (internal is Map) {
      for (var qi = 0; qi < 3; qi++) {
        if (internal['mEntryForQuality[$qi]'] case final Map e) {
          layers[qi] = _num(e['mShadowLayer'], -1).toInt().toSigned(32);
          iflags[qi] = _num(e['mFlags'], 0).toInt();
        }
      }
    }
    final nt = key('EnvLight - NPR Band Thresholds');
    return EnvLight(
      name: name,
      type: _enum(key('EnvLight - Type'), 0),
      mobility: _enum(key('EnvLight - Mobility'), 1),
      shadowType: _enum(key('EnvLight - Shadow Type'), 0),
      shadowQuality: _enum(key('EnvLight - Shadow Quality'), 0),
      lodBehavior: _enum(key('EnvLight - LOD Behavior'), 0),
      position: p,
      rotation: world,
      axisX: quatRotate(world, const [1, 0, 0]),
      axisY: quatRotate(world, const [0, 1, 0]),
      axisZ: quatRotate(world, const [0, 0, 1]),
      colour: _colour(key('EnvLight - Color')),
      intensity: f('Intensity', 1),
      dimmer: f('Intensity Dimmer', 1),
      diffuse: f('Intensity Diffuse', 1),
      specular: f('Intensity Specular', 1),
      nprBanding: f('NPR Banding', 0),
      nprThresholds: nt is List && nt.length >= 3
          ? [for (var i = 0; i < 3; i++) ucrt.r32(_d(nt[i]))]
          : const [0.1, 0.3, 0.6],
      wrap: f('Wrap', 0),
      radius: f('Radius', 1),
      opacity: f('Opacity', 0),
      falloff: f('Distance Falloff', 2),
      innerAngle: spotAngle(f('Spot Angle Inner', 5)),
      outerAngle: spotAngle(f('Spot Angle Outer', 45)),
      shadowModulated: f('Shadow Modulated Intensity', 1),
      shadowSoftness: f('Shadow Softness', 0),
      shadowNearClip: f('Shadow Near Clip', 0.2),
      shadowDepthBias: f('Shadow Depth Bias', 0),
      priority: _num(key('EnvLight - Priority'), 0).toInt().toSigned(32),
      groups: _flags(key('EnvLight - Groups'), 1),
      flags:
          (b('Enabled') ? 1 : 0) |
          (visible ? 2 : 0) |
          (b('Enabled Group') ? 4 : 0) |
          (_flags(key('EnvLight - LOD Active'), 0) & 0x70000),
      hbao: _enum(key('EnvLight - HBAO Participation Type'), 0),
      enlighten: f('Enlighten Intensity', 1),
      shadowLayers: layers,
      internalFlags: iflags,
    );
  }

  final String name;
  final int type, mobility, shadowType, lodBehavior;

  /// The share of its shadow that does not show, while the shadow of a look's
  /// lamp comes or goes.
  double get shadowOpen => 0;

  /// `EnvLight - Shadow Quality` (0 low, 1 medium, 2 high), which sets a
  /// key light's cascade count and split (formats/s2/lighting.md "The key
  /// light's cascades").
  final int shadowQuality;

  /// The world rotation (quaternion x, y, z, w, float32): the agent node's
  /// with the light's Local Rotation composed on.
  final List<double> rotation;

  /// World position, and the light's world X, Y and Z axes (its rotation
  /// applied to the unit axes, [quatRotate]; the exe normalises directions
  /// itself).
  final List<double> position, axisX, axisY, axisZ;

  /// `EnvLight - Color` as stored (RGBA, not linear).
  final List<double> colour;
  final double intensity, dimmer, diffuse, specular, nprBanding;

  /// The way from [position] to one end of a column of light, whose other end is
  /// as far on the other side, or null for a light of the game. A look's column
  /// shines up to [columnReach] away from it. [radius] holds all of its light.
  List<double>? get column => null;
  double get columnReach => 0;
  final List<double> nprThresholds;
  final double wrap, radius, opacity, falloff;

  /// Spot cone angles in radians, as the setters store them ([spotAngle]).
  final double innerAngle, outerAngle;
  final double shadowModulated, shadowNearClip, shadowDepthBias;

  /// `EnvLight - Shadow Softness` (block +0x90), the cascades' softness.
  final double shadowSoftness;
  final int priority, groups;

  /// Bit 0 Enabled, bit 1 the agent's Runtime: Visible, bit 2 Enabled
  /// Group, bits 16–18 `EnvLight - LOD Active`.
  final int flags;

  /// `EnvLight - HBAO Participation Type`.
  final int hbao;
  final double enlighten;

  /// `__T3LightEnvInternalData__` per quality level: the stationary shadow
  /// layer (-1 none) and the flags (bit 0 baked into the lightmaps, bit 1
  /// lets an unlit light count as active).
  final List<int> shadowLayers, internalFlags;
}

/// A spot angle as the light's setters store it: degrees clamped to
/// [0.1, 179], in radians (formats/s2/enlighten.md "Light gather").
double spotAngle(double degrees) {
  final d = ucrt.r32(degrees);
  final c = d - _minAngle >= 0 ? d : _minAngle;
  return ucrt.r32((c - _maxAngle >= 0 ? _maxAngle : c) * _degToRad);
}

final _minAngle = ucrt.r32(0.1), _maxAngle = ucrt.r32(179);
final _degToRad = ucrt.r32(0.0174532924);

/// An Environment agent's fog (`Env - …` keys), as one light group's state
/// takes it (formats/s2/lighting.md "Light groups").
class Environment {
  const Environment({
    this.priority = 0,
    this.fogColour = const [1, 1, 1, 1],
    this.fogStart = 0,
    this.fogMaxOpacity = 1,
    this.fogDensity = 1,
    this.fogHeightFalloff = 1,
    this.fogHeight = 0,
    this.groups = 1,
    this.flags = 0x70003,
  });

  /// The fog of an agent with the keys [key], whose colour [tint] changes in
  /// place.
  factory Environment.fromKeys(
    KeyValue key, {
    void Function(List<double> rgb)? tint,
  }) {
    final own = [..._colour(key('Env - Fog Color'))];
    tint?.call(own);
    double f(String k, double d) => ucrt.r32(_num(key('Env - $k'), d));
    bool b(String k) => key('Env - $k') != false;
    return Environment(
      priority: _num(key('Env - Priority'), 0).toInt().toSigned(32),
      fogColour: own,
      fogStart: f('Fog Start Distance', 0),
      fogMaxOpacity: f('Fog Max Opacity', 1),
      fogDensity: f('Fog Density', 1),
      fogHeightFalloff: f('Fog Height Falloff', 1),
      fogHeight: f('Fog Height', 0),
      groups: _flags(key('Env - Groups'), 1),
      flags:
          (b('Enabled') ? 1 : 0) |
          (key('Env - Fog Enabled') == true ? 2 : 0) |
          (b('Enabled on High') ? 1 << 16 : 0) |
          (b('Enabled on Medium') ? 1 << 17 : 0) |
          (b('Enabled on Low') ? 1 << 18 : 0),
    );
  }

  final int priority;
  final List<double> fogColour;
  final double fogStart, fogMaxOpacity, fogDensity, fogHeightFalloff;
  final double fogHeight;
  final int groups;

  /// Bit 0 Env - Enabled, bit 1 Fog Enabled, bits 16–18 enabled at quality
  /// levels 0–2 (High, Medium, Low).
  final int flags;
}

/// An EnvLightGroup agent (`EnvLightGroup - …` keys).
class LightGroup {
  const LightGroup({
    this.priority = 0,
    this.enlighten = 1,
    this.groups = 1,
    this.enabled = true,
  });

  factory LightGroup.fromKeys(KeyValue key) => LightGroup(
    priority: _num(key('EnvLightGroup - Priority'), 0).toInt().toSigned(32),
    enlighten: ucrt.r32(_num(key('EnvLightGroup - Enlighten Intensity'), 1)),
    groups: _flags(key('EnvLightGroup - Groups'), 1),
    enabled: key('EnvLightGroup - Enabled') != false,
  );

  final int priority;
  final double enlighten;
  final int groups;
  final bool enabled;
}

double _d(Object? v) => v is num ? v.toDouble() : 0;

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

int _enum(Object? v, int fallback) => switch (v) {
  {'mVal': final num n} => n.toInt(),
  final num n => n.toInt(),
  _ => fallback,
};

int _flags(Object? v, int fallback) => switch (v) {
  {'mFlags': final num n} => n.toInt(),
  final num n => n.toInt(),
  _ => fallback,
};

List<double> _colour(Object? c) => [
  for (var i = 0; i < 4; i++)
    ucrt.r32(switch (c) {
      final List l when l.length > i => _d(l[i]),
      final Map m => _num(m[const ['r', 'g', 'b', 'a'][i]], 1),
      _ => 1.0,
    }),
];

/// [v] turned by the quaternion [q] (x, y, z, w) in float32, in the exe's
/// order: t = 2 (q × v), v + w t + q × t.
List<double> quatRotate(List<double> q, List<double> v) {
  final (qx, qy, qz, qw) = (q[0], q[1], q[2], q[3]);
  final two = 2.0;
  final tx = ucrt.r32(
    ucrt.r32(ucrt.r32(v[2] * qy) - ucrt.r32(v[1] * qz)) * two,
  );
  final ty = ucrt.r32(
    ucrt.r32(ucrt.r32(v[0] * qz) - ucrt.r32(v[2] * qx)) * two,
  );
  final tz = ucrt.r32(
    ucrt.r32(ucrt.r32(v[1] * qx) - ucrt.r32(v[0] * qy)) * two,
  );
  return [
    ucrt.r32(
      ucrt.r32(ucrt.r32(tz * qy) - ucrt.r32(ty * qz)) +
          ucrt.r32(ucrt.r32(tx * qw) + v[0]),
    ),
    ucrt.r32(
      ucrt.r32(ucrt.r32(tx * qz) - ucrt.r32(tz * qx)) +
          ucrt.r32(ucrt.r32(ty * qw) + v[1]),
    ),
    ucrt.r32(
      ucrt.r32(ucrt.r32(ty * qx) - ucrt.r32(tx * qy)) +
          ucrt.r32(ucrt.r32(tz * qw) + v[2]),
    ),
  ];
}

/// [quatRotate] of (vx, vy, vz) into [out], without the lists.
void quatRotateInto(
  List<double> q,
  double vx,
  double vy,
  double vz,
  List<double> out,
) {
  final qx = q[0], qy = q[1], qz = q[2], qw = q[3];
  const two = 2.0;
  final tx = ucrt.r32(ucrt.r32(ucrt.r32(vz * qy) - ucrt.r32(vy * qz)) * two);
  final ty = ucrt.r32(ucrt.r32(ucrt.r32(vx * qz) - ucrt.r32(vz * qx)) * two);
  final tz = ucrt.r32(ucrt.r32(ucrt.r32(vy * qx) - ucrt.r32(vx * qy)) * two);
  out
    ..[0] = ucrt.r32(
      ucrt.r32(ucrt.r32(tz * qy) - ucrt.r32(ty * qz)) +
          ucrt.r32(ucrt.r32(tx * qw) + vx),
    )
    ..[1] = ucrt.r32(
      ucrt.r32(ucrt.r32(tx * qz) - ucrt.r32(tz * qx)) +
          ucrt.r32(ucrt.r32(ty * qw) + vy),
    )
    ..[2] = ucrt.r32(
      ucrt.r32(ucrt.r32(ty * qx) - ucrt.r32(tx * qy)) +
          ucrt.r32(ucrt.r32(tz * qw) + vz),
    );
}

/// The quaternion product a ⊗ b in float32.
List<double> _mul(List<double> a, List<double> b) {
  return [
    ucrt.r32(a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1]),
    ucrt.r32(a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0]),
    ucrt.r32(a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3]),
    ucrt.r32(a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]),
  ];
}
