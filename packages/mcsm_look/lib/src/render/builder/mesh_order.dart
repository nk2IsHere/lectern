import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_kept/prismarine_kept.dart';

import '../frame_source.dart';
import '../msvc_sort.dart';
import 'effect_passes.dart';
import 'mesh_draws.dart';

// Each render list executes sorted: its instances in an array, std::sort
// ascending on a 64-bit key the mesh draw packs per pass (formats/s2/
// frame.md "Which batches draw"). The list holds the scene's agents last
// first, each agent's batches in order (the treasure room's tied blended
// draws stand in that order). [formats/s2/frame.md]
// [ORACLE2 ep201 Treasure Room Intro]

/// [draws] as the list holds them: agents last first, batches in order.
/// The draws come with each agent's together (meshDraws' order, kept by
/// the filters), so the agents' runs are taken last first; a list where an
/// agent comes back after another is grouped by name.
///
/// Into kept scratch, valid until the next call (every caller sorts or
/// walks it at once; perf: a list per sort a frame).
List<MeshDraw> _listOrder(List<MeshDraw> draws) {
  final out = _listOut..clear();
  if (draws.isEmpty) return out;
  // The runs found in kept scratch, the list made once at its length
  // (perf: a set, the starts and a list grown by ranges per call).
  final starts = _runStarts..clear();
  final seen = _runSeen..clear();
  SceneAgent? last;
  for (var i = 0; i < draws.length; i++) {
    final a = draws[i].agent;
    if (identical(a, last)) continue;
    if (!seen.add(a)) return _listOrderByName(draws);
    starts.add(i);
    last = a;
  }
  var end = draws.length;
  for (var r = starts.length - 1; r >= 0; r--) {
    for (var i = starts[r]; i < end; i++) {
      out.add(draws[i]);
    }
    end = starts[r];
  }
  return out;
}

final _listOut = KeptList<MeshDraw>();
final _runStarts = KeptList<int>();
final _runSeen = KeptSet<SceneAgent>.identity();

List<MeshDraw> _listOrderByName(List<MeshDraw> draws) {
  final byAgent = <String, List<MeshDraw>>{};
  for (final d in draws) {
    (byAgent[d.agent.name] ??= []).add(d);
  }
  final out = _listOut..clear();
  for (final ds in byAgent.values.toList().reversed) {
    out.addAll(ds);
  }
  return out;
}

/// The draw's view depth: its render object's centre along the camera's
/// forward axis, one point for all of an agent's batches, so they keep
/// their batch order among themselves (formats/s2/frame.md "Which batches
/// draw"). The exe's point is the object's sphere centre through its
/// world; the centre of its meshes' box union stands in for it. [INF]
double _depth(BuildFrame f, MeshDraw d) {
  final p = f.cameraState.position, q = f.cameraState.rotation;
  // The camera looks along its local +Z (camera_buffer.dart).
  final x = q[0], y = q[1], z = q[2], w = q[3];
  final fx = 2 * (x * z + w * y), fy = 2 * (y * z - w * x);
  final fz = 1 - 2 * (x * x + y * y);
  final b = d.viewBox, m = d.agent.world;
  final cx = (b[0] + b[3]) / 2, cy = (b[1] + b[4]) / 2, cz = (b[2] + b[5]) / 2;
  final wx = cx * m[0] + cy * m[4] + cz * m[8] + m[12];
  final wy = cx * m[1] + cy * m[5] + cz * m[9] + m[13];
  final wz = cx * m[2] + cy * m[6] + cz * m[10] + m[14];
  return (wx - p[0]) * fx + (wy - p[1]) * fy + (wz - p[2]) * fz;
}

/// min(max(d, 0), 200) / 200 in float, the keys' depth fraction.
double _fraction(double d) {
  final c = d >= 0 ? (d - 200 >= 0 ? 200.0 : ucrt.r32(d)) : 0.0;
  return ucrt.r32(c * ucrt.r32(0.005));
}

int _layer(MeshDraw d) => d.renderLayer;

/// The opaque depth key (G-buffer, shadow maps): the depth fraction in ten
/// bits, near first. [formats/s2/frame.md]
int _opaqueKey(double d) => (_fraction(d) * 1023).truncate() << 36;

/// The blended key below its kind (3 for every blended draw, so left
/// out): Render Layer, the depth fraction reversed in ten bits (far first)
/// and the sub-index (the batch index + 2, clamped to ten bits, as S1's).
/// [formats/s2/frame.md]
int _alphaKey(MeshDraw d, double depth) {
  final far = (ucrt.r32(1 - _fraction(depth)) * 1023).truncate();
  final sub = math.min(d.batchIndex + 2, 0x3ff);
  return (_layer(d) << 10 | far) << 10 | sub;
}

