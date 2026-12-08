// Compares two game folders overlay by overlay: `dart run tool/game_same.dart
// <a> <b>`. Each playable overlay's view without mods and each season's own
// files are compared path by path, the spelling of each path included, and
// every file is hashed whole once per folder, an archive's entry decompressed.
// Prints each overlay's count of paths and of differences with the first of
// them, and exits 0 when every overlay holds the same paths with the same
// bytes. The `metadata.yml` files are left out.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_files.dart' show hashGameFiles;

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('usage: game_same.dart <game a> <game b>');
    exit(2);
  }
  final a = await _views(slashed(args[0])), b = await _views(slashed(args[1]));
  var differ = 0;
  for (final o in {...a.keys, ...b.keys}.toList()..sort()) {
    final x = a[o] ?? const {}, y = b[o] ?? const {};
    final bad = [
      for (final p in {...x.keys, ...y.keys})
        if (x[p] != y[p])
          '${x[p] == null
              ? 'only in b'
              : y[p] == null
              ? 'only in a'
              : 'differs'}: $p',
    ]..sort();
    differ += bad.length;
    stdout.writeln(
      '$o: ${x.length} and ${y.length} paths, ${bad.length} differ',
    );
    for (final l in bad.take(20)) {
      stdout.writeln('  $l');
    }
  }
  stdout.writeln(differ == 0 ? 'same' : '$differ paths differ');
  exit(differ == 0 ? 0 : 1);
}

/// Each overlay of [game] by name with its paths' hashes: a playable
/// overlay's view without mods, another overlay's own files.
Future<Map<String, Map<String, String>>> _views(String game) async {
  final listed = <String, List<(String, GameFile)>>{};
  for (final d in listSlashed(Directory(game)).whereType<Directory>()) {
    if (!File('${d.path}/${SliceOverlays.metadataFile}').existsSync()) continue;
    final name = baseNameOf(d.path);
    listed[name] = [
      for (final e
          in SliceOverlays.playable(d.path)
              ? sliceEntries(d.path, '', recursive: true, mods: false)
              : overlayEntries(d.path, '', recursive: true))
        if (e.file case final f? when e.rel != SliceOverlays.metadataFile)
          (e.rel, f),
    ];
  }
  final files = <String, GameFile>{
    for (final l in listed.values)
      for (final (_, f) in l) _key(f): f,
  };
  final keys = files.keys.toList();
  stderr.writeln('$game: hashing ${keys.length} files');
  final hashes = await hashGameFiles([for (final k in keys) files[k]!]);
  final hashOf = {for (var i = 0; i < keys.length; i++) keys[i]: hashes[i]};
  return {
    for (final MapEntry(key: o, value: l) in listed.entries)
      o: {for (final (rel, f) in l) rel: hashOf[_key(f)]!},
  };
}

String _key(GameFile f) => '${f.path}#${f.entry}';
