import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds stock Lua 5.2.3 (third_party/lua-5.2.3, with the exe-configured
/// src/luaconf.h) and the compiler entry point src/mcsm_luac.c.
void main(List<String> args) async {
  await build(args, (input, output) async {
    final lua = input.packageRoot.resolve('third_party/lua-5.2.3/src/');
    final sources = Directory.fromUri(lua)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.c'))
        .map((f) => 'third_party/lua-5.2.3/src/${f.uri.pathSegments.last}')
        .toList()
      ..sort();
    await CBuilder.library(
      name: 'mcsm_luac',
      assetName: 'src/native.dart',
      sources: [...sources, 'src/mcsm_luac.c'],
      includes: ['src', 'third_party/lua-5.2.3/src'],
      defines: {'LUA_USE_POSIX': null},
      flags: ['-w'],
    ).run(input: input, output: output);
  });
}
