import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../buffers/camera_buffer.dart';
import '../exe_matrix.dart';
import '../frame_source.dart';
import '../lighting/light_env_model.dart';
import 'effect_passes.dart';
import 'mesh_draws.dart';
import 'shadow_cells.dart';

double _f(double x) => ucrt.r32(x);

/// One mesh of an agent casting the key light's shadow: its shadow batches
/// in the mesh's order.
class ShadowCaster {
  ShadowCaster(this.draws, [this.slot = 0]);
  final List<MeshDraw> draws;

  /// Its group's slot, held while the group is met frame after frame: the
  /// cascade pass names its cull's buffers by it, so a group's dispatch
  /// and draws stay the same objects as others come and go.
  final int slot;

  /// [meshBounds], once per caster (its draws never change).
  Uint8List? _bounds;
}

/// The light environment's scene box and the key light's casters
/// (formats/s2/lighting.md "The key light's cascades").
class ShadowSceneBounds {
  ShadowSceneBounds(this.min, this.max, this.cascadeCasters);

  /// The union of the drawn shadow-casting meshes' world boxes (their
  /// T3MeshData box's eight corners through the agent's world matrix, in
  /// float32).
  final List<double> min, max;
  final List<ShadowCaster> cascadeCasters;
}

final _scenes = Expando<ShadowSceneBounds>('s2 shadow scene');

/// The frame's shadow scene, built once per frame.
ShadowSceneBounds shadowScene(BuildFrame f) => _scenes[f] ??= _build(f);

ShadowSceneBounds _build(BuildFrame f) {
  final rect = _viewRect(f);
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  final boxes = _boxes[f.memory] ??= {};
  // alloc: once per frame memory
  final unions = _unions[f.memory] ??= _AgentUnions();
  final agents = f.source.agents;
  // Each agent's union of its meshes' boxes in the agents' order, then the
  // agents' unions. The last least and the first greatest corner within an
  // agent and across agents are those that the union of all corners takes.
  final scene = unions.scene;
  if (_unionsOfChanged(f, agents, boxes, unions)) {
    final anys = scene.anys, bx = scene.boxes;
    for (var ai = 0; ai < agents.length; ai++) {
      if (anys[ai] != 0) _unionInto(lo, hi, bx, ai * 6);
    }
  } else if (scene.plain > 0) {
    // A source whose changes ran past the walks that it keeps walks every
    // agent for a while without keeping the rows.
    scene.plain--;
    for (var ai = 0; ai < agents.length; ai++) {
      final a = agents[ai];
      if (!a.visible || a.meshes.isEmpty) continue;
      final u = unions.of(a);
      if (!u.holds(a)) _agentUnion(f, a, boxes, u);
      if (u.any) _unionInto(lo, hi, u.box, 0);
    }
    scene.every = true;
  } else {
    _unionsOfEvery(f, agents, boxes, unions, lo, hi);
  }
  if (lo[0] > hi[0]) {
    lo.fillRange(0, 3, 0);
    hi.fillRange(0, 3, 0);
  }
  final groups = _groupsNow..clear(), reach = _reach..clear();
  final keyGroups = _shadowKey(f)?.groups ?? 0xff;
  // The light environment's object list is the scene's render objects
  // newest first, the agents' reverse order. [ORACLE2 ep201 Treasure Room
  // Intro, eids 1624–1650: all fourteen casters in that order]
  final draws = meshDraws(f, shadow: true);
  // A mesh's batches come together: its reach and group are looked up once
  // per run of the same agent and mesh, the runs made again only when the
  // draws or the key light's groups change.
  // alloc: once per frame memory
  final runs = (_runs[f.memory] ??= _CasterRuns())..update(f, draws, keyGroups);
  final picks = runs.picks, starts = runs.starts;
  final rot = _sameRotation(rect.$1);
  for (var r = 0; r < runs.keys.length; r++) {
    final key = runs.keys[r];
    var reaches = reach[key];
    if (reaches == null) {
      final agent = draws[picks[starts[r]]].agent;
      // The run's world box while its agent's place holds.
      final place = agent.placeVersion;
      var box = runs.worldBoxes[r];
      if (box == null ||
          place < 0 ||
          place != runs.places[r] ||
          !identical(runs.owners[r], agent)) {
        box = runs.worldBoxes[r] = _worldBox(
          boxes[agent.name] ??= {},
          key.$2,
          agent.world,
          runs.boxes[r],
        );
        runs.places[r] = place;
        runs.owners[r] = agent;
      }
      reaches = reach[key] = _overlaps(box.rect(rot), rect.$2);
    }
    if (!reaches) continue;
    final group = _groupOf(groups, key).draws;
    for (var i = starts[r]; i < starts[r + 1]; i++) {
      group.add(draws[picks[i]]);
    }
  }
  // Each group's caster kept while it holds the same draws, the list of
  // them too (perf: a list and a caster per group a frame; meshBounds
  // memos by caster). Groups not met this frame drop out with the swap.
  final casters = _casterScratch..clear();
  // The slots of groups met last frame stay theirs; a new group takes the
  // lowest one free (on a first frame, the slots in order; perf: by
  // position, a mouth coming into view renamed every later group's buffers,
  // so their culls and draws were new).
  final taken = _slotsTaken..clear();
  for (final key in groups.keys) {
    final s = groups[key]!.slot;
    if (s >= 0) taken.add(s);
  }
  var free = 0;
  for (final key in groups.keys) {
    final g = groups[key]!, had = g.caster;
    if (g.slot < 0) {
      while (taken.contains(free)) {
        free++;
      }
      taken.add(g.slot = free);
    }
    final draws = keptCopyOf(had?.draws, g.draws);
    casters.add(
      g.caster =
          had != null && identical(had.draws, draws) && had.slot == g.slot
          ? had
          : ShadowCaster(draws, g.slot),
    );
  }
  _groupsNow = _groupsLast..clear();
  _groupsLast = groups;
  _casters = keptCopyOf(_casters, casters);
  return ShadowSceneBounds(lo, hi, _casters!);
}

