import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The float32 build of the native compiler gives the luac bytes of the trace
/// harness and of the profile fixtures.
void main() {
  const compiler = NativeLuaCompiler(mode: LuaNumberMode.float32);
  String src(String path) => String.fromCharCodes(File(path).readAsBytesSync());

  test('the trace harness compiles to its luac bytes', () {
    expect(
      dumpChunk(
        compiler.compile(
          src('test/support/trace_harness.lua'),
          '@test/support/trace_harness.lua',
        ),
      ),
      File('test/support/trace_harness.luac').readAsBytesSync(),
    );
  });

  test('the profile fixtures compile to their luac bytes', () {
    for (final f in Directory('test/fixtures').listSync().whereType<File>()) {
      if (!f.path.endsWith('.lua')) continue;
      expect(
        dumpChunk(compiler.compile(src(f.path), '@${f.uri.pathSegments.last}')),
        File('${f.path}c').readAsBytesSync(),
        reason: f.path,
      );
    }
  });
}
