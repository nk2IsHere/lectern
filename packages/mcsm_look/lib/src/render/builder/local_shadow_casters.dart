import 'dart:io' show stderr;
import 'dart:typed_data';

import 'package:prismarine_kept/prismarine_kept.dart';

import '../ecs/caster_store.dart';
import '../lighting/light_env_model.dart';
import 'effect_passes.dart';
import 'mesh_draws.dart';

/// `EnvLight - Shadow Type` of a local light with a shadow map of its own.
/// The sun strikes, of type 3, have only their stationary layer.
const _perLight = 2;

/// Returns true when [l] draws a local shadow map of its own, as a point or
/// spot light of the per-light shadow type does. The frame's casters are
/// listed for each such light.
bool castsLocalShadow(EnvLight l) =>
    l.type <= LightType.spot && l.shadowType == _perLight;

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

/// The entities in the build store of light [l]'s casters of [f], by their
/// places in its casters list.
Int32List localCasterEntities(BuildFrame f, EnvLight l) {
  localCasters(f, l);
  return _envOf(f).lights[l.name]!.entityAt;
}

/// The count of the frames of [f]'s memory whose casters were gathered.
int localCastersFrame(BuildFrame f) => _envOf(f).frame;

/// The frame's draws that cast env-light shadows, in frame order, each with
/// an entity in [store] that holds its sphere as posed (meshDrawPosedSphere)
/// and its light groups and with the placement, box and culling that it was
/// placed from. [changed] holds the places of the draws whose values changed
/// since the last frame while [draws] is the last frame's list.
final class _EnvCasters {
  // alloc-cold: once per builder memory.
  _EnvCasters();

  // alloc: once per builder memory
  final store = CasterStore();
  List<MeshDraw> draws = const [];

  /// The gather's list that [draws] was taken from.
  List<MeshDraw>? from;

  /// Each caster's entity, placement, box and culling by its place in
  /// [draws] and the first place of each draw by its row id, -1 for none. A
  /// draw that the list holds more than once has its next place in [next].
  var entities = Int32List(0);
  var next = Int32List(0);

  /// A mark by place of the casters that a frame placed again, cleared as
  /// they are listed in [changed].
  var marks = Uint8List(0);
  var placed = Int32List(0);
  var culled = Uint8List(0);
  var boxes = List<List<double>?>.filled(0, null);
  var placeOf = Int32List(0);

  /// The store that [entities] are of.
  int storeOf = -1;
  // alloc: once per builder memory
  final changed = KeptList<int>();

  /// The count of the frames that gathered the casters.
  int frame = 0;

  /// Each light's casters by its name.
  final lights = <String, _LightCasters>{};

  // alloc-cold: more casters than any frame before.
  void _grow(int count) {
    final n = count * 2;
    entities = Int32List(n)..fillRange(0, n, -1);
    next = Int32List(n);
    marks = Uint8List(n);
    placed = Int32List(n);
    culled = Uint8List(n);
    boxes = List<List<double>?>.filled(n, null);
  }

  // alloc-cold: a row id past the map's length.
  void _growPlaces(int rowId) {
    final n = rowId + 1 > placeOf.length * 2 ? rowId + 1 : placeOf.length * 2;
    placeOf = Int32List(n)
      ..fillRange(0, n, -1)
      ..setRange(0, placeOf.length, placeOf);
  }
}

/// A light's casters as last gathered with the light, its place and reach,
/// the frame that they hold for, the places in its casters list of the
/// frame's casters that reach it, whether the list holds since the frame
/// before and the places in it of the casters that moved.
final class _LightCasters {
  // alloc-cold: once per light.
  _LightCasters();

  EnvLight? light;
  int version = -1, groups = 0, frame = -1;
  double x = 0, y = 0, z = 0, radius = 0;
  List<MeshDraw> envDraws = const [];
  var at = Int32List(0);
  List<MeshDraw> casters = const [];

  /// The entity of each caster of [casters] by its place.
  var entityAt = Int32List(0);
  bool held = false;
  // alloc: once per light
  final moved = KeptList<int>();

