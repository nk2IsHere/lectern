import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../frame_source.dart';
import 'effect_passes.dart';

double _f(double x) => ucrt.r32(x);

/// What an agent's rig volume reads of its meshes, kept while its keys
/// hold: one palette of every bone the meshes' bone entries name, each
/// entry's bind-pose sphere with its palette index, and the box of the
/// meshes that have no bone entries to pose.
class _RigShape {
  _RigShape(this.palette, this.bones, this.spheres, this.rest);
  final List<String> palette;
  final Int32List bones;

  /// Centre x, y, z and radius per entry.
  final Float64List spheres;

  /// Min then max, or null when every mesh poses its entries.
  final List<double>? rest;
}

_RigShape _shape(BuildFrame f, SceneAgent a) {
  final assets = f.builder.assets;
  final palette = <String>[];
  final index = <String, int>{};
  final bones = <int>[];
  final spheres = <double>[];
  List<double>? rest;
  for (final stem in a.meshes) {
    final mesh = assets.streams(stem);
    if (mesh == null) continue;
    final entries = a.bones == null ? null : mesh.boneSpheres;
    if (entries == null || entries.isEmpty) {
      // A rigid mesh (or a slice without bone entries): its stored box, as
      // the render object's box unions its meshes (formats/s2/lighting.md).
      final b = assets.box(stem, mesh);
      final r = rest ??= [...b];
      for (var i = 0; i < 3; i++) {
        if (b[i] < r[i]) r[i] = b[i];
        if (b[3 + i] > r[3 + i]) r[3 + i] = b[3 + i];
      }
      continue;
    }
    for (final e in entries) {
      bones.add(index[e.bone] ??= (palette..add(e.bone)).length - 1);
      spheres.addAll(e.sphere);
    }
  }
  return _RigShape(
    palette,
    Int32List.fromList(bones),
    Float64List.fromList(spheres),
    rest,
  );
}

final _rigidShapes = Expando<_RigShape>('rig shape, rigid');
final _skinnedShapes = Expando<_RigShape>('rig shape, skinned');

/// Agent [a]'s volume in its root space as a cinematic rig fits its
/// self-shadow to it, into [out] (min x, y, z, max x, y, z); false when it
/// has none. Every mesh of the agent counts, hidden ones too: each bone
/// entry's bind-pose sphere moved through its bone's skinning matrix as
/// posed now, as the box ± its radius; meshes without entries add their
/// stored box. (formats/s2/lighting.md "Cinematic rig shadows")
/// [ORACLE2 ep201 recap, tags shpig, mbgroup, recap16, mbjesse]
bool rigVolume(BuildFrame f, SceneAgent a, Float64List out) {
  // Last made while the agent's pose and mesh list hold.
  final id = a.id, pose = a.poseVersion;
  if (id < 0 || pose < 0) return _rigVolume(f, a, out);
  // alloc: once per frame memory
  final kept = _kept[f.memory] ??= _KeptVolumes();
  final k = kept.of(id);
  if (k.pose != pose ||
      !identical(k.agent, a) ||
      !identical(k.meshes, a.meshes)) {
    k
      ..any = _rigVolume(f, a, k.box)
      ..pose = pose
      ..agent = a
      ..meshes = a.meshes;
  }
  for (var i = 0; i < 6; i++) {
    out[i] = k.box[i];
  }
  return k.any;
}

/// An agent's volume ([rigVolume]) and the pose and meshes it is of.
final class _KeptVolume {
  // alloc: with the agent's volume
  final box = Float64List(6);
  bool any = false;
  int pose = -1;
  SceneAgent? agent;
  Object? meshes;
}

/// The agents' kept volumes by agent number.
final class _KeptVolumes {
  // alloc: once per frame memory
  final _byId = <_KeptVolume?>[];

  _KeptVolume of(int id) {
    if (id >= _byId.length) _grow(id);
    return _byId[id] ??= _newVolume();
  }

