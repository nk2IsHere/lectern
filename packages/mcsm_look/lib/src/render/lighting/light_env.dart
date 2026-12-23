import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../msvc_sort.dart';
import 'light_env_model.dart';

/// Light groups with a key light and light masks (bits of `EnvLight -
/// Groups`), and the groups with their own ambient light and fog.
const keyLightGroups = 8, lightGroupCount = 20;

/// The light group a draw takes from its agent's `Render EnvLight Group`:
/// eLightEnvGroup_None (-2) is none (null), and the draw has no light
/// environment; any other value clamps to 0–19, so eLightEnvGroup_Default
/// (-1) is group 0. (A material's own `LightEnv Group` key, Default unless
/// set, would take the place of the agent's; no S2 data sets one.)
/// [formats/s2/lighting.md "Light groups"]
int? lightGroup(int raw) =>
    raw == -2 ? null : raw.clamp(0, lightGroupCount - 1);

/// The light groups an agent counts in as a shadow caster: its `Render
/// EnvLight Shadow Cast Groups` with its draws' [group] added (none for
/// eLightEnvGroup_None). A light's casters are the agents whose mask meets
/// its Groups. [formats/s2/lighting.md "Light groups"]
int lightGroupMask(int? group, int shadowCastGroups) =>
    shadowCastGroups | (group == null ? 0 : 1 << group);

/// A point or spot light the frame lists, with what the list keeps beside
/// it: its sort key, its slot in BufferLightEnvData and the render views
/// whose frusta it touches.
class LightRecord {
  LightRecord(this.light, this.key, this.viewMask);
  final EnvLight light;
  final int key, viewMask;
  int slot = -1;
}

/// One frame's light environment for a scene (formats/s2/lighting.md "The
/// frame's light list", "Light groups"): the listed point and spot lights in
/// slot order, the light masks and key lights per light-env view and group,
/// and each group's ambient light, fog and Enlighten intensity.
class LightFrame {
  LightFrame._(this.mode, this.quality, this.records, this.dropped, this.views);

  /// The light-env mode (0 the High data buffer, 1 Medium) and the light
  /// quality level (0 High).
  final int mode, quality;

  /// The listed lights, slot order; `records.length` is sLightEnvCount.
  final List<LightRecord> records;

  /// Lights in view past the buffer's capacity (the exe logs them).
  final int dropped;

  /// The light-env views (one per scene view; the treasure room has one).
  final int views;

  /// Per view and group (8), the 128-bit masks of slots: every listed light
  /// in the group, and those that are not Static.
  late final List<List<Uint32List>> maskAll, maskMoving;

  /// Directional lights that are some group's key light, in the order they
  /// became one; per view and group the index of its key light or -1. The
  /// directions and the rotations are those of the look's sun where it moves
  /// the light.
  final List<EnvLight> keyLights = [];
  final List<List<double>> keyDirections = [], keyRotations = [];
  late final List<Int32List> keyOf;

  /// Per group (20): the ambient light as four RGBA spherical-harmonic
  /// coefficients (band 0, then y, z, x of band 1), its Environment and its
  /// EnvLightGroup (null when none covers the group).
  late final List<Float32List> ambient;
  late final List<Environment?> environment;
  late final List<LightGroup?> lightGroup;
}