/// Makes the scene's union of every agent of [agents] at its place, and
/// unions them into [lo] and [hi] in the agents' order.
void _unionsOfEvery(
  BuildFrame f,
  List<SceneAgent> agents,
  Map<String, Map<String, _WorldBox>> boxes,
  _AgentUnions unions,
  List<double> lo,
  List<double> hi,
) {
  final scene = unions.scene..begin(agents.length);
  for (var ai = 0; ai < agents.length; ai++) {
    final a = agents[ai];
    final id = a.id;
    if (id >= 0) scene.placeAt(id, ai);
    final b = _unionAt(f, ai, a, boxes, unions);
    if (b != null) _unionInto(lo, hi, b, 0);
  }
  final source = f.source;
  scene
    ..agents = agents
    ..walk = source is ChangedAgents ? (source as ChangedAgents).walks : -1;
}

/// Makes the scene's unions of the agents that [f]'s source made again since
/// the last frame's unions of the same agent list. Returns false when every
/// agent's union must be made: the source does not list its changes, the
/// list is another, a union does not hold by its versions or an agent is
/// not at its place.
bool _unionsOfChanged(
  BuildFrame f,
  List<SceneAgent> agents,
  Map<String, Map<String, _WorldBox>> boxes,
  _AgentUnions unions,
) {
  final scene = unions.scene, source = f.source;
  if (source is! ChangedAgents ||
      f.everyAgent ||
      scene.every ||
      !identical(agents, scene.agents)) {
    return false;
  }
  final changes = source as ChangedAgents;
  final changed = _sceneChanged..clear();
  if (!changes.changedSince(scene.walk, changed)) {
    scene.plain = _plainFrames;
    return false;
  }
  final seen = ++scene.seenStamp;
  for (var i = 0; i < changed.length; i++) {
    final a = changed[i];
    final at = scene.placeOf(a.id);
    if (at < 0 || !identical(agents[at], a)) return false;
    // An agent that the walks made more than once is made here once.
    if (scene.seen[at] == seen) continue;
    scene.seen[at] = seen;
    _unionAt(f, at, a, boxes, unions);
  }
  scene.walk = changes.walks;
  return true;
}

/// The frames that walk every agent without keeping the rows after a source's
/// changes ran past the walks that it keeps.
const _plainFrames = 16;

