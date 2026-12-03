import 'dart:convert';
import 'dart:typed_data';

int iABC(int op, int a, int b, int c) => op | (a << 6) | (c << 14) | (b << 23);
int iABx(int op, int a, int bx) => op | (a << 6) | (bx << 14);

/// Minimal Lua 5.2 binary chunk: one main function, vararg, one upvalue (_ENV).
/// [protoConstants] adds one nested function per entry (a bare `RETURN 0 1`)
/// holding those constants. With [lineInfo], each instruction of the main
/// function has line 1, and the chunk is not a stripped one.
Uint8List buildLua52Chunk({
  required List<int> code,
  required List<Object?> constants,
  int numberSize = 4,
  int maxStack = 8,
  List<List<Object?>> protoConstants = const [],
  bool lineInfo = false,
}) {
  final b = BytesBuilder();
  void u8(int v) => b.addByte(v);
  void i32(int v) =>
      b.add(Uint8List(4)..buffer.asByteData().setInt32(0, v, Endian.little));
  void str(String? s) {
    if (s == null) return i32(0);
    final bytes = utf8.encode(s);
    i32(bytes.length + 1);
    b
      ..add(bytes)
      ..addByte(0);
  }

  b.add([
    0x1B, 0x4C, 0x75, 0x61, 0x52, 0x00, 0x01, 0x04, 0x04, 0x04, //
    numberSize, 0x00, 0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A,
  ]);
  void function(
    List<int> code,
    List<Object?> constants,
    List<List<Object?>> protos, {
    required bool main,
  }) {
    i32(0);
    i32(0);
    u8(0);
    u8(main ? 1 : 0);
    u8(maxStack);
    i32(code.length);
    for (final c in code) {
      b.add(Uint8List(4)..buffer.asByteData().setUint32(0, c, Endian.little));
    }
    i32(constants.length);
    for (final k in constants) {
      switch (k) {
        case null:
          u8(0);
        case final bool v:
          u8(1);
          u8(v ? 1 : 0);
        case final num v:
          u8(3);
          final bd = ByteData(numberSize);
          numberSize == 4
              ? bd.setFloat32(0, v.toDouble(), Endian.little)
              : bd.setFloat64(0, v.toDouble(), Endian.little);
          b.add(bd.buffer.asUint8List());
        case final String v:
          u8(4);
          str(v);
        default:
          throw ArgumentError('constant $k');
      }
    }
    i32(protos.length);
    for (final p in protos) {
      function([iABC(31, 0, 1, 0)], p, const [], main: false);
    }
    if (main) {
      i32(1); // upvalues
      u8(1);
      u8(0);
      str('=test');
    } else {
      i32(0); // upvalues
      i32(0); // source
    }
    if (main && lineInfo) {
      i32(code.length);
      for (var i = 0; i < code.length; i++) {
        i32(1);
      }
    } else {
      i32(0); // lineinfo
    }
    i32(0); // locals
    if (main) {
      i32(1); // upvalue names
      str('_ENV');
    } else {
      i32(0);
    }
  }

  function(code, constants, protoConstants, main: true);
  return b.toBytes();
}
