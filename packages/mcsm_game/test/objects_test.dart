import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

class _Agent {
  _Agent(this.name);
  final String name;
}

void main() {
  late Harness h;
  late LuaObjects objs;
  setUp(() {
    h = Harness();
    objs = LuaObjects(h.vm, langText: (id) => 'line $id');
    h.vm.globals.set(
      'Sym',
      LuaNative((L) {
        L.push(objs.symbols.push(objs.symbols.luaToSymbol(L.arg(1))));
        return 1;
      }, 'Sym'),
    );
    h.vm.globals.set(
      'Vec',
      LuaNative((L) {
        L.push(
          objs.vectors.push(
            L.optNumber(1, 0)!,
            L.optNumber(2, 0)!,
            L.optNumber(3, 0)!,
          ),
        );
        return 1;
      }, 'Vec'),
    );
  });

  group('object tables', () {
    test(
      'one table per object: identity, table keys, script fields; dead after kill',
      () {
        final a = _Agent('Jesse');
        final t1 = objs.cache.push(a, fields: {'mProps': 'props'});
        final t2 = objs.cache.push(a);
        expect(identical(t1, t2), isTrue);
        expect(objs.cache.objectOf(t1), same(a));
        expect(t1.metatable, isNull);
        h.vm.globals.set('A', t1);
        h.run(
          'local k = {}; k[A] = 1; A.note = "kept"; rec(k[A], A.note, A.mProps)',
        );
        expect(h.out, ['1 kept props']);
        objs.cache.kill(a);
        expect(t1.get('__ScriptObject'), isNull);
        expect(t1.get('mProps'), isNull);
        expect(objs.cache.objectOf(t1), isNull);
        expect(identical(objs.cache.push(a), t1), isFalse);
      },
    );
  });

  group('Symbol userdata', () {
    test(
      'compares with strings either way (case-insensitive), never with nil',
      () {
        h.run('''
        local s = Sym("Game Selectable")
        rec(s == "game selectable", "GAME SELECTABLE" == s, s == "other", s == nil, s == Sym("game Selectable"))
        rec(type(s), tostring(Sym("_*_**_TheEnd_**_*_")))
      ''');
        expect(h.out, [
          'true true false false true',
          'userdata symbol: "10992452178116052859"',
        ]);
      },
    );

    test('concat continues the CRC; a string on the left raises', () {
      expect(crcContinue(symbolOfLua('ab'), ''), symbolOfLua('ab'));
      h.run('rec(Sym("a") .. "b" == Sym("ab"))');
      expect(h.out, ['true']);
      h.run('local x = "a" .. Sym("b")');
      expect(h.log.last, contains('userdata expected'));
    });

    test(
      'luaToSymbol: strings and numbers hash, symbols pass, others are 0',
      () {
        final s = objs.symbols;
        expect(s.luaToSymbol('Choice Display Text'), 0xbf8120cd40f4b410);
        expect(s.luaToSymbol(5.0), symbolOfLua('5'));
        expect(s.luaToSymbol(s.push(42)), 42);
        expect(s.luaToSymbol(LuaTable()), 0);
        expect(s.luaToSymbol(null), 0);
      },
    );
  });

  group('Vector3 userdata', () {
    test('fields, arithmetic, dot product, epsilon equality, text', () {
      h.run('''
        local v = Vec(1, 2, 3)
        v.x = "a"; v.w = 9
        local d = Vec(1, 2, 3) * Vec(4, 5, 6)
        rec(v.x, v.y, v.w, d, tostring(Vec(1, 2, 3) * 2), tostring(-Vec(1, 0, 0)))
        rec(Vec(1, 2, 3) == Vec(1, 2, 3.00001), Vec(1, 2, 3) == Vec(1, 2, 3.1), Vec(1,1,1) == 1)
        rec(tostring(Vec(1, 1, 1) + Vec(1, 2, 3)), tostring(Vec(1, 1, 1) - Vec(1, 2, 3)), tostring(2 * Vec(1, 0, 0)))
      ''');
      expect(h.out, [
        '0 2 nil 32 2.000000,4.000000,6.000000 -1.000000,-0.000000,-0.000000',
        'true false false',
        '2.000000,3.000000,4.000000 0.000000,-1.000000,-2.000000 2.000000,0.000000,0.000000',
      ]);
    });
  });

  group('typed values', () {
    test('engine → Lua by type', () {
      final m = objs;
      expect(m.pushTyped('int32', 3), 3.0);
      expect(m.pushTyped('float', 0.1), f32(0.1));
      expect(m.pushTyped('bool', true), true);
      expect(m.pushTyped('String', 'Olivia’s'), 'Oliviaâ\u0080\u0099s');
      expect(
        m.pushTyped('LanguageResProxy', {
          r'$type': 'LanguageResProxy',
          'mID': 7,
        }),
        'line 7',
      );
      expect(
        m.pushTyped('ScriptEnum:DialogMode', {
          r'$type': 'ScriptEnum:DialogMode',
          'mCurValue': 'Ambient',
        }),
        'Ambient',
      );
      expect(
        m.pushTyped('BlendMode', {
          r'$type': 'BlendMode',
          'mVal': -1,
          'Baseclass_EnumBase': null,
        }),
        -1.0,
      );
      expect(
        m.symbols.luaToSymbol(
          m.pushTyped('Symbol', {r'$sym': '00000000000000ff'}),
        ),
        0xff,
      );
      final c = m.pushTyped('Color', [0.0, 0.75, 0.0, 1.0]) as LuaTable;
      expect(
        [c.get('r'), c.get('g'), c.get('b'), c.get('a')],
        [0.0, 0.75, 0.0, 1.0],
      );
      final v = m.pushTyped('Vector3', [0.5, 2.0, 0.25]);
      expect(m.vectors.of(v), [0.5, 2.0, 0.25]);
      final r =
          m.pushTyped('TRange<float>', {
                r'$type': 'TRange<float>',
                'min': 2.0,
                'max': 22.0,
              })
              as LuaTable;
      expect([r.get('min'), r.get('max')], [2.0, 22.0]);
      expect(
        m.pushTyped('Handle<Chore>', {r'$handle': '0000000000000000'}),
        isNull,
      );
    });

    test(
      'Lua → engine converts to the existing type; failures write nothing',
      () {
        final m = objs;
        List<Object?> tt(String type, Object? v) {
          final (ok, json) = m.toTyped(type, v);
          return [ok, json];
        }

        expect(tt('int32', 3.9), [true, 3]);
        expect(tt('int32', 3e10), [true, -2147483648]);
        expect(tt('int32', ' 42abc'), [true, 42]);
        expect(tt('float', '2.5x'), [true, 2.5]);
        expect(tt('float', 0.1), [true, f32(0.1)]);
        expect(tt('bool', 'T'), [true, true]);
        expect(tt('bool', 'yes'), [true, false]);
        expect(tt('bool', 1.0), [false, null]);
        expect(tt('String', 12.5), [true, '12.5']);
        // An enum takes a number (the prefs' render settings).
        expect(tt('EnumHBAOPreset', 7.0), [
          true,
          {r'$type': 'EnumHBAOPreset', 'mVal': 7, 'Baseclass_EnumBase': null},
        ]);
        expect(tt('String', 'ab'), [true, 'ab']);
        expect(tt('Symbol', 'Key'), [
          true,
          {r'$sym': hex64(symbolOfLua('key'))},
        ]);
        expect(tt('Vector3', '1,2.5,-3'), [
          true,
          [1.0, 2.5, -3.0],
        ]);
        final t = LuaTable()
          ..set('r', 1.0)
          ..set('g', 0.5);
        expect(tt('Color', t), [
          true,
          [1.0, 0.5, 0.0, 0.0],
        ]);
        // AnimOrChore FromString: the extension picks the slot, anything
        // else empties the value (Chase.lua's running idles).
        const none = {r'$handle': '0000000000000000'};
        Map<String, Object?> h(String f) => {
          r'$handle': hex64(symbolOfLua(f)),
          'file': f,
        };
        expect(tt('AnimOrChore', 'skM1_idle_jesseRunningLeft.chore'), [
          true,
          {
            r'$type': 'AnimOrChore',
            'mhAnim': none,
            'mhChore': h('skM1_idle_jesseRunningLeft.chore'),
          },
        ]);
        expect(tt('AnimOrChore', 'skM0_idle_creeperStandA.anm'), [
          true,
          {
            r'$type': 'AnimOrChore',
            'mhAnim': h('skM0_idle_creeperStandA.anm'),
            'mhChore': none,
          },
        ]);
        expect(tt('AnimOrChore', ''), [
          true,
          {r'$type': 'AnimOrChore', 'mhAnim': none, 'mhChore': none},
        ]);
        // Any string, listed or not [ORACLE2 ScriptEnum:BlendTypes].
        expect(tt('ScriptEnum:DialogMode', 'Cutscene'), [
          true,
          {r'$type': 'ScriptEnum:DialogMode', 'mCurValue': 'Cutscene'},
        ]);
        expect(tt('bool', null), [false, null]);
      },
    );
  });

  test('a value without its type\'s shape is reported, not thrown', () {
    final h = Harness();
    final o = LuaObjects(h.vm);
    final bad = <String>[];
    o.onBadValue = bad.add;
    expect(o.pushTyped('Vector3', 'not a list'), isA<LuaTable>());
    expect(bad, hasLength(1));
  });

  test(
    "chore-written values in the chore engine's short forms push as their types",
    () {
      final h = Harness();
      final o = LuaObjects(h.vm);
      final handle = o.pushTyped('Handle<PropertySet>', 'lens_70mm.prop');
      expect(o.handleOf(handle)?.file, 'lens_70mm.prop');
      expect(o.handleOf(handle)?.crc, symbolOfLua('lens_70mm.prop'));
      expect(o.pushTyped('Handle<Chore>', null), isNull);
      final sym = o.pushTyped('Symbol', 'Some Name');
      expect(o.symbols.luaToSymbol(sym), symbolOfLua('Some Name'));
      final hex = o.pushTyped('Symbol', '00000000000000ff');
      expect(o.symbols.luaToSymbol(hex), 0xff);
    },
  );

  test(
    'a String Lua writes holds its text and reads back as the same bytes',
    () {
      final o = LuaObjects(Harness().vm);
      // "A’B" as Lua bytes: ’ is E2 80 99 in UTF-8.
      const bytes = 'Aâ\u0080\u0099B';
      final (ok, stored) = o.toTyped('String', bytes);
      expect(ok, isTrue);
      expect(stored, 'A’B'); // the text, as a file's String loads
      // As the exe (formats/telltale/engine-api/frame.md, "Typed values").
      expect(o.pushTyped('String', stored), bytes);
      final (_, e) = o.toTyped('ScriptEnum:X', bytes);
      expect(o.pushTyped('ScriptEnum:X', e), bytes);
      // Bytes that are not UTF-8 come back as they went in (E9 78 reads
      // back E9 78 in the exe), beside a sequence that is.
      for (final raw in ['éx', 'xâ\u0080\u0099ÿ', 'â\u0080']) {
        final (_, t) = o.toTyped('String', raw);
        expect(o.pushTyped('String', t), raw);
      }
      expect(luaText('xéâ\u0080\u0099'), 'x\udce9’');
      expect(luaText('plain'), 'plain');
    },
  );
}
