// Runs the S2 Lua profile probe (probe.lua) in mcsm_lua: shared by the
// test and tool/s2_probe.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';

const probeSections = [
  'tostr', 'fmt', 'tonum', 'arith', 'math', 'int', 'rand', 'misc', //
  'sweep:sin', 'sweep:cos', 'sweep:tan', 'sweep:asin', 'sweep:acos',
  'sweep:atan', 'sweep:sinh', 'sweep:cosh', 'sweep:tanh', 'sweep:exp',
  'sweep:log', 'sweep:sqrt', 'sweep:log10', 'sweep:log2', 'sweep:deg',
  'sweep:rad', 'sweep:pow', 'sweep:atan2', 'sweep:powop', 'sweep:fmod',
  'sweep:mod', 'sweep:sinbig', 'sweep:cosbig', 'sweep:tanbig', 'sweep:asin1',
  'sweep:acos1', 'sweep:pownear', 'sweep:powneg', 'sweep:expwide',
  'sweep:logsub',
];

/// The probe's [sections] as text (one line per case), run in a fresh VM
/// with [profile]; [probe] is probe.lua's path.
Map<String, String> runProbe(
  LuaProfile profile,
  List<String> sections,
  String probe,
) {
  final src = File(probe).readAsStringSync();
  final vm = LuaVm(
    config: profile,
    compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
  );
  final p =
      vm
              .call(
                vm.load(Uint8List.fromList(src.codeUnits), '=probe'),
                const [],
              )
              .single
          as LuaTable;
  return {
    for (final s in sections)
      s: s.startsWith('sweep:')
          ? vm.call(p.get('sweep'), [s.substring(6)]).single as String
          : vm.call(p.get(s), const []).single as String,
  };
}

/// FNV-1a (64-bit) of [text]'s UTF-8 bytes, as 16 hex digits: the
/// fingerprint the test keeps of each section of the exe's output.
String fnv64(String text) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(text)) {
    h ^= b;
    h *= 0x100000001b3;
  }
  String half(int v) => v.toRadixString(16).padLeft(8, '0');
  return half((h >>> 32) & 0xFFFFFFFF) + half(h & 0xFFFFFFFF);
}
