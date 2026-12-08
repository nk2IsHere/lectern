// The records that tell an overlay made over this game folder's season from
// one made over other files, as an episode copied from another computer (the
// overlay import design in docs/superpowers/specs). An overlay that others
// depend on records its content id as `contents`. An overlay records the ids
// of the overlays beneath it when its view was made right as `base`, the
// files that it reads from beneath with their CRC-32 and size in
// `cooked/base.json` and whether its Metal bundles carry Metal libraries as
// `metal`.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import 'game_folder.dart' show unitOf;
import 'game_metadata.dart';

/// The CRC-32 of [f]. An archive's entry gives it from the archive's index,
/// and a file on disk is read in 4 MB pieces once a process while its size
/// and time stay.
int crcOf(GameFile f) {
  if (f.crc case final c?) return c;
  final stat = File(f.path).statSync();
  final key =
      '${f.path}\t${stat.size}\t${stat.modified.microsecondsSinceEpoch}';
  return _looseCrcs[key] ??= _readCrc(f.path);
}

final _looseCrcs = <String, int>{};

int _readCrc(String path) {
  final r = File(path).openSync();
  try {
    final buf = Uint8List(1 << 22);
    var crc = 0;
    while (true) {
      final n = r.readIntoSync(buf);
      if (n == 0) break;
      crc = getCrc32(Uint8List.sublistView(buf, 0, n), crc);
    }
    return crc;
  } finally {
    r.closeSync();
  }
}

/// The CRC-32 and size of a file, which an overlay's record holds for each
/// path that it reads from beneath.
typedef FileSum = ({int crc, int size});

FileSum sumOf(GameFile f) => (crc: crcOf(f), size: f.length);

/// The content id of the overlay [dir], the first 16 hex digits of the
/// SHA-256 of its files that the overlays on it can read, each as a line of
/// its lower-cased path, CRC-32 and size, sorted. Its own units ([unitOf]),
/// which no overlay on it reads, are left out.
String contentsId(String dir) {
  final lines = <String>[];
  for (final e in overlayEntries(dir, '', recursive: true)) {
    final f = e.file;
    if (f == null || e.rel == SliceOverlays.metadataFile) continue;
    if (unitOf(e.rel) == '<own>') continue;
    lines.add('${e.rel.toLowerCase()}\t${crcOf(f)}\t${f.length}');
  }
  lines.sort();
  return sha256
      .convert(utf8.encode(lines.join('\n')))
      .toString()
      .substring(0, 16);
}

/// The files of the view of the overlay [dir] (`slicePaths`) that it reads
/// from the overlays beneath it, each with the file found there, by path.
/// A path that neither it nor an overlay beneath holds is a mod's.
Map<String, GameFile> filesBeneath(String dir) {
  final beneath = SliceOverlays.of(dir).beneath;
  final out = <String, GameFile>{};
  for (final p in slicePaths(dir)) {
    if (p.isEmpty || p.endsWith('/') || overlayGameFile(dir, p) != null) {
      continue;
    }
    for (final b in beneath) {
      if (overlayGameFile(b, p) case final f?) {
        out[p] = f;
        break;
      }
    }
  }
  return out;
}

/// The record of the overlay [dir] as `cooked/base.json` holds it, or null
/// without one. It holds the content ids that it was made over and each path
/// that it reads from beneath with its sum.
({Map<String, String> base, Map<String, FileSum> files})? readBaseRecord(
  String dir,
) {
  final f = overlayGameFile(dir, baseRecordFile);
  if (f == null) return null;
  final j = jsonDecode(f.readAsString()) as Map;
  return (
    base: {
      for (final MapEntry(:key, :value) in (j['base'] as Map).entries)
        '$key': '$value',
    },
    files: {
      for (final l in (j['files'] as List).cast<List>())
        l[0] as String: (crc: l[1] as int, size: l[2] as int),
    },
  );
}