/// Builds the frame's light environment from the scene's EnvLights, in the
/// scene's light order, its Environment and EnvLightGroup agents (also in
/// order) and the render views' frustum planes ([frustumPlanes], six
/// planes of four floats each). [skipStatic] is the frame's choice to leave
/// Static lights out of the list (set in the oracle's frames). A look moves
/// the sun with [sunHeight] and [sunTurn] ([movedSun]).
LightFrame buildLightFrame({
  required List<EnvLight> lights,
  List<Environment> environments = const [],
  List<LightGroup> lightGroups = const [],
  required List<List<double>> viewPlanes,
  int mode = 0,
  int quality = 0,
  bool skipStatic = true,
  int views = 1,
  double sunHeight = 0,
  double sunTurn = 0,
}) {
  // The list: Static (unless skipped), Stationary, then Moveable point and
  // spot lights, each in the scene's order, kept when active and inside
  // some view's frustum.
  final list = <LightRecord>[];
  for (final mobility in [if (!skipStatic) 0, 1, 2]) {
    for (final l in lights) {
      if (l.type > LightType.spot || l.mobility != mobility) continue;
      final shadowFlag = (l.internalFlags[quality] >> 1) & 1 == 1;
      if (!lightActive(
        l,
        quality,
        lightShadowed(l, shadowFlag),
        includeStatic: !skipStatic,
      )) {
        continue;
      }
      var mask = 0;
      for (var v = 0; v < viewPlanes.length; v++) {
        if (sphereInFrustum(viewPlanes[v], l.position, l.radius)) {
          mask |= 1 << v;
        }
      }
      if (mask != 0) list.add(LightRecord(l, lightSortKey(l), mask));
    }
  }
  msvcSort(list, (a, b) => a.key > b.key);
  final kept = <LightRecord>[];
  if (mode == 1) {
    // Medium: spots take slots 0–31 and points 32–63; the rest are dropped.
    var spots = 0, points = 0;
    for (final r in list) {
      if (r.light.type == LightType.spot && spots < 32) {
        r.slot = spots++;
      } else if (r.light.type == LightType.point && points < 32) {
        r.slot = 32 + points++;
      } else {
        continue;
      }
      kept.add(r);
    }
  } else {
    for (var i = 0; i < list.length; i++) {
      list[i].slot = i;
    }
    kept.addAll(list);
  }
  final cap = switch (mode) {
    0 || 2 || 3 => 128,
    1 => 64,
    _ => 0,
  };
  final dropped = kept.length > cap ? kept.length - cap : 0;
  if (dropped > 0) kept.length = cap;
  final f = LightFrame._(mode, quality, kept, dropped, views);

  f.maskAll = [
    for (var v = 0; v < views; v++)
      [for (var g = 0; g < keyLightGroups; g++) Uint32List(4)],
  ];
  f.maskMoving = [
    for (var v = 0; v < views; v++)
      [for (var g = 0; g < keyLightGroups; g++) Uint32List(4)],
  ];
  for (final r in kept) {
    final word = r.slot >> 5, bit = 1 << (r.slot & 31);
    for (var g = 0; g < keyLightGroups; g++) {
      if (r.light.groups & (1 << g) == 0) continue;
      for (var v = 0; v < views; v++) {
        f.maskAll[v][g][word] |= bit;
        if (r.light.mobility != LightMobility.static_) {
          f.maskMoving[v][g][word] |= bit;
        }
      }
    }
  }

  // Key lights: per view and group, the first active directional light in
  // the scene's order that is in the group.
  f.keyOf = [for (var v = 0; v < views; v++) Int32List(8)..fillRange(0, 8, -1)];
  for (final l in lights) {
    if (l.type != LightType.directional) continue;
    if (!lightActive(l, quality, lightShadowed(l, false))) continue;
    var index = -1;
    for (var v = 0; v < views; v++) {
      for (var g = 0; g < keyLightGroups; g++) {
        if (f.keyOf[v][g] >= 0 || l.groups & (1 << g) == 0) continue;
        if (index < 0) {
          index = f.keyLights.length;
          f.keyLights.add(l);
          final own = lightDirection(l.axisZ);
          final moves = sunHeight > 0 && l.shadowType != 0;
          final to = moves ? movedSun(own, sunHeight, sunTurn) : own;
          f.keyDirections.add(to);
          f.keyRotations.add(
            moves ? turnedRotation(l.rotation, own, to) : l.rotation,
          );
        }
        f.keyOf[v][g] = index;
      }
    }
  }

  // Ambient lights add their colour^2.2 × intensity to band 0 of each of
  // their groups; a type 4 light adds a lobe toward its direction.
  f.ambient = [for (var g = 0; g < lightGroupCount; g++) Float32List(16)];
  for (final l in lights) {
    if (l.type != LightType.ambient && l.type != LightType.ambientLobe) {
      continue;
    }
    if (!lightActive(l, quality, false)) continue;
    final gamma = ucrt.r32(2.2);
    final c = [
      for (var i = 0; i < 3; i++)
        ucrt.r32(l.intensity * ucrt.powf(l.colour[i], gamma)),
      ucrt.r32(l.intensity * l.colour[3]),
    ];
    final d = l.type == LightType.ambientLobe
        ? [for (final x in lightDirection(l.axisZ)) -x]
        : null;
    for (var g = 0; g < lightGroupCount; g++) {
      if (l.groups & (1 << g) == 0) continue;
      final sh = f.ambient[g];
      if (d == null) {
        for (var i = 0; i < 4; i++) {
          sh[i] = ucrt.r32(c[i] + sh[i]);
        }
      } else {
        _addLobe(sh, d, c, l.wrap);
      }
    }
  }

  // Each group takes the highest-priority enabled EnvLightGroup and
  // Environment covering it (the first of equal priority).
  f.lightGroup = List.filled(lightGroupCount, null);
  for (final lg in lightGroups) {
    if (!lg.enabled) continue;
    for (var g = 0; g < lightGroupCount; g++) {
      final cur = f.lightGroup[g];
      if (cur != null && lg.priority <= cur.priority) continue;
      if (lg.groups & (1 << g) != 0) f.lightGroup[g] = lg;
    }
  }
  f.environment = List.filled(lightGroupCount, null);
  for (final e in environments) {
    if (e.flags & 1 == 0 ||
        quality > 2 ||
        e.flags & (1 << (16 + quality)) == 0) {
      continue;
    }
    for (var g = 0; g < lightGroupCount; g++) {
      final cur = f.environment[g];
      if (cur != null && e.priority <= cur.priority) continue;
      if (e.groups & (1 << g) != 0) f.environment[g] = e;
    }
  }
  return f;
}