  // alloc-cold: more casters in the frame's list than the light had before.
  void _grow(int count) {
    at = Int32List(count * 2);
    entityAt = Int32List(count * 2);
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
  final env =
      // alloc: once per builder memory
      (f.memory.passMemo['env casters'] ??= _EnvCasters()) as _EnvCasters;
  final store = env.store..beginFrame();
  final draws = meshDraws(f);
  final had = env.draws;
  var kept = had;
  if (!identical(draws, env.from)) {
    final out = _gathered..clear();
    for (var i = 0; i < draws.length; i++) {
      if (draws[i].castsEnvShadow) out.add(draws[i]);
    }
    kept = _keptEnv = keptCopyOf(_keptEnv, out);
    env.from = draws;
  }
  env
    ..draws = kept
    ..frame += 1;
  final changed = env.changed..clear();
  if (!identical(kept, had) || env.storeOf != store.stores) {
    _relist(env, store, had, kept);
  } else if (changedDefaultDraws(f) case final moved?) {
    _placeMoved(env, store, moved);
    if (changeCheck) _checkMoved(env);
  } else {
    for (var i = 0; i < kept.length; i++) {
      if (_place(env, store, i, kept[i])) changed.add(i);
    }
  }
  _setLights(f, store);
  store.run();
  return env;
}

final _gathered = KeptList<MeshDraw>();
List<MeshDraw>? _keptEnv;

// alloc-cold: a frame whose casters list changed
/// Gives each caster of [kept] its entity, the entity that its draw had in
/// [had] or a new one, despawns those of the draws that left the list and
/// writes every caster. A store that runs out is made again and written
/// whole.
void _relist(
  _EnvCasters env,
  CasterStore store,
  List<MeshDraw> had,
  List<MeshDraw> kept,
) {
  final old = env.entities, places = env.placeOf;
  final same = env.storeOf == store.stores;
  final entities = Int32List(kept.length)..fillRange(0, kept.length, -1);
  for (var i = 0; i < kept.length; i++) {
    final id = kept[i].rowId;
    final p = same && id < places.length ? places[id] : -1;
    if (p >= 0 && p < had.length && identical(had[p], kept[i]) && old[p] >= 0) {
      entities[i] = old[p];
      old[p] = -1;
    }
  }
  for (var p = 0; p < had.length; p++) {
    final id = had[p].rowId;
    if (id < places.length) places[id] = -1;
    if (same && p < old.length && old[p] >= 0) store.despawn(old[p]);
  }
  if (env.placed.length < kept.length) env._grow(kept.length);
  for (var i = 0; i < kept.length; i++) {
    var e = entities[i];
    if (e < 0) e = store.spawn();
    if (e < 0) {
      store.grow();
      env.storeOf = -1;
      _relist(env, store, const [], kept);
      return;
    }
    env
      ..entities[i] = e
      ..next[i] = -1;
    final id = kept[i].rowId;
    if (id >= env.placeOf.length) env._growPlaces(id);
    var p = env.placeOf[id];
    if (p < 0) {
      env.placeOf[id] = i;
    } else {
      while (env.next[p] >= 0) {
        p = env.next[p];
      }
      env.next[p] = i;
    }
    env.placed[i] = -1;
    _place(env, store, i, kept[i]);
  }
  env.entities.fillRange(kept.length, env.entities.length, -1);
  env.storeOf = store.stores;
}

/// Places the casters among [moved], the draws that the gather visited, again
/// and lists the places of those that changed in order.
void _placeMoved(_EnvCasters env, CasterStore store, List<MeshDraw> moved) {
  final draws = env.draws, placeOf = env.placeOf, changed = env.changed;
  final next = env.next, marks = env.marks;
  var lo = draws.length, hi = -1;
  for (var j = 0; j < moved.length; j++) {
    final d = moved[j];
    final id = d.rowId;
    final i = id < placeOf.length ? placeOf[id] : -1;
    if (i < 0 || i >= draws.length || !identical(draws[i], d)) continue;
    for (var p = i; p >= 0; p = next[p]) {
      if (!_place(env, store, p, d)) continue;
      marks[p] = 1;
      if (p < lo) lo = p;
      if (p > hi) hi = p;
    }
  }
  // The places in order, from their marks.
  for (var p = lo; p <= hi; p++) {
    if (marks[p] == 0) continue;
    marks[p] = 0;
    changed.add(p);
  }
}

/// Writes the caster [d] at place [i] when its placement, box, light groups
/// or culling changed. Returns true when it wrote it.
bool _place(_EnvCasters env, CasterStore store, int i, MeshDraw d) {
  final e = env.entities[i];
  final cull = d.viewCulled ? 1 : 0;
  if (env.placed[i] == d.placement &&
      identical(env.boxes[i], d.viewBox) &&
      store.sameGroups(e, d.groupMask) &&
      env.culled[i] == cull) {
    return false;
  }
  final s = meshDrawPosedSphere(d);
  store.setCaster(e, s.x, s.y, s.z, s.r, d.groupMask);
  env.placed[i] = d.placement;
  env.boxes[i] = d.viewBox;
  env.culled[i] = cull;
  return true;
}

// alloc-cold: MCSM_CHANGE_CHECK runs only
/// Reports a caster that changed outside the gather's visited agents.
void _checkMoved(_EnvCasters env) {
  final draws = env.draws, store = env.store;
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    if (env.placed[i] == d.placement &&
        identical(env.boxes[i], d.viewBox) &&
        store.sameGroups(env.entities[i], d.groupMask) &&
        env.culled[i] == (d.viewCulled ? 1 : 0)) {
      continue;
    }
    stderr.writeln(
      'change check frame ${env.frame}: the caster ${d.label} changed '
      'outside the agents that the gather visited',
    );
  }
}

