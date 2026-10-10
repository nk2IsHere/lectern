import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

MetaPropertySet ps(List<String> parents, Map<String, (String, Object?)> keys) =>
    MetaPropertySet(
      2,
      0x100,
      [for (final p in parents) crc64OfName(p)],
      [
        for (final e in keys.entries)
          MetaPropGroup(e.value.$1, [(crc64OfName(e.key), e.value.$2)]),
      ],
    );

PropChain chainOver(Map<String, MetaPropertySet> props) => PropChain(
  (crc) => props.entries
      .where((e) => crc64OfName(e.key) == crc)
      .map((e) => e.value)
      .firstOrNull,
);

void main() {
  final chain = chainOver({
    'a.prop': ps(['c.prop'], {'K': ('int', 1)}),
    'b.prop': ps([], {'K': ('int', 2), 'Only B': ('bool', true)}),
    'c.prop': ps([], {'K': ('int', 3), 'Deep': ('int', 9)}),
  });

  test('local beats parents; parents in list order, depth-first', () {
    final local = ps(['a.prop', 'b.prop'], {});
    expect(chain.lookup(local, 'K')!.value, 1); // a before b
    expect(chain.lookup(local, 'K')!.definedIn, crc64OfName('a.prop'));
    expect(chain.lookup(local, 'K')!.typeName, 'int');
    expect(chain.lookup(local, 'Deep')!.value, 9); // a → c before b
    expect(chain.lookup(local, 'Only B')!.value, true);
    expect(
      chain.lookup(ps(['a.prop'], {'K': ('int', 7)}), 'K')!.definedIn,
      isNull,
    );
    expect(chain.lookup(local, 'Missing'), isNull);
    expect(chain.parentsInOrder(local), [
      for (final p in ['a.prop', 'c.prop', 'b.prop']) crc64OfName(p),
    ]);
  });

  test('cycles and missing parents are safe', () {
    final c = chainOver({
      'x.prop': ps(['y.prop'], {}),
      'y.prop': ps(['x.prop', 'gone.prop'], {'Y': ('int', 4)}),
    });
    expect(c.lookup(ps(['x.prop'], {}), 'Y')!.value, 4);
    expect(c.lookup(ps(['x.prop'], {}), 'Nope'), isNull);
  });

  test('flatten: every key once, first in lookup order wins', () {
    final f = chain.flatten(ps(['a.prop', 'b.prop'], {'L': ('int', 0)}));
    expect(f.keys.toSet(), {
      for (final k in ['K', 'Deep', 'Only B', 'L']) crc64OfName(k),
    });
    expect(f[crc64OfName('K')]!.value, 1);
    expect(f[crc64OfName('K')]!.definedIn, crc64OfName('a.prop'));
    expect(f[crc64OfName('L')]!.definedIn, isNull);
  });
}
