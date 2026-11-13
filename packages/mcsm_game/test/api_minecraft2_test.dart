import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// The S2-only engine functions (formats/s2/bindings.md), on the synthetic
/// slice cut as S2's; S1 sessions keep them unbound.
void main() {
  late SessionFixture f;
  tearDown(() => f.close());

  test('AgentFindInScene and AgentExistsInScene look in one scene', () {
    f = SessionFixture(season: 's2');
    f.run('SceneAdd("b")');
    f.tick();
    f.run('''
      local h = AgentFindInScene("Hero", "a.scene")
      rec(AgentGetName(h), AgentFindInScene("Hero", "b.scene"))
      rec(AgentGetName(AgentFindInScene("Widget", "b")), AgentFindInScene("Nope", "a"))
      rec(AgentExistsInScene("Hero", "a"), AgentExistsInScene("Hero", "b"))
      rec(AgentExistsInScene("Widget", SceneFind("b")), AgentExistsInScene("Hero", nil))
    ''');
    expect(f.out, ['Hero nil', 'Widget nil', 'true false', 'true false']);
  });

  test('scene props, vectors and the exe\'s constants', () {
    f = SessionFixture(season: 's2');
    f.run('''
      local p = SceneGetAgentSceneProps("a.scene", "Hero")
      rec(p ~= nil, SceneGetAgentSceneProps("a.scene", "Nope"))
      local v = VectorNegate(Vector(1, -2, 0))
      rec(v.x, v.y, v.z, 1 / v.z)
      rec(IsEngineWin10(), InputHasMouse(), IsEpisodePurchased(), ResourceGetURL("x"))
      rec(PlatformGetGPUMemory(), FlushPerformanceMonitor(), GameMode(3, "x"))
      rec(select("#", PlatformRatingSetStrings("a")))
    ''');
    expect(f.out, [
      'true nil',
      '-1 2 -0 -inf',
      'false true false nil',
      '8192 nil 3 x',
      '0',
    ]);
  });

  // test/support/s2_vector_delta.lua run in Minecraft2.exe (the S2 Wine
  // oracle) printed 308 lines with this FNV-1a fingerprint; the first ones
  // are kept readable.
  test('VectorGetYawDelta and VectorGetRollDelta match the exe', () {
    f = SessionFixture(season: 's2');
    final src = File('test/support/s2_vector_delta.lua').readAsStringSync();
    f.run('rec((function() $src end)())');
    final text = f.out.single;
    expect(text.split('\n').take(5), [
      'f1 -13176795p1 +0',
      'f2 13176795p1 +0',
      'f3 13176795p2 13176795p2',
      'f4 13176795p2 13176375p2',
      'f5 +0 +0',
    ]);
    expect(_fnv64(text), '649023128e6bb426');
  });

  test('GameApp.exe sessions leave them unbound', () {
    f = SessionFixture();
    f.run('rec(AgentFindInScene == nil, IsEngineWin10 == nil)');
    expect(f.out, ['true true']);
  });
}

String _fnv64(String text) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(text)) {
    h ^= b;
    h *= 0x100000001b3;
  }
  String half(int v) => v.toRadixString(16).padLeft(8, '0');
  return half((h >>> 32) & 0xFFFFFFFF) + half(h & 0xFFFFFFFF);
}
