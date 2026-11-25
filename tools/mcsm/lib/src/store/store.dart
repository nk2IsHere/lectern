import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'file_link.dart';

/// One file of an episode's map: its path in the episode, its size and its
/// content's SHA-256 (hex).
typedef MapEntryLine = ({String path, int size, String hash});

/// The game tree's store (its spec in docs/superpowers/specs):
/// each content once under `objects/<2 hex>/<sha256>`, and per episode a
/// map (`<season>/<episode>.tsv`) from its paths to contents. An episode's
/// tree is made from its map, each file a link to its object.
class Store {
  Store(this.root);
  final String root;

  static const header = '# mcsm.store/1';

  String objectPath(String hash) =>
      '$root/objects/${hash.substring(0, 2)}/$hash';
  String mapPath(String episode) => '$root/$episode.tsv';

  /// The map of [episode] (`<season>/<episode>`).
  List<MapEntryLine> readMap(String episode) {
    final lines = File(mapPath(episode)).readAsLinesSync();
    if (lines.isEmpty || !lines.first.startsWith(header)) {
      throw FormatException('${mapPath(episode)}: not a store map');
    }
    return [
      for (final l in lines.skip(1))
        if (l.isNotEmpty) _entry(l),
    ];
  }

  static MapEntryLine _entry(String l) {
    final p = l.split('\t');
    return (path: p[0], size: int.parse(p[1]), hash: p[2]);
  }

  void writeMap(String episode, List<MapEntryLine> entries) {
    final sorted = [...entries]..sort((a, b) => a.path.compareTo(b.path));
    final f = File(mapPath(episode))..parent.createSync(recursive: true);
    final b = StringBuffer('$header $episode\n');
    for (final e in sorted) {
      b.writeln('${e.path}\t${e.size}\t${e.hash}');
    }
    // Written whole, then moved over the old map.
    final tmp = File('${f.path}.tmp')..writeAsStringSync(b.toString());
    tmp.renameSync(f.path);
  }

  /// The episodes with a map, as `<season>/<episode>`.
  List<String> episodes() {
    final d = Directory(root);
    if (!d.existsSync()) return const [];
    return [
      for (final s in d.listSync().whereType<Directory>())
        if (!s.path.endsWith('/objects'))
          for (final f in s.listSync().whereType<File>())
            if (f.path.endsWith('.tsv'))
              '${_name(s.path)}/${_name(f.path).replaceAll('.tsv', '')}',
    ]..sort();
  }

  static String _name(String p) => p.split(Platform.pathSeparator).last;

  /// Takes [slice]'s files in as [episode]: each content the store lacks
  /// becomes an object (linked from the slice's file), and the episode's
  /// map is written. With [only], only those paths of the slice are taken
  /// and the rest of the old map is kept. Returns (files, objects added,
  /// bytes added).
  Future<(int, int, int)> add(
    String slice,
    String episode, {
    List<String>? only,
    void Function(String)? log,
  }) async {
    final listed = only ?? listFiles(slice);
    final folders = [
      for (final p in listed)
        if (p.endsWith('/')) p,
    ];
    final files = [
      for (final p in listed)
        if (!p.endsWith('/')) p,
    ];
    final hashes = await hashFiles([for (final p in files) '$slice/$p']);
    final old = only == null || !File(mapPath(episode)).existsSync()
        ? const <MapEntryLine>[]
        : readMap(episode);
    final taken = {...listed};
    final entries = <MapEntryLine>[
      for (final e in old)
        if (!taken.contains(e.path)) e,
    ];
    var added = 0, bytes = 0;
    final made = <String>{};
    for (final p in folders) {
      entries.add((path: p, size: 0, hash: folder));
    }
    for (var i = 0; i < files.length; i++) {
      final src = '$slice/${files[i]}';
      final size = File(src).lengthSync();
      final h = hashes[i];
      entries.add((path: files[i], size: size, hash: h));
      final obj = objectPath(h);
      if (File(obj).existsSync()) continue;
      final dir = obj.substring(0, obj.lastIndexOf('/'));
      if (made.add(dir)) Directory(dir).createSync(recursive: true);
      // Linked under a temporary name, then renamed: an object is whole
      // or absent.
      final tmp = '$obj.tmp';
      if (File(tmp).existsSync()) File(tmp).deleteSync();
      linkFile(src, tmp);
      File(tmp).renameSync(obj);
      added++;
      bytes += size;
    }
    writeMap(episode, entries);
    log?.call('$episode: ${listed.length} entries, $added objects added');
    return (listed.length, added, bytes);
  }

