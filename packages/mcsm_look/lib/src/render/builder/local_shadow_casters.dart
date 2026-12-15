import 'dart:typed_data';

import 'package:prismarine_kept/prismarine_kept.dart';

import '../lighting/light_env_model.dart';
import 'effect_passes.dart';
import 'mesh_draws.dart';

/// The casters of light [l]: default batches of visible agents casting env
/// shadows, in a light group the light lights (lightGroupMask meeting
/// its Groups), whose bounding spheres as posed (meshDrawPosedSphere) reach
/// the light's sphere;
/// translucent ones too (the glass block casts). The exe's dynamic map
/// draws the moving ones (not `Render Static`), its cached map the static
/// ones. [ORACLE2 ep201 Treasure Room Intro, passes 4, 9, 10: one pedestal
/// object each] [INF]
List<MeshDraw> localCasters(BuildFrame f, EnvLight l) =>
    (_lightCasters[f] ??= {})[l] ??= _casters(f, l).casters;

/// Returns true when light [l]'s casters in [f] are the list of the frame
/// before.
bool localCastersHeld(BuildFrame f, EnvLight l) {
  localCasters(f, l);
  return _envOf(f).lights[l.name]!.held;
}

/// The places in light [l]'s casters list of [f] of the casters that moved,
/// were culled otherwise or changed light groups since the frame before, in
/// the list's order. It holds while [localCastersHeld] does.
List<int> localCastersMoved(BuildFrame f, EnvLight l) {
  localCasters(f, l);
  return _envOf(f).lights[l.name]!.moved;
}

/// The count of the frames of [f]'s memory whose casters were gathered.
int localCastersFrame(BuildFrame f) => _envOf(f).frame;

/// The frame's draws that cast env-light shadows, in frame order, with
/// each one's sphere as posed (meshDrawPosedSphere: x, y, z, radius) and
/// the placement, box, light groups and culling that it was placed from.
/// [changed] holds the places of the draws whose values changed since the
/// last frame while [draws] is the last frame's list.
final class _EnvCasters {
  // alloc-cold: once per builder memory.
  _EnvCasters();

  List<MeshDraw> draws = const [];
  var spheres = Float64List(0);
  var placed = Int32List(0);
  var masks = Int32List(0);
  var culled = Uint8List(0);
  var boxes = List<List<double>?>.filled(0, null);
  final changed = KeptList<int>();

  /// The count of the frames that gathered the casters.
  int frame = 0;

  /// Each light's casters by its name.
  final lights = <String, _LightCasters>{};

  // alloc-cold: more casters than any frame before.
  void _grow(int count) {
    final n = count * 2;
    spheres = Float64List(n * 4);
    placed = Int32List(n);
    masks = Int32List(n);
    culled = Uint8List(n);
    boxes = List<List<double>?>.filled(n, null);
  }
}

/// A light's casters as last gathered with the light, its place and reach,
/// the frame that they hold for, the places of the frame's list that reach
/// the light with their places in the casters list, whether the list holds
/// since the frame before and the places in it of the casters that moved.
final class _LightCasters {
  // alloc-cold: once per light.
  _LightCasters();

  EnvLight? light;
  int version = -1, groups = 0, frame = -1;
  double x = 0, y = 0, z = 0, radius = 0;
  List<MeshDraw> envDraws = const [];
  var inside = Uint8List(0);
  var at = Int32List(0);
  List<MeshDraw> casters = const [];
  bool held = false;
  // alloc: once per light
  final moved = KeptList<int>();

  // alloc-cold: more casters in the frame's list than the light had before.
  void _grow(int count) {
    inside = Uint8List(count * 2);
    at = Int32List(count * 2);
  }
}

final _lightCasters = Expando<Map<EnvLight, List<MeshDraw>>>(
  'local casters by light',
);

/// The frame's env-shadow casters, gathered once a frame: every light's
/// casters come from them.
final _envCasters = Expando<_EnvCasters>('s2 env-shadow casters');

_EnvCasters _envOf(BuildFrame f) => _envCasters[f] ??= _gatherEnv(f);

