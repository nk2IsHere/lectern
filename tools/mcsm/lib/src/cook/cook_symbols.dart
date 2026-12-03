// An episode's symbol names, cooked from its own files: every symbol its
// records and flows hold (`$sym`, `$handle`), named where its files name it
// (the one-game-folder spec in docs/superpowers/specs, "Applying the
// verdicts"; formats/port/slice.md "The manifest's records"). The slicer
// names them from the install; the folder names all but a few an episode
// (install file names no episode holds; the research script
// symbols_coverage.dart).

import 'dart:convert';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart'
    show LuaChunk, TelltaleFormatError, crc64OfName, hex64;

/// The names of the symbols the episode [slice]'s records and flows hold,
/// by symbol (16 hex digits), in the order the records hold them.
Map<String, String> cookSymbols(String slice) {
  final names = <String, String>{};
  void add(String n) => names.putIfAbsent(hex64(crc64OfName(n)), () => n);
  final m =
      jsonDecode(overlayGameFile(slice, 'manifest.json')!.readAsString())
          as Map;
  for (final a in sliceAssets(slice)) {
    add('${a['source']}');
  }
  for (final u in (m['unresolved'] as List? ?? const []).cast<Map>()) {
    add('${u['ref']}');
  }
  // The scripts' string literals, from their bytecode's constants. In path
  // order, so the first spelling of a name (Telltale's names ignore case) is
  // the same on every computer, whatever order its file system lists in:
  // Linux and macOS named 19 of the treasure room's symbols apart.
  final scripts = [
    for (final f in _sorted(sliceFiles(slice, 'scripts')))
      if (f.baseName.endsWith('.luac')) f,
  ];
  for (final f in scripts) {
    final LuaChunk chunk;
    try {
      chunk = LuaChunk.parse(f.bytes(), source: f.diskPath);
    } on TelltaleFormatError {
      // A script that is not a binary chunk gives its names through the
      // scan of its text below.
      continue;
    }
    for (final s in chunk.main.literals) {
      if (s.isNotEmpty && s.length <= 120 && !s.contains('\n')) add(s);
    }
  }
  final printable = RegExp(r'[\x20-\x7e]{3,120}');
  for (final f in scripts) {
    for (final q in printable.allMatches(latin1.decode(f.bytes()))) {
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
        sliceFiles(
            slice,
            d,
            recursive: true,
          ).map((f) => (_rel(f.diskPath, d), f)).toList()
          ..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, f) in files) {
      final t = f.readAsString();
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

/// The files of [listing] by path.
List<GameFile> _sorted(Iterable<GameFile> listing) =>
    listing.toList()..sort((a, b) => a.diskPath.compareTo(b.diskPath));