/// The main pass's opaque key: kind (2 for the alpha-test blend modes, else
/// 0), Render Layer, then the program and the material instance. The exe
/// takes bits 8–25 of their addresses there. Programs rank by their key
/// (CRC, static, then dynamic features, the order of the packs' program
/// tables), as the exe makes its program objects in table order when it
/// loads the packs [INF]: at the sea temple's door the slot's glowOn mesh
/// (CRC 9f5e…) draws over the coincident glowOff (6d31…), whose colour
/// would otherwise take the glow's place (formats/s2/frame.md "Which
/// batches draw"). Material instances rank by first use in list order.
/// [ORACLE2 ep201 Sea Temple Exterior, use_slot_1 1.83 s]
List<MeshDraw> _mainOrder(
  List<MeshDraw> list,
  String Function(MeshDraw) program,
) {
  final programs = _programs..clear();
  _programNames.clear();
  // The material object is the slice's one per mesh and index; ranked per
  // agent (its draws come together, the agent's table found once a run).
  // The tables are kept by agent name and emptied on their first use in a
  // call (perf: a map per agent a frame).
  final call = ++_calls;
  var nMaterials = 0;
  SceneAgent? last;
  _Ranks? ranks;
  // Kind, layer, program and material rank packed high to low (2, 16, 22
  // and 22 bits): one integer compares as the four in turn. In a typed
  // list: a list of objects boxed each (they pass 31 bits).
  if (_keys.length < list.length) _keys = Int64List(list.length * 2);
  final keys = _keys;
  for (var i = 0; i < list.length; i++) {
    final d = list[i];
    if (!identical(d.agent, last)) {
      last = d.agent;
      ranks = _materials[d.agent.name] ??= _Ranks();
      if (ranks.call != call) {
        ranks
          ..call = call
          ..of.clear();
      }
    }
    // Looked up and added without putIfAbsent's closures: two per draw a
    // frame, and their context (perf).
    final name = program(d);
    var p = programs[name];
    if (p == null) {
      programs[name] = p = programs.length;
      _programNames.add(name);
    }
    final of = ranks!.of;
    var rank = of[d.material];
    if (rank == null) of[d.material] = rank = nMaterials++;
    keys[i] =
        (_alphaTestModes.contains(d.blendMode) ? 2 : 0) << 60 |
        _layer(d) << 44 |
        p << 22 |
        rank;
  }
  // The programs' ranks by key: their names are the key in fixed-width
  // hex (`Mesh/<crc>.q<quality>.s<static>.d<dynamic>…`), so they sort as
  // the tables do.
  final byKey = _programsByKey
    ..clear()
    ..addAll(_programNames);
  byKey.sort();
  final rankOf = _programRank..clear();
  for (var j = 0; j < byKey.length; j++) {
    rankOf.add(0);
  }
  for (var j = 0; j < byKey.length; j++) {
    rankOf[programs[byKey[j]]!] = j;
  }
  const programMask = (1 << 22) - 1;
  for (var i = 0; i < list.length; i++) {
    final k = keys[i];
    final p = k >> 22 & programMask;
    keys[i] = k & ~(programMask << 22) | rankOf[p] << 22;
  }
  _programNames.clear();
  return _mainSorted(list, keys);
}

/// Returns [_sortedBy] of the main pass's draws, last call's order again
/// while the draws and their keys are last call's.
List<MeshDraw> _mainSorted(List<MeshDraw> list, Int64List keys) {
  final n = list.length;
  final had = _mainDraws;
  var same = had.length == n;
  for (var i = 0; same && i < n; i++) {
    same = identical(had[i], list[i]) && _mainKeys[i] == keys[i];
  }
  if (same) {
    final out = _sortedOut..clear();
    for (var k = 0; k < n; k++) {
      out.add(list[_mainOrderOf[k]]);
    }
    return out;
  }
  final out = _sortedBy(list, keys);
  had.clear();
  if (_mainKeys.length < n) {
    // alloc: the main pass's draws past the kept tables' length
    _mainKeys = Int64List(n * 2);
    // alloc: as above
    _mainOrderOf = Int32List(n * 2);
  }
  for (var i = 0; i < n; i++) {
    had.add(list[i]);
    _mainKeys[i] = keys[i];
    _mainOrderOf[i] = _order[i];
  }
  return out;
}

/// The main pass's last sorted draws, their keys and their order.
final _mainDraws = KeptList<MeshDraw>();
var _mainKeys = Int64List(0);
var _mainOrderOf = Int32List(0);

/// [_mainOrder]'s tables, kept between calls.
final _programs = KeptMap<String, int>();
final _programNames = KeptList<String>();
final _programsByKey = KeptList<String>();
final _programRank = KeptList<int>();
final _materials = <String, _Ranks>{};
var _keys = Int64List(256);
int _calls = 0;

/// An agent's material ranks and the [_mainOrder] call they are of.
final class _Ranks {
  final of = KeptMap<Object, int>.identity();
  int call = -1;
}

