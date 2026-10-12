import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// Container values pushed into a VM as globals `arr` (`DCArray<String>`),
/// `list` (`List<String>`), `set` (`Set<String>`) and `map`
/// (`Map<String,int,less<String>>`); `PUSH(name)` pushes a fresh table.
class _Fx {
  _Fx() {
    o = LuaObjects(h.vm);
    h.vm.globals.set(
      'PUSH',
      LuaNative((L) {
        final which = L.arg(1) as String;
        L.push(o.pushTyped(types[which]!, values[which]));
        return 1;
      }, 'PUSH'),
    );
    for (final k in types.keys) {
      h.vm.globals.set(k, o.pushTyped(types[k]!, values[k]));
    }
  }

  final h = Harness();
  late final LuaObjects o;
  final types = {
    'arr': 'DCArray<String>',
    'list': 'List<String>',
    'set': 'Set<String>',
    'map': 'Map<String,int,less<String>>',
  };
  // As jsonDecode builds them (untyped lists).
  final values = <String, Object?>{
    'arr': <Object?>['a', 'b', 'c'],
    'list': <Object?>['x', 'y'],
    'set': <Object?>['b', 'd'],
    'map': <String, Object?>{
      r'$map': <Object?>[
        <Object?>['one', 1],
        <Object?>['size', 7],
        <Object?>['two', 2],
      ],
    },
  };
}

void main() {
  late _Fx f;
  setUp(() => f = _Fx());

  test(
    'a new table per read; no length, pairs, equality; tostring "T3 Object"',
    () {
      f.h.run('''
      local a, b = PUSH("arr"), PUSH("arr")
      local n = 0; for k in pairs(a) do n = n + 1 end
      rec(rawequal(a, b), a == b, #a, n, tostring(a))
    ''');
      expect(f.h.out, ['false false 0 1 "T3 Object"']);
    },
  );

  test(
    'indexing: 0-based positions, strings that are numbers, everything else is 0',
    () {
      f.h.run('''
      rec(arr[0], arr[2], arr[3], arr[-1], arr["2"], arr.foo, arr[true], arr[1.9])
      rec(list[-5], set[1])
    ''');
      expect(f.h.out, ['a c nil nil c a a b', 'x d']);
    },
  );

  test(
    'a Map looks up string keys exactly; numbers are positions; methods win',
    () {
      f.h.run('''
      rec(map.one, map.ONE, map.nope, map[0], map[2], map[""], type(map.size))
    ''');
      expect(f.h.out, ['1 nil nil 1 2 1 function']);
    },
  );

  test('assignment does nothing, silently', () {
    f.h.run('arr[0] = "z"; map.one = 5; rec(arr[0], map.one, rawget(arr, 0))');
    expect(f.h.out, ['a 1 nil']);
  });

  test('size() counts; a wrong self gives nothing', () {
    f.h.run(
      'rec(arr:size(), map:size(), arr.size(map), select("#", arr.size()))',
    );
    expect(f.h.out, ['3 3 3 0']);
  });

  test('insert on arrays and lists appends and returns the new element', () {
    f.h.run('''
      rec(arr:insert("d"), arr:size(), arr[3])
      rec(arr:insert(), arr[4] == "")
      rec(arr:insert({}), arr:size())
      rec(list:insert("z", "ignored"), list:size())
    ''');
    expect(f.h.out, ['d 4 d', ' true', 'nil 5', 'z 3']);
  });

  test('insert on a Set keeps it sorted and drops duplicates', () {
    f.h.run('''
      rec(set:insert("d"), set:size())
      rec(set:insert("a"), set[0], set:size())
      rec(set:insert("e"))
    ''');
    // The return is the element at the old size's position.
    expect(f.h.out, ['nil 2', 'd a 3', 'e']);
  });

  test(
    'insert on a Map takes (key, value): sorted, overwrite, default; a bad key raises',
    () {
      f.h.run('''
      rec(map:insert("zz", 5), map.zz)
      rec(map:insert("one", 9), map.one)
      rec(map:insert("aa"), map.aa, map[0])
      rec(pcall(function() return map:insert(nil) end))
    ''');
      expect(f.h.out[0], '5 5');
      expect(f.h.out[1], 'nil 9');
      expect(f.h.out[2], '5 0 0');
      expect(f.h.out[3], startsWith('false'));
    },
  );

  test('inserts write through to the value in place', () {
    f.h.run('arr:insert("q")');
    expect(f.values['arr'], ['a', 'b', 'c', 'q']);
  });

  test('iterator: elements, or key and value for a Map, in order', () {
    f.h.run('''
      local t = {}
      for e in arr:iterator() do t[#t + 1] = e end
      for k, v in map:iterator() do t[#t + 1] = k .. "=" .. v end
      for e, extra in set:iterator() do t[#t + 1] = tostring(extra) end
      rec(table.concat(t, " "))
    ''');
    expect(f.h.out, ['a b c one=1 size=7 two=2 nil nil']);
  });

  test(
    'iterator over a live array sees appends; a List past its end does not',
    () {
      f.h.run('''
      local t = {}
      for e in arr:iterator() do
        t[#t + 1] = e
        if e == "c" then arr:insert("d") end
      end
      for e in list:iterator() do
        t[#t + 1] = e
        if e == "y" then list:insert("z") end
      end
      rec(table.concat(t, " "), list:size())
    ''');
      expect(f.h.out, ['a b c d x y 3']);
    },
  );

  test('iterator on a non-container gives nothing to call', () {
    f.h.run('rec(pcall(function() for e in arr.iterator(5) do end end))');
    expect(f.h.out.single, startsWith('false'));
  });
}