/// Unions the box at [o] of [b] (min x, y, z, max x, y, z) into [lo] and
/// [hi]. A least corner equal to [lo] replaces it and a greatest one equal
/// to [hi] does not.
void _unionInto(List<double> lo, List<double> hi, Float64List b, int o) {
  for (var i = 0; i < 3; i++) {
    if (_f(lo[i] - b[o + i]) >= 0) lo[i] = b[o + i];
    if (_f(hi[i] - b[o + 3 + i]) < 0) hi[i] = b[o + 3 + i];
  }
}

/// The agents that the source made again since the scene's unions, in
/// scratch.
// alloc: once per isolate
final _sceneChanged = KeptList<SceneAgent>();

/// Makes the scene's union of [a] at place [at] of the agent list. Returns
/// its box, null for none. A union that does not hold by its versions makes
/// every agent's union made again in the next frame.
Float64List? _unionAt(
  BuildFrame f,
  int at,
  SceneAgent a,
  Map<String, Map<String, _WorldBox>> boxes,
  _AgentUnions unions,
) {
  final scene = unions.scene;
  if (!a.visible || a.meshes.isEmpty) {
    scene.anys[at] = 0;
    return null;
  }
  final u = unions.of(a);
  if (!u.holds(a)) _agentUnion(f, a, boxes, u);
  if (a.id < 0 || u.keysVersion < 0 || (u.any && u.placeVersion < 0)) {
    scene.every = true;
  }
  if (!u.any) {
    scene.anys[at] = 0;
    return null;
  }
  scene.anys[at] = 1;
  scene.boxes.setRange(at * 6, at * 6 + 6, u.box);
  return u.box;
}

/// Makes [u] for [a], the union of the world boxes of its meshes that make
/// the scene box, with the versions it holds for.
void _agentUnion(
  BuildFrame f,
  SceneAgent a,
  Map<String, Map<String, _WorldBox>> boxes,
  _AgentUnion u,
) {
  final b = u.box;
  for (var i = 0; i < 3; i++) {
    b[i] = double.infinity;
    b[3 + i] = -double.infinity;
  }
  u
    ..any = false
    ..agent = a
    ..keysVersion = a.keysVersion ?? -1
    ..keysSet = a.keysSet
    ..meshes = a.meshes;
  // Only the light environment's objects make the box: BeaconTown's sky
  // dome (its shadow cast off) and beacon beams (their materials' cast
  // off) stay out, and the exe's box there is the town's. [ORACLE2 ep201
  // BeaconTown, tag walk2-struggle: BufferShadow's scene box]
  if (!castsEnvShadow(f, a)) return;
  final meshes = a.meshes;
  for (var mi = 0; mi < meshes.length; mi++) {
    final stem = meshes[mi];
    if (meshHidden(f, a, stem)) continue;
    final mesh = f.builder.assets.streams(stem);
    final box = mesh?.boundingBox;
    // Only meshes with shadow batches count (the sky's clouds have none
    // and stay out of the oracle's scene box). [ORACLE2 A2 capture]
    if (box == null || !mesh!.hasShadowBatches) continue;
    final m = _worldBox(boxes[a.name] ??= {}, stem, a.world, box);
    for (var i = 0; i < 3; i++) {
      if (_f(b[i] - m.box[i]) >= 0) b[i] = m.box[i];
      if (_f(b[3 + i] - m.box[3 + i]) < 0) b[3 + i] = m.box[3 + i];
    }
    u.any = true;
  }
  // A union of no mesh holds wherever the agent stands.
  if (u.any) u.placeVersion = a.placeVersion;
}

/// An agent's union of its meshes' world boxes in the scene box
/// ([_agentUnion]) and what it was made under.
final class _AgentUnion {
  // alloc: with the agent's union
  final box = Float64List(6);
  bool any = false;
  SceneAgent? agent;
  int keysVersion = -1, placeVersion = -1;
  Object? keysSet, meshes;

  /// Whether [a]'s keys, mesh list and, for a union of meshes, its place
  /// are those the union was made under. An agent whose source gives no
  /// keys' version never holds.
  bool holds(SceneAgent a) =>
      keysVersion >= 0 &&
      identical(agent, a) &&
      a.keysVersion == keysVersion &&
      identical(a.keysSet, keysSet) &&
      identical(a.meshes, meshes) &&
      (!any || placeVersion >= 0 && a.placeVersion == placeVersion);
}

