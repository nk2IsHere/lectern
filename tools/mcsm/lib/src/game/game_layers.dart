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
import 'game_update.dart' show cookedNames;

/// The files that each layer keeps of its own, whatever their bytes: the
/// boot and the asset list that make it playable.
const layerFiles = {'manifest.json', 'assets.json'};

/// The episode's cooked records, whose copy in the base is the newest of
/// the options'.
final _newestCopy = {for (final k in cookedNames) 'cooked/$k.json'};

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
  final own = {for (final o in options) o.option: _ownFiles('$game/${o.from}')};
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
      // The copy whose time keeps every option's records as current as
      // they were: a cooked record the newest, anything that a record is
      // made from the oldest (staleRecords).
      final newest = _newestCopy.contains(p);
      final pick = held.reduce((a, b) {
        final (ta, tb) = (a.$2.$2.modified, b.$2.$2.modified);
        return (newest ? tb.isAfter(ta) : tb.isBefore(ta)) ? b : a;
      });
      base[pick.$2.$1] = pick.$2.$2;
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
/// folder [game] as [planSplit] plans it. An option's overlay is its layer,
/// or for the default option of a folder of the layout before layers [base]
/// itself, which then becomes the base after its layer is made beside it.
/// Without such an option the base is made beside the layers and put in
/// place before any layer gives up its files. Each layer lies on the base
/// and gets its base record, and the base records the options in
/// `options:`. [step] goes into every `metadata.yml` written. Every overlay
/// must be packed. Returns the plan.
SplitPlan splitLayers(
  String game,
  String base,
  List<SplitOption> options, {
  required MadeStep step,
}) {
  game = slashed(game);
  for (final o in options) {
    _checkPacked('$game/${o.from}');
    if (o.from != o.layer && o.from != base) {
      throw StateError(
        '${o.from}: an option other than the default keeps '
        'its overlay as its layer.',
      );
    }
  }
  final plan = planSplit(game, options);
  final inBase = options.any((o) => o.from == base);
  final order = _entryOrder('$game/${inBase ? base : options.first.from}');
  List<(String, EntrySource)> sources(Map<String, GameFile> files) => [
    for (final p in inNeedOrder(files.keys, order))
      (p, EntrySource.of(files[p]!)),
  ];
  final baseMeta =
      overlayMetadata('$game/${inBase ? base : options.first.from}') ??
      const {};
  final made = [for (final o in options) o.option];
  if (!inBase) {
    _putBeside(game, base, (dir) {
      writeOverlayArchives(dir, sources(plan.base), name: base);
      _writeMeta(
        dir,
        base,
        '$base: the base of the layers ${options.map((o) => o.layer).join(', ')}.',
        baseMeta,
        SliceOverlays.dependenciesOf(baseMeta),
        step,
        options: made,
      );
    });
  }
  // The base takes its copies from every option's archive: each option's
  // overlay is written again only after the base.
  for (final o in options) {
    if (o.from != base) continue;
    final from = '$game/${o.from}';
    final record = File('$from/$baseRecordFile');
    final kept = record.existsSync() ? record.readAsBytesSync() : null;
    _putBeside(game, o.layer, (dir) {
      writeOverlayArchives(dir, sources(plan.layers[o.option]!), name: o.layer);
      _writeMeta(
        dir,
        o.layer,
        '${o.layer}: the ${o.option} layer of $base.',
        overlayMetadata(from) ?? const {},
        [base],
        step,
      );
      if (kept != null) _put('$dir/$baseRecordFile', kept);
    });
  }
  if (inBase) {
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
      options: made,
    );
  }
  for (final o in options) {
    if (o.from == base) continue;
    final layer = '$game/${o.layer}';
    final meta = overlayMetadata(layer) ?? const {};
    writeOverlayArchives(layer, sources(plan.layers[o.option]!));
    _writeMeta(layer, o.layer, null, meta, [base], step);
  }
  SliceOverlays.forgetAll();
  for (final o in options) {
    writeBaseRecord('$game/${o.layer}');
  }
  // The base records the seasons that it was made over as a layer does,
  // which tells a base copied onto other files.
  final at = '$game/$base';
  rewriteMetadata(
    at,
    base: {
      for (final d in SliceOverlays.dependenciesOf(overlayMetadata(at)))
        d:
            contentsOf(SliceOverlays.metadataOf('$game/$d')) ??
            contentsId('$game/$d'),
    },
    metal: metalRecord(at),
  );
  return plan;
}

