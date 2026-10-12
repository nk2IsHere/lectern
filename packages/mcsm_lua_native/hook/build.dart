import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The Lua core and auxlib: all the compiler needs (no standard libraries,
/// no lua.c/luac.c).
const _core = [
  'lapi', 'lcode', 'lctype', 'ldebug', 'ldo', 'ldump', 'lfunc', 'lgc', 'llex',
  'lmem', 'lobject', 'lopcodes', 'lparser', 'lstate', 'lstring', 'ltable',
  'ltm', 'lundump', 'lvm', 'lzio', 'lauxlib', //
];

/// Builds stock Lua 5.2.3 (third_party/lua-5.2.3, with the exe-configured
/// src/luaconf.h) and the compiler entry point src/mcsm_luac.c.
void main(List<String> args) async {
  await build(args, (input, output) async {
    final windows = input.config.code.targetOS == OS.windows;
    await CBuilder.library(
      name: 'mcsm_luac',
      assetName: 'src/native.dart',
      sources: [
        for (final f in _core) 'third_party/lua-5.2.3/src/$f.c',
        'src/mcsm_luac.c',
      ],
      includes: ['src', 'third_party/lua-5.2.3/src'],
      flags: [if (!windows) '-fvisibility=hidden'],
    ).run(input: input, output: output);
  });
}