/// The agents' unions by agent number. Agents without a number share one
/// union, made again each time.
final class _AgentUnions {
  // alloc: once per frame memory
  final _byId = <_AgentUnion?>[];

  /// The unions of the scene box by the places of the agents.
  // alloc: once per frame memory
  final scene = _SceneUnions();
  // alloc: once per frame memory
  final _unnumbered = _AgentUnion();

  _AgentUnion of(SceneAgent a) {
    final id = a.id;
    if (id < 0) return _unnumbered..agent = null;
    if (id >= _byId.length) _grow(id);
    return _byId[id] ??= _newUnion();
  }

  // alloc-cold: an agent's first union
  _AgentUnion _newUnion() => _AgentUnion();

  // alloc-cold: a number past the list's length
  void _grow(int id) =>
      _byId.length = id + 1 > _byId.length * 2 ? id + 1 : _byId.length * 2;
}

final _unions = Expando<_AgentUnions>('s2 scene box unions');

/// The agents' unions of the scene box by their places in the agent list
/// [agents], as of the source's walk [walk]: whether each has a box and its
/// box. [every] is set when the next frame makes every agent's union.
final class _SceneUnions {
  List<SceneAgent>? agents;
  int walk = -1;
  bool every = true;
  // alloc: once per frame memory
  var anys = Uint8List(0);
  // alloc: once per frame memory
  var boxes = Float64List(0);

  /// The frames that walk every agent without keeping the rows still to come.
  int plain = 0;

  /// The stamp of each place's last union in a frame of changes.
  // alloc: once per frame memory
  var seen = Int32List(0);
  int seenStamp = 0;

  /// Each agent's place by its number, -1 for none.
  // alloc: once per frame memory
  var _placeOf = Int32List(0);

  /// Starts the unions of [n] agents, none placed yet.
  void begin(int n) {
    every = false;
    if (anys.length < n) _grow(n);
    _placeOf.fillRange(0, _placeOf.length, -1);
  }

  // alloc-cold: more agents than any list before
  void _grow(int n) {
    anys = Uint8List(n * 2);
    boxes = Float64List(n * 12);
    seen = Int32List(n * 2);
  }

  void placeAt(int id, int at) {
    if (id >= _placeOf.length) _growPlaces(id);
    _placeOf[id] = at;
  }

  // alloc-cold: an agent number past the places
  void _growPlaces(int id) {
    final n = id + 1 > _placeOf.length * 2 ? id + 1 : _placeOf.length * 2;
    _placeOf = Int32List(n)
      ..fillRange(0, n, -1)
      ..setRange(0, _placeOf.length, _placeOf);
  }

  /// The place of the agent of number [id], -1 for none.
  int placeOf(int id) => id >= 0 && id < _placeOf.length ? _placeOf[id] : -1;
}

/// The key light's skinned casters of a shadow draw list in the light
/// environment's order, newest agent first ([_newestFirst]), by runs of one
/// agent and mesh. A run has a key, a mesh box and the indices of its draws
/// in [picks] from its place in [starts] to the next run's.
final class _CasterRuns {
  List<MeshDraw>? _draws;
  Object? _agents;
  int _groups = -1;
  bool _rows = false;
  // alloc: once per frame memory, as the lists below
  final keys = KeptList<(String, String)>();
  // alloc: once per frame memory
  final boxes = KeptList<List<double>>();
  // alloc: once per frame memory
  final starts = KeptList<int>();
  // alloc: once per frame memory
  final picks = KeptList<int>();

  /// Each run's kept world box with the agent and the place version that it
  /// holds for.
  // alloc: once per frame memory
  final worldBoxes = KeptList<_WorldBox?>();
  // alloc: once per frame memory
  final places = KeptList<int>();
  // alloc: once per frame memory
  final owners = KeptList<SceneAgent?>();

