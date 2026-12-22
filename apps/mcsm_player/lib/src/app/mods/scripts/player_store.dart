// The values that a mod's player script keeps between two starts of Lectern.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// The values of `Player.Set` of one mod in the file [path], a JSON object.
/// The file is read at the first use. It is written [delay] after a change
/// and at [flush].
final class PlayerStore {
  PlayerStore(this.path, {this.log});

  final String path;
  final void Function(String line)? log;

  /// The characters that the values of a mod may have with their keys.
  static const maxSize = 1 << 20;

  static const delay = Duration(seconds: 1);

  /// The JSON text of each value by its key, itself a JSON text.
  late final Map<String, String> _values = _read();
  late int _size = _values.entries.fold(0, (n, e) => n + _sizeOf(e));
  Timer? _timer;

  static int _sizeOf(MapEntry<String, String> e) =>
      e.key.length + e.value.length + 2;

  Map<String, String> _read() {
    try {
      final f = File(path);
      if (!f.existsSync()) return {};
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(f.readAsStringSync()) as Map).entries)
          jsonEncode(key): jsonEncode(value),
      };
    } on Object catch (e) {
      log?.call('$path does not read, its values start anew: $e');
      return {};
    }
  }

  /// The value of [key] as JSON gives it, or null.
  Object? get(String key) => switch (_values[jsonEncode(key)]) {
    final text? => jsonDecode(text),
    null => null,
  };

  /// Sets [key] to the JSON value [value]. Null removes the key. Returns
  /// false and changes nothing when the values would be over [maxSize].
  bool set(String key, Object? value) {
    final k = jsonEncode(key), old = _values[k];
    final text = value == null ? null : jsonEncode(value);
    if (text == old) return true;
    final size =
        _size -
        (old == null ? 0 : _sizeOf(MapEntry(k, old))) +
        (text == null ? 0 : _sizeOf(MapEntry(k, text)));
    if (text != null && size > maxSize) return false;
    text == null ? _values.remove(k) : _values[k] = text;
    _size = size;
    _timer ??= Timer(delay, flush);
    return true;
  }

  /// Writes the values when they changed since the last write.
  void flush() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    final text = [
      for (final MapEntry(:key, :value) in _values.entries) '$key: $value',
    ].join(',\n');
    try {
      final tmp = File('$path.tmp')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{\n$text\n}\n');
      replaceFile(tmp.path, path);
    } on FileSystemException catch (e) {
      log?.call('$path was not written: $e');
    }
  }
}
