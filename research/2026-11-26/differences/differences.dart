// Why the game folder's per-episode versions differ: for every path an
// episode holds in a version other than its season's, the source files the
// slicer converted it from (its assets.json's outputs), as each episode's
// own boot resolves them (its manifest's resourceSets, those enabled). A
// path whose versions come from different source bytes differs by resource
// set; one whose sources are the same bytes differs by how it was
// converted: on a folder made at one commit, a converter that bakes a
// second file into its output. The 2026-11-25 survey's form for the folder
// of assets.json (research/2026-11-25/sets/differences.dart).
//
// dart --packages=.dart_tool/package_config.json \
//   research/2026-11-26/differences/differences.dart <game folder> <installs> > out.txt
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
  final game = args[0], installs = args[1];
  for (final MapEntry(key: season, value: eps) in seasons.entries) {
    final inst = GameInstall.open('$installs/$season');
    // Per episode: its view, and output path (lower case) → sources.
    final vfs = <String, GameVfs>{};
    final sources = <String, Map<String, List<String>>>{};
    final listed = <String, Set<String>>{};
    for (final e in eps) {
      final m =
          jsonDecode(File('$game/$e/manifest.json').readAsStringSync()) as Map;
      vfs[e] = GameVfs.mount(
        inst,
        enabledSets: {
          for (final s in (m['resourceSets'] as List).cast<Map>())
            if (s['enabled'] == true) '${s['name']}',
        },
        tolerant: true,
        includeUnregistered: false,
      );
      final map = sources[e] = {};
      final held = listed[e] = {};
      for (final line in File('$game/$e/assets.json').readAsLinesSync()) {
        final t = line.trim();
        if (!t.startsWith('{')) continue;
        final a =
            jsonDecode(t.endsWith(',') ? t.substring(0, t.length - 1) : t)
                as Map;
        for (final o in (a['outputs'] as List? ?? const [])) {
          final k = '$o'.toLowerCase();
          (map[k] ??= []).add('${a['source']}');
          held.add(k);
        }
      }
    }
    // The differing paths: an episode's own file outside its own units.
    // Each overlay's spelling of a path, by its lower case (a Linux volume
    // keeps case).
    final spelling = <String, Map<String, String>>{};
    Map<String, String> spellings(String overlay) => spelling[overlay] ??= () {
      final root = Directory('$game/$overlay');
      return {
        for (final f in root.listSync(recursive: true).whereType<File>())
          f.path.substring(root.path.length + 1).toLowerCase(): f.path
              .substring(root.path.length + 1),
      };
    }();
    final differing = <String>{};
    for (final e in eps) {
      for (final MapEntry(:key, :value) in spellings(e).entries) {
        if (!own(value)) differing.add(key);
      }
    }
    final fileDigest = <String, String>{};
    String? bytesOf(String overlay, String p) {
      final rel = spellings(overlay)[p];
      if (rel == null) return null;
      return fileDigest['$overlay/$rel'] ??= sha256
          .convert(File('$game/$overlay/$rel').readAsBytesSync())
          .toString();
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
        final mine = spellings(e).containsKey(p);
        (versions[mine ? 'own:$e' : 'season'] ??= []).add(e);
      }
      // A file whose versions hold the same bytes sits in an episode only
      // beside a sidecar that differs (its unit goes whole).
      final contents = {
        for (final v in versions.keys)
          bytesOf(v == 'season' ? season : v.substring(4), p),
      };
      if (contents.length < 2) {
        byClass.update(
          'same bytes, beside a sidecar',
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        continue;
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
      if (ex.length < 12) {
        ex.add('$p  ${versions.map((k, v) => MapEntry(k, v.length))}');
      }
    }
    print('== $season: ${differing.length} differing paths');
    for (final MapEntry(key: c, value: n) in byClass.entries) {
      final folders = (byClassFolder[c] ?? {}).entries.toList()
        ..sort((a, b) => b.value - a.value);
      print(
        '$c: $n  ${folders.take(10).map((f) => '${f.key} ${f.value}').join(', ')}',
      );
      for (final x in examples[c] ?? const <String>[]) {
        print('    $x');
      }
    }
    for (final v in vfs.values) {
      v.close();
    }
  }
}
