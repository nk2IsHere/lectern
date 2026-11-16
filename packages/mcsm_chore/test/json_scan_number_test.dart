import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_chore/src/slice/json_scan.dart';
import 'package:test/test.dart';

void main() {
  test('number gives jsonDecode\'s value as a double, bit for bit', () {
    final r = Random(7);
    final texts = [
      '0', '-0', '0.0', '-0.0', '1', '-1', '1.0', '0.1', '-0.1', '1e3', //
      '1E-3', '2.5e+10', '123456789012345678', '1234567890123456789012',
      '0.7694410085678101', '-0.016704000532627106', '2.633333444595337',
      '9007199254740993', '0.000001', '1.7976931348623157e308', '5e-324',
      '0.30000000000000004', '123456789012345.6', '1234567890123456.7',
      for (var i = 0; i < 4000; i++)
        (r.nextBool() ? -1 : 1) * r.nextDouble() * pow(10, r.nextInt(12) - 6),
      for (var i = 0; i < 2000; i++)
        Float32List.fromList([r.nextDouble() * 8 - 4])[0],
      for (var i = 0; i < 500; i++) r.nextInt(1 << 31) - (1 << 30),
      for (var i = 0; i < 500; i++)
        (r.nextInt(2000000) - 1000000) / const [10, 100, 1000][r.nextInt(3)],
    ].map((x) => '$x').toList();
    for (final t in texts) {
      final bytes = Uint8List.fromList(utf8.encode(t));
      final want = (jsonDecode(t) as num).toDouble();
      final got = JsonScan(bytes).number(0, bytes.length);
      expect(
        got == want && got.isNegative == want.isNegative,
        isTrue,
        reason: '$t: $got, jsonDecode gives $want',
      );
    }
  });

  test('numbers fills from an array and checks its count', () {
    final b = Uint8List.fromList(utf8.encode(' [ 1, -2.5 ,3e1,4 ] '));
    final out = Float64List(5);
    JsonScan(b).numbers(0, out, 1, 4);
    expect(out, [0, 1, -2.5, 30, 4]);
    expect(() => JsonScan(b).numbers(0, out, 0, 5), throwsFormatException);
  });
}
