import 'dart:convert';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final names = MapSymbolNames(['a.wbox', 'Walk Boxes', 'scene.prop']);
  test('objects, symbols, handles, maps, u64, non-finite doubles', () {
    final v = MetaObject(
      'X',
      fields: {
        's': MetaSymbol(crc64OfName('walk boxes')),
        'h': MetaHandle(crc64OfName('a.wbox')),
        'm': MetaMap([(1, 2)]),
        'u': const MetaU64(-1),
        'd': double.nan,
        'f': const MetaF32Bits(0xff950001),
        'l': [1.5, true, 'x'],
        'r': [('Chore', 2, 0)],
      },
      extra: {'agents': <Object?>[]},
    );
    final j = metaToJson(v, names: names) as Map;
    expect(j[r'$type'], 'X');
    expect(j['s'], {
      r'$sym': hex64(crc64OfName('walk boxes')),
      'name': 'Walk Boxes',
    });
    expect(j['h'], {
      r'$handle': hex64(crc64OfName('a.wbox')),
      'file': 'a.wbox',
    });
    expect(j['m'], {
      r'$map': [
        [1, 2],
      ],
    });
    expect(j['u'], {r'$u64': 'ffffffffffffffff'});
    expect(j['d'], 'NaN');
    expect(j['f'], {r'$f32bits': 'ff950001'});
    expect(j['r'], [
      ['Chore', 2, 0],
    ]);
    expect(j[r'$extra'], {'agents': []});
    expect(() => jsonEncode(j), returnsNormally);
  });

  test('property set renders parents and typed props', () {
    final p = MetaPropertySet(
      2,
      0x100,
      [crc64OfName('scene.prop')],
      [
        MetaPropGroup('Handle<WalkBoxes>', [
          (crc64OfName('walk boxes'), MetaHandle(crc64OfName('a.wbox'))),
        ]),
      ],
    );
    final j = metaToJson(p, names: names) as Map;
    expect((j['parents'] as List).single, {
      r'$handle': hex64(crc64OfName('scene.prop')),
      'file': 'scene.prop',
    });
    expect((j['props'] as List).single['type'], 'Handle<WalkBoxes>');
  });
}
