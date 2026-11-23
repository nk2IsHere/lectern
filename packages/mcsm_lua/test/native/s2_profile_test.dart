import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 's2/probe_runner.dart';

/// The S2 Lua profile against Minecraft2.exe: every section of
/// test/native/s2/probe.lua run with LuaProfile.minecraft2 has the fingerprint of
/// the exe's own output for the same probe (the S2 Wine oracle, through
/// the harness's `lua` command; docs/formats/s2/lua.md). On a mismatch,
/// `dart run tool/s2_probe.dart <dir> --oracle=<the exe's output>` lists
/// the differing lines.
void main() {
  const exe = {
    'tostr': 'f5d53c6e9b9803bc',
    'fmt': '6321610b97af83e3',
    'tonum': 'acced71fde3f8238',
    'arith': '98dc70ab998fd764',
    'math': 'c19f2f10131ed1c9',
    'int': '4efbb81be5bb64f7',
    'rand': 'b8cac85b167d3f55',
    'misc': 'a67784393d2457be',
    'sweep:sin': 'e4a43f843d306e78',
    'sweep:cos': 'd7b8e85f8dfafa48',
    'sweep:tan': '5743ee357d8171e4',
    'sweep:asin': '10cf1a5408d51282',
    'sweep:acos': '0a84fb0c551b3d93',
    'sweep:atan': '05e00e145eb547fa',
    'sweep:sinh': '25870b26297994af',
    'sweep:cosh': 'b3fcdc391a5b3175',
    'sweep:tanh': '991a640dba96bd7f',
    'sweep:exp': '85547c1c4c04f0d0',
    'sweep:log': 'd3cc6b58f634d51f',
    'sweep:sqrt': '23af065652ceb7e1',
    'sweep:log10': '0b2d4201b43183b5',
    'sweep:log2': 'f08e125e5ea6fd78',
    'sweep:deg': '1f40e2108d473fb0',
    'sweep:rad': 'f659f961f4f1c886',
    'sweep:pow': '488449e7f1d197e4',
    'sweep:atan2': '91c3820cd9dc22b5',
    'sweep:powop': '1e7666903c55dd88',
    'sweep:fmod': 'fce8cec7b7f5843c',
    'sweep:mod': 'c1f451d2e0df0dea',
    'sweep:sinbig': '27d0871da9b4f138',
    'sweep:cosbig': '98e54a36ae671238',
    'sweep:tanbig': '0729ef53b7a1b16d',
    'sweep:asin1': '79b7ba85067f55eb',
    'sweep:acos1': '96e3f5ea0d1ece0d',
    'sweep:pownear': 'f143ac60e9a558dd',
    'sweep:powneg': '2b9416a056ac9582',
    'sweep:expwide': '4da83b0823eced74',
    'sweep:logsub': '7780a6561378d818',
  };

  test('every probe section matches the exe', () {
    final ours = runProbe(
      LuaProfile.minecraft2,
      probeSections,
      'test/native/s2/probe.lua',
    );
    final differ = [
      for (final s in probeSections)
        if (fnv64(ours[s]!.trimRight()) != exe[s]) s,
    ];
    expect(differ, isEmpty);
  });

  test('a few lines of it, readable', () {
    final ours = runProbe(LuaProfile.minecraft2, [
      'tostr',
      'misc',
    ], 'test/native/s2/probe.lua');
    final tostr = ours['tostr']!.split('\n');
    expect(
      tostr,
      containsAll([
        '17 9.9999997473788e-06',
        '38 0.37673950195313',
        '47 inf',
        '49 -nan(ind)',
        '50 nan',
      ]),
    );
    expect(
      ours['misc']!.split('\n'),
      contains(
        "req err 'Couldn't open Data Stream for file: NoSuchModuleS2Probe.lua'",
      ),
    );
  });

  test('S1 keeps its own text', () {
    final ours = runProbe(LuaProfile.gameApp, [
      'tostr',
    ], 'test/native/s2/probe.lua');
    expect(
      ours['tostr']!.split('\n'),
      containsAll(['17 9.9999997473788e-006', '47 1.#INF', '49 -1.#IND']),
    );
  });
}
