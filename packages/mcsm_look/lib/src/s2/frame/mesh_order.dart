import 'dart:math' as math;

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../msvc_sort.dart';
import 'frame_builder.dart';
import 'mesh_draws.dart';

// Each render list executes sorted: its instances in an array, std::sort
// ascending on a 64-bit key the mesh draw packs per pass (formats/s2/
// frame.md "Which batches draw"). The list holds the scene's agents last
// first, each agent's batches in order (the treasure room's tied blended
// draws stand in that order). [EXE2 0x14036a3b0, 0x14052ab80, 0x14052b0c0]
// [ORACLE2 ep201 Treasure Room Intro]

/// [draws] as the list holds them: agents last first, batches in order.
List<S2MeshDraw> _listOrder(List<S2MeshDraw> draws) {
  final byAgent = <String, List<S2MeshDraw>>{};
  for (final d in draws) {
    (byAgent[d.agent.name] ??= []).add(d);
  }
  return [for (final ds in byAgent.values.toList().reversed) ...ds];
}

/// The draw's view depth: its mesh's bounding-sphere centre along the
/// camera's forward axis (the render object's depth; which point the exe
/// takes is not traced). [INF]
double _depth(S2Frame f, S2MeshDraw d) {
  final p = f.cameraState.position, q = f.cameraState.rotation;
  // The camera looks along its local +Z (camera_buffer.dart).
  final x = q[0], y = q[1], z = q[2], w = q[3];
  final fx = 2 * (x * z + w * y), fy = 2 * (y * z - w * x);
  final fz = 1 - 2 * (x * x + y * y);
  final b = d.meshBox, m = d.agent.world;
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

int _layer(S2MeshDraw d) =>
    s2Float(d.agent.keys, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) +
    0x8000;

/// The opaque depth key (G-buffer, shadow maps): the depth fraction in ten
/// bits, near first. [EXE2 0x14052a870]
int _opaqueKey(double d) => (_fraction(d) * 1023).truncate() << 36;

/// The blended key below its kind (3 for every blended draw, so left
/// out): Render Layer, the depth fraction reversed in ten bits (far first)
/// and the sub-index (the batch index + 2, clamped to ten bits, as S1's).
/// [EXE2 0x14052a760]
int _alphaKey(S2MeshDraw d, double depth) {
  final far = (ucrt.r32(1 - _fraction(depth)) * 1023).truncate();
  final sub = math.min(d.batchIndex + 2, 0x3ff);
  return (_layer(d) << 10 | far) << 10 | sub;
}

/// The main pass's opaque key: kind (2 for the alpha-test blend modes, else
/// 0), Render Layer, then the program and the material instance. The exe
/// takes bits 8–25 of their addresses there; the port ranks them by first
/// use in list order instead. [EXE2 0x14052a8c0] [INF]
List<S2MeshDraw> _mainOrder(
  List<S2MeshDraw> list,
  String Function(S2MeshDraw) program,
) {
  final programs = <String, int>{}, materials = <String, int>{};
  final keys = <S2MeshDraw, (int, int, int, int)>{};
  for (final d in list) {
    final p = programs.putIfAbsent(program(d), () => programs.length);
    final m = materials.putIfAbsent(
      '${d.agent.name}/${d.stem}/${d.batch.material}',
      () => materials.length,
    );
    final kind = const {2, 3, 4, 10, 11, 12, 13, 14}.contains(d.blendMode)
        ? 2
        : 0;
    keys[d] = (kind, _layer(d), p, m);
  }
  bool less(S2MeshDraw a, S2MeshDraw b) {
    final x = keys[a]!, y = keys[b]!;
    if (x.$1 != y.$1) return x.$1 < y.$1;
    if (x.$2 != y.$2) return x.$2 < y.$2;
    if (x.$3 != y.$3) return x.$3 < y.$3;
    return x.$4 < y.$4;
  }

  final v = [...list];
  msvcSort(v, less);
  return v;
}

/// The G-buffer's draw order: the opaque depth key over the list.
List<S2MeshDraw> s2SortOpaque(S2Frame f, List<S2MeshDraw> draws) {
  final v = _listOrder(draws);
  final key = {for (final d in v) d: _opaqueKey(_depth(f, d))};
  msvcSort(v, (a, b) => key[a]! < key[b]!);
  return v;
}

/// The main pass's opaque order (see [_mainOrder]); [program] names a
/// draw's program.
List<S2MeshDraw> s2SortMain(
  S2Frame f,
  List<S2MeshDraw> draws,
  String Function(S2MeshDraw d) program,
) => _mainOrder(_listOrder(draws), program);

/// The main pass's blended draws by the blended key.
List<S2MeshDraw> s2SortTranslucent(S2Frame f, List<S2MeshDraw> draws) {
  final v = _listOrder(draws);
  final key = {for (final d in v) d: _alphaKey(d, _depth(f, d))};
  msvcSort(v, (a, b) => key[a]! < key[b]!);
  return v;
}

/// The blended key of a draw on Render Layer [layer] at view depth
/// [depth] with sub-index [sub] (the UI views' texts sort with their
/// meshes by it; formats/s2/frame.md "Which batches draw").
int s2BlendedKey(int layer, double depth, int sub) {
  final l = layer.clamp(-0x8000, 0x7fff) + 0x8000;
  final far = (ucrt.r32(1 - _fraction(depth)) * 1023).truncate();
  return (l << 10 | far) << 10 | math.min(sub, 0x3ff);
}

/// [d]'s blended key in [f]'s view, and its view depth.
(int, double) s2MeshBlendedKey(S2Frame f, S2MeshDraw d) {
  final depth = _depth(f, d);
  return (_alphaKey(d, depth), depth);
}
