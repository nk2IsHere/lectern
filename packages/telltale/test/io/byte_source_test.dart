import 'dart:io';
import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final data = Uint8List.fromList(List.generate(32, (i) => i));

  group('MemoryByteSource', () {
    test('reads ranges', () {
      final s = MemoryByteSource(data);
      expect(s.length, 32);
      expect(s.read(4, 3), [4, 5, 6]);
    });
    test('read past end throws RangeError', () {
      expect(() => MemoryByteSource(data).read(30, 4), throwsRangeError);
    });
  });

  test('SliceSource offsets into parent and bounds-checks', () {
    final s = SliceSource(MemoryByteSource(data), 10, 5);
    expect(s.length, 5);
    expect(s.read(1, 2), [11, 12]);
    expect(() => s.read(4, 2), throwsRangeError);
  });

  group('ByteReader', () {
    test('little-endian integers', () {
      final r = ByteReader(
        Uint8List.fromList([
          1,
          0x34,
          0x12,
          0x78,
          0x56,
          0x34,
          0x12,
          8,
          7,
          6,
          5,
          4,
          3,
          2,
          1,
        ]),
      );
      expect(r.u8(), 1);
      expect(r.u16(), 0x1234);
      expect(r.u32(), 0x12345678);
      expect(r.u64(), 0x0102030405060708);
      expect(r.remaining, 0);
    });
    test(
      'overrun throws TelltaleFormatError with source and absolute offset',
      () {
        final r = ByteReader(
          Uint8List(2),
          source: 'x.ttarch2',
          baseOffset: 100,
        );
        r.u8();
        expect(
          () => r.u32(),
          throwsA(
            isA<TelltaleFormatError>()
                .having((e) => e.source, 'source', 'x.ttarch2')
                .having((e) => e.offset, 'offset', 101),
          ),
        );
      },
    );
  });

  group('FileByteSource', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('tt'));
    tearDown(() {
      FileByteSource.maxOpenHandles = 128;
      dir.deleteSync(recursive: true);
    });

    test('reads a real file', () {
      final f = File('${dir.path}/a.bin')..writeAsBytesSync(data);
      final s = FileByteSource.open(f.path);
      expect(s.length, 32);
      expect(s.read(30, 2), [30, 31]);
      expect(s.name, endsWith('a.bin'));
      s.close();
      expect(() => s.read(0, 1), throwsStateError);
    });

    test('missing file is a TelltaleIoError naming the path', () {
      expect(
        () => FileByteSource.open('${dir.path}/nope.bin'),
        throwsA(
          isA<TelltaleIoError>().having(
            (e) => e.source,
            'source',
            endsWith('nope.bin'),
          ),
        ),
      );
    });

    test('unreadable file is a TelltaleIoError (a TelltaleFormatError)', () {
      final f = File('${dir.path}/locked.bin')..writeAsBytesSync(data);
      Process.runSync('chmod', ['000', f.path]);
      addTearDown(() => Process.runSync('chmod', ['644', f.path]));
      final s = FileByteSource.open(f.path);
      expect(() => s.read(0, 1), throwsA(isA<TelltaleIoError>()));
      expect(() => s.read(0, 1), throwsA(isA<TelltaleFormatError>()));
      s.close();
    });

    test('pool closes least-recently-used handles', () {
      FileByteSource.maxOpenHandles = 2;
      final sources = [
        for (var i = 0; i < 5; i++)
          FileByteSource.open(
            (File('${dir.path}/$i.bin')..writeAsBytesSync([i, i])).path,
          ),
      ];
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 5; i++) {
          expect(sources[i].read(1, 1), [i]);
        }
      }
      expect(FileByteSource.openHandleCount, lessThanOrEqualTo(2));
      for (final s in sources) {
        s.close();
      }
      expect(FileByteSource.openHandleCount, 0);
    });
  });
}