  /// Makes the runs of [draws] again unless they are those of the same
  /// list, agents, key light groups [keyGroups] and rows setting.
  void update(BuildFrame f, List<MeshDraw> draws, int keyGroups) {
    final list = f.source.agents, rows = f.builder.rows;
    if (identical(_draws, draws) &&
        identical(_agents, list) &&
        _groups == keyGroups &&
        _rows == rows) {
      return;
    }
    _draws = draws;
    _agents = list;
    _groups = keyGroups;
    _rows = rows;
    keys.clear();
    boxes.clear();
    starts.clear();
    picks.clear();
    worldBoxes.clear();
    places.clear();
    owners.clear();
    SceneAgent? lastAgent;
    String? lastStem;
    final order = _newestFirst(f, draws);
    for (var oi = 0; oi < draws.length; oi++) {
      final d = draws[order[oi]];
      if (!d.castsEnvShadow) continue;
      // A caster's groups must meet those the key light lights (Groups).
      // [formats/s2/lighting.md "Light groups"]
      if (d.groupMask & keyGroups == 0) continue;
      final box = d.mesh.boundingBox;
      if (box == null) continue;
      // With rows the unskinned casters are the cascade pass's rows, their
      // reach tested on the GPU (cascadeRowDraws).
      if (rows && !d.skinned) continue;
      if (!identical(d.agent, lastAgent) || d.stem != lastStem) {
        lastAgent = d.agent;
        lastStem = d.stem;
        // The key made once per agent and mesh (perf: a record per run).
        keys.add(
          (_keys[d.agent.name] ??= {})[d.stem] ??= (d.agent.name, d.stem),
        );
        boxes.add(box);
        starts.add(picks.length);
        worldBoxes.add(null);
        places.add(-1);
        owners.add(null);
      }
      picks.add(order[oi]);
    }
    starts.add(picks.length);
  }
}

final _runs = Expando<_CasterRuns>('s2 caster runs');

/// Last frame's rotation list again while [rot] holds its values, else
/// [rot]'s copy. The casters' boxes find a held rotation by identity.
Float64List _sameRotation(List<double> rot) {
  final had = _keptRotation;
  if (had != null && _sameDoubles(had, rot)) return had;
  // alloc: a key light that turned
  return _keptRotation = Float64List.fromList(rot);
}

Float64List? _keptRotation;

/// [groups]' group of [key], last frame's (emptied) when it had one.
_Group _groupOf(
  KeptMap<(String, String), _Group> groups,
  (String, String) key,
) {
  final had = groups[key];
  if (had != null) return had;
  final g = _groupsLast.remove(key) ?? _Group();
  g.draws.clear();
  return groups[key] = g;
}

/// A caster group: its draws gathered this frame and its kept caster.
final class _Group {
  final draws = KeptList<MeshDraw>();
  ShadowCaster? caster;
  int slot = -1;
}

final _slotsTaken = KeptSet<int>();

var _groupsNow = KeptMap<(String, String), _Group>();
var _groupsLast = KeptMap<(String, String), _Group>();
final _casterScratch = KeptList<ShadowCaster>();
List<ShadowCaster>? _casters;

/// [_build]'s scratch, kept from frame to frame (perf: the maps, set and
/// lists were new each frame): the casters by agent and mesh, whether each
/// reaches the view, and [_newestFirst]'s agents, run starts and order.
final _reach = KeptMap<(String, String), bool>();
final _seen = KeptSet<SceneAgent>.identity();
final _keys = <String, Map<String, (String, String)>>{};
var _starts = Int32List(64), _order = Int32List(256);

/// [draws]' indices with their agents in reverse order, each agent's draws
/// in their own order: the first draws.length of the list returned (until
/// the next call). The draws come in agent order (meshDraws), so its runs
/// are taken last first, without a sort over every draw; a list out of
/// agent order is sorted.
Int32List _newestFirst(BuildFrame f, List<MeshDraw> draws) {
  if (_order.length < draws.length) _order = Int32List(draws.length * 2);
  // Each agent's draws together (meshDraws' order): its runs, last first,
  // without ranking every draw by name.
  final seen = _seen..clear();
  var starts = _starts, n = 0;
  SceneAgent? last;
  var runs = true;
  for (var i = 0; i < draws.length; i++) {
    final a = draws[i].agent;
    if (identical(a, last)) continue;
    if (!seen.add(a)) {
      runs = false;
      break;
    }
    if (n == starts.length) {
      starts = _starts = Int32List(n * 2)..setAll(0, starts);
    }
    starts[n++] = i;
    last = a;
  }
  if (runs && _inAgentOrder(f, draws, starts, n)) {
    final out = _order;
    var end = draws.length, at = 0;
    for (var r = n - 1; r >= 0; r--) {
      for (var i = starts[r]; i < end; i++) {
        out[at++] = i;
      }
      end = starts[r];
    }
    return out;
  }
  return _order..setAll(0, _newestFirstRanked(f, draws));
}