/// Whether [l] lights the frame at quality level [q]: Enabled, shown and
/// in an enabled group, a radius above 1e-6 for points and spots, some
/// light ([shadowed] stands in for it), and its LOD Active bit for the
/// level clear unless its LOD Behavior is 1 and Static lights count.
bool lightActive(
  EnvLight l,
  int q,
  bool shadowed, {
  bool includeStatic = true,
}) {
  final lum = ucrt.r32(
    ucrt.r32(ucrt.r32(l.colour[1] * _lg) + ucrt.r32(l.colour[0] * _lr)) +
        ucrt.r32(l.colour[2] * _lb),
  );
  final lit = l.intensity.abs() > 0 && l.dimmer > 0 && lum > 0;
  final sized = l.type > LightType.spot || l.radius > _minRadius;
  if (l.flags & 7 != 7 || !sized || !(lit || shadowed)) return false;
  final lod = q <= 2 && (l.flags >> (16 + q)) & 1 == 1;
  if (lod && l.lodBehavior == 0) return false;
  if (!includeStatic) {
    if (l.mobility == LightMobility.static_) return false;
    if (lod && l.lodBehavior == 1) return false;
  }
  return true;
}

/// Whether [l] casts a modulated shadow (Shadow Type 3, not Static), or
/// [flag] (the internal data's bit 1) says it counts as shadowed.
bool lightShadowed(EnvLight l, bool flag) =>
    (l.shadowType == 3 && l.mobility != LightMobility.static_) || flag;

