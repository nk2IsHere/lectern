import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'light_env_model.dart';
import 'msvc_sort.dart';

/// Light groups with a key light and light masks (bits of `EnvLight -
/// Groups`), and the groups with their own ambient light and fog.
const s2KeyLightGroups = 8, s2LightGroups = 20;

/// The light group a draw takes from its agent's `Render EnvLight Group`:
/// eLightEnvGroup_None (-2) is none (null), and the draw has no light
/// environment; any other value clamps to 0–19, so eLightEnvGroup_Default
/// (-1) is group 0. (A material's own `LightEnv Group` key, Default unless
/// set, would take the place of the agent's; no S2 data sets one.)
/// [formats/s2/lighting.md "Light groups"]
int? s2LightGroup(int raw) =>
    raw == -2 ? null : raw.clamp(0, s2LightGroups - 1);

/// The light groups an agent counts in as a shadow caster: its `Render
/// EnvLight Shadow Cast Groups` with its draws' [group] added (none for
/// eLightEnvGroup_None). A light's casters are the agents whose mask meets
/// its Groups. [formats/s2/lighting.md "Light groups"]
int s2LightGroupMask(int? group, int shadowCastGroups) =>
    shadowCastGroups | (group == null ? 0 : 1 << group);

/// A point or spot light the frame lists, with what the list keeps beside
/// it: its sort key, its slot in BufferLightEnvData and the render views
/// whose frusta it touches.
class S2LightRecord {
  S2LightRecord(this.light, this.key, this.viewMask);
  final S2EnvLight light;
  final int key, viewMask;
  int slot = -1;
}

/// One frame's light environment for a scene (formats/s2/lighting.md "The
/// frame's light list", "Light groups"): the listed point and spot lights in
/// slot order, the light masks and key lights per light-env view and group,
/// and each group's ambient light, fog and Enlighten intensity.
class S2LightFrame {
  S2LightFrame._(
    this.mode,
    this.quality,
    this.records,
    this.dropped,
    this.views,
  );

  /// The light-env mode (0 the High data buffer, 1 Medium) and the light
  /// quality level (0 High).
  final int mode, quality;

  /// The listed lights, slot order; `records.length` is sLightEnvCount.
  final List<S2LightRecord> records;

  /// Lights in view past the buffer's capacity (the exe logs them).
  final int dropped;

  /// The light-env views (one per scene view; the treasure room has one).
  final int views;

  /// Per view and group (8), the 128-bit masks of slots: every listed light
  /// in the group, and those that are not Static.
  late final List<List<Uint32List>> maskAll, maskMoving;

  /// Directional lights that are some group's key light, in the order they
  /// became one; per view and group the index of its key light or -1.
  final List<S2EnvLight> keyLights = [];
  final List<List<double>> keyDirections = [];
  late final List<Int32List> keyOf;

  /// Per group (20): the ambient light as four RGBA spherical-harmonic
  /// coefficients (band 0, then y, z, x of band 1), its Environment and its
  /// EnvLightGroup (null when none covers the group).
  late final List<Float32List> ambient;
  late final List<S2Environment?> environment;
  late final List<S2LightGroup?> lightGroup;
}

