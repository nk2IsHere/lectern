import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The glTF extension a material's own values live under (the S2 native
/// graphics spec, "From here to no exe tables").
const s2MaterialExtension = 'MCSM_telltale_material';

/// [glb] with [entries] under the extension of the materials whose
/// T3MeshMaterial handle matches an entry's resource; null unless every entry
/// finds one, so the caller can keep them in a file of their own.
Uint8List? withS2Materials(Uint8List glb, List<Map<String, Object?>> entries) {
  final json = readGlbJson(glb);
  final byHandle = {for (final e in entries) e['resource']: e};
  final used = <Object?>{};
  for (final m in (json['materials'] as List? ?? const []).cast<Map>()) {
    final handle =
        (((m['extras'] as Map?)?['telltale'] as Map?)?['mhMaterial']
            as Map?)?[r'$handle'];
    final e = byHandle[handle];
    if (e == null) continue;
    (m['extensions'] ??= <String, Object?>{})[s2MaterialExtension] = e;
    used.add(handle);
  }
  if (used.length != byHandle.length) return null;
  json['extensionsUsed'] = [
    ...?(json['extensionsUsed'] as List?),
    s2MaterialExtension,
  ];
  return _replaceJson(glb, json);
}

/// The JSON chunk of [glb].
Map<String, Object?> readGlbJson(Uint8List glb) {
  final d = ByteData.sublistView(glb);
  final n = d.getUint32(12, Endian.little);
  return (jsonDecode(utf8.decode(glb.sublist(20, 20 + n))) as Map)
      .cast<String, Object?>();
}

Uint8List _replaceJson(Uint8List glb, Map<String, Object?> json) {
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

/// A slice's materials as written: each one's record (s2MaterialRecord).
class S2SliceMaterials {
  S2SliceMaterials(this.dir);
  final String dir;

  /// The material records of `<name>.d3dmesh` or `<name>.prop`; [head]
  /// reads a mesh's glb head when the caller has it.
  List<Map<String, Object?>> of(
    String file, {
    Map<String, Object?>? Function()? head,
  }) {
    final stem = file.replaceFirst(RegExp(r'\.d3dmesh$'), '');
    final glb = File('$dir/meshes/$stem.glb');
    final own = File('$dir/materials/$file.gltf');
    final raw = own.existsSync()
        ? (jsonDecode(own.readAsStringSync()) as Map).cast<String, Object?>()
        : stem != file && glb.existsSync()
        ? head?.call() ?? readGlbHead(glb)
        : const <String, Object?>{};
    return [
      for (final m in (raw['materials'] as List? ?? const []).cast<Map>())
        if ((m['extensions'] as Map?)?[s2MaterialExtension] case final Map e)
          e.cast<String, Object?>(),
    ];
  }

  /// The material props with materials of their own (`<name>.prop`, in the
  /// materials directory only: meshes hold no props), as [files] lists them.
  Iterable<String> propFiles() sync* {
    final own = Directory('$dir/materials');
    if (!own.existsSync()) return;
    for (final f in own.listSync().whereType<File>()) {
      final n = f.uri.pathSegments.last;
      if (n.endsWith('.prop.gltf')) yield n.substring(0, n.length - 5);
    }
  }

  /// Every source file with materials in the slice.
  Iterable<String> files() sync* {
    final own = Directory('$dir/materials');
    if (own.existsSync()) {
      for (final f in own.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (n.endsWith('.gltf')) yield n.substring(0, n.length - 5);
      }
    }
    final meshes = Directory('$dir/meshes');
    if (!meshes.existsSync()) return;
    for (final f in meshes.listSync().whereType<File>()) {
      final n = f.uri.pathSegments.last;
      if (!n.endsWith('.glb')) continue;
      final head = readGlbHead(f);
      final used = head['extensionsUsed'] as List?;
      if (used?.contains(s2MaterialExtension) ?? false) {
        yield '${n.substring(0, n.length - 4)}.d3dmesh';
      }
    }
  }
}

/// A glb's JSON chunk, read without its binary.
Map<String, Object?> readGlbHead(File f) {
  final r = f.openSync();
  try {
    final head = r.readSync(20);
    final n = ByteData.sublistView(head).getUint32(12, Endian.little);
    return (jsonDecode(utf8.decode(r.readSync(n))) as Map)
        .cast<String, Object?>();
  } finally {
    r.closeSync();
  }
}