/// The list's sort key, larger first: priority + 0x7ff clamped to 12 bits
/// and bit 15 for lights that are not Static, over the colour's luminance
/// (0.3, 0.59, 0.11) × intensity × dimmer × 255 clamped to 16 bits.
int lightSortKey(EnvLight l) {
  final p = (l.priority + 0x7ff).toSigned(32);
  final hi =
      (p > 0 ? (p < 0xfff ? p : 0xfff) : 0) |
      (l.mobility != LightMobility.static_ ? 0x8000 : 0);
  var lum = ucrt.r32(
    ucrt.r32(ucrt.r32(l.colour[1] * _lg) + ucrt.r32(l.colour[0] * _lr)) +
        ucrt.r32(l.colour[2] * _lb),
  );
  lum = ucrt.r32(ucrt.r32(lum * ucrt.r32(l.dimmer * l.intensity)) * 255);
  if (!(lum >= 0)) lum = 0;
  final lo = lum - 65535 >= 0 ? 65535 : lum.toInt();
  return (hi << 16) | lo;
}

/// Whether the sphere at [c] of radius [radius] reaches inside all six
/// [planes] (n·c + d ≥ −radius, in the exe's order of operations).
bool sphereInFrustum(List<double> planes, List<double> c, double radius) =>
    sphereInFrustumAt(planes, c[0], c[1], c[2], radius);

/// [sphereInFrustum] of the centre ([x], [y], [z]): no list per test.
bool sphereInFrustumAt(
  List<double> planes,
  double x,
  double y,
  double z,
  double radius,
) {
  for (var i = 0; i < 6; i++) {
    final p = i * 4;
    final d = ucrt.r32(
      ucrt.r32(
            ucrt.r32(ucrt.r32(y * planes[p + 1]) + ucrt.r32(x * planes[p])) +
                ucrt.r32(z * planes[p + 2]),
          ) +
          planes[p + 3],
    );
    if (!(d >= -radius)) return false;
  }
  return true;
}

/// A view's six frustum planes (left, right, bottom, top, near, far; each
/// n.x, n.y, n.z, d with n of unit length, inside positive) from its
/// row-vector view-projection matrix (16 floats, row-major, reversed depth
/// as S2's BufferCamera holds it). How the exe builds its planes is not
/// traced; these give the same answers away from the planes. [INF]
List<double> frustumPlanes(List<double> m) =>
    // Written in place: closures and a list per plane were a view's garbage
    // (perf).
    frustumPlanesInto(m, List<double>.filled(24, 0, growable: true));

/// [frustumPlanes] of [m] into the 24 numbers of [out], which it returns.
List<double> frustumPlanesInto(List<double> m, List<double> out) {
  // The matrix copied into kept doubles first: reads through the list's
  // interface boxed each value (perf: dozens of doubles per view).
  final k = _matrix..setRange(0, 16, m);
  _plane(k, out, 0, 3, 1, 0, 1);
  _plane(k, out, 4, 3, 1, 0, -1);
  _plane(k, out, 8, 3, 1, 1, 1);
  _plane(k, out, 12, 3, 1, 1, -1);
  _plane(k, out, 16, 3, 1, 2, -1);
  _plane(k, out, 20, 2, 1, -1, 0);
  return out;
}

/// Plane `sa·column a + sb·column b` of [m] (a column below 0: none),
/// normalised by its xyz length, at [o] in [out].
void _plane(
  Float64List m,
  List<double> out,
  int o,
  int a,
  double sa,
  int b,
  double sb,
) {
  final p0 = _planeAt(m, 0, a, sa, b, sb), p1 = _planeAt(m, 1, a, sa, b, sb);
  final p2 = _planeAt(m, 2, a, sa, b, sb), p3 = _planeAt(m, 3, a, sa, b, sb);
  final n = _len(p0, p1, p2);
  out
    ..[o] = ucrt.r32(p0 / n)
    ..[o + 1] = ucrt.r32(p1 / n)
    ..[o + 2] = ucrt.r32(p2 / n)
    ..[o + 3] = ucrt.r32(p3 / n);
}

final _matrix = Float64List(16);

@pragma('vm:prefer-inline')
double _planeAt(Float64List m, int i, int a, double sa, int b, double sb) =>
    (a < 0 ? 0.0 : sa * m[i * 4 + a]) + (b < 0 ? 0.0 : sb * m[i * 4 + b]);

