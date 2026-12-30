// The copy of a scene for the bounce light, from the meshes and textures of the
// sets that the renderer draws.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look.dart';
import 'package:prismarine_gi/prismarine_gi.dart';
import 'package:vector_math/vector_math_64.dart';

import 'bounce_boxes.g.dart';
import 'bounce_grid.dart';
import 'bounce_store.dart';
import 'material_table.dart';

/// The parts that the copy of a scene is built from. An isolate can receive it.
/// Without a [box] the part that is cut is the one of [bounceBoxes], or for a
/// scene that has none there the one that its file gives ([playedBox]). The
/// [fileSizes] are those of the scene's own file and of each mesh.
typedef BounceSet = ({
  String scene,
  List<LookMesh> meshes,
  List<int> fileSizes,
  String materialsText,
  List<double>? box,
  int cells,
  int probes,
});

/// The copy of a scene, its cells and the probes in the open between them for
/// what has no cells, such as characters.
typedef BounceCopy = ({BounceGrid grid, GiVolume probes});

// alloc-cold: once per scene, in an isolate of its own.
/// Returns the copy of [set] from [files] or builds it from the geometry that
/// [read] gives and keeps it there. Returns null for a scene without a mesh in
/// its box.
Future<BounceCopy?> loadBounceCopy(
  BounceSet set,
  BounceStore files,
  Future<SceneGeometry?> Function() read,
) async {
  final name = BounceStore.nameOf(set);
  if (files.read(name) case final had?) return had;
  final scene = await read();
  final copy = scene == null ? null : buildBounceCopy(set, scene);
  if (copy != null) await files.write(name, copy);
  return copy;
}

// alloc-cold: once per scene, in an isolate of its own.
/// Builds the copy of [set] from the geometry of its [scene] or returns null for
/// a scene without a mesh in its box. The text of the materials file gives the light that a block emits.
BounceCopy? buildBounceCopy(BounceSet set, SceneGeometry scene) {
  final known = boxOf(set);
  final played = playedBox(scene.places);
  final grid = _gridOf(set, scene, known ?? played, grows: known == null);
  if (grid == null) return null;
  final probes = _probesOf(grid, played, set.probes);
  return probes.activeCount == 0 ? null : (grid: grid, probes: probes);
}

/// The box that [set] or the table of measured ones gives its scene.
List<num>? boxOf(BounceSet set) => set.box ?? bounceBoxes[set.scene];

// alloc-cold: for a tool.
/// Cuts the whole scene of [set], for a tool that measures its box.
BounceGrid? wholeGridOf(BounceSet set, SceneGeometry scene) =>
    _gridOf(set, scene, null, grows: false);

// alloc-cold: once per scene.
BounceGrid? _gridOf(
  BounceSet set,
  SceneGeometry scene,
  List<num>? b, {
  required bool grows,
}) {
  final table = MaterialTable.read(set.materialsText);
  final textures = <String, GiTexture?>{};
  final meshes = <GiMesh>[], panes = <GiMesh>[];
  for (final p in scene.parts) {
    _add(p, scene, table, textures, meshes, panes);
  }
  if (meshes.isEmpty) return null;
  Vector3 at(int i) =>
      Vector3(b![i].toDouble(), b[i + 1].toDouble(), b[i + 2].toDouble());
  return BounceGrid.of(
    meshes,
    panes: panes,
    min: b == null ? null : at(0),
    max: b == null ? null : at(3),
    most: set.cells,
    grows: grows,
  );
}

// alloc-cold: once per scene.
/// Returns the lowest and the highest corner of the part of a scene that its
/// play uses, from the [places] of its agents, such as people, lamps and
/// cameras. The set around it is a backdrop. Null for a scene with few of them.
List<double>? playedBox(Iterable<ScenePlace> places) {
  final by = [<double>[], <double>[], <double>[]];
  for (final (name: _, :at) in places) {
    // What stands in the origin has no place of its own.
    if (at[0] == 0 && at[2] == 0) continue;
    for (var a = 0; a < 3; a++) {
      by[a].add(at[a]);
    }
  }
  final n = by[0].length;
  if (n < 8) return null;
  for (final b in by) {
    b.sort();
  }
  double at(int axis, double share) => by[axis][(share * (n - 1)).round()];
  return [
    (at(0, 0.06) - _margin).floorToDouble(),
    (at(1, 0.03) - 6).floorToDouble(),
    (at(2, 0.06) - _margin).floorToDouble(),
    (at(0, 0.94) + _margin).ceilToDouble(),
    (at(1, 0.94) + _margin).ceilToDouble(),
    (at(2, 0.94) + _margin).ceilToDouble(),
  ];
}

/// The units around the agents of a scene that count as played.
const _margin = 14.0;

/// The least distance between two probes in units.
const _leastSpacing = 1.5;