_EnvCasters _gatherEnv(BuildFrame f) {
  final out = _gathered..clear();
  final draws = meshDraws(f);
  for (var i = 0; i < draws.length; i++) {
    if (draws[i].castsEnvShadow) out.add(draws[i]);
  }
  final env =
      // alloc: once per builder memory
      (f.memory.passMemo['env casters'] ??= _EnvCasters()) as _EnvCasters;
  final had = env.draws;
  final kept = _keptEnv = keptCopyOf(_keptEnv, out);
  final same = identical(kept, had);
  env
    ..draws = kept
    ..frame += 1;
  final changed = env.changed..clear();
  if (env.placed.length < kept.length) env._grow(kept.length);
  final spheres = env.spheres, placed = env.placed, boxes = env.boxes;
  final masks = env.masks, culled = env.culled;
  for (var i = 0; i < kept.length; i++) {
    final d = kept[i];
    final cull = d.viewCulled ? 1 : 0;
    // Only a draw that moved has its sphere placed again.
    if (same &&
        placed[i] == d.placement &&
        identical(boxes[i], d.viewBox) &&
        masks[i] == d.groupMask &&
        culled[i] == cull) {
      continue;
    }
    final s = meshDrawPosedSphere(d);
    spheres
      ..[i * 4] = s.x
      ..[i * 4 + 1] = s.y
      ..[i * 4 + 2] = s.z
      ..[i * 4 + 3] = s.r;
    placed[i] = d.placement;
    boxes[i] = d.viewBox;
    masks[i] = d.groupMask;
    culled[i] = cull;
    if (same) changed.add(i);
  }
  return env;
}

final _gathered = KeptList<MeshDraw>();
List<MeshDraw>? _keptEnv;

/// Light [l]'s casters of [f], from the changed casters alone while the
/// light holds and the frame's list is the last frame's.
_LightCasters _casters(BuildFrame f, EnvLight l) {
  final env = _envOf(f);
  // alloc: once per light
  final k = env.lights[l.name] ??= _LightCasters();
  final p = l.position;
  final draws = env.draws;
  if (identical(k.light, l) &&
      k.version == l.version &&
      k.groups == l.groups &&
      _same(k.radius, l.radius) &&
      _same(k.x, p[0]) &&
      _same(k.y, p[1]) &&
      _same(k.z, p[2]) &&
      identical(k.envDraws, draws) &&
      k.frame == env.frame - 1) {
    final changed = env.changed, inside = k.inside;
    final moved = k.moved..clear();
    var flipped = false;
    for (var j = 0; j < changed.length; j++) {
      final i = changed[j];
      final now = _reaches(env, i, l) ? 1 : 0;
      if (inside[i] != now) {
        inside[i] = now;
        flipped = true;
      } else if (now != 0) {
        moved.add(k.at[i]);
      }
    }
    if (flipped) _list(k, env);
    k
      ..frame = env.frame
      ..held = !flipped;
    return k;
  }
  if (k.inside.length < draws.length) k._grow(draws.length);
  final inside = k.inside;
  for (var i = 0; i < draws.length; i++) {
    inside[i] = _reaches(env, i, l) ? 1 : 0;
  }
  _list(k, env);
  k
    ..light = l
    ..version = l.version
    ..groups = l.groups
    ..radius = l.radius
    ..x = p[0]
    ..y = p[1]
    ..z = p[2]
    ..envDraws = draws
    ..frame = env.frame
    ..held = false;
  k.moved.clear();
  return k;
}

/// Returns true when the caster at place [i] of [env] is in a light group of
/// [l] and
/// its sphere reaches the light's sphere.
bool _reaches(_EnvCasters env, int i, EnvLight l) {
  if (env.masks[i] & l.groups == 0) return false;
  final s = env.spheres, p = l.position;
  final dx = s[i * 4] - p[0];
  final dy = s[i * 4 + 1] - p[1];
  final dz = s[i * 4 + 2] - p[2];
  final r = s[i * 4 + 3] + l.radius;
  return dx * dx + dy * dy + dz * dz <= r * r;
}

/// Lists [k]'s casters again from its places, in the frame's order.
void _list(_LightCasters k, _EnvCasters env) {
  final out = _gathered..clear();
  final draws = env.draws, inside = k.inside, at = k.at;
  for (var i = 0; i < draws.length; i++) {
    if (inside[i] == 0) continue;
    at[i] = out.length;
    out.add(draws[i]);
  }
  k.casters = keptCopyOf(k.casters, out);
}

/// The same double, bit for bit.
bool _same(double a, double b) => a == b && a.isNegative == b.isNegative;
