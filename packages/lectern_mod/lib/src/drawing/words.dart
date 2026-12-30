import 'dart:convert';
import 'dart:typed_data';

import 'package:prismarine_programs/program.dart' show ProgramArea;

/// Writes numbers and texts into an area, each number on 64 bits. A text gets
/// a number at its first use, and its letters go over once.
final class WordWriter {
  /// [text] is the order before the letters of a new text.
  WordWriter(this._text);
  final double _text;
  late ProgramArea _area;
  int _at = 0;
  final _numbers = <String, int>{};

  /// The most texts that both sides keep. A mod can make a new one in each
  /// frame.
  static const _most = 2000;

  /// Whether there are so many texts that both sides have to forget them.
  bool get isFull => _numbers.length >= _most;

  void forget() => _numbers.clear();

  void begin(ProgramArea area) {
    _area = area;
    _at = 0;
  }

  void end() => _area.used = _at << 3;

  /// Makes room for [words] more numbers.
  void room(int words) {
    final bytes = (_at + words) << 3;
    if (bytes > _area.capacity) _area.reserve(bytes * 2);
  }

  /// Writes [value] where [room] has made place.
  void add(double value) => _area.floats[_at++] = value;

  /// Returns the number of [text], after its letters where it is new.
  double numberOf(String text) => (_numbers[text] ?? _define(text)).toDouble();

  // alloc-cold: the first use of a text
  int _define(String text) {
    final bytes = utf8.encode(text), words = (bytes.length + 7) >> 3;
    room(3 + words);
    final n = _numbers.length;
    add(_text);
    add(n.toDouble());
    add(bytes.length.toDouble());
    _area.bytes.setAll(_at << 3, bytes);
    _at += words;
    return _numbers[text] = n;
  }
}

// alloc-cold: the first use of a text
/// The text of [length] bytes that begins at the word [at] of [words].
String textAt(Float64List words, int at, int length) => utf8.decode(
  Uint8List.sublistView(words, at, at + ((length + 7) >> 3)).sublist(0, length),
);
