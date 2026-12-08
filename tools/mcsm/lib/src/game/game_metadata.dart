import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

import '../cook/cook_agents.dart';
import '../cook/cook_symbols.dart';
import '../slice/slice_records_fold.dart';
import 'game_folder.dart' show unitOf;
import 'game_pack.dart' show episodeOrder;

/// One step of an overlay's making: the commit of the code that did it,
/// when known, and what it did.
typedef MadeStep = ({String? at, String step});

/// The overlay [overlay]'s `metadata.yml`, or null.
Map? overlayMetadata(String overlay) {
  final f = File('$overlay/${SliceOverlays.metadataFile}');
  if (!f.existsSync()) return null;
  final y = loadYaml(f.readAsStringSync());
  return y is Map ? y : null;
}

/// The steps a `metadata.yml` lists under `provenance:`, oldest first.
List<MadeStep> provenanceOf(Map? meta) => [
  if (meta?['provenance'] case final List steps)
    for (final s in steps)
      // A commit of digits alone reads as a number, as written unquoted
      // before metadataText quoted it.
      if (s is Map) (at: s['at']?.toString(), step: '${s['step'] ?? ''}'),
];

/// The commit of the last step with one: the code an episode is current
/// against.
String? lastMade(Map? meta) => provenanceOf(
  meta,
).reversed.map((s) => s.at).firstWhere((a) => a != null, orElse: () => null);

/// The steps an old slice's `RESLICE_COMMAND.txt` records, one a line: the
/// commit a line names as `(main <hash>` or `(slicer <hash>` (a commit on
/// the main line; a branch's commit stays in the text only).
List<MadeStep> stepsOfResliceRecord(String slice) {
  final f = File('$slice/RESLICE_COMMAND.txt');
  if (!f.existsSync()) return const [];
  final commit = RegExp(r'\((?:main|slicer) ([0-9a-f]{8})');
  return [
    for (final raw in f.readAsLinesSync())
      if (raw.trim().replaceFirst(RegExp(r'^#\s*'), '') case final line
          when line.isNotEmpty)
        (at: commit.firstMatch(line)?[1], step: line),
  ];
}

/// The arguments of `mcsm slice` after the install that a `metadata.yml`
/// records under `slice:`, or null without them.
List<String>? sliceArgumentsOf(Map? meta) => switch (meta?['slice']) {
  final List l => [for (final a in l) '$a'],
  _ => null,
};

/// The `compatible:` that a `metadata.yml` records, or null without one.
int? compatibleOf(Map? meta) => switch (meta?['compatible']) {
  final int f => f,
  _ => null,
};

/// The text of a `metadata.yml`: what the overlay is ([about], a comment),
/// what it depends on ([dependencies], nearest first), the arguments of
/// `mcsm slice` that make it ([slice]), the [format] of its files, the
/// oldest format whose players read them ([compatible]), the format an
/// unfinished migration takes it to ([migrating]), a season's wait for its
/// balance ([unbalanced]), the content id of the files that its dependents
/// read ([contents]), the content ids of the overlays beneath it that it was
/// made over ([base]), whether its Metal bundles carry Metal libraries
/// ([metal]) and how it was made ([provenance]).
String metadataText(
  String about, {
  List<String> dependencies = const [],
  List<MadeStep> provenance = const [],
  String? hold,
  List<String>? slice,
  int? format,
  int? compatible,
  int? migrating,
  bool unbalanced = false,
  String? contents,
  Map<String, String> base = const {},
  bool? metal,
}) {
  final b = StringBuffer('# $about\n');
  if (hold != null) {
    b
      ..writeln('# Why its remakes wait (mcsm game update skips them).')
      ..writeln('hold: ${jsonEncode(hold)}');
  }
  if (dependencies.isNotEmpty) {
    b
      ..writeln('# What it sits on, nearest first.')
      ..writeln('dependencies: [${dependencies.join(', ')}]');
  }
  if (slice != null) {
    b
      ..writeln(
        '# The arguments of mcsm slice after the install that make it '
        '(written by the tools).',
      )
      ..writeln('slice: ${jsonEncode(slice)}');
  }
  if (format != null) {
    b
      ..writeln(
        "# The format of its files: the game folder's format version of the "
        'tools that made it (written by the tools).',
      )
      ..writeln('format: $format');
  }
  if (compatible != null) {
    b
      ..writeln(
        '# The oldest format whose players read its files (written by the '
        'tools).',
      )
      ..writeln('compatible: $compatible');
  }
  if (migrating != null) {
    b
      ..writeln(
        '# A migration to this format did not finish (mcsm game update runs '
        'it again).',
      )
      ..writeln('migrating: $migrating');
  }
  if (unbalanced) {
    b
      ..writeln(
        '# Episodes were made into it since its last balance (mcsm game '
        'update balances it once they are all made).',
      )
      ..writeln('unbalanced: true');
  }
  if (contents != null) {
    b
      ..writeln(
        '# The content id of the files that the overlays on it read (written '
        'by the tools).',
      )
      ..writeln('contents: "$contents"');
  }
  if (base.isNotEmpty) {
    b
      ..writeln(
        '# The content ids of the overlays beneath it that it was made over '
        '(written by the tools).',
      )
      ..writeln(
        'base: {${[for (final MapEntry(:key, :value) in base.entries) '$key: "$value"'].join(', ')}}',
      );
  }
  if (metal != null) {
    b
      ..writeln(
        '# Its Metal shader bundles carry Metal libraries (written by the '
        'tools).',
      )
      ..writeln('metal: $metal');
  }
  if (provenance.isNotEmpty) {
    b
      ..writeln(
        "# How it was made, oldest first: the commit of each step's code "
        'and what it did (written by the tools).',
      )
      ..writeln('provenance:');
    for (final s in provenance) {
      // A JSON string is a YAML double-quoted scalar.
      b.writeln(
        '  - ${s.at == null ? '' : 'at: "${s.at}"\n    '}'
        'step: ${jsonEncode(s.step)}',
      );
    }
  }
  return b.toString();
}

