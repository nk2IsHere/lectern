// A Lua state written to a snapshot and read into a fresh state built the
// same way runs on exactly as the original: table order (hashed by object
// ids), closures and shared upvalues, suspended coroutines mid-loop, the
// closure cache.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

const _script = r'''
local log = {}
function out(s) log[#log + 1] = tostring(s) end
local keys = {}
local t = {}
for i = 1, 40 do
  local k = (i % 3 == 0) and {} or (i % 3 == 1 and ('k' .. i) or i * 0.5)
  keys[#keys + 1] = k
  t[k] = i
end
local f1 = function() end
t[f1] = 'fn'
local counter = 0
local function inc() counter = counter + 1; return counter end
local function get() return counter end
function makeCo()
  return coroutine.create(function(a)
    local acc = a
    for k, v in pairs(t) do
      if type(v) == 'number' then acc = acc + v end
      local got = coroutine.yield(acc, inc())
      acc = acc + (got or 0)
    end
    return 'done', acc, get()
  end)
end
co1 = makeCo()
co2 = makeCo()
function step(co, x)
  local ok, a, b = coroutine.resume(co, x)
  out(table.concat({tostring(ok), tostring(a), tostring(b)}, ','))
end
for i = 1, 7 do step(co1, i) end
for i = 1, 3 do step(co2, i * 2) end
function order()
  local s = {}
  for k, v in pairs(t) do s[#s + 1] = tostring(v) end
  return table.concat(s, ' ')
end
out(order())
function rest()
  for i = 1, 50 do step(co1, 1); step(co2, 2) end
  t.newkey = {}
  t[{}] = 99
  out(order())
  out(math.random(1, 1000))
  return table.concat(log, '\n')
end
''';

(LuaVm, List<LuaObject>) _vm() => luaWithBoot(
  () => LuaVm(
    config: LuaProfile.gameApp,
    compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
    rng: LuaRng(),
  ),
);

void main() {
  test('a snapshot of a Lua state runs on as the original', () {
    final reg = SnapRegistry();
    registerLuaSnap(reg);
    final (a, bootA) = _vm();
    a.call(a.load(Uint8List.fromList(utf8.encode(_script)), '=test'), const []);
    a.rng.seed(1234);

    final w = SnapWriter(reg)
      ..env[LuaSnapEnv] = LuaSnapEnv.writer(LuaSnapState(a, bootA));
    w.known(a);
    w.known(a.rng);
    w.fillKnown(a);
    w.fillKnown(a.rng);
    w.finish();
    final counters = luaSnapCounters();
    final bytes = w.takeBytes();

    // The straight run first (it moves the counters on).
    final want = a.call(a.globals.get('rest'), const []).first;

    final (b, bootB) = _vm();
    final r = SnapReader(reg, bytes)
      ..env[LuaSnapEnv] = LuaSnapEnv.reader(LuaSnapState(b, bootB));
    r.known(b);
    r.known(b.rng);
    r.fillKnown(b);
    r.fillKnown(b.rng);
    r.finish();
    expect(r.atEnd, isTrue);
    luaRestoreCounters(counters);
    final got = b.call(b.globals.get('rest'), const []).first;
    expect(got, want);
    expect((got as String).split('\n').length, greaterThan(100));
  });
  test('an object of a closed Lua state in the graph fails the write', () {
    final reg = SnapRegistry();
    registerLuaSnap(reg);
    final (a, bootA) = _vm();
    final (old, bootOld) = _vm();
    old.call(
      old.load(
        Uint8List.fromList(utf8.encode('function f() return print end')),
        '=old',
      ),
      const [],
    );
    // A cache of the current state still holding the closed one's function.
    a.globals.set('held', old.globals.get('f'));
    final w = SnapWriter(reg)
      ..env[LuaSnapEnv] = LuaSnapEnv.writer(
        LuaSnapState(a, bootA),
        closed: [LuaSnapState(old, bootOld)],
      );
    w.known(a);
    expect(() {
      w.fillKnown(a);
      w.finish();
    }, throwsA(isA<SnapError>()));
  });
}
