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

/// `EnvLight - Mobility`'s Moveable (formats/s2/enlighten.md "Light
/// gather").
const _moveable = 2;

/// The exe's threshold on a point or spot light's radius.
const _minRadius = 9.999999974752427e-07;

/// The exe's float constants: the gamma and the luminance weights.
final _gamma = f32(2.2);
final _lr = f32(0.3), _lg = f32(0.59), _lb = f32(0.11);

int _enumOf(Object? v, int fallback) => switch (v) {
  {'mVal': final num n} => n.toInt(),
  final num n => n.toInt(),
  _ => fallback,
};

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

/// Colour channel [i] of a Color value (a list or an r/g/b map).
double _channel(Object? c, int i) => switch (c) {
  final List l when l.length > i => (l[i] as num).toDouble(),
  final Map m => _num(m[const ['r', 'g', 'b'][i]], 1),
  _ => 1,
};

/// Adds [scene]'s Enlighten lights to [out], in the scene's agent order:
/// only Moveable EnvLights with `EnvLight - Enlighten Intensity` above 0
/// (the oracle's finding), enabled, whose agent is shown, with a non-zero
/// intensity, a colour of some luminance (0.3, 0.59, 0.11) and, for points
/// and spots, a radius above the exe's threshold. Colour = intensity ×
/// Enlighten intensity × colour^2.2 in float32, through the exe's powf.
/// Returns the number added.
int gatherEnlightenLights(GameSession s, GameScene scene, EnlightenScene out) {
  var n = 0;
  for (final a in scene.agents) {
    if (!a.alive || a.hidden) continue;
    final p = s.propsOf(a);
    final type = p.get(_type);
    if (type == null) continue;
    if (_enumOf(p.get(_mobility)?.value, 1) != _moveable) continue;
    final enl = _num(p.get(_enlighten)?.value, 1);
    if (!(enl > 0)) continue;
    if (p.get(_enabled)?.value == false) continue;
    final kind = _enumOf(type.value, 0);
    if (kind > 2) continue; // ambient lights feed no SDK light type
    final inten = f32(_num(p.get(_intensity)?.value, 1));
    if (inten == 0) continue;
    final c = p.get(_colour)?.value;
    final (c0, c1, c2) = (_channel(c, 0), _channel(c, 1), _channel(c, 2));
    if (!(f32(f32(f32(c1 * _lg) + f32(c0 * _lr)) + f32(c2 * _lb)) > 0)) {
      continue;
    }
    final scale = f32(inten * f32(enl));
    final r = f32(scale * ucrt.powf(f32(c0), _gamma));
    final g = f32(scale * ucrt.powf(f32(c1), _gamma));
    final b = f32(scale * ucrt.powf(f32(c2), _gamma));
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
      n++;
      continue;
    }
    final radius = _num(p.get(_radius)?.value, 0);
    if (!(radius > _minRadius)) continue;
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
    n++;
  }
  return n;
}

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