/// Whether the first [n] runs starting at [starts] come in the frame's agent
/// order.
bool _inAgentOrder(
  BuildFrame f,
  List<MeshDraw> draws,
  Int32List starts,
  int n,
) {
  var r = 0;
  final agents = f.source.agents;
  for (var i = 0; i < agents.length; i++) {
    if (r == n) return true;
    if (identical(draws[starts[r]].agent, agents[i])) r++;
  }
  return r == n;
}

List<int> _newestFirstRanked(BuildFrame f, List<MeshDraw> draws) {
  final agentOrder = <String, int>{};
  for (final (i, a) in f.source.agents.indexed) {
    agentOrder[a.name] = i;
  }
  final rank = Int32List(draws.length);
  var sorted = true;
  for (var i = 0; i < draws.length; i++) {
    rank[i] = agentOrder[draws[i].agent.name]!;
    if (i > 0 && rank[i] < rank[i - 1]) sorted = false;
  }
  if (!sorted) {
    return List.generate(draws.length, (i) => i)..sort((x, y) {
      final byAgent = rank[y].compareTo(rank[x]);
      return byAgent != 0 ? byAgent : x.compareTo(y);
    });
  }
  final out = <int>[];
  var end = draws.length;
  while (end > 0) {
    var start = end - 1;
    while (start > 0 && rank[start - 1] == rank[end - 1]) {
      start--;
    }
    for (var i = start; i < end; i++) {
      out.add(i);
    }
    end = start;
  }
  return out;
}

/// A mesh's box through its agent's world matrix, kept from frame to frame
/// while the matrix holds bit for bit: the union of its eight corners in
/// float32 (min, max) and its light-space rectangle under the last rotation.
class _WorldBox {
  _WorldBox(this.world, this.box);
  final Float32List world;
  final Float64List box;
  Float64List? _rot;
  final _rect = Float64List(4);
  Float64List? _corners;

  /// The rotation list that [_rect] was last given for. A list of
  /// [_sameRotation] holds its values.
  Object? _rotOf;

  /// The corners' x, y rectangle through rotation [rot] ([_boxRect]),
  /// written in place: callers read it at once (perf: a copy of the
  /// rotation and the rectangle per moved box a frame).
  List<double> rect(List<double> rot) {
    if (identical(rot, _rotOf)) return _rect;
    _rotOf = rot;
    final had = _rot;
    if (had != null && _sameDoubles(had, rot)) return _rect;
    final r = had != null && had.length == rot.length
        ? had
        : _rot = Float64List(rot.length);
    r.setAll(0, rot);
    _rect4Into(_corners!, rot, _rect);
    return _rect;
  }
}

/// The kept [_WorldBox] of mesh [stem] in [byStem] under [world], made
/// again when the matrix moved.
_WorldBox _worldBox(
  Map<String, _WorldBox> byStem,
  String stem,
  Float32List world,
  List<double> box,
) {
  final had = byStem[stem];
  if (had != null && _sameBits(had.world, world)) return had;
  // The moved mesh's box refilled in place (perf: a box, its world copy
  // and five lists per moved mesh a frame); the corners as the scratch
  // point gives them, the same values a second transform gave.
  final m = had != null && had.world.length == world.length
      ? (had
          ..world.setAll(0, world)
          .._rot = null
          .._rotOf = null)
      : _WorldBox(Float32List.fromList(world), Float64List(6));
  final b = m.box
    ..fillRange(0, 3, double.infinity)
    ..fillRange(3, 6, -double.infinity);
  final corners = m._corners ??= Float64List(24);
  final p = _point;
  for (var k = 0; k < 8; k++) {
    final x = box[(k & 1) * 3];
    final y = box[1 + ((k >> 1) & 1) * 3];
    final z = box[2 + ((k >> 2) & 1) * 3];
    _toWorldInto(world, x, y, z, p);
    for (var i = 0; i < 3; i++) {
      if (_f(b[i] - p[i]) >= 0) b[i] = p[i];
      if (_f(b[3 + i] - p[i]) < 0) b[3 + i] = p[i];
      corners[k * 3 + i] = p[i];
    }
  }
  return byStem[stem] = m;
}

