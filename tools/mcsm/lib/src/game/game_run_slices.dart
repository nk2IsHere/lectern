// The player's runs name the slice that they played in their routes'
// headers and their debug saves. An episode's base does not play alone, so
// the split of the game folder moves each such name to the episode's
// default layer (the variant layers design in docs/superpowers/specs).

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// [slice] with its last part, an episode's base of [d], as that episode's
/// default layer, such as `…/converted/game/ep101_male` for
/// `…/converted/game/ep101`, or null for any other slice.
String? layerSlice(String slice, Declarations d) {
  final cut = slice.lastIndexOf('/');
  final name = slice.substring(cut + 1);
  if (d.layersOfBase(name).isEmpty) return null;
  return '${slice.substring(0, cut + 1)}${d.playableNamed(name)}';
}

// alloc-cold: once per update that split episodes.
/// Moves the slices of the runs under [runs] that name an episode's base
/// of [d] to its default layer ([layerSlice]): the `slice` of each
/// `route.jsonl`'s header and of each debug save's `save.json`. Returns the
/// count of files written again.
int moveRunSlices(String runs, Declarations d) {
  final root = Directory(runs);
  if (!root.existsSync()) return 0;
  var n = 0;
  for (final run in root.listSync().whereType<Directory>()) {
    final saves = Directory('${run.path}/saves');
    for (final dir in [
      run,
      if (saves.existsSync()) ...saves.listSync().whereType<Directory>(),
    ]) {
      if (_moveRoute(File('${dir.path}/route.jsonl'), d)) n++;
      if (_moveSave(File('${dir.path}/save.json'), d)) n++;
    }
  }
  return n;
}

bool _moveRoute(File f, Declarations d) {
  if (!f.existsSync()) return false;
  final text = f.readAsStringSync();
  final end = text.indexOf('\n');
  final head = end < 0 ? text : text.substring(0, end);
  final Map header;
  try {
    header = jsonDecode(head) as Map;
  } on FormatException {
    return false;
  }
  final layer = switch (header['slice']) {
    final String s => layerSlice(s, d),
    _ => null,
  };
  if (layer == null) return false;
  header['slice'] = layer;
  _put(f, '${jsonEncode(header)}${end < 0 ? '' : text.substring(end)}');
  return true;
}

bool _moveSave(File f, Declarations d) {
  if (!f.existsSync()) return false;
  final Map save;
  try {
    save = jsonDecode(f.readAsStringSync()) as Map;
  } on FormatException {
    return false;
  }
  final layer = switch (save['slice']) {
    final String s => layerSlice(s, d),
    _ => null,
  };
  if (layer == null) return false;
  save['slice'] = layer;
  _put(f, const JsonEncoder.withIndent(' ').convert(save));
  return true;
}

/// Writes [text] whole beside [f] and renames it over [f].
void _put(File f, String text) {
  final made = File('${f.path}.$pid.new')..writeAsStringSync(text);
  replaceFile(made.path, f.path);
}
