import 'dart:typed_data';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List pattern(int n) =>
    Uint8List.fromList(List.generate(n, (i) => (i * 7 + (i >> 9)) & 0xFF));
Uint8List xor(Uint8List c) =>
    Uint8List.fromList(c.map((b) => b ^ 0x5A).toList());

void main() {
  test('NCTT exposes the inline stream', () {
    final s = pattern(1000);
    final c = openContainer(MemoryByteSource(wrapNctt(s)));
    expect(c.kind, ContainerKind.nctt);
    expect(c.length, 1000);
    expect(c.read(990, 10), s.sublist(990));
  });

  test('NCTT length mismatch is a format error', () {
    final bytes = wrapNctt(pattern(10));
    expect(
      () =>
          openContainer(MemoryByteSource(Uint8List.sublistView(bytes, 0, 20))),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('ZCTT read spanning three chunks', () {
    final s = pattern(5000);
    final c = openContainer(
      MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024),
      ),
    );
    expect(c.kind, ContainerKind.zctt);
    expect(c.chunkCount, 5);
    expect(c.read(1000, 2100), s.sublist(1000, 3100));
  });

  test('last chunk short: exact length, RangeError past it', () {
    final s = pattern(2500);
    final c = openContainer(
      MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024),
      ),
    );
    expect(c.length, 2500);
    expect(c.read(2490, 10), s.sublist(2490));
    expect(() => c.read(2495, 10), throwsRangeError);
  });

  test('ECTT decrypts each chunk before inflating', () {
    final s = pattern(3000);
    final c = openContainer(
      MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.ectt, chunkSize: 1024, encrypt: xor),
      ),
      decrypt: xor,
    );
    expect(c.read(0, 3000), s);
  });

  test('ZCTT ignores a provided decryptor (only ECTT is encrypted)', () {
    final s = pattern(3000);
    final c = openContainer(
      MemoryByteSource(
        wrapChunked(s, kind: ContainerKind.zctt, chunkSize: 1024),
      ),
      decrypt: xor,
    );
    expect(c.read(0, 3000), s);
  });

  test('ECTT without a decryptor is a format error', () {
    final bytes = wrapChunked(
      pattern(10),
      kind: ContainerKind.ectt,
      encrypt: xor,
    );
    expect(
      () => openContainer(MemoryByteSource(bytes)),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('wrong decryptor surfaces as TelltaleFormatError naming the source', () {
    final bytes = wrapChunked(
      pattern(3000),
      kind: ContainerKind.ectt,
      chunkSize: 1024,
      encrypt: xor,
    );
    expect(
      () => openContainer(
        MemoryByteSource(bytes, name: 'e.ttarch2'),
        decrypt: (c) => c,
      ).read(0, 10),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.source,
          'source',
          'e.ttarch2',
        ),
      ),
    );
  });

  test('unknown magic is a format error naming the source', () {
    expect(
      () => openContainer(MemoryByteSource(Uint8List(16), name: 'bad.ttarch2')),
      throwsA(
        isA<TelltaleFormatError>().having(
          (e) => e.source,
          'source',
          'bad.ttarch2',
        ),
      ),
    );
  });

  test('a full (non-last) chunk that inflates short is a format error', () {
    final good = wrapChunked(
      pattern(3000),
      kind: ContainerKind.zctt,
      chunkSize: 1024,
    );
    final bad = Uint8List.fromList(good)
      ..buffer.asByteData().setUint32(4, 2048, Endian.little);
    final c = openContainer(MemoryByteSource(bad));
    expect(() => c.read(0, 1), throwsA(isA<TelltaleFormatError>()));
  });

  test('verifyAllChunks passes on a good archive', () {
    openContainer(
      MemoryByteSource(
        wrapChunked(pattern(4000), kind: ContainerKind.zctt, chunkSize: 1024),
      ),
    ).verifyAllChunks();
  });
}
