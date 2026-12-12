// The light gather of Minecraft2.exe's Enlighten update (formats/s2/
// enlighten.md "Light gather", "Lights as the input job takes them"): the
// scene's EnvLights that feed Enlighten, each turned into the SDK light the
// input jobs take.
import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';

final _type = symbolOfLua('EnvLight - Type');
final _mobility = symbolOfLua('EnvLight - Mobility');
final _enabled = symbolOfLua('EnvLight - Enabled');
final _enabledGroup = symbolOfLua('EnvLight - Enabled Group');
final _dimmer = symbolOfLua('EnvLight - Intensity Dimmer');
final _groups = symbolOfLua('EnvLight - Groups');
final _lgEnabled = symbolOfLua('EnvLightGroup - Enabled');
final _lgPriority = symbolOfLua('EnvLightGroup - Priority');
final _lgEnlighten = symbolOfLua('EnvLightGroup - Enlighten Intensity');
final _lgGroups = symbolOfLua('EnvLightGroup - Groups');
final _colour = symbolOfLua('EnvLight - Color');
final _intensity = symbolOfLua('EnvLight - Intensity');
final _enlighten = symbolOfLua('EnvLight - Enlighten Intensity');
final _radius = symbolOfLua('EnvLight - Radius');
final _falloff = symbolOfLua('EnvLight - Distance Falloff');
final _inner = symbolOfLua('EnvLight - Spot Angle Inner');
final _outer = symbolOfLua('EnvLight - Spot Angle Outer');
final _shadow = symbolOfLua('EnvLight - Shadow Type');
final _localPos = symbolOfLua('EnvLight - Local Position');
final _localRot = symbolOfLua('EnvLight - Local Rotation');

/// `EnvLight - Mobility`'s Static, which the scene's render light list
/// leaves out (formats/s2/enlighten.md "Light gather").
const _static = 0;

final _lod = symbolOfLua('EnvLight - LOD Active');
final _lodBehavior = symbolOfLua('EnvLight - LOD Behavior');
final _internal = symbolOfLua('__T3LightEnvInternalData__');

/// The light quality level the lists are built for: 0, the high level the
/// oracle runs at (its lightmap atlases are the `_hq` ones).
const enlightenLightQuality = 0;

/// The exe's thresholds: a point or spot light's radius, a light's
/// Enlighten intensity and a light group's.
const _minRadius = 9.999999974752427e-07;
const _minEnlighten = 9.99999993922529e-09;
const _minGroup = _minRadius;

/// The exe's float constants: the gamma and the luminance weights.
final _gamma = f32(2.2);
final _lr = f32(0.3), _lg = f32(0.59), _lb = f32(0.11);

int _enumOf(Object? v, int fallback) => switch (v) {
  {'mVal': final num n} => n.toInt(),
  final num n => n.toInt(),
  _ => fallback,
};

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

/// A FlagsT3LightEnvGroupSet value's bits.
int _flags(Object? v, int fallback) => switch (v) {
  {'mFlags': final num n} => n.toInt(),
  final num n => n.toInt(),
  _ => fallback,
};

/// The scene's light-group mask the gather tests lights against
/// (formats/s2/enlighten.md "Light gather"): bit i set when the
/// highest-priority enabled EnvLightGroup covering group i has an Enlighten
/// intensity above 1e-6; a group no EnvLightGroup covers counts as set.
int enlightenGroupMask(GameSession s, GameScene scene) {
  final prio = List<int?>.filled(8, null);
  final inten = List<double>.filled(8, 1);
  for (final a in scene.agents) {
    if (!a.alive) continue;
    final p = s.propsOf(a);
    final g = p.get(_lgGroups);
    if (g == null || p.get(_lgEnabled)?.value == false) continue;
    final bits = _flags(g.value, 1);
    final pr = _num(p.get(_lgPriority)?.value, 0).toInt();
    for (var i = 0; i < 8; i++) {
      if (bits & (1 << i) == 0) continue;
      if (prio[i] case final q? when pr <= q) continue;
      prio[i] = pr;
      inten[i] = f32(_num(p.get(_lgEnlighten)?.value, 1));
    }
  }
  var mask = 0;
  for (var i = 0; i < 8; i++) {
    if (inten[i] > _minGroup) mask |= 1 << i;
  }
  return mask;
}

/// Colour channel [i] of a Color value (a list or an r/g/b map).
double _channel(Object? c, int i) => switch (c) {
  final List l when l.length > i => (l[i] as num).toDouble(),
  final Map m => _num(m[const ['r', 'g', 'b'][i]], 1),
  _ => 1,
};

