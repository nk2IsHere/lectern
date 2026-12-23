// The copy of a scene for the bounce light, from the converted meshes and
// textures of the sets that the renderer draws.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart' show readKtx2;
import 'package:prismarine_gi/prismarine_gi.dart';
import 'package:vector_math/vector_math_64.dart';

import 'bounce_boxes.g.dart';
import 'bounce_grid.dart';
import 'bounce_store.dart';
import 'material_table.dart';

/// The parts that the copy of a scene is built from. An isolate can receive it.
/// Without a [box] the part that is cut is the one of [bounceBoxes], or for a
/// scene that has none there the one that its file gives ([playedBox]).
typedef BounceSet = ({
  String scene,
  String folder,
  List<LookMesh> meshes,
  String materialsText,
  List<double>? box,
  int cells,
  int probes,
});

/// The copy of a scene, its cells and the probes in the open between them for
/// what has no cells, such as characters.
typedef BounceCopy = ({BounceGrid grid, GiVolume probes});

// alloc-cold: once per scene, in an isolate of its own.
/// Returns the copy of [set] from [files] or builds it and keeps it
/// there. Returns null for a scene without a mesh in its box.
Future<BounceCopy?> loadBounceCopy(BounceSet set, BounceStore files) async {
  final name = BounceStore.nameOf(set);
  if (files.read(name) case final had?) return had;
  final copy = buildBounceCopy(set);
  if (copy != null) await files.write(name, copy);
  return copy;
}

// alloc-cold: once per scene, in an isolate of its own.
/// Builds the copy of [set] or returns null for a scene without a mesh in its
/// box. The text of the materials file gives the light that a block emits.
BounceCopy? buildBounceCopy(BounceSet set) {
  final known = boxOf(set);
  final played = playedBox(scenePlaces(set.folder, set.scene));
  final grid = _gridOf(set, known ?? played, grows: known == null);
  if (grid == null) return null;
  final probes = _probesOf(grid, played, set.probes);
  return probes.activeCount == 0 ? null : (grid: grid, probes: probes);
}

/// The box that [set] or the table of measured ones gives its scene.
List<num>? boxOf(BounceSet set) => set.box ?? bounceBoxes[set.scene];

// alloc-cold: for a tool.
/// Cuts the whole scene of [set], for a tool that measures its box.
BounceGrid? wholeGridOf(BounceSet set) => _gridOf(set, null, grows: false);

