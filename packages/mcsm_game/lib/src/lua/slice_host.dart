// The Lua host over a slice: script resources from `scripts/` as the slice
// sees it (an edited `<name>.lua` wins over the shipped `<name>.luac`),
// output to the log.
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

  /// Lower-cased file name → file (resource names are case-insensitive).
  Map<String, File> get _index => _files ??= {
    for (final f in sliceListing(_slice, 'scripts').whereType<File>())
      f.uri.pathSegments.last.toLowerCase(): f,
  };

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
