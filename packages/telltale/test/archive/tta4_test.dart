import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List bytes(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  final files = {
    'env_forest.scene': bytes('scene-bytes'),
    'Jesse.d3dmesh': bytes('mesh'),
    'a.lua': bytes(''),
    for (var i = 0; i < 50; i++) '36708$i.wav': bytes('voice $i'),
  };
  late Tta4Archive a;
  setUp(
    () => a = Tta4Archive.parse(
      MemoryByteSource(buildTta4(files), name: 't.ttarch2'),
    ),
  );

  test('lists every entry, sorted by unsigned crc', () {
    expect(a.entries.map((e) => e.name).toSet(), files.keys.toSet());
    for (var i = 1; i < a.entries.length; i++) {
      expect(ucmp(a.entries[i - 1].nameCrc, a.entries[i].nameCrc), lessThan(0));
    }
  });

  test('open returns exact file bytes (including empty files)', () {
    for (final e in a.entries) {
      expect(a.open(e).read(0, e.size), files[e.name], reason: e.name);
    }
  });

  test('lookup is case-insensitive', () {
    expect(a.lookup('JESSE.D3DMESH')?.name, 'Jesse.d3dmesh');
    expect(a.lookup('missing.prop'), isNull);
  });

  test(
    'integrity passes on a good archive',
    () => expect(a.checkIntegrity(), isEmpty),
  );

  test('integrity reports bad hash', () {
    final bad = Tta4Archive.parse(
      MemoryByteSource(
        buildTta4({'x.lua': bytes('1')}, crcOverride: {'x.lua': 12345}),
      ),
    );
    expect(bad.checkIntegrity(), [contains('x.lua')]);
  });

  test('wrong magic is a format error', () {
    expect(
      () => Tta4Archive.parse(MemoryByteSource(Uint8List(12))),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('truncated table throws TelltaleFormatError', () {
    final full = buildTta4(files);
    expect(
      () => Tta4Archive.parse(
        MemoryByteSource(Uint8List.sublistView(full, 0, 40), name: 'cut'),
      ),
      throwsA(
        isA<TelltaleFormatError>().having((e) => e.source, 'source', 'cut'),
      ),
    );
  });

  for (final bad in [0xFFFFFFFFFFFFFFF0, 0x7FFFFFFFFFFFFFFF]) {
    test(
      'entry offset ${hex64(bad)} (u64 >= 2^63 or overflow) is a format error',
      () {
        final full = buildTta4({'x.lua': bytes('12345678')});
        // Entry 0's u64 offset field sits after the 12-byte header and u64 crc.
        full.buffer.asByteData().setUint64(20, bad, Endian.little);
        expect(
          () => Tta4Archive.parse(MemoryByteSource(full)),
          throwsA(isA<TelltaleFormatError>()),
        );
      },
    );
  }

  test('entry past end of stream is a format error at parse time', () {
    final full = buildTta4({'x.lua': bytes('12345678')});
    expect(
      () => Tta4Archive.parse(
        MemoryByteSource(Uint8List.sublistView(full, 0, full.length - 2)),
      ),
      throwsA(isA<TelltaleFormatError>()),
    );
  });
}
