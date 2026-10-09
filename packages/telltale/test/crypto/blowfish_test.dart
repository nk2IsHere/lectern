import 'dart:typed_data';
import 'package:telltale/src/crypto/blowfish_tables.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('generated pi tables', () {
    expect(blowfishInitP.length, 18);
    expect(blowfishInitS.length, 1024);
    expect(blowfishInitP.first, 0x243F6A88);
    expect(blowfishInitP.last, 0x8979FB1B);
    expect(blowfishInitS.first, 0xD1310BA6);
    expect(blowfishInitS.last, 0x3AC372E6);
    expect(blowfishInitS[118], 0x5E5C9EC2); // the word Telltale byte-swaps
  });

  group('standard Blowfish known answers (Eric Young vectors)', () {
    final vectors = [
      (
        [0, 0, 0, 0, 0, 0, 0, 0],
        (0x00000000, 0x00000000),
        (0x4EF99745, 0x6198DD78),
      ),
      (
        [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
        (0xFFFFFFFF, 0xFFFFFFFF),
        (0x51866FD5, 0xB85ECB8A),
      ),
      (
        [0x30, 0, 0, 0, 0, 0, 0, 0],
        (0x10000000, 0x00000001),
        (0x7D856F9A, 0x613063F2),
      ),
    ];
    for (final (key, plain, cipher) in vectors) {
      test('key ${key.first.toRadixString(16)}..', () {
        final bf = Blowfish(key);
        expect(bf.encryptWords(plain.$1, plain.$2), cipher);
        expect(bf.decryptWords(cipher.$1, cipher.$2), plain);
      });
    }
  });

  group('Telltale variant', () {
    final key = List<int>.generate(55, (i) => (i * 37 + 11) & 0xFF);

    test('round-trips buffers; tail len%8 stays plaintext', () {
      final bf = Blowfish(key, telltale: true);
      final plain = Uint8List.fromList(List.generate(37, (i) => i * 3));
      final enc = bf.encrypt(plain);
      expect(enc.sublist(32), plain.sublist(32));
      expect(enc.sublist(0, 32), isNot(plain.sublist(0, 32)));
      expect(bf.decrypt(enc), plain);
      expect(plain[0], 0, reason: 'input not modified');
    });

    test('differs from standard Blowfish for the same key', () {
      expect(
        Blowfish(key, telltale: true).encryptWords(1, 2),
        isNot(Blowfish(key).encryptWords(1, 2)),
      );
    });

    test('buffer API uses little-endian words', () {
      final bf = Blowfish(key, telltale: true);
      final block = Uint8List.fromList([1, 0, 0, 0, 2, 0, 0, 0]);
      final (l, r) = bf.encryptWords(1, 2);
      final bd = ByteData.sublistView(bf.encrypt(block));
      expect(
        (bd.getUint32(0, Endian.little), bd.getUint32(4, Endian.little)),
        (l, r),
      );
    });
  });
}
