// An episode's symbol names, cooked from its own files: every symbol its
// records and flows hold (`$sym`, `$handle`), named where its files name it
// (the one-game-folder spec in docs/superpowers/specs, "Applying the
// verdicts"; formats/port/slice.md "The manifest's records"). The slicer
// named them from the install; the folder names all but one or two an
// episode (install file names no episode holds), research/2026-11-25/
// manifest/symbols_coverage.dart.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart' show crc64OfName, hex64;

/// The names of the symbols the episode [slice]'s records and flows hold,
/// by symbol (16 hex digits), in the order the records hold them.
Map<String, String> cookSymbols(String slice) {
  final names = <String, String>{};
  void add(String n) => names.putIfAbsent(hex64(crc64OfName(n)), () => n);
  final m = jsonDecode(File('$slice/manifest.json').readAsStringSync()) as Map;
  for (final a in (m['assets'] as List? ?? const []).cast<Map>()) {
    add('${a['source']}');
  }
  for (final l in (m['files'] as Map? ?? const {}).values) {
    (l as List).cast<String>().forEach(add);
  }
  for (final u in (m['unresolved'] as List? ?? const []).cast<Map>()) {
    add('${u['ref']}');
  }
  // The scripts' string literals: their views', and their compiled
  // constants' (a view can lose some).
  final quoted = RegExp(r'"([^"\n]{1,120})"');
  for (final f in sliceListing(slice, 'scripts/view').whereType<File>()) {
    for (final q in quoted.allMatches(
      f.readAsStringSync().replaceAll(r'\"', '"'),
    )) {
      add(q[1]!);
    }
  }
  final printable = RegExp(r'[\x20-\x7e]{3,120}');
  for (final f in sliceListing(slice, 'scripts').whereType<File>()) {
    if (!f.path.endsWith('.luac')) continue;
    for (final q in printable.allMatches(latin1.decode(f.readAsBytesSync()))) {
      add(q[0]!);
    }
  }
  // The records' names and the script literals inside their strings (a
  // dialog's script text); the symbols they hold, in path order.
  final named = RegExp(r'"name": "([^"]+)"');
  final inner = RegExp(r'\\"([^"\\\n]{1,120})\\"');
  final sym = RegExp(r'"\$(?:sym|handle)": "([0-9a-f]{16})"');
  final held = <String>{};
  for (final d in const ['json', 'flows']) {
    final files =
        sliceListing(
            slice,
            d,
            recursive: true,
          ).whereType<File>().map((f) => (_rel(f.path, d), f)).toList()
          ..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, f) in files) {
      final t = f.readAsStringSync();
      for (final q in named.allMatches(t)) {
        add(q[1]!);
      }
      for (final q in inner.allMatches(t)) {
        add(q[1]!);
      }
      for (final q in sym.allMatches(t)) {
        held.add(q[1]!);
      }
    }
  }
  // A performance chore's file names its node: env_<scene>_<name>_<n>.
  final chore = RegExp(r'^env_[^_]+_(.+)_\d+\.chore$');
  for (final n in [...names.values]) {
    if (chore.firstMatch(n) case final c?) add(c[1]!);
  }
  return {
    for (final h in held)
      if (h != '0000000000000000') h: ?names[h],
  };
}

/// [path]'s part from its folder [dir] on (`json/…`, `flows/…`), whichever
/// overlay holds it.
String _rel(String path, String dir) {
  final i = path.lastIndexOf('/$dir/');
  return i < 0 ? path : path.substring(i + 1);
}
