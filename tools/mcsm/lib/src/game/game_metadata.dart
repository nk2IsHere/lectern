import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

import '../slice/slice_records_fold.dart';
import 'game_folder.dart' show unitOf;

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
      if (s is Map) (at: s['at'] as String?, step: '${s['step'] ?? ''}'),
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

/// The text of a `metadata.yml`: what the overlay is ([about], a comment),
/// what it depends on ([dependencies], nearest first) and how it was made
/// ([provenance]).
String metadataText(
  String about, {
  List<String> dependencies = const [],
  List<MadeStep> provenance = const [],
}) {
  final b = StringBuffer('# $about\n');
  if (dependencies.isNotEmpty) {
    b
      ..writeln('# What it sits on, nearest first.')
      ..writeln('dependencies: [${dependencies.join(', ')}]');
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
        '  - ${s.at == null ? '' : 'at: ${s.at}\n    '}'
        'step: ${jsonEncode(s.step)}',
      );
    }
  }
  return b.toString();
}

/// The text of the slice [slice]'s manifest as its episode in the game
/// folder holds it: its record files folded in (manifestRecords), and the
/// files of [paths] it doesn't record added as one asset (`kind: added`).
/// A graft or a refresh writes files the slicer's record lacks; the game
/// folder lists an episode's files from that record.
String episodeManifest(String slice, Iterable<String> paths) {
  final m = foldManifestRecords(
    jsonDecode(File('$slice/manifest.json').readAsStringSync())
        as Map<String, Object?>,
    slice,
  );
  final assets = (m['assets'] ??= <Object?>[]) as List;
  final held = {
    for (final a in assets.cast<Map>())
      for (final o in (a['outputs'] as List? ?? const [])) '$o'.toLowerCase(),
  };
  final added = [
    for (final p in paths)
      if (unitOf(p) != '<own>' && !held.contains(p.toLowerCase())) p,
  ]..sort();
  if (added.isNotEmpty) {
    assets.add({
      'source': 'files added to the slice after slicing',
      'kind': 'added',
      'outputs': added,
      'status': 'converted',
    });
  }
  return const JsonEncoder.withIndent(' ').convert(m);
}

/// The files of a slice that don't go into its episode's folder: its old
/// record of how it was made (now `provenance:`) and the records its
/// manifest holds.
bool foldedFile(String path) =>
    path == 'RESLICE_COMMAND.txt' || manifestRecords.containsKey(path);
