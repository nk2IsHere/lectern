import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) => fx.json('json/prop/child_x.prop.json', {
        'root': {
          'flags': 0,
          'parents': [
            {
              r'$handle': hex64(symbolOfLua('module_x.prop')),
              'file': 'module_x.prop',
            },
          ],
          'props': [
            for (final k in ['Own', 'Zeta'])
              {
                'key': {r'$sym': hex64(symbolOfLua(k))},
                'type': 'float',
                'value': 1.0,
              },
          ],
        },
      }),
    ),
  );
  tearDown(() => f.close());

  // PropertyGetKeys: Symbols in ascending CRC order, the parents' keys
  // included (see formats/telltale/engine-api/properties.md, "Property
  // sets").
  test(
    'PropertyGetKeys lists own and inherited keys in ascending CRC order',
    () {
      f.run('''
      local t = PropertyGetKeys("child_x")
      local n = {}
      for i, k in ipairs(t) do
        n[i] = SymbolStringCompare(k, "Own") and "Own"
          or SymbolStringCompare(k, "Zeta") and "Zeta"
          or SymbolStringCompare(k, "Speed") and "Speed" or "?"
      end
      rec(table.concat(n, " "))
    ''');
      final names = ['Own', 'Zeta', 'Speed']
        ..sort(
          (a, b) => BigInt.from(symbolOfLua(a))
              .toUnsigned(64)
              .compareTo(BigInt.from(symbolOfLua(b)).toUnsigned(64)),
        );
      expect(f.out, [names.join(' ')]);
    },
  );
}
