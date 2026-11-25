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

/// An asset's keys an episode's manifest leaves out: the clips' `via`
/// chains (the report keeps them) and the voice sample counts (the audio
/// files hold them).
const _assetKeysDropped = {
  'via',
  'numSamples',
  'rate',
  'channels',
  'trailingBytes',
};

/// [manifest] as an episode of the game folder holds it, and what it
/// leaves for the episode's slice report (the one-game-folder spec in
/// docs/superpowers/specs, "Applying the verdicts"): the slicer's warnings,
/// its clip census, the agents' and voice lines' unresolved entries, its
/// sound-event references (every event repeats `audio/event_symbols.json`)
/// and the clips' `via` chains go to the report; the slice's name, the
/// format tag, the voice sample counts and the profile's enabled sets (the
/// resource sets hold them) go. A manifest already in this form comes back
/// as it is, with an empty report.
///
/// The keys of [cooked] the cook makes from the episode's own files
/// (`symbols`) go too.
({Map<String, Object?> manifest, Map<String, Object?> report}) trimManifest(
  Map<String, Object?> manifest, {
  Set<String> cooked = const {},
}) {
  final report = <String, Object?>{};
  final out = <String, Object?>{};
  for (final MapEntry(:key, :value) in manifest.entries) {
    if (cooked.contains(key)) continue;
    switch (key) {
      case 'slice' || 'converter':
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
        final kept = <Object?>[], moved = <Object?>[];
        for (final u in value) {
          final kind = u is Map ? u['kind'] : null;
          (kind == 'agent' || kind == 'voiceLine' ? moved : kept).add(u);
        }
        if (moved.isNotEmpty) report['unresolved'] = moved;
        out[key] = kept;
        continue;
      case 'assets' when value is List:
        final via = <String, Object?>{};
        out[key] = [
          for (final a in value.cast<Map>())
            {
              for (final MapEntry(key: k, value: v) in a.entries)
                if (!_assetKeysDropped.contains(k)) k: v,
            },
        ];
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
