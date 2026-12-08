import 'dart:convert';
import 'dart:typed_data';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'look_material.dart';

/// The glTF extension a material's own values live under (the S2 native
/// graphics spec, "From here to no exe tables").
const materialExtension = 'MCSM_telltale_material';

/// [glb] with [entries] under the extension of the materials whose
/// T3MeshMaterial handle matches an entry's resource; null unless every entry
/// finds one, so the caller can keep them in a file of their own.
Uint8List? withSliceMaterials(
  Uint8List glb,
  List<Map<String, Object?>> entries,
) {
  final json = readGlbJson(glb);
  final byHandle = {for (final e in entries) e['resource']: e};
  final used = <Object?>{};
  for (final m in (json['materials'] as List? ?? const []).cast<Map>()) {
    final handle =
        (((m['extras'] as Map?)?['telltale'] as Map?)?['mhMaterial']
            as Map?)?[r'$handle'];
    final e = byHandle[handle];
    if (e == null) continue;
    (m['extensions'] ??= <String, Object?>{})[materialExtension] = e;
    used.add(handle);
  }
  if (used.length != byHandle.length) return null;
  json['extensionsUsed'] = [
    ...?(json['extensionsUsed'] as List?),
    materialExtension,
  ];
  return replaceGlbJson(glb, json);
}

/// The JSON chunk of [glb].
Map<String, Object?> readGlbJson(Uint8List glb) {
  final d = ByteData.sublistView(glb);
  final n = d.getUint32(12, Endian.little);
  return (jsonDecode(utf8.decode(glb.sublist(20, 20 + n))) as Map)
      .cast<String, Object?>();
}

/// [glb] with [json] as its JSON chunk and its binary chunk as it was.
Uint8List replaceGlbJson(Uint8List glb, Map<String, Object?> json) {
  final old = ByteData.sublistView(glb).getUint32(12, Endian.little);
  final rest = glb.sublist(20 + old);
  var text = utf8.encode(jsonEncode(json));
  final pad = -text.length & 3;
  text = Uint8List.fromList([...text, ...List.filled(pad, 0x20)]);
  final out = Uint8List(20 + text.length + rest.length);
  final d = ByteData.sublistView(out);
  out.setRange(0, 12, glb);
  d.setUint32(8, out.length, Endian.little);
  d.setUint32(12, text.length, Endian.little);
  d.setUint32(16, 0x4e4f534a, Endian.little);
  out.setRange(20, 20 + text.length, text);
  out.setRange(20 + text.length, out.length, rest);
  return out;
}

/// A slice's materials as written: each one's record (materialRecord).
class SliceMaterials {
  /// The materials of the slice [dir]. With [keepHeads] [withLooks] takes
  /// the glb heads that [files] read, for a caller that does not change the
  /// slice's meshes while it reads them.
  SliceMaterials(this.dir, {this.keepHeads = false});
  final String dir;
  final bool keepHeads;
  final _heads = <String, Map<String, Object?>>{};

  /// The material records of `<name>.d3dmesh` or `<name>.prop`; [head]
  /// reads a mesh's glb head when the caller has it.
  List<Map<String, Object?>> of(
    String file, {
    Map<String, Object?>? Function()? head,
  }) => [for (final e in withLooks(file, head: head)) e.record];

  /// [of]'s records, each with its material's glTF description, null for a
  /// material without `MCSM_material`.
  List<({Map<String, Object?> record, LookMaterial? look})> withLooks(
    String file, {
    Map<String, Object?>? Function()? head,
  }) {
    final stem = file.replaceFirst(RegExp(r'\.d3dmesh$'), '');
    final glb = sliceGameFile(dir, 'meshes/$stem.glb');
    final own = sliceGameFile(dir, 'materials/$file.gltf');
    final raw = own != null
        ? (jsonDecode(own.readAsString()) as Map).cast<String, Object?>()
        : stem != file && glb != null
        ? head?.call() ?? _heads[file] ?? readGlbHead(glb)
        : const <String, Object?>{};
    return [
      for (final m in (raw['materials'] as List? ?? const []).cast<Map>())
        if ((m['extensions'] as Map?)?[materialExtension] case final Map e)
          (
            record: e.cast<String, Object?>(),
            look: readLookMaterial(m.cast<String, Object?>(), raw),
          ),
    ];
  }

  /// The material props with materials of their own (`<name>.prop`, in the
  /// materials directory only: meshes hold no props), as [files] lists them.
  Iterable<String> propFiles() sync* {
    for (final f in sliceFiles(dir, 'materials')) {
      final n = f.baseName;
      if (n.endsWith('.prop.gltf')) yield n.substring(0, n.length - 5);
    }
  }

  /// Every source file with materials in the slice.
  Iterable<String> files() sync* {
    for (final f in sliceFiles(dir, 'materials')) {
      final n = f.baseName;
      if (n.endsWith('.gltf')) yield n.substring(0, n.length - 5);
    }
    for (final f in sliceFiles(dir, 'meshes')) {
      final n = f.baseName;
      if (!n.endsWith('.glb')) continue;
      final head = readGlbHead(f);
      final used = head['extensionsUsed'] as List?;
      if (used?.contains(materialExtension) ?? false) {
        final file = '${n.substring(0, n.length - 4)}.d3dmesh';
        if (keepHeads) _heads[file] = head;
        yield file;
      }
    }
  }
}

/// A glb's JSON chunk, read without its binary.
Map<String, Object?> readGlbHead(GameFile f) {
  final head = f.range(0, 20);
  final n = ByteData.sublistView(head).getUint32(12, Endian.little);
  return (jsonDecode(utf8.decode(f.range(20, n))) as Map)
      .cast<String, Object?>();
}
