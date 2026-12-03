import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart'
    show manifestRecords, overlayGameFile;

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
      if (!manifest.containsKey(key))
        if (overlayGameFile(dir, file) case final f?)
          key: jsonDecode(f.readAsString()),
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

/// [manifest] as an episode of the game folder holds it, and what it
/// leaves for the episode's slice report (the one-game-folder spec in
/// docs/superpowers/specs, "Applying the verdicts"): the slicer's warnings,
/// its clip census, its sound-event references (every event repeats
/// `audio/event_symbols.json`), the clips' `via` chains and the unresolved
/// names the player doesn't use go to the report; the assets and the files
/// go to the episode's assets.json ([assetEntries]); the slice's name, the
/// format tags and the slicer's arguments (the episode's `metadata.yml`
/// records `format` and `slice`) and the
/// profile's enabled sets (the resource sets hold them) go, as do the keys
/// of [cooked] (the cook makes them). A manifest in this
/// form comes back as it is, with an empty report.
({Map<String, Object?> manifest, Map<String, Object?> report}) trimManifest(
  Map<String, Object?> manifest, {
  Set<String> cooked = const {},
}) {
  final report = <String, Object?>{};
  final out = <String, Object?>{};
  for (final MapEntry(:key, :value) in manifest.entries) {
    if (cooked.contains(key)) continue;
    switch (key) {
      case 'slice' || 'converter' || 'format' || 'arguments':
        continue;
      case 'warnings' || 'audit' || 'references':
        report[key] = value;
        continue;
      case 'profile' when value is Map:
        out[key] = {
          for (final MapEntry(key: k, value: v) in value.entries)
            if (k != 'enabledSets') k: v,
        };
        continue;
      case 'unresolved' when value is List:
        // The player's: names the exe can't load, and names the episode's
        // boot doesn't mount (the chore engine's known-missing files).
        final kept = <Object?>[], moved = <Object?>[];
        for (final u in value) {
          final why = u is Map ? '${u['reason']}' : '';
          (why.startsWith('exe cannot load') ||
                      why.startsWith('named, but not in this boot')
                  ? kept
                  : moved)
              .add(u);
        }
        if (moved.isNotEmpty) report['unresolved'] = moved;
        out[key] = kept;
        continue;
      case 'files':
        // An episode's assets.json lists its files ([assetEntries]).
        continue;
      case 'assets' when value is List:
        // Its assets.json lists them; the clips' via chains are the report's.
        final via = <String, Object?>{};
        for (final a in value.cast<Map>()) {
          if (a['via'] case final List v) {
            via['${a['source']}|${a['kind']}'] = v;
          }
        }
        if (via.isNotEmpty) report['via'] = via;
        continue;
    }
    out[key] = value;
  }
  return (manifest: out, report: report);
}
