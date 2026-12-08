// The split of an episode's overlays into a base and a layer per option, the
// variant layers design in docs/superpowers/specs. Each option's overlay of
// today becomes its layer, which holds the files that differ between the
// options or that one option lacks, and the base holds the files that every
// option holds with the same bytes. The archives' entries are copied with
// their packed bytes.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_archive/prismarine_archive.dart' show Archive;

import 'game_base.dart';
import 'game_metadata.dart';

/// The files that each layer keeps of its own, whatever their bytes: the
/// boot and the asset list that make it playable.
const layerFiles = {'manifest.json', 'assets.json'};

/// The records of an overlay that a split writes again: its description
/// and its base record.
const _records = {SliceOverlays.metadataFile, baseRecordFile};

/// One option of an episode for a split: its id, the overlay that holds it
/// now and the layer that it becomes.
typedef SplitOption = ({String option, String from, String layer});

/// The paths that a split puts in the base and in each option's layer, by
/// the option, each with the file that it copies.
typedef SplitPlan = ({
  Map<String, GameFile> base,
  Map<String, Map<String, GameFile>> layers,
});

// alloc-cold: once per episode of a split.
/// Plans the split of [options], the overlays of one episode in the game
/// folder [game]. A path goes into the base when every option holds it with
/// the same size and CRC-32 and it is not one of [layerFiles], else into
/// the layer of each option that holds it. The base takes the first
/// option's copy.
SplitPlan planSplit(String game, List<SplitOption> options) {
  final own = <String, Map<String, (String, GameFile)>>{};
  for (final o in options) {
    final files = own[o.option] = {};
    for (final e in overlayEntries('$game/${o.from}', '', recursive: true)) {
      final f = e.file;
      if (f == null || _records.contains(e.rel.toLowerCase())) continue;
      files[e.rel.toLowerCase()] = (e.rel, f);
    }
  }
  final base = <String, GameFile>{};
  final layers = {for (final o in options) o.option: <String, GameFile>{}};
  final paths = {for (final m in own.values) ...m.keys};
  for (final p in paths) {
    final held = [
      for (final o in options)
        if (own[o.option]![p] case final f?) (o.option, f),
    ];
    final first = sumOf(held.first.$2.$2);
    final shared =
        held.length == options.length &&
        !layerFiles.contains(p) &&
        held.every((h) => sumOf(h.$2.$2) == first);
    if (shared) {
      base[held.first.$2.$1] = held.first.$2.$2;
    } else {
      for (final (o, (rel, f)) in held) {
        layers[o]![rel] = f;
      }
    }
  }
  return (base: base, layers: layers);
}

// alloc-cold: once per episode of a split.
/// Splits the overlays of [options] of the episode [base] in the game
/// folder [game] as [planSplit] plans it. The first option is the default,
/// whose overlay today is [base] itself. Its layer is made beside it first,
/// then each other option's overlay is written again as its layer and
/// [base] last as the base, which records the options in `options:`. Each
/// layer lies on the base and gets its base record. [step] goes into every
/// `metadata.yml` written. Every overlay must be packed. Returns the plan.
SplitPlan splitLayers(
  String game,
  String base,
  List<SplitOption> options, {
  required MadeStep step,
}) {
  game = slashed(game);
  for (final o in options) {
    final dir = '$game/${o.from}';
    final loose = [
      for (final f in overlayLooseFiles(dir, step: 'split'))
        if (!f.endsWith('.zip') && !_records.contains(f.toLowerCase())) f,
    ];
    if (!PackedLayer.packedAt(dir) || loose.isNotEmpty) {
      throw StateError('$dir is not packed: pack it first (mcsm game pack).');
    }
    if (o.from != o.layer && o.from != base) {
      throw StateError(
        '${o.from}: an option other than the default keeps '
        'its overlay as its layer.',
      );
    }
  }
  final plan = planSplit(game, options);
  final order = _entryOrder('$game/$base');
  List<(String, EntrySource)> sources(Map<String, GameFile> files) => [
    for (final p in inNeedOrder(files.keys, order))
      (p, EntrySource.of(files[p]!)),
  ];
  final baseMeta = overlayMetadata('$game/$base') ?? const {};
  for (final o in options) {
    final from = '$game/${o.from}';
    final meta = overlayMetadata(from) ?? const {};
    final layer = '$game/${o.layer}';
    final record = File('$from/$baseRecordFile');
    final kept = record.existsSync() ? record.readAsBytesSync() : null;
    if (o.from == base) {
      // The default's layer is made in a folder of its own beside it and
      // put in place whole.
      final made = '$game/.${o.layer}.split';
      if (Directory(made).existsSync()) {
        Directory(made).deleteSync(recursive: true);
      }
      Directory(made).createSync();
      writeOverlayArchives(
        made,
        sources(plan.layers[o.option]!),
        name: o.layer,
      );
      _writeMeta(
        made,
        o.layer,
        '${o.layer}: the ${o.option} layer of $base.',
        meta,
        [base],
        step,
      );
      if (kept != null) _put('$made/$baseRecordFile', kept);
      if (Directory(layer).existsSync()) {
        throw StateError(
          '$layer exists: a split of $base stopped before; '
          'restore $base and its layers and run it again.',
        );
      }
      Directory(made).renameSync(layer);
    } else {
      writeOverlayArchives(layer, sources(plan.layers[o.option]!));
      _writeMeta(layer, o.layer, null, meta, [base], step);
    }
  }
  writeOverlayArchives('$game/$base', sources(plan.base));
  final record = File('$game/$base/$baseRecordFile');
  if (record.existsSync()) record.deleteSync();
  _writeMeta(
    '$game/$base',
    base,
    null,
    baseMeta,
    SliceOverlays.dependenciesOf(baseMeta),
    step,
    options: [for (final o in options) o.option],
  );
  SliceOverlays.forgetAll();
  for (final o in options) {
    writeBaseRecord('$game/${o.layer}');
  }
  return plan;
}