/// Each agent's meshes' kept world boxes, by agent and mesh.
final _boxes = Expando<Map<String, Map<String, _WorldBox>>>('s2 world boxes');

bool _sameBits(Float32List a, Float32List b) => sameFloat32Bits(a, b);

bool _sameDoubles(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
}

/// [_rect] of eight points given as x, y, z triples, its sums and
/// comparisons in its order over locals (perf: eight point lists, two more
/// and a boxed double per bound written, per moved box a frame).
void _rect4Into(Float64List xyz, List<double> rot, Float64List out) {
  var x0 = double.infinity, y0 = double.infinity;
  var x1 = -double.infinity, y1 = -double.infinity;
  final r0 = rot[0], r4 = rot[4], r8 = rot[8];
  final r1 = rot[1], r5 = rot[5], r9 = rot[9];
  for (var k = 0; k < 8; k++) {
    final px = xyz[k * 3], py = xyz[k * 3 + 1], pz = xyz[k * 3 + 2];
    final vx = px * r0 + py * r4 + pz * r8;
    if (vx < x0) x0 = vx;
    if (vx > x1) x1 = vx;
    final vy = px * r1 + py * r5 + pz * r9;
    if (vy < y0) y0 = vy;
    if (vy > y1) y1 = vy;
  }
  out
    ..[0] = x0
    ..[1] = y0
    ..[2] = x1
    ..[3] = y1;
}

/// The point (x, y, z) through a world matrix (Matrix4 storage, the exe's
/// row-vector layout), summed x, y, z, then translation, in float32, into
/// [out].
void _toWorldInto(
  Float32List w,
  double x,
  double y,
  double z,
  List<double> out,
) {
  for (var j = 0; j < 3; j++) {
    out[j] = _f(
      _f(_f(_f(x * w[j]) + _f(y * w[4 + j])) + _f(z * w[8 + j])) + w[12 + j],
    );
  }
}

/// [_toWorldInto]'s point, reused: the scene box takes eight per mesh.
final _point = Float64List(3);

/// The oracle's frame draws exactly its fourteen casters, in its order, by
/// this test with the group and order rules above.
/// [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650, pass 46]
/// The key light's view rotation and the light-space x, y rectangle of the
/// camera's frustum from its near to its far plane: the cascade camera's
/// sides, which the exe fits around the view before culling the casters
/// by their boxes (its depth reaches the whole scene box). [formats/s2/frame.md]
(List<double>, List<double>) _viewRect(BuildFrame f) =>
    _rects[f] ??= _viewRectOf(f);

final _rects = Expando<(List<double>, List<double>)>('s2 caster reach');

/// The key light's rotation rows and the view's light-space rectangle the
/// cascade casters' reach is tested by ([_viewRect]).
(List<double>, List<double>) casterReach(BuildFrame f) => _viewRect(f);

/// The frame's unskinned key-light casters, the cascade pass's rows (the
/// own-renderer design, R0d): the shadow batches that cast env-light
/// shadows in a group the key light lights and have a box, in meshDraws'
/// order, their reach left to the GPU's culling.
List<MeshDraw> cascadeRowDraws(BuildFrame f) {
  final keyGroups = _shadowKey(f)?.groups ?? 0xff;
  final all = meshDraws(f, shadow: true);
  // Last frame's while the shadow batches and the key light's groups hold.
  if (identical(all, _rowsFrom) && keyGroups == _rowsGroups) return _rowDraws;
  _rowsFrom = all;
  _rowsGroups = keyGroups;
  cascadeRowsVersion++;
  // In kept scratch, by index (perf: a list grown from empty a frame).
  final out = _rowDraws..clear();
  for (var i = 0; i < all.length; i++) {
    final d = all[i];
    if (!d.skinned &&
        d.castsEnvShadow &&
        d.groupMask & keyGroups != 0 &&
        d.mesh.boundingBox != null) {
      out.add(d);
    }
  }
  return out;
}

