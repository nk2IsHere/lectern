// Half floats, the extended sRGB curve and the EXR file of a captured frame.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test('the extended sRGB curve goes both ways', () {
    for (final x in [-2.0, -0.5, 0.0, 0.002, 0.2, 0.5, 1.0, 2.0, 4.0, 16.0]) {
      expect(srgbDecode(srgbEncode(x)), closeTo(x, 1e-9 * (1 + x.abs())));
    }
    expect(srgbEncode(1), closeTo(1, 1e-12));
    expect(srgbEncode(0.5), closeTo(0.7353569830524495, 1e-12));
    expect(srgbEncode(-0.5), closeTo(-0.7353569830524495, 1e-12));
    expect(srgbEncode(2), greaterThan(1));
  });

  test('half floats round to the nearest even', () {
    expect(halfBits(1), 0x3c00);
    expect(halfBits(2), 0x4000);
    expect(halfBits(0.5), 0x3800);
    expect(halfBits(-1), 0xbc00);
    expect(halfBits(65504), 0x7bff);
    expect(halfBits(1e6), 0x7c00);
    expect(halfBits(0), 0);
    // The smallest subnormal half.
    expect(halfBits(5.960464477539063e-8), 1);
    // Between 1 and the next half: ties go to the even one.
    expect(halfBits(1 + 1 / 2048), 0x3c00);
    expect(halfBits(1 + 3 / 2048), 0x3c02);
  });

  test('half floats read back as their values', () {
    for (final v in [0.0, 1.0, -2.5, 0.5, 65504.0, 5.960464477539063e-8]) {
      expect(halfValue(halfBits(v)), v);
    }
    final halves = ByteData(8);
    for (var i = 0; i < 4; i++) {
      halves.setUint16(i * 2, halfBits(i + 1.0), Endian.host);
    }
    expect(readExtended(halves, 1), [1, 2, 3, 4]);
  });

  test('an EXR file holds its header, offsets and half rows', () {
    final rgba = Float32List.fromList([1, 2, 4, 1, 0.5, 0.25, 0, 1]);
    final f = halfExr(rgba, 2, 1);
    final b = ByteData.sublistView(f);
    expect(b.getUint32(0, Endian.little), 20000630);
    expect(b.getUint32(4, Endian.little), 2);
    // One row: its offset points to its block, which ends the file.
    final header = f.length - 8 - (8 + 2 * 4 * 2);
    final offset = b.getUint64(header, Endian.little);
    expect(offset, header + 8);
    expect(b.getInt32(offset, Endian.little), 0);
    expect(b.getInt32(offset + 4, Endian.little), 16);
    int at(int channel, int x) =>
        b.getUint16(offset + 8 + channel * 4 + x * 2, Endian.little);
    // A, B, G, R.
    expect(
      [at(0, 0), at(1, 0), at(2, 0), at(3, 0)],
      [0x3c00, 0x4400, 0x4000, 0x3c00],
    );
    expect(at(3, 1), 0x3800);
  });

  test('the share above paper white and the largest value', () {
    final r = rangeAbove(Float32List.fromList([1, 1, 1, 1, 2, 0, 0, 1]));
    expect(r.share, 0.5);
    expect(r.largest, 2);
  });
}
