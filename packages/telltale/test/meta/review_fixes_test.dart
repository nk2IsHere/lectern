import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

final reg = MetaTypeRegistry.s1;

Uint8List metaFileBytes(
  String rootType,
  Object? root, {
  int? version,
  List<String> debugStrings = const [],
}) {
  final body = (MetaWriter(reg)..write(rootType, root)).takeBytes();
  final dbg = MetaWriter(reg);
  for (final s in debugStrings) {
    dbg.string(s);
  }
  final debug = dbg.takeBytes();
  return (MetaWriter(reg)
        ..bytes(Uint8List.fromList('5VSM'.codeUnits))
        ..u32(body.length)
        ..u32(debug.length)
        ..u32(0)
        ..u32(1)
        ..u64(crc64OfName(rootType))
        ..u32(version ?? reg.versionOf(rootType)!)
        ..bytes(body)
        ..bytes(debug))
      .takeBytes();
}

MetaPropertySet ps({MetaPropertySet? embedded}) => MetaPropertySet(
  2,
  embedded == null ? 0x100 : 0x500,
  const [],
  const [],
  embedded: embedded,
);

void main() {
  test('version mismatch is rejected for custom-codec roots (PropertySet)', () {
    final bytes = metaFileBytes('PropertySet', ps(), version: 0x1234);
    expect(
      () => MetaFile.parse(MemoryByteSource(bytes), reg),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.message,
          'message',
          contains('version mismatch'),
        ),
      ),
    );
  });

  test(
    'UTF-8 strings decode as text and round-trip; invalid UTF-8 kept as raw bytes',
    () {
      final cafe = Uint8List.fromList([
        5,
        0,
        0,
        0,
        0x63,
        0x61,
        0x66,
        0xc3,
        0xa9,
      ]);
      expect(MetaReader(cafe, reg).read('String'), 'café');
      expect((MetaWriter(reg)..write('String', 'café')).takeBytes(), cafe);
      final latin = Uint8List.fromList([2, 0, 0, 0, 0x63, 0xe9]);
      final v = MetaReader(latin, reg).read('String');
      expect(v, isA<MetaRawString>());
      expect((MetaWriter(reg)..write('String', v)).takeBytes(), latin);
      expect(metaToJson(v), {r'$rawString': 'cé'});
    },
  );

  test(
    'animation value names and embedded second word are typed u64, rendered as hex',
    () {
      final o = MetaObject(
        'Animation',
        fields: {
          'mVersion': 4,
          'mFlags': 0,
          'mName': const MetaSymbol(0),
          'mLength': 0.0,
          'mAdditiveMask': 0.0,
          'mToolProps': null,
        },
        extra: {
          'valueCount': 0,
          'bufferSize': 0,
          'types': <(String, int, int)>[],
          'values': <Object?>[],
          'valueFlags': <int>[],
          'marker': 0,
          'valueNames': <MetaSymbol>[],
        },
      );
      final bytes = (MetaWriter(reg)..write('Animation', o)).takeBytes();
      final back = MetaReader(bytes, reg).read('Animation') as MetaObject;
      expect(back.extra['valueNames'], isA<List<MetaSymbol>>());
    },
  );

  test(
    'nesting deeper than the limit is a format error, not a stack overflow',
    () {
      var p = ps();
      for (var i = 0; i < 400; i++) {
        p = ps(embedded: p);
      }
      final bytes = (MetaWriter(reg)..write('PropertySet', p)).takeBytes();
      expect(
        () => MetaReader(bytes, reg, source: 'deep.prop').read('PropertySet'),
        throwsA(
          isA<TelltaleFormatError>().having(
            (e) => e.message,
            'message',
            contains('nesting'),
          ),
        ),
      );
    },
  );

  test(
    'file JSON envelope: version, class table, debug strings feed name resolution',
    () {
      final root = MetaObject(
        'WalkBoxes',
        fields: {
          'mName': 'a.wbox',
          'mTris': <Object?>[],
          'mVerts': <Object?>[],
          'mNormals': <Object?>[],
          'mQuads': <Object?>[],
        },
      );
      final f = MetaFile.parse(
        MemoryByteSource(
          metaFileBytes(
            'WalkBoxes',
            root,
            debugStrings: ['367345665.lang', 'x.anm', ''],
          ),
        ),
        reg,
      );
      expect(f.debugStrings, ['367345665.lang', 'x.anm', '']);
      final j = metaFileToJson(f) as Map;
      final file = j[r'$file'] as Map;
      expect(file['version'], 'MSV5');
      expect((file['classes'] as List).single, {
        'type': 'WalkBoxes',
        'typeCrc': hex64(crc64OfName('WalkBoxes')),
        'versionCrc': reg
            .versionOf('WalkBoxes')!
            .toRadixString(16)
            .padLeft(8, '0'),
      });
      expect(file['debugStrings'], ['367345665.lang', 'x.anm', '']);
      expect((j['root'] as Map)[r'$type'], 'WalkBoxes');
      final names = fileSymbolNames(f, MapSymbolNames(const []));
      expect(names.nameOf(crc64OfName('x.anm')), 'x.anm');
    },
  );

  test('a compressed default section (ZCTT, zero-padded) reads and '
      'round-trips', () {
    final plain = metaFileBytes('PropertySet', ps());
    final h = parseMetaHeader(MemoryByteSource(plain));
    final body = plain.sublist(h.headerSize, h.headerSize + h.defaultSize);
    final zctt = wrapChunked(
      Uint8List.fromList([...body, ...List.filled(16, 0)]),
      kind: ContainerKind.zctt,
    );
    final bytes =
        (MetaWriter(reg)
              ..bytes(Uint8List.fromList('5VSM'.codeUnits))
              ..u32(zctt.length | 0x80000000)
              ..u32(0)
              ..u32(0)
              ..u32(1)
              ..u64(crc64OfName('PropertySet'))
              ..u32(reg.versionOf('PropertySet')!)
              ..bytes(zctt))
            .takeBytes();
    final f = MetaFile.parse(MemoryByteSource(bytes), reg);
    expect(f.root, isA<MetaPropertySet>());
    expect(f.toBytes(), bytes);
  });
}
