// The Lua host over a slice: script resources from `scripts/` as the slice
// sees it (an edited `<name>.lua` wins over the shipped `<name>.luac`),
// output to the log. A mod's script of a shipped script's name does not
// replace it: it is that script's mod file, which runs after it
// ([modFileOf]).
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

class SliceLuaHost implements LuaHost {
  /// [time] (`os.time`, `os.date`'s default) and [clock] (`os.clock`)
  /// default to the wall clock; a session passes its own.
  SliceLuaHost(
    String slicePath, {
    void Function(String)? log,
    int Function()? time,
    double Function()? clock,
  }) : _slice = slicePath,
       _log = log ?? ((_) {}),
       _time = time,
       _clockFn = clock;

  final String _slice;
  final void Function(String) _log;
  final int Function()? _time;
  final double Function()? _clockFn;
  Map<String, File>? _files;
  final _clock = Stopwatch()..start();

  /// Lower-cased file name → file (resource names are case-insensitive):
  /// the shipped scripts, and a mod's scripts of other names.
  Map<String, File> get _index => _files ?? _split().$1;

  /// The mods' scripts of shipped scripts' names, by the lower-cased name
  /// without its extension.
  Map<String, File> get _modFiles => _mods ?? _split().$2;
  Map<String, File>? _mods;

  // alloc-cold: once per Lua host.
  (Map<String, File>, Map<String, File>) _split() {
    final shipped = {
      for (final f in sliceListing(
        _slice,
        'scripts',
        mods: false,
      ).whereType<File>())
        f.uri.pathSegments.last.toLowerCase(): f,
    };
    final stems = {for (final n in shipped.keys) _stem(n)};
    final mods = <String, File>{};
    for (final f in sliceListing(_slice, 'scripts').whereType<File>()) {
      final n = f.uri.pathSegments.last.toLowerCase();
      if (shipped.containsKey(n) && shipped[n]!.path == f.path) continue;
      stems.contains(_stem(n)) ? mods[_stem(n)] = f : shipped[n] = f;
    }
    _mods = mods;
    return (_files = shipped, mods);
  }

  static String _stem(String n) {
    final dot = n.lastIndexOf('.');
    return dot < 0 ? n : n.substring(0, dot);
  }

  /// The mod file of the script [name] (`scripts/<Module>.lua` of a mod on
  /// top): its path and bytes, or null.
  // alloc-cold: a script's load.
  (String, Uint8List)? modFileOf(String name) {
    final n = name.replaceAll('\\', '/').split('/').last.toLowerCase();
    final f = _modFiles[_stem(n)];
    return f == null ? null : (f.path, f.readAsBytesSync());
  }

  @override
  Uint8List? readResource(String name) {
    final n = name.replaceAll('\\', '/').split('/').last.toLowerCase();
    final f = _index[n] ?? (n.endsWith('.lua') ? _index['${n}c'] : null);
    return f?.readAsBytesSync();
  }

  @override
  void write(String s) => _log('print: $s');

  @override
  void log(String channel, String message) => _log('$channel: $message');

  @override
  double clock() => _clockFn?.call() ?? _clock.elapsedMicroseconds / 1e6;

  @override
  int time() => _time?.call() ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
}
