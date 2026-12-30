// What the space of a scene is cut from, and the cut with its copy on the
// disk.
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:vector_math/vector_math_64.dart';

import 'mesh_parts.dart';
import 'space_cutter.dart';
import 'space_grid.dart';
import 'space_ways.dart';

/// A mesh of a scene, the file `meshes/<stem>.glb` at the matrix [world] of 16
/// floats by columns.
typedef SpaceMesh = ({String stem, Float32List world});

/// The kinds of the surfaces with these textures, `*` for any text. A null
/// [kind] is one that stops nobody.
typedef SpaceRule = ({String? kind, List<String> textures});

/// The parts that a space is cut from. An isolate can receive it. The [box]
/// has the lowest corner and then the highest one. The space has the steps of
/// each of the [walkers].
typedef SpaceSet = ({
  String folder,
  List<SpaceMesh> meshes,
  List<SpaceRule> rules,
  List<double> box,
  double cell,
  List<SpaceWalker> walkers,
});

/// The width of the cells that a space has by default. The blocks of both
/// seasons have parts of a half and a quarter.
const spaceCell = 0.25;

// alloc-cold: once per declarations.
/// Returns the rules of `surfaces.yml` ([Declarations.surfaces]).
List<SpaceRule> declaredSpaceRules(Declarations d) => [
  for (final s in d.surfaces) (kind: s.kind, textures: s.textures),
];

/// The kinds of the surfaces by the names of their base textures.
final class SpaceRules {
  // alloc-cold: once per scene, off the frame.
  SpaceRules(List<SpaceRule> rules)
    : _rules = [
        for (final r in rules)
          (
            r.kind == null ? _nobody : _kinds[r.kind] ?? SpaceKind.solid,
            [for (final p in r.textures) _pattern(p)],
          ),
      ];

  /// The kind of what stops nobody.
  static const _nobody = SpaceKind.free;
  static const _kinds = {
    'solid': SpaceKind.solid,
    'glass': SpaceKind.glass,
    'leaves': SpaceKind.leaves,
    'lava': SpaceKind.lava,
    'water': SpaceKind.water,
    'veil': SpaceKind.veil,
  };
  final List<(int, List<RegExp>)> _rules;
  final _byTexture = <String, int?>{};

  static RegExp _pattern(String p) =>
      RegExp('^${p.split('*').map(RegExp.escape).join('.*')}\$');

  // alloc-cold: as above.
  /// Returns the kind of a surface with the base texture [texture]. Without a
  /// rule it is solid, and nothing when what is behind it shows through.
  int kindOf(String? texture, {required bool blends}) {
    final kind = texture == null
        ? null
        : _byTexture.putIfAbsent(texture, () {
            for (final (kind, patterns) in _rules) {
              if (patterns.any((p) => p.hasMatch(texture))) return kind;
            }
            return null;
          });
    return kind ?? (blends ? _nobody : SpaceKind.solid);
  }
}

/// The size in units under which a mesh is a thing that somebody drops, such as
/// a sword or a shard. It stops nobody and is no floor.
const _smallThing = 0.6;

// alloc-cold: once per scene, off the frame.
/// Reads the surfaces of [set] that lie in its box. The parts of its meshes there
/// that have a light map come into [lit].
List<SpaceSurface> readSpaceSurfaces(SpaceSet set, {List<MeshPart>? lit}) {
  final rules = SpaceRules(set.rules);
  final [x0, y0, z0, x1, y1, z1] = set.box;
  final out = <SpaceSurface>[];
  for (final m in set.meshes) {
    final parts = readMeshParts(
      set.folder,
      m.stem,
      m.world,
      // Who made the set wants the thing in it, such as a chest at rest.
      skinned: true,
    );
    if (parts.isEmpty) continue;
    final low = Vector3.all(double.infinity);
    final high = Vector3.all(double.negativeInfinity);
    for (final p in parts) {
      _widen(p.positions, low, high);
    }
    if (high.x < x0 || high.y < y0 || high.z < z0) continue;
    if (low.x > x1 || low.y > y1 || low.z > z1) continue;
    final size = high - low;
    if (size.x < _smallThing && size.y < _smallThing && size.z < _smallThing) {
      continue;
    }
    for (final p in parts) {
      if (p.lightMap != null) lit?.add(p);
      final kind = rules.kindOf(p.texture, blends: p.blends);
      if (kind == SpaceKind.free) continue;
      out.add((
        positions: p.positions,
        indices: p.indices,
        normals: p.normals,
        kind: kind,
        cutOut: p.alphaCutoff > 0 || p.blends,
      ));
    }
  }
  return out;
}

void _widen(Float32List p, Vector3 low, Vector3 high) {
  for (var i = 0; i + 2 < p.length; i += 3) {
    for (var k = 0; k < 3; k++) {
      final v = p[i + k];
      if (v < low[k]) low[k] = v;
      if (v > high[k]) high[k] = v;
    }
  }
}

// alloc-cold: once per scene, off the frame.
/// Cuts the space of [set]. Returns null for one without a surface in its box. For
/// [lit] see [readSpaceSurfaces].
SpaceGrid? cutSpaceSet(SpaceSet set, {List<MeshPart>? lit}) {
  final [x0, y0, z0, x1, y1, z1] = set.box;
  return cutSpace(
    readSpaceSurfaces(set, lit: lit),
    low: Vector3(x0, y0, z0),
    high: Vector3(x1, y1, z1),
    cell: set.cell,
  );
}
