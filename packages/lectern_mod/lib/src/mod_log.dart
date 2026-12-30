/// The way of a mod's texts into Lectern's log. A mod that throws in a loop
/// makes thousands of texts in a moment, each with its stack, so of a second
/// only the first [_most] are written and the rest are counted.
final class ModLog {
  /// The log of the mod [id], which writes to [_write].
  ModLog(this.id, this._write, {int Function()? milliseconds}) {
    final clock = Stopwatch()..start();
    _now = milliseconds ?? () => clock.elapsedMilliseconds;
  }

  static const _most = 20;

  final String id;
  final void Function(String line) _write;
  late final int Function() _now;

  int _second = -1, _written = 0, _left = 0;

  // alloc-cold: a text of a mod
  /// Writes [text], or counts it.
  void add(String text) {
    final second = _now() ~/ 1000;
    if (second != _second) {
      _second = second;
      _written = 0;
      if (_left > 0) _write('mod $id: $_left more texts were left out.');
      _left = 0;
    }
    if (_written == _most) {
      if (_left++ == 0) _write('mod $id: too many texts, the rest is counted.');
      return;
    }
    _written++;
    _write('mod $id: $text');
  }
}