// alloc-cold: once per scene.
BounceGrid? _gridOf(BounceSet set, List<num>? b, {required bool grows}) {
  final table = MaterialTable.read(set.materialsText);
  final textures = <String, GiTexture?>{};
  final meshes = <GiMesh>[], panes = <GiMesh>[];
  for (final m in set.meshes) {
    _meshesOf(set.folder, m, table, textures, meshes, panes);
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

/// The name and the place of an agent.
typedef ScenePlace = ({String name, List<double> at});

// alloc-cold: once per scene.
/// Returns the places that the file of [scene] gives its agents, empty without
/// such a file. The agents of a running game stand elsewhere at each start and
/// the size of the cells would change with them.
List<ScenePlace> scenePlaces(String folder, String scene) {
  final file = sliceGameFile(folder, 'scenes/$scene.fscene');
  if (file == null) return const [];
  final json = jsonDecode(utf8.decode(file.bytes())) as Map;
  final nodes = (json['nodes'] as Map).cast<String, Map<Object?, Object?>>();
  final out = <ScenePlace>[];
  void walk(Object? id, Matrix4 parent) {
    final node = nodes[id];
    if (node == null) return;
    final world = parent * _placeOf(node['transform']) as Matrix4;
    final components = node['components'];
    if (components is List &&
        components.any((c) => (c as Map)['type'] == 'telltale.agent')) {
      final t = world.getTranslation();
      // The file has the z axis the other way round.
      out.add((name: '${node['name']}', at: [t.x, t.y, -t.z]));
    }
    for (final c in node['children'] as List? ?? const []) {
      walk(c, world);
    }
  }

  for (final id in json['roots'] as List) {
    walk(id, Matrix4.identity());
  }
  return out;
}

Matrix4 _placeOf(Object? transform) {
  final trs = transform is Map ? transform['trs'] : null;
  if (trs is! Map) return Matrix4.identity();
  List<double> of(String k) => [
    for (final v in trs[k] as List) (v as num).toDouble(),
  ];
  final t = of('t'), r = of('r'), s = of('s');
  return Matrix4.compose(
    Vector3(t[0], t[1], t[2]),
    Quaternion(r[0], r[1], r[2], r[3]),
    Vector3(s[0], s[1], s[2]),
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
/// Adds the parts of [mesh] to [solid] and those that light goes through to
/// [panes].
void _meshesOf(
  String folder,
  LookMesh mesh,
  MaterialTable table,
  Map<String, GiTexture?> textures,
  List<GiMesh> solid,
  List<GiMesh> panes,
) {
  // A character moves and gives no light back.
  if (mesh.stem.startsWith('sk')) return;
  final file = sliceGameFile(folder, 'meshes/${mesh.stem}.glb');
  if (file == null) return;
  final glb = _Glb(file.bytes());
  final json = glb.json;
  // A moving part of a set, and a mesh without a triangle.
  if (json['skins'] != null || !glb.hasData) return;
  final materials = _maps(json['materials']), images = _maps(json['images']);
  final sources = _maps(json['textures']);
  final positions = <int, Float32List>{}, normals = <int, Float32List>{};
  final world = Matrix4.fromList([for (final v in mesh.world) v.toDouble()]);
  final p = Vector3.zero();
  Float32List moved(int accessor, {required bool point}) {
    final v = Float32List.fromList(glb.floats(accessor));
    for (var i = 0; i + 2 < v.length; i += 3) {
      p.setValues(v[i], v[i + 1], v[i + 2]);
      point ? world.transform3(p) : world.rotate3(p);
      v
        ..[i] = p.x
        ..[i + 1] = p.y
        ..[i + 2] = p.z;
    }
    return v;
  }

  for (final prim in _maps(_maps(json['meshes']).firstOrNull?['primitives'])) {
    final attributes = (prim['attributes'] as Map).cast<String, Object?>();
    final position = attributes['POSITION'], indices = prim['indices'];
    if (position is! int || indices is! int) continue;
    final at = prim['material'];
    final m = at is int && at < materials.length
        ? materials[at]
        : const <String, Object?>{};
    final pbr = switch (m['pbrMetallicRoughness']) {
      final Map<Object?, Object?> v => v,
      _ => const <Object?, Object?>{},
    };
    final stem = _imageOf(pbr['baseColorTexture'], sources, images);
    final values = table.ofTexture(stem ?? '');
    // The sky and the painted backgrounds are no blocks.
    if (values.shipped || values.water != null || values.hidden) continue;
    final blends = m['alphaMode'] == 'BLEND';
    if (blends && values.glass == null) continue;
    final uv = attributes['TEXCOORD_0'], normal = attributes['NORMAL'];
    final factor = switch (pbr['baseColorFactor']) {
      final List<Object?> f => [for (final v in f) (v! as num).toDouble()],
      _ => const [1.0, 1.0, 1.0, 1.0],
    };
    (blends ? panes : solid).add(
      GiMesh(
        positions: positions[position] ??= moved(position, point: true),
        normals: normal is int
            ? normals[normal] ??= moved(normal, point: false)
            : null,
        uvs: uv is int ? glb.floats(uv) : null,
        indices: glb.indices(indices),
        texture: stem == null
            ? null
            : textures.putIfAbsent(stem, () => _texture(folder, stem)),
        color: factor,
        alphaCutoff: m['alphaMode'] == 'MASK'
            ? ((m['alphaCutoff'] as num?) ?? 0.5).toDouble()
            : 0,
        doubleSided: m['doubleSided'] == true,
        emission: values.emissive > 0 ? _emissionOf(values) : null,
      ),
    );
  }
}

double Function(double, double, double) _emissionOf(SurfaceValues v) =>
    (r, g, b) => math.sqrt(math.max(r, math.max(g, b))) > v.emissiveFrom
    ? v.emissive
    : 0;

String? _imageOf(
  Object? texture,
  List<Map<String, Object?>> sources,
  List<Map<String, Object?>> images,
) {
  final index = texture is Map ? texture['index'] : null;
  if (index is! int || index >= sources.length) return null;
  final s = sources[index], extensions = s['extensions'];
  final basis = extensions is Map ? extensions['KHR_texture_basisu'] : null;
  final source = s['source'] ?? (basis is Map ? basis['source'] : null);
  if (source is! int || source >= images.length) return null;
  final uri = images[source]['uri'];
  if (uri is! String) return null;
  final name = Uri.decodeComponent(uri.split('/').last);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? name : name.substring(0, dot);
}

/// The texture [stem] at a small mip level, or null when the game data has
/// none that can be read.
GiTexture? _texture(String folder, String stem) {
  final file = sliceTextureFile(folder, stem);
  if (file == null || !isKtx2Texture(file)) return null;
  final k = readKtx2(file.bytes());
  var level = 0, w = k.width, h = k.height;
  while (level + 1 < k.levels.length && math.max(w, h) > 64) {
    level++;
    w = math.max(1, w >> 1);
    h = math.max(1, h >> 1);
  }
  final texels = ktx2LevelRgba8(k, level);
  return texels.length < w * h * 4 ? null : GiTexture.srgb(w, h, texels);
}

List<Map<String, Object?>> _maps(Object? list) => list is List
    ? [for (final m in list) (m! as Map).cast<String, Object?>()]
    : const [];

/// The JSON and the binary part of a glb with the reads of its accessors.
class _Glb {
  factory _Glb(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    final n = d.getUint32(12, Endian.little);
    final json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + n)),
    );
    return _Glb._(
      (json as Map).cast<String, Object?>(),
      ByteData.sublistView(bytes, math.min(28 + n, bytes.length)),
    );
  }
  _Glb._(this.json, this._data);
  final Map<String, Object?> json;
  final ByteData _data;
  bool get hasData => _data.lengthInBytes > 0;
  late final _accessors = _maps(json['accessors']);
  late final _views = _maps(json['bufferViews']);

  (int, int, int, int) _place(int accessor, int bytes) {
    final a = _accessors[accessor], v = _views[a['bufferView']! as int];
    final width = switch (a['type']) {
      'SCALAR' => 1,
      'VEC2' => 2,
      'VEC3' => 3,
      _ => 4,
    };
    return (
      ((v['byteOffset'] as int?) ?? 0) + ((a['byteOffset'] as int?) ?? 0),
      (v['byteStride'] as int?) ?? width * bytes,
      a['count']! as int,
      width,
    );
  }

  Float32List floats(int accessor) {
    if (_accessors[accessor]['componentType'] != 5126) {
      throw const FormatException('A converted mesh has no floats.');
    }
    final (at, stride, count, width) = _place(accessor, 4);
    final out = Float32List(count * width);
    for (var i = 0; i < count; i++) {
      for (var c = 0; c < width; c++) {
        out[i * width + c] = _data.getFloat32(
          at + i * stride + c * 4,
          Endian.little,
        );
      }
    }
    return out;
  }

  Uint32List indices(int accessor) {
    final wide = _accessors[accessor]['componentType'] == 5125;
    final (at, stride, count, _) = _place(accessor, wide ? 4 : 2);
    return Uint32List.fromList([
      for (var i = 0; i < count; i++)
        wide
            ? _data.getUint32(at + i * stride, Endian.little)
            : _data.getUint16(at + i * stride, Endian.little),
    ]);
  }
}
