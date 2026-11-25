// Why the game folder's per-episode versions differ: for every path an
// episode holds in a version other than its season's, the source files the
// slicer converted it from (manifest.json's assets), as each episode's own
// boot resolves them (its resource_sets.json's enabled sets). A path whose
// versions come from different source bytes differs by resource set; one
// whose sources are the same bytes differs by how it was converted.
//
// dart --packages=tools/mcsm/.dart_tool/package_config.json \
//   research/2026-11-25/sets/differences.dart <game folder> <repo> > out.txt
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:telltale/telltale.dart';

const seasons = {
  's1': [
    'ep101', 'ep102', 'ep103', 'ep104', 'ep105', 'ep106', 'ep107', 'ep108', //
    'adv_forestTreehouse',
  ],
  's2': [
    'ep201', 'ep202', 'ep203', 'ep204', 'ep205', //
    'adv_orderHallTreasureRoom201',
  ],
};

bool own(String p) {
  final parts = p.split('/');
  return parts.length == 1 ||
      const {'scenes', 'cooked', 'shaders'}.contains(parts.first);
}

void main(List<String> args) {
  final game = args[0], repo = args[1];
  for (final MapEntry(key: season, value: eps) in seasons.entries) {
    final inst = GameInstall.open('$repo/$season');
    // Per episode: its view, and output path (lower case) → sources.
    final vfs = <String, GameVfs>{};
    final sources = <String, Map<String, List<String>>>{};
    final listed = <String, Set<String>>{};
    for (final e in eps) {
      final sets =
          (jsonDecode(File('$game/$e/resource_sets.json').readAsStringSync())
                  as List)
              .cast<Map>();
      vfs[e] = GameVfs.mount(
        inst,
        enabledSets: {
          for (final s in sets)
            if (s['enabled'] == true) '${s['name']}',
        },
        tolerant: true,
        includeUnregistered: false,
      );
      final m =
          jsonDecode(File('$game/$e/manifest.json').readAsStringSync()) as Map;
      final map = sources[e] = {};
      for (final a in (m['assets'] as List).cast<Map>()) {
        for (final o in (a['outputs'] as List? ?? const [])) {
          (map['$o'.toLowerCase()] ??= []).add('${a['source']}');
        }
      }
      listed[e] = {
        for (final l in File('$game/$e/files.txt').readAsLinesSync())
          if (l.isNotEmpty) l.toLowerCase(),
      };
    }
    // The differing paths: an episode's own file outside its own units.
    final differing = <String>{};
    for (final e in eps) {
      final root = Directory('$game/$e');
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        final rel = f.path.substring(root.path.length + 1);
        if (!own(rel) && rel != 'files.txt') differing.add(rel.toLowerCase());
      }
    }
    final digest = <String, String>{};
    String? sourceId(String e, String source) {
      final c = vfs[e]!.resolve(source);
      if (c == null) return null;
      final key = '${c.mount.fileName}:${c.entry.name}';
      return digest[key] ??= () {
        final b = c.open();
        try {
          return sha256.convert(b.read(0, b.length)).toString();
        } finally {
          b.close();
        }
      }();
    }

    final byClass = <String, int>{};
    final byClassFolder = <String, Map<String, int>>{};
    final examples = <String, List<String>>{};
    for (final p in differing) {
      // Each holder's version: its own file or the season's.
      final versions = <String, List<String>>{};
      for (final e in eps) {
        if (!listed[e]!.contains(p)) continue;
        final mine = File('$game/$e/$p').existsSync();
        (versions[mine ? 'own:$e' : 'season'] ??= []).add(e);
      }
      // The source bytes behind each version (its first holder's).
      final ids = <String, String>{};
      var unmapped = false;
      for (final MapEntry(key: v, value: holders) in versions.entries) {
        final e = holders.first;
        final srcs = sources[e]![p];
        if (srcs == null) {
          unmapped = true;
          continue;
        }
        ids[v] = [for (final s in srcs) '$s=${sourceId(e, s)}'].join(',');
      }
      final cls = unmapped
          ? 'no source in the manifest'
          : ids.values.toSet().length > 1
          ? 'source differs'
          : 'same source, converted differently';
      byClass.update(cls, (n) => n + 1, ifAbsent: () => 1);
      final folder = p
          .split('/')
          .take(p.startsWith('json/') || p.startsWith('audio/') ? 2 : 1)
          .join('/');
      (byClassFolder[cls] ??= {}).update(
        folder,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
      final ex = examples[cls] ??= [];
      if (ex.length < 12)
        ex.add('$p  ${versions.map((k, v) => MapEntry(k, v.length))}');
    }
    print('== $season: ${differing.length} differing paths');
    for (final MapEntry(key: c, value: n) in byClass.entries) {
      final folders = byClassFolder[c]!.entries.toList()
        ..sort((a, b) => b.value - a.value);
      print(
        '$c: $n  ${folders.take(10).map((f) => '${f.key} ${f.value}').join(', ')}',
      );
      for (final x in examples[c]!) {
        print('    $x');
      }
    }
    for (final v in vfs.values) {
      v.close();
    }
  }
}