/// Gives each light of [f] that draws a local shadow map a slot of [store]
/// with its sphere and groups.
void _setLights(BuildFrame f, CasterStore store) {
  final records = f.lights.records;
  for (var i = 0; i < records.length; i++) {
    final l = records[i].light;
    if (!castsLocalShadow(l)) continue;
    final p = l.position;
    store.setLight(l.name, p[0], p[1], p[2], l.radius, l.groups);
  }
}

/// Light [l]'s casters of [f], from the changed casters alone while the
/// light holds and the frame's list is the last frame's.
_LightCasters _casters(BuildFrame f, EnvLight l) {
  final env = _envOf(f);
  final store = env.store;
  // alloc: once per light
  final k = env.lights[l.name] ??= _LightCasters();
  final p = l.position;
  final draws = env.draws;
  final slot = store.slotOf(l.name);
  if (slot >= 0 &&
      identical(k.light, l) &&
      k.version == l.version &&
      k.groups == l.groups &&
      _same(k.radius, l.radius) &&
      _same(k.x, p[0]) &&
      _same(k.y, p[1]) &&
      _same(k.z, p[2]) &&
      identical(k.envDraws, draws) &&
      k.frame == env.frame - 1) {
    final changed = env.changed, entities = env.entities;
    final moved = k.moved..clear();
    var flipped = false;
    for (var j = 0; j < changed.length; j++) {
      final i = changed[j], e = entities[i];
      if (store.flipped(e, slot)) {
        flipped = true;
      } else if (store.reaches(e, slot)) {
        moved.add(k.at[i]);
      }
    }
    if (flipped) _list(k, env, l, slot);
    k
      ..frame = env.frame
      ..held = !flipped;
    return k;
  }
  if (k.at.length < draws.length) k._grow(draws.length);
  _list(k, env, l, slot);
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

/// Lists [k]'s casters again in the frame's order. These are the casters
/// that reach the light [l] of [slot], or for a light without a slot those
/// whose spheres reach it.
void _list(_LightCasters k, _EnvCasters env, EnvLight l, int slot) {
  final out = _gathered..clear();
  final draws = env.draws, entities = env.entities, at = k.at;
  final store = env.store;
  for (var i = 0; i < draws.length; i++) {
    final e = entities[i];
    if (!(slot >= 0 ? store.reaches(e, slot) : _reaches(store, e, l))) {
      continue;
    }
    at[i] = out.length;
    k.entityAt[out.length] = e;
    out.add(draws[i]);
  }
  k.casters = keptCopyOf(k.casters, out);
}

/// Returns true when caster [e] of [store] is in a light group of [l] and
/// its sphere reaches the light's sphere, for a light past the slots.
bool _reaches(CasterStore store, int e, EnvLight l) {
  if (store.groups(e) & l.groups == 0) return false;
  final p = l.position;
  final dx = store.sphere(e, 0) - p[0];
  final dy = store.sphere(e, 1) - p[1];
  final dz = store.sphere(e, 2) - p[2];
  final r = store.sphere(e, 3) + l.radius;
  return dx * dx + dy * dy + dz * dz <= r * r;
}

/// The same double, bit for bit.
bool _same(double a, double b) => a == b && a.isNegative == b.isNegative;