/// Builds the frame's light environment from the scene's EnvLights, in the
/// scene's light order, its Environment and EnvLightGroup agents (also in
/// order) and the render views' frustum planes ([s2FrustumPlanes], six
/// planes of four floats each). [skipStatic] is the frame's choice to leave
/// Static lights out of the list (set in the oracle's frames).
S2LightFrame s2BuildLightFrame({
  required List<S2EnvLight> lights,
  List<S2Environment> environments = const [],
  List<S2LightGroup> lightGroups = const [],
  required List<List<double>> viewPlanes,
  int mode = 0,
  int quality = 0,
  bool skipStatic = true,
  int views = 1,
}) {
  // The list: Static (unless skipped), Stationary, then Moveable point and
  // spot lights, each in the scene's order, kept when active and inside
  // some view's frustum.
  final list = <S2LightRecord>[];
  for (final mobility in [if (!skipStatic) 0, 1, 2]) {
    for (final l in lights) {
      if (l.type > S2LightType.spot || l.mobility != mobility) continue;
      final shadowFlag = (l.internalFlags[quality] >> 1) & 1 == 1;
      if (!s2LightActive(
        l,
        quality,
        s2LightShadowed(l, shadowFlag),
        includeStatic: !skipStatic,
      )) {
        continue;
      }
      var mask = 0;
      for (var v = 0; v < viewPlanes.length; v++) {
        if (s2SphereInFrustum(viewPlanes[v], l.position, l.radius)) {
          mask |= 1 << v;
        }
      }
      if (mask != 0) list.add(S2LightRecord(l, s2LightSortKey(l), mask));
    }
  }
  msvcSort(list, (a, b) => a.key > b.key);
  final kept = <S2LightRecord>[];
  if (mode == 1) {
    // Medium: spots take slots 0–31 and points 32–63; the rest are dropped.
    var spots = 0, points = 0;
    for (final r in list) {
      if (r.light.type == S2LightType.spot && spots < 32) {
        r.slot = spots++;
      } else if (r.light.type == S2LightType.point && points < 32) {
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
  final f = S2LightFrame._(mode, quality, kept, dropped, views);

  f.maskAll = [
    for (var v = 0; v < views; v++)
      [for (var g = 0; g < s2KeyLightGroups; g++) Uint32List(4)],
  ];
  f.maskMoving = [
    for (var v = 0; v < views; v++)
      [for (var g = 0; g < s2KeyLightGroups; g++) Uint32List(4)],
  ];
  for (final r in kept) {
    final word = r.slot >> 5, bit = 1 << (r.slot & 31);
    for (var g = 0; g < s2KeyLightGroups; g++) {
      if (r.light.groups & (1 << g) == 0) continue;
      for (var v = 0; v < views; v++) {
        f.maskAll[v][g][word] |= bit;
        if (r.light.mobility != S2LightMobility.static_) {
          f.maskMoving[v][g][word] |= bit;
        }
      }
    }
  }

  // Key lights: per view and group, the first active directional light in
  // the scene's order that is in the group.
  f.keyOf = [for (var v = 0; v < views; v++) Int32List(8)..fillRange(0, 8, -1)];
  for (final l in lights) {
    if (l.type != S2LightType.directional) continue;
    if (!s2LightActive(l, quality, s2LightShadowed(l, false))) continue;
    var index = -1;
    for (var v = 0; v < views; v++) {
      for (var g = 0; g < s2KeyLightGroups; g++) {
        if (f.keyOf[v][g] >= 0 || l.groups & (1 << g) == 0) continue;
        if (index < 0) {
          index = f.keyLights.length;
          f.keyLights.add(l);
          f.keyDirections.add(s2LightDirection(l.axisZ));
        }
        f.keyOf[v][g] = index;
      }
    }
  }

  // Ambient lights add their colour^2.2 × intensity to band 0 of each of
  // their groups; a type 4 light adds a lobe toward its direction.
  f.ambient = [for (var g = 0; g < s2LightGroups; g++) Float32List(16)];
  for (final l in lights) {
    if (l.type != S2LightType.ambient && l.type != S2LightType.ambientLobe) {
      continue;
    }
    if (!s2LightActive(l, quality, false)) continue;
    final gamma = ucrt.r32(2.2);
    final c = [
      for (var i = 0; i < 3; i++)
        ucrt.r32(l.intensity * ucrt.powf(l.colour[i], gamma)),
      ucrt.r32(l.intensity * l.colour[3]),
    ];
    final d = l.type == S2LightType.ambientLobe
        ? [for (final x in s2LightDirection(l.axisZ)) -x]
        : null;
    for (var g = 0; g < s2LightGroups; g++) {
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
  f.lightGroup = List.filled(s2LightGroups, null);
  for (final lg in lightGroups) {
    if (!lg.enabled) continue;
    for (var g = 0; g < s2LightGroups; g++) {
      final cur = f.lightGroup[g];
      if (cur != null && lg.priority <= cur.priority) continue;
      if (lg.groups & (1 << g) != 0) f.lightGroup[g] = lg;
    }
  }
  f.environment = List.filled(s2LightGroups, null);
  for (final e in environments) {
    if (e.flags & 1 == 0 ||
        quality > 2 ||
        e.flags & (1 << (16 + quality)) == 0) {
      continue;
    }
    for (var g = 0; g < s2LightGroups; g++) {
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
bool s2LightActive(
  S2EnvLight l,
  int q,
  bool shadowed, {
  bool includeStatic = true,
}) {
  final lum = ucrt.r32(
    ucrt.r32(ucrt.r32(l.colour[1] * _lg) + ucrt.r32(l.colour[0] * _lr)) +
        ucrt.r32(l.colour[2] * _lb),
  );
  final lit = l.intensity.abs() > 0 && l.dimmer > 0 && lum > 0;
  final sized = l.type > S2LightType.spot || l.radius > _minRadius;
  if (l.flags & 7 != 7 || !sized || !(lit || shadowed)) return false;
  final lod = q <= 2 && (l.flags >> (16 + q)) & 1 == 1;
  if (lod && l.lodBehavior == 0) return false;
  if (!includeStatic) {
    if (l.mobility == S2LightMobility.static_) return false;
    if (lod && l.lodBehavior == 1) return false;
  }
  return true;
}

/// Whether [l] casts a modulated shadow (Shadow Type 3, not Static), or
/// [flag] (the internal data's bit 1) says it counts as shadowed.
bool s2LightShadowed(S2EnvLight l, bool flag) =>
    (l.shadowType == 3 && l.mobility != S2LightMobility.static_) || flag;

/// The list's sort key, larger first: priority + 0x7ff clamped to 12 bits
/// and bit 15 for lights that are not Static, over the colour's luminance
/// (0.3, 0.59, 0.11) × intensity × dimmer × 255 clamped to 16 bits.
int s2LightSortKey(S2EnvLight l) {
  final p = (l.priority + 0x7ff).toSigned(32);
  final hi =
      (p > 0 ? (p < 0xfff ? p : 0xfff) : 0) |
      (l.mobility != S2LightMobility.static_ ? 0x8000 : 0);
  final r = ucrt.r32;
  var lum = r(
    r(r(l.colour[1] * _lg) + r(l.colour[0] * _lr)) + r(l.colour[2] * _lb),
  );
  lum = r(r(lum * r(l.dimmer * l.intensity)) * 255);
  if (!(lum >= 0)) lum = 0;
  final lo = lum - 65535 >= 0 ? 65535 : lum.toInt();
  return (hi << 16) | lo;
}

/// Whether the sphere at [c] of radius [radius] reaches inside all six
/// [planes] (n·c + d ≥ −radius, in the exe's order of operations).
bool s2SphereInFrustum(List<double> planes, List<double> c, double radius) {
  final r = ucrt.r32;
  for (var i = 0; i < 6; i++) {
    final p = i * 4;
    final d = r(
      r(
            r(r(c[1] * planes[p + 1]) + r(c[0] * planes[p])) +
                r(c[2] * planes[p + 2]),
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
List<double> s2FrustumPlanes(List<double> m) {
  double col(int j, int i) => m[i * 4 + j];
  final out = <double>[];
  void plane(int a, double sa, int b, double sb) {
    final p = [
      for (var i = 0; i < 4; i++)
        (a < 0 ? 0.0 : sa * col(a, i)) + (b < 0 ? 0.0 : sb * col(b, i)),
    ];
    final n = _len(p[0], p[1], p[2]);
    out.addAll([for (final x in p) ucrt.r32(x / n)]);
  }

  plane(3, 1, 0, 1);
  plane(3, 1, 0, -1);
  plane(3, 1, 1, 1);
  plane(3, 1, 1, -1);
  plane(3, 1, 2, -1);
  plane(2, 1, -1, 0);
  return out;
}

double _len(double x, double y, double z) => ucrt.sqrtf(x * x + y * y + z * z);

/// [v] normalised as the exe normalises a light's direction: the squared
/// length summed y, x, z; below 1e-20 the vector stays as it is.
List<double> s2LightDirection(List<double> v) {
  final r = ucrt.r32;
  final l2 = r(r(r(v[1] * v[1]) + r(v[0] * v[0])) + r(v[2] * v[2]));
  final len = l2 - _tiny >= 0 ? ucrt.sqrtf(l2) : 1.0;
  final inv = r(1 / len);
  return [r(inv * v[0]), r(inv * v[1]), r(inv * v[2])];
}

/// Adds an ambient lobe toward [d] of colour [c] and [wrap] to the first
/// four coefficients of [sh] (band 0, then y, z, x).
void _addLobe(Float32List sh, List<double> d, List<double> c, double wrap) {
  final r = ucrt.r32;
  final w0 = r(r(wrap * _half) + 1);
  final w1 = r(_twoThirds - r(wrap * _sixth));
  for (var i = 0; i < 4; i++) {
    sh[i] = r(r(r(c[i] * _band0) * w0) + sh[i]);
  }
  for (final (k, axis) in [(1, 1), (2, 2), (3, 0)]) {
    for (var i = 0; i < 4; i++) {
      sh[k * 4 + i] = r(r(r(r(c[i] * _band1) * w1) * d[axis]) + sh[k * 4 + i]);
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