/// The slice [slice]'s manifest as its episode in the game folder holds it
/// (text), the format that the slicer recorded in it (null for none, such as
/// a copy of an episode) and what it leaves for the episode's slice report:
/// its record files folded in (manifestRecords), the files of [paths] it
/// doesn't record added as one asset (`kind: added`), and trimmed
/// ([trimManifest]).
/// A graft or a refresh writes files the slicer's record lacks; the game
/// folder lists an episode's files from that record.
({
  String text,
  String assets,
  Map<String, Object?> report,
  int? format,
  List<String>? arguments,
})
episodeManifest(String slice, Iterable<String> paths) {
  final m = foldManifestRecords(
    jsonDecode(overlayGameFile(slice, 'manifest.json')!.readAsString())
        as Map<String, Object?>,
    slice,
  );
  // An episode's copy lists its assets already; a slice's manifest holds
  // them.
  final entries = overlayGameFile(slice, assetsFile) != null
      ? sliceAssets(slice)
      : assetEntries(m);
  final held = {
    for (final a in entries)
      for (final o in (a['outputs'] as List? ?? const [])) '$o'.toLowerCase(),
  };
  final added = [
    for (final p in paths)
      if (unitOf(p) != '<own>' && !held.contains(p.toLowerCase())) p,
  ]..sort();
  if (added.isNotEmpty) {
    entries.add({
      'source': 'files added to the slice after slicing',
      'kind': 'added',
      'outputs': added,
    });
  }
  final t = trimManifest(m, cooked: _cookedKeys);
  return (
    text: const JsonEncoder.withIndent(' ').convert(t.manifest),
    assets: assetsJson(entries),
    report: t.report,
    format: switch (m['format']) {
      final int f => f,
      _ => null,
    },
    arguments: switch (m['arguments']) {
      final List l => [for (final a in l) '$a'],
      _ => null,
    },
  );
}

/// Writes [report] as the slice report of the episode [episode] (a folder
/// of the game folder), over the keys an earlier report had; at [to], or
/// where the tools read it ([sliceReportPath]).
void writeSliceReport(
  String episode,
  Map<String, Object?> report, {
  String? to,
}) {
  if (report.isEmpty) return;
  final f = File(to ?? sliceReportPath(episode));
  final old = f.existsSync()
      ? jsonDecode(f.readAsStringSync()) as Map<String, Object?>
      : <String, Object?>{};
  f
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({...old, ...report}),
    );
}

