import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart' show S2MeshStreams, S2SliceMaterials;
import 'package:telltale/telltale.dart';

import 'slice_programs_s2.dart';

/// The material passes a slice's meshes can draw (selectS2DrawablePrograms'
/// input), read from what the slice wrote: each material's compiled passes
/// (S2SliceMaterials: pass type and CRC) with what a mesh drawing it asks of the
/// static features. A mesh's own material is skinned when its streams name bones
/// (`meshes/<stem>.glb`); a material prop's (a character's, named by a
/// mesh's material handle, formats/s2/materials.md) is drawn by meshes not
/// known here, so it counts as both ways, skinned and lightmapped. A mesh's
/// own material counts unlightmapped only when [lightmapped] does not name
/// its file (the scenes' MeshSceneLightmapData entries, by name CRC), else
/// both ways. The cut never drops a program a draw can
/// ask for.
List<S2DrawablePass> s2DrawablePasses(
  String dir, {
  bool Function(String meshFile)? lightmapped,
}) {
  final passes = <S2DrawablePass>[];
  final materials = S2SliceMaterials(dir);
  for (final name in materials.files()) {
    final mesh = name.endsWith('.d3dmesh') ? name : null;
    final skinned = mesh == null
        ? null
        : _skinned('$dir/meshes/${mesh.replaceAll('.d3dmesh', '.glb')}');
    // A mesh no lightmap data lists never draws lightmapped; one that is
    // listed may still draw without (the runtime looks its entry up per
    // agent), so it counts both ways.
    final lm = mesh == null || lightmapped == null || lightmapped(mesh)
        ? null
        : false;
    for (final (type, crc) in _passes(materials.of(name))) {
      for (final s in skinned == null ? const [false, true] : [skinned]) {
        for (final l in lm == null ? const [false, true] : [lm]) {
          passes.add(S2DrawablePass(type, crc, s, l));
        }
      }
    }
  }
  return passes;
}

/// Whether the mesh streams at [path] name bones; null when there are none.
bool? _skinned(String path) {
  final f = File(path);
  if (!f.existsSync()) return null;
  try {
    return S2MeshStreams.parse(f.readAsBytesSync()).skinned;
  } on FormatException {
    return null;
  }
}

/// Every compiled pass (pass type, CRC) in material records.
Iterable<(int, int)> _passes(List<Map<String, Object?>> records) sync* {
  for (final r in records) {
    for (final slot in (r['slots'] as Map).values) {
      for (final p in ((slot as Map)['passes'] as List).cast<Map>()) {
        yield (
          p['pass'] as int,
          BigInt.parse(p['crc'] as String, radix: 16).toSigned(64).toInt(),
        );
      }
    }
  }
}

/// The name CRCs of the meshes a MeshSceneLightmapData in [roots] lists
/// (`mEntries[].mMeshName`).
Set<int> s2LightmappedMeshes(Iterable<Object?> roots) {
  final out = <int>{};
  void visit(Object? v) {
    switch (v) {
      case final MetaObject o when o.type == 'MeshSceneLightmapData':
        for (final e in (o.fields['mEntries'] as List? ?? const [])) {
          final n = e is MetaObject ? e.fields['mMeshName'] : null;
          if (n is MetaSymbol) out.add(n.crc);
        }
      case final MetaObject o:
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case final MetaPropertySet p:
        for (final g in p.groups) {
          for (final (_, value) in g.entries) {
            visit(value);
          }
        }
        visit(p.embedded);
      case final List l:
        l.forEach(visit);
      case final MetaMap m:
        for (final (_, x) in m.entries) {
          visit(x);
        }
    }
  }

  roots.forEach(visit);
  return out;
}