/// The paths of the archives of [dir] in their entry order.
List<String> _entryOrder(String dir) {
  final out = <String>[];
  for (final zip in [
    PackedLayer.archivePath(dir),
    PackedLayer.cookedPath(dir),
  ]) {
    if (!File(zip).existsSync()) continue;
    final a = Archive.open(zip);
    try {
      out.addAll(a.names());
    } finally {
      a.close();
    }
  }
  return out;
}

void _put(String path, Object content) {
  final made = File('$path.$pid.new')..parent.createSync(recursive: true);
  if (content is String) {
    made.writeAsBytesSync(utf8.encode(content));
  } else {
    made.writeAsBytesSync(content as List<int>);
  }
  replaceFile(made.path, path);
}

void _writeMeta(
  String dir,
  String name,
  String? about,
  Map meta,
  List<String> dependencies,
  MadeStep step, {
  List<String> options = const [],
}) {
  final first = File('$dir/${SliceOverlays.metadataFile}');
  final line = first.existsSync() ? first.readAsLinesSync().firstOrNull : null;
  _put(
    '$dir/${SliceOverlays.metadataFile}',
    metadataText(
      about ??
          (line != null && line.startsWith('# ')
              ? line.substring(2)
              : '$name.'),
      dependencies: dependencies,
      options: options,
      provenance: [...provenanceOf(meta), step],
      hold: meta['hold'] as String?,
      format: meta.containsKey('format') ? overlayFormat(meta) : null,
      compatible: compatibleOf(meta),
      migrating: migratingTo(meta),
    ),
  );
}

// alloc-cold: once per overlay of a split's check.
/// The view of the playable overlay [dir]: each path that it reads, lower
/// cased, with its size and CRC-32. Its own records ([_records]) are left
/// out, which a split writes again.
Map<String, FileSum> viewSums(String dir) {
  SliceOverlays.forget(dir);
  final out = <String, FileSum>{};
  for (final p in slicePaths(dir)) {
    if (_records.contains(p.toLowerCase())) continue;
    if (sliceGameFile(dir, p) case final f?) out[p.toLowerCase()] = sumOf(f);
  }
  return out;
}

/// The differences between the views [before] and [after], one line each,
/// at most [limit].
List<String> viewDifferences(
  Map<String, FileSum> before,
  Map<String, FileSum> after, {
  int limit = 20,
}) {
  final out = <String>[];
  for (final p in {...before.keys, ...after.keys}) {
    if (out.length >= limit) break;
    final (a, b) = (before[p], after[p]);
    if (a == b) continue;
    out.add(
      a == null
          ? '$p: added'
          : b == null
          ? '$p: gone'
          : '$p: ${a.size}:${a.crc} became ${b.size}:${b.crc}',
    );
  }
  return out;
}
