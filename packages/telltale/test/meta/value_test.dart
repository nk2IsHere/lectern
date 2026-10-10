import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('MetaObject keeps member order and separates extras', () {
    final o = MetaObject(
      'Scene',
      fields: {'mbHidden': false, 'mName': 'x'},
      extra: {'agents': []},
    );
    expect(o.fields.keys, ['mbHidden', 'mName']);
    expect(o.extra.keys, ['agents']);
    expect(o['mName'], 'x');
  });

  test(
    'MapSymbolNames resolves case-insensitively; composite falls through',
    () {
      final a = MapSymbolNames(['adv_forestTreehouse.prop']);
      final b = MapSymbolNames(['Walk Boxes']);
      final c = CompositeSymbolNames([a, b]);
      expect(
        c.nameOf(crc64OfName('ADV_FORESTTREEHOUSE.PROP')),
        'adv_forestTreehouse.prop',
      );
      expect(c.nameOf(crc64OfName('walk boxes')), 'Walk Boxes');
      expect(c.nameOf(1), isNull);
    },
  );

  test('SymbolTable is a SymbolNames', () {
    final t = SymbolTable()..add('PropertySet');
    final SymbolNames n = t;
    expect(n.nameOf(crc64OfName('PropertySet')), 'PropertySet');
  });
}