/// Adds [scene]'s Enlighten lights to [out], in the scene's agent order:
/// EnvLights in the scene's render light list (not Static, their LOD active
/// at the quality level, not baked into its lightmaps) that are enabled, in
/// an enabled group, shown, with an Enlighten intensity of at least 1e-8, a
/// group in the scene's light-group mask, a non-zero intensity, a positive
/// dimmer, a colour of some luminance (0.3, 0.59, 0.11) and, for points and
/// spots, a radius above the exe's threshold. Colour = ((intensity ×
/// colour^2.2) × dimmer) × Enlighten intensity in float32, through the
/// exe's powf. Returns the number added; [committed] gets their agents in
/// order.
int gatherEnlightenLights(
  GameSession s,
  GameScene scene,
  EnlightenScene out, [
  List<GameAgent>? committed,
]) {
  var n = 0;
  final groupMask = enlightenGroupMask(s, scene);
  for (final a in scene.agents) {
    // Record flags 1, 2 and 4: Enabled, the agent's Runtime: Visible,
    // Enabled Group.
    if (!a.alive || a.hidden) continue;
    final p = s.propsOf(a);
    final type = p.get(_type);
    if (type == null) continue;
    if (_enumOf(p.get(_mobility)?.value, 1) == _static) continue;
    // T3LightEnvLOD bit 16 + q: the light is off at quality level q unless
    // its LOD Behavior is 2 or more (1 counts as baked: the frame's list
    // leaves those out with the Static ones, formats/s2/enlighten.md "Light
    // gather").
    if (_flags(p.get(_lod)?.value, 0) & (1 << (16 + enlightenLightQuality)) !=
            0 &&
        _enumOf(p.get(_lodBehavior)?.value, 0) < 2) {
      continue;
    }
    // The quality level's internal entry, bit 0: baked into the lightmaps.
    if (p.get(_internal)?.value case {
      'mEntryForQuality[$enlightenLightQuality]': {'mFlags': final num f},
    } when f.toInt() & 1 != 0) {
      continue;
    }
    if (p.get(_enabled)?.value == false) continue;
    if (p.get(_enabledGroup)?.value == false) continue;
    final enl = f32(_num(p.get(_enlighten)?.value, 1));
    if (_minEnlighten > enl) continue;
    if (_flags(p.get(_groups)?.value, 1) & groupMask == 0) continue;
    final kind = _enumOf(type.value, 0);
    if (kind > 2) continue; // ambient lights feed no SDK light type
    final inten = f32(_num(p.get(_intensity)?.value, 1));
    final dimmer = f32(_num(p.get(_dimmer)?.value, 1));
    if (!(inten.abs() > 0) || !(dimmer > 0)) continue;
    final c = p.get(_colour)?.value;
    final (c0, c1, c2) = (_channel(c, 0), _channel(c, 1), _channel(c, 2));
    if (!(f32(f32(f32(c1 * _lg) + f32(c0 * _lr)) + f32(c2 * _lb)) > 0)) {
      continue;
    }
    final r = _lit(c0, inten, dimmer, enl);
    final g = _lit(c1, inten, dimmer, enl);
    final b = _lit(c2, inten, dimmer, enl);
    final (pos, rot) = _frame(
      a,
      p.get(_localPos)?.value,
      p.get(_localRot)?.value,
    );
    if (kind == 2) {
      // The direction the light travels: the light's +Z, which the SDK
      // struct holds as is (the oracle's sun).
      final d = rot.rotate(const Vec(0, 0, 1));
      out.addDirectional(
        d.x,
        d.y,
        d.z,
        r,
        g,
        b,
        shadowed: _enumOf(p.get(_shadow)?.value, 0) != 0,
      );
      committed?.add(a);
      n++;
      continue;
    }
    final radius = _num(p.get(_radius)?.value, 0);
    if (_minRadius >= radius) continue;
    final falloff = _num(p.get(_falloff)?.value, 2);
    if (kind == 0) {
      out.addPoint(
        pos.x,
        pos.y,
        pos.z,
        r,
        g,
        b,
        radius: radius,
        falloff: falloff,
      );
    } else {
      final d = rot.rotate(const Vec(0, 0, 1));
      out.addSpot(
        pos.x,
        pos.y,
        pos.z,
        d.x,
        d.y,
        d.z,
        r,
        g,
        b,
        radius: radius,
        outerAngle: _angle(p.get(_outer)?.value, 45),
        innerAngle: _angle(p.get(_inner)?.value, 5),
        falloff: falloff,
      );
    }
    committed?.add(a);
    n++;
  }
  return n;
}

/// ((intensity × colour^2.2) × dimmer) × Enlighten intensity, each product
/// rounded to float32, as the exe's light conversion multiplies.
double _lit(double ch, double inten, double dimmer, double enl) =>
    f32(f32(f32(inten * ucrt.powf(f32(ch), _gamma)) * dimmer) * enl);

/// A spot angle as the light's setters store it: the property's degrees
/// clamped to [0.1, 179], in radians (formats/s2/enlighten.md "Light
/// gather").
double _angle(Object? v, double fallback) {
  final d = f32(_num(v, fallback));
  final c = d - _minAngle >= 0 ? d : _minAngle;
  return f32((c - _maxAngle >= 0 ? _maxAngle : c) * degToRad);
}

final _minAngle = f32(0.1), _maxAngle = f32(179);

/// The light's world frame: its agent's, moved by the light's own local
/// position and rotation when the props give them.
(Vec, Quat) _frame(GameAgent a, Object? localPos, Object? localRot) {
  var (pos, rot) = a.world;
  if (localPos case [final num x, final num y, final num z, ...]) {
    pos = pos + rot.rotate(Vec(x.toDouble(), y.toDouble(), z.toDouble()));
  }
  if (localRot case [final num x, final num y, final num z, final num w]) {
    rot = rot * Quat(x.toDouble(), y.toDouble(), z.toDouble(), w.toDouble());
  }
  return (pos, rot);
}