double _len(double x, double y, double z) => ucrt.sqrtf(x * x + y * y + z * z);

// alloc-cold: a light frame made anew.
/// The direction [d] of a key light from a sun that stands [height] degrees
/// over the horizon and [turn] degrees further around than the scene's own.
List<double> movedSun(List<double> d, double height, double turn) {
  final around = math.atan2(d[2], d[0]) + turn * math.pi / 180;
  final up = height * math.pi / 180, flat = math.cos(up);
  return [flat * math.cos(around), -math.sin(up), flat * math.sin(around)];
}

/// The rotation [q] turned on the shortest way that takes the direction [from]
/// to [to], both of length 1. The shadow maps of a moved sun look along it.
List<double> turnedRotation(
  List<double> q,
  List<double> from,
  List<double> to,
) {
  var x = from[1] * to[2] - from[2] * to[1],
      y = from[2] * to[0] - from[0] * to[2],
      z = from[0] * to[1] - from[1] * to[0],
      w = 1 + from[0] * to[0] + from[1] * to[1] + from[2] * to[2];
  if (w < 1e-6) {
    // Opposite directions have no shortest way. Any level axis turns them.
    (x, y, z, w) = (-from[2], 0, from[0], 0);
    if (x * x + z * z < 1e-12) x = 1;
  }
  final n = 1 / math.sqrt(x * x + y * y + z * z + w * w);
  (x, y, z, w) = (x * n, y * n, z * n, w * n);
  final [a, b, c, d] = q;
  return [
    w * a + x * d + y * c - z * b,
    w * b - x * c + y * d + z * a,
    w * c + x * b - y * a + z * d,
    w * d - x * a - y * b - z * c,
  ];
}

/// [v] normalised as the exe normalises a light's direction: the squared
/// length summed y, x, z; below 1e-20 the vector stays as it is.
List<double> lightDirection(List<double> v) {
  final l2 = ucrt.r32(
    ucrt.r32(ucrt.r32(v[1] * v[1]) + ucrt.r32(v[0] * v[0])) +
        ucrt.r32(v[2] * v[2]),
  );
  final len = l2 - _tiny >= 0 ? ucrt.sqrtf(l2) : 1.0;
  final inv = ucrt.r32(1 / len);
  return [ucrt.r32(inv * v[0]), ucrt.r32(inv * v[1]), ucrt.r32(inv * v[2])];
}

/// Adds an ambient lobe toward [d] of colour [c] and [wrap] to the first
/// four coefficients of [sh] (band 0, then y, z, x).
void _addLobe(Float32List sh, List<double> d, List<double> c, double wrap) {
  final w0 = ucrt.r32(ucrt.r32(wrap * _half) + 1);
  final w1 = ucrt.r32(_twoThirds - ucrt.r32(wrap * _sixth));
  for (var i = 0; i < 4; i++) {
    sh[i] = ucrt.r32(ucrt.r32(ucrt.r32(c[i] * _band0) * w0) + sh[i]);
  }
  for (final (k, axis) in [(1, 1), (2, 2), (3, 0)]) {
    for (var i = 0; i < 4; i++) {
      sh[k * 4 + i] = ucrt.r32(
        ucrt.r32(ucrt.r32(ucrt.r32(c[i] * _band1) * w1) * d[axis]) +
            sh[k * 4 + i],
      );
    }
  }
}

final _lr = ucrt.r32(0.3), _lg = ucrt.r32(0.59), _lb = ucrt.r32(0.11);
const _minRadius = 9.999999974752427e-07;
const _tiny = 9.999999682655225e-21;
final _half = ucrt.r32(0.5);
final _band0 = ucrt.f32FromBits(0x3e70f0f0); // 4/17
final _band1 = ucrt.f32FromBits(0x3f34b4b4); // 12/17
final _twoThirds = ucrt.f32FromBits(0x3f2aaaab);
final _sixth = ucrt.f32FromBits(0x3e2aaaac);
