import 'dart:convert';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('CRC-64/ECMA-182 check value', () {
    expect(crc64(ascii.encode('123456789')), 0x6C40DF5F0B497347);
  });
  test('empty input hashes to 0', () => expect(crc64(const []), 0));
  test('name hash matches a real TTA4 entry (s1 voice archive)', () {
    expect(crc64OfName('367088355.wav'), 7925251099862704);
  });
  test('name hash is ASCII case-insensitive', () {
    expect(crc64OfName('Foo_Bar.D3DTX'), crc64OfName('foo_bar.d3dtx'));
  });
  test('hex64 is unsigned and padded', () {
    expect(hex64(0x1c27f9509026b0), '001c27f9509026b0');
    expect(hex64(-1), 'ffffffffffffffff');
  });
  test('ucmp orders as unsigned', () {
    expect(ucmp(1, 2), lessThan(0));
    expect(ucmp(-1, 1), greaterThan(0)); // 0xFFFF... > 1
    expect(ucmp(5, 5), 0);
  });
}