  /// Makes [episode]'s tree in [dir] (which must not exist) from its map.
  /// Returns how many files were made each way.
  Map<LinkKind, int> make(String episode, String dir) {
    if (FileSystemEntity.typeSync(dir) != FileSystemEntityType.notFound) {
      throw StateError('$dir exists');
    }
    final counts = {for (final k in LinkKind.values) k: 0};
    final made = <String>{};
    for (final e in readMap(episode)) {
      if (e.hash == folder) {
        Directory('$dir/${e.path}').createSync(recursive: true);
        continue;
      }
      final dst = '$dir/${e.path}';
      final parent = dst.substring(0, dst.lastIndexOf('/'));
      if (made.add(parent)) Directory(parent).createSync(recursive: true);
      final k = linkFile(objectPath(e.hash), dst);
      counts[k] = counts[k]! + 1;
    }
    return counts;
  }

  /// Puts [episode]'s tree in [live]'s place: made beside it from the map,
  /// checked by paths and sizes (its contents are the objects'), then
  /// swapped in; the old folder is removed. Returns the problems that kept
  /// it from being swapped (none: swapped).
  Future<List<String>> replace(String episode, String live) async {
    final made = '$live.store-new', old = '$live.store-old';
    for (final p in [made, old]) {
      if (FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound) {
        return ['$p exists'];
      }
    }
    make(episode, made);
    final problems = await checkTree(episode, made, contents: false);
    if (problems.isNotEmpty) {
      Directory(made).deleteSync(recursive: true);
      return problems;
    }
    if (Directory(live).existsSync()) Directory(live).renameSync(old);
    Directory(made).renameSync(live);
    if (Directory(old).existsSync()) Directory(old).deleteSync(recursive: true);
    return const [];
  }

  /// What does not hold in [episode]'s tree [dir]: paths missing, extra or
  /// of another size, and with [contents] another content.
  Future<List<String>> checkTree(
    String episode,
    String dir, {
    bool contents = true,
  }) async {
    final map = readMap(episode);
    final problems = <String>[];
    final present = listFiles(dir).toSet();
    for (final e in map) {
      if (!present.remove(e.path)) {
        problems.add('missing ${e.path}');
      } else if (e.hash != folder &&
          File('$dir/${e.path}').lengthSync() != e.size) {
        problems.add('size ${e.path}');
      }
    }
    for (final p in present) {
      problems.add('extra $p');
    }
    if (contents && problems.isEmpty) {
      final files = [
        for (final e in map)
          if (e.hash != folder) e,
      ];
      final hashes = await hashFiles([for (final e in files) '$dir/${e.path}']);
      for (var i = 0; i < files.length; i++) {
        if (hashes[i] != files[i].hash) {
          problems.add('content ${files[i].path}');
        }
      }
    }
    return problems;
  }