// alloc-cold: as above.
/// A regular grid of at most [most] probes over the part of [g] in the box
/// [played], or over all of it. The probes light characters, and over a whole
/// town they would be too far apart for them. A probe in a block moves out of it
/// or is off.
GiVolume _probesOf(BounceGrid g, List<double>? played, int most) {
  final low = g.origin.clone();
  final high = g.origin + Vector3(g.nx * g.cell, g.ny * g.cell, g.nz * g.cell);
  if (played case [final x, final y, final z, final u, final v, final w]) {
    final from = Vector3(x, y, z)..clamp(low, high);
    final to = Vector3(u, v, w)..clamp(low, high);
    final size = to - from;
    if (size.x > 0 && size.y > 0 && size.z > 0) {
      low.setFrom(from);
      high.setFrom(to);
    }
  }
  final Vector3(x: sx, y: sy, z: sz) = high - low;
  var spacing = math.max(
    _leastSpacing,
    math.pow(sx * sy * sz / most, 1 / 3).toDouble(),
  );
  int count(double s) => math.max(2, (s / spacing).floor() + 1);
  while (count(sx) * count(sy) * count(sz) > most) {
    spacing *= 1.02;
  }
  final px = count(sx), py = count(sy), pz = count(sz), n = px * py * pz;
  final first = Vector3(
    low.x + (sx - (px - 1) * spacing) / 2,
    low.y + (sy - (py - 1) * spacing) / 2,
    low.z + (sz - (pz - 1) * spacing) / 2,
  );
  final moves = Float32List(n * 4), active = <int>[];
  for (var i = 0; i < n; i++) {
    final x = first.x + i % px * spacing;
    final y = first.y + (i ~/ px) % py * spacing;
    final z = first.z + i ~/ (px * py) * spacing;
    // Its own place is the best one when it is free, else the freest of the 26
    // around it.
    var best = g.clearance(x, y, z) >= 2 ? 1000 : 0, at = 13;
    for (var c = 0; c < 27 && best < 1000; c++) {
      final d = g.clearance(
        x + ((c % 3) - 1) * 0.3 * spacing,
        y + ((c ~/ 3) % 3 - 1) * 0.3 * spacing,
        z + (c ~/ 9 - 1) * 0.3 * spacing,
      );
      if (d > best) {
        best = d;
        at = c;
      }
    }
    if (best == 0) continue;
    moves
      ..[i * 4] = ((at % 3) - 1) * 0.3 * spacing
      ..[i * 4 + 1] = ((at ~/ 3) % 3 - 1) * 0.3 * spacing
      ..[i * 4 + 2] = (at ~/ 9 - 1) * 0.3 * spacing
      ..[i * 4 + 3] = 1;
    active.add(i);
  }
  final probes = Float32List(n * 4 + active.length * 4)..setAll(0, moves);
  for (var j = 0; j < active.length; j++) {
    probes[n * 4 + j * 4] = active[j].toDouble();
  }
  return GiVolume(
    origin: g.origin,
    cell: g.cell,
    nx: g.nx,
    ny: g.ny,
    nz: g.nz,
    voxels: g.words,
    probeOrigin: first,
    spacing: spacing,
    px: px,
    py: py,
    pz: pz,
    probes: probes,
    activeCount: active.length,
  );
}

// alloc-cold: as above.
/// Adds [part] of [scene] to [solid], or to [panes] when light goes through it.
void _add(
  ScenePart part,
  SceneGeometry scene,
  SurfaceTable table,
  Map<String, GiTexture?> textures,
  List<GiMesh> solid,
  List<GiMesh> panes,
) {
  final stem = part.texture, values = table.ofTexture(stem ?? '');
  // The sky and the painted backgrounds are no blocks.
  if (values.shipped || values.water != null || values.hidden) return;
  if (part.blends && values.glass == null) return;
  (part.blends ? panes : solid).add(
    GiMesh(
      positions: part.positions,
      normals: part.normals,
      uvs: part.uvs,
      indices: part.indices,
      texture: stem == null
          ? null
          : textures.putIfAbsent(
              stem,
              () => switch (scene.textures[stem]) {
                final t? => GiTexture.srgb(t.width, t.height, t.rgba),
                null => null,
              },
            ),
      color: part.color,
      alphaCutoff: part.alphaCutoff,
      doubleSided: part.doubleSided,
      emission: values.emissive > 0 ? _emissionOf(values) : null,
    ),
  );
}

/// The meshes of a scene that send light back. A character moves and gives none.
List<LookMesh> stillMeshes(List<LookMesh> all) => [
  for (final m in all)
    if (!m.stem.startsWith('sk')) m,
];

double Function(double, double, double) _emissionOf(SurfaceValues v) =>
    (r, g, b) => math.sqrt(math.max(r, math.max(g, b))) > v.emissiveFrom
    ? v.emissive
    : 0;
