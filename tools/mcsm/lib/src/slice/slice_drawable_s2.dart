import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'slice_programs_s2.dart';

/// The material passes a slice's meshes can draw (selectS2DrawablePrograms'
/// input), read from what the slice wrote: each material mirror's compiled
/// passes (`materials/*.json`: pass type and CRC) with what a mesh drawing
/// it asks of the static features. A mesh's own mirror
/// (`<stem>.d3dmesh.json`) is skinned when its streams name bones
/// (`meshes/<stem>.s2vtx`); a material prop's (a character's, named by a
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
  final mats = Directory('$dir/materials');
  if (!mats.existsSync()) return passes;
  for (final f in mats.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    final name = f.uri.pathSegments.last;
    final mesh = name.endsWith('.d3dmesh.json')
        ? name.substring(0, name.length - '.json'.length)
        : null;
    final skinned = mesh == null
        ? null
        : _skinned('$dir/meshes/${mesh.replaceAll('.d3dmesh', '.s2vtx')}');
    // A mesh no lightmap data lists never draws lightmapped; one that is
    // listed may still draw without (the runtime looks its entry up per
    // agent), so it counts both ways.
    final lm = mesh == null || lightmapped == null || lightmapped(mesh)
        ? null
        : false;
    final j = jsonDecode(f.readAsStringSync());
    for (final (type, crc) in _passes(j)) {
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
  final b = f.readAsBytesSync();
  final n = ByteData.sublistView(b).getUint32(8, Endian.little);
  final h = jsonDecode(utf8.decode(b.sublist(12, 12 + n))) as Map;
  return (h['bones'] as List? ?? const []).isNotEmpty;
}

/// Every compiled pass (`mPasses`: `mPassType`, `mMaterialCrc`) in a mirror.
Iterable<(int, int)> _passes(Object? j) sync* {
  switch (j) {
    case final Map m:
      final passes = m['mPasses'];
      if (passes is List) {
        for (final p in passes.whereType<Map>()) {
          final type = p['mPassType'];
          final crc = p['mMaterialCrc'];
          if (type is int && crc is Map && crc[r'$u64'] is String) {
            yield (
              type,
              BigInt.parse(
                crc[r'$u64'] as String,
                radix: 16,
              ).toSigned(64).toInt(),
            );
          }
        }
      }
      for (final v in m.values) {
        yield* _passes(v);
      }
    case final List l:
      for (final v in l) {
        yield* _passes(v);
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