  // alloc-cold: an agent's first volume
  _KeptVolume _newVolume() => _KeptVolume();

  // alloc-cold: a number past the list's length
  void _grow(int id) =>
      _byId.length = id + 1 > _byId.length * 2 ? id + 1 : _byId.length * 2;
}

final _kept = Expando<_KeptVolumes>('rig volumes');

bool _rigVolume(BuildFrame f, SceneAgent a, Float64List out) {
  // By the agent's mesh list (a source keeps it while its meshes hold),
  // not its keys: the shape reads only its meshes and whether it is
  // skinned (perf: made again each frame its keys could not be told
  // unchanged, and a closure per call).
  final memo = a.bones == null ? _rigidShapes : _skinnedShapes;
  final s = memo[a.meshes] ??= _shape(f, a);
  var any = false;
  if (s.rest case final r?) {
    for (var i = 0; i < 6; i++) {
      out[i] = r[i];
    }
    any = true;
  }
  if (s.bones.isEmpty) return any;
  if (a.skinTable case final t?) {
    final places = t.posePalette(s.palette);
    return _poseInPlace(s, places, places == null ? null : t.rows, out, any);
  }
  final skin = a.bones!(s.palette);
  if (skin == null) return any;
  return poseBoneSpheres(s.bones, s.spheres, skin, out, any: any);
}

/// [poseBoneSpheres] with each bone's rows read in [table] at its joint's
/// place in [places]. A joint without a place and every joint of an agent
/// without a pose, whose [places] is null, take the identity's rows.
bool _poseInPlace(
  _RigShape s,
  Int32List? places,
  Float32List? table,
  Float64List out,
  bool any,
) {
  final bones = s.bones, c = s.spheres;
  for (var e = 0; e < bones.length; e++) {
    final p = places == null ? -1 : places[bones[e]];
    final rows = p < 0 ? _identityRows : table!;
    final m = p < 0 ? 0 : p * 12;
    _poseOne(
      rows,
      m,
      c[e * 4],
      c[e * 4 + 1],
      c[e * 4 + 2],
      c[e * 4 + 3],
      out,
      any,
    );
    any = true;
  }
  return any;
}

final _identityRows = Float32List(12)
  ..[0] = 1
  ..[5] = 1
  ..[10] = 1;

/// Unions into [out] the box ± [r] of the sphere centre [x], [y], [z] moved
/// through the three rows at [m] of [skin]. [out] is taken as empty unless
/// [any].
void _poseOne(
  Float32List skin,
  int m,
  double x,
  double y,
  double z,
  double r,
  Float64List out,
  bool any,
) {
  for (var i = 0; i < 3; i++) {
    final row = m + i * 4;
    final p = _f(
      _f(
            _f(_f(x * skin[row]) + _f(y * skin[row + 1])) +
                _f(z * skin[row + 2]),
          ) +
          skin[row + 3],
    );
    final lo = _f(p - r), hi = _f(p + r);
    if (!any || lo < out[i]) out[i] = lo;
    if (!any || hi > out[3 + i]) out[3 + i] = hi;
  }
}

/// Unions into [out] (min x, y, z, max x, y, z; taken as empty unless
/// [any]) each bind-pose sphere of [spheres] (centre x, y, z, radius) moved
/// through its bone's skinning rows in [skin] (12 floats a bone, [bones]
/// the index of each sphere's) as the box ± its radius; whether [out]
/// holds a box after. [ORACLE2 ep201 recap, tag shpig]
bool poseBoneSpheres(
  Int32List bones,
  Float64List spheres,
  Float32List skin,
  Float64List out, {
  bool any = false,
}) {
  final c = spheres;
  for (var e = 0; e < bones.length; e++) {
    final m = bones[e] * 12;
    _poseOne(
      skin,
      m,
      c[e * 4],
      c[e * 4 + 1],
      c[e * 4 + 2],
      c[e * 4 + 3],
      out,
      any,
    );
    any = true;
  }
  return any;
}