  /// The objects whose content is not their name, and the objects the maps
  /// name that are missing.
  Future<List<String>> checkObjects() async {
    final problems = <String>[];
    final objs = <String>[];
    final dir = Directory('$root/objects');
    if (dir.existsSync()) {
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        objs.add(f.path);
      }
    }
    final hashes = await hashFiles(objs);
    final have = <String>{};
    for (var i = 0; i < objs.length; i++) {
      final name = _name(objs[i]);
      have.add(name);
      if (hashes[i] != name) problems.add('object $name holds ${hashes[i]}');
    }
    for (final ep in episodes()) {
      for (final e in readMap(ep)) {
        if (e.hash != folder && !have.contains(e.hash)) {
          problems.add('$ep: no object ${e.hash}');
        }
      }
    }
    return problems;
  }

  /// The objects no episode's map names (left by a reslice that replaced
  /// a map), removed unless [dryRun]. Returns their count and bytes.
  (int, int) prune({bool dryRun = true}) {
    final named = <String>{
      for (final ep in episodes())
        for (final e in readMap(ep))
          if (e.hash != folder) e.hash,
    };
    var count = 0, bytes = 0;
    final dir = Directory('$root/objects');
    if (!dir.existsSync()) return (0, 0);
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (named.contains(_name(f.path))) continue;
      count++;
      bytes += f.lengthSync();
      if (!dryRun) f.deleteSync();
    }
    return (count, bytes);
  }

  /// The store's bytes, and per episode its bytes and the bytes of its
  /// contents no other episode has.
  ({int store, Map<String, (int, int)> episodes}) stats() {
    final owners = <String, Set<String>>{};
    final sizes = <String, int>{};
    final eps = episodes();
    final totals = <String, int>{};
    for (final ep in eps) {
      var t = 0;
      for (final e in readMap(ep)) {
        if (e.hash == folder) continue;
        (owners[e.hash] ??= {}).add(ep);
        sizes[e.hash] = e.size;
        t += e.size;
      }
      totals[ep] = t;
    }
    final own = {for (final ep in eps) ep: 0};
    owners.forEach((h, s) {
      if (s.length == 1) own[s.first] = own[s.first]! + sizes[h]!;
    });
    return (
      store: sizes.values.fold(0, (a, b) => a + b),
      episodes: {for (final ep in eps) ep: (totals[ep]!, own[ep]!)},
    );
  }

  /// [dir]'s files, as paths under it with `/`, sorted, and its empty
  /// folders as `<path>/` (a map keeps them, so a tree is its slice
  /// exactly). Links are not followed.
  static List<String> listFiles(String dir) {
    final base = Directory(dir).absolute.path;
    final out = <String>[];
    for (final f in Directory(
      base,
    ).listSync(recursive: true, followLinks: false)) {
      final rel = f.path.substring(base.length + 1).replaceAll('\\', '/');
      if (f is File) {
        out.add(rel);
      } else if (f is Directory && f.listSync().isEmpty) {
        out.add('$rel/');
      }
    }
    return out..sort();
  }

  /// A map entry of an empty folder (its path ends in `/`).
  static const folder = '-';

  /// The SHA-256 (hex) of each of [paths], hashed on several isolates:
  /// the files dealt out largest first, so each isolate gets a like share
  /// of the bytes (a slice's big files sit together by path).
  static Future<List<String>> hashFiles(List<String> paths) async {
    if (paths.isEmpty) return const [];
    final workers = (Platform.numberOfProcessors - 2).clamp(1, 8);
    final sizes = [for (final p in paths) File(p).lengthSync()];
    final order = List.generate(paths.length, (i) => i)
      ..sort((a, b) => sizes[b].compareTo(sizes[a]));
    final parts = List.generate(workers, (_) => <int>[]);
    final load = List.filled(workers, 0);
    for (final i in order) {
      var w = 0;
      for (var k = 1; k < workers; k++) {
        if (load[k] < load[w]) w = k;
      }
      parts[w].add(i);
      load[w] += sizes[i] + 4096;
    }
    final results = await Future.wait([
      for (final part in parts)
        if (part.isNotEmpty)
          Isolate.run(() => [for (final i in part) hashFile(paths[i])]),
    ]);
    final out = List.filled(paths.length, '');
    var r = 0;
    for (final part in parts) {
      if (part.isEmpty) continue;
      final hashes = results[r++];
      for (var k = 0; k < part.length; k++) {
        out[part[k]] = hashes[k];
      }
    }
    return out;
  }

  /// The SHA-256 (hex) of the file at [path], read in 4 MB pieces.
  static String hashFile(String path) {
    final sink = _DigestSink();
    final input = sha256.startChunkedConversion(sink);
    final f = File(path).openSync();
    try {
      final buf = Uint8List(1 << 22);
      while (true) {
        final n = f.readIntoSync(buf);
        if (n == 0) break;
        input.addSlice(buf, 0, n, false);
      }
    } finally {
      f.closeSync();
    }
    input.close();
    return sink.value.toString();
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
