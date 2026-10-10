import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Uint8List rt(String type, Object? v) {
  final bytes = (MetaWriter(reg)..write(type, v)).takeBytes();
  final r = MetaReader(bytes, reg, source: 't');
  final back = r.read(type);
  expect(r.pos, bytes.length);
  expect((MetaWriter(reg)..write(type, back)).takeBytes(), bytes);
  return bytes;
}

MetaPropertySet ps({MetaPropertySet? embedded}) => MetaPropertySet(
  2,
  embedded == null ? 0x100 : 0x500,
  [crc64OfName('scene.prop')],
  [
    MetaPropGroup('Handle<WalkBoxes>', [
      (crc64OfName('Walk Boxes'), MetaHandle(crc64OfName('a.wbox'))),
    ]),
    MetaPropGroup('String', [
      (crc64OfName('Scene - Dialog Node'), 'cs_treeHouse'),
    ]),
  ],
  embedded: embedded,
);

void main() {
  test('PropertySet with parents, typed groups, embedded child', () {
    final bytes = rt('PropertySet', ps(embedded: ps()));
    expect(ByteData.sublistView(bytes).getInt32(0, Endian.little), 2);
    final back = MetaReader(bytes, reg).read('PropertySet') as MetaPropertySet;
    expect(back.groups.map((g) => g.typeName), ['Handle<WalkBoxes>', 'String']);
    expect(back.embedded, isNotNull);
  });

  test('unknown property value type throws', () {
    // version 2, flags 0, block{size 32, 0 parents, 1 type group (unknown crc 0x0807060504030201), 1 entry, key}
    final b = BytesBuilder()
      ..add([2, 0, 0, 0, 0, 0, 0, 0])
      ..add([32, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0])
      ..add([1, 2, 3, 4, 5, 6, 7, 8, 1, 0, 0, 0])
      ..add(List.filled(8, 0));
    expect(
      () => MetaReader(b.toBytes(), reg, source: 'x.prop').read('PropertySet'),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'message',
          contains('0807060504030201'),
        ),
      ),
    );
  });

  test(
    'ToolProps false is one byte',
    () => expect(rt('ToolProps', null), [0x30]),
  );

  test('DependencyLoader present and absent', () {
    expect(rt('DependencyLoader<1>', null), [0x30]);
    rt(
      'DependencyLoader<1>',
      MetaObject(
        'DependencyLoader<1>',
        extra: {
          'type': 'DCArray<String>',
          'value': ['a.dlog'],
        },
      ),
    );
  });

  test('HandleBase null is 8 bytes, typed is 16', () {
    expect(rt('HandleBase', const MetaHandleBase(0, 0)).length, 8);
    expect(
      rt(
        'HandleBase',
        MetaHandleBase(crc64OfName('x.anm'), crc64OfName('Animation')),
      ).length,
      16,
    );
  });

  test('Scene with agents tail', () {
    final agent = MetaObject(
      'Scene::AgentInfo',
      fields: {'mAgentName': 'Reuben', 'mAgentSceneProps': ps()},
    );
    rt(
      'Scene',
      MetaObject(
        'Scene',
        fields: {
          'mbHidden': false,
          'mName': 'adv_x.scene',
          'mReferencedScenes': <Object?>[],
        },
        extra: {
          'agents': [agent, agent],
        },
      ),
    );
  });
}