/// Brings the episode [episode]'s manifest to the game folder's form in
/// place ([foldManifestRecords], [trimManifest]), its assets and files in
/// its assets.json ([assetEntries]), its symbols' names and agents cooked
/// ([cookSymbols], [cookAgents]) and its report at [reportTo] (default: where the tools
/// read it); returns the manifest's bytes before and after, or null when it
/// was in that form already. A packed episode gets its new files into its
/// archives.
(int, int)? tidyEpisode(String episode, {String? reportTo}) {
  final f = overlayGameFile(episode, 'manifest.json');
  if (f == null) return null;
  final before = f.length;
  final folded = foldManifestRecords(
    jsonDecode(f.readAsString()) as Map<String, Object?>,
    episode,
  );
  // The cook's records, made where the manifest still holds them or they
  // are missing: from the files as they stand, manifest included.
  final cook = {
    for (final k in _cookedKeys)
      if (folded.containsKey(k) ||
          overlayGameFile(episode, 'cooked/$k.json') == null)
        k,
  };
  final t = trimManifest(folded, cooked: _cookedKeys);
  final split = folded.containsKey('assets') || folded.containsKey('files');
  final records = [
    for (final r in manifestRecords.keys)
      if (overlayGameFile(episode, r) != null) r,
  ];
  if (cook.isEmpty && !split && t.report.isEmpty && records.isEmpty) {
    return null;
  }
  for (final k in cook) {
    File('$episode/cooked/$k.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert(switch (k) {
          'symbols' => cookSymbols(episode),
          _ => cookAgents(episode),
        }),
      );
  }
  writeSliceReport(episode, t.report, to: reportTo);
  // New files, not written through: a file may be a clone or link.
  void put(String rel, String text) {
    final at = File('$episode/$rel');
    if (at.existsSync()) at.deleteSync();
    at.writeAsStringSync(text);
  }

  if (split) put(assetsFile, assetsJson(assetEntries(folded)));
  final text = const JsonEncoder.withIndent(' ').convert(t.manifest);
  put('manifest.json', text);
  for (final r in records) {
    if (File('$episode/$r').existsSync()) File('$episode/$r').deleteSync();
  }
  if (PackedLayer.packedAt(episode)) {
    SliceOverlays.forget(episode);
    packOverlay(
      episode,
      order: episodeOrder(episode),
      remove: {...records},
      reorder: false,
    );
  }
  SliceOverlays.forget(episode);
  return (before, text.length);
}

/// The records the cook makes from an episode's own files beside its
/// slice's: made again for each new version, never compared with one.
const cookedRecords = {
  baseRecordFile,
  'cooked/symbols.json',
  'cooked/branches.json',
  'cooked/agents.json',
  'cooked/schedule.json',
};

/// The manifest keys the cook makes from the episode's own files instead.
const _cookedKeys = {'symbols', 'agents'};

/// The files of a slice that don't go into its episode's folder: its old
/// record of how it was made (now `provenance:`) and the records its
/// manifest holds.
bool foldedFile(String path) =>
    path == 'RESLICE_COMMAND.txt' || manifestRecords.containsKey(path);

/// Writes the `metadata.yml` of the overlay [dir] again with the records
/// given, its content id [contents], the ids of the overlays beneath it
/// [base] and [metal]. Its other keys and its first comment stay. The new
/// text replaces the file whole.
void rewriteMetadata(
  String dir, {
  String? contents,
  Map<String, String>? base,
  bool? metal,
}) {
  final f = File('$dir/${SliceOverlays.metadataFile}');
  final first = f.readAsLinesSync().firstOrNull ?? '';
  final meta = overlayMetadata(dir) ?? const {};
  final made = File('${f.path}.$pid.new')
    ..writeAsStringSync(
      metadataText(
        first.startsWith('# ')
            ? first.substring(2)
            : '${dir.substring(dir.lastIndexOf('/') + 1)}.',
        dependencies: SliceOverlays.dependenciesOf(meta),
        provenance: provenanceOf(meta),
        hold: meta['hold'] as String?,
        slice: sliceArgumentsOf(meta),
        format: meta.containsKey('format') ? overlayFormat(meta) : null,
        compatible: compatibleOf(meta),
        migrating: migratingTo(meta),
        unbalanced: seasonUnbalanced(meta),
        contents: contents ?? contentsOf(meta),
        base: base ?? baseOf(meta),
        metal: metal ?? metalOf(meta),
      ),
    );
  replaceFile(made.path, f.path);
}