// alloc-cold: once per episode of a fold.
/// Folds the base [base] of the game folder [game] back into each layer
/// that lies on it: a layer takes every file of the base that it does not
/// hold and lies on the base's dependencies, then the base is deleted.
/// [step] goes into every layer's `metadata.yml`. The base and its layers
/// must be packed. Returns the layers.
List<String> foldLayers(String game, String base, {required MadeStep step}) {
  game = slashed(game);
  final at = '$game/$base';
  _checkPacked(at);
  final baseMeta = overlayMetadata(at) ?? const {};
  final shared = _ownFiles(at);
  final layers = layersOn(game, base);
  for (final l in layers) {
    final dir = '$game/$l';
    _checkPacked(dir);
    final own = _ownFiles(dir);
    final files = {
      for (final MapEntry(:key, :value) in shared.entries)
        if (!own.containsKey(key)) key: value,
      ...own,
    };
    final order = [..._entryOrder(at), ..._entryOrder(dir)];
    writeOverlayArchives(dir, [
      for (final p in inNeedOrder([for (final f in files.values) f.$1], order))
        (p, EntrySource.of(files[p.toLowerCase()]!.$2)),
    ]);
    _writeMeta(
      dir,
      l,
      null,
      overlayMetadata(dir) ?? const {},
      SliceOverlays.dependenciesOf(baseMeta),
      step,
    );
  }
  Directory(at).deleteSync(recursive: true);
  SliceOverlays.forgetAll();
  for (final l in layers) {
    writeBaseRecord('$game/$l');
  }
  return layers;
}

/// The overlays of [game] that the tools made and that lie on [base].
List<String> layersOn(String game, String base) => [
  for (final d in listSlashed(Directory(game)).whereType<Directory>())
    if (_liesOn(d.path, base)) baseNameOf(d.path),
]..sort();

bool _liesOn(String dir, String base) {
  if (baseNameOf(dir).contains('.')) return false;
  final m = SliceOverlays.metadataOf(dir);
  return m != null &&
      m['format'] != null &&
      SliceOverlays.dependenciesOf(m).contains(base);
}

/// The files of the overlay [dir] itself by their lower-cased paths, each
/// with its path and file, without the records that a split or a fold
/// writes again.
Map<String, (String, GameFile)> _ownFiles(String dir) => {
  for (final e in overlayEntries(dir, '', recursive: true))
    if (e.file case final f? when !_records.contains(e.rel.toLowerCase()))
      e.rel.toLowerCase(): (e.rel, f),
};

/// Fails unless the overlay [dir] is packed with no loose game file.
void _checkPacked(String dir) {
  final loose = [
    for (final f in overlayLooseFiles(dir, step: 'split'))
      if (!f.endsWith('.zip') && !_records.contains(f.toLowerCase())) f,
  ];
  if (!PackedLayer.packedAt(dir) || loose.isNotEmpty) {
    throw StateError('$dir is not packed: pack it first (mcsm game pack).');
  }
}

/// Makes the overlay [name] of [game] with [make] in a folder of its own
/// beside it and puts it in place whole. Fails when [name] exists.
void _putBeside(String game, String name, void Function(String dir) make) {
  final made = '$game/.$name.split';
  if (Directory(made).existsSync()) Directory(made).deleteSync(recursive: true);
  Directory(made).createSync();
  make(made);
  if (Directory('$game/$name').existsSync()) {
    throw StateError(
      '$game/$name exists: a split stopped before; fold its layers back '
      'and run it again.',
    );
  }
  Directory(made).renameSync('$game/$name');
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