/// [_sorted] over the first list.length of [keys], read unboxed.
List<MeshDraw> _sortedBy(List<MeshDraw> list, Int64List keys) {
  // The order in kept scratch, the result exactly sized (perf: two lists
  // grown through their sizes per sort).
  final n = list.length;
  final order = _order..clear();
  for (var i = 0; i < n; i++) {
    order.add(i);
  }
  _byKeys = keys;
  msvcSort(order, _keyLess);
  _byKeys = null;
  final out = _sortedOut..clear();
  for (var k = 0; k < n; k++) {
    out.add(list[order[k]]);
  }
  return out;
}

/// The sorts' results, kept scratch valid until the next sort (the passes
/// walk each at once).
final _sortedOut = KeptList<MeshDraw>();
final _sortKeys = KeptList<int>();
List<int>? _byList;
bool _listKeyLess(int a, int b) => _byList![a] < _byList![b];

final _order = KeptList<int>();
Int64List? _byKeys;
bool _keyLess(int a, int b) => _byKeys![a] < _byKeys![b];

const _alphaTestModes = {2, 3, 4, 10, 11, 12, 13, 14};

/// [list] sorted by [keys] (one per draw, ascending) with the exe's sort:
/// its indices sort as the draws would, comparing the same keys.
List<MeshDraw> _sorted(List<MeshDraw> list, List<int> keys) {
  final order = _order..clear();
  for (var i = 0; i < list.length; i++) {
    order.add(i);
  }
  _byList = keys;
  msvcSort(order, _listKeyLess);
  _byList = null;
  final out = _sortedOut..clear();
  for (var k = 0; k < order.length; k++) {
    out.add(list[order[k]]);
  }
  return out;
}

/// The G-buffer's draw order: the opaque depth key over the list.
List<MeshDraw> sortOpaque(BuildFrame f, List<MeshDraw> draws) {
  final v = _listOrder(draws);
  final keys = _sortKeys..clear();
  for (var i = 0; i < v.length; i++) {
    keys.add(_opaqueKey(_depth(f, v[i])));
  }
  return _sorted(v, keys);
}

/// The main pass's opaque order (see [_mainOrder]); [program] names a
/// draw's program.
List<MeshDraw> sortMain(
  BuildFrame f,
  List<MeshDraw> draws,
  String Function(MeshDraw d) program,
) => _mainOrder(_listOrder(draws), program);

/// The main pass's blended draws by the blended key, with the depth
/// pre-draws of those that have one ([MeshDraw.predrawsDepth]) as
/// [DepthPreDraw]s.
List<Object> sortTranslucent(BuildFrame f, List<MeshDraw> draws) {
  // An index sort over the keys in list order: the same comparisons as
  // sorting the draws by them (perf: a map of the keys per call).
  final v = _listOrder(draws);
  for (var i = 0; i < v.length; i++) {
    if (v[i].predrawsDepth) return sortBlendedWith(f, draws, const []);
  }
  final keys = _sortKeys..clear();
  for (var i = 0; i < v.length; i++) {
    keys.add(_alphaKey(v[i], _depth(f, v[i])));
  }
  return _sorted(v, keys);
}

/// The main pass's blended list with [others] in it (draws of the list
/// that are not meshes, with their key below the kind: the particle
/// buckets), sorted together by the blended key: the meshes stand first
/// in the list, agents last first, each draw after its depth pre-draw
/// ([DepthPreDraw], sub-index 0, as the exe adds it to the list before the
/// batch's colour draw), then [others] in order [INF the buckets' place in
/// the unsorted list]. Returns meshes, pre-draws and [others]' items in
/// draw order.
List<Object> sortBlendedWith(
  BuildFrame f,
  List<MeshDraw> draws,
  List<(int, Object)> others,
) {
  final key = <Object, int>{};
  final v = <Object>[];
  for (final d in _listOrder(draws)) {
    final depth = _depth(f, d);
    if (d.predrawsDepth) {
      v.add(d.depthPreDraw);
      key[d.depthPreDraw] = blendedKey(d.renderLayer - 0x8000, depth, 0);
    }
    v.add(d);
    key[d] = _alphaKey(d, depth);
  }
  for (final o in others) {
    v.add(o.$2);
    key[o.$2] = o.$1;
  }
  msvcSort(v, (a, b) => key[a]! < key[b]!);
  return v;
}

/// The blended key of a draw on Render Layer [layer] at view depth
/// [depth] with sub-index [sub] (the UI views' texts sort with their
/// meshes by it; formats/s2/frame.md "Which batches draw").
int blendedKey(int layer, double depth, int sub) {
  final l = layer.clamp(-0x8000, 0x7fff) + 0x8000;
  final far = (ucrt.r32(1 - _fraction(depth)) * 1023).truncate();
  return (l << 10 | far) << 10 | math.min(sub, 0x3ff);
}

/// [d]'s blended key in [f]'s view, and its view depth.
(int, double) meshBlendedKey(BuildFrame f, MeshDraw d) {
  final depth = _depth(f, d);
  return (_alphaKey(d, depth), depth);
}
