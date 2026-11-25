// How many of an episode's symbol names (the manifest's `symbols`, named by
// the slicer from the install's file names, the exe's symbol table and the
// Lua constants) the game folder alone can name: its files' Telltale names
// (the manifest's assets and files), its scripts' string literals, the
// names its records hold and the script literals inside their strings.
//
// dart --packages=.dart_tool/package_config.json \
//   research/2026-11-25/manifest/symbols_coverage.dart <game folder>
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart' show crc64OfName, hex64;

void main(List<String> args) {
  final game = args[0];
  for (final e in [
    'ep101', 'ep104', 'adv_forestTreehouse', 'ep201', 'ep205', //
  ]) {
    final ep = '$game/$e';
    final m = jsonDecode(File('$ep/manifest.json').readAsStringSync()) as Map;
    final want = (m['symbols'] as Map).cast<String, String>();
    final names = <String>{};
    for (final a in (m['assets'] as List).cast<Map>()) {
      names.add('${a['source']}');
    }
    for (final l in (m['files'] as Map).values) {
      names.addAll((l as List).cast<String>());
    }
    for (final u in (m['unresolved'] as List).cast<Map>()) {
      names.add('${u['ref']}');
    }
    final quoted = RegExp(r'"([^"\n]{1,120})"');
    for (final f in sliceListing(ep, 'scripts/view').whereType<File>()) {
      for (final q in quoted.allMatches(
        f.readAsStringSync().replaceAll(r'\"', '"'),
      )) {
        names.add(q[1]!);
      }
    }
    // The compiled scripts' string constants (a view can lose some).
    final printable = RegExp(r'[\x20-\x7e]{3,120}');
    for (final f in sliceListing(ep, 'scripts').whereType<File>()) {
      if (!f.path.endsWith('.luac')) continue;
      for (final q in printable.allMatches(
        latin1.decode(f.readAsBytesSync()),
      )) {
        names.add(q[0]!);
      }
    }
    final named = RegExp(r'"name": "([^"]+)"');
    // Script literals inside the records' strings (a dialog's script text).
    final inner = RegExp(r'\\"([^"\\\n]{1,120})\\"');
    for (final d in ['json', 'flows']) {
      for (final f in sliceListing(ep, d, recursive: true).whereType<File>()) {
        final t = f.readAsStringSync();
        for (final q in named.allMatches(t)) {
          names.add(q[1]!);
        }
        for (final q in inner.allMatches(t)) {
          names.add(q[1]!);
        }
      }
    }
    // A performance chore's file names its node: env_<scene>_<name>_<n>.
    final chore = RegExp(r'^env_[^_]+_(.+)_\d+\.chore$');
    for (final n in [...names]) {
      if (chore.firstMatch(n) case final c?) names.add(c[1]!);
    }
    final have = {for (final n in names) hex64(crc64OfName(n)): n};
    final hit = want.keys.where(have.containsKey).length;
    final miss = [
      for (final MapEntry(:key, :value) in want.entries)
        if (!have.containsKey(key)) value,
    ];
    stdout.writeln(
      '$e: ${want.length} names, $hit from the folder '
      '(${(100 * hit / want.length).toStringAsFixed(1)} %); missing e.g. '
      '${miss.take(8).join(', ')}',
    );
  }
}
