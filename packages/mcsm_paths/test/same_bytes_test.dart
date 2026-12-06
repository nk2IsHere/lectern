import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  test('sameBytes compares aligned words, the tail and unaligned views', () {
    final a = Uint8List.fromList(List.generate(1003, (i) => i * 7 % 251));
    final b = Uint8List.fromList(a);
    expect(sameBytes(a, b), isTrue);
    for (final at in [0, 7, 8, 500, 1000, 1002]) {
      final c = Uint8List.fromList(a)..[at] ^= 1;
      expect(sameBytes(a, c), isFalse, reason: 'byte $at');
    }
    expect(sameBytes(a, b.sublist(0, 1002)), isFalse);
    // Views off the eight-byte grid take the byte loop.
    final big = Uint8List(1010)..setRange(3, 1006, a);
    expect(sameBytes(a, Uint8List.view(big.buffer, 3, 1003)), isTrue);
    expect(sameBytes(a, [...a]), isTrue);
  });
}
