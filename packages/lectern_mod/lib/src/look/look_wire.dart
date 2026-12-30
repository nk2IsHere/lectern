import 'dart:convert';
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show TextureRef;
import 'package:prismarine_programs/program.dart' show ProgramArea;

/// Carries values over the border. One function lists the values of a class for
/// both ways: a [LookWire] that writes returns what it gets, and one that reads
/// ignores it.
abstract class LookWire {
  int integer(int? value);
  double number(double? value);
  bool flag(bool? value) => integer(value == true ? 1 : 0) != 0;
  String text(String? value);
  List<double> numbers(List<double>? value);

  TextureRef texture(TextureRef? value);

  /// A value that can be missing.
  T? maybe<T extends Object>(T? value, T Function(T? value) of) =>
      flag(value != null) ? of(value) : null;

  // alloc-cold: a change of the options
  List<T> all<T extends Object>(List<T>? values, T Function(T? value) of) => [
    for (var i = 0, n = integer(values?.length); i < n; i++) of(values?[i]),
  ];
}

/// Writes values into [area] from the word [at] on, each on 64 bits.
final class LookWriter extends LookWire {
  LookWriter(this.area, this.numberOf);
  final ProgramArea area;

  /// Gives the number of a texture.
  final int Function(TextureRef texture) numberOf;
  int at = 0;

  void _room(int words) {
    if ((at + words) << 3 > area.capacity) {
      area.reserve((at + words) << 4);
    }
  }

  @override
  int integer(int? value) {
    _room(1);
    return area.ints[at++] = value ?? 0;
  }

  @override
  double number(double? value) {
    _room(1);
    return area.floats[at++] = value ?? 0;
  }

  @override
  String text(String? value) {
    // alloc: a value of a change
    bytes(utf8.encode(value!));
    return value;
  }

  void bytes(List<int> value) {
    final words = (value.length + 7) >> 3;
    _room(words + 1);
    area.ints[at++] = value.length;
    area.bytes.setAll(at << 3, value);
    at += words;
  }

  @override
  List<double> numbers(List<double>? value) {
    integer(value!.length);
    _room(value.length);
    area.floats.setAll(at, value);
    at += value.length;
    return value;
  }

  @override
  TextureRef texture(TextureRef? value) {
    integer(numberOf(value!));
    return value;
  }
}

/// Reads what a [LookWriter] wrote.
final class LookReader extends LookWire {
  LookReader(this.area, this.textureOf);
  final ProgramArea area;

  /// Gives the texture with a number.
  final TextureRef Function(int number) textureOf;
  int at = 0;

  @override
  int integer(int? value) => area.ints[at++];
  @override
  double number(double? value) => area.floats[at++];

  // alloc-cold: a value of a change
  @override
  String text(String? value) => utf8.decode(bytes());

  // alloc-cold: as above
  /// A copy of the bytes.
  Uint8List bytes() {
    final length = area.ints[at++], from = at << 3;
    at += (length + 7) >> 3;
    return area.bytes.sublist(from, from + length);
  }

  // alloc-cold: as above
  @override
  List<double> numbers(List<double>? value) {
    final length = area.ints[at++], from = at;
    at += length;
    return area.floats.sublist(from, from + length);
  }

  @override
  TextureRef texture(TextureRef? value) => textureOf(area.ints[at++]);
}
