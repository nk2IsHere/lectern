import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show manifestRecords;

export 'package:mcsm_paths/mcsm_paths.dart' show manifestRecords;

/// [manifest] with [dir]'s record files (manifestRecords) folded in: each
/// key before the agents, so the manifest still ends with its assets,
/// references and unresolved names (the game folder's lookup reads only
/// that end), and the outputs that named a record file name the manifest.
/// A key the manifest has already stays.
Map<String, Object?> foldManifestRecords(
  Map<String, Object?> manifest,
  String dir,
) {
  final records = <String, Object?>{
    for (final MapEntry(key: file, value: key) in manifestRecords.entries)
      if (!manifest.containsKey(key) && File('$dir/$file').existsSync())
        key: jsonDecode(File('$dir/$file').readAsStringSync()),
  };
  final out = <String, Object?>{};
  for (final MapEntry(:key, :value) in manifest.entries) {
    if (const {'agents', 'scenes', 'files', 'assets'}.contains(key)) {
      out.addAll(records);
      records.clear();
    }
    out[key] = value;
  }
  out.addAll(records);
  for (final a in (out['assets'] as List? ?? const []).cast<Map>()) {
    final outputs = a['outputs'];
    if (outputs is! List) continue;
    a['outputs'] = {
      for (final o in outputs)
        manifestRecords.containsKey(o) ? 'manifest.json' : o,
    }.toList();
  }
  return out;
}

/// Folds the slice [dir]'s record files into its `manifest.json` and
/// deletes them: the slicer's last step.
void foldSliceRecords(String dir) {
  final f = File('$dir/manifest.json');
  final m = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  f.writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert(foldManifestRecords(m, dir)),
  );
  for (final file in manifestRecords.keys) {
    final r = File('$dir/$file');
    if (r.existsSync()) r.deleteSync();
  }
}
