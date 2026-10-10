import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

import 'support/fev_writer.dart';

void main() {
  final guids = [
    guidBytes(0x00000001, 0x0002, 0x0003, [4, 5, 6, 7, 8, 9, 10, 11]),
    guidBytes(0x00000010, 0x0002, 0x0003, [4, 5, 6, 7, 8, 9, 10, 11]),
    guidBytes(0x981d20d4, 0x717b, 0x4c42, [
      0x86,
      0x49,
      0x8a,
      0xfe,
      0xf1,
      0xf3,
      0x06,
      0x98,
    ]),
  ];

  test('guidText uses the Windows GUID layout', () {
    expect(guidText(guids[2]), '981d20d4-717b-4c42-8649-8afef1f30698');
  });

  test('string table: prefix leaves and long X16', () {
    final t = StringTable.parse(smallStdt(guids));
    expect(
      [for (final e in t.entries) e.path],
      ['bank:/101', 'bank:/101 Music', 'event:/a/b'],
    );
    expect(t.entries[2].guid, '981d20d4-717b-4c42-8649-8afef1f30698');
    expect(t.pathOf('981d20d4-717b-4c42-8649-8afef1f30698'), 'event:/a/b');
    expect(t.pathOf('00000000-0000-0000-0000-000000000000'), isNull);
  });

  test('type other than 1 throws', () {
    expect(
      () => StringTable.parse(smallStdt(guids, type: 0)),
      throwsFormatException,
    );
  });

  test('trailing bytes throw (the chunk must be consumed exactly)', () {
    expect(
      () => StringTable.parse(Uint8List.fromList([...smallStdt(guids), 0])),
      throwsFormatException,
    );
  });

  test('a label offset past the pool throws FormatException', () {
    final b = smallStdt(guids);
    // Node 1's key (u32 at 4 + 2 + 2 + 8): point its label far past the pool.
    b.buffer.asByteData().setUint32(16, 0x62000000 | 0x00FFFFF0, Endian.little);
    expect(() => StringTable.parse(b), throwsFormatException);
  });
}