/// Writes the records of the overlay [dir], which depends on others, as its
/// files and those beneath it stand. `cooked/base.json` gets each path that
/// it reads from beneath, and its `metadata.yml` the content id of each
/// overlay beneath it as `base` and its Metal record as `metal`. The record
/// is a loose file, written whole beside its path and renamed over it.
void writeBaseRecord(String dir) {
  SliceOverlays.forget(dir);
  final game = folderOf(dir);
  final ids = <String, String>{
    for (final b in SliceOverlays.of(dir).beneath)
      baseNameOf(b): contentsOf(SliceOverlays.metadataOf(b)) ?? contentsId(b),
  };
  final files = filesBeneath(dir);
  final paths = files.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final text = jsonEncode({
    'base': ids,
    'files': [
      for (final p in paths) [p, crcOf(files[p]!), files[p]!.length],
    ],
  });
  final made = File('$dir/$baseRecordFile.$pid.new')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  replaceFile(made.path, '$dir/$baseRecordFile');
  SliceOverlays.forget(dir);
  rewriteMetadata(dir, base: ids, metal: metalRecord(dir));
  // A season's records hold the id that this one gives it.
  for (final MapEntry(key: b, value: id) in ids.entries) {
    if (contentsOf(SliceOverlays.metadataOf('$game/$b')) == null) {
      rewriteMetadata('$game/$b', contents: id);
    }
  }
}

/// Writes the content id of the overlay [dir] (`contents:`) after a tool
/// changed its files and kept what the overlays on it read, and the records
/// of each overlay of its game folder that depends on it and was made over
/// it before ([writeBaseRecord]), one without records or whose `base` holds
/// its id before. An overlay made over other files stays foreign. [log]
/// gets a line per overlay.
void writeSeasonRecords(String dir, {void Function(String)? log}) {
  SliceOverlays.forget(dir);
  final name = baseNameOf(dir);
  final was = contentsOf(SliceOverlays.metadataOf(dir));
  final id = contentsId(dir);
  if (id != was) rewriteMetadata(dir, contents: id);
  log?.call('$name: contents $id');
  for (final o in dependentsOf(dir)) {
    final base = baseOf(SliceOverlays.metadataOf(o));
    if (base.isNotEmpty && base[name] != was) {
      log?.call('${baseNameOf(o)}: made over other files of $name, left');
      continue;
    }
    writeBaseRecord(o);
    log?.call('${baseNameOf(o)}: records written over $id');
  }
}

/// The overlays of the game folder of [dir] that depend on it, to any
/// depth. A folder whose name holds a dot is not an overlay.
List<String> dependentsOf(String dir) {
  final game = folderOf(dir), name = baseNameOf(dir);
  return [
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (!baseNameOf(d.path).contains('.') &&
          overlaysBeneath(game, baseNameOf(d.path)).contains(name))
        d.path,
  ]..sort();
}

/// The folder of an overlay's Metal shader bundles.
const metalBundles = 'cooked/shaders/bundle/metal';

/// Whether the Metal bundles of the overlay [dir] carry Metal libraries,
/// true when a shader of its first bundle with one has a library. Null
/// without Metal bundles.
bool? metalRecord(String dir) {
  for (final e in overlayEntries(dir, metalBundles)) {
    final f = e.file;
    if (f == null || !e.rel.endsWith('.shaderbundle.gz')) continue;
    final shaders = metalShaders(Uint8List.fromList(gzip.decode(f.bytes())));
    if (shaders.isEmpty) continue;
    return shaders.values.any((compiled) => compiled);
  }
  return null;
}

/// Each shader of the Metal bundle [bundle] by name with whether it carries
/// a Metal library.
Map<String, bool> metalShaders(Uint8List bundle) {
  final d = decodeShaderBundle(bundle) as List;
  return {
    for (final s in (d[0] as List? ?? const []).cast<List?>())
      if (s?[shaderBundleBackends['metal_desktop']!] case final List m)
        String.fromCharCodes((s![0] as List).cast<int>()):
            m[backendShaderCompiled] != null,
  };
}
