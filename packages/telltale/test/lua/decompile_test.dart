import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:prismarine_lua/prismarine_lua.dart' as pl;
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:telltale/src/lua/decompile/java_text.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// Compiles [source] as the games' chunks are, with Lua 5.2.3, float32
/// numbers and a 4-byte size_t.
Uint8List compileLua(String source, String name) => pl.dumpLua(
  const NativeLuaCompiler(
    mode: pl.LuaNumberMode.float32,
  ).compile(source, '@$name'),
  sizeT: 4,
  float32: true,
);

void main() {
  // Each fixture's .unluac.txt is unluac 1.2.2's text of its .lua compiled
  // as above (java -jar unluac.jar at 1b2bfed).
  const dir = 'test/fixtures/decompile';
  for (final name in ['basics', 'control', 'functions', 'logic', 'tables']) {
    test('$name.lua decompiles to unluac\'s text', () {
      final source = File('$dir/$name.lua').readAsStringSync();
      final chunk = compileLua(source, '$name.lua');
      expect(
        latin1.encode(decompileLua(chunk)),
        File('$dir/$name.unluac.txt').readAsBytesSync(),
      );
    });
  }

  test('a chunk with one statement and no locals', () {
    expect(decompileLua(compileLua('print("hi")', 'x')), 'print("hi")\n');
  });

  test('string bytes above 127 print as decimal escapes', () {
    final chunk = compileLua('s = "caf\\195\\169"', 'x');
    expect(decompileLua(chunk), 's = "caf\\195\\169"\n');
  });

  test('a function without debug info is refused', () {
    // RETURN 0 1, with no line info and no locals.
    final chunk = buildLua52Chunk(code: [31 | 1 << 23], constants: []);
    expect(() => decompileLua(chunk), throwsUnsupportedError);
  });

  group('Java number text', () {
    test('floats as Float.toString prints them', () {
      for (final (v, text) in [
        (0.1, '0.1'),
        (1e-5, '1.0E-5'),
        (1e10, '1.0E10'),
        (9.99e-4, '9.99E-4'),
        (123456.7, '123456.7'),
        (1e7, '1.0E7'),
        (3.4028234663852886e38, '3.4028235E38'),
        (1.401298464324817e-45, '1.4E-45'),
      ]) {
        final f = (Float32List(1)..[0] = v)[0];
        expect(javaFloatToString(f), text, reason: '$v');
      }
    });

    test('an integral float prints as an int, saturated to int range', () {
      expect(luaFloatText(42), '42');
      expect(luaFloatText(-0.0), '0');
      expect(luaFloatText(2147483648), '2147483647');
      expect(luaFloatText(1e10), '1.0E10');
      expect(luaFloatText(2.5), '2.5');
    });

    test('Math.round rounds ties up', () {
      expect(javaRoundInt(2.5), 3);
      expect(javaRoundInt(-2.5), -2);
      expect(javaRoundLong(double.nan), 0);
    });
  });
}