final _rowDraws = KeptList<MeshDraw>();
List<MeshDraw>? _rowsFrom;
int _rowsGroups = -1;

/// Moves with each change of [cascadeRowDraws]'s list.
int cascadeRowsVersion = 0;

/// The key light the cascades are drawn for: the first key light with a
/// shadow (shadowCells), whose groups and rotation pick its casters. Ep202's
/// forest and spire list the clouds' unshadowed `light_CLD_dir` (group 7)
/// first, ahead of the moon or sun key (groups 0 and 3); the clouds' group
/// holds none of the scenes' casters, and the exe's sun shadows the
/// spire's interior. [ORACLE2 ep202 Wonderland Spire debug start, frame
/// 16517] Without a shadowing key light, the first key light (no cascades
/// draw then).
EnvLight? _shadowKey(BuildFrame f) =>
    shadowCells(f).keyLight ??
    (f.lights.keyLights.isEmpty ? null : f.lights.keyLights.first);

(List<double>, List<double>) _viewRectOf(BuildFrame f) {
  final lights = f.lights.keyRotations;
  final rot = viewMatrix(
    shadowCells(f).keyRotation ??
        (lights.isEmpty ? const [0, 0, 0, 1] : lights.first),
    const [0, 0, 0],
  );
  final cam = f.view;
  final inv = matrixInverse(viewMatrix(cam.rotation, cam.position));
  final ty = ucrt.tanf(_f(_f(cam.fovY) * 0.5)), tx = ty * cam.aspect;
  final corners = <List<double>>[];
  for (final d in [cam.near, cam.far]) {
    for (final (sx, sy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
      final v = [sx * tx * d, sy * ty * d, -d];
      corners.add([
        for (var j = 0; j < 3; j++)
          v[0] * inv[j] + v[1] * inv[4 + j] + v[2] * inv[8 + j] + inv[12 + j],
      ]);
    }
  }
  return (rot, _rect(corners, rot));
}

/// x0, y0, x1, y1 of [points] through rotation [rot] (row vectors).
List<double> _rect(List<List<double>> points, List<double> rot) {
  final r = [
    double.infinity,
    double.infinity,
    -double.infinity,
    -double.infinity,
  ];
  for (final p in points) {
    for (var k = 0; k < 2; k++) {
      final v = p[0] * rot[k] + p[1] * rot[4 + k] + p[2] * rot[8 + k];
      if (v < r[k]) r[k] = v;
      if (v > r[k + 2]) r[k + 2] = v;
    }
  }
  return r;
}

bool _overlaps(List<double> a, List<double> b) =>
    a[0] <= b[2] && b[0] <= a[2] && a[1] <= b[3] && b[1] <= a[3];

/// CS_CullShadowCasters's mesh bounds: per batch the mesh's bounding
/// sphere (local centre, radius) and the batch's first index and triangle
/// count. [ORACLE2 ep201 Treasure Room Intro, eids 1624–1650]
/// Kept per mesh and batch list: the runner uploads a buffer once per
/// object.
Uint8List meshBounds(ShadowCaster c) => c._bounds ??= _boundsOf(c);

Uint8List _boundsOf(ShadowCaster c) {
  final mesh = c.draws.first.mesh;
  final key = [for (final d in c.draws) d.batchIndex].join(',');
  return (_bounds[mesh] ??= {})[key] ??= _meshBounds(c);
}

final _bounds = Expando<Map<String, Uint8List>>('s2 caster mesh bounds');

Uint8List _meshBounds(ShadowCaster c) {
  final out = ByteData(c.draws.length * 32);
  for (final (i, d) in c.draws.indexed) {
    final s = d.mesh.boundingSphere ?? const [0.0, 0.0, 0.0, 0.0];
    for (var k = 0; k < 4; k++) {
      out.setFloat32(i * 32 + k * 4, s[k], Endian.little);
    }
    out
      ..setUint32(i * 32 + 16, d.batch.startIndex, Endian.little)
      ..setUint32(i * 32 + 20, d.batch.numIndices ~/ 3, Endian.little);
  }
  return out.buffer.asUint8List();
}
