import 'dart:convert';
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_lua_native/mcsm_lua_native.dart';
import 'package:test/test.dart';

/// Text-loading programs print what the oracle printed.
void main() {
  final programs = File('test/corpus/programs.txt')
      .readAsLinesSync()
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'));
  for (final n in programs) {
    test(n, () {
      final host = MemoryLuaHost();
      final vm = LuaVm(
        config: LuaProfile.stock,
        host: host,
        compiler: const NativeLuaCompiler(),
      );
      vm.call(
        vm.load(
          File('test/corpus/golden/$n.luac').readAsBytesSync(),
          '@golden/$n.luac',
        ),
        const [],
      );
      expect(
        host.out.toString(),
        latin1.decode(File('test/corpus/golden/$n.out').readAsBytesSync()),
      );
    });
  }
}
